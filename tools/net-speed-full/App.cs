using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using WinForms = System.Windows.Forms;

namespace Win11NetspeedFull
{
    public static class Program
    {
        private static Mutex? _singleInstanceMutex;

        [STAThread]
        public static int Main(string[] args)
        {
#if NETFRAMEWORK
            Net48Bootstrap.Install();
#endif
            return RunMain(args);
        }

        [MethodImpl(MethodImplOptions.NoInlining)]
        private static int RunMain(string[] args)
        {
            if (args.Any(a => a.Equals("--selftest", StringComparison.OrdinalIgnoreCase)))
            {
                string? outFile = null;
                int outIdx = Array.FindIndex(args, a => a.Equals("--selftest-out", StringComparison.OrdinalIgnoreCase));
                if (outIdx >= 0 && outIdx + 1 < args.Length) outFile = args[outIdx + 1];
                return RunSelfTest(outFile);
            }

            int capIdx = Array.FindIndex(args, a => a.Equals("--capture-screenshots", StringComparison.OrdinalIgnoreCase));
            if (capIdx >= 0)
            {
                string outDir = (capIdx + 1 < args.Length) ? args[capIdx + 1] : Path.Combine(Environment.CurrentDirectory, "screenshots");
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                int code = 0;
                app.Startup += (_, _) =>
                {
                    try { ScreenshotCapture.CaptureAll(outDir); }
                    catch (Exception ex) { Console.Error.WriteLine(ex); code = 1; }
                    finally { app.Shutdown(code); }
                };
                return app.Run();
            }

            _singleInstanceMutex = new Mutex(true, @"Local\com.trisanghy.win11netspeed.full.singleton", out bool createdNew);
            if (!createdNew) return 0;

            try
            {
                var app = new Win11NetspeedFullApp();
                return app.Run();
            }
            finally
            {
                try { _singleInstanceMutex?.ReleaseMutex(); _singleInstanceMutex?.Dispose(); } catch { }
            }
        }

