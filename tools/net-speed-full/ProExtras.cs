using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

namespace Win11NetspeedFull
{
    // MARK: - B2: Lightweight Background Latency / Ping + Packet Loss Monitor

    public sealed class PingTelemetry
    {
        public string Host { get; init; } = "1.1.1.1";
        public bool IsOnline { get; init; } = true;
        public double CurrentMs { get; init; }
        public double AvgMs { get; init; }
        public double JitterMs { get; init; }
        public double PacketLossPercent { get; init; }
    }

    public sealed class PingMonitor : IDisposable
    {
        private readonly object _lock = new();
        private readonly Queue<double?> _recent = new();
        private readonly List<double> _history = new() { 0, 0 };
        private PingTelemetry _latest = new();
        private CancellationTokenSource? _cts;

        public PingTelemetry Latest { get { lock (_lock) return _latest; } }
        public List<double> History { get { lock (_lock) return new List<double>(_history); } }

        public void Start()
        {
            if (_cts != null) return;
            _cts = new CancellationTokenSource();
            var ct = _cts.Token;
            Task.Run(async () =>
            {
                using var pinger = new Ping();
                while (!ct.IsCancellationRequested)
                {
                    string host = AppSettings.Shared.Data.PingHost;
                    if (string.IsNullOrWhiteSpace(host)) host = "1.1.1.1";
                    double? rtt = null;
                    try
                    {
                        var reply = await pinger.SendPingAsync(host, 1400).ConfigureAwait(false);
                        if (reply.Status == IPStatus.Success) rtt = Math.Max(0.5, reply.RoundtripTime);
                    }
                    catch { }

                    lock (_lock)
                    {
                        _recent.Enqueue(rtt);
                        while (_recent.Count > 20) _recent.Dequeue();

                        var okVals = _recent.Where(x => x.HasValue).Select(x => x!.Value).ToList();
                        double loss = _recent.Count > 0 ? (_recent.Count - okVals.Count) * 100.0 / _recent.Count : 0;
                        double avg = okVals.Count > 0 ? okVals.Average() : 0;
                        double jitter = 0;
                        if (okVals.Count >= 2)
                        {
                            double sumDiff = 0;
                            for (int i = 1; i < okVals.Count; i++) sumDiff += Math.Abs(okVals[i] - okVals[i - 1]);
                            jitter = sumDiff / (okVals.Count - 1);
                        }

                        _latest = new PingTelemetry
                        {
                            Host = host,
                            IsOnline = rtt.HasValue,
                            CurrentMs = rtt ?? 0,
                            AvgMs = avg,
                            JitterMs = jitter,
                            PacketLossPercent = loss
                        };
                        _history.Add(rtt ?? 0);
                        if (_history.Count > 48) _history.RemoveAt(0);
                    }

                    try { await Task.Delay(2200, ct).ConfigureAwait(false); }
                    catch { break; }
                }
            }, ct);
        }

        public void Dispose()
        {
            try { _cts?.Cancel(); _cts?.Dispose(); } catch { }
            _cts = null;
        }
    }

    // MARK: - B4: Daily / Weekly / Monthly Data Usage Store + Quota Alert

    public sealed class DailyUsageEntry
    {
        public string DateKey { get; set; } = ""; // yyyy-MM-dd
        public ulong DownBytes { get; set; }
        public ulong UpBytes { get; set; }
        public ulong TotalBytes => DownBytes + UpBytes;
    }

    public sealed class DailyDataUsageStore
    {
        private static string StorePath => System.IO.Path.Combine(AppSettings.AppDataDir, "daily_usage.json");
        private readonly object _lock = new();
        private readonly Dictionary<string, DailyUsageEntry> _byDate = new(StringComparer.Ordinal);
        private DateTime _lastSave = DateTime.MinValue;

        public DailyDataUsageStore() { Load(); }

