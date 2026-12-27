using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using WinForms = System.Windows.Forms;

namespace Win11Netspeed
{
    public static class Program
    {
        private static Mutex? _singleInstanceMutex;

        [STAThread]
        public static int Main(string[] args)
        {
            if (args.Any(a => string.Equals(a, "--selftest", StringComparison.OrdinalIgnoreCase)))
            {
                string? outFile = null;
                for (int i = 0; i < args.Length - 1; i++)
                {
                    if (string.Equals(args[i], "--selftest-out", StringComparison.OrdinalIgnoreCase))
                    {
                        outFile = args[i + 1];
                        break;
                    }
                }
                return RunSelfTest(outFile);
            }

            for (int i = 0; i < args.Length - 1; i++)
            {
                if (string.Equals(args[i], "--capture-screenshots", StringComparison.OrdinalIgnoreCase))
                {
                    return ScreenshotCapture.Run(args[i + 1]);
                }
            }

            _singleInstanceMutex = new Mutex(true, "Local\\com.trisanghy.win11netspeed.singleton", out bool createdNew);
            if (!createdNew)
            {
                return 0;
            }

            var app = new Win11NetspeedApp();
            return app.Run();
        }

        private static int RunSelfTest(string? outFile)
        {
            var sb = new System.Text.StringBuilder();
            void Log(string line)
            {
                sb.AppendLine(line);
                Console.WriteLine(line);
            }
            int Fail(string msg)
            {
                sb.AppendLine(msg);
                Console.Error.WriteLine(msg);
                if (!string.IsNullOrEmpty(outFile))
                    try { System.IO.File.WriteAllText(outFile, sb.ToString()); } catch { }
                return 1;
            }

            // 1. Formatters, LogRetention, AppTheme, Updater semver, Showcase
            if (SpeedFormatter.MenuBarValue(37_500, SpeedUnit.Mbps, false) != "0.30 Mbps" ||
                SpeedFormatter.MenuBarValue(37_500, SpeedUnit.Mbps, true) != "0.30" ||
                SpeedFormatter.MenuBarValue(250_000, SpeedUnit.MBs, false) != "0.25 MB/s" ||
                SpeedFormatter.MenuBarValue(250_000, SpeedUnit.MBs, true) != "0.25" ||
                SpeedFormatter.DataSize(1_572_864) != "1.50 MB" ||
                SpeedFormatter.Duration(65) != "01:05" ||
                SpeedFormatter.EtaMinutes(342, AppLanguage.Vi) != "5g 42p" ||
                SpeedFormatter.EtaMinutes(48, AppLanguage.Vi) != "48 phút" ||
                LogRetention.OneHour.Seconds() != 3600 ||
                LogRetention.OneWeek.Seconds() != 604_800 ||
                Enum.GetValues<AppTheme>().Length != 9 ||
                Enum.GetValues<AppLanguage>().Length != 11 ||
                AppUpdater.CompareVersions("1.5.0", "1.4.2") != 1 ||
                AppUpdater.CompareVersions("1.5.0", "1.5.0") != 0 ||
                AppUpdater.CompareVersions("1.4.2", "1.5.0") != -1 ||
                FanPresetSpec.BuiltIn.Length != 5 ||
                FanControlEngine.ComputeCurvePercent(40, 45, 82, 30, 90) != 30 ||
                FanControlEngine.ComputeCurvePercent(85, 45, 82, 30, 90) != 90 ||
                KeepAwakePreset.Min15.DurationSeconds() != 900 ||
                KeepAwakePreset.Indefinite.DurationSeconds() != 0 ||
                ShowcaseApp.Catalog.Length != 5)
            {
                return Fail("FAIL: Core formatters / themes / updater / showcase check failed");
            }

            // 2. Localization completeness across all 11 languages
            foreach (var lang in Enum.GetValues<AppLanguage>())
            {
                foreach (var key in Enum.GetValues<L10nKey>())
                {
                    if (string.IsNullOrEmpty(L10n.S(key, lang)))
                    {
                        return Fail($"FAIL: Missing L10n key {key} for {lang}");
                    }
                }
            }

            // 3. All 9 ThemePalettes resolve cleanly
            foreach (var th in Enum.GetValues<AppTheme>())
            {
                var p = ThemePalette.Resolve(th);
                if (p.WindowBg == null || p.Accent == null)
                {
                    return Fail($"FAIL: Theme {th} invalid");
                }
            }

            // 4. Critical Windows 11 system guard & idle user-app blockability
            var idleUserApp = new AppTarget
            {
                Key = @"C:\Program Files\Zalo\Zalo.exe",
                DisplayName = "Zalo",
                ExePath = @"C:\Program Files\Zalo\Zalo.exe",
                Pids = new()
            };
            var protectedSys = new AppTarget
            {
                Key = @"C:\Windows\System32\svchost.exe",
                DisplayName = "svchost",
                ExePath = @"C:\Windows\System32\svchost.exe",
                Pids = new() { 400 }
            };
            if (!SystemSafetyGuard.IsProtectedSystemTarget("System", null, new[] { 4 }) ||
                !SystemSafetyGuard.IsProtectedSystemTarget("dwm", @"C:\Windows\System32\dwm.exe", new[] { 900 }) ||
                !SystemSafetyGuard.IsProtectedSystemTarget("explorer", @"C:\Windows\explorer.exe", new[] { 1200 }) ||
                !SystemSafetyGuard.IsProtectedSystemTarget("Win11Netspeed", null, new[] { Environment.ProcessId }) ||
                idleUserApp.IsProtectedSystem || !idleUserApp.CanBlock || idleUserApp.CanClose ||
                !protectedSys.IsProtectedSystem || protectedSys.CanBlock || protectedSys.CanClose)
            {
                return Fail("FAIL: SystemSafetyGuard / AppTarget check failed");
            }

            // 5. Windows Firewall rule command generation
            string ruleBase = AppNetworkBlocker.MakeRuleBaseName(@"C:\Program Files\Zalo\Zalo.exe");
            string addCmd = AppNetworkBlocker.BuildFirewallAddCommands(ruleBase, @"C:\Program Files\Zalo\Zalo.exe");
            string delCmd = AppNetworkBlocker.BuildFirewallDeleteCommands(ruleBase);
            if (!ruleBase.StartsWith("Win11Netspeed_Block_") ||
                !addCmd.Contains("dir=out action=block") ||
                !addCmd.Contains("dir=in action=block") ||
                !delCmd.Contains($"{ruleBase}_OUT") ||
                !delCmd.Contains($"{ruleBase}_IN"))
            {
                return Fail("FAIL: Firewall rule generation failed");
            }

            // 6. Real Windows samplers (Network, CPU, RAM, Battery, IPHelper Sockets)
            var netMon = new SystemNetworkMonitor();
            _ = netMon.Sample();
            var netSample = netMon.Sample();
            var resMon = new SystemResourceSampler();
            _ = resMon.SampleCpuPercent();
            double cpuPct = resMon.SampleCpuPercent();
            var (ramUsed, ramTotal) = resMon.SampleMemory();
            var bat = BatteryMonitor.Read();
            var sockets = NativeWin32.GetActiveSocketCountsByPid();

            if (netSample.DownBps < 0 || netSample.UpBps < 0 || cpuPct < 0 ||
                ramTotal == 0 || ramUsed > ramTotal || bat.Percent < 0 || bat.Percent > 100)
            {
                return Fail("FAIL: Windows system samplers invalid");
            }

            Log($"SELFTEST: RAM={SpeedFormatter.DataSize(ramUsed)}/{SpeedFormatter.DataSize(ramTotal)} CPU={cpuPct:F1}% Bat={bat.Percent}% Sockets={sockets.Count}");
            Log("SELFTEST_OK");
            if (!string.IsNullOrEmpty(outFile))
                try { System.IO.File.WriteAllText(outFile, sb.ToString()); } catch { }
            return 0;
        }
    }

