using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;

namespace Win11NetspeedFull
{
    internal static class ScreenshotCapture
    {
        public static void CaptureAll(string outDir)
        {
            Directory.CreateDirectory(outDir);

            // Preserve original user settings
            var s = AppSettings.Shared.Data;
            var origTheme = s.Theme;
            var origLang = s.Language;
            var origPinned = new List<MonitorTab>(s.PinnedTabs);
            bool origClickThrough = s.PinnedOverlayClickThrough;
            double origOpacity = s.PinnedOverlayOpacity;
            bool origShowCpu = s.ShowMenuCpu, origShowCpuT = s.ShowMenuCpuTemp;
            bool origShowGpu = s.ShowMenuGpu, origShowGpuT = s.ShowMenuGpuTemp;
            bool origShowRam = s.ShowMenuRam, origShowFps = s.ShowMenuFps, origShowFan = s.ShowMenuFan;

            try
            {
                s.Language = AppLanguage.Vi;
                s.Theme = AppTheme.Dark;
                s.ShowUpload = true; s.ShowDownload = true;
                s.HideArrows = false; s.HideUnit = false;
                s.ShowMenuCpu = true; s.ShowMenuCpuTemp = true;
                s.ShowMenuGpu = true; s.ShowMenuGpuTemp = true;
                s.ShowMenuRam = true; s.ShowMenuFps = true; s.ShowMenuFan = true;
                s.PinnedTabs = new List<MonitorTab> { MonitorTab.GpuFps, MonitorTab.ThermalFan, MonitorTab.Network };
                s.FanMode = FanControlMode.AutoTemp; s.FanPreset = FanPreset.Balanced;
                KeepAwakeManager.Shared.Activate(KeepAwakePreset.Hour1);
                s.PinnedOverlayClickThrough = false;
                s.PinnedOverlayOpacity = 0.94;

                var snap = BuildRichDemoSnapshot();
                var demoBlocked = BuildDemoBlocked();

                // 1. Taskbar Pro Strip (Windows 11) + 9-Tab Network Spline HUD (Dark)
                CaptureTaskbarAndNetwork(snap, demoBlocked, Path.Combine(outDir, "full_01_taskbar_pro_and_network.png"));

                // 2. Hardware Pro Trio: CPU (Clock/Temp/W) + GPU/FPS (DXGI ETW 144 FPS) + Disk (NVMe SMART/Partitions)
                CapturePopupTrio(snap, demoBlocked,
                    new[] { (MonitorTab.Cpu, "CPU · Xung nhịp, Nhiệt độ & Công suất"), (MonitorTab.GpuFps, "GPU & FPS · DXGI ETW (An toàn Anti-Cheat)"), (MonitorTab.Disk, "Ổ cứng · Read/Write, SMART & Phân vùng") },
                    "Win11Netspeed Full v2.1.0 — Giám sát phần cứng chuyên sâu (CPU · GPU/FPS · Ổ cứng)",
                    Path.Combine(outDir, "full_02_cpu_gpu_fps_disk.png"));

                // 3. Thermal/Fan + Battery/Power Plan + Live TCP/UDP Connections
                CapturePopupTrio(snap, demoBlocked,
                    new[] { (MonitorTab.ThermalFan, "Nhiệt độ đa vùng & Quạt RPM/PWM"), (MonitorTab.Battery, "Pin (W/V/A) & Chuyển đổi nhanh Power Plan"), (MonitorTab.Connections, "Kết nối TCP/UDP trực tiếp (Copy IP / Ngắt)") },
                    "Win11Netspeed Full v2.1.0 — Nhiệt độ/Quạt · Pin & Power Plan · Kết nối TCP/UDP",
                    Path.Combine(outDir, "full_03_thermal_fan_battery_sockets.png"));

                // 4. Pop-Out Pinned Tab HUDs (Gaming Click-Through Overlay) + Desktop Widget + Blocked Tab
                CapturePinnedOverlaysAndWidget(snap, demoBlocked, Path.Combine(outDir, "full_04_pinned_tabs_gaming_overlay.png"));

                // 5. Full Settings (Pinned Tab Selector + Win 11 Taskbar Pro + Overheat Alerts + Updater + 5 Apps)
                CaptureSettingsShowcase(Path.Combine(outDir, "full_05_settings_full_pinned_alerts.png"));

                // 6. 4 Themes Showcase (Light, AMOLED, Midnight Blue, Emerald) on Upgraded 9-Tab Pro Spline UI
                CaptureThemesShowcase(snap, demoBlocked, Path.Combine(outDir, "full_06_themes_full_showcase.png"));
            }
            finally
            {
                s.Theme = origTheme; s.Language = origLang; s.PinnedTabs = origPinned;
                s.PinnedOverlayClickThrough = origClickThrough; s.PinnedOverlayOpacity = origOpacity;
                s.ShowMenuCpu = origShowCpu; s.ShowMenuCpuTemp = origShowCpuT;
                s.ShowMenuGpu = origShowGpu; s.ShowMenuGpuTemp = origShowGpuT;
                s.ShowMenuRam = origShowRam; s.ShowMenuFps = origShowFps; s.ShowMenuFan = origShowFan;
            }
        }