        public void RecordDelta(ulong deltaDown, ulong deltaUp)
        {
            if (deltaDown == 0 && deltaUp == 0) return;
            string today = DateTime.Now.ToString("yyyy-MM-dd");
            lock (_lock)
            {
                if (!_byDate.TryGetValue(today, out var entry))
                {
                    entry = new DailyUsageEntry { DateKey = today };
                    _byDate[today] = entry;
                }
                entry.DownBytes += deltaDown;
                entry.UpBytes += deltaUp;
            }
            if ((DateTime.UtcNow - _lastSave).TotalSeconds >= 30)
            {
                _lastSave = DateTime.UtcNow;
                Save();
            }
        }

        public List<DailyUsageEntry> GetLast7Days()
        {
            var result = new List<DailyUsageEntry>(7);
            var today = DateTime.Now.Date;
            lock (_lock)
            {
                for (int i = 6; i >= 0; i--)
                {
                    string key = today.AddDays(-i).ToString("yyyy-MM-dd");
                    if (_byDate.TryGetValue(key, out var e))
                        result.Add(new DailyUsageEntry { DateKey = e.DateKey, DownBytes = e.DownBytes, UpBytes = e.UpBytes });
                    else
                        result.Add(new DailyUsageEntry { DateKey = key });
                }
            }
            return result;
        }

        public ulong GetCurrentMonthTotalBytes()
        {
            string prefix = DateTime.Now.ToString("yyyy-MM");
            lock (_lock)
            {
                ulong sum = 0;
                foreach (var kv in _byDate)
                    if (kv.Key.StartsWith(prefix, StringComparison.Ordinal)) sum += kv.Value.TotalBytes;
                return sum;
            }
        }

        public void Save()
        {
            try
            {
                List<DailyUsageEntry> list;
                var cutoff = DateTime.Now.Date.AddDays(-95).ToString("yyyy-MM-dd");
                lock (_lock)
                {
                    list = _byDate.Values
                        .Where(e => string.CompareOrdinal(e.DateKey, cutoff) >= 0)
                        .OrderBy(e => e.DateKey)
                        .ToList();
                }
                File.WriteAllText(StorePath, JsonSerializer.Serialize(list, new JsonSerializerOptions { WriteIndented = true }));
            }
            catch { }
        }

        private void Load()
        {
            try
            {
                if (!File.Exists(StorePath)) return;
                var list = JsonSerializer.Deserialize<List<DailyUsageEntry>>(File.ReadAllText(StorePath));
                if (list == null) return;
                lock (_lock) foreach (var e in list) _byDate[e.DateKey] = e;
            }
            catch { }
        }
    }

    // MARK: - B1: Zero-UAC Admin Silent Startup via Windows Task Scheduler

    public static class TaskSchedulerStartupHelper
    {
        public const string TaskName = "Win11NetspeedFull_AutoStart";