    public sealed class Win11NetspeedApp : Application
    {
        private readonly SystemNetworkMonitor _trayNetMonitor = new();
        private readonly SystemResourceSampler _trayResSampler = new();
        private readonly SessionMonitorEngine _sessionEngine = new();

        private WinForms.NotifyIcon? _trayIcon;
        private WinForms.ContextMenuStrip? _trayMenu;
        private TaskbarSpeedStripWindow? _taskbarStrip;
        private MonitorPopupWindow? _monitorPopup;
        private DesktopWidgetWindow? _desktopWidget;
        private SettingsWindow? _settingsWindow;
        private DispatcherTimer? _sampleTimer;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);
            ShutdownMode = ShutdownMode.OnExplicitShutdown;

            _taskbarStrip = new TaskbarSpeedStripWindow();
            _monitorPopup = new MonitorPopupWindow();
            _desktopWidget = new DesktopWidgetWindow();
            _settingsWindow = new SettingsWindow();

            WireEvents();
            SetupTrayIcon();

            if (AppSettings.Shared.Data.ShowTaskbarStrip)
                _taskbarStrip.Show();

            if (AppSettings.Shared.Data.ShowDesktopWidget)
                _desktopWidget.Show();

            if (AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch)
                _sessionEngine.StartOrResetSession(restorePersisted: true, clearDisk: false, onUpdate: OnSessionUpdated);