        private static BitmapSource RenderVisual(FrameworkElement fe, double width, double height, double scale = 2.0)
        {
            if (fe.Parent is ContentControl cc) cc.Content = null;
            else if (fe.Parent is Decorator dec) dec.Child = null;
            else if (fe.Parent is Panel pnl) pnl.Children.Remove(fe);

            // Wrap in transparent Grid so outer border shadows/margins never clip!
            var host = new Grid { Width = width, Height = height, Background = Brushes.Transparent };
            host.Children.Add(fe);
            host.Measure(new Size(width, height));
            host.Arrange(new Rect(0, 0, width, height));
            host.UpdateLayout();

            int pw = (int)Math.Ceiling(width * scale);
            int ph = (int)Math.Ceiling(height * scale);
            var rtb = new RenderTargetBitmap(pw, ph, 96.0 * scale, 96.0 * scale, PixelFormats.Pbgra32);
            rtb.Render(host);
            rtb.Freeze();
            return rtb;
        }

        private static void SaveComposite(FrameworkElement scene, double width, double height, string path, double scale = 2.0)
        {
            var bmp = RenderVisual(scene, width, height, scale);
            var enc = new PngBitmapEncoder();
            enc.Frames.Add(BitmapFrame.Create(bmp));
            using var fs = File.Create(path);
            enc.Save(fs);
        }

        private static Border MakeBackdrop(double w, double h) => new()
        {
            Width = w,
            Height = h,
            Background = new LinearGradientBrush(
                Color.FromRgb(10, 15, 28),
                Color.FromRgb(22, 34, 60),
                new Point(0, 0), new Point(1, 1))
        };

        private static BitmapSource RenderPopupForTab(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked, MonitorTab tab, AppTheme theme)
        {
            AppSettings.Shared.Data.Theme = theme;
            var pop = new MonitorPopupWindow { PreviewBlockedOverride = blocked };
            pop.SelectTab(tab);
            pop.ApplyThemeAndChrome();
            pop.ForceUpdateSnapshot(snap);
            return RenderVisual((FrameworkElement)pop.Content, pop.Width, pop.Height);
        }

        private static void CaptureTaskbarAndNetwork(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked, string path)
        {
            const double W = 1260, H = 760;
            var popBmp = RenderPopupForTab(snap, blocked, MonitorTab.Network, AppTheme.Dark);

            var stripWin = new TaskbarSpeedStripWindow();
            stripWin.UpdateMetrics(snap);
            stripWin.ApplyTaskbarColors(forceDark: true);
            var stripEl = (FrameworkElement)stripWin.Content;
            stripWin.Content = null;
            stripEl.Measure(new Size(900, 48));
            var stripBmp = RenderVisual(stripEl, Math.Ceiling(stripEl.DesiredSize.Width) + 12, 38);

            var root = new Grid { Width = W, Height = H };
            root.Children.Add(MakeBackdrop(W, H));

            // Title badge
            var titleStack = new StackPanel { Margin = new Thickness(34, 24, 0, 0), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top };
            titleStack.Children.Add(new TextBlock { Text = "Win11Netspeed Full v2.1.0", FontSize = 23, FontWeight = FontWeights.Bold, Foreground = Brushes.White });
            titleStack.Children.Add(new TextBlock
            {
                Text = "Thanh Taskbar Pro (Tốc độ mạng + CPU/GPU/Nhiệt độ + RAM + FPS + Quạt) & Bảng 9 Tab Biểu đồ Spline mượt",
                FontSize = 12.8, Foreground = ThemePalette.B(220, 185, 206, 238), Margin = new Thickness(0, 4, 0, 0)
            });
            root.Children.Add(titleStack);

            // Popup anchored neatly above Windows 11 taskbar
            var popImg = new System.Windows.Controls.Image
            {
                Source = popBmp, Width = 508, Height = 592,
                HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, 34, 66)
            };
            root.Children.Add(popImg);

