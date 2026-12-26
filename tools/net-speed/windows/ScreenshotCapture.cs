using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;

namespace Win11Netspeed
{
    /// Renders real Win11Netspeed WPF controls at crisp 2x HiDPI (192 DPI) into PNG screenshots during CI.
    internal static class ScreenshotCapture
    {
        public static int Run(string outDir)
        {
            try
            {
                Directory.CreateDirectory(outDir);

                // Ensure a WPF Application exists so resource/dispatcher/font pipelines initialize cleanly headless
                if (Application.Current == null)
                    _ = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };

                // Configure Vietnamese showcase settings (in-memory only — do not overwrite user disk config)
                var s = AppSettings.Shared.Data;
                s.Language = AppLanguage.Vi;
                s.ShowUpload = true;
                s.ShowDownload = true;
                s.ShowMenuCpu = true;
                s.ShowMenuRam = true;
                s.HideArrows = false;
                s.HideUnit = false;
                s.Unit = SpeedUnit.Mbps;
                s.PinMonitorOnTop = true;
                s.ShowDesktopWidget = true;
                s.TrackingMode = TrackingMode.SinceAppLaunch;

                var snap = BuildShowcaseSnapshot();
                var previewBlocked = new List<BlockedAppRecord>
                {
                    new() { Key = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", DisplayName = "Zalo", ExePath = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", RuleBaseName = "Win11Netspeed_Block_A1B2C3D4E5F6" },
                    new() { Key = @"C:\Program Files (x86)\Adobe\Update\AdobeUpdate.exe", DisplayName = "Adobe Updater", ExePath = @"C:\Program Files (x86)\Adobe\Update\AdobeUpdate.exe", RuleBaseName = "Win11Netspeed_Block_112233445566" },
                    new() { Key = @"C:\Program Files\TelemetryAgent\Telemetry.exe", DisplayName = "Telemetry Service", ExePath = @"C:\Program Files\TelemetryAgent\Telemetry.exe", RuleBaseName = "Win11Netspeed_Block_778899AABBCC" }
                };

                // 1. Dark Fluent: Monitor HUD (Network Tab) + Live Windows 11 Taskbar Strip
                s.Theme = AppTheme.Dark;
                var popupNet = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Network);
                var stripImg = CaptureTaskbarStrip(snap, darkTaskbar: true);
                ComposeWin11DesktopScene(
                    Path.Combine(outDir, "01_taskbar_and_network_dark.png"),
                    darkDesktop: true,
                    popupImg: popupNet,
                    taskbarStripImg: stripImg,
                    caption: "Win11Netspeed 1.5.0 — Windows 11 Smart Taskbar Strip + Tab Mạng (Dark Fluent)");