            _ = _trayNetMonitor.Sample();
            _ = _trayResSampler.SampleCpuPercent();

            GlobalSystemHotkeyManager.Shared.TogglePopupTriggered += ToggleMonitorPopup;
            GlobalSystemHotkeyManager.Shared.TrimRamTriggered += GlobalSystemHotkeyManager.TrimWorkingSetsBackground;
            GlobalSystemHotkeyManager.Shared.ToggleAwakeTriggered += () =>
            {
                KeepAwakeManager.Shared.Toggle(AppSettings.Shared.Data.KeepAwakePreset);
                _monitorPopup?.RenderSnapshot();
            };
            GlobalSystemHotkeyManager.Shared.Start();
            StartOrRescheduleTimer();
        }

        private void WireEvents()
        {
            _taskbarStrip!.ClickedToToggleMonitor += ToggleMonitorPopup;
            _taskbarStrip.RightClicked += ShowTrayContextMenuAtCursor;

            _monitorPopup!.TogglePinRequested += () =>
            {
                AppSettings.Shared.Data.PinMonitorOnTop = !AppSettings.Shared.Data.PinMonitorOnTop;
                AppSettings.Shared.Save();
                _monitorPopup.ApplyWindowLevel();
                _settingsWindow?.RebuildControls();
            };
            _monitorPopup.ToggleWidgetRequested += ToggleDesktopWidget;
            _monitorPopup.OpenSettingsRequested += OpenSettings;
            _monitorPopup.ResetSessionRequested += ResetSessionAndLog;
            _monitorPopup.HideRequested += HideMonitorPopup;
            _monitorPopup.QuickCloseAppRequested += target =>
            {
                _sessionEngine.RemoveClosedApp(target.Key);
                _monitorPopup.UpdateSnapshot(_sessionEngine.GetSnapshot());
                AppTerminator.TerminateAll(target, () => _sessionEngine.PollIfActive(OnSessionUpdated));
            };
            _monitorPopup.BlockAppRequested += target =>
            {
                AppNetworkBlocker.Shared.Block(target, _ => _monitorPopup.RenderSnapshot());
            };
            _monitorPopup.UnblockAppRequested += key =>
            {
                AppNetworkBlocker.Shared.Unblock(key, _ => _monitorPopup.RenderSnapshot());
            };

            _desktopWidget!.OpenMonitorRequested += ToggleMonitorPopup;
            _desktopWidget.CloseWidgetRequested += ToggleDesktopWidget;

            _settingsWindow!.SettingsChanged += () =>
            {
                if (AppSettings.Shared.Data.ShowTaskbarStrip)
                {
                    if (!_taskbarStrip.IsVisible) _taskbarStrip.Show();
                    _taskbarStrip.SyncPositionToWin11Taskbar(forceTopmost: true);
                }
                else
                {
                    _taskbarStrip.Hide();
                }
                _taskbarStrip.ApplyTaskbarColors();
                RebuildTrayMenu();
                SampleTick();
            };
            _settingsWindow.SamplingIntervalChanged += StartOrRescheduleTimer;
            _settingsWindow.TrackingModeChanged += () =>
            {
                if (AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch)
                {
                    if (!_sessionEngine.IsActive)
                        _sessionEngine.StartOrResetSession(restorePersisted: true, clearDisk: false, onUpdate: OnSessionUpdated);
                }
                else if (!_monitorPopup.IsVisible && !_desktopWidget.IsVisible)
                {
                    _sessionEngine.StopSession();
                }
                _monitorPopup.RenderSnapshot();
            };
            _settingsWindow.ClearLogNowRequested += ResetSessionAndLog;
            _settingsWindow.ThemeOrLanguageChanged += () =>
            {
                _monitorPopup.ApplyThemeAndChrome();
                _desktopWidget.ApplyTheme();
                _taskbarStrip.ApplyTaskbarColors();
                RebuildTrayMenu();
            };
            _settingsWindow.MonitorPinChanged += () => _monitorPopup.ApplyWindowLevel();
            _settingsWindow.WidgetChanged += () =>
            {
                _desktopWidget.ApplyTheme();
                if (AppSettings.Shared.Data.ShowDesktopWidget)
                {
                    if (!_desktopWidget.IsVisible) _desktopWidget.Show();
                    if (!_sessionEngine.IsActive)
                        _sessionEngine.StartOrResetSession(restorePersisted: AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch, clearDisk: false, onUpdate: OnSessionUpdated);
                }
                else
                {
                    _desktopWidget.Hide();
                }
                _monitorPopup.ApplyThemeAndChrome();
                RebuildTrayMenu();
            };

            AppNetworkBlocker.Shared.BlockedListChanged += () => _monitorPopup.RenderSnapshot();
            AppUpdater.Shared.StateChanged += () => _settingsWindow.RebuildControls();
        }

        private void SetupTrayIcon()
        {
            _trayMenu = new WinForms.ContextMenuStrip();
            RebuildTrayMenu();

            _trayIcon = new WinForms.NotifyIcon
            {
                Icon = CreateCrispTrayIcon(),
                Text = "Win11Netspeed",
                Visible = true,
                ContextMenuStrip = _trayMenu
            };
            _trayIcon.MouseClick += (_, e) =>
            {
                if (e.Button == WinForms.MouseButtons.Left)
                    Dispatcher.BeginInvoke(ToggleMonitorPopup);
            };
        }

        private void RebuildTrayMenu()
        {
            if (_trayMenu == null) return;
            _trayMenu.Items.Clear();

            var openItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.OpenMonitor));
            openItem.Click += (_, _) => Dispatcher.BeginInvoke(ToggleMonitorPopup);
            _trayMenu.Items.Add(openItem);

            var widgetItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.DesktopWidget))
            {
                Checked = AppSettings.Shared.Data.ShowDesktopWidget
            };
            widgetItem.Click += (_, _) => Dispatcher.BeginInvoke(ToggleDesktopWidget);
            _trayMenu.Items.Add(widgetItem);

            var stripItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.ShowTaskbarStrip))
            {
                Checked = AppSettings.Shared.Data.ShowTaskbarStrip
            };
            stripItem.Click += (_, _) => Dispatcher.BeginInvoke(() =>
            {
                AppSettings.Shared.Data.ShowTaskbarStrip = !AppSettings.Shared.Data.ShowTaskbarStrip;
                AppSettings.Shared.Save();
                if (AppSettings.Shared.Data.ShowTaskbarStrip) _taskbarStrip?.Show();
                else _taskbarStrip?.Hide();
                _settingsWindow?.RebuildControls();
                RebuildTrayMenu();
            });
            _trayMenu.Items.Add(stripItem);

            _trayMenu.Items.Add(new WinForms.ToolStripSeparator());

            var settingsItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.Settings));
            settingsItem.Click += (_, _) => Dispatcher.BeginInvoke(OpenSettings);
            _trayMenu.Items.Add(settingsItem);

            _trayMenu.Items.Add(new WinForms.ToolStripSeparator());

            var quitItem = new WinForms.ToolStripMenuItem(L10n.S(L10nKey.Quit));
            quitItem.Click += (_, _) => Dispatcher.BeginInvoke(ShutdownApp);
            _trayMenu.Items.Add(quitItem);
        }

        private void ShowTrayContextMenuAtCursor()
        {
            if (_trayMenu == null) return;
            _trayMenu.Show(WinForms.Cursor.Position);
        }

        private void ToggleMonitorPopup()
        {
            if (_monitorPopup == null) return;
            if (_monitorPopup.IsVisible)
            {
                HideMonitorPopup();
            }
            else
            {
                _monitorPopup.AnchorAboveTaskbarStrip(_taskbarStrip);
                _monitorPopup.ApplyThemeAndChrome();
                _monitorPopup.Show();
                _monitorPopup.Activate();

                if (AppSettings.Shared.Data.TrackingMode == TrackingMode.SincePopupOpen || !_sessionEngine.IsActive)
                {
                    _sessionEngine.StartOrResetSession(
                        restorePersisted: AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch,
                        clearDisk: false,
                        onUpdate: OnSessionUpdated);
                }
                else
                {
                    _monitorPopup.UpdateSnapshot(_sessionEngine.GetSnapshot());
                    _sessionEngine.PollIfActive(OnSessionUpdated);
                }
            }
        }

        private void HideMonitorPopup()
        {
            _monitorPopup?.Hide();
            if (AppSettings.Shared.Data.TrackingMode == TrackingMode.SincePopupOpen &&
                (_desktopWidget == null || !_desktopWidget.IsVisible))
            {
                _sessionEngine.StopSession();
            }
        }

        private void ToggleDesktopWidget()
        {
            AppSettings.Shared.Data.ShowDesktopWidget = !AppSettings.Shared.Data.ShowDesktopWidget;
            AppSettings.Shared.Save();
            if (AppSettings.Shared.Data.ShowDesktopWidget)
            {
                _desktopWidget?.ApplyTheme();
                _desktopWidget?.Show();
                if (!_sessionEngine.IsActive)
                    _sessionEngine.StartOrResetSession(restorePersisted: AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch, clearDisk: false, onUpdate: OnSessionUpdated);
            }
            else
            {
                _desktopWidget?.Hide();
            }
            _monitorPopup?.ApplyThemeAndChrome();
            _settingsWindow?.RebuildControls();
            RebuildTrayMenu();
        }

        private void OpenSettings()
        {
            if (_settingsWindow == null) return;
            _settingsWindow.RebuildControls();
            _settingsWindow.Show();
            _settingsWindow.Activate();
        }

        private void ResetSessionAndLog()
        {
            _sessionEngine.StartOrResetSession(restorePersisted: false, clearDisk: true, onUpdate: OnSessionUpdated);
        }

        private void StartOrRescheduleTimer()
        {
            _sampleTimer?.Stop();
            double sec = Math.Clamp(AppSettings.Shared.Data.SamplingInterval, 0.5, 5.0);
            _sampleTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(sec) };
            _sampleTimer.Tick += (_, _) => SampleTick();
            _sampleTimer.Start();
            SampleTick();
        }

        private void SampleTick()
        {
            KeepAwakeManager.Shared.RefreshAssertionIfNeeded();
            FanControlEngine.Shared.PollIfDue();

            var (downBps, upBps, _, _) = _trayNetMonitor.Sample();
            double cpuPct = _trayResSampler.SampleCpuPercent();
            var (ramUsed, ramTotal) = _trayResSampler.SampleMemory();
            double ramPct = ramUsed * 100.0 / Math.Max(1UL, ramTotal);

            _taskbarStrip?.UpdateMetrics(downBps, upBps, cpuPct, ramPct);

            if (_trayIcon != null)
            {
                string tip = $"Win11Netspeed\n↓ {SpeedFormatter.CompactRate(downBps)} · ↑ {SpeedFormatter.CompactRate(upBps)}";
                _trayIcon.Text = tip.Length > 63 ? tip[..63] : tip;
            }

            bool needSession = AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch
                || (_monitorPopup != null && _monitorPopup.IsVisible)
                || (_desktopWidget != null && _desktopWidget.IsVisible);
            if (needSession)
            {
                if (!_sessionEngine.IsActive)
                    _sessionEngine.StartOrResetSession(restorePersisted: AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch, clearDisk: false, onUpdate: OnSessionUpdated);
                else
                    _sessionEngine.PollIfActive(OnSessionUpdated);
            }
        }

        private void OnSessionUpdated()
        {
            var snap = _sessionEngine.GetSnapshot();
            _monitorPopup?.UpdateSnapshot(snap);
            _desktopWidget?.UpdateMetrics(snap);
        }

        private void ShutdownApp()
        {
            GlobalSystemHotkeyManager.Shared.Stop();
            KeepAwakeManager.Shared.Deactivate();
            _sessionEngine.PersistIfNeeded(force: true);
            _sampleTimer?.Stop();
            if (_trayIcon != null)
            {
                _trayIcon.Visible = false;
                _trayIcon.Dispose();
                _trayIcon = null;
            }
            Shutdown();
        }

        private static Icon CreateCrispTrayIcon()
        {
            using var bmp = new Bitmap(32, 32);
            using (var g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                using var path = new GraphicsPath();
                int r = 7;
                path.AddArc(1, 1, r * 2, r * 2, 180, 90);
                path.AddArc(31 - r * 2, 1, r * 2, r * 2, 270, 90);
                path.AddArc(31 - r * 2, 31 - r * 2, r * 2, r * 2, 0, 90);
                path.AddArc(1, 31 - r * 2, r * 2, r * 2, 90, 90);
                path.CloseFigure();

                using var brush = new LinearGradientBrush(
                    new Rectangle(0, 0, 32, 32),
                    System.Drawing.Color.FromArgb(20, 132, 246),
                    System.Drawing.Color.FromArgb(14, 72, 178),
                    LinearGradientMode.Vertical);
                g.FillPath(brush, path);

                using var font = new Font("Segoe UI", 12, System.Drawing.FontStyle.Bold, GraphicsUnit.Pixel);
                using var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                g.DrawString("↑↓", font, System.Drawing.Brushes.White, new RectangleF(0, 0, 32, 32), sf);
            }
            IntPtr hIcon = bmp.GetHicon();
            return Icon.FromHandle(hIcon);
        }
    }
}