            // Feature callouts on the left side
            var calloutCard = new Border
            {
                Width = 540, CornerRadius = new CornerRadius(16), Padding = new Thickness(24, 20, 24, 20),
                Background = ThemePalette.B(188, 17, 24, 39), BorderBrush = ThemePalette.B(60, 148, 163, 184), BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(34, 20, 0, 32)
            };
            var cs = new StackPanel();
            cs.Children.Add(new TextBlock { Text = "Điểm nổi bật bản Full v2.1.0 · 100% Vector SVG", FontSize = 15, FontWeight = FontWeights.Bold, Foreground = ThemePalette.B(255, 56, 189, 248), Margin = new Thickness(0, 0, 0, 12) });
            (SvgIcon Icon, SolidColorBrush Color, string Text)[] bullets =
            {
                (SvgIcon.Bolt, ThemePalette.B(255, 56, 189, 248), "Taskbar Win 11 22H2–25H2 Pro: hiển thị đồng thời ↑/↓, CPU % + °C, GPU % + °C, RAM, FPS & Quạt RPM"),
                (SvgIcon.ChartSpline, ThemePalette.B(255, 52, 211, 153), "Biểu đồ Pro Spline (Catmull-Rom Bezier): mượt mà, đa đường, Min/Avg/Peak + Hover xem giá trị chính xác"),
                (SvgIcon.Pin, ThemePalette.B(255, 167, 139, 250), "Ghim từng tab nổi độc lập (Pinned Tab HUD) + chế độ Gaming Xuyên Chuột (Ctrl+Shift+O)"),
                (SvgIcon.Thermometer, ThemePalette.B(255, 251, 146, 60), "Cảm biến phần cứng đầy đủ: nhiệt độ đa vùng, xung nhịp GHz, VRAM, SMART ổ cứng, tốc độ quạt"),
                (SvgIcon.GpuGamepad, ThemePalette.B(255, 74, 222, 128), "FPS & Frametime (ms) bằng Windows DXGI ETW — không inject DLL, 100% an toàn Anti-Cheat"),
                (SvgIcon.Connections, ThemePalette.B(255, 45, 212, 191), "Xem kết nối TCP/UDP trực tiếp, chặn mạng WFP từng app, chuyển Power Plan & xuất log CSV")
            };
            foreach (var b in bullets)
            {
                var row = new Grid { Margin = new Thickness(0, 0, 0, 9) };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(30) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                var badge = UiFactory.TintedSvgBadge(b.Icon, b.Color, boxSize: 22, iconSize: 12.5);
                badge.VerticalAlignment = VerticalAlignment.Top;
                badge.HorizontalAlignment = HorizontalAlignment.Left;
                Grid.SetColumn(badge, 0);
                var tb = new TextBlock { Text = b.Text, FontSize = 12.0, Foreground = ThemePalette.B(240, 226, 232, 240), TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(tb, 1);
                row.Children.Add(badge);
                row.Children.Add(tb);
                cs.Children.Add(row);
            }
            calloutCard.Child = cs;
            root.Children.Add(calloutCard);

            // Realistic Windows 11 24H2/25H2 Taskbar at bottom (100% Vector SVG icons!)
            var taskbar = new Border
            {
                Height = 52, VerticalAlignment = VerticalAlignment.Bottom,
                Background = ThemePalette.B(238, 18, 22, 32),
                BorderBrush = ThemePalette.B(50, 255, 255, 255), BorderThickness = new Thickness(0, 1, 0, 0)
            };
            var tbGrid = new Grid { Margin = new Thickness(18, 0, 18, 0) };
            var startIcons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
            (SvgIcon Icon, SolidColorBrush Tint)[] tbApps =
            {
                (SvgIcon.WinLogo, ThemePalette.B(255, 56, 189, 248)),
                (SvgIcon.Search, ThemePalette.B(235, 226, 232, 240)),
                (SvgIcon.Folder, ThemePalette.B(255, 251, 191, 36)),
                (SvgIcon.Globe, ThemePalette.B(255, 96, 165, 250)),
                (SvgIcon.Terminal, ThemePalette.B(235, 226, 232, 240)),
                (SvgIcon.GpuGamepad, ThemePalette.B(255, 167, 139, 250))
            };
            foreach (var app in tbApps)
                startIcons.Children.Add(new Border
                {
                    Width = 34, Height = 34, Margin = new Thickness(3, 0, 3, 0), CornerRadius = new CornerRadius(7),
                    Background = ThemePalette.B(24, 255, 255, 255),
                    Child = SvgIcons.Create(app.Icon, app.Tint, 15.5, 1.9)
                });
            tbGrid.Children.Add(startIcons);

            // Right tray + our Pro Strip
            var rightTray = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            rightTray.Children.Add(new System.Windows.Controls.Image { Source = stripBmp, Height = 38, Stretch = Stretch.Uniform, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) });
            var trayFg = ThemePalette.B(230, 238, 242, 248);
            foreach (var tIco in new[] { SvgIcon.Wifi, SvgIcon.AppSpeaker, SvgIcon.Battery })
            {
                var el = SvgIcons.Create(tIco, trayFg, 13.5, 1.8);
                if (el is FrameworkElement tfe) tfe.Margin = new Thickness(0, 0, 9, 0);
                rightTray.Children.Add(el);
            }
            var clock = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(2, 0, 0, 0) };
            clock.Children.Add(new TextBlock { Text = "22:15", FontSize = 10.8, Foreground = trayFg, HorizontalAlignment = HorizontalAlignment.Right });
            clock.Children.Add(new TextBlock { Text = "26/12/2026", FontSize = 10.2, Foreground = ThemePalette.B(190, 203, 213, 225), HorizontalAlignment = HorizontalAlignment.Right });
            rightTray.Children.Add(clock);
            tbGrid.Children.Add(rightTray);

            taskbar.Child = tbGrid;
            root.Children.Add(taskbar);