        private static int RunSelfTest(string? outFile)
        {
            var lines = new List<string>();
            void Log(string s) { lines.Add(s); Console.WriteLine(s); }

            void Assert(bool cond, string msg)
            {
                if (!cond) throw new InvalidOperationException($"SELFTEST FAILED: {msg}");
            }

            try
            {
                Log($"Win11Netspeed Full v{AppUpdater.CurrentVersion} ({RuntimeCompat.BuildFlavorLabel}) Self-Test Starting...");

                // 1. Formatters
                Assert(SpeedFormatter.CompactRate(0) == "0 B/s", "CompactRate(0)");
                Assert(SpeedFormatter.CompactRate(1048576).Contains("MB/s"), "CompactRate(1MB/s)");
                Assert(SpeedFormatter.ClockMHz(5200).Contains("GHz"), "ClockMHz(5200)");
                Assert(SpeedFormatter.ClockMHz(850).Contains("MHz"), "ClockMHz(850)");
                Assert(SpeedFormatter.DataSize(1073741824).Contains("GB"), "DataSize(1GB)");
                Assert(SpeedFormatter.MenuBarValue(1250000, SpeedUnit.Mbps, false).Contains("Mbps"), "MenuBar Mbps");
                Assert(SpeedFormatter.MenuBarValue(1_000_000, SpeedUnit.MBs, true) == "1.00", "MenuBar hideUnit");
                Log("[OK] SpeedFormatter & ClockMHz verified.");

                // 2. All 9 Themes
                foreach (var theme in RuntimeCompat.GetEnumValues<AppTheme>())
                {
                    var p = ThemePalette.Resolve(theme);
                    Assert(p.WindowBg != null && p.Accent != null && p.CardBg != null, $"Theme {theme}");
                }
                Log($"[OK] All {RuntimeCompat.GetEnumValues<AppTheme>().Length} themes resolved.");

                // 3. All 11 Languages + all L10n keys + all 9 MonitorTabs
                var langs = RuntimeCompat.GetEnumValues<AppLanguage>();
                var keys = RuntimeCompat.GetEnumValues<L10nKey>();
                foreach (var lang in langs)
                {
                    foreach (var key in keys)
                    {
                        var val = L10n.S(key, lang);
                        Assert(!string.IsNullOrWhiteSpace(val), $"Missing L10n {lang}.{key}");
                    }
                }
                foreach (var tab in RuntimeCompat.GetEnumValues<MonitorTab>())
                {
                    var k = L10n.TabKey(tab);
                    Assert(!string.IsNullOrWhiteSpace(L10n.S(k, AppLanguage.Vi)), $"TabKey {tab}");
                }
                Log($"[OK] All {langs.Length} languages x {keys.Length} keys & {RuntimeCompat.GetEnumValues<MonitorTab>().Length} tabs verified.");

                // 4. SystemSafetyGuard & Firewall Rule Builder
                Assert(SystemSafetyGuard.IsProtectedSystemTarget("csrss", @"C:\Windows\System32\csrss.exe", new[] { 400 }), "csrss protected");
                Assert(SystemSafetyGuard.IsProtectedSystemTarget("Win11NetspeedFull", RuntimeCompat.ProcessPath, new[] { RuntimeCompat.ProcessId }), "self protected");
                Assert(!SystemSafetyGuard.IsProtectedSystemTarget("Discord", @"C:\Users\Demo\AppData\Local\Discord\Discord.exe", new[] { 99999 }), "Discord allowed");

                string ruleBase = AppNetworkBlocker.MakeRuleBaseName(@"C:\Apps\DemoApp.exe");
                Assert(ruleBase.StartsWith("Win11NetspeedFull_Block_"), "Rule prefix");
                string addCmd = AppNetworkBlocker.BuildFirewallAddCommands(ruleBase, @"C:\Apps\DemoApp.exe");
                Assert(addCmd.Contains("dir=out action=block") && addCmd.Contains("dir=in action=block"), "Firewall add cmd");
                string delCmd = AppNetworkBlocker.BuildFirewallDeleteCommands(ruleBase);
                Assert(delCmd.Contains($"{ruleBase}_OUT") && delCmd.Contains($"{ruleBase}_IN"), "Firewall del cmd");
                Log("[OK] SystemSafetyGuard & WFP Firewall command generator verified.");

                // 5. Version comparator & Showcase catalog
                Assert(AppUpdater.CompareVersions("2.2.0", "2.1.0") > 0, "2.2.0 > 2.1.0");
                Assert(AppUpdater.CompareVersions("2.2.0", "2.2.0") == 0, "2.2.0 == 2.2.0");
                Assert(AppUpdater.CompareVersions("2.0.0", "2.2.0") < 0, "2.0.0 < 2.2.0");
                Assert(FanPresetSpec.BuiltIn.Length == 5, "5 built-in fan presets");
                Assert(FanControlEngine.ComputeCurvePercent(40, 45, 82, 30, 90) == 30, "fan curve low clamp");
                Assert(FanControlEngine.ComputeCurvePercent(85, 45, 82, 30, 90) == 90, "fan curve high clamp");
                Assert(KeepAwakePreset.Min15.DurationSeconds() == 900, "15m awake preset");
                Assert(KeepAwakePreset.Indefinite.DurationSeconds() == 0, "indefinite awake preset");
                Assert(ShowcaseApp.Catalog.Length == 5, "5 showcase apps");
                Log("[OK] AppUpdater v2.2.0, Fan/Awake & 5-app Showcase catalog verified.");

                // 6. Live Windows Telemetry Samplers (Network, CPU/RAM, Battery, Hardware, Connections, PowerPlan)
                var net = new SystemNetworkMonitor();
                _ = net.Sample();
                Thread.Sleep(150);
                var netSample = net.Sample();
                Assert(netSample.DownBps >= 0 && netSample.UpBps >= 0, "Network sample non-negative");

                var res = new SystemResourceSampler();
                _ = res.SampleCpuPercent();
                Thread.Sleep(150);
                double cpuPct = res.SampleCpuPercent();
                var (ramUsed, ramTotal) = res.SampleMemory();
                Assert(cpuPct >= 0 && cpuPct <= 100, "CPU % range");
                Assert(ramTotal > 0 && ramUsed <= ramTotal, "RAM range");

                var bat = BatteryMonitor.Read();
                Assert(bat.Percent >= 0 && bat.Percent <= 100, "Battery range");

                using var hwMon = new HardwareSensorMonitor();
                double ramPct = ramUsed * 100.0 / Math.Max(1UL, ramTotal);
                var hw = hwMon.Sample(new FpsTelemetry(), ramPct);
                Assert(hw.Partitions.Count >= 1, "At least 1 disk partition");

                var conns = NetworkConnectionsReader.ReadAll(40);
                Assert(conns != null, "Connections reader non-null");

                var plan = WindowsPowerPlanController.GetActivePlan();
                Log($"[OK] Live Win32 telemetry: CPU={cpuPct:F1}%, RAM={SpeedFormatter.DataSize(ramUsed)}/{SpeedFormatter.DataSize(ramTotal)}, Drives={hw.Partitions.Count}, Sockets={conns!.Count}, Plan={plan}, Battery={bat.Percent}%");

                // 7. All 37 pure vector SVG icons + v2.1.0 ProExtras widgets verified
                foreach (var ico in RuntimeCompat.GetEnumValues<SvgIcon>())
                {
                    var el = SvgIcons.Create(ico, System.Windows.Media.Brushes.White, 14);
                    Assert(el != null, $"SvgIcon {ico}");
                }
                var dailyStore = new DailyDataUsageStore();
                Assert(dailyStore.GetLast7Days().Count == 7, "DailyDataUsageStore 7 days");
                var gauge = new SvgRadialGauge(86);
                Assert(gauge != null, "SvgRadialGauge");
                Log($"[OK] All {RuntimeCompat.GetEnumValues<SvgIcon>().Length} vector SVG icons & v2.1.0 ProExtras verified.");

                // 8. SessionMonitorEngine + CSV Export check (wait cleanly for initial poll)
                using var engine = new SessionMonitorEngine();
                engine.StartOrResetSession(restorePersisted: false, clearDisk: false);
                var sw = Stopwatch.StartNew();
                while (!engine.GetSnapshot().HasInitialized && sw.ElapsedMilliseconds < 3500)
                    Thread.Sleep(50);
                string csvPath = engine.ExportCsvToDocuments();
                Assert(File.Exists(csvPath), "CSV exported");
                string csvHead = File.ReadLines(csvPath).FirstOrDefault() ?? "";
                Assert(csvHead.Contains("CPU_Temp_C") && csvHead.Contains("FPS") && csvHead.Contains("Fan_RPM"), "CSV header");
                try { File.Delete(csvPath); } catch { }
                Log("[OK] SessionMonitorEngine & CSV export verified.");

                Log("SELFTEST_OK");
                if (!string.IsNullOrEmpty(outFile))
                    File.WriteAllLines(outFile, lines);
                return 0;
            }
            catch (Exception ex)
            {
                Log($"[ERROR] {ex}");
                if (!string.IsNullOrEmpty(outFile))
                    try { File.WriteAllLines(outFile, lines); } catch { }
                return 1;
            }
        }
    }

