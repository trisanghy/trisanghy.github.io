using System;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace Win11NetspeedFull
{
    public enum FanControlMode
    {
        SystemAuto = 0,
        Manual = 1,
        AutoTemp = 2
    }

    public enum FanPreset
    {
        System = 0,
        Silent = 1,
        Balanced = 2,
        Performance = 3,
        MaxCool = 4,
        Custom = 5
    }

    public sealed class FanPresetSpec
    {
        public FanPreset Preset { get; init; }
        public L10nKey NameKey { get; init; }
        public FanControlMode Mode { get; init; }
        public int ManualPercent { get; init; }
        public int MinTempC { get; init; }
        public int MaxTempC { get; init; }
        public int MinPercent { get; init; }
        public int MaxPercent { get; init; }

        public static readonly FanPresetSpec[] BuiltIn =
        {
            new() { Preset = FanPreset.System,      NameKey = L10nKey.FanPresetSystem,      Mode = FanControlMode.SystemAuto, ManualPercent = 0,   MinTempC = 45, MaxTempC = 82, MinPercent = 25, MaxPercent = 90 },
            new() { Preset = FanPreset.Silent,      NameKey = L10nKey.FanPresetSilent,      Mode = FanControlMode.AutoTemp,   ManualPercent = 30,  MinTempC = 52, MaxTempC = 88, MinPercent = 20, MaxPercent = 72 },
            new() { Preset = FanPreset.Balanced,    NameKey = L10nKey.FanPresetBalanced,    Mode = FanControlMode.AutoTemp,   ManualPercent = 50,  MinTempC = 45, MaxTempC = 82, MinPercent = 30, MaxPercent = 90 },
            new() { Preset = FanPreset.Performance, NameKey = L10nKey.FanPresetPerformance, Mode = FanControlMode.AutoTemp,   ManualPercent = 75,  MinTempC = 40, MaxTempC = 72, MinPercent = 45, MaxPercent = 100 },
            new() { Preset = FanPreset.MaxCool,     NameKey = L10nKey.FanPresetMaxCool,     Mode = FanControlMode.Manual,     ManualPercent = 100, MinTempC = 35, MaxTempC = 65, MinPercent = 100, MaxPercent = 100 }
        };

        public static FanPresetSpec? Find(FanPreset preset) => BuiltIn.FirstOrDefault(p => p.Preset == preset);
    }

    public enum KeepAwakePreset
    {
        Min15 = 0,
        Min30 = 1,
        Hour1 = 2,
        Hour2 = 3,
        Hour4 = 4,
        Indefinite = 5
    }

    public static class KeepAwakePresetExt
    {
        public static int DurationSeconds(this KeepAwakePreset p) => p switch
        {
            KeepAwakePreset.Min15 => 15 * 60,
            KeepAwakePreset.Min30 => 30 * 60,
            KeepAwakePreset.Hour1 => 60 * 60,
            KeepAwakePreset.Hour2 => 2 * 60 * 60,
            KeepAwakePreset.Hour4 => 4 * 60 * 60,
            _ => 0
        };

        public static string ShortLabel(this KeepAwakePreset p, AppLanguage lang) => p switch
        {
            KeepAwakePreset.Min15 => lang == AppLanguage.Vi ? "15p" : "15m",
            KeepAwakePreset.Min30 => lang == AppLanguage.Vi ? "30p" : "30m",
            KeepAwakePreset.Hour1 => lang == AppLanguage.Vi ? "1g" : "1h",
            KeepAwakePreset.Hour2 => lang == AppLanguage.Vi ? "2g" : "2h",
            KeepAwakePreset.Hour4 => lang == AppLanguage.Vi ? "4g" : "4h",
            _ => "∞"
        };
    }

    /// Native Windows 11 Keep Screen Awake controller via kernel32 SetThreadExecutionState.
    public sealed class KeepAwakeManager
    {
        public static readonly KeepAwakeManager Shared = new();

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint SetThreadExecutionState(uint esFlags);

        private const uint ES_CONTINUOUS = 0x80000000;
        private const uint ES_SYSTEM_REQUIRED = 0x00000001;
        private const uint ES_DISPLAY_REQUIRED = 0x00000002;

        private readonly object _lock = new();
        private bool _isActive;
        private KeepAwakePreset _preset;
        private DateTime? _expiresUtc;
        private Timer? _expiryTimer;

        public event Action? StateChanged;

        private KeepAwakeManager()
        {
            _preset = AppSettings.Shared.Data.KeepAwakePreset;
        }

        public bool IsActive { get { lock (_lock) return _isActive; } }
        public KeepAwakePreset Preset { get { lock (_lock) return _preset; } }

        public void SetEnabled(bool enabled)
        {
            if (enabled) Activate(_preset);
            else Deactivate();
        }

        public void SelectPresetAndActivate(KeepAwakePreset preset)
        {
            AppSettings.Shared.Data.KeepAwakePreset = preset;
            AppSettings.Shared.Save();
            Activate(preset);
        }

        public void Activate(KeepAwakePreset preset)
        {
            lock (_lock)
            {
                _preset = preset;
                _isActive = true;
                int secs = preset.DurationSeconds();
                _expiresUtc = secs > 0 ? DateTime.UtcNow.AddSeconds(secs) : null;
                _expiryTimer?.Dispose();
                _expiryTimer = null;

                ApplyOsAssertion(true);

                if (secs > 0)
                    _expiryTimer = new Timer(_ => CheckExpiry(), null, TimeSpan.FromSeconds(1), TimeSpan.FromSeconds(1));
            }
            StateChanged?.Invoke();
        }

        public void Deactivate()
        {
            bool changed;
            lock (_lock)
            {
                changed = _isActive;
                _isActive = false;
                _expiresUtc = null;
                _expiryTimer?.Dispose();
                _expiryTimer = null;
                ApplyOsAssertion(false);
            }
            if (changed) StateChanged?.Invoke();
        }

        public void RefreshAssertionIfNeeded()
        {
            lock (_lock)
            {
                if (!_isActive) return;
                if (_expiresUtc.HasValue && DateTime.UtcNow >= _expiresUtc.Value)
                {
                    _isActive = false;
                    _expiresUtc = null;
                    _expiryTimer?.Dispose();
                    _expiryTimer = null;
                    ApplyOsAssertion(false);
                    Task.Run(() => StateChanged?.Invoke());
                    return;
                }
                ApplyOsAssertion(true);
            }
        }

        private void CheckExpiry()
        {
            bool expired = false;
            lock (_lock)
            {
                if (_isActive && _expiresUtc.HasValue && DateTime.UtcNow >= _expiresUtc.Value)
                {
                    _isActive = false;
                    _expiresUtc = null;
                    _expiryTimer?.Dispose();
                    _expiryTimer = null;
                    ApplyOsAssertion(false);
                    expired = true;
                }
            }
            if (expired) StateChanged?.Invoke();
        }

        private static void ApplyOsAssertion(bool keepAwake)
        {
            try
            {
                uint flags = keepAwake ? (ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED) : ES_CONTINUOUS;
                _ = SetThreadExecutionState(flags);
            }
            catch { }
        }

        public string StatusBadge(AppLanguage lang)
        {
            lock (_lock)
            {
                if (!_isActive) return lang == AppLanguage.Vi ? "Tắt" : "Off";
                if (!_expiresUtc.HasValue) return lang == AppLanguage.Vi ? "Đang bật · ∞ Vô hạn" : "Active · ∞ Indefinite";
                int rem = Math.Max(0, (int)Math.Ceiling((_expiresUtc.Value - DateTime.UtcNow).TotalSeconds));
                int h = rem / 3600;
                int m = (rem % 3600) / 60;
                int s = rem % 60;
                string ts = h > 0 ? $"{h}:{m:D2}:{s:D2}" : $"{m:D2}:{s:D2}";
                return lang == AppLanguage.Vi ? $"Còn {ts}" : $"{ts} left";
            }
        }
    }

    /// Full Edition Fan Controller: directly drives LibreHardwareMonitor PWM channels + Windows Power Cooling Policy fallback.
    public sealed class FanControlEngine
    {
        public static readonly FanControlEngine Shared = new();

        private readonly object _lock = new();
        private double _lastComputedTarget = -1;
        private double _lastAppliedPwm = -1;
        private FanControlMode _lastAppliedMode = FanControlMode.SystemAuto;
        private bool? _lastActiveCoolingPolicy;

        /// Wired to HardwareSensorMonitor.ApplyFanControl(systemAuto, targetPercent) -> controlled PWM channels count.
        public Func<bool, float, int>? HardwarePwmWriter { get; set; }
        public int ControlledPwmChannels { get; private set; }
        public double CurrentTargetPercent { get { lock (_lock) return _lastComputedTarget < 0 ? 0 : _lastComputedTarget; } }

        public event Action? StateChanged;

        private FanControlEngine() { }

        public static double ComputeCurvePercent(double tempC, int minTempC, int maxTempC, int minPct, int maxPct, double previousPercent = -1)
        {
            int loT = RuntimeCompat.Clamp(minTempC, 25, 85);
            int hiT = RuntimeCompat.Clamp(Math.Max(maxTempC, loT + 8), loT + 8, 100);
            int loP = RuntimeCompat.Clamp(minPct, 0, 100);
            int hiP = RuntimeCompat.Clamp(Math.Max(maxPct, loP), loP, 100);

            double raw;
            if (tempC <= loT) raw = loP;
            else if (tempC >= hiT) raw = hiP;
            else raw = loP + ((tempC - loT) / (hiT - loT)) * (hiP - loP);

            raw = Math.Round(RuntimeCompat.Clamp(raw, 0, 100));
            if (previousPercent >= 0 && Math.Abs(raw - previousPercent) < 3.0)
                return previousPercent;
            return raw;
        }

        public void ApplyPreset(FanPreset preset)
        {
            var d = AppSettings.Shared.Data;
            d.FanPreset = preset;
            var spec = FanPresetSpec.Find(preset);
            if (spec != null)
            {
                d.FanMode = spec.Mode;
                d.FanManualPercent = spec.ManualPercent;
                d.FanCurveMinTempC = spec.MinTempC;
                d.FanCurveMaxTempC = spec.MaxTempC;
                d.FanCurveMinPercent = spec.MinPercent;
                d.FanCurveMaxPercent = spec.MaxPercent;
            }
            AppSettings.Shared.Save();
            EvaluateAndApply(null, forceWrite: true);
            StateChanged?.Invoke();
        }

        public void SetMode(FanControlMode mode)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = mode;
            d.FanPreset = mode == FanControlMode.SystemAuto ? FanPreset.System : FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(null, forceWrite: true);
            StateChanged?.Invoke();
        }

        public void SetManualPercent(int percent)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = FanControlMode.Manual;
            d.FanManualPercent = RuntimeCompat.Clamp(percent, 0, 100);
            d.FanPreset = d.FanManualPercent == 100 ? FanPreset.MaxCool : FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(null, forceWrite: true);
            StateChanged?.Invoke();
        }

        public void SetCurveRange(int minTempC, int maxTempC, int minPct, int maxPct)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = FanControlMode.AutoTemp;
            d.FanCurveMinTempC = RuntimeCompat.Clamp(minTempC, 30, 78);
            d.FanCurveMaxTempC = RuntimeCompat.Clamp(Math.Max(maxTempC, d.FanCurveMinTempC + 8), 45, 98);
            d.FanCurveMinPercent = RuntimeCompat.Clamp(minPct, 10, 95);
            d.FanCurveMaxPercent = RuntimeCompat.Clamp(Math.Max(maxPct, d.FanCurveMinPercent), 20, 100);
            d.FanPreset = FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(null, forceWrite: true);
            StateChanged?.Invoke();
        }

        public void EvaluateAndApply(double? currentTempC, bool forceWrite = false)
        {
            var d = AppSettings.Shared.Data;
            double target;
            lock (_lock)
            {
                target = d.FanMode switch
                {
                    FanControlMode.Manual => RuntimeCompat.Clamp(d.FanManualPercent, 0, 100),
                    FanControlMode.AutoTemp => ComputeCurvePercent(
                        currentTempC ?? 52.0,
                        d.FanCurveMinTempC,
                        d.FanCurveMaxTempC,
                        d.FanCurveMinPercent,
                        d.FanCurveMaxPercent,
                        forceWrite ? -1 : _lastComputedTarget),
                    _ => 0
                };
                _lastComputedTarget = target;
            }

            bool modeChanged = d.FanMode != _lastAppliedMode;
            bool pwmChanged = Math.Abs(target - _lastAppliedPwm) >= 2.0;
            if (forceWrite || modeChanged || (d.FanMode != FanControlMode.SystemAuto && pwmChanged))
            {
                _lastAppliedMode = d.FanMode;
                _lastAppliedPwm = target;
                try
                {
                    if (HardwarePwmWriter != null)
                        ControlledPwmChannels = HardwarePwmWriter(d.FanMode == FanControlMode.SystemAuto, (float)target);
                }
                catch { }
            }

            bool wantActive = d.FanMode == FanControlMode.SystemAuto || target >= 45 || d.FanPreset is FanPreset.Performance or FanPreset.MaxCool;
            if (forceWrite || _lastActiveCoolingPolicy != wantActive)
            {
                _lastActiveCoolingPolicy = wantActive;
                Task.Run(() => ApplyWindowsCoolingPolicy(wantActive));
            }
        }

        private static void ApplyWindowsCoolingPolicy(bool active)
        {
            try
            {
                string val = active ? "1" : "0";
                using var p = Process.Start(new ProcessStartInfo
                {
                    FileName = "powercfg",
                    Arguments = $"/setacvalueindex SCHEME_CURRENT SUB_PROCESSOR SYSCOOLPOL {val}",
                    UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardOutput = true, RedirectStandardError = true
                });
                p?.WaitForExit(1500);
                using var p2 = Process.Start(new ProcessStartInfo
                {
                    FileName = "powercfg",
                    Arguments = "/setactive SCHEME_CURRENT",
                    UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardOutput = true, RedirectStandardError = true
                });
                p2?.WaitForExit(1500);
            }
            catch { }
        }
    }
}
