using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace Win11NetspeedFull
{
    // MARK: - A1: Single-Line Floating Gaming Overlay Bar (Edge Snap + Click-Through + 100% SVG)

    public sealed class GamingOverlayBarWindow : Window
    {
        private readonly Border _pill, _clickBadge, _closeHost;
        private readonly StackPanel _row;
        private readonly UIElement _fpsIco, _gpuIco, _cpuIco, _ramIco, _netIco, _pingIco, _ctIco;
        private readonly TextBlock _fpsText, _gpuText, _cpuText, _ramText, _netText, _pingText, _ctText;
        private readonly List<Border> _dividers = new();
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.Dark);

        public event Action? CloseRequested;
        public event Action? OpenMainMonitorRequested;

        public GamingOverlayBarWindow()
        {
            Title = "Win11Netspeed Full Gaming Bar";
            Height = 44;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ResizeMode = ResizeMode.NoResize;
            SizeToContent = SizeToContent.Width;
            Topmost = true;

            _row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            (_fpsIco, _fpsText) = AddMetricSegment(SvgIcon.GpuGamepad, "144 FPS · 6.9ms", addDividerBefore: false);
            (_gpuIco, _gpuText) = AddMetricSegment(SvgIcon.ChartSpline, "GPU 68% 67°C");
            (_cpuIco, _cpuText) = AddMetricSegment(SvgIcon.Cpu, "CPU 36% 64°C");
            (_ramIco, _ramText) = AddMetricSegment(SvgIcon.Ram, "RAM 54%");
            (_netIco, _netText) = AddMetricSegment(SvgIcon.Network, "↓ 48.6 MB/s");
            (_pingIco, _pingText) = AddMetricSegment(SvgIcon.Wifi, "18 ms");

            _ctIco = SvgIcons.Create(SvgIcon.GpuGamepad, Brushes.LimeGreen, 10.5, 2.0);
            if (_ctIco is FrameworkElement cfe) cfe.Margin = new Thickness(0, 0, 4, 0);
            _ctText = new TextBlock { Text = "Xuyên chuột", FontSize = 10.0, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            var ctStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            ctStack.Children.Add(_ctIco);
            ctStack.Children.Add(_ctText);
            _clickBadge = new Border { CornerRadius = new CornerRadius(7), Padding = new Thickness(7, 2.5, 7, 2.5), Margin = new Thickness(10, 0, 0, 0), Child = ctStack, Visibility = Visibility.Collapsed };
            _row.Children.Add(_clickBadge);

            _closeHost = new Border { Margin = new Thickness(8, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            _row.Children.Add(_closeHost);

            _pill = new Border
            {
                Margin = new Thickness(6, 4, 6, 6),
                Padding = new Thickness(12, 5, 10, 5),
                CornerRadius = new CornerRadius(11),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 3, Opacity = 0.38, Color = Colors.Black },
                Child = _row
            };
            Content = _pill;

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.Handled) return;
                if (e.ClickCount == 2) { OpenMainMonitorRequested?.Invoke(); return; }
                if (UiFactory.SafeDragMove(this, e))
                {
                    SnapToScreenEdgesIfEnabled();
                    AppSettings.Shared.Data.GamingBarX = Left;
                    AppSettings.Shared.Data.GamingBarY = Top;
                    AppSettings.Shared.Save();
                }
            };

            SourceInitialized += (_, _) =>
            {
                var s = AppSettings.Shared.Data;
                Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: true, noActivate: true, clickThrough: s.PinnedOverlayClickThrough);
            };

            RestorePosition();
            ApplyThemeAndOverlaySettings();
        }

        private (UIElement Icon, TextBlock Text) AddMetricSegment(SvgIcon icon, string initial, bool addDividerBefore = true)
        {
            if (addDividerBefore)
            {
                var div = new Border { Width = 1, Height = 13, Margin = new Thickness(9, 0, 9, 0), VerticalAlignment = VerticalAlignment.Center };
                _dividers.Add(div);
                _row.Children.Add(div);
            }
            var ico = SvgIcons.Create(icon, Brushes.White, 12.0, 2.0);
            if (ico is FrameworkElement fe) fe.Margin = new Thickness(0, 0, 4.5, 0);
            var tb = new TextBlock { Text = initial, FontSize = 11.2, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _row.Children.Add(ico);
            _row.Children.Add(tb);
            return (ico, tb);
        }

        public void RestorePosition()
        {
            var wa = SystemParameters.WorkArea;
            Left = AppSettings.Shared.Data.GamingBarX ?? (wa.Left + 18);
            Top = AppSettings.Shared.Data.GamingBarY ?? (wa.Top + 14);
        }

        private void SnapToScreenEdgesIfEnabled()
        {
            if (!AppSettings.Shared.Data.EnableEdgeSnap) return;
            const double snapDist = 20;
            var wa = SystemParameters.WorkArea;
            if (Math.Abs(Left - wa.Left) <= snapDist) Left = wa.Left + 8;
            else if (Math.Abs((Left + ActualWidth) - wa.Right) <= snapDist) Left = wa.Right - ActualWidth - 8;
            if (Math.Abs(Top - wa.Top) <= snapDist) Top = wa.Top + 8;
            else if (Math.Abs((Top + ActualHeight) - wa.Bottom) <= snapDist) Top = wa.Bottom - ActualHeight - 8;
        }

        public void ApplyThemeAndOverlaySettings()
        {
            var s = AppSettings.Shared.Data;
            _pal = ThemePalette.Resolve(s.Theme);
            Opacity = RuntimeCompat.Clamp(s.PinnedOverlayOpacity, 0.35, 1.0);
            _pill.Background = _pal.WindowBg;
            _pill.BorderBrush = s.PinnedOverlayClickThrough
                ? new SolidColorBrush(Color.FromArgb(145, _pal.Green.Color.R, _pal.Green.Color.G, _pal.Green.Color.B))
                : _pal.BorderBrush;

            foreach (var d in _dividers) d.Background = _pal.DividerBrush;

            SvgIcons.SetColor(_fpsIco, _pal.Green); _fpsText.Foreground = _pal.Green;
            SvgIcons.SetColor(_gpuIco, _pal.Purple); _gpuText.Foreground = _pal.TextPrimary;
            SvgIcons.SetColor(_cpuIco, _pal.Orange); _cpuText.Foreground = _pal.TextPrimary;
            SvgIcons.SetColor(_ramIco, _pal.Accent); _ramText.Foreground = _pal.TextPrimary;
            SvgIcons.SetColor(_netIco, _pal.Cyan); _netText.Foreground = _pal.Cyan;
            SvgIcons.SetColor(_pingIco, _pal.Green); _pingText.Foreground = _pal.Green;

            var gc = _pal.Green.Color;
            _clickBadge.Background = new SolidColorBrush(Color.FromArgb(42, gc.R, gc.G, gc.B));
            _ctText.Foreground = _pal.Green;
            SvgIcons.SetColor(_ctIco, _pal.Green);
            _ctText.Text = AppSettings.Shared.Language == AppLanguage.Vi ? "Xuyên chuột" : "Click-through";
            _clickBadge.Visibility = s.PinnedOverlayClickThrough ? Visibility.Visible : Visibility.Collapsed;

            _closeHost.Child = UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => CloseRequested?.Invoke(), hoverFg: _pal.Red, size: 20, iconSize: 10.5);
            _closeHost.Visibility = s.PinnedOverlayClickThrough ? Visibility.Collapsed : Visibility.Visible;
            Win11ShellHelper.SetClickThrough(this, s.PinnedOverlayClickThrough);
        }

        public void UpdateSnapshot(SessionMonitorSnapshot snap)
        {
            var hw = snap.Hardware;
            _fpsText.Text = hw.Fps.IsActive ? $"{hw.Fps.CurrentFps:F0} FPS · {hw.Fps.FrametimeMs:F1}ms" : "Idle 3D";
            _gpuText.Text = $"GPU {hw.GpuLoadPercent:F0}%{(hw.GpuCoreTempC.HasValue ? $" {hw.GpuCoreTempC:F0}°C" : "")}";
            _cpuText.Text = $"CPU {snap.SystemCpuPercent:F0}%{(hw.CpuPackageTempC.HasValue ? $" {hw.CpuPackageTempC:F0}°C" : "")}";
            double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
            _ramText.Text = $"RAM {ramPct:F0}%";
            _netText.Text = $"↓ {SpeedFormatter.CompactRate(snap.SystemDownBps)}";

            var p = snap.Ping;
            if (!p.IsOnline)
            {
                _pingText.Text = "Offline";
                _pingText.Foreground = _pal.Red;
                SvgIcons.SetColor(_pingIco, _pal.Red);
            }
            else
            {
                _pingText.Text = $"{p.CurrentMs:F0}ms";
                var col = p.CurrentMs < 40 ? _pal.Green : p.CurrentMs < 90 ? _pal.Orange : _pal.Red;
                _pingText.Foreground = col;
                SvgIcons.SetColor(_pingIco, col);
            }
        }
    }

    // MARK: - A2: Windows 11 5-Section Sidebar Settings Window (100% Vector SVG + Pill ScrollBar + Theme Dropdown)

    public sealed class SettingsWindow : Window
    {
        private readonly Border _outerCard, _sidebarBorder, _closeHost;
        private readonly StackPanel _navStack, _contentStack;
        private readonly TextBlock _brandTitle, _pageTitle, _pageSub, _verFooter;
        private readonly ScrollViewer _scroll;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);
        private int _activeSection;

        public event Action? SettingsChanged;
        public event Action? PinnedTabsChanged;
        public event Action? SamplingIntervalChanged;
        public event Action? TrackingModeChanged;
        public event Action? ClearLogNowRequested;
        public event Action? ExportCsvRequested;
        public event Action? ThemeOrLanguageChanged;
        public event Action? MonitorPinChanged;
        public event Action? WidgetChanged;

        public SettingsWindow()
        {
            Title = "Win11Netspeed Full Settings";
            Width = 696;
            Height = 564;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Topmost = true;

            var shell = new Grid();
            shell.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(192) });
            shell.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Left Sidebar Navigation
            var sideGrid = new Grid { Margin = new Thickness(12, 14, 10, 12) };
            sideGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            sideGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            sideGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            var brandStack = new StackPanel { Margin = new Thickness(6, 0, 0, 14), Background = Brushes.Transparent };
            brandStack.MouseLeftButtonDown += (_, e) => UiFactory.SafeDragMove(this, e);
            _brandTitle = new TextBlock { Text = "Cài đặt · Full", FontSize = 15, FontWeight = FontWeights.Bold };
            brandStack.Children.Add(_brandTitle);
            Grid.SetRow(brandStack, 0);
            sideGrid.Children.Add(brandStack);

            _navStack = new StackPanel { Orientation = Orientation.Vertical };
            Grid.SetRow(_navStack, 1);
            sideGrid.Children.Add(_navStack);

            _verFooter = new TextBlock { Text = $"Win11Netspeed Full v{AppUpdater.CurrentVersion}", FontSize = 10.2, Margin = new Thickness(6, 8, 0, 0) };
            Grid.SetRow(_verFooter, 2);
            sideGrid.Children.Add(_verFooter);

            _sidebarBorder = new Border
            {
                CornerRadius = new CornerRadius(15, 0, 0, 15),
                BorderThickness = new Thickness(0, 0, 1, 0),
                Child = sideGrid
            };
            Grid.SetColumn(_sidebarBorder, 0);
            shell.Children.Add(_sidebarBorder);

            // Right Content Area
            var rightGrid = new Grid();
            rightGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            rightGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var topBar = new Grid { Margin = new Thickness(18, 14, 14, 10), Background = Brushes.Transparent };
            topBar.MouseLeftButtonDown += (_, e) => UiFactory.SafeDragMove(this, e);
            var hdrTitles = new StackPanel();
            _pageTitle = new TextBlock { FontSize = 17.5, FontWeight = FontWeights.Bold };
            _pageSub = new TextBlock { FontSize = 11.0, Margin = new Thickness(0, 2, 0, 0) };
            hdrTitles.Children.Add(_pageTitle);
            hdrTitles.Children.Add(_pageSub);
            _closeHost = new Border { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
            topBar.Children.Add(hdrTitles);
            topBar.Children.Add(_closeHost);
            Grid.SetRow(topBar, 0);
            rightGrid.Children.Add(topBar);

            _contentStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(18, 0, 10, 16) };
            _scroll = new ScrollViewer { Margin = new Thickness(0, 0, 5, 8), VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Content = _contentStack };
            Grid.SetRow(_scroll, 1);
            rightGrid.Children.Add(_scroll);

            Grid.SetColumn(rightGrid, 1);
            shell.Children.Add(rightGrid);

            _outerCard = new Border
            {
                Margin = new Thickness(8),
                CornerRadius = new CornerRadius(16),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 20, ShadowDepth = 4, Opacity = 0.38, Color = Colors.Black },
                Child = shell
            };
            Content = _outerCard;

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: false);
            KeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; Hide(); } };
            Closing += (_, e) => { e.Cancel = true; Hide(); };

            RebuildControls();
        }

        public void SelectSection(int index)
        {
            _activeSection = RuntimeCompat.Clamp(index, 0, 4);
            _scroll.ScrollToVerticalOffset(0);
            RebuildControls();
        }

        public void RebuildControls()
        {
            double savedOffset = _scroll.VerticalOffset;
            var s = AppSettings.Shared.Data;
            bool isVi = AppSettings.Shared.Language == AppLanguage.Vi;
            _pal = ThemePalette.Resolve(s.Theme);

            _outerCard.Background = _pal.WindowBg;
            _outerCard.BorderBrush = _pal.BorderBrush;
            _sidebarBorder.Background = _pal.IsDark ? ThemePalette.B(115, 10, 14, 22) : ThemePalette.B(180, 236, 240, 246);
            _sidebarBorder.BorderBrush = _pal.DividerBrush;

            _brandTitle.Text = $"{L10n.S(L10nKey.Settings)} · Full";
            _brandTitle.Foreground = _pal.TextPrimary;
            _verFooter.Text = $"v{AppUpdater.CurrentVersion} · Win11Netspeed";
            _verFooter.Foreground = _pal.TextTertiary;
            _pageTitle.Foreground = _pal.TextPrimary;
            _pageSub.Foreground = _pal.TextSecondary;
            _closeHost.Child = UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => Hide(), hoverFg: _pal.Red, size: 26, iconSize: 12);
            UiFactory.ApplyModernScrollBarStyle(_scroll, _pal);

            // Rebuild 5-Section Sidebar
            _navStack.Children.Clear();
            (SvgIcon Icon, string Title, string Sub)[] sections =
            {
                (SvgIcon.Pin, isVi ? "Ghim & Gaming Bar" : "Pinned & Gaming Bar", isVi ? "Tùy chỉnh thẻ nổi, thanh 1 dòng, Edge Snap & xuyên chuột" : "Floating HUD cards, 1-line bar, Edge Snap & click-through"),
                (SvgIcon.Widget, isVi ? "Taskbar Win 11" : "Win 11 Taskbar", isVi ? "Tốc độ mạng, Ping, CPU/GPU °C, RAM, FPS & Quạt RPM" : "Speed strip, Ping, CPU/GPU °C, RAM, FPS & Fan RPM"),
                (SvgIcon.Wifi, isVi ? "Mạng, Ping & Data" : "Network, Ping & Data", isVi ? "Máy chủ Ping, hạn mức Data tháng, lấy mẫu & xuất CSV" : "Ping host, monthly data quota, sampling & CSV log"),
                (SvgIcon.Bolt, isVi ? "Tự động & Cảnh báo" : "Automation & Alerts", isVi ? "Tự khởi động không UAC, Auto-Game, Auto-Battery & quá nhiệt" : "Silent admin startup, Auto-Game/Battery & overheat alerts"),
                (SvgIcon.Settings, isVi ? "Giao diện & Cập nhật" : "Appearance & Updates", isVi ? "9 giao diện, Win 11 Acrylic, 11 ngôn ngữ & cập nhật SHA-256" : "9 themes, Win 11 Acrylic, 11 languages & SHA-256 updater")
            };

            for (int i = 0; i < sections.Length; i++)
            {
                int idx = i;
                bool active = idx == _activeSection;
                var row = new Grid { Height = 36 };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(6) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                if (active)
                {
                    var bar = new Border { Width = 3, Height = 18, CornerRadius = new CornerRadius(1.5), Background = _pal.Accent, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
                    Grid.SetColumn(bar, 0);
                    row.Children.Add(bar);
                }
                var ico = SvgIcons.Create(sections[i].Icon, active ? _pal.Accent : _pal.TextSecondary, 14, 1.9);
                Grid.SetColumn(ico, 1);
                row.Children.Add(ico);

                var lbl = new TextBlock
                {
                    Text = sections[i].Title, FontSize = 11.6,
                    FontWeight = active ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = active ? _pal.TextPrimary : _pal.TextSecondary,
                    VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 0, 0),
                    TextTrimming = TextTrimming.CharacterEllipsis
                };
                Grid.SetColumn(lbl, 2);
                row.Children.Add(lbl);

                var item = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Padding = new Thickness(6, 0, 8, 0),
                    Margin = new Thickness(0, 0, 0, 3),
                    Background = active ? _pal.AccentSoft : Brushes.Transparent,
                    Cursor = Cursors.Hand,
                    Child = row
                };
                item.MouseEnter += (_, _) => { if (!active) item.Background = _pal.HoverBg; };
                item.MouseLeave += (_, _) => { item.Background = active ? _pal.AccentSoft : Brushes.Transparent; };
                UiFactory.AttachClick(item, () => SelectSection(idx));
                _navStack.Children.Add(item);
            }

            _pageTitle.Text = sections[_activeSection].Title;
            _pageSub.Text = sections[_activeSection].Sub;
            _contentStack.Children.Clear();

            switch (_activeSection)
            {
                case 0: BuildPinnedAndGamingSection(s, isVi); break;
                case 1: BuildTaskbarSection(s, isVi); break;
                case 2: BuildNetworkPingDataSection(s, isVi); break;
                case 3: BuildAutomationAlertsSection(s, isVi); break;
                case 4: BuildAppearanceUpdaterSection(s, isVi); break;
            }

            _scroll.ScrollToVerticalOffset(savedOffset);
        }

        private void BuildPinnedAndGamingSection(AppSettingsData s, bool isVi)
        {
            // Segmented style selector: Separate Cards vs 1-Line Gaming Bar
            AddSectionHeader(isVi ? "KIỂU HIỂN THỊ OVERLAY" : "OVERLAY DISPLAY MODE");
            var segGrid = new Grid { Height = 34, Margin = new Thickness(10, 6, 10, 6) };
            segGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            segGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(8) });
            segGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            Border MakeSeg(string label, bool sel, Action onClick)
            {
                var b = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = sel ? _pal.AccentSoft : _pal.HoverBg,
                    BorderBrush = sel ? _pal.Accent : Brushes.Transparent,
                    BorderThickness = new Thickness(1),
                    Cursor = Cursors.Hand,
                    Child = new TextBlock
                    {
                        Text = label, FontSize = 11.5, FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? _pal.Accent : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
                    }
                };
                UiFactory.AttachClick(b, onClick);
                return b;
            }

            var bCards = MakeSeg(isVi ? "Thẻ vuông riêng" : "Separate Cards", s.OverlayStyle == PinnedOverlayStyle.SeparateCards, () =>
            {
                s.OverlayStyle = PinnedOverlayStyle.SeparateCards; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); RebuildControls();
            });
            var bBar = MakeSeg(isVi ? "Thanh ngang 1 dòng" : "Single-Line Bar", s.OverlayStyle == PinnedOverlayStyle.SingleLineGamingBar, () =>
            {
                s.OverlayStyle = PinnedOverlayStyle.SingleLineGamingBar; s.ShowGamingBar = true; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); RebuildControls();
            });
            Grid.SetColumn(bCards, 0); Grid.SetColumn(bBar, 2);
            segGrid.Children.Add(bCards); segGrid.Children.Add(bBar);

            AddCard(new UIElement[]
            {
                segGrid,
                ToggleRow(isVi ? "Bật Thanh Gaming Bar 1 dòng" : "Show Single-Line Gaming Bar", s.ShowGamingBar, v => { s.ShowGamingBar = v; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); }, SvgIcon.GpuGamepad, s.ShowGamingBar ? _pal.Green : _pal.TextSecondary),
                ToggleRow(isVi ? "Tự hít cạnh màn hình (Edge Snap)" : "Snap to Screen Edges (Edge Snap)", s.EnableEdgeSnap, v => { s.EnableEdgeSnap = v; AppSettings.Shared.Save(); }),
                ToggleRow(L10n.S(L10nKey.ClickThroughOverlay), s.PinnedOverlayClickThrough, v => { s.PinnedOverlayClickThrough = v; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); }, SvgIcon.GpuGamepad, s.PinnedOverlayClickThrough ? _pal.Green : _pal.TextSecondary),
                ComboRow(L10n.S(L10nKey.OverlayOpacity), new[] { "60%", "75%", "85%", "94%", "100%" },
                    s.PinnedOverlayOpacity <= 0.65 ? 0 : s.PinnedOverlayOpacity <= 0.8 ? 1 : s.PinnedOverlayOpacity <= 0.9 ? 2 : s.PinnedOverlayOpacity <= 0.97 ? 3 : 4,
                    idx => { double[] ops = { 0.60, 0.75, 0.85, 0.94, 1.0 }; s.PinnedOverlayOpacity = ops[idx]; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); }),
                new TextBlock { Text = L10n.S(L10nKey.HotkeyHint), FontSize = 10.4, Foreground = _pal.TextTertiary, Margin = new Thickness(12, 6, 12, 8) }
            });

            AddSectionHeader(isVi ? "CHỌN TỪNG TAB GHIM NỔI ĐỘC LẬP" : "SELECT PINNED FLOATING TABS");
            var pinRows = new List<UIElement>();
            foreach (var tab in RuntimeCompat.GetEnumValues<MonitorTab>())
            {
                bool pinned = s.PinnedTabs.Contains(tab);
                pinRows.Add(ToggleRow(L10n.S(L10n.TabKey(tab)), pinned, v =>
                {
                    if (v && !s.PinnedTabs.Contains(tab)) s.PinnedTabs.Add(tab);
                    else if (!v) s.PinnedTabs.Remove(tab);
                    AppSettings.Shared.Save();
                    PinnedTabsChanged?.Invoke();
                }, SvgIcons.ForTab(tab), pinned ? _pal.Accent : _pal.TextSecondary));
            }
            AddCard(pinRows.ToArray());
        }

        private UIElement BuildTaskbarColorRow(AppSettingsData s, bool isVi)
        {
            var g = new Grid { Margin = new Thickness(12, 8, 12, 8) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var lbl = new TextBlock
            {
                Text = isVi ? "Màu sắc chữ Taskbar" : "Taskbar Text Color",
                FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(lbl, 0);
            g.Children.Add(lbl);

            var swatches = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            (string Id, string Tip, Color? Swatch)[] presets =
            {
                ("auto",   isVi ? "Tự động theo giao diện" : "Auto (Theme)", null),
                ("white",  isVi ? "Trắng tinh" : "White", Color.FromRgb(248, 250, 252)),
                ("black",  isVi ? "Đen đậm" : "Dark Ink", Color.FromRgb(15, 23, 42)),
                ("cyan",   "Cyan", Color.FromRgb(56, 189, 248)),
                ("green",  isVi ? "Xanh lá" : "Green", Color.FromRgb(74, 222, 128)),
                ("amber",  isVi ? "Vàng cam" : "Amber", Color.FromRgb(251, 191, 36)),
                ("violet", isVi ? "Tím" : "Violet", Color.FromRgb(192, 132, 252)),
                ("rose",   isVi ? "Hồng" : "Rose", Color.FromRgb(251, 113, 133))
            };
            string cur = (s.TaskbarColorPreset ?? "auto").ToLowerInvariant();
            foreach (var p in presets)
            {
                bool active = cur == p.Id;
                Border chip;
                if (p.Swatch == null)
                {
                    chip = new Border
                    {
                        Height = 20, Padding = new Thickness(7, 0, 7, 0), Margin = new Thickness(0, 0, 5, 0),
                        CornerRadius = new CornerRadius(10), Cursor = Cursors.Hand, ToolTip = p.Tip,
                        Background = active ? _pal.Accent : _pal.HoverBg,
                        BorderBrush = active ? _pal.Accent : _pal.BorderBrush, BorderThickness = new Thickness(1),
                        Child = new TextBlock { Text = "Auto", FontSize = 10.2, FontWeight = FontWeights.SemiBold, Foreground = active ? Brushes.White : _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center }
                    };
                }
                else
                {
                    chip = new Border
                    {
                        Width = 18, Height = 18, Margin = new Thickness(0, 0, 5, 0),
                        CornerRadius = new CornerRadius(9), Cursor = Cursors.Hand, ToolTip = p.Tip,
                        Background = new SolidColorBrush(p.Swatch.Value),
                        BorderBrush = active ? _pal.Accent : ThemePalette.B(90, 148, 163, 184),
                        BorderThickness = new Thickness(active ? 2.2 : 1)
                    };
                }
                string id = p.Id;
                UiFactory.AttachClick(chip, () =>
                {
                    s.TaskbarColorPreset = id;
                    AppSettings.Shared.Save();
                    SettingsChanged?.Invoke();
                    RebuildControls();
                });
                swatches.Children.Add(chip);
            }
            Grid.SetColumn(swatches, 1);
            g.Children.Add(swatches);
            return g;
        }

        private void BuildTaskbarSection(AppSettingsData s, bool isVi)
        {
            double[] fontSizes = { 9.0, 10.0, 11.0, 12.0, 13.0, 14.0 };
            int fsIdx = Math.Max(0, Array.FindIndex(fontSizes, x => Math.Abs(x - s.TaskbarFontSize) < 0.4));

            AddSectionHeader(isVi ? "GIAO DIỆN THANH TASKBAR (MÀU SẮC · CỠ CHỮ · VIỀN)" : "TASKBAR APPEARANCE (COLOR · FONT SIZE · BORDER)");
            AddCard(new UIElement[]
            {
                ToggleRow(isVi ? "Bỏ viền & khung nền trên Taskbar" : "Borderless Taskbar Strip (Hide Frame)", s.TaskbarHideBorder, v => { s.TaskbarHideBorder = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(isVi ? "Cỡ chữ trên Taskbar" : "Taskbar Font Size", fontSizes.Select(x => $"{x:0} pt").ToArray(), fsIdx, idx => { s.TaskbarFontSize = fontSizes[idx]; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                BuildTaskbarColorRow(s, isVi)
            });

            AddSectionHeader(L10n.S(L10nKey.SectionStatusBar));
            AddCard(new UIElement[]
            {
                ToggleRow(L10n.S(L10nKey.ShowTaskbarStrip), s.ShowTaskbarStrip, v => { s.ShowTaskbarStrip = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.TaskbarPositionLabel), new[] { L10n.S(L10nKey.AnchorNextToTray), L10n.S(L10nKey.AnchorLeftSide), L10n.S(L10nKey.AnchorFreeDrag) }, (int)s.TaskbarAnchor, idx => { s.TaskbarAnchor = (TaskbarAnchor)idx; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideInFullscreen), s.HideTaskbarInFullscreen, v => { s.HideTaskbarInFullscreen = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowUpload), s.ShowUpload, v => { s.ShowUpload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowDownload), s.ShowDownload, v => { s.ShowDownload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(isVi ? "Hiện độ trễ Ping (ms) trên Taskbar" : "Show Live Ping (ms) on Taskbar", s.ShowMenuPing, v => { s.ShowMenuPing = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }, SvgIcon.Wifi, s.ShowMenuPing ? _pal.Green : _pal.TextSecondary),
                ToggleRow(L10n.S(L10nKey.HideArrows), s.HideArrows, v => { s.HideArrows = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideUnit), s.HideUnit, v => { s.HideUnit = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.UnitLabel), new[] { "Mbps", "MB/s" }, s.Unit == SpeedUnit.Mbps ? 0 : 1, idx => { s.Unit = idx == 0 ? SpeedUnit.Mbps : SpeedUnit.MBs; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuCpu), s.ShowMenuCpu, v => { s.ShowMenuCpu = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuCpuTemp), s.ShowMenuCpuTemp, v => { s.ShowMenuCpuTemp = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuGpu), s.ShowMenuGpu, v => { s.ShowMenuGpu = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuGpuTemp), s.ShowMenuGpuTemp, v => { s.ShowMenuGpuTemp = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuRam), s.ShowMenuRam, v => { s.ShowMenuRam = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuFps), s.ShowMenuFps, v => { s.ShowMenuFps = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuFan), s.ShowMenuFan, v => { s.ShowMenuFan = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); })
            });
        }

        private void BuildNetworkPingDataSection(AppSettingsData s, bool isVi)
        {
            string[] pingHosts = { "1.1.1.1", "8.8.8.8", "9.9.9.9", "208.67.222.222" };
            string[] pingLabels = { "1.1.1.1 (Cloudflare)", "8.8.8.8 (Google)", "9.9.9.9 (Quad9)", "208.67.222.222 (OpenDNS)" };
            int[] quotas = { 0, 50, 100, 250, 500, 1000 };
            string[] quotaLabels = { isVi ? "Tắt" : "Off", "50 GB", "100 GB", "250 GB", "500 GB", "1 TB" };

            AddSectionHeader(isVi ? "ĐO PING & HẠN MỨC LƯU LƯỢNG (DATA QUOTA)" : "PING MONITOR & MONTHLY DATA QUOTA");
            AddCard(new UIElement[]
            {
                ComboRow(isVi ? "Máy chủ kiểm tra Ping (ICMP)" : "Ping Target Server (ICMP)", pingLabels, Math.Max(0, Array.IndexOf(pingHosts, s.PingHost)), idx => { s.PingHost = pingHosts[idx]; AppSettings.Shared.Save(); }),
                ComboRow(isVi ? "Cảnh báo hạn mức Data tháng" : "Monthly Data Quota Alert", quotaLabels, Math.Max(0, Array.IndexOf(quotas, s.MonthlyDataQuotaGB)), idx => { s.MonthlyDataQuotaGB = quotas[idx]; AppSettings.Shared.Save(); })
            });

            AddSectionHeader(L10n.S(L10nKey.SectionTrackingLog));
            int intIdx = Math.Max(0, Array.FindIndex(AppSettings.SupportedIntervals, x => Math.Abs(x - s.SamplingInterval) < 0.05));
            var rets = RuntimeCompat.GetEnumValues<LogRetention>();
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.SamplingInterval), AppSettings.SupportedIntervals.Select(x => $"{x:0.#}s").ToArray(), intIdx, idx => { s.SamplingInterval = AppSettings.SupportedIntervals[idx]; AppSettings.Shared.Save(); SamplingIntervalChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.TrackingScope), new[] { L10n.S(L10nKey.SincePopupShort), L10n.S(L10nKey.SinceAppShort) }, s.TrackingMode == TrackingMode.SincePopupOpen ? 0 : 1, idx => { s.TrackingMode = idx == 0 ? TrackingMode.SincePopupOpen : TrackingMode.SinceAppLaunch; AppSettings.Shared.Save(); TrackingModeChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.LogAutoClear), rets.Select(r => L10n.S(r.LabelKey())).ToArray(), Math.Max(0, Array.IndexOf(rets, s.LogRetention)), idx => { s.LogRetention = rets[idx]; AppSettings.Shared.Save(); }),
                ActionRow(L10n.S(L10nKey.ExportCsv), L10n.S(L10nKey.ExportCsv), _pal.Teal, () => ExportCsvRequested?.Invoke()),
                ActionRow(L10n.S(L10nKey.ClearLogNow), L10n.S(L10nKey.ClearLogNow), _pal.Red, () => ClearLogNowRequested?.Invoke())
            });
        }

        private void BuildAutomationAlertsSection(AppSettingsData s, bool isVi)
        {
            AddSectionHeader(isVi ? "TỰ KHỞI ĐỘNG & PROFILE THÔNG MINH" : "STARTUP & SMART AUTO-PROFILES");
            AddCard(new UIElement[]
            {
                ToggleRowWithBadge(
                    isVi ? "Tự chạy cùng Windows không hỏi UAC" : "Start with Windows (Zero UAC)",
                    isVi ? "Khởi động ngầm qua Windows Task Scheduler quyền quản trị" : "Silent elevated startup via Windows Task Scheduler",
                    "Admin Silent", _pal.Green,
                    AppSettings.Shared.LaunchAtStartup,
                    v => { s.StartupViaTaskScheduler = true; AppSettings.Shared.Save(); AppSettings.Shared.LaunchAtStartup = v; }),
                ToggleRowWithSubtitle(
                    isVi ? "Tự bật Gaming Bar khi chơi game Fullscreen" : "Auto-Game Fullscreen Profile",
                    isVi ? "Tự bật Gaming Bar xuyên chuột & Power Plan Hiệu năng cao" : "Auto-show click-through Gaming Bar & High Performance plan",
                    s.AutoGameProfile, v => { s.AutoGameProfile = v; AppSettings.Shared.Save(); }),
                ToggleRowWithSubtitle(
                    isVi ? "Tự chuyển Power Saver khi rút sạc Laptop" : "Auto-Battery Saver Profile",
                    isVi ? "Tự chuyển Tiết kiệm pin & giãn nhịp lấy mẫu sang 2s" : "Switch to Power Saver & 2s polling when unplugged",
                    s.AutoBatteryProfile, v => { s.AutoBatteryProfile = v; AppSettings.Shared.Save(); })
            });

            AddSectionHeader(L10n.S(L10nKey.SectionAlerts));
            int[] cpuLimits = { 75, 80, 85, 90, 95 };
            int[] diskLimits = { 55, 60, 65, 70, 75 };
            AddCard(new UIElement[]
            {
                ToggleRow(L10n.S(L10nKey.EnableOverheatAlerts), s.EnableOverheatAlerts, v => { s.EnableOverheatAlerts = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.CpuGpuTempLimit), cpuLimits.Select(x => $"{x}°C").ToArray(), Math.Max(0, Array.IndexOf(cpuLimits, s.CpuGpuAlertTempC)), idx => { s.CpuGpuAlertTempC = cpuLimits[idx]; AppSettings.Shared.Save(); }),
                ComboRow(L10n.S(L10nKey.DiskTempLimit), diskLimits.Select(x => $"{x}°C").ToArray(), Math.Max(0, Array.IndexOf(diskLimits, s.DiskAlertTempC)), idx => { s.DiskAlertTempC = diskLimits[idx]; AppSettings.Shared.Save(); })
            });
        }

        private void BuildAppearanceUpdaterSection(AppSettingsData s, bool isVi)
        {
            AddSectionHeader(L10n.S(L10nKey.SectionAppearance));
            var themes = RuntimeCompat.GetEnumValues<AppTheme>();
            var langs = RuntimeCompat.GetEnumValues<AppLanguage>();
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.ThemeLabel), themes.Select(t => L10n.S(ThemePalette.ThemeLabelKey(t))).ToArray(), Math.Max(0, Array.IndexOf(themes, s.Theme)), idx => { s.Theme = themes[idx]; AppSettings.Shared.Save(); ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ToggleRow(isVi ? "Hiệu ứng kính mờ Acrylic Windows 11" : "Windows 11 Acrylic Glass Backdrop", s.EnableWin11Acrylic, v => { s.EnableWin11Acrylic = v; AppSettings.Shared.Save(); ThemeOrLanguageChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.LanguageLabel), langs.Select(l => l.NativeName()).ToArray(), Math.Max(0, Array.IndexOf(langs, AppSettings.Shared.Language)), idx => { AppSettings.Shared.Language = langs[idx]; ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ToggleRow(L10n.S(L10nKey.PinMonitorOnTop), s.PinMonitorOnTop, v => { s.PinMonitorOnTop = v; AppSettings.Shared.Save(); MonitorPinChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.DesktopWidget), s.ShowDesktopWidget, v => { s.ShowDesktopWidget = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.PinWidgetOnTop), s.PinDesktopWidgetOnTop, v => { s.PinDesktopWidgetOnTop = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); })
            });

            AddSectionHeader(isVi ? "PHÍM TẮT TOÀN CỤC (GHI ĐÈ HỆ THỐNG · BACKSPACE ĐỂ TẮT)" : "GLOBAL HOTKEYS (SYSTEM OVERRIDE · BACKSPACE TO DISABLE)");
            AddCard(new UIElement[]
            {
                GlobalSystemHotkeyManager.BuildRecorderRow(
                    isVi ? "Mở / Ẩn Popup giám sát" : "Toggle Monitor Popup",
                    s.HotkeyTogglePopup ?? HotkeyBinding.DefaultTogglePopup,
                    HotkeyBinding.DefaultTogglePopup,
                    _pal,
                    next => { s.HotkeyTogglePopup = next; AppSettings.Shared.Save(); }),
                GlobalSystemHotkeyManager.BuildRecorderRow(
                    isVi ? "Dọn RAM nhanh (⚡ Trim Working Set)" : "Quick Trim RAM",
                    s.HotkeyTrimRam ?? HotkeyBinding.DefaultTrimRam,
                    HotkeyBinding.DefaultTrimRam,
                    _pal,
                    next => { s.HotkeyTrimRam = next; AppSettings.Shared.Save(); }),
                GlobalSystemHotkeyManager.BuildRecorderRow(
                    isVi ? "Bật / Tắt Xuyên chuột Gaming Overlay" : "Toggle Click-Through Gaming Overlay",
                    s.HotkeyToggleOverlay ?? HotkeyBinding.DefaultToggleOverlay,
                    HotkeyBinding.DefaultToggleOverlay,
                    _pal,
                    next => { s.HotkeyToggleOverlay = next; AppSettings.Shared.Save(); })
            });

            AddSectionHeader(L10n.S(L10nKey.SectionUpdateAbout));
            AddCard(new UIElement[] { BuildUpdaterRow(), BuildCreditsRow() });

            AddSectionHeader(L10n.S(L10nKey.SectionMoreApps));
            AddCard(ShowcaseApp.Catalog.Select(BuildShowcaseRow).ToArray());
        }

        private void AddSectionHeader(string title) => _contentStack.Children.Add(new TextBlock { Text = title, FontSize = 10.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextTertiary, Margin = new Thickness(4, 10, 0, 5) });

        private void AddCard(UIElement[] rows)
        {
            var stack = new StackPanel();
            for (int i = 0; i < rows.Length; i++)
            {
                stack.Children.Add(rows[i]);
                if (i < rows.Length - 1) stack.Children.Add(new Border { Height = 1, Background = _pal.DividerBrush, Margin = new Thickness(12, 0, 12, 0) });
            }
            _contentStack.Children.Add(new Border { CornerRadius = new CornerRadius(12), Background = _pal.CardBg, Padding = new Thickness(0, 2, 0, 2), Child = stack });
        }

        private UIElement ToggleRow(string label, bool isOn, Action<bool> onChanged, SvgIcon? icon = null, Brush? iconBrush = null)
        {
            var g = new Grid { Height = 36, Margin = new Thickness(12, 0, 12, 0) };
            if (icon.HasValue)
            {
                var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var el = SvgIcons.Create(icon.Value, iconBrush ?? _pal.TextSecondary, 13, 1.9);
                if (el is FrameworkElement fe) fe.Margin = new Thickness(0, 0, 8, 0);
                left.Children.Add(el);
                left.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
                g.Children.Add(left);
            }
            else g.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });

            var sw = UiFactory.ToggleSwitch(isOn, _pal, onChanged);
            sw.HorizontalAlignment = HorizontalAlignment.Right; sw.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(sw);
            return g;
        }

        private UIElement ToggleRowWithSubtitle(string title, string sub, bool isOn, Action<bool> onChanged)
        {
            var g = new Grid { Margin = new Thickness(12, 7, 12, 7) };
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 44, 0) };
            left.Children.Add(new TextBlock { Text = title, FontSize = 11.8, FontWeight = FontWeights.Medium, Foreground = _pal.TextPrimary });
            left.Children.Add(new TextBlock { Text = sub, FontSize = 10.0, Foreground = _pal.TextSecondary, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 1, 0, 0) });
            g.Children.Add(left);
            var sw = UiFactory.ToggleSwitch(isOn, _pal, onChanged);
            sw.HorizontalAlignment = HorizontalAlignment.Right; sw.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(sw);
            return g;
        }

        private UIElement ToggleRowWithBadge(string title, string sub, string badge, SolidColorBrush badgeCol, bool isOn, Action<bool> onChanged)
        {
            var g = new Grid { Margin = new Thickness(12, 8, 12, 8) };
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 44, 0) };
            var top = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            top.Children.Add(new TextBlock { Text = title, FontSize = 11.8, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var c = badgeCol.Color;
            top.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(6), Padding = new Thickness(6, 1.5, 6, 1.5), Margin = new Thickness(7, 0, 0, 0),
                Background = new SolidColorBrush(Color.FromArgb(40, c.R, c.G, c.B)),
                Child = new TextBlock { Text = badge, FontSize = 9.5, FontWeight = FontWeights.SemiBold, Foreground = badgeCol }
            });
            left.Children.Add(top);
            left.Children.Add(new TextBlock { Text = sub, FontSize = 10.0, Foreground = _pal.TextSecondary, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 0) });
            g.Children.Add(left);
            var sw = UiFactory.ToggleSwitch(isOn, _pal, onChanged);
            sw.HorizontalAlignment = HorizontalAlignment.Right; sw.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(sw);
            return g;
        }

        private UIElement ComboRow(string label, string[] options, int selectedIdx, Action<int> onChanged)
        {
            var g = new Grid { Height = 38, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var dd = UiFactory.ModernDropdown(options, selectedIdx, _pal, onChanged, width: 178);
            dd.HorizontalAlignment = HorizontalAlignment.Right; dd.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(dd);
            return g;
        }

        private UIElement ActionRow(string label, string btnText, Brush accent, Action onClick)
        {
            var g = new Grid { Height = 38, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var btn = UiFactory.PillButton(btnText, accent, onClick);
            btn.HorizontalAlignment = HorizontalAlignment.Right; btn.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(btn);
            return g;
        }

        private UIElement BuildUpdaterRow()
        {
            var u = AppUpdater.Shared;
            string statusText = u.Phase switch
            {
                UpdatePhase.Checking => L10n.S(L10nKey.CheckingUpdate),
                UpdatePhase.UpToDate => L10n.S(L10nKey.UpToDateStatus),
                UpdatePhase.Available => L10n.Format(L10nKey.UpdateAvailableStatus, u.AvailableRelease?.Version ?? ""),
                UpdatePhase.Downloading => L10n.S(L10nKey.DownloadingUpdate),
                UpdatePhase.Installing => L10n.S(L10nKey.InstallingUpdate),
                UpdatePhase.Failed => L10n.Format(L10nKey.UpdateFailedStatus, u.ErrorMessage ?? "Error"),
                _ => $"Win11Netspeed Full v{AppUpdater.CurrentVersion}"
            };
            var g = new Grid { Height = 46, Margin = new Thickness(12, 0, 12, 0) };
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            left.Children.Add(new TextBlock { Text = $"Win11Netspeed Full v{AppUpdater.CurrentVersion}", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            left.Children.Add(new TextBlock { Text = statusText, FontSize = 10.2, Foreground = u.Phase == UpdatePhase.Available ? _pal.Green : _pal.TextSecondary });
            g.Children.Add(left);

            var btn = UiFactory.PillButton(u.Phase == UpdatePhase.Available ? L10n.S(L10nKey.UpdateNowBtn) : L10n.S(L10nKey.CheckUpdateBtn), u.Phase == UpdatePhase.Available ? _pal.Green : _pal.Accent, () =>
            {
                if (u.Phase == UpdatePhase.Available && u.AvailableRelease != null) u.DownloadAndInstall(u.AvailableRelease);
                else if (u.Phase is not (UpdatePhase.Checking or UpdatePhase.Downloading or UpdatePhase.Installing)) u.CheckForUpdates();
            }, filled: u.Phase == UpdatePhase.Available);
            btn.HorizontalAlignment = HorizontalAlignment.Right; btn.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(btn);
            return g;
        }

        private UIElement BuildCreditsRow()
        {
            var g = new Grid { Height = 38, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = L10n.S(L10nKey.DevelopedBy), FontSize = 11.8, FontWeight = FontWeights.Medium, Foreground = _pal.TextSecondary, VerticalAlignment = VerticalAlignment.Center });
            var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            var site = UiFactory.PillButton("Website", _pal.Accent, () => UiFactory.OpenUrl("https://trisanghy.github.io"), trailingIcon: SvgIcon.ExternalLink);
            site.Margin = new Thickness(0, 0, 6, 0);
            btns.Children.Add(site);
            btns.Children.Add(UiFactory.PillButton("GitHub", _pal.TextSecondary, () => UiFactory.OpenUrl("https://github.com/trisanghy"), trailingIcon: SvgIcon.ExternalLink));
            g.Children.Add(btns);
            return g;
        }

        private UIElement BuildShowcaseRow(ShowcaseApp item)
        {
            var g = new Grid { Height = 46, Margin = new Thickness(10, 0, 12, 0) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var accent = UiFactory.BrushFromHex(item.AccentHex);
            var iconBox = UiFactory.TintedSvgBadge(item.Icon, accent, boxSize: 28, iconSize: 14.5);
            Grid.SetColumn(iconBox, 0); g.Children.Add(iconBox);
            var txt = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(6, 0, 8, 0) };
            txt.Children.Add(new TextBlock { Text = item.Name, FontSize = 11.8, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            txt.Children.Add(new TextBlock { Text = item.Subtitle(), FontSize = 10.0, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });
            Grid.SetColumn(txt, 1); g.Children.Add(txt);
            string openLabel = L10n.S(L10nKey.OpenLinkBtn).Replace("↗", "").Trim();
            var open = UiFactory.PillButton(openLabel, accent, () => UiFactory.OpenUrl(item.Url), trailingIcon: SvgIcon.ExternalLink);
            open.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(open, 2); g.Children.Add(open);
            return g;
        }
    }
}