    public sealed class Win11NetspeedFullApp : Application
    {
        private const int HotkeyIdToggleOverlay = 0x574E;

        private readonly SessionMonitorEngine _engine = new();
        private readonly AutoContextProfileController _autoProfile = new();
        private readonly Dictionary<MonitorTab, PinnedTabHudWindow> _pinnedHuds = new();

        private TaskbarSpeedStripWindow _taskbarStrip = null!;
        private MonitorPopupWindow _popup = null!;
        private DesktopWidgetWindow _widget = null!;
        private GamingOverlayBarWindow _gamingBar = null!;
        private SettingsWindow _settings = null!;
        private WinForms.NotifyIcon _trayIcon = null!;
        private DispatcherTimer _pollTimer = null!;
        private HwndSource? _hotkeySource;
        private DateTime _lastOverheatToast = DateTime.MinValue;
        private bool _autoShowGamingBar;

        public Win11NetspeedFullApp()
        {
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            Startup += OnAppStartup;
            Exit += OnAppExit;
        }

        private void OnAppStartup(object sender, StartupEventArgs e)
        {
            _taskbarStrip = new TaskbarSpeedStripWindow();
            _popup = new MonitorPopupWindow();
            _widget = new DesktopWidgetWindow();
            _gamingBar = new GamingOverlayBarWindow();
            _settings = new SettingsWindow();

            WireEvents();
            SetupTrayIcon();

            // Always run engine in Full edition so Taskbar Pro, Pinned HUDs, Gaming Bar, and Alerts stay live.
            bool restore = AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch;
            _engine.StartOrResetSession(restorePersisted: restore, clearDisk: false, onUpdate: OnSnapshotUpdated);

            if (AppSettings.Shared.Data.ShowTaskbarStrip)
            {
                _taskbarStrip.Show();
                _taskbarStrip.SyncPositionToWin11Taskbar(forceTopmost: true);
            }

            RegisterGlobalHotkey();
            SyncDesktopWidget();
            SyncPinnedTabs();
            SyncGamingBar();

            _pollTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(RuntimeCompat.Clamp(AppSettings.Shared.Data.SamplingInterval, 0.5, 5.0)) };
            _pollTimer.Tick += (_, _) => _engine.PollIfActive(OnSnapshotUpdated);
            _pollTimer.Start();
        }