            SaveComposite(root, W, H, path);
        }

        private static void CapturePopupTrio(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked,
            (MonitorTab Tab, string Caption)[] items, string header, string path)
        {
            const double W = 1620, H = 696;
            var root = new Grid { Width = W, Height = H };
            root.Children.Add(MakeBackdrop(W, H));

            var stack = new StackPanel { Margin = new Thickness(26, 20, 26, 20) };
            stack.Children.Add(new TextBlock { Text = header, FontSize = 20, FontWeight = FontWeights.Bold, Foreground = Brushes.White, Margin = new Thickness(6, 0, 0, 14) });

            var row = new Grid();
            for (int i = 0; i < 3; i++) row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int i = 0; i < items.Length; i++)
            {
                var bmp = RenderPopupForTab(snap, blocked, items[i].Tab, AppTheme.Dark);
                var col = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
                col.Children.Add(new TextBlock { Text = items[i].Caption, FontSize = 12.2, FontWeight = FontWeights.SemiBold, Foreground = ThemePalette.B(235, 147, 197, 253), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 6) });
                col.Children.Add(new System.Windows.Controls.Image { Source = bmp, Width = 508, Height = 592 });
                Grid.SetColumn(col, i);
                row.Children.Add(col);
            }
            stack.Children.Add(row);
            root.Children.Add(stack);

            SaveComposite(root, W, H, path);
        }

        private static void CapturePinnedOverlaysAndWidget(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked, string path)
        {
            const double W = 1480, H = 740;
            var root = new Grid { Width = W, Height = H };
            root.Children.Add(MakeBackdrop(W, H));

            var title = new StackPanel { Margin = new Thickness(32, 22, 0, 0), VerticalAlignment = VerticalAlignment.Top };
            title.Children.Add(new TextBlock { Text = "Win11Netspeed Full — Ghim từng Tab nổi độc lập, Gaming Overlay & Firewall WFP", FontSize = 20, FontWeight = FontWeights.Bold, Foreground = Brushes.White });
            title.Children.Add(new TextBlock { Text = "Nhấn Ghim tab ở bất kỳ tab nào (hoặc chọn trong Cài đặt) để tách thẻ HUD nổi · Ctrl+Shift+O bật/tắt Gaming Xuyên Chuột", FontSize = 12.5, Foreground = ThemePalette.B(220, 185, 206, 238), Margin = new Thickness(0, 4, 0, 0) });
            root.Children.Add(title);

            // Left: 3 Pinned Tab Mini HUDs (2 interactive + 1 Gaming Click-Through) + Desktop Widget
            var leftGrid = new Grid { Width = 860, Height = 590, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(32, 0, 0, 32) };
            leftGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            leftGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            leftGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            leftGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            leftGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Render 5 distinct Pinned Tab HUDs + Widget
            (MonitorTab Tab, bool ClickThrough, string Label, int R, int C)[] cards =
            {
                (MonitorTab.GpuFps, true, "Tab GPU/FPS (Chế độ Gaming Xuyên Chuột)", 0, 0),
                (MonitorTab.ThermalFan, false, "Tab Nhiệt độ & Quạt nổi", 0, 1),
                (MonitorTab.Network, false, "Tab Mạng (Đa đường Spline ↑/↓)", 1, 0),
                (MonitorTab.Cpu, false, "Tab CPU (Tải % + Nhiệt độ °C + GHz)", 1, 1),
                (MonitorTab.Disk, false, "Tab Ổ cứng NVMe (Read/Write + SMART)", 2, 0)
            };

            foreach (var c in cards)
            {
                AppSettings.Shared.Data.PinnedOverlayClickThrough = c.ClickThrough;
                var hud = new PinnedTabHudWindow(c.Tab);
                hud.ApplyThemeAndOverlaySettings();
                hud.UpdateSnapshot(snap);
                var bmp = RenderVisual((FrameworkElement)hud.Content, hud.Width, hud.Height);

                var box = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
                box.Children.Add(new TextBlock { Text = c.Label, FontSize = 11.2, FontWeight = FontWeights.SemiBold, Foreground = c.ClickThrough ? ThemePalette.B(255, 74, 222, 128) : ThemePalette.B(220, 196, 210, 232), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 2) });
                box.Children.Add(new System.Windows.Controls.Image { Source = bmp, Width = hud.Width, Height = hud.Height });
                Grid.SetRow(box, c.R); Grid.SetColumn(box, c.C);
                leftGrid.Children.Add(box);
            }
            AppSettings.Shared.Data.PinnedOverlayClickThrough = false;

            // Desktop Widget at (2, 1)
            var widget = new DesktopWidgetWindow();
            widget.ApplyTheme();
            widget.UpdateMetrics(snap);
            var wBmp = RenderVisual((FrameworkElement)widget.Content, widget.Width, widget.Height);
            var wBox = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            wBox.Children.Add(new TextBlock { Text = "Desktop Widget Tổng hợp (Net · CPU · GPU · RAM · Pin)", FontSize = 11.2, FontWeight = FontWeights.SemiBold, Foreground = ThemePalette.B(255, 251, 146, 60), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 2) });
            wBox.Children.Add(new System.Windows.Controls.Image { Source = wBmp, Width = widget.Width, Height = widget.Height });
            Grid.SetRow(wBox, 2); Grid.SetColumn(wBox, 1);
            leftGrid.Children.Add(wBox);

            root.Children.Add(leftGrid);

            // Right: Blocked Apps (Windows Firewall WFP) popup
            var blkBmp = RenderPopupForTab(snap, blocked, MonitorTab.Blocked, AppTheme.Dark);
            var rightCol = new StackPanel { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 32, 32) };
            rightCol.Children.Add(new TextBlock { Text = "Tab Đã chặn · Windows Firewall WFP (Không hiện UAC lặp)", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = ThemePalette.B(255, 248, 113, 113), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 6) });
            rightCol.Children.Add(new System.Windows.Controls.Image { Source = blkBmp, Width = 508, Height = 592 });
            root.Children.Add(rightCol);

            SaveComposite(root, W, H, path);
        }

        private static void CaptureSettingsShowcase(string path)
        {
            const double W = 1520, H = 760;
            AppSettings.Shared.Data.Theme = AppTheme.Dark;

            // Render Settings window at 3 scroll offsets to show ALL sections clearly
            BitmapSource RenderSettingsAt(double scrollY)
            {
                var win = new SettingsWindow();
                win.RebuildControls();
                var rootEl = (FrameworkElement)win.Content;
                win.Content = null;

                var host = new Grid { Width = win.Width, Height = win.Height, Background = Brushes.Transparent };
                host.Children.Add(rootEl);
                host.Measure(new Size(win.Width, win.Height));
                host.Arrange(new Rect(0, 0, win.Width, win.Height));
                host.UpdateLayout();

                if (FindVisualChild<ScrollViewer>(host) is { } sv)
                {
                    sv.ScrollToVerticalOffset(scrollY);
                    host.UpdateLayout();
                }

                int pw = (int)Math.Ceiling(win.Width * 2.0);
                int ph = (int)Math.Ceiling(win.Height * 2.0);
                var rtb = new RenderTargetBitmap(pw, ph, 192, 192, PixelFormats.Pbgra32);
                rtb.Render(host);
                rtb.Freeze();
                return rtb;
            }

            var topBmp = RenderSettingsAt(0);
            var midBmp = RenderSettingsAt(560);
            var botBmp = RenderSettingsAt(1400);

            var root = new Grid { Width = W, Height = H };
            root.Children.Add(MakeBackdrop(W, H));

            var stack = new StackPanel { Margin = new Thickness(24, 18, 24, 18) };
            stack.Children.Add(new TextBlock { Text = "Win11Netspeed Full v2.1.0 — Cài đặt toàn diện (Chọn Tab Ghim nổi · Taskbar Pro · Cảnh báo nhiệt · Updater & 5 App)", FontSize = 18.5, FontWeight = FontWeights.Bold, Foreground = Brushes.White, Margin = new Thickness(8, 0, 0, 12) });

            var row = new Grid();
            for (int i = 0; i < 3; i++) row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            (BitmapSource Bmp, string Cap)[] cols =
            {
                (topBmp, "1. Chọn Ghim từng Tab nổi & Gaming Overlay"),
                (midBmp, "2. Thanh Taskbar Win 11 Pro & Cảnh báo quá nhiệt"),
                (botBmp, "3. Giao diện, Cập nhật SHA-256 & 5 App trisanghy")
            };

            for (int i = 0; i < 3; i++)
            {
                var sp = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
                sp.Children.Add(new TextBlock { Text = cols[i].Cap, FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = ThemePalette.B(235, 147, 197, 253), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 6) });
                sp.Children.Add(new System.Windows.Controls.Image { Source = cols[i].Bmp, Width = 472, Height = 668 });
                Grid.SetColumn(sp, i);
                row.Children.Add(sp);
            }
            stack.Children.Add(row);
            root.Children.Add(stack);

            SaveComposite(root, W, H, path);
        }

        private static void CaptureThemesShowcase(SessionMonitorSnapshot snap, List<BlockedAppRecord> blocked, string path)
        {
            const double W = 1720, H = 620;
            var root = new Grid { Width = W, Height = H };
            root.Children.Add(MakeBackdrop(W, H));

            var stack = new StackPanel { Margin = new Thickness(24, 18, 24, 18) };
            stack.Children.Add(new TextBlock { Text = "Win11Netspeed Full — 9 Giao diện (Theme) hỗ trợ Biểu đồ Pro Spline", FontSize = 19, FontWeight = FontWeights.Bold, Foreground = Brushes.White, Margin = new Thickness(6, 0, 0, 12) });

            var row = new Grid();
            for (int i = 0; i < 4; i++) row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            (AppTheme Theme, MonitorTab Tab, string Cap)[] themes =
            {
                (AppTheme.Light, MonitorTab.Network, "Sáng (Light) · Tab Mạng"),
                (AppTheme.Amoled, MonitorTab.GpuFps, "AMOLED Thuần Đen · Tab GPU/FPS"),
                (AppTheme.MidnightBlue, MonitorTab.ThermalFan, "Xanh Đêm (Midnight) · Tab Nhiệt/Quạt"),
                (AppTheme.Emerald, MonitorTab.Disk, "Ngọc Lục Bảo (Emerald) · Tab Ổ cứng")
            };

            for (int i = 0; i < 4; i++)
            {
                var bmp = RenderPopupForTab(snap, blocked, themes[i].Tab, themes[i].Theme);
                var sp = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
                sp.Children.Add(new TextBlock { Text = themes[i].Cap, FontSize = 11.8, FontWeight = FontWeights.SemiBold, Foreground = ThemePalette.B(235, 226, 232, 240), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 6) });
                sp.Children.Add(new System.Windows.Controls.Image { Source = bmp, Width = 408, Height = 476 });
                Grid.SetColumn(sp, i);
                row.Children.Add(sp);
            }
            stack.Children.Add(row);
            root.Children.Add(stack);

            SaveComposite(root, W, H, path);
        }

        private static T? FindVisualChild<T>(DependencyObject parent) where T : DependencyObject
        {
            int count = VisualTreeHelper.GetChildrenCount(parent);
            for (int i = 0; i < count; i++)
            {
                var child = VisualTreeHelper.GetChild(parent, i);
                if (child is T matched) return matched;
                var nested = FindVisualChild<T>(child);
                if (nested != null) return nested;
            }
            return null;
        }

        private static SessionMonitorSnapshot BuildRichDemoSnapshot()
        {
            var hw = new HardwareSnapshot
            {
                CpuName = "Intel Core i9-14900K (24C/32T)",
                CpuPackageTempC = 64.5,
                CpuAvgClockMHz = 5180,
                CpuBoostClockMHz = 5800,
                CpuPowerW = 74.2,

                GpuName = "NVIDIA GeForce RTX 4080 SUPER",
                GpuLoadPercent = 68.4,
                GpuCoreTempC = 67.2,
                GpuHotspotTempC = 79.4,
                GpuCoreClockMHz = 2745,
                GpuMemClockMHz = 1438,
                GpuVramUsedMB = 8040,
                GpuVramTotalMB = 16384,
                GpuPowerW = 218.5,

                TotalDiskReadMBps = 1420.6,
                TotalDiskWriteMBps = 684.2,
                DiskActivePercent = 41.5,

                PrimaryFanRpm = 1380,
                Thermals = new List<ThermalSensorItem>
                {
                    new() { Zone = "CPU", Name = "CPU Package", TempC = 64.5, MaxTempC = 71.0 },
                    new() { Zone = "CPU", Name = "CPU P-Core Max", TempC = 62.0, MaxTempC = 69.5 },
                    new() { Zone = "GPU", Name = "RTX 4080 Core", TempC = 67.2, MaxTempC = 72.0 },
                    new() { Zone = "GPU", Name = "RTX 4080 Hotspot", TempC = 79.4, MaxTempC = 83.2 },
                    new() { Zone = "Mainboard", Name = "VRM MOS", TempC = 49.0, MaxTempC = 53.0 },
                    new() { Zone = "Disk", Name = "Samsung 990 PRO 2TB", TempC = 44.0, MaxTempC = 47.0 },
                    new() { Zone = "Battery", Name = "Battery Pack", TempC = 33.2, MaxTempC = 35.0 }
                },
                Fans = new List<FanSensorItem>
                {
                    new() { Source = "CPU", Name = "CPU AIO Pump / Fan", Rpm = 1380, DutyPercent = 58 },
                    new() { Source = "GPU", Name = "GPU Fan #1 (Triple Axial)", Rpm = 1620, DutyPercent = 54 },
                    new() { Source = "Chassis", Name = "Front Intake 140mm", Rpm = 1050, DutyPercent = 45 },
                    new() { Source = "Chassis", Name = "Rear Exhaust 120mm", Rpm = 980, DutyPercent = 42 }
                },
                Drives = new List<DiskDriveTelemetry>
                {
                    new() { Name = "Samsung 990 PRO 2TB NVMe", ReadMBps = 1180.4, WriteMBps = 542.0, ActivePercent = 38, TempC = 44, SmartLifePercent = 98, TotalWrittenGB = 14820 },
                    new() { Name = "WD Black SN850X 2TB NVMe", ReadMBps = 240.2, WriteMBps = 142.2, ActivePercent = 14, TempC = 41, SmartLifePercent = 99, TotalWrittenGB = 6240 }
                },
                Partitions = new List<PartitionTelemetry>
                {
                    new() { Root = @"C:\", VolumeLabel = "Windows 11", UsedBytes = 612UL * 1073741824UL, TotalBytes = 1000UL * 1073741824UL },
                    new() { Root = @"D:\", VolumeLabel = "Games & Media", UsedBytes = 948UL * 1073741824UL, TotalBytes = 2000UL * 1073741824UL }
                },
                Fps = new FpsTelemetry
                {
                    IsActive = true,
                    CurrentFps = 144,
                    OnePercentLowFps = 118,
                    FrametimeMs = 6.9,
                    ActiveAppName = "Cyberpunk2077"
                },
                HasOverheatAlert = false,
                AlertSummary = ""
            };

            return new SessionMonitorSnapshot
            {
                StartTime = DateTime.UtcNow.AddMinutes(-42),
                HasInitialized = true,
                SystemDownBps = 48.6 * 1024 * 1024,
                SystemUpBps = 14.2 * 1024 * 1024,
                SessionTotalDownBytes = 14_820_000_000UL,
                SessionTotalUpBytes = 3_410_000_000UL,
                SystemCpuPercent = 36.4,
                PeakSystemCpuPercent = 78.2,
                SystemRamUsedBytes = 18_600_000_000UL,
                SystemRamTotalBytes = 34_359_738_368UL,
                PeakSystemRamBytes = 22_400_000_000UL,
                ActivePowerPlan = PowerPlanKind.Balanced,
                Battery = new BatteryStatus
                {
                    HasBattery = true, Percent = 84, IsCharging = true, IsPluggedIn = true,
                    PowerWatts = 62.4, BatteryVoltageV = 20.1, BatteryAmps = 3.10,
                    MinutesToFull = 26, HealthPercent = 96, CycleCount = 48, TemperatureC = 33.2
                },
                Hardware = hw,
                NetDownHistory = new() { 14200, 18500, 22100, 31400, 28900, 42600, 38100, 51200, 47800, 44200, 53600, 49100, 46800, 52400, 49766 },
                NetUpHistory = new() { 4100, 6200, 5800, 9400, 11200, 10800, 13400, 12900, 15100, 14600, 13800, 16200, 14900, 14100, 14540 },
                CpuHistory = new() { 24, 28, 31, 44, 52, 48, 39, 35, 42, 47, 41, 38, 34, 39, 36.4 },
                CpuTempHistory = new() { 54, 56, 58, 63, 68, 67, 62, 60, 64, 67, 65, 63, 62, 65, 64.5 },
                GpuLoadHistory = new() { 48, 55, 61, 67, 74, 72, 69, 66, 71, 75, 70, 67, 65, 69, 68.4 },
                GpuTempHistory = new() { 58, 60, 63, 65, 69, 70, 68, 66, 67, 69, 68, 67, 66, 67, 67.2 },
                FpsHistory = new() { 132, 138, 142, 139, 144, 143, 136, 141, 144, 140, 138, 143, 144, 142, 144 },
                FrametimeHistory = new() { 7.6, 7.2, 7.0, 7.2, 6.9, 7.0, 7.4, 7.1, 6.9, 7.1, 7.2, 7.0, 6.9, 7.0, 6.9 },
                RamHistory = new() { 46, 47, 48, 50, 52, 53, 54, 53, 55, 56, 55, 54, 54, 54, 54.1 },
                DiskReadHistory = new() { 320, 540, 890, 1240, 1680, 1520, 1180, 960, 1340, 1590, 1480, 1290, 1380, 1460, 1420.6 },
                DiskWriteHistory = new() { 180, 260, 410, 520, 740, 690, 580, 490, 610, 720, 660, 640, 670, 695, 684.2 },
                BatteryPercentHistory = new() { 68, 70, 71, 73, 74, 76, 77, 79, 80, 81, 82, 83, 83, 84, 84 },
                BatteryWattsHistory = new() { 58.2, 61.5, 64.0, 65.2, 64.8, 63.4, 62.9, 63.1, 62.5, 62.0, 61.8, 62.2, 62.6, 62.5, 62.4 },
                NetworkApps = new()
                {
                    new() { Target = new() { Key = "steam", DisplayName = "Steam", ExePath = @"C:\Program Files (x86)\Steam\steam.exe", Pids = new() { 4120 } }, LiveDownBps = 28.4 * 1048576, LiveUpBps = 2.1 * 1048576, SessionDownBytes = 9_420_000_000UL, SessionUpBytes = 410_000_000UL },
                    new() { Target = new() { Key = "chrome", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 8210 } }, LiveDownBps = 11.2 * 1048576, LiveUpBps = 3.8 * 1048576, SessionDownBytes = 3_210_000_000UL, SessionUpBytes = 820_000_000UL },
                    new() { Target = new() { Key = "discord", DisplayName = "Discord", ExePath = @"C:\Users\User\AppData\Local\Discord\Discord.exe", Pids = new() { 9144 } }, LiveDownBps = 3.4 * 1048576, LiveUpBps = 4.9 * 1048576, SessionDownBytes = 940_000_000UL, SessionUpBytes = 1_120_000_000UL },
                    new() { Target = new() { Key = "vscode", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 5412 } }, LiveDownBps = 2.6 * 1048576, LiveUpBps = 1.9 * 1048576, SessionDownBytes = 680_000_000UL, SessionUpBytes = 520_000_000UL },
                    new() { Target = new() { Key = "spotify", DisplayName = "Spotify", ExePath = @"C:\Users\User\AppData\Roaming\Spotify\Spotify.exe", Pids = new() { 6822 } }, LiveDownBps = 1.4 * 1048576, LiveUpBps = 0.3 * 1048576, SessionDownBytes = 410_000_000UL, SessionUpBytes = 95_000_000UL }
                },
                CpuApps = new()
                {
                    new() { Target = new() { Key = "cp2077", DisplayName = "Cyberpunk 2077", ExePath = @"D:\Games\Cyberpunk 2077\bin\x64\Cyberpunk2077.exe", Pids = new() { 11200 } }, CurrentPercent = 18.6, PeakPercent = 44.2 },
                    new() { Target = new() { Key = "chrome", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 8210 } }, CurrentPercent = 7.2, PeakPercent = 19.4 },
                    new() { Target = new() { Key = "vscode", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 5412 } }, CurrentPercent = 4.5, PeakPercent = 14.8 },
                    new() { Target = new() { Key = "discord", DisplayName = "Discord", ExePath = @"C:\Users\User\AppData\Local\Discord\Discord.exe", Pids = new() { 9144 } }, CurrentPercent = 2.9, PeakPercent = 8.1 },
                    new() { Target = new() { Key = "obs", DisplayName = "OBS Studio", ExePath = @"C:\Program Files\obs-studio\bin\64bit\obs64.exe", Pids = new() { 7710 } }, CurrentPercent = 2.1, PeakPercent = 6.4 }
                },
                RamApps = new()
                {
                    new() { Target = new() { Key = "cp2077", DisplayName = "Cyberpunk 2077", ExePath = @"D:\Games\Cyberpunk 2077\bin\x64\Cyberpunk2077.exe", Pids = new() { 11200 } }, CurrentBytes = 6_480_000_000UL, PeakBytes = 7_120_000_000UL },
                    new() { Target = new() { Key = "chrome", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 8210 } }, CurrentBytes = 4_120_000_000UL, PeakBytes = 4_890_000_000UL },
                    new() { Target = new() { Key = "vscode", DisplayName = "Visual Studio Code", ExePath = @"C:\Users\User\AppData\Local\Programs\Microsoft VS Code\Code.exe", Pids = new() { 5412 } }, CurrentBytes = 2_310_000_000UL, PeakBytes = 2_680_000_000UL },
                    new() { Target = new() { Key = "discord", DisplayName = "Discord", ExePath = @"C:\Users\User\AppData\Local\Discord\Discord.exe", Pids = new() { 9144 } }, CurrentBytes = 1_140_000_000UL, PeakBytes = 1_350_000_000UL }
                },
                EnergyApps = new()
                {
                    new() { Target = new() { Key = "cp2077", DisplayName = "Cyberpunk 2077", ExePath = @"D:\Games\Cyberpunk 2077\bin\x64\Cyberpunk2077.exe", Pids = new() { 11200 } }, EnergyImpact = 62.4, PeakImpact = 88.0, CpuPercent = 18.6 },
                    new() { Target = new() { Key = "chrome", DisplayName = "Google Chrome", ExePath = @"C:\Program Files\Google\Chrome\Application\chrome.exe", Pids = new() { 8210 } }, EnergyImpact = 24.8, PeakImpact = 41.2, CpuPercent = 7.2 },
                    new() { Target = new() { Key = "discord", DisplayName = "Discord", ExePath = @"C:\Users\User\AppData\Local\Discord\Discord.exe", Pids = new() { 9144 } }, EnergyImpact = 11.4, PeakImpact = 18.5, CpuPercent = 2.9 }
                },
                Connections = new()
                {
                    new() { Pid = 4120, AppName = "Steam", Protocol = "TCP", LocalEndpoint = "192.168.1.24:54812", RemoteIp = "155.133.255.98", RemotePort = 443, State = "ESTABLISHED", RawRemoteAddr = 1 },
                    new() { Pid = 8210, AppName = "Google Chrome", Protocol = "TCP", LocalEndpoint = "192.168.1.24:55104", RemoteIp = "142.250.199.78", RemotePort = 443, State = "ESTABLISHED", RawRemoteAddr = 1 },
                    new() { Pid = 9144, AppName = "Discord", Protocol = "UDP", LocalEndpoint = "192.168.1.24:50008", RemoteIp = "162.159.136.234", RemotePort = 50002, State = "UDP" },
                    new() { Pid = 5412, AppName = "Visual Studio Code", Protocol = "TCP", LocalEndpoint = "192.168.1.24:55219", RemoteIp = "140.82.121.4", RemotePort = 443, State = "ESTABLISHED", RawRemoteAddr = 1 },
                    new() { Pid = 6822, AppName = "Spotify", Protocol = "TCP", LocalEndpoint = "192.168.1.24:55301", RemoteIp = "35.186.224.25", RemotePort = 4070, State = "ESTABLISHED", RawRemoteAddr = 1 },
                    new() { Pid = 7710, AppName = "OBS Studio", Protocol = "TCP", LocalEndpoint = "192.168.1.24:55388", RemoteIp = "52.223.226.44", RemotePort = 1935, State = "ESTABLISHED", RawRemoteAddr = 1 }
                }
            };
        }

        private static List<BlockedAppRecord> BuildDemoBlocked() => new()
        {
            new() { Key = "telemetry", DisplayName = "TelemetryAgent.exe", ExePath = @"C:\Program Files\Common\TelemetryAgent.exe", RuleBaseName = "Win11NetspeedFull_Block_A1B2C3", BlockedAt = DateTime.UtcNow.AddMinutes(-35) },
            new() { Key = "adupdater", DisplayName = "AdUpdaterService.exe", ExePath = @"C:\ProgramData\Vendor\AdUpdaterService.exe", RuleBaseName = "Win11NetspeedFull_Block_D4E5F6", BlockedAt = DateTime.UtcNow.AddMinutes(-18) },
            new() { Key = "epicweb", DisplayName = "EpicWebHelper.exe", ExePath = @"C:\Program Files (x86)\Epic Games\Launcher\EpicWebHelper.exe", RuleBaseName = "Win11NetspeedFull_Block_9988AA", BlockedAt = DateTime.UtcNow.AddMinutes(-6) }
        };
    }
}