                // 2. CPU (with Keep Screen Awake active!) + RAM + Pin side-by-side
                KeepAwakeManager.Shared.Activate(KeepAwakePreset.Hour1);
                var popupCpu = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Cpu);
                KeepAwakeManager.Shared.Deactivate();
                var popupRam = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Ram);
                var popupBat = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Battery);
                ComposeMultiPanelGallery(
                    Path.Combine(outDir, "02_cpu_ram_battery_tabs.png"),
                    dark: true,
                    title: "Win11Netspeed 1.5.0 — Chi tiết 3 tab: CPU (Giữ sáng màn hình) · RAM · Pin",
                    panels: new[]
                    {
                        ("Tab CPU — Biểu đồ & Giữ sáng màn hình", popupCpu),
                        ("Tab RAM — Bộ nhớ & Tắt/Chặn app", popupRam),
                        ("Tab Pin — Công suất +54.2W (V·A) & Ứng dụng tốn pin", popupBat)
                    });

                // 3. Blocked Tab (Windows Firewall WFP) + Floating Desktop Widget
                var popupBlocked = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Blocked);
                var widgetImg = CaptureDesktopWidget(snap);
                ComposeBlockedAndWidgetScene(
                    Path.Combine(outDir, "03_blocked_firewall_and_widget.png"),
                    popupBlocked,
                    widgetImg);

                // 4. Consolidated Settings Window
                var (settingsTop, settingsBottom) = CaptureSettingsTopAndBottom();
                ComposeMultiPanelGallery(
                    Path.Combine(outDir, "04_settings_updater_credits.png"),
                    dark: true,
                    title: "Win11Netspeed 1.5.0 — Cài đặt tập trung (Taskbar Win 11, 9 Theme, 11 Ngôn ngữ, Cập nhật SHA-256 & 5 App trisanghy)",
                    panels: new[]
                    {
                        ("Taskbar Win 11 · Tốc độ · Lấy mẫu & Nhật ký", settingsTop),
                        ("Giao diện · Cập nhật tự động · Credit & App trisanghy", settingsBottom)
                    });

                // 6. Fan Control Showcase (Auto-Temp Curve Balanced vs Manual 75%)
                var previewFan = new FanTelemetrySnapshot
                {
                    Fans = new List<FanUnitReading>
                    {
                        new() { Name = "CPU Fan (Left)", CurrentRpm = 2480, MinRpm = 1200, MaxRpm = 5400 },
                        new() { Name = "GPU Fan (Right)", CurrentRpm = 2320, MinRpm = 1200, MaxRpm = 5400 }
                    },
                    CpuTempC = 58.4,
                    GpuTempC = 51.2,
                    TargetPercent = 52,
                    HasHardwareSensors = true,
                    HasHardwareWriteControl = true,
                    SensorSource = "LibreHardwareMonitor WMI"
                };
                s.Theme = AppTheme.Dark;
                s.FanMode = FanControlMode.AutoTemp;
                s.FanPreset = FanPreset.Balanced;
                s.FanCurveMinTempC = 45; s.FanCurveMaxTempC = 82; s.FanCurveMinPercent = 30; s.FanCurveMaxPercent = 90;
                var popupFanAuto = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Fan, previewFan);
                s.FanMode = FanControlMode.Manual;
                s.FanPreset = FanPreset.Custom;
                s.FanManualPercent = 75;
                var previewFanManual = new FanTelemetrySnapshot
                {
                    Fans = new List<FanUnitReading>
                    {
                        new() { Name = "CPU Fan (Left)", CurrentRpm = 4050, MinRpm = 1200, MaxRpm = 5400 },
                        new() { Name = "GPU Fan (Right)", CurrentRpm = 3980, MinRpm = 1200, MaxRpm = 5400 }
                    },
                    CpuTempC = 49.6,
                    GpuTempC = 44.1,
                    TargetPercent = 75,
                    HasHardwareSensors = true,
                    HasHardwareWriteControl = true,
                    SensorSource = "LibreHardwareMonitor WMI"
                };
                var popupFanManual = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Fan, previewFanManual);
                ComposeMultiPanelGallery(
                    Path.Combine(outDir, "06_fan_control_tabs.png"),
                    dark: true,
                    title: "Win11Netspeed 1.5.0 — Tab Quạt (5 Preset · Tự động theo nhiệt độ · Thủ công)",
                    panels: new[]
                    {
                        ("Tự động theo nhiệt độ — Preset Cân bằng", popupFanAuto),
                        ("Điều chỉnh thủ công — Kéo tốc độ mục tiêu 75%", popupFanManual)
                    });

                // 5. Theme Showcase (Light, AMOLED Black, Midnight Blue, Emerald)
                s.Theme = AppTheme.Light;
                var popupLight = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Network);
                s.Theme = AppTheme.Amoled;
                var popupAmoled = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Battery);
                s.Theme = AppTheme.MidnightBlue;
                var popupMidnight = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Cpu);
                s.Theme = AppTheme.Emerald;
                var popupEmerald = CaptureMonitorPopup(snap, previewBlocked, MonitorTab.Ram);
                ComposeMultiPanelGallery(
                    Path.Combine(outDir, "05_themes_showcase.png"),
                    dark: true,
                    title: "Win11Netspeed — Bộ 9 Theme Fluent (Sáng · AMOLED · Midnight Blue · Emerald ...)",
                    panels: new[]
                    {
                        ("Sáng (Light)", popupLight),
                        ("AMOLED Đen sâu", popupAmoled),
                        ("Xanh Đêm (Midnight)", popupMidnight),
                        ("Ngọc Lục Bảo (Emerald)", popupEmerald)
                    });

                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"SCREENSHOT_CAPTURE_FAIL: {ex}");
                return 1;
            }
        }

        private static SessionMonitorSnapshot BuildShowcaseSnapshot()
        {
            var realRes = new SystemResourceSampler();
            var (_, realRamTotal) = realRes.SampleMemory();
            ulong totalRam = Math.Max(realRamTotal, 16UL * 1024 * 1024 * 1024);
            ulong usedRam = (ulong)(totalRam * 0.56);

            return new SessionMonitorSnapshot
            {
                StartTime = DateTime.UtcNow.AddMinutes(-42).AddSeconds(-18),
                HasInitialized = true,
                SystemDownBps = 14_820_000, // ~118.6 Mbps
                SystemUpBps = 2_450_000,    // ~19.6 Mbps
                SessionTotalDownBytes = 1_482_000_000,
                SessionTotalUpBytes = 218_500_000,
                SystemCpuPercent = 27.4,
                PeakSystemCpuPercent = 68.2,
                SystemRamUsedBytes = usedRam,
                SystemRamTotalBytes = totalRam,
                PeakSystemRamBytes = (ulong)(totalRam * 0.64),
                Battery = new BatteryStatus
                {
                    HasBattery = true,
                    Percent = 76,
                    IsCharging = true,
                    IsPluggedIn = true,
                    IsFullyCharged = false,
                    PowerWatts = 54.2,
                    BatteryVoltageV = 20.0,
                    BatteryAmps = 2.71,
                    HealthPercent = 96,
                    CycleCount = 84,
                    TemperatureC = 34.5,
                    MinutesToFull = 38,
                    MinutesRemaining = null
                },
                NetSparkline = new() { 180, 420, 960, 1450, 2100, 1890, 3200, 5600, 8400, 11200, 9500, 13400, 16800, 14900, 17200, 15100, 16900, 17270 },
                CpuSparkline = new() { 14, 18, 22, 31, 45, 38, 29, 25, 34, 52, 68, 49, 36, 31, 28, 26, 29, 27.4 },
                RamSparkline = new() { 48, 49, 50, 52, 54, 55, 57, 56, 58, 61, 64, 60, 58, 57, 56, 56, 56, 56 },
                BatteryPercentHistory = new() { 54, 55, 57, 58, 60, 61, 63, 64, 66, 67, 68, 70, 71, 72, 73, 74, 75, 76 },
                BatteryWattsHistory = new() { 42, 46, 51, 55, 58, 57, 56, 55, 54, 55, 56, 54, 53, 55, 54, 54.8, 54.0, 54.2 },
                NetworkApps = new()
                {
                    new() { Target = new() { Key = @"C:\Program Files\Google\Chrome\Application\chrome.exe", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 4120, 4188, 5201 } }, LiveDownBps = 9_420_000, LiveUpBps = 620_000, SessionDownBytes = 924_000_000, SessionUpBytes = 84_200_000 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", DisplayName = "Zalo", ExePath = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", Pids = new() { 6120, 6155 } }, LiveDownBps = 2_840_000, LiveUpBps = 1_120_000, SessionDownBytes = 312_000_000, SessionUpBytes = 76_400_000 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 7102 } }, LiveDownBps = 1_650_000, LiveUpBps = 480_000, SessionDownBytes = 148_500_000, SessionUpBytes = 34_100_000 },
                    new() { Target = new() { Key = @"C:\Program Files\Spotify\Spotify.exe", DisplayName = "Spotify", ExePath = @"C:\Program Files\Spotify\Spotify.exe", Pids = new() { 8210 } }, LiveDownBps = 640_000, LiveUpBps = 95_000, SessionDownBytes = 72_400_000, SessionUpBytes = 12_800_000 },
                    new() { Target = new() { Key = @"C:\Program Files\Discord\Discord.exe", DisplayName = "Discord", ExePath = @"C:\Program Files\Discord\Discord.exe", Pids = new() { 9104 } }, LiveDownBps = 210_000, LiveUpBps = 115_000, SessionDownBytes = 19_600_000, SessionUpBytes = 8_900_000 },
                    new() { Target = new() { Key = @"C:\Windows\System32\svchost.exe", DisplayName = "svchost", ExePath = @"C:\Windows\System32\svchost.exe", Pids = new() { 912 } }, LiveDownBps = 60_000, LiveUpBps = 20_000, SessionDownBytes = 5_500_000, SessionUpBytes = 2_100_000 }
                },
                CpuApps = new()
                {
                    new() { Target = new() { Key = @"C:\Program Files\Google\Chrome\Application\chrome.exe", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 4120, 4188 } }, CurrentPercent = 11.8, PeakPercent = 34.2 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 7102 } }, CurrentPercent = 7.4, PeakPercent = 28.5 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", DisplayName = "Zalo", ExePath = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", Pids = new() { 6120 } }, CurrentPercent = 3.9, PeakPercent = 14.1 },
                    new() { Target = new() { Key = @"C:\Program Files\Discord\Discord.exe", DisplayName = "Discord", ExePath = @"C:\Program Files\Discord\Discord.exe", Pids = new() { 9104 } }, CurrentPercent = 2.4, PeakPercent = 9.6 },
                    new() { Target = new() { Key = @"C:\Windows\System32\dwm.exe", DisplayName = "dwm", ExePath = @"C:\Windows\System32\dwm.exe", Pids = new() { 844 } }, CurrentPercent = 1.9, PeakPercent = 6.2 }
                },
                RamApps = new()
                {
                    new() { Target = new() { Key = @"C:\Program Files\Google\Chrome\Application\chrome.exe", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 4120, 4188 } }, CurrentBytes = 2_480_000_000, PeakBytes = 2_920_000_000 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 7102 } }, CurrentBytes = 1_640_000_000, PeakBytes = 1_890_000_000 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", DisplayName = "Zalo", ExePath = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", Pids = new() { 6120 } }, CurrentBytes = 742_000_000, PeakBytes = 820_000_000 },
                    new() { Target = new() { Key = @"C:\Program Files\Discord\Discord.exe", DisplayName = "Discord", ExePath = @"C:\Program Files\Discord\Discord.exe", Pids = new() { 9104 } }, CurrentBytes = 518_000_000, PeakBytes = 590_000_000 },
                    new() { Target = new() { Key = @"C:\Program Files\Spotify\Spotify.exe", DisplayName = "Spotify", ExePath = @"C:\Program Files\Spotify\Spotify.exe", Pids = new() { 8210 } }, CurrentBytes = 342_000_000, PeakBytes = 410_000_000 }
                },
                EnergyApps = new()
                {
                    new() { Target = new() { Key = @"C:\Program Files\Google\Chrome\Application\chrome.exe", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 4120 } }, EnergyImpact = 24.6, PeakImpact = 48.2, CpuPercent = 11.8 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 7102 } }, EnergyImpact = 13.8, PeakImpact = 32.1, CpuPercent = 7.4 },
                    new() { Target = new() { Key = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", DisplayName = "Zalo", ExePath = @"C:\Users\User\AppData\Local\Programs\Zalo\Zalo.exe", Pids = new() { 6120 } }, EnergyImpact = 8.4, PeakImpact = 16.5, CpuPercent = 3.9 },
                    new() { Target = new() { Key = @"C:\Program Files\Discord\Discord.exe", DisplayName = "Discord", ExePath = @"C:\Program Files\Discord\Discord.exe", Pids = new() { 9104 } }, EnergyImpact = 4.2, PeakImpact = 11.0, CpuPercent = 2.4 }
                }
            };
        }

        private static BitmapSource RenderVisual(FrameworkElement fe, double width, double height, double scale = 2.0)
        {
            var host = new Grid { Width = width, Height = height, Background = Brushes.Transparent };
            TextOptions.SetTextRenderingMode(host, TextRenderingMode.Grayscale);
            TextOptions.SetTextFormattingMode(host, TextFormattingMode.Ideal);
            RenderOptions.SetBitmapScalingMode(host, BitmapScalingMode.HighQuality);
            host.Children.Add(fe);
            host.Measure(new Size(width, height));
            host.Arrange(new Rect(0, 0, width, height));
            host.UpdateLayout();

            int pxW = (int)Math.Ceiling(width * scale);
            int pxH = (int)Math.Ceiling(height * scale);
            var rtb = new RenderTargetBitmap(pxW, pxH, 96.0 * scale, 96.0 * scale, PixelFormats.Pbgra32);
            rtb.Render(host);
            rtb.Freeze();
            host.Children.Clear();
            return rtb;
        }

        private static BitmapSource CaptureMonitorPopup(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked, MonitorTab tab, FanTelemetrySnapshot? fanOverride = null)
        {
            var win = new MonitorPopupWindow { PreviewBlockedOverride = blocked, PreviewFanOverride = fanOverride };
            win.ApplyThemeAndChrome();
            win.ForceUpdateSnapshot(snap);
            win.SelectTab(tab);

            var root = (FrameworkElement)win.Content;
            win.Content = null;
            return RenderVisual(root, 446, 594);
        }

        private static BitmapSource CaptureDesktopWidget(SessionMonitorSnapshot snap)
        {
            var win = new DesktopWidgetWindow();
            win.ApplyTheme();
            win.UpdateMetrics(snap);
            var root = (FrameworkElement)win.Content;
            win.Content = null;
            return RenderVisual(root, 264, 148);
        }

        private static BitmapSource CaptureTaskbarStrip(SessionMonitorSnapshot snap, bool darkTaskbar)
        {
            AppSettings.Shared.Data.TaskbarMatchWinTheme = false;
            AppSettings.Shared.Data.Theme = darkTaskbar ? AppTheme.Dark : AppTheme.Light;
            var win = new TaskbarSpeedStripWindow();
            double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
            win.UpdateMetrics(snap.SystemDownBps, snap.SystemUpBps, snap.SystemCpuPercent, ramPct);

            var root = (FrameworkElement)win.Content;
            win.Content = null;
            root.Measure(new Size(400, 48));
            double w = Math.Ceiling(root.DesiredSize.Width) + 4;
            double h = Math.Ceiling(root.DesiredSize.Height) + 2;
            return RenderVisual(root, w, h);
        }

        private static (BitmapSource Top, BitmapSource Bottom) CaptureSettingsTopAndBottom()
        {
            AppSettings.Shared.Data.Theme = AppTheme.Dark;
            var win = new SettingsWindow();
            win.RebuildControls();

            var root = (FrameworkElement)win.Content;
            win.Content = null;

            // Find the ScrollViewer inside SettingsWindow visual tree
            ScrollViewer? sv = FindChild<ScrollViewer>(root);
            var topImg = RenderVisual(root, 458, 650);

            if (sv != null)
            {
                sv.ScrollToVerticalOffset(sv.ExtentHeight);
                root.UpdateLayout();
            }
            var bottomImg = RenderVisual(root, 458, 650);
            return (topImg, bottomImg);
        }

        private static T? FindChild<T>(DependencyObject parent) where T : DependencyObject
        {
            int n = VisualTreeHelper.GetChildrenCount(parent);
            for (int i = 0; i < n; i++)
            {
                var child = VisualTreeHelper.GetChild(parent, i);
                if (child is T match) return match;
                var deeper = FindChild<T>(child);
                if (deeper != null) return deeper;
            }
            return null;
        }

        private static void ComposeWin11DesktopScene(string path, bool darkDesktop, BitmapSource popupImg, BitmapSource taskbarStripImg, string caption)
        {
            double W = 980, H = 720;
            var canvas = new Grid { Width = W, Height = H };

            // Windows 11 Bloom dark wallpaper gradient
            canvas.Background = new LinearGradientBrush(
                Color.FromRgb(10, 18, 38),
                Color.FromRgb(22, 46, 92),
                45);

            // Subtle Win11 bloom glow orb
            var orb = new Border
            {
                Width = 520, Height = 520, CornerRadius = new CornerRadius(260),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(-80, 0, 0, 0),
                Background = new RadialGradientBrush(Color.FromArgb(145, 59, 130, 246), Color.FromArgb(0, 59, 130, 246))
            };
            canvas.Children.Add(orb);

            // Caption top-left
            var cap = new TextBlock
            {
                Text = caption,
                FontSize = 15, FontWeight = FontWeights.SemiBold,
                Foreground = new SolidColorBrush(Color.FromArgb(230, 241, 245, 249)),
                Margin = new Thickness(26, 20, 0, 0),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top
            };
            canvas.Children.Add(cap);

            // Floating HUD Popup anchored right above the taskbar strip (right side)
            var popupView = new Image
            {
                Source = popupImg,
                Width = 446, Height = 594,
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, 48, 56)
            };
            canvas.Children.Add(popupView);

            // Realistic Windows 11 Taskbar at bottom (48px tall)
            var taskbar = new Border
            {
                Height = 48,
                VerticalAlignment = VerticalAlignment.Bottom,
                Background = new SolidColorBrush(Color.FromArgb(232, 22, 26, 36)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(45, 255, 255, 255)),
                BorderThickness = new Thickness(0, 1, 0, 0)
            };
            var tbGrid = new Grid();

            // Centered Win11 Start + Search + App icons
            var centerIcons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            foreach (var glyph in new[] { "⊞", "🔍", "📁", "🌐", "💻" })
            {
                centerIcons.Children.Add(new Border
                {
                    Width = 34, Height = 34, CornerRadius = new CornerRadius(6), Margin = new Thickness(4, 0, 4, 0),
                    Background = glyph == "⊞" ? new SolidColorBrush(Color.FromArgb(35, 59, 130, 246)) : Brushes.Transparent,
                    Child = new TextBlock { Text = glyph, FontSize = 15, Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }
                });
            }
            tbGrid.Children.Add(centerIcons);

            // Right tray area: Win11Netspeed Smart Taskbar Strip + System Tray + Clock!
            var rightTray = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 14, 0) };

            // Render the actual borderless taskbar speed strip seamlessly next to TrayNotifyWnd
            var stripHost = new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = Brushes.Transparent,
                Margin = new Thickness(0, 0, 10, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new Image { Source = taskbarStripImg, Width = taskbarStripImg.PixelWidth / 2.0, Height = taskbarStripImg.PixelHeight / 2.0 }
            };
            rightTray.Children.Add(stripHost);

            var sysIcons = new TextBlock { Text = "˄   📶  🔊  🔋", FontSize = 12, Foreground = new SolidColorBrush(Color.FromArgb(230, 241, 245, 249)), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) };
            rightTray.Children.Add(sysIcons);

            var clockStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            clockStack.Children.Add(new TextBlock { Text = "21:42", FontSize = 11.5, FontWeight = FontWeights.SemiBold, Foreground = Brushes.White, HorizontalAlignment = HorizontalAlignment.Right });
            clockStack.Children.Add(new TextBlock { Text = "26/12/2026", FontSize = 10.5, Foreground = new SolidColorBrush(Color.FromArgb(215, 226, 232, 240)), HorizontalAlignment = HorizontalAlignment.Right });
            rightTray.Children.Add(clockStack);

            tbGrid.Children.Add(rightTray);
            taskbar.Child = tbGrid;
            canvas.Children.Add(taskbar);

            SavePng(RenderVisual(canvas, W, H, 1.5), path);
        }

        private static void ComposeBlockedAndWidgetScene(string path, BitmapSource blockedImg, BitmapSource widgetImg)
        {
            double W = 860, H = 680;
            var canvas = new Grid { Width = W, Height = H };
            canvas.Background = new LinearGradientBrush(Color.FromRgb(12, 19, 34), Color.FromRgb(25, 34, 56), 45);

            var title = new TextBlock
            {
                Text = "Win11Netspeed — Tab Đã chặn (Windows Firewall WFP) & Floating Desktop Widget",
                FontSize = 15, FontWeight = FontWeights.SemiBold,
                Foreground = Brushes.White, Margin = new Thickness(24, 18, 0, 0),
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top
            };
            canvas.Children.Add(title);

            var row = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 34, 0, 0) };
            row.Children.Add(new Image { Source = blockedImg, Width = 446, Height = 594, Margin = new Thickness(0, 0, 28, 0) });

            var rightCol = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            rightCol.Children.Add(new TextBlock { Text = "Desktop Widget nổi (kéo thả & lưu vị trí)", FontSize = 12, Foreground = new SolidColorBrush(Color.FromRgb(186, 200, 220)), Margin = new Thickness(8, 0, 0, 8) });
            rightCol.Children.Add(new Image { Source = widgetImg, Width = 264, Height = 148 });
            row.Children.Add(rightCol);

            canvas.Children.Add(row);
            SavePng(RenderVisual(canvas, W, H, 1.5), path);
        }

        private static void ComposeMultiPanelGallery(string path, bool dark, string title, (string Label, BitmapSource Image)[] panels)
        {
            double panelScale = panels.Length >= 4 ? 0.78 : (panels.Length == 3 ? 0.88 : 0.96);
            double gap = 18;
            double totalPanelsW = 0;
            double maxPanelH = 0;
            foreach (var p in panels)
            {
                double pw = (p.Image.PixelWidth / 2.0) * panelScale;
                double ph = (p.Image.PixelHeight / 2.0) * panelScale;
                totalPanelsW += pw;
                maxPanelH = Math.Max(maxPanelH, ph);
            }
            totalPanelsW += gap * (panels.Length - 1);

            double W = totalPanelsW + 56;
            double H = maxPanelH + 102;

            var canvas = new Grid { Width = W, Height = H };
            canvas.Background = dark
                ? new LinearGradientBrush(Color.FromRgb(11, 17, 32), Color.FromRgb(23, 33, 56), 45)
                : new SolidColorBrush(Color.FromRgb(235, 240, 248));

            canvas.Children.Add(new TextBlock
            {
                Text = title,
                FontSize = 15, FontWeight = FontWeights.SemiBold,
                Foreground = dark ? Brushes.White : Brushes.Black,
                Margin = new Thickness(28, 18, 0, 0),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top
            });

            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, 0, 20)
            };

            for (int i = 0; i < panels.Length; i++)
            {
                var p = panels[i];
                double pw = (p.Image.PixelWidth / 2.0) * panelScale;
                double ph = (p.Image.PixelHeight / 2.0) * panelScale;
                var col = new StackPanel { Margin = new Thickness(i == 0 ? 0 : gap, 0, 0, 0) };
                col.Children.Add(new TextBlock
                {
                    Text = p.Label,
                    FontSize = 12, FontWeight = FontWeights.Medium,
                    Foreground = new SolidColorBrush(Color.FromRgb(190, 206, 228)),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, 6)
                });
                col.Children.Add(new Image { Source = p.Image, Width = pw, Height = ph });
                row.Children.Add(col);
            }

            canvas.Children.Add(row);
            SavePng(RenderVisual(canvas, W, H, 1.5), path);
        }

        private static void SavePng(BitmapSource bmp, string path)
        {
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(bmp));
            using var fs = File.Create(path);
            encoder.Save(fs);
        }
    }
}