        private void WireEvents()
        {
            _taskbarStrip.ClickedToToggleMonitor += ToggleMonitorPopup;
            _taskbarStrip.RightClicked += () => ShowTrayContextMenuAtCursor();

            _popup.TogglePinTabRequested += TogglePinTab;
            _popup.ExportCsvRequested += ExportCsvAndNotify;
            _popup.ToggleWidgetRequested += () =>
            {
                var s = AppSettings.Shared.Data;
                s.ShowDesktopWidget = !s.ShowDesktopWidget;
                AppSettings.Shared.Save();
                SyncDesktopWidget();
                _popup.ApplyThemeAndChrome();
                _settings.RebuildControls();
            };
            _popup.OpenSettingsRequested += ShowSettingsWindow;
            _popup.ResetSessionRequested += () => _engine.StartOrResetSession(restorePersisted: false, clearDisk: true, onUpdate: OnSnapshotUpdated);
            _popup.HideRequested += () => _popup.Hide();
            _popup.QuickCloseAppRequested += target =>
            {
                AppTerminator.TerminateAll(target, () =>
                {
                    _engine.RemoveClosedApp(target.Key);
                    OnSnapshotUpdated();
                });
            };
            _popup.BlockAppRequested += target =>
            {
                AppNetworkBlocker.Shared.Block(target, ok =>
                {
                    if (ok) OnSnapshotUpdated();
                });
            };
            _popup.UnblockAppRequested += key =>
            {
                AppNetworkBlocker.Shared.Unblock(key, ok =>
                {
                    if (ok) OnSnapshotUpdated();
                });
            };
            _popup.KillConnectionRequested += conn =>
            {
                if (NetworkConnectionsReader.CloseTcpConnection(conn))
                    _engine.PollIfActive(OnSnapshotUpdated);
            };
            _popup.BlockConnectionAppRequested += conn =>
            {
                if (string.IsNullOrEmpty(conn.ExePath)) return;
                string exePath = conn.ExePath!;
                var target = new AppTarget { Key = exePath.ToLowerInvariant(), DisplayName = conn.AppName, ExePath = exePath, Pids = new() { conn.Pid } };
                AppNetworkBlocker.Shared.Block(target, ok => { if (ok) OnSnapshotUpdated(); });
            };
            _popup.TrimRamRequested += onDone =>
            {
                System.Threading.Tasks.Task.Run(() =>
                {
                    double freed = RamTrimmer.TrimAllSafeProcesses();
                    Dispatcher.BeginInvoke(() => { onDone(freed); _engine.PollIfActive(OnSnapshotUpdated); });
                });
            };
            _popup.SetPowerPlanRequested += plan =>
            {
                if (WindowsPowerPlanController.SetPlan(plan))
                    _engine.PollIfActive(OnSnapshotUpdated);
            };

            GlobalSystemHotkeyManager.Shared.TogglePopupTriggered += ToggleMonitorPopup;
            GlobalSystemHotkeyManager.Shared.TrimRamTriggered += GlobalSystemHotkeyManager.TrimWorkingSetsBackground;
            GlobalSystemHotkeyManager.Shared.ToggleOverlayTriggered += () =>
            {
                AppSettings.Shared.Data.PinnedOverlayClickThrough = !AppSettings.Shared.Data.PinnedOverlayClickThrough;
                AppSettings.Shared.Save();
                SyncPinnedTabs();
                SyncGamingBar();
                _settings.RebuildControls();
            };
            GlobalSystemHotkeyManager.Shared.Start();

            _gamingBar.OpenMainMonitorRequested += ToggleMonitorPopup;
            _gamingBar.CloseRequested += () =>
            {
                AppSettings.Shared.Data.ShowGamingBar = false;
                _autoShowGamingBar = false;
                AppSettings.Shared.Save();
                SyncGamingBar();
                _settings.RebuildControls();
            };

            _widget.OpenMonitorRequested += ToggleMonitorPopup;
            _widget.CloseWidgetRequested += () =>
            {
                AppSettings.Shared.Data.ShowDesktopWidget = false;
                AppSettings.Shared.Save();
                SyncDesktopWidget();
                _popup.ApplyThemeAndChrome();
                _settings.RebuildControls();
            };

            _settings.SettingsChanged += () =>
            {
                if (AppSettings.Shared.Data.ShowTaskbarStrip)
                {
                    if (!_taskbarStrip.IsVisible) _taskbarStrip.Show();
                    _taskbarStrip.SyncPositionToWin11Taskbar(forceTopmost: true);
                }
                else
                {
                    if (_taskbarStrip.IsVisible) _taskbarStrip.Hide();
                }
                _taskbarStrip.UpdateMetrics(_engine.GetSnapshot());
            };
            _settings.PinnedTabsChanged += () =>
            {
                SyncPinnedTabs();
                SyncGamingBar();
                _popup.ApplyThemeAndChrome();
                RebuildTrayMenu();
            };
            _settings.SamplingIntervalChanged += () =>
            {
                _pollTimer.Interval = TimeSpan.FromSeconds(RuntimeCompat.Clamp(AppSettings.Shared.Data.SamplingInterval, 0.5, 5.0));
            };
            _settings.TrackingModeChanged += () =>
            {
                bool restore = AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch;
                _engine.StartOrResetSession(restorePersisted: restore, clearDisk: false, onUpdate: OnSnapshotUpdated);
            };
            _settings.ClearLogNowRequested += () => _engine.StartOrResetSession(restorePersisted: false, clearDisk: true, onUpdate: OnSnapshotUpdated);
            _settings.ExportCsvRequested += ExportCsvAndNotify;
            _settings.ThemeOrLanguageChanged += () =>
            {
                _taskbarStrip.ApplyTaskbarColors();
                _popup.ApplyThemeAndChrome();
                _widget.ApplyTheme();
                _gamingBar.ApplyThemeAndOverlaySettings();
                foreach (var hud in _pinnedHuds.Values) hud.ApplyThemeAndOverlaySettings();
                RebuildTrayMenu();
            };
            _settings.MonitorPinChanged += () => _popup.ApplyWindowLevel();
            _settings.WidgetChanged += () => { SyncDesktopWidget(); _popup.ApplyThemeAndChrome(); };

            AppUpdater.Shared.StateChanged += () => _settings.RebuildControls();
            AppNetworkBlocker.Shared.BlockedListChanged += () => OnSnapshotUpdated();
        }