        public static bool IsEnabled()
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "schtasks.exe",
                    Arguments = $"/Query /TN \"{TaskName}\"",
                    CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden,
                    UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true
                };
                using var p = Process.Start(psi);
                if (p == null) return false;
                p.WaitForExit(3000);
                return p.ExitCode == 0;
            }
            catch { return false; }
        }

        public static bool SetEnabled(bool enable)
        {
            try
            {
                string exe = RuntimeCompat.ProcessPath ?? "";
                string args = enable
                    ? $"/Create /TN \"{TaskName}\" /TR \"\\\"{exe}\\\"\" /SC ONLOGON /RL HIGHEST /F"
                    : $"/Delete /TN \"{TaskName}\" /F";
                var psi = new ProcessStartInfo
                {
                    FileName = "schtasks.exe",
                    Arguments = args,
                    CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden,
                    UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true
                };
                using var p = Process.Start(psi);
                if (p == null) return false;
                p.WaitForExit(5000);
                return p.ExitCode == 0;
            }
            catch { return false; }
        }
    }

    // MARK: - B5: Safe Win32 Working Set RAM Trimmer

    public static class RamTrimmer
    {
        [DllImport("psapi.dll", SetLastError = true)]
        private static extern bool EmptyWorkingSet(IntPtr hProcess);

        public static double TrimAllSafeProcesses()
        {
            var res = new SystemResourceSampler();
            var (beforeUsed, _) = res.SampleMemory();
            int selfPid = RuntimeCompat.ProcessId;

            foreach (var p in Process.GetProcesses())
            {
                try
                {
                    if (p.Id <= 4 || p.Id == selfPid) continue;
                    if (SystemSafetyGuard.IsProtectedSystemTarget(p.ProcessName, null, new[] { p.Id })) continue;
                    IntPtr h = NativeWin32.OpenProcess(0x00000100 | 0x00000400 | 0x00000010, false, p.Id); // SET_QUOTA | QUERY_INFO | VM_READ
                    if (h != IntPtr.Zero)
                    {
                        try { EmptyWorkingSet(h); }
                        finally { NativeWin32.CloseHandle(h); }
                    }
                }
                catch { }
                finally { p.Dispose(); }
            }

            Thread.Sleep(120);
            var (afterUsed, _) = res.SampleMemory();
            long freedBytes = (long)beforeUsed - (long)afterUsed;
            return Math.Max(0, freedBytes / (1024.0 * 1024.0));
        }
    }

    // MARK: - B3: Smart Auto-Context Profile Controller (Auto-Game & Auto-Battery)

    public sealed class AutoContextProfileController
    {
        private bool _inAutoGame;
        private bool _inAutoBattery;
        private PowerPlanKind? _savedPlanBeforeGame;
        private PowerPlanKind? _savedPlanBeforeBattery;

        public bool IsAutoGameActive => _inAutoGame;
        public bool IsAutoBatteryActive => _inAutoBattery;

        public void Evaluate(SessionMonitorSnapshot snap, Action<bool>? onAutoGamingBarChanged = null, Action<double>? onAutoIntervalChanged = null)
        {
            var s = AppSettings.Shared.Data;

            // 1. Auto-Game Fullscreen Profile
            bool fullscreenGame = s.AutoGameProfile && Win11ShellHelper.IsFullscreenAppActive() && (snap.Hardware.Fps.IsActive || snap.Hardware.GpuLoadPercent >= 35);
            if (fullscreenGame && !_inAutoGame)
            {
                _inAutoGame = true;
                _savedPlanBeforeGame = WindowsPowerPlanController.GetActivePlan();
                WindowsPowerPlanController.SetPlan(PowerPlanKind.HighPerformance);
                onAutoGamingBarChanged?.Invoke(true);
            }
            else if (!fullscreenGame && _inAutoGame)
            {
                _inAutoGame = false;
                if (_savedPlanBeforeGame.HasValue) WindowsPowerPlanController.SetPlan(_savedPlanBeforeGame.Value);
                _savedPlanBeforeGame = null;
                onAutoGamingBarChanged?.Invoke(false);
            }

            // 2. Auto-Battery Power Saver Profile (laptop unplugged)
            bool onBat = s.AutoBatteryProfile && snap.Battery.HasBattery && !snap.Battery.IsPluggedIn && !_inAutoGame;
            if (onBat && !_inAutoBattery)
            {
                _inAutoBattery = true;
                _savedPlanBeforeBattery = WindowsPowerPlanController.GetActivePlan();
                WindowsPowerPlanController.SetPlan(PowerPlanKind.PowerSaver);
                onAutoIntervalChanged?.Invoke(Math.Max(2.0, s.SamplingInterval));
            }
            else if (!onBat && _inAutoBattery)
            {
                _inAutoBattery = false;
                if (_savedPlanBeforeBattery.HasValue) WindowsPowerPlanController.SetPlan(_savedPlanBeforeBattery.Value);
                _savedPlanBeforeBattery = null;
                onAutoIntervalChanged?.Invoke(s.SamplingInterval);
            }
        }
    }

    // MARK: - A4: Pure Vector SVG Radial Gauge (CPU/GPU Thermal & Health Arc)

    public sealed class SvgRadialGauge : Grid
    {
        private readonly System.Windows.Shapes.Path _trackArc, _valueArc;
        private readonly TextBlock _titleText, _valueText, _subText;

        public SvgRadialGauge(double size = 96)
        {
            Width = size;
            Height = size;
            HorizontalAlignment = HorizontalAlignment.Center;
            VerticalAlignment = VerticalAlignment.Center;

            _trackArc = new System.Windows.Shapes.Path
            {
                StrokeThickness = 7.5,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
            _valueArc = new System.Windows.Shapes.Path
            {
                StrokeThickness = 7.5,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
            Children.Add(_trackArc);
            Children.Add(_valueArc);

            var center = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 4, 0, 0) };
            _titleText = new TextBlock { FontSize = 9.5, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center };
            _valueText = new TextBlock { FontSize = 16.0, FontWeight = FontWeights.Bold, HorizontalAlignment = HorizontalAlignment.Center };
            _subText = new TextBlock { FontSize = 9.2, HorizontalAlignment = HorizontalAlignment.Center };
            center.Children.Add(_titleText);
            center.Children.Add(_valueText);
            center.Children.Add(_subText);
            Children.Add(center);
        }

        public void SetGauge(string title, string value, string sub, double fraction, SolidColorBrush accent, ThemePalette pal)
        {
            double frac = RuntimeCompat.Clamp(fraction, 0.03, 1.0);
            _titleText.Text = title; _titleText.Foreground = pal.TextSecondary;
            _valueText.Text = value; _valueText.Foreground = pal.TextPrimary;
            _subText.Text = sub; _subText.Foreground = accent;

            _trackArc.Stroke = pal.DividerBrush;
            _valueArc.Stroke = accent;

            double r = (Width / 2.0) - 8;
            double cx = Width / 2.0, cy = Height / 2.0;
            // 240-degree sweep from 150° to 390°
            _trackArc.Data = BuildArcGeometry(cx, cy, r, 150, 240);
            _valueArc.Data = BuildArcGeometry(cx, cy, r, 150, 240 * frac);
        }

        private static Geometry BuildArcGeometry(double cx, double cy, double r, double startDeg, double sweepDeg)
        {
            double startRad = startDeg * Math.PI / 180.0;
            double endRad = (startDeg + sweepDeg) * Math.PI / 180.0;
            var p0 = new Point(cx + r * Math.Cos(startRad), cy + r * Math.Sin(startRad));
            var p1 = new Point(cx + r * Math.Cos(endRad), cy + r * Math.Sin(endRad));
            var fig = new PathFigure { StartPoint = p0, IsClosed = false };
            fig.Segments.Add(new ArcSegment(p1, new Size(r, r), 0, sweepDeg > 180.0, SweepDirection.Clockwise, true));
            var geo = new PathGeometry();
            geo.Figures.Add(fig);
            geo.Freeze();
            return geo;
        }
    }

    // MARK: - B4: Sleek 7-Day Daily Data Usage Bar Chart (T2..CN)

    public sealed class DailyUsageBarChart : Border
    {
        private readonly Grid _cols;
        private readonly TextBlock _headerTitle, _monthTotalText;

        public DailyUsageBarChart()
        {
            CornerRadius = new CornerRadius(10);
            Padding = new Thickness(10, 7, 10, 6);
            Margin = new Thickness(2, 2, 2, 5);

            var root = new StackPanel();
            var hdr = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            _headerTitle = new TextBlock { FontSize = 10.4, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _monthTotalText = new TextBlock { FontSize = 10.0, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            hdr.Children.Add(_headerTitle);
            hdr.Children.Add(_monthTotalText);
            root.Children.Add(hdr);

            _cols = new Grid { Height = 64 };
            for (int i = 0; i < 7; i++) _cols.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            root.Children.Add(_cols);
            Child = root;
        }

        public void Render(List<DailyUsageEntry> days, ulong monthBytes, int quotaGb, ThemePalette pal, bool isVi)
        {
            Background = pal.CardBg;
            _headerTitle.Foreground = pal.TextSecondary;
            _headerTitle.Text = isVi ? "Lưu lượng 7 ngày gần nhất" : "Last 7 Days Traffic";

            double monthGb = monthBytes / (1024.0 * 1024.0 * 1024.0);
            bool over = quotaGb > 0 && monthGb >= quotaGb;
            _monthTotalText.Foreground = over ? pal.Red : pal.Cyan;
            _monthTotalText.Text = quotaGb > 0
                ? (isVi ? $"Tháng: {monthGb:F1}/{quotaGb} GB" : $"Month: {monthGb:F1}/{quotaGb} GB")
                : (isVi ? $"Tháng: {monthGb:F1} GB" : $"Month: {monthGb:F1} GB");

            _cols.Children.Clear();
            double maxBytes = Math.Max(100_000_000.0, days.Select(d => (double)d.TotalBytes).DefaultIfEmpty(0).Max());

            for (int i = 0; i < Math.Min(7, days.Count); i++)
            {
                var d = days[i];
                double frac = RuntimeCompat.Clamp(d.TotalBytes / maxBytes, 0.08, 1.0);
                double gb = d.TotalBytes / (1024.0 * 1024.0 * 1024.0);
                bool isToday = i == days.Count - 1;

                string dayLbl = DayShortLabel(d.DateKey, isVi);
                string valLbl = gb >= 1.0 ? $"{gb:F1}G" : $"{d.TotalBytes / (1024.0 * 1024.0):F0}M";

                var col = new Grid();
                col.RowDefinitions.Add(new RowDefinition { Height = new GridLength(14) });
                col.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
                col.RowDefinitions.Add(new RowDefinition { Height = new GridLength(14) });

                var topVal = new TextBlock { Text = valLbl, FontSize = 8.8, Foreground = isToday ? pal.Cyan : pal.TextTertiary, HorizontalAlignment = HorizontalAlignment.Center };
                Grid.SetRow(topVal, 0);
                col.Children.Add(topVal);

                var cTop = isToday ? pal.Cyan.Color : pal.Accent.Color;
                var cBot = isToday ? pal.Teal.Color : Color.FromArgb(140, cTop.R, cTop.G, cTop.B);
                var bar = new Border
                {
                    Width = 18,
                    Height = Math.Max(4, frac * 34),
                    CornerRadius = new CornerRadius(4, 4, 2, 2),
                    VerticalAlignment = VerticalAlignment.Bottom,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Background = new LinearGradientBrush(cTop, cBot, 90)
                };
                Grid.SetRow(bar, 1);
                col.Children.Add(bar);

                var botLbl = new TextBlock { Text = dayLbl, FontSize = 9.2, FontWeight = isToday ? FontWeights.SemiBold : FontWeights.Normal, Foreground = isToday ? pal.TextPrimary : pal.TextSecondary, HorizontalAlignment = HorizontalAlignment.Center };
                Grid.SetRow(botLbl, 2);
                col.Children.Add(botLbl);

                Grid.SetColumn(col, i);
                _cols.Children.Add(col);
            }
        }

        private static string DayShortLabel(string dateKey, bool isVi)
        {
            if (!DateTime.TryParse(dateKey, out var dt)) return dateKey.Length >= 2 ? dateKey[^2..] : dateKey;
            return isVi
                ? dt.DayOfWeek switch
                {
                    DayOfWeek.Monday => "T2", DayOfWeek.Tuesday => "T3", DayOfWeek.Wednesday => "T4",
                    DayOfWeek.Thursday => "T5", DayOfWeek.Friday => "T6", DayOfWeek.Saturday => "T7", _ => "CN"
                }
                : dt.ToString("ddd");
        }
    }
}
