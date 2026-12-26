using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace Win11Netspeed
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

    public sealed class FanUnitReading
    {
        public string Name { get; init; } = "Fan 1";
        public int CurrentRpm { get; init; }
        public int MinRpm { get; init; } = 1000;
        public int MaxRpm { get; init; } = 5200;
        public double Percent => MaxRpm > 0 ? Math.Clamp(CurrentRpm * 100.0 / MaxRpm, 0, 100) : 0;
    }

    public sealed class FanTelemetrySnapshot
    {
        public List<FanUnitReading> Fans { get; init; } = new();
        public double? CpuTempC { get; init; }
        public double? GpuTempC { get; init; }
        public double TargetPercent { get; init; }
        public bool HasHardwareSensors { get; init; }
        public bool HasHardwareWriteControl { get; init; }
        public string SensorSource { get; init; } = "ACPI / Power Policy";
        public string StatusDetail { get; init; } = "";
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
            _ => 0 // Indefinite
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

    /// Native Windows 11 Keep Screen Awake engine using kernel32 SetThreadExecutionState.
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

        public int? RemainingSeconds
        {
            get
            {
                lock (_lock)
                {
                    if (!_isActive) return null;
                    if (!_expiresUtc.HasValue) return null;
                    int rem = (int)Math.Ceiling((_expiresUtc.Value - DateTime.UtcNow).TotalSeconds);
                    return Math.Max(0, rem);
                }
            }
        }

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
                {
                    _expiryTimer = new Timer(_ => CheckExpiry(), null, TimeSpan.FromSeconds(1), TimeSpan.FromSeconds(1));
                }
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
                if (_isActive)
                {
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
                uint flags = keepAwake
                    ? (ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED)
                    : ES_CONTINUOUS;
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
                string timeStr = h > 0 ? $"{h}:{m:D2}:{s:D2}" : $"{m:D2}:{s:D2}";
                return lang == AppLanguage.Vi ? $"Còn {timeStr}" : $"{timeStr} left";
            }
        }
    }

    /// Windows 11 Fan Telemetry & Cooling Curve Engine (LibreHardwareMonitor / OpenHardwareMonitor / ACPI WMI + Power Cooling Policy).
    public sealed class FanControlEngine
    {
        public static readonly FanControlEngine Shared = new();

        private readonly object _lock = new();
        private FanTelemetrySnapshot _latest = new();
        private DateTime _lastHardwarePoll = DateTime.MinValue;
        private int _isPolling;
        private double _lastComputedTarget = -1;
        private bool? _lastActiveCoolingPolicy;

        public event Action? StateChanged;

        private FanControlEngine() { }

        /// Computes smooth fan speed percentage along a linear temperature curve with 1.5°C hysteresis.
        public static double ComputeCurvePercent(double tempC, int minTempC, int maxTempC, int minPct, int maxPct, double previousPercent = -1)
        {
            int loT = Math.Clamp(minTempC, 25, 85);
            int hiT = Math.Clamp(Math.Max(maxTempC, loT + 8), loT + 8, 100);
            int loP = Math.Clamp(minPct, 0, 100);
            int hiP = Math.Clamp(Math.Max(maxPct, loP), loP, 100);

            double raw;
            if (tempC <= loT) raw = loP;
            else if (tempC >= hiT) raw = hiP;
            else raw = loP + ((tempC - loT) / (hiT - loT)) * (hiP - loP);

            raw = Math.Round(Math.Clamp(raw, 0, 100));
            if (previousPercent >= 0 && Math.Abs(raw - previousPercent) < 3.0)
                return previousPercent;
            return raw;
        }

        public FanTelemetrySnapshot GetSnapshot()
        {
            lock (_lock) return _latest;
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
            EvaluateAndApply(forcePolicyWrite: true);
            StateChanged?.Invoke();
        }

        public void SetMode(FanControlMode mode)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = mode;
            d.FanPreset = mode == FanControlMode.SystemAuto ? FanPreset.System : FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(forcePolicyWrite: true);
            StateChanged?.Invoke();
        }

        public void SetManualPercent(int percent)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = FanControlMode.Manual;
            d.FanManualPercent = Math.Clamp(percent, 0, 100);
            d.FanPreset = d.FanManualPercent == 100 ? FanPreset.MaxCool : FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(forcePolicyWrite: true);
            StateChanged?.Invoke();
        }

        public void SetCurveRange(int minTempC, int maxTempC, int minPct, int maxPct)
        {
            var d = AppSettings.Shared.Data;
            d.FanMode = FanControlMode.AutoTemp;
            d.FanCurveMinTempC = Math.Clamp(minTempC, 30, 78);
            d.FanCurveMaxTempC = Math.Clamp(Math.Max(maxTempC, d.FanCurveMinTempC + 8), 45, 98);
            d.FanCurveMinPercent = Math.Clamp(minPct, 10, 95);
            d.FanCurveMaxPercent = Math.Clamp(Math.Max(maxPct, d.FanCurveMinPercent), 20, 100);
            d.FanPreset = FanPreset.Custom;
            AppSettings.Shared.Save();
            EvaluateAndApply(forcePolicyWrite: true);
            StateChanged?.Invoke();
        }

        public void PollIfDue()
        {
            if ((DateTime.UtcNow - _lastHardwarePoll).TotalSeconds < 3.0) return;
            if (Interlocked.CompareExchange(ref _isPolling, 1, 0) != 0) return;
            _lastHardwarePoll = DateTime.UtcNow;

            Task.Run(() =>
            {
                try
                {
                    var probed = ProbeWindowsHardware();
                    lock (_lock) _latest = probed;
                    EvaluateAndApply(forcePolicyWrite: false);
                }
                catch { }
                finally
                {
                    Interlocked.Exchange(ref _isPolling, 0);
                }
            });
        }

        public void EvaluateAndApply(bool forcePolicyWrite)
        {
            var d = AppSettings.Shared.Data;
            double? cpuTemp;
            lock (_lock) cpuTemp = _latest.CpuTempC;

            double targetPct = d.FanMode switch
            {
                FanControlMode.Manual => Math.Clamp(d.FanManualPercent, 0, 100),
                FanControlMode.AutoTemp => ComputeCurvePercent(
                    cpuTemp ?? 52.0,
                    d.FanCurveMinTempC,
                    d.FanCurveMaxTempC,
                    d.FanCurveMinPercent,
                    d.FanCurveMaxPercent,
                    _lastComputedTarget),
                _ => 0
            };
            _lastComputedTarget = targetPct;

            bool wantActiveCooling = d.FanMode == FanControlMode.SystemAuto
                || targetPct >= 45
                || d.FanPreset == FanPreset.Performance
                || d.FanPreset == FanPreset.MaxCool;

            if (forcePolicyWrite || _lastActiveCoolingPolicy != wantActiveCooling)
            {
                _lastActiveCoolingPolicy = wantActiveCooling;
                Task.Run(() => ApplyWindowsCoolingPolicy(wantActiveCooling));
            }

            lock (_lock)
            {
                _latest = new FanTelemetrySnapshot
                {
                    Fans = _latest.Fans,
                    CpuTempC = _latest.CpuTempC,
                    GpuTempC = _latest.GpuTempC,
                    TargetPercent = targetPct,
                    HasHardwareSensors = _latest.HasHardwareSensors,
                    HasHardwareWriteControl = _latest.HasHardwareWriteControl,
                    SensorSource = _latest.SensorSource,
                    StatusDetail = _latest.StatusDetail
                };
            }
        }

        private static void ApplyWindowsCoolingPolicy(bool active)
        {
            try
            {
                // SYSCOOLPOL: 1 = Active (spin up fans before throttling), 0 = Passive (quiet / lower fan)
                string val = active ? "1" : "0";
                using var p = Process.Start(new ProcessStartInfo
                {
                    FileName = "powercfg",
                    Arguments = $"/setacvalueindex SCHEME_CURRENT SUB_PROCESSOR SYSCOOLPOL {val}",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                });
                p?.WaitForExit(1500);
                using var p2 = Process.Start(new ProcessStartInfo
                {
                    FileName = "powercfg",
                    Arguments = "/setactive SCHEME_CURRENT",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                });
                p2?.WaitForExit(1500);
            }
            catch { }
        }

        private static FanTelemetrySnapshot ProbeWindowsHardware()
        {
            var fans = new List<FanUnitReading>();
            double? cpuTemp = null;
            double? gpuTemp = null;
            string source = "ACPI / Windows Power Policy";

            try
            {
                // Query LibreHardwareMonitor / OpenHardwareMonitor WMI first (if installed), then ACPI ThermalZone + Win32_Fan
                const string psScript = @"
$ErrorActionPreference='SilentlyContinue'
$found=$false
foreach ($ns in @('root\LibreHardwareMonitor','root\OpenHardwareMonitor')) {
  $s = Get-CimInstance -Namespace $ns -ClassName Sensor
  if ($s) {
    $found=$true
    Write-Output ('SRC|' + $ns)
    foreach ($x in $s) {
      if ($x.SensorType -eq 'Fan' -and $x.Value -ne $null) {
        Write-Output ('FAN|' + $x.Name + '|' + [int]$x.Value + '|5200')
      } elseif ($x.SensorType -eq 'Temperature' -and $x.Value -gt 10 -and $x.Value -lt 125) {
        if ($x.Name -match 'CPU|Core|Package|Tctl|Tdie') { Write-Output ('CPUT|' + [math]::Round($x.Value,1)) }
        elseif ($x.Name -match 'GPU') { Write-Output ('GPUT|' + [math]::Round($x.Value,1)) }
      }
    }
    break
  }
}
if (-not $found) {
  $tz = Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature
  foreach ($z in $tz) {
    $c = [math]::Round(($z.CurrentTemperature / 10.0) - 273.15, 1)
    if ($c -gt 15 -and $c -lt 120) { Write-Output ('CPUT|' + $c); break }
  }
  $wf = Get-CimInstance -ClassName Win32_Fan
  foreach ($f in $wf) {
    if ($f.DesiredSpeed -gt 0) { Write-Output ('FAN|' + $f.Name + '|' + $f.DesiredSpeed + '|5000') }
  }
}";
                using var p = Process.Start(new ProcessStartInfo
                {
                    FileName = "powershell",
                    Arguments = $"-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \"{psScript.Replace("\"", "\\\"")}\"",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true
                });
                if (p != null)
                {
                    string output = p.StandardOutput.ReadToEnd();
                    p.WaitForExit(2500);
                    foreach (var raw in output.Split('\n'))
                    {
                        var line = raw.Trim();
                        if (string.IsNullOrEmpty(line)) continue;
                        var parts = line.Split('|');
                        if (parts[0] == "SRC" && parts.Length >= 2)
                            source = parts[1].Contains("Libre", StringComparison.OrdinalIgnoreCase) ? "LibreHardwareMonitor WMI" : "OpenHardwareMonitor WMI";
                        else if (parts[0] == "FAN" && parts.Length >= 4 && int.TryParse(parts[2], out int rpm) && int.TryParse(parts[3], out int maxRpm))
                            fans.Add(new FanUnitReading { Name = parts[1], CurrentRpm = Math.Max(0, rpm), MinRpm = 800, MaxRpm = Math.Max(rpm + 400, maxRpm) });
                        else if (parts[0] == "CPUT" && parts.Length >= 2 && !cpuTemp.HasValue && double.TryParse(parts[1], NumberStyles.Float, CultureInfo.InvariantCulture, out double ct))
                            cpuTemp = ct;
                        else if (parts[0] == "GPUT" && parts.Length >= 2 && !gpuTemp.HasValue && double.TryParse(parts[1], NumberStyles.Float, CultureInfo.InvariantCulture, out double gt))
                            gpuTemp = gt;
                    }
                }
            }
            catch { }

            bool hasSensors = fans.Count > 0 || cpuTemp.HasValue;
            return new FanTelemetrySnapshot
            {
                Fans = fans,
                CpuTempC = cpuTemp,
                GpuTempC = gpuTemp,
                HasHardwareSensors = hasSensors,
                HasHardwareWriteControl = source.Contains("HardwareMonitor", StringComparison.OrdinalIgnoreCase),
                SensorSource = source,
                StatusDetail = hasSensors ? source : "Windows Power Cooling Policy (SYSCOOLPOL)"
            };
        }
    }
}