        private void RegisterGlobalHotkey()
        {
            void Attach()
            {
                try
                {
                    var hwnd = new WindowInteropHelper(_taskbarStrip).EnsureHandle();
                    _hotkeySource = HwndSource.FromHwnd(hwnd);
                    _hotkeySource?.AddHook(HotkeyWndProc);
                    Win11ShellHelper.RegisterHotKey(hwnd, HotkeyIdToggleOverlay, Win11ShellHelper.MOD_CONTROL | Win11ShellHelper.MOD_SHIFT, Win11ShellHelper.VK_O);
                }
                catch { }
            }

            if (_taskbarStrip.IsLoaded) Attach();
            else _taskbarStrip.SourceInitialized += (_, _) => Attach();
        }

        private IntPtr HotkeyWndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == Win11ShellHelper.WM_HOTKEY && wParam.ToInt32() == HotkeyIdToggleOverlay)
            {
                var s = AppSettings.Shared.Data;
                s.PinnedOverlayClickThrough = !s.PinnedOverlayClickThrough;
                AppSettings.Shared.Save();
                _gamingBar.ApplyThemeAndOverlaySettings();
                foreach (var hud in _pinnedHuds.Values) hud.ApplyThemeAndOverlaySettings();
                _settings.RebuildControls();
                RebuildTrayMenu();

                string stateTxt = s.PinnedOverlayClickThrough ? "Gaming Click-Through ON" : "Interactive Mode ON";
                ShowBalloon("Win11Netspeed Full · Ctrl+Shift+O", stateTxt, WinForms.ToolTipIcon.Info);
                handled = true;
            }
            return IntPtr.Zero;
        }

        private void ToggleMonitorPopup()
        {
            if (_popup.IsVisible)
            {
                _popup.Hide();
                return;
            }

            if (AppSettings.Shared.Data.TrackingMode == TrackingMode.SincePopupOpen)
                _engine.StartOrResetSession(restorePersisted: false, clearDisk: false, onUpdate: OnSnapshotUpdated);

            _popup.ApplyThemeAndChrome();
            _popup.ForceUpdateSnapshot(_engine.GetSnapshot());
            _popup.AnchorAboveTaskbarStrip(_taskbarStrip.IsVisible ? _taskbarStrip : null);
            _popup.Show();
            _popup.Activate();
        }

        private void ShowSettingsWindow()
        {
            _settings.RebuildControls();
            if (!_settings.IsVisible) _settings.Show();
            _settings.Activate();
        }

        private void TogglePinTab(MonitorTab tab)
        {
            var s = AppSettings.Shared.Data;
            if (s.PinnedTabs.Contains(tab)) s.PinnedTabs.Remove(tab);
            else s.PinnedTabs.Add(tab);
            AppSettings.Shared.Save();
            SyncPinnedTabs();
            _popup.ApplyThemeAndChrome();
            _settings.RebuildControls();
            RebuildTrayMenu();
        }

        private void SyncGamingBar()
        {
            var s = AppSettings.Shared.Data;
            bool shouldShow = s.ShowGamingBar || _autoShowGamingBar || (s.OverlayStyle == PinnedOverlayStyle.SingleLineGamingBar && s.PinnedTabs.Count > 0);
            if (shouldShow)
            {
                _gamingBar.ApplyThemeAndOverlaySettings();
                _gamingBar.UpdateSnapshot(_engine.GetSnapshot());
                if (!_gamingBar.IsVisible) _gamingBar.Show();
            }
            else if (_gamingBar.IsVisible)
            {
                _gamingBar.Hide();
            }
        }

        private void SyncPinnedTabs()
        {
            var s = AppSettings.Shared.Data;
            var wanted = s.OverlayStyle == PinnedOverlayStyle.SingleLineGamingBar
                ? new HashSet<MonitorTab>()
                : new HashSet<MonitorTab>(s.PinnedTabs);

            foreach (var existing in _pinnedHuds.Keys.ToList())
            {
                if (!wanted.Contains(existing))
                {
                    try { _pinnedHuds[existing].Close(); } catch { }
                    _pinnedHuds.Remove(existing);
                }
            }

            var snap = _engine.GetSnapshot();
            foreach (var tab in wanted)
            {
                if (!_pinnedHuds.TryGetValue(tab, out var hud))
                {
                    hud = new PinnedTabHudWindow(tab);
                    hud.UnpinRequested += t => TogglePinTab(t);
                    hud.OpenMainTabRequested += t =>
                    {
                        _popup.SelectTab(t);
                        if (!_popup.IsVisible) ToggleMonitorPopup();
                        else _popup.Activate();
                    };
                    _pinnedHuds[tab] = hud;
                    hud.Show();
                }
                hud.ApplyThemeAndOverlaySettings();
                hud.UpdateSnapshot(snap);
            }
        }

        private void SyncDesktopWidget()
        {
            if (AppSettings.Shared.Data.ShowDesktopWidget)
            {
                _widget.ApplyTheme();
                _widget.UpdateMetrics(_engine.GetSnapshot());
                if (!_widget.IsVisible) _widget.Show();
            }
            else
            {
                if (_widget.IsVisible) _widget.Hide();
            }
        }

        private void OnSnapshotUpdated()
        {
            var snap = _engine.GetSnapshot();
            if (_taskbarStrip.IsVisible) _taskbarStrip.UpdateMetrics(snap);
            if (_popup.IsVisible) _popup.UpdateSnapshot(snap);
            if (_widget.IsVisible) _widget.UpdateMetrics(snap);
            if (_gamingBar.IsVisible) _gamingBar.UpdateSnapshot(snap);
            foreach (var hud in _pinnedHuds.Values)
            {
                if (hud.IsVisible) hud.UpdateSnapshot(snap);
            }

            // B3: Smart Auto-Context Profiles (Auto-Game Fullscreen + Auto-Battery Saver)
            _autoProfile.Evaluate(snap,
                onAutoGamingBarChanged: enable =>
                {
                    _autoShowGamingBar = enable;
                    if (enable) AppSettings.Shared.Data.PinnedOverlayClickThrough = true;
                    SyncGamingBar();
                },
                onAutoIntervalChanged: sec =>
                {
                    _pollTimer.Interval = TimeSpan.FromSeconds(RuntimeCompat.Clamp(sec, 0.5, 5.0));
                });

            if (AppSettings.Shared.Data.EnableOverheatAlerts && snap.Hardware.HasOverheatAlert)
            {
                if ((DateTime.UtcNow - _lastOverheatToast).TotalSeconds >= 60)
                {
                    _lastOverheatToast = DateTime.UtcNow;
                    ShowBalloon(L10n.S(L10nKey.OverheatWarning), snap.Hardware.AlertSummary, WinForms.ToolTipIcon.Warning);
                }
            }
        }

        private void ExportCsvAndNotify()
        {
            try
            {
                string file = _engine.ExportCsvToDocuments();
                ShowBalloon(L10n.S(L10nKey.ExportCsv), Path.GetFileName(file), WinForms.ToolTipIcon.Info);
                try { Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{file}\"") { UseShellExecute = true }); } catch { }
            }
            catch (Exception ex)
            {
                ShowBalloon("CSV Export Error", ex.Message, WinForms.ToolTipIcon.Error);
            }
        }

        private void SetupTrayIcon()
        {
            Icon appIcon;
            try { appIcon = Icon.ExtractAssociatedIcon(RuntimeCompat.ProcessPath ?? "") ?? SystemIcons.Application; }
            catch { appIcon = SystemIcons.Application; }

            _trayIcon = new WinForms.NotifyIcon
            {
                Icon = appIcon,
                Text = $"Win11Netspeed Full v{AppUpdater.CurrentVersion}",
                Visible = true
            };
            _trayIcon.MouseClick += (_, ev) =>
            {
                if (ev.Button == WinForms.MouseButtons.Left)
                    Dispatcher.BeginInvoke(ToggleMonitorPopup);
            };
            RebuildTrayMenu();
        }

        private void RebuildTrayMenu()
        {
            if (_trayIcon == null) return;
            var menu = new WinForms.ContextMenuStrip();
            var s = AppSettings.Shared.Data;

            var openItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.OpenMonitor));
            openItem.Click += (_, _) => Dispatcher.BeginInvoke(ToggleMonitorPopup);
            menu.Items.Add(openItem);

            // Submenu: Quick Pin / Unpin any of the 9 tabs
            var pinMenu = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.PinnedTabsSection));
            foreach (var tab in RuntimeCompat.GetEnumValues<MonitorTab>())
            {
                var captured = tab;
                var tItem = new WinForms.ToolStripMenuItem(L10n.S(L10n.TabKey(captured)))
                {
                    Checked = s.PinnedTabs.Contains(captured)
                };
                tItem.Click += (_, _) => Dispatcher.BeginInvoke(() => TogglePinTab(captured));
                pinMenu.DropDownItems.Add(tItem);
            }
            pinMenu.DropDownItems.Add(new WinForms.ToolStripSeparator());
            var ctItem = new WinForms.ToolStripMenuItem($"{L10n.S(L10nKey.ClickThroughOverlay)} (Ctrl+Shift+O)")
            {
                Checked = s.PinnedOverlayClickThrough
            };
            ctItem.Click += (_, _) => Dispatcher.BeginInvoke(() =>
            {
                s.PinnedOverlayClickThrough = !s.PinnedOverlayClickThrough;
                AppSettings.Shared.Save();
                foreach (var hud in _pinnedHuds.Values) hud.ApplyThemeAndOverlaySettings();
                _settings.RebuildControls();
                RebuildTrayMenu();
            });
            pinMenu.DropDownItems.Add(ctItem);
            menu.Items.Add(pinMenu);

            var widgetItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.DesktopWidget)) { Checked = s.ShowDesktopWidget };
            widgetItem.Click += (_, _) => Dispatcher.BeginInvoke(() =>
            {
                s.ShowDesktopWidget = !s.ShowDesktopWidget;
                AppSettings.Shared.Save();
                SyncDesktopWidget();
                _settings.RebuildControls();
                RebuildTrayMenu();
            });
            menu.Items.Add(widgetItem);

            var csvItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.ExportCsv));
            csvItem.Click += (_, _) => Dispatcher.BeginInvoke(ExportCsvAndNotify);
            menu.Items.Add(csvItem);

            var settingsItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.Settings));
            settingsItem.Click += (_, _) => Dispatcher.BeginInvoke(ShowSettingsWindow);
            menu.Items.Add(settingsItem);

            menu.Items.Add(new WinForms.ToolStripSeparator());

            var quitItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.Quit));
            quitItem.Click += (_, _) => Dispatcher.BeginInvoke(new Action(() => Shutdown()));
            menu.Items.Add(quitItem);

            _trayIcon.ContextMenuStrip = menu;
        }

        private void ShowTrayContextMenuAtCursor()
        {
            if (_trayIcon?.ContextMenuStrip == null) return;
            var pos = WinForms.Cursor.Position;
            _trayIcon.ContextMenuStrip.Show(pos);
        }

        private void ShowBalloon(string title, string text, WinForms.ToolTipIcon icon)
        {
            try
            {
                _trayIcon?.ShowBalloonTip(3200, title, text, icon);
            }
            catch { }
        }

        private void OnAppExit(object sender, ExitEventArgs e)
        {
            try { _pollTimer?.Stop(); } catch { }
            try
            {
                if (_hotkeySource != null)
                {
                    Win11ShellHelper.UnregisterHotKey(_hotkeySource.Handle, HotkeyIdToggleOverlay);
                    _hotkeySource.RemoveHook(HotkeyWndProc);
                }
            }
            catch { }
            try { GlobalSystemHotkeyManager.Shared.Stop(); } catch { }
            try { KeepAwakeManager.Shared.Deactivate(); } catch { }
            try { _engine.PersistIfNeeded(force: true); _engine.Dispose(); } catch { }
            try { if (_trayIcon != null) { _trayIcon.Visible = false; _trayIcon.Dispose(); } } catch { }
            foreach (var hud in _pinnedHuds.Values) { try { hud.Close(); } catch { } }
        }
    }
}
