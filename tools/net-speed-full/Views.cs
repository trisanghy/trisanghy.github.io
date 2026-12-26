using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Win11NetspeedFull
{
    internal static class UiFactory
    {
        public static Border SvgIconButton(SvgIcon icon, string tooltip, ThemePalette pal, Action onClick,
            Brush? activeFg = null, Brush? hoverFg = null, double size = 26, double iconSize = 13.5)
        {
            var baseBrush = activeFg ?? pal.TextSecondary;
            var svg = SvgIcons.Create(icon, baseBrush, iconSize);
            var b = new Border
            {
                Width = size, Height = size, CornerRadius = new CornerRadius(7),
                Background = Brushes.Transparent, Cursor = Cursors.Hand, ToolTip = tooltip, Child = svg
            };
            b.MouseEnter += (_, _) => { b.Background = pal.HoverBg; if (hoverFg != null) SvgIcons.SetColor(svg, hoverFg); };
            b.MouseLeave += (_, _) => { b.Background = Brushes.Transparent; SvgIcons.SetColor(svg, baseBrush); };
            b.MouseLeftButtonUp += (_, e) => { e.Handled = true; onClick(); };
            return b;
        }

        public static Border PillButton(string text, Brush accent, Action onClick, bool filled = false, double fontSize = 11.0, Thickness? pad = null, SvgIcon? leadingIcon = null, SvgIcon? trailingIcon = null)
        {
            var c = (accent as SolidColorBrush)?.Color ?? Color.FromRgb(59, 130, 246);
            var normalBg = filled ? new SolidColorBrush(c) : new SolidColorBrush(Color.FromArgb(34, c.R, c.G, c.B));
            var hoverBg = filled ? new SolidColorBrush(Color.FromArgb(220, c.R, c.G, c.B)) : new SolidColorBrush(Color.FromArgb(62, c.R, c.G, c.B));
            Brush fg = filled ? Brushes.White : accent;

            var sp = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            if (leadingIcon.HasValue)
            {
                var li = SvgIcons.Create(leadingIcon.Value, fg, fontSize + 1.0);
                if (li is FrameworkElement lfe) lfe.Margin = new Thickness(0, 0, 4, 0);
                sp.Children.Add(li);
            }
            sp.Children.Add(new TextBlock
            {
                Text = text, FontSize = fontSize, FontWeight = FontWeights.SemiBold,
                Foreground = fg, VerticalAlignment = VerticalAlignment.Center
            });
            if (trailingIcon.HasValue)
            {
                var ti = SvgIcons.Create(trailingIcon.Value, fg, fontSize);
                if (ti is FrameworkElement tfe) tfe.Margin = new Thickness(4, 0, 0, 0);
                sp.Children.Add(ti);
            }

            var b = new Border
            {
                Padding = pad ?? new Thickness(9, 4, 9, 4), CornerRadius = new CornerRadius(10),
                Background = normalBg, Cursor = Cursors.Hand, Child = sp
            };
            b.MouseEnter += (_, _) => b.Background = hoverBg;
            b.MouseLeave += (_, _) => b.Background = normalBg;
            b.MouseLeftButtonUp += (_, e) => { e.Handled = true; onClick(); };
            return b;
        }

        public static Border AppFallbackBadge(string displayName, ThemePalette pal)
        {
            string letter = string.IsNullOrWhiteSpace(displayName) ? "A" : displayName.Trim()[0].ToString().ToUpperInvariant();
            int hash = Math.Abs(displayName.GetHashCode());
            SolidColorBrush[] tones = { pal.Accent, pal.Cyan, pal.Purple, pal.Green, pal.Orange, pal.Teal };
            var tone = tones[hash % tones.Length];
            var c = tone.Color;
            return new Border
            {
                Width = 22, Height = 22, CornerRadius = new CornerRadius(6),
                Background = new SolidColorBrush(Color.FromArgb(36, c.R, c.G, c.B)),
                BorderBrush = new SolidColorBrush(Color.FromArgb(72, c.R, c.G, c.B)),
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = letter, FontSize = 10.8, FontWeight = FontWeights.Bold,
                    Foreground = tone, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
                }
            };
        }

        public static Border TintedSvgBadge(SvgIcon icon, SolidColorBrush tone, double boxSize = 24, double iconSize = 13)
        {
            var c = tone.Color;
            return new Border
            {
                Width = boxSize, Height = boxSize, CornerRadius = new CornerRadius(7),
                Background = new SolidColorBrush(Color.FromArgb(34, c.R, c.G, c.B)),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = SvgIcons.Create(icon, tone, iconSize)
            };
        }

        public static Border ToggleSwitch(bool isOn, ThemePalette pal, Action<bool> onChanged)
        {
            bool state = isOn;
            var knob = new Ellipse { Width = 14, Height = 14, Fill = Brushes.White, HorizontalAlignment = state ? HorizontalAlignment.Right : HorizontalAlignment.Left, Margin = new Thickness(2) };
            var track = new Border { Width = 34, Height = 18, CornerRadius = new CornerRadius(9), Background = state ? pal.Accent : pal.BorderBrush, Cursor = Cursors.Hand, Child = knob };
            track.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                state = !state;
                track.Background = state ? pal.Accent : pal.BorderBrush;
                knob.HorizontalAlignment = state ? HorizontalAlignment.Right : HorizontalAlignment.Left;
                onChanged(state);
            };
            return track;
        }

        public static void ApplyModernScrollBarStyle(ScrollViewer sv, ThemePalette pal)
        {
            string thumbHex = pal.IsDark ? "#52FFFFFF" : "#4A0F172A";
            string hoverHex = pal.IsDark ? "#96FFFFFF" : "#800F172A";

            string xaml = $@"
<Style xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'
       xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'
       TargetType='{{x:Type ScrollBar}}'>
  <Setter Property='OverridesDefaultStyle' Value='True'/>
  <Setter Property='Background' Value='Transparent'/>
  <Setter Property='Width' Value='8'/>
  <Setter Property='MinWidth' Value='8'/>
  <Setter Property='Margin' Value='2,4,2,4'/>
  <Setter Property='Template'>
    <Setter.Value>
      <ControlTemplate TargetType='{{x:Type ScrollBar}}'>
        <Grid Background='Transparent'>
          <Track x:Name='PART_Track' IsDirectionReversed='True'>
            <Track.DecreaseRepeatButton>
              <RepeatButton Command='ScrollBar.PageUpCommand' Focusable='False' Opacity='0'/>
            </Track.DecreaseRepeatButton>
            <Track.Thumb>
              <Thumb>
                <Thumb.Template>
                  <ControlTemplate TargetType='{{x:Type Thumb}}'>
                    <Border x:Name='Pill' Width='5' CornerRadius='2.5' HorizontalAlignment='Center' Background='{thumbHex}'/>
                    <ControlTemplate.Triggers>
                      <Trigger Property='IsMouseOver' Value='True'>
                        <Setter TargetName='Pill' Property='Background' Value='{hoverHex}'/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </Thumb.Template>
              </Thumb>
            </Track.Thumb>
            <Track.IncreaseRepeatButton>
              <RepeatButton Command='ScrollBar.PageDownCommand' Focusable='False' Opacity='0'/>
            </Track.IncreaseRepeatButton>
          </Track>
        </Grid>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>";

            var sbStyle = (Style)System.Windows.Markup.XamlReader.Parse(xaml);
            if (sv.Resources.Contains(typeof(ScrollBar))) sv.Resources.Remove(typeof(ScrollBar));
            sv.Resources.Add(typeof(ScrollBar), sbStyle);
        }

        public static Border ModernDropdown(string[] options, int selectedIdx, ThemePalette pal, Action<int> onChanged, double width = 166)
        {
            int cur = Math.Clamp(selectedIdx, 0, Math.Max(0, options.Length - 1));
            var normalBg = pal.IsDark ? ThemePalette.B(24, 255, 255, 255) : ThemePalette.B(14, 15, 23, 42);
            var hoverBg = pal.IsDark ? ThemePalette.B(40, 255, 255, 255) : ThemePalette.B(24, 15, 23, 42);

            var label = new TextBlock
            {
                Text = options.Length > 0 ? options[cur] : "",
                FontSize = 11.2,
                FontWeight = FontWeights.Medium,
                Foreground = pal.TextPrimary,
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            var chevron = SvgIcons.Create(SvgIcon.ChevronDown, pal.TextSecondary, 12, 2.0);
            if (chevron is FrameworkElement cfe) cfe.Margin = new Thickness(6, 0, 0, 0);

            var inner = new Grid();
            inner.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            inner.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(label, 0);
            Grid.SetColumn(chevron, 1);
            inner.Children.Add(label);
            inner.Children.Add(chevron);

            var trigger = new Border
            {
                Width = width,
                Height = 26,
                CornerRadius = new CornerRadius(8),
                Background = normalBg,
                BorderBrush = pal.BorderBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 0, 8, 0),
                Cursor = Cursors.Hand,
                Child = inner
            };

            var popup = new Popup
            {
                PlacementTarget = trigger,
                Placement = PlacementMode.Bottom,
                VerticalOffset = 3,
                AllowsTransparency = true,
                StaysOpen = false
            };

            void OpenMenu()
            {
                var stack = new StackPanel { Orientation = Orientation.Vertical };
                for (int i = 0; i < options.Length; i++)
                {
                    int idx = i;
                    bool isSel = idx == cur;
                    var itemGrid = new Grid();
                    itemGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    itemGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    var txt = new TextBlock
                    {
                        Text = options[idx],
                        FontSize = 11.2,
                        FontWeight = isSel ? FontWeights.SemiBold : FontWeights.Normal,
                        Foreground = isSel ? pal.Accent : pal.TextPrimary,
                        VerticalAlignment = VerticalAlignment.Center,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    };
                    Grid.SetColumn(txt, 0);
                    itemGrid.Children.Add(txt);
                    if (isSel)
                    {
                        var chk = SvgIcons.Create(SvgIcon.Check, pal.Accent, 11.5, 2.2);
                        if (chk is FrameworkElement chkFe) chkFe.Margin = new Thickness(6, 0, 0, 0);
                        Grid.SetColumn(chk, 1);
                        itemGrid.Children.Add(chk);
                    }

                    var itemRow = new Border
                    {
                        CornerRadius = new CornerRadius(6),
                        Padding = new Thickness(8, 5, 8, 5),
                        Margin = new Thickness(2, 1, 2, 1),
                        Background = isSel ? pal.AccentSoft : Brushes.Transparent,
                        Cursor = Cursors.Hand,
                        Child = itemGrid
                    };
                    itemRow.MouseEnter += (_, _) => { if (!isSel) itemRow.Background = pal.HoverBg; };
                    itemRow.MouseLeave += (_, _) => { itemRow.Background = isSel ? pal.AccentSoft : Brushes.Transparent; };
                    itemRow.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        cur = idx;
                        label.Text = options[cur];
                        popup.IsOpen = false;
                        onChanged(cur);
                    };
                    stack.Children.Add(itemRow);
                }

                var sv = new ScrollViewer
                {
                    MaxHeight = 220,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    Content = stack
                };
                ApplyModernScrollBarStyle(sv, pal);

                popup.Child = new Border
                {
                    MinWidth = width,
                    CornerRadius = new CornerRadius(10),
                    Background = pal.WindowBg,
                    BorderBrush = pal.BorderBrush,
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(3),
                    Margin = new Thickness(4, 2, 8, 8),
                    Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 3, Opacity = 0.38, Color = Colors.Black },
                    Child = sv
                };
                popup.IsOpen = true;
            }

            trigger.MouseEnter += (_, _) => { trigger.Background = hoverBg; trigger.BorderBrush = pal.Accent; };
            trigger.MouseLeave += (_, _) => { trigger.Background = normalBg; trigger.BorderBrush = pal.BorderBrush; };
            trigger.MouseLeftButtonUp += (_, e) => { e.Handled = true; if (popup.IsOpen) popup.IsOpen = false; else OpenMenu(); };
            return trigger;
        }

        public static SolidColorBrush BrushFromHex(string hex)
        {
            try { var b = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)); b.Freeze(); return b; }
            catch { return Brushes.DodgerBlue; }
        }

        public static void OpenUrl(string url) { try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { } }
    }

    // MARK: - Windows 11 Pro Smart Taskbar Speed + Hardware Strip

    public sealed class TaskbarSpeedStripWindow : Window
    {
        private readonly Border _pillBorder;
        private readonly StackPanel _rootStack, _netStack, _fanGroup;
        private readonly UIElement _fanIcon;
        private readonly TextBlock _upLabel, _downLabel, _cpuLabel, _gpuLabel, _ramLabel, _fpsLabel, _fanLabel;
        private readonly DispatcherTimer _guardTimer;

        private bool _isDragging, _wasDragged, _isHovered, _isAlerting;
        private Point _dragStartScreen;
        private double _winStartLeft, _winStartTop;

        public event Action? ClickedToToggleMonitor;
        public event Action? RightClicked;

        public TaskbarSpeedStripWindow()
        {
            Title = "Win11Netspeed Full Taskbar";
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            Topmost = true;
            ResizeMode = ResizeMode.NoResize;
            SizeToContent = SizeToContent.WidthAndHeight;

            var font = new FontFamily("Segoe UI Variable Text, Segoe UI");
            _upLabel = new TextBlock { FontFamily = font, FontSize = 11, FontWeight = FontWeights.SemiBold, Text = "↑ 0.00 Mbps", LineHeight = 14, LineStackingStrategy = LineStackingStrategy.BlockLineHeight };
            _downLabel = new TextBlock { FontFamily = font, FontSize = 11, FontWeight = FontWeights.SemiBold, Text = "↓ 0.00 Mbps", LineHeight = 14, LineStackingStrategy = LineStackingStrategy.BlockLineHeight };

            _netStack = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
            _netStack.Children.Add(_upLabel);
            _netStack.Children.Add(_downLabel);

            TextBlock MetricText(double leftMargin) => new()
            {
                FontFamily = font, FontSize = 11, FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(leftMargin, 0, 0, 0), Visibility = Visibility.Collapsed
            };

            _cpuLabel = MetricText(9);
            _gpuLabel = MetricText(8);
            _ramLabel = MetricText(8);
            _fpsLabel = MetricText(8);
            _fanLabel = new TextBlock { FontFamily = font, FontSize = 11, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(3, 0, 0, 0) };
            _fanIcon = SvgIcons.Create(SvgIcon.Fan, Brushes.DeepSkyBlue, 11.5, 2.0);
            _fanGroup = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(8, 0, 0, 0), Visibility = Visibility.Collapsed };
            _fanGroup.Children.Add(_fanIcon);
            _fanGroup.Children.Add(_fanLabel);

            _rootStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _rootStack.Children.Add(_netStack);
            _rootStack.Children.Add(_cpuLabel);
            _rootStack.Children.Add(_gpuLabel);
            _rootStack.Children.Add(_ramLabel);
            _rootStack.Children.Add(_fpsLabel);
            _rootStack.Children.Add(_fanGroup);

            _pillBorder = new Border
            {
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(8, 3, 8, 3),
                BorderThickness = new Thickness(1),
                BorderBrush = Brushes.Transparent,
                Background = ThemePalette.B(1, 0, 0, 0),
                Cursor = Cursors.Hand,
                Child = _rootStack
            };
            Content = _pillBorder;

            MouseEnter += (_, _) => { _isHovered = true; ApplyTaskbarColors(); };
            MouseLeave += (_, _) => { _isHovered = false; ApplyTaskbarColors(); };

            MouseLeftButtonDown += (_, e) =>
            {
                _wasDragged = false;
                if (AppSettings.Shared.Data.TaskbarAnchor == TaskbarAnchor.FreeDrag)
                {
                    _isDragging = true;
                    _dragStartScreen = PointToScreen(e.GetPosition(this));
                    _winStartLeft = Left; _winStartTop = Top;
                    CaptureMouse();
                }
            };
            MouseMove += (_, e) =>
            {
                if (!_isDragging) return;
                var cur = PointToScreen(e.GetPosition(this));
                double dx = cur.X - _dragStartScreen.X, dy = cur.Y - _dragStartScreen.Y;
                if (Math.Abs(dx) > 4 || Math.Abs(dy) > 4) _wasDragged = true;
                if (_wasDragged)
                {
                    var m = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice ?? Matrix.Identity;
                    Left = _winStartLeft + dx * m.M11; Top = _winStartTop + dy * m.M22;
                }
            };
            MouseLeftButtonUp += (_, _) =>
            {
                if (_isDragging)
                {
                    _isDragging = false; ReleaseMouseCapture();
                    if (_wasDragged)
                    {
                        AppSettings.Shared.Data.TaskbarFreeX = Left;
                        AppSettings.Shared.Data.TaskbarFreeY = Top;
                        AppSettings.Shared.Save();
                        return;
                    }
                }
                ClickedToToggleMonitor?.Invoke();
            };
            MouseRightButtonUp += (_, e) => { e.Handled = true; RightClicked?.Invoke(); };

            SourceInitialized += (_, _) =>
            {
                Win11ShellHelper.ApplyWin11Dwm(this, ThemePalette.IsWindowsTaskbarDarkMode(), toolWindow: true, noActivate: true);
                SyncPositionToWin11Taskbar(forceTopmost: true);
            };
            SizeChanged += (_, _) => SyncPositionToWin11Taskbar(forceTopmost: false);

            _guardTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(450) };
            _guardTimer.Tick += (_, _) => GuardTick();
            _guardTimer.Start();

            ApplyTaskbarColors();
        }

        public void ApplyTaskbarColors(bool? forceDark = null)
        {
            bool dark = forceDark ?? (AppSettings.Shared.Data.TaskbarMatchWinTheme
                ? ThemePalette.IsWindowsTaskbarDarkMode()
                : ThemePalette.Resolve(AppSettings.Shared.Data.Theme).IsDark);

            var fg = dark ? ThemePalette.B(248, 250, 252, 255) : ThemePalette.B(248, 20, 24, 32);
            _upLabel.Foreground = dark ? ThemePalette.B(245, 147, 197, 253) : ThemePalette.B(245, 29, 78, 216);
            _downLabel.Foreground = dark ? ThemePalette.B(245, 110, 231, 183) : ThemePalette.B(245, 21, 128, 61);
            _cpuLabel.Foreground = _isAlerting ? ThemePalette.B(255, 251, 146, 60) : fg;
            _gpuLabel.Foreground = dark ? ThemePalette.B(245, 196, 181, 253) : ThemePalette.B(245, 109, 40, 217);
            _ramLabel.Foreground = fg;
            _fpsLabel.Foreground = dark ? ThemePalette.B(255, 74, 222, 128) : ThemePalette.B(255, 22, 163, 74);
            var fanBrush = dark ? ThemePalette.B(235, 125, 211, 252) : ThemePalette.B(240, 3, 105, 161);
            _fanLabel.Foreground = fanBrush;
            SvgIcons.SetColor(_fanIcon, fanBrush);

            if (_isAlerting)
            {
                _pillBorder.Background = ThemePalette.B(64, 239, 68, 68);
                _pillBorder.BorderBrush = ThemePalette.B(170, 248, 113, 113);
            }
            else if (_isHovered)
            {
                _pillBorder.Background = dark ? ThemePalette.B(34, 255, 255, 255) : ThemePalette.B(24, 0, 0, 0);
                _pillBorder.BorderBrush = Brushes.Transparent;
            }
            else if (AppSettings.Shared.Data.TaskbarAnchor == TaskbarAnchor.FreeDrag)
            {
                _pillBorder.Background = dark ? ThemePalette.B(218, 24, 28, 38) : ThemePalette.B(226, 244, 246, 250);
                _pillBorder.BorderBrush = dark ? ThemePalette.B(54, 255, 255, 255) : ThemePalette.B(40, 0, 0, 0);
            }
            else
            {
                _pillBorder.Background = ThemePalette.B(1, 0, 0, 0);
                _pillBorder.BorderBrush = Brushes.Transparent;
            }
        }

        public void UpdateMetrics(SessionMonitorSnapshot snap)
        {
            var s = AppSettings.Shared.Data;
            var hw = snap.Hardware;
            _isAlerting = hw.HasOverheatAlert;

            string upVal = SpeedFormatter.MenuBarValue(snap.SystemUpBps, s.Unit, s.HideUnit);
            string downVal = SpeedFormatter.MenuBarValue(snap.SystemDownBps, s.Unit, s.HideUnit);
            _upLabel.Visibility = s.ShowUpload ? Visibility.Visible : Visibility.Collapsed;
            _downLabel.Visibility = s.ShowDownload ? Visibility.Visible : Visibility.Collapsed;
            _upLabel.Text = s.HideArrows ? upVal : $"↑ {upVal}";
            _downLabel.Text = s.HideArrows ? downVal : $"↓ {downVal}";

            string p = s.HideCpuRamPercent ? "" : "%";

            // CPU % + optional CPU Temp
            if (s.ShowMenuCpu || (s.ShowMenuCpuTemp && hw.CpuPackageTempC.HasValue))
            {
                var parts = new List<string>();
                if (s.ShowMenuCpu) parts.Add(s.HideCpuRamIcons ? $"{snap.SystemCpuPercent:F0}{p}" : $"CPU {snap.SystemCpuPercent:F0}{p}");
                if (s.ShowMenuCpuTemp && hw.CpuPackageTempC.HasValue) parts.Add($"{hw.CpuPackageTempC:F0}°C");
                _cpuLabel.Text = string.Join(" ", parts);
                _cpuLabel.Visibility = Visibility.Visible;
            }
            else _cpuLabel.Visibility = Visibility.Collapsed;

            // GPU % + optional GPU Temp
            if (s.ShowMenuGpu || (s.ShowMenuGpuTemp && hw.GpuCoreTempC.HasValue))
            {
                var parts = new List<string>();
                if (s.ShowMenuGpu) parts.Add($"GPU {hw.GpuLoadPercent:F0}{p}");
                if (s.ShowMenuGpuTemp && hw.GpuCoreTempC.HasValue) parts.Add($"{hw.GpuCoreTempC:F0}°C");
                _gpuLabel.Text = string.Join(" ", parts);
                _gpuLabel.Visibility = Visibility.Visible;
            }
            else _gpuLabel.Visibility = Visibility.Collapsed;

            // RAM %
            if (s.ShowMenuRam)
            {
                double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
                _ramLabel.Text = s.HideCpuRamIcons ? $"{ramPct:F0}{p}" : $"RAM {ramPct:F0}{p}";
                _ramLabel.Visibility = Visibility.Visible;
            }
            else _ramLabel.Visibility = Visibility.Collapsed;

            // Live FPS
            if (s.ShowMenuFps && hw.Fps.IsActive && hw.Fps.CurrentFps > 0)
            {
                _fpsLabel.Text = $"{hw.Fps.CurrentFps:F0} FPS";
                _fpsLabel.Visibility = Visibility.Visible;
            }
            else _fpsLabel.Visibility = Visibility.Collapsed;

            // Primary Fan RPM
            if (s.ShowMenuFan && hw.PrimaryFanRpm.HasValue && hw.PrimaryFanRpm.Value > 0)
            {
                _fanLabel.Text = $"{hw.PrimaryFanRpm:F0}";
                _fanGroup.Visibility = Visibility.Visible;
            }
            else _fanGroup.Visibility = Visibility.Collapsed;

            ApplyTaskbarColors();
        }

        public void SyncPositionToWin11Taskbar(bool forceTopmost)
        {
            if (_isDragging || !IsVisible) return;
            var s = AppSettings.Shared.Data;
            var src = PresentationSource.FromVisual(this);
            if (src?.CompositionTarget == null) return;
            var fromDev = src.CompositionTarget.TransformFromDevice;

            double myW = ActualWidth > 10 ? ActualWidth : 160;
            double myH = ActualHeight > 10 ? ActualHeight : 32;

            if (s.TaskbarAnchor == TaskbarAnchor.FreeDrag)
            {
                if (s.TaskbarFreeX.HasValue && s.TaskbarFreeY.HasValue) { Left = s.TaskbarFreeX.Value; Top = s.TaskbarFreeY.Value; }
                if (forceTopmost) Win11ShellHelper.ForceTopmost(new WindowInteropHelper(this).Handle);
                return;
            }

            IntPtr trayWnd = Win11ShellHelper.FindWindow("Shell_TrayWnd", null);
            if (trayWnd == IntPtr.Zero || !Win11ShellHelper.GetWindowRect(trayWnd, out var trayRect)) return;

            var screenBounds = System.Windows.Forms.Screen.PrimaryScreen?.Bounds ?? new System.Drawing.Rectangle(0, 0, 1920, 1080);
            if (trayRect.Top >= screenBounds.Bottom - 4) { Opacity = 0; return; }
            Opacity = 1;

            double trayLeftDip = trayRect.Left * fromDev.M11;
            double trayTopDip = trayRect.Top * fromDev.M22;
            double trayRightDip = trayRect.Right * fromDev.M11;
            double trayHeightDip = (trayRect.Bottom - trayRect.Top) * fromDev.M22;

            double targetTop = trayTopDip + Math.Max(0, (trayHeightDip - myH) / 2.0);
            double targetLeft;
            if (s.TaskbarAnchor == TaskbarAnchor.LeftSide) targetLeft = trayLeftDip + 12;
            else
            {
                IntPtr notifyWnd = Win11ShellHelper.FindWindowEx(trayWnd, IntPtr.Zero, "TrayNotifyWnd", null);
                if (notifyWnd != IntPtr.Zero && Win11ShellHelper.GetWindowRect(notifyWnd, out var notifyRect) && notifyRect.Left > trayRect.Left)
                    targetLeft = notifyRect.Left * fromDev.M11 - myW - 6;
                else
                    targetLeft = trayRightDip - myW - 190;
            }

            targetLeft = Math.Max(trayLeftDip + 4, Math.Min(trayRightDip - myW - 4, targetLeft));
            if (Math.Abs(Left - targetLeft) > 0.5) Left = targetLeft;
            if (Math.Abs(Top - targetTop) > 0.5) Top = targetTop;
            if (forceTopmost) Win11ShellHelper.ForceTopmost(new WindowInteropHelper(this).Handle);
        }

        private void GuardTick()
        {
            var s = AppSettings.Shared.Data;
            if (!s.ShowTaskbarStrip) { if (IsVisible) Hide(); return; }
            if (s.HideTaskbarInFullscreen && Win11ShellHelper.IsFullscreenAppActive()) { if (IsVisible) Hide(); return; }
            if (!IsVisible) Show();
            SyncPositionToWin11Taskbar(forceTopmost: false);
            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd != IntPtr.Zero && Win11ShellHelper.GetWindowRect(hwnd, out var r) && Win11ShellHelper.IsCoveredByOtherWindow(hwnd, r))
                Win11ShellHelper.ForceTopmost(hwnd);
        }
    }

    // MARK: - Pop-Out Pinned Tab Mini HUD Window (Per-Tab Floating Card + Gaming Click-Through!)

    public sealed class PinnedTabHudWindow : Window
    {
        public MonitorTab Tab { get; }
        private readonly Border _card, _badgePill, _closeHost;
        private readonly UIElement _tabIcon, _badgeIcon;
        private readonly TextBlock _headerTitle, _badgeMode, _bigVal, _subVal, _extraLine;
        private readonly ProChartCanvas _chart;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public event Action<MonitorTab>? UnpinRequested;
        public event Action<MonitorTab>? OpenMainTabRequested;

        public PinnedTabHudWindow(MonitorTab tab)
        {
            Tab = tab;
            Title = $"Win11Netspeed Full · {tab}";
            Width = 268;
            Height = 158;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ResizeMode = ResizeMode.NoResize;
            Topmost = true;

            var grid = new Grid { Margin = new Thickness(11, 8, 11, 8) };
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var header = new Grid();
            var hLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _tabIcon = SvgIcons.Create(SvgIcons.ForTab(tab), Brushes.DodgerBlue, 12.5, 2.0);
            if (_tabIcon is FrameworkElement tfe) tfe.Margin = new Thickness(0, 0, 5, 0);
            _headerTitle = new TextBlock { FontSize = 11.2, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };

            _badgeIcon = SvgIcons.Create(SvgIcon.GpuGamepad, Brushes.LimeGreen, 10.5, 2.0);
            if (_badgeIcon is FrameworkElement bfe) bfe.Margin = new Thickness(0, 0, 3, 0);
            _badgeMode = new TextBlock { Text = "Xuyên chuột", FontSize = 9.2, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            var badgeRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            badgeRow.Children.Add(_badgeIcon);
            badgeRow.Children.Add(_badgeMode);
            _badgePill = new Border { CornerRadius = new CornerRadius(6), Padding = new Thickness(5, 1.5, 5, 1.5), Margin = new Thickness(6, 0, 0, 0), Child = badgeRow, Visibility = Visibility.Collapsed };

            hLeft.Children.Add(_tabIcon);
            hLeft.Children.Add(_headerTitle);
            hLeft.Children.Add(_badgePill);

            _closeHost = new Border { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            header.Children.Add(hLeft);
            header.Children.Add(_closeHost);
            Grid.SetRow(header, 0);
            grid.Children.Add(header);

            _bigVal = new TextBlock { FontSize = 17.5, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 3, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis };
            Grid.SetRow(_bigVal, 1);
            grid.Children.Add(_bigVal);

            var subStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 1, 0, 3) };
            _subVal = new TextBlock { FontSize = 10.5, TextTrimming = TextTrimming.CharacterEllipsis };
            _extraLine = new TextBlock { FontSize = 10, TextTrimming = TextTrimming.CharacterEllipsis };
            subStack.Children.Add(_subVal);
            subStack.Children.Add(_extraLine);
            Grid.SetRow(subStack, 2);
            grid.Children.Add(subStack);

            _chart = new ProChartCanvas { Height = 44 };
            Grid.SetRow(_chart, 3);
            grid.Children.Add(_chart);

            _card = new Border
            {
                Margin = new Thickness(6),
                CornerRadius = new CornerRadius(14),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 3, Opacity = 0.34, Color = Colors.Black },
                Child = grid
            };
            Content = _card;

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ClickCount == 2) { OpenMainTabRequested?.Invoke(Tab); return; }
                if (e.ButtonState == MouseButtonState.Pressed)
                {
                    DragMove();
                    AppSettings.Shared.Data.PinnedTabPositions[Tab.ToString()] = new SavedPoint { X = Left, Y = Top };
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

        public void RestorePosition()
        {
            var wa = SystemParameters.WorkArea;
            if (AppSettings.Shared.Data.PinnedTabPositions.TryGetValue(Tab.ToString(), out var pt))
            {
                Left = Math.Clamp(pt.X, wa.Left, wa.Right - Width);
                Top = Math.Clamp(pt.Y, wa.Top, wa.Bottom - Height);
            }
            else
            {
                int idx = (int)Tab;
                Left = wa.Left + 18 + (idx % 3) * (Width + 12);
                Top = wa.Top + 18 + (idx / 3) * (Height + 12);
            }
        }

        public void ApplyThemeAndOverlaySettings()
        {
            var s = AppSettings.Shared.Data;
            _pal = ThemePalette.Resolve(s.Theme);
            Opacity = Math.Clamp(s.PinnedOverlayOpacity, 0.35, 1.0);
            _card.Background = _pal.WindowBg;
            _card.BorderBrush = _pal.BorderBrush;
            _headerTitle.Text = L10n.S(L10n.TabKey(Tab));
            _headerTitle.Foreground = _pal.Accent;
            SvgIcons.SetColor(_tabIcon, _pal.Accent);

            var gc = _pal.Green.Color;
            _badgePill.Background = new SolidColorBrush(Color.FromArgb(36, gc.R, gc.G, gc.B));
            _badgeMode.Foreground = _pal.Green;
            SvgIcons.SetColor(_badgeIcon, _pal.Green);
            _badgePill.Visibility = s.PinnedOverlayClickThrough ? Visibility.Visible : Visibility.Collapsed;

            _closeHost.Child = UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.UnpinThisTab), _pal, () => UnpinRequested?.Invoke(Tab), hoverFg: _pal.Red, size: 20, iconSize: 10.5);
            _closeHost.Visibility = s.PinnedOverlayClickThrough ? Visibility.Collapsed : Visibility.Visible;

            _bigVal.Foreground = _pal.TextPrimary;
            _subVal.Foreground = _pal.TextSecondary;
            _extraLine.Foreground = _pal.TextTertiary;
            Win11ShellHelper.SetClickThrough(this, s.PinnedOverlayClickThrough);
        }

        public void UpdateSnapshot(SessionMonitorSnapshot snap)
        {
            var hw = snap.Hardware;
            switch (Tab)
            {
                case MonitorTab.Network:
                    _bigVal.Text = $"↓ {SpeedFormatter.CompactRate(snap.SystemDownBps)}";
                    _subVal.Text = $"↑ {SpeedFormatter.CompactRate(snap.SystemUpBps)} · {L10n.S(L10nKey.TotalPrefix)} {SpeedFormatter.DataSize(snap.SessionTotalDownBytes + snap.SessionTotalUpBytes)}";
                    _extraLine.Text = snap.NetworkApps.FirstOrDefault() is { } topNet ? $"Top: {topNet.Target.DisplayName}" : "";
                    _chart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "↓", Unit = " KB/s", Color = _pal.Cyan.Color, Values = snap.NetDownHistory },
                        new ChartSeries { Label = "↑", Unit = " KB/s", Color = _pal.Purple.Color, Values = snap.NetUpHistory, FillArea = false });
                    break;
                case MonitorTab.Cpu:
                    _bigVal.Text = $"{snap.SystemCpuPercent:F1}%{(hw.CpuPackageTempC.HasValue ? $" · {hw.CpuPackageTempC:F0}°C" : "")}";
                    _subVal.Text = $"{(hw.CpuAvgClockMHz.HasValue ? SpeedFormatter.ClockMHz(hw.CpuAvgClockMHz.Value) : "")}{(hw.CpuPowerW.HasValue ? $" · {hw.CpuPowerW:F0}W" : "")}";
                    _extraLine.Text = $"{L10n.S(L10nKey.PeakPrefix)}: {snap.PeakSystemCpuPercent:F1}%";
                    _chart.SetSeries(_pal.IsDark, 100,
                        new ChartSeries { Label = "CPU", Unit = "%", Color = _pal.Orange.Color, Values = snap.CpuHistory },
                        new ChartSeries { Label = "Temp", Unit = "°C", Color = _pal.Red.Color, Values = snap.CpuTempHistory, FillArea = false });
                    break;
                case MonitorTab.GpuFps:
                    _bigVal.Text = hw.Fps.IsActive ? $"{hw.Fps.CurrentFps:F0} FPS · GPU {hw.GpuLoadPercent:F0}%" : $"GPU {hw.GpuLoadPercent:F0}%";
                    _subVal.Text = hw.Fps.IsActive
                        ? $"1% Low {hw.Fps.OnePercentLowFps:F0} · {hw.Fps.FrametimeMs:F1} ms{(hw.GpuCoreTempC.HasValue ? $" · {hw.GpuCoreTempC:F0}°C" : "")}"
                        : $"VRAM {hw.GpuVramUsedMB / 1024.0:F1}/{hw.GpuVramTotalMB / 1024.0:F1} GB{(hw.GpuCoreTempC.HasValue ? $" · {hw.GpuCoreTempC:F0}°C" : "")}";
                    _extraLine.Text = hw.GpuName;
                    _chart.SetSeries(_pal.IsDark, hw.Fps.IsActive ? null : 100,
                        hw.Fps.IsActive
                            ? new ChartSeries { Label = "FPS", Unit = "", Color = _pal.Green.Color, Values = snap.FpsHistory }
                            : new ChartSeries { Label = "GPU", Unit = "%", Color = _pal.Purple.Color, Values = snap.GpuLoadHistory });
                    break;
                case MonitorTab.Ram:
                    double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
                    _bigVal.Text = $"{SpeedFormatter.DataSize(snap.SystemRamUsedBytes)} ({ramPct:F0}%)";
                    _subVal.Text = $"{L10n.S(L10nKey.PeakPrefix)}: {SpeedFormatter.DataSize(snap.PeakSystemRamBytes)} / {SpeedFormatter.DataSize(snap.SystemRamTotalBytes)}";
                    _extraLine.Text = snap.RamApps.FirstOrDefault() is { } topRam ? $"Top: {topRam.Target.DisplayName}" : "";
                    _chart.SetSeries(_pal.IsDark, 100, new ChartSeries { Label = "RAM", Unit = "%", Color = _pal.Purple.Color, Values = snap.RamHistory });
                    break;
                case MonitorTab.Disk:
                    _bigVal.Text = $"R {hw.TotalDiskReadMBps:F1} · W {hw.TotalDiskWriteMBps:F1} MB/s";
                    var d0 = hw.Drives.FirstOrDefault();
                    _subVal.Text = d0 != null ? $"{d0.Name}{(d0.TempC.HasValue ? $" · {d0.TempC:F0}°C" : "")}{(d0.SmartLifePercent.HasValue ? $" · SMART {d0.SmartLifePercent:F0}%" : "")}" : $"Active {hw.DiskActivePercent:F0}%";
                    _extraLine.Text = hw.Partitions.FirstOrDefault() is { } p0 ? $"{p0.Root} {p0.UsedPercent:F0}% ({SpeedFormatter.DataSize(p0.UsedBytes)}/{SpeedFormatter.DataSize(p0.TotalBytes)})" : "";
                    _chart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "Read", Unit = " MB/s", Color = _pal.Green.Color, Values = snap.DiskReadHistory },
                        new ChartSeries { Label = "Write", Unit = " MB/s", Color = _pal.Cyan.Color, Values = snap.DiskWriteHistory, FillArea = false });
                    break;
                case MonitorTab.ThermalFan:
                    _bigVal.Text = hw.CpuPackageTempC.HasValue
                        ? $"CPU {hw.CpuPackageTempC:F0}°C{(hw.GpuCoreTempC.HasValue ? $" · GPU {hw.GpuCoreTempC:F0}°C" : "")}"
                        : L10n.S(L10nKey.ThermalZones);
                    _subVal.Text = hw.PrimaryFanRpm.HasValue ? $"Fan {hw.PrimaryFanRpm:F0} RPM · {hw.Thermals.Count} sensors" : $"{hw.Thermals.Count} thermal sensors";
                    _extraLine.Text = hw.HasOverheatAlert ? hw.AlertSummary : "Thermal OK";
                    _extraLine.Foreground = hw.HasOverheatAlert ? _pal.Red : _pal.Green;
                    _chart.SetSeries(_pal.IsDark, 105,
                        new ChartSeries { Label = "CPU", Unit = "°C", Color = _pal.Orange.Color, Values = snap.CpuTempHistory },
                        new ChartSeries { Label = "GPU", Unit = "°C", Color = _pal.Red.Color, Values = snap.GpuTempHistory, FillArea = false });
                    break;
                case MonitorTab.Battery:
                    var b = snap.Battery;
                    _bigVal.Text = b.HasBattery ? $"{b.Percent}% · {(b.PowerWatts >= 0 ? "+" : "-")}{Math.Abs(b.PowerWatts):F1}W" : "AC Power";
                    _subVal.Text = b.BatteryVoltageV > 1 ? $"{b.BatteryVoltageV:F1}V · {Math.Abs(b.BatteryAmps):F2}A" : L10n.S(L10nKey.AcPowerDesktop);
                    _extraLine.Text = b.HealthPercent.HasValue ? $"{L10n.S(L10nKey.BatteryHealth)}: {b.HealthPercent}%" : "";
                    _chart.SetSeries(_pal.IsDark, 100, new ChartSeries { Label = "Pin", Unit = "%", Color = _pal.Green.Color, Values = snap.BatteryPercentHistory });
                    break;
                case MonitorTab.Connections:
                    _bigVal.Text = $"{snap.Connections.Count} sockets";
                    _subVal.Text = $"ESTABLISHED: {snap.Connections.Count(c => c.State == "ESTABLISHED")}";
                    _extraLine.Text = snap.Connections.FirstOrDefault() is { } c0 ? $"{c0.AppName} → {c0.RemoteIp}:{c0.RemotePort}" : "";
                    _chart.SetSeries(_pal.IsDark, null, new ChartSeries { Label = "Net", Unit = " KB/s", Color = _pal.Teal.Color, Values = snap.NetDownHistory });
                    break;
                case MonitorTab.Blocked:
                    var blk = AppNetworkBlocker.Shared.GetBlockedRecords();
                    _bigVal.Text = $"{blk.Count} {L10n.S(L10nKey.TabBlocked)}";
                    _subVal.Text = "Windows Firewall WFP Active";
                    _extraLine.Text = blk.FirstOrDefault()?.DisplayName ?? L10n.S(L10nKey.NoBlockedApps);
                    _chart.SetSeries(_pal.IsDark, null, new ChartSeries { Label = "Net", Unit = " KB/s", Color = _pal.Orange.Color, Values = snap.NetDownHistory });
                    break;
            }
        }
    }

    // MARK: - 9-Tab Full Hardware Monitor HUD Popup

    public sealed class MonitorPopupWindow : Window
    {
        private readonly Border _outerCard;
        private readonly TextBlock _titleText, _durationPill, _alertBannerText;
        private readonly Border _alertBanner;
        private readonly StackPanel _headerActions;
        private readonly Border _tabStripBorder;
        private readonly StackPanel _tabRowsHost;
        private readonly Border _leftCard, _rightCard;
        private readonly TextBlock _leftTitle, _leftValue, _leftSub;
        private readonly TextBlock _rightTitle, _rightValue, _rightSub;
        private readonly ProChartCanvas _leftChart, _rightChart;
        private readonly ScrollViewer _scrollViewer;
        private readonly StackPanel _rowsPanel;
        private readonly TextBlock _emptyLabel, _footerLeft;
        private readonly StackPanel _footerRightHost;

        private MonitorTab _selectedTab = MonitorTab.Network;
        private SessionMonitorSnapshot _snapshot = new();
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public List<BlockedAppRecord>? PreviewBlockedOverride { get; set; }

        public event Action<MonitorTab>? TogglePinTabRequested;
        public event Action? ExportCsvRequested;
        public event Action? ToggleWidgetRequested;
        public event Action? OpenSettingsRequested;
        public event Action? ResetSessionRequested;
        public event Action? HideRequested;
        public event Action<AppTarget>? QuickCloseAppRequested;
        public event Action<AppTarget>? BlockAppRequested;
        public event Action<string>? UnblockAppRequested;
        public event Action<ActiveConnectionEntry>? KillConnectionRequested;
        public event Action<PowerPlanKind>? SetPowerPlanRequested;

        public MonitorPopupWindow()
        {
            Title = "Win11Netspeed Full";
            Width = 492;
            Height = 656;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ResizeMode = ResizeMode.NoResize;
            Topmost = AppSettings.Shared.Data.PinMonitorOnTop;

            var rootGrid = new Grid();
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(44) });   // Header
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });     // Overheat Alert Banner
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });     // 2-row 9-Tab Bar
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(136) }); // Dual Pro Chart Cards
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Detail List
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(30) });  // Footer

            // Row 0: Header (2 columns so title/timer never collide with action buttons)
            var header = new Grid { Margin = new Thickness(14, 10, 12, 2), Background = Brushes.Transparent };
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            header.MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) DragMove(); };

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
            _titleText = new TextBlock { Text = "Win11Netspeed Full", FontSize = 13.5, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            _durationPill = new TextBlock { Text = "00:00", FontSize = 10.5, Margin = new Thickness(7, 2, 0, 0), VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
            titleRow.Children.Add(_titleText);
            titleRow.Children.Add(_durationPill);
            Grid.SetColumn(titleRow, 0);
            header.Children.Add(titleRow);

            _headerActions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(_headerActions, 1);
            header.Children.Add(_headerActions);
            Grid.SetRow(header, 0);
            rootGrid.Children.Add(header);

            // Row 1: Overheat Alert Banner (auto-visible only when threshold exceeded)
            var alertRow = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            var alertIco = SvgIcons.Create(SvgIcon.AlertTriangle, Brushes.White, 13, 2.1);
            if (alertIco is FrameworkElement aife) aife.Margin = new Thickness(0, 0, 5, 0);
            _alertBannerText = new TextBlock { FontSize = 11, FontWeight = FontWeights.SemiBold, Foreground = Brushes.White, VerticalAlignment = VerticalAlignment.Center };
            alertRow.Children.Add(alertIco);
            alertRow.Children.Add(_alertBannerText);
            _alertBanner = new Border
            {
                Margin = new Thickness(12, 2, 12, 2), Padding = new Thickness(8, 4, 8, 4),
                CornerRadius = new CornerRadius(8), Background = ThemePalette.B(215, 220, 38, 38),
                Visibility = Visibility.Collapsed, Child = alertRow
            };
            Grid.SetRow(_alertBanner, 1);
            rootGrid.Children.Add(_alertBanner);

            // Row 2: 2-row compact 9-tab selector (5 tabs top + 4 tabs bottom)
            _tabRowsHost = new StackPanel { Orientation = Orientation.Vertical };
            _tabStripBorder = new Border { Margin = new Thickness(12, 3, 12, 4), CornerRadius = new CornerRadius(10), Padding = new Thickness(3), Child = _tabRowsHost };
            Grid.SetRow(_tabStripBorder, 2);
            rootGrid.Children.Add(_tabStripBorder);

            // Row 3: Dual Pro Spline Metric Cards
            var cardsGrid = new Grid { Margin = new Thickness(12, 2, 12, 6) };
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(8) });
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            (_leftCard, _leftTitle, _leftValue, _leftSub, _leftChart) = BuildMetricCard();
            (_rightCard, _rightTitle, _rightValue, _rightSub, _rightChart) = BuildMetricCard();
            Grid.SetColumn(_leftCard, 0);
            Grid.SetColumn(_rightCard, 2);
            cardsGrid.Children.Add(_leftCard);
            cardsGrid.Children.Add(_rightCard);
            Grid.SetRow(cardsGrid, 3);
            rootGrid.Children.Add(cardsGrid);

            // Row 4: Scrollable List / Sensors / Connections
            var listHost = new Grid { Margin = new Thickness(10, 0, 10, 2) };
            _rowsPanel = new StackPanel { Orientation = Orientation.Vertical };
            _scrollViewer = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Content = _rowsPanel };
            _emptyLabel = new TextBlock { FontSize = 12, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Collapsed };
            listHost.Children.Add(_scrollViewer);
            listHost.Children.Add(_emptyLabel);
            Grid.SetRow(listHost, 4);
            rootGrid.Children.Add(listHost);

            // Row 5: Footer (with crisp inline SVG legend!)
            var footer = new Grid { Margin = new Thickness(14, 0, 14, 8) };
            _footerLeft = new TextBlock { FontSize = 10.8, VerticalAlignment = VerticalAlignment.Center };
            _footerRightHost = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            footer.Children.Add(_footerLeft);
            footer.Children.Add(_footerRightHost);
            Grid.SetRow(footer, 5);
            rootGrid.Children.Add(footer);

            _outerCard = new Border
            {
                Margin = new Thickness(8),
                CornerRadius = new CornerRadius(16),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.36, Color = Colors.Black },
                Child = rootGrid
            };
            Content = _outerCard;

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: true);
            ApplyThemeAndChrome();
        }

        private static (Border Card, TextBlock Title, TextBlock Value, TextBlock Sub, ProChartCanvas Chart) BuildMetricCard()
        {
            var g = new Grid();
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var title = new TextBlock { FontSize = 10.2, FontWeight = FontWeights.Medium, TextTrimming = TextTrimming.CharacterEllipsis };
            var val = new TextBlock { FontSize = 16.0, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 1, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis };
            var sub = new TextBlock { FontSize = 10.0, Margin = new Thickness(0, 1, 0, 2), TextTrimming = TextTrimming.CharacterEllipsis };
            var chart = new ProChartCanvas { Height = 52, Margin = new Thickness(0, 2, 0, 0) };

            Grid.SetRow(title, 0); Grid.SetRow(val, 1); Grid.SetRow(sub, 2); Grid.SetRow(chart, 3);
            g.Children.Add(title); g.Children.Add(val); g.Children.Add(sub); g.Children.Add(chart);
            var card = new Border { CornerRadius = new CornerRadius(12), Padding = new Thickness(10, 7, 10, 6), Child = g };
            return (card, title, val, sub, chart);
        }

        public void SelectTab(MonitorTab tab) { _selectedTab = tab; RebuildHeaderButtons(); RebuildTabs(); RenderSnapshot(); }
        public void UpdateSnapshot(SessionMonitorSnapshot snap) { _snapshot = snap; if (IsVisible) RenderSnapshot(); }
        public void ForceUpdateSnapshot(SessionMonitorSnapshot snap) { _snapshot = snap; RenderSnapshot(); }
        public void ApplyWindowLevel() { Topmost = AppSettings.Shared.Data.PinMonitorOnTop; RebuildHeaderButtons(); }

        public void AnchorAboveTaskbarStrip(Window? strip)
        {
            var wa = SystemParameters.WorkArea;
            if (strip != null && strip.IsVisible)
            {
                Left = Math.Clamp(strip.Left + strip.ActualWidth / 2.0 - Width / 2.0, wa.Left + 6, wa.Right - Width - 6);
                Top = Math.Clamp(strip.Top - Height - 6, wa.Top + 6, wa.Bottom - Height - 6);
            }
            else
            {
                Left = wa.Right - Width - 12;
                Top = wa.Bottom - Height - 12;
            }
        }

        public void ApplyThemeAndChrome()
        {
            _pal = ThemePalette.Resolve(AppSettings.Shared.Data.Theme);
            _outerCard.Background = _pal.WindowBg;
            _outerCard.BorderBrush = _pal.BorderBrush;
            _titleText.Foreground = _pal.TextPrimary;
            _durationPill.Foreground = _pal.TextSecondary;
            _tabStripBorder.Background = _pal.CardBg;
            _leftCard.Background = _pal.CardBg; _rightCard.Background = _pal.CardBg;
            _leftTitle.Foreground = _pal.TextSecondary; _leftValue.Foreground = _pal.TextPrimary; _leftSub.Foreground = _pal.TextSecondary;
            _rightTitle.Foreground = _pal.TextSecondary; _rightValue.Foreground = _pal.TextPrimary; _rightSub.Foreground = _pal.TextSecondary;
            _emptyLabel.Foreground = _pal.TextSecondary;
            _footerLeft.Foreground = _pal.TextSecondary;
            RebuildFooterLegend();
            UiFactory.ApplyModernScrollBarStyle(_scrollViewer, _pal);

            RebuildHeaderButtons();
            RebuildTabs();
            RenderSnapshot();
        }

        private void RebuildFooterLegend()
        {
            _footerRightHost.Children.Clear();
            void AddLeg(SvgIcon ico, string label, bool sep = true)
            {
                var el = SvgIcons.Create(ico, _pal.TextTertiary, 10.2, 2.0);
                if (el is FrameworkElement fe) fe.Margin = new Thickness(0, 0, 3, 0);
                _footerRightHost.Children.Add(el);
                _footerRightHost.Children.Add(new TextBlock
                {
                    Text = sep ? $"{label}  ·  " : label,
                    FontSize = 10.0, Foreground = _pal.TextTertiary, VerticalAlignment = VerticalAlignment.Center
                });
            }
            bool isVi = AppSettings.Shared.Language == AppLanguage.Vi;
            AddLeg(SvgIcon.Pin, isVi ? "ghim tab" : "pin tab");
            AddLeg(SvgIcon.Block, isVi ? "chặn mạng" : "block");
            AddLeg(SvgIcon.Close, isVi ? "tắt hẳn" : "force close", sep: false);
        }

        private void RebuildHeaderButtons()
        {
            _headerActions.Children.Clear();
            var s = AppSettings.Shared.Data;
            bool tabPinned = s.PinnedTabs.Contains(_selectedTab);
            bool isVi = AppSettings.Shared.Language == AppLanguage.Vi;

            // Pop-out / Pin THIS specific tab as floating mini HUD!
            var pinTabBtn = UiFactory.PillButton(
                tabPinned ? (isVi ? "Đã ghim" : "Pinned") : (isVi ? "Ghim tab" : "Pin tab"),
                tabPinned ? _pal.Green : _pal.Accent,
                () => TogglePinTabRequested?.Invoke(_selectedTab),
                filled: tabPinned,
                fontSize: 10.2,
                pad: new Thickness(8, 3.5, 8, 3.5),
                leadingIcon: tabPinned ? SvgIcon.PinFilled : SvgIcon.Pin);
            pinTabBtn.ToolTip = tabPinned ? L10n.S(L10nKey.UnpinThisTab) : L10n.S(L10nKey.PinThisTab);
            pinTabBtn.Margin = new Thickness(0, 0, 5, 0);
            _headerActions.Children.Add(pinTabBtn);

            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.DownloadCsv, L10n.S(L10nKey.ExportCsv), _pal, () => ExportCsvRequested?.Invoke(), hoverFg: _pal.Teal, size: 24, iconSize: 13));
            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.Widget, L10n.S(L10nKey.WidgetTooltip), _pal, () => ToggleWidgetRequested?.Invoke(), activeFg: s.ShowDesktopWidget ? _pal.Accent : _pal.TextSecondary, hoverFg: _pal.Accent, size: 24, iconSize: 12.5));
            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.Settings, L10n.S(L10nKey.SettingsTooltip), _pal, () => OpenSettingsRequested?.Invoke(), hoverFg: _pal.Accent, size: 24, iconSize: 13));
            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.Refresh, L10n.S(L10nKey.ResetTooltip), _pal, () => ResetSessionRequested?.Invoke(), hoverFg: _pal.Accent, size: 24, iconSize: 12.5));
            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.Minimize, L10n.S(L10nKey.HidePopupTooltip), _pal, () => HideRequested?.Invoke(), hoverFg: _pal.TextPrimary, size: 24, iconSize: 12));
            _headerActions.Children.Add(UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => HideRequested?.Invoke(), hoverFg: _pal.Red, size: 24, iconSize: 12));
        }

        private void RebuildTabs()
        {
            _tabRowsHost.Children.Clear();
            var row1Tabs = new[] { MonitorTab.Network, MonitorTab.Cpu, MonitorTab.GpuFps, MonitorTab.Ram, MonitorTab.Disk };
            var row2Tabs = new[] { MonitorTab.ThermalFan, MonitorTab.Battery, MonitorTab.Connections, MonitorTab.Blocked };

            _tabRowsHost.Children.Add(BuildTabRow(row1Tabs));
            var r2 = BuildTabRow(row2Tabs);
            r2.Margin = new Thickness(0, 3, 0, 0);
            _tabRowsHost.Children.Add(r2);
        }

        private Grid BuildTabRow(MonitorTab[] tabs)
        {
            var g = new Grid { Height = 26 };
            for (int i = 0; i < tabs.Length; i++) g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var pinned = AppSettings.Shared.Data.PinnedTabs;

            for (int i = 0; i < tabs.Length; i++)
            {
                var tab = tabs[i];
                bool selected = tab == _selectedTab;
                bool isPinned = pinned.Contains(tab);
                var fg = selected ? _pal.Accent : _pal.TextSecondary;

                var content = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
                var ico = SvgIcons.Create(SvgIcons.ForTab(tab), fg, 11.0, 2.0);
                if (ico is FrameworkElement ife) ife.Margin = new Thickness(0, 0, 4, 0);
                content.Children.Add(ico);
                content.Children.Add(new TextBlock
                {
                    Text = L10n.S(L10n.TabKey(tab)), FontSize = 10.8,
                    FontWeight = selected ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = fg, VerticalAlignment = VerticalAlignment.Center
                });
                if (isPinned)
                {
                    var pinDot = SvgIcons.Create(SvgIcon.PinFilled, _pal.Green, 8.8, 1.5, filled: true);
                    if (pinDot is FrameworkElement pfe) pfe.Margin = new Thickness(3, 0, 0, 0);
                    content.Children.Add(pinDot);
                }

                var btn = new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = selected ? _pal.AccentSoft : Brushes.Transparent,
                    Cursor = Cursors.Hand, Child = content
                };
                btn.MouseLeftButtonUp += (_, _) => SelectTab(tab);
                Grid.SetColumn(btn, i);
                g.Children.Add(btn);
            }
            return g;
        }

        public void RenderSnapshot()
        {
            var hw = _snapshot.Hardware;
            double elapsed = (DateTime.UtcNow - _snapshot.StartTime).TotalSeconds;
            string scope = AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch ? L10n.S(L10nKey.SinceAppShort) : L10n.S(L10nKey.SincePopupShort);
            _durationPill.Text = SpeedFormatter.Duration(elapsed);
            _durationPill.ToolTip = $"{SpeedFormatter.Duration(elapsed)} · {scope}";

            if (hw.HasOverheatAlert)
            {
                _alertBanner.Visibility = Visibility.Visible;
                _alertBannerText.Text = $"{L10n.S(L10nKey.OverheatWarning)}: {hw.AlertSummary}";
            }
            else _alertBanner.Visibility = Visibility.Collapsed;

            _rowsPanel.Children.Clear();
            _leftChart.Visibility = Visibility.Visible;
            _rightChart.Visibility = Visibility.Visible;

            switch (_selectedTab)
            {
                case MonitorTab.Network:
                    _leftTitle.Text = L10n.S(L10nKey.CurrentSpeed);
                    _leftValue.Text = $"↓ {SpeedFormatter.CompactRate(_snapshot.SystemDownBps)}";
                    _leftSub.Text = $"↑ {SpeedFormatter.CompactRate(_snapshot.SystemUpBps)}";
                    _leftChart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "↓ Down", Unit = " KB/s", Color = _pal.Cyan.Color, Values = _snapshot.NetDownHistory },
                        new ChartSeries { Label = "↑ Up", Unit = " KB/s", Color = _pal.Purple.Color, Values = _snapshot.NetUpHistory, FillArea = false });

                    _rightTitle.Text = L10n.S(L10nKey.TotalTraffic);
                    _rightValue.Text = SpeedFormatter.DataSize(_snapshot.SessionTotalDownBytes + _snapshot.SessionTotalUpBytes);
                    _rightSub.Text = $"↓ {SpeedFormatter.DataSize(_snapshot.SessionTotalDownBytes)} · ↑ {SpeedFormatter.DataSize(_snapshot.SessionTotalUpBytes)}";
                    _rightChart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "↑ Up", Unit = " KB/s", Color = _pal.Purple.Color, Values = _snapshot.NetUpHistory });

                    double maxNet = Math.Max(1.0, _snapshot.NetworkApps.FirstOrDefault()?.SessionTotalBytes ?? 1);
                    foreach (var app in _snapshot.NetworkApps.Take(35))
                        _rowsPanel.Children.Add(BuildAppRow(app.Target,
                            $"{L10n.S(L10nKey.TotalPrefix)}: {SpeedFormatter.DataSize(app.SessionTotalBytes)} (↓{SpeedFormatter.DataSize(app.SessionDownBytes)} ↑{SpeedFormatter.DataSize(app.SessionUpBytes)})",
                            $"↓ {SpeedFormatter.CompactRate(app.LiveDownBps)}", $"↑ {SpeedFormatter.CompactRate(app.LiveUpBps)}",
                            app.SessionTotalBytes / maxNet, _pal.Cyan));
                    SetEmptyAndFooter(_snapshot.NetworkApps.Count == 0, L10n.S(L10nKey.NoAppsYet), $"{L10n.S(L10nKey.Monitoring)} · {L10n.Format(L10nKey.AppsCount, _snapshot.NetworkApps.Count)}");
                    break;

                case MonitorTab.Cpu:
                    _leftTitle.Text = L10n.S(L10nKey.LiveCpu);
                    _leftValue.Text = $"{_snapshot.SystemCpuPercent:F1}%{(hw.CpuAvgClockMHz.HasValue ? $" · {SpeedFormatter.ClockMHz(hw.CpuAvgClockMHz.Value)}" : "")}";
                    _leftSub.Text = $"{hw.CpuName}";
                    _leftChart.SetSeries(_pal.IsDark, 100,
                        new ChartSeries { Label = "CPU", Unit = "%", Color = _pal.Orange.Color, Values = _snapshot.CpuHistory });

                    _rightTitle.Text = L10n.S(L10nKey.PeakCpu);
                    _rightValue.Text = hw.CpuPackageTempC.HasValue ? $"{hw.CpuPackageTempC:F0}°C{(hw.CpuPowerW.HasValue ? $" · {hw.CpuPowerW:F0}W" : "")}" : $"{_snapshot.PeakSystemCpuPercent:F1}%";
                    _rightSub.Text = $"{L10n.S(L10nKey.PeakPrefix)} {_snapshot.PeakSystemCpuPercent:F1}%{(hw.CpuBoostClockMHz.HasValue ? $" · Boost {SpeedFormatter.ClockMHz(hw.CpuBoostClockMHz.Value)}" : "")}";
                    _rightChart.SetSeries(_pal.IsDark, 105,
                        new ChartSeries { Label = "Temp", Unit = "°C", Color = _pal.Red.Color, Values = _snapshot.CpuTempHistory });

                    _rowsPanel.Children.Add(BuildKeepAwakeCard());

                    double maxCpu = Math.Max(1.0, _snapshot.CpuApps.FirstOrDefault()?.CurrentPercent ?? 1);
                    foreach (var app in _snapshot.CpuApps.Take(35))
                        _rowsPanel.Children.Add(BuildAppRow(app.Target,
                            $"{L10n.S(L10nKey.PeakPrefix)}: {app.PeakPercent:F1}% · {app.Target.Pids.Count} proc",
                            $"{app.CurrentPercent:F1}%", null, app.CurrentPercent / maxCpu, _pal.Orange));
                    SetEmptyAndFooter(false, L10n.S(L10nKey.NoAppsYet), $"{Environment.ProcessorCount} threads · {L10n.Format(L10nKey.AppsCount, _snapshot.CpuApps.Count)}");
                    break;

                case MonitorTab.GpuFps:
                    _leftTitle.Text = L10n.S(L10nKey.GpuLoadLabel);
                    _leftValue.Text = $"{hw.GpuLoadPercent:F0}%{(hw.GpuCoreTempC.HasValue ? $" · {hw.GpuCoreTempC:F0}°C" : "")}";
                    _leftSub.Text = $"VRAM {hw.GpuVramUsedMB / 1024.0:F1}/{hw.GpuVramTotalMB / 1024.0:F1} GB{(hw.GpuPowerW.HasValue ? $" · {hw.GpuPowerW:F0}W" : "")}";
                    _leftChart.SetSeries(_pal.IsDark, 100,
                        new ChartSeries { Label = "GPU", Unit = "%", Color = _pal.Purple.Color, Values = _snapshot.GpuLoadHistory },
                        new ChartSeries { Label = "Temp", Unit = "°C", Color = _pal.Red.Color, Values = _snapshot.GpuTempHistory, FillArea = false });

                    _rightTitle.Text = L10n.S(L10nKey.FpsLiveLabel);
                    _rightValue.Text = hw.Fps.IsActive ? $"{hw.Fps.CurrentFps:F0} FPS" : "Idle / 60+";
                    _rightSub.Text = hw.Fps.IsActive
                        ? $"1% Low {hw.Fps.OnePercentLowFps:F0} · {hw.Fps.FrametimeMs:F1} ms · {hw.Fps.ActiveAppName}"
                        : "Anti-cheat safe ETW DXGI Present";
                    _rightChart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "FPS", Unit = "", Color = _pal.Green.Color, Values = _snapshot.FpsHistory },
                        new ChartSeries { Label = "ms", Unit = "ms", Color = _pal.Orange.Color, Values = _snapshot.FrametimeHistory, FillArea = false });

                    // Detailed GPU sensor breakdown rows
                    AddInfoMetricRow("GPU Model", hw.GpuName, hw.GpuCoreClockMHz.HasValue ? SpeedFormatter.ClockMHz(hw.GpuCoreClockMHz.Value) : "--", _pal.Purple);
                    if (hw.GpuMemClockMHz.HasValue) AddInfoMetricRow("GPU Memory Clock", "VRAM Frequency", SpeedFormatter.ClockMHz(hw.GpuMemClockMHz.Value), _pal.Cyan);
                    if (hw.GpuHotspotTempC.HasValue) AddInfoMetricRow("GPU Hotspot Temp", "Junction / Hotspot", $"{hw.GpuHotspotTempC:F1}°C", _pal.Red);
                    if (hw.GpuVramTotalMB > 0) AddBarRow("VRAM Allocation", $"{hw.GpuVramUsedMB:F0} MB / {hw.GpuVramTotalMB:F0} MB", $"{hw.GpuVramUsedMB * 100.0 / hw.GpuVramTotalMB:F0}%", hw.GpuVramUsedMB / hw.GpuVramTotalMB, _pal.Purple);
                    if (hw.Fps.IsActive) AddInfoMetricRow("Active 3D / DXGI Process", $"1% Low: {hw.Fps.OnePercentLowFps:F0} FPS · Frametime {hw.Fps.FrametimeMs:F1} ms", $"{hw.Fps.CurrentFps:F0} FPS", _pal.Green);
                    SetEmptyAndFooter(false, "", hw.GpuName);
                    break;

                case MonitorTab.Ram:
                    double ramPct = _snapshot.SystemRamUsedBytes * 100.0 / Math.Max(1UL, _snapshot.SystemRamTotalBytes);
                    _leftTitle.Text = L10n.S(L10nKey.LiveRam);
                    _leftValue.Text = SpeedFormatter.DataSize(_snapshot.SystemRamUsedBytes);
                    _leftSub.Text = $"{ramPct:F0}% / {SpeedFormatter.DataSize(_snapshot.SystemRamTotalBytes)}";
                    _leftChart.SetSeries(_pal.IsDark, 100, new ChartSeries { Label = "RAM", Unit = "%", Color = _pal.Purple.Color, Values = _snapshot.RamHistory });

                    _rightTitle.Text = L10n.S(L10nKey.PeakRam);
                    _rightValue.Text = SpeedFormatter.DataSize(_snapshot.PeakSystemRamBytes);
                    _rightSub.Text = scope;
                    _rightChart.Visibility = Visibility.Collapsed;

                    double maxRam = Math.Max(1.0, _snapshot.RamApps.FirstOrDefault()?.CurrentBytes ?? 1);
                    foreach (var app in _snapshot.RamApps.Take(35))
                        _rowsPanel.Children.Add(BuildAppRow(app.Target,
                            $"{L10n.S(L10nKey.PeakPrefix)}: {SpeedFormatter.DataSize(app.PeakBytes)} · {app.Target.Pids.Count} proc",
                            SpeedFormatter.DataSize(app.CurrentBytes), null, app.CurrentBytes / maxRam, _pal.Purple));
                    SetEmptyAndFooter(_snapshot.RamApps.Count == 0, L10n.S(L10nKey.NoAppsYet), $"{ramPct:F0}% RAM · {L10n.Format(L10nKey.AppsCount, _snapshot.RamApps.Count)}");
                    break;

                case MonitorTab.Disk:
                    _leftTitle.Text = L10n.S(L10nKey.DiskReadWrite);
                    _leftValue.Text = $"R {hw.TotalDiskReadMBps:F1} MB/s";
                    _leftSub.Text = $"W {hw.TotalDiskWriteMBps:F1} MB/s · Active {hw.DiskActivePercent:F0}%";
                    _leftChart.SetSeries(_pal.IsDark, null,
                        new ChartSeries { Label = "Read", Unit = " MB/s", Color = _pal.Green.Color, Values = _snapshot.DiskReadHistory },
                        new ChartSeries { Label = "Write", Unit = " MB/s", Color = _pal.Cyan.Color, Values = _snapshot.DiskWriteHistory, FillArea = false });

                    var primaryDrive = hw.Drives.FirstOrDefault();
                    _rightTitle.Text = L10n.S(L10nKey.SmartHealth);
                    _rightValue.Text = primaryDrive?.SmartLifePercent.HasValue == true ? $"{primaryDrive.SmartLifePercent:F0}% OK" : $"{hw.Partitions.Count} drives";
                    _rightSub.Text = primaryDrive != null
                        ? $"{(primaryDrive.TempC.HasValue ? $"{primaryDrive.TempC:F0}°C · " : "")}{primaryDrive.Name}"
                        : L10n.S(L10nKey.DiskPartitions);
                    _rightChart.SetSeries(_pal.IsDark, null, new ChartSeries { Label = "Write", Unit = " MB/s", Color = _pal.Cyan.Color, Values = _snapshot.DiskWriteHistory });

                    foreach (var dr in hw.Drives)
                    {
                        string sub = $"R {dr.ReadMBps:F1} · W {dr.WriteMBps:F1} MB/s" +
                            (dr.TempC.HasValue ? $" · {dr.TempC:F0}°C" : "") +
                            (dr.TotalWrittenGB.HasValue ? $" · TBW {dr.TotalWrittenGB / 1024.0:F1} TB" : "");
                        string val = dr.SmartLifePercent.HasValue ? $"SMART {dr.SmartLifePercent:F0}%" : $"{dr.ActivePercent:F0}%";
                        AddBarRow(dr.Name, sub, val, (dr.SmartLifePercent ?? 100) / 100.0, _pal.Teal);
                    }
                    foreach (var pt in hw.Partitions)
                    {
                        AddBarRow($"{pt.Root}  ({pt.VolumeLabel})",
                            $"{SpeedFormatter.DataSize(pt.UsedBytes)} / {SpeedFormatter.DataSize(pt.TotalBytes)}",
                            $"{pt.UsedPercent:F0}%", pt.UsedPercent / 100.0, pt.UsedPercent > 88 ? _pal.Red : _pal.Accent);
                    }
                    SetEmptyAndFooter(hw.Drives.Count == 0 && hw.Partitions.Count == 0, L10n.S(L10nKey.NoAppsYet), $"{hw.Drives.Count} SSD/HDD · {hw.Partitions.Count} partitions");
                    break;

                case MonitorTab.ThermalFan:
                    _leftTitle.Text = L10n.S(L10nKey.ThermalZones);
                    _leftValue.Text = hw.CpuPackageTempC.HasValue ? $"CPU {hw.CpuPackageTempC:F0}°C" : "-- °C";
                    _leftSub.Text = hw.GpuCoreTempC.HasValue ? $"GPU {hw.GpuCoreTempC:F0}°C{(hw.GpuHotspotTempC.HasValue ? $" · Hotspot {hw.GpuHotspotTempC:F0}°C" : "")}" : $"{hw.Thermals.Count} cảm biến nhiệt";
                    _leftChart.SetSeries(_pal.IsDark, 105,
                        new ChartSeries { Label = "CPU", Unit = "°C", Color = _pal.Orange.Color, Values = _snapshot.CpuTempHistory },
                        new ChartSeries { Label = "GPU", Unit = "°C", Color = _pal.Red.Color, Values = _snapshot.GpuTempHistory, FillArea = false });

                    _rightTitle.Text = L10n.S(L10nKey.FanSpeeds);
                    _rightValue.Text = hw.PrimaryFanRpm.HasValue ? $"{hw.PrimaryFanRpm:F0} RPM" : $"{hw.Fans.Count} fans";
                    _rightSub.Text = hw.Fans.Count > 0 ? string.Join(" · ", hw.Fans.Take(2).Select(f => $"{f.Name}: {f.Rpm:F0}")) : "No PWM fan telemetry";
                    _rightChart.Visibility = Visibility.Collapsed;

                    foreach (var ctrl in BuildFanControlCards())
                        _rowsPanel.Children.Add(ctrl);

                    foreach (var f in hw.Fans)
                    {
                        AddBarRow($"{f.Name} ({f.Source})",
                            f.DutyPercent.HasValue ? $"PWM {f.DutyPercent:F0}%" : "Tốc độ quạt thời gian thực",
                            $"{f.Rpm:F0} RPM", Math.Clamp(f.Rpm / 3500.0, 0.08, 1.0), _pal.Cyan, SvgIcon.Fan);
                    }
                    foreach (var t in hw.Thermals.Take(16))
                    {
                        var col = t.TempC >= AppSettings.Shared.Data.CpuGpuAlertTempC ? _pal.Red
                                : t.TempC >= 70 ? _pal.Orange : _pal.Green;
                        AddBarRow($"{t.Zone} · {t.Name}", $"Peak: {t.MaxTempC:F1}°C", $"{t.TempC:F1}°C", Math.Clamp(t.TempC / 100.0, 0.1, 1.0), col, SvgIcon.Thermometer);
                    }
                    SetEmptyAndFooter(false, L10n.S(L10nKey.NoAppsYet), $"{hw.Thermals.Count} thermal · {hw.Fans.Count} fans · PWM {(FanControlEngine.Shared.ControlledPwmChannels > 0 ? $"{FanControlEngine.Shared.ControlledPwmChannels} ch" : "Cooling Policy")}");
                    break;

                case MonitorTab.Battery:
                    var bat = _snapshot.Battery;
                    _leftTitle.Text = L10n.S(L10nKey.BatteryChart);
                    _leftValue.Text = bat.HasBattery ? $"{bat.Percent}%" : "AC 100%";
                    _leftSub.Text = !bat.HasBattery ? L10n.S(L10nKey.AcPowerDesktop)
                        : bat.IsFullyCharged ? L10n.S(L10nKey.PluggedInFull)
                        : bat.IsCharging ? L10n.S(L10nKey.PluggedInCharging) : L10n.S(L10nKey.OnBattery);
                    _leftChart.SetSeries(_pal.IsDark, 100, new ChartSeries { Label = "Pin", Unit = "%", Color = _pal.Green.Color, Values = _snapshot.BatteryPercentHistory });

                    _rightTitle.Text = L10n.S(L10nKey.ChargingPowerChart);
                    _rightValue.Text = bat.HasBattery ? $"{(bat.PowerWatts >= 0 ? "+" : "-")}{Math.Abs(bat.PowerWatts):F1} W" : "AC";
                    string va = bat.BatteryVoltageV > 1 ? $"{bat.BatteryVoltageV:F1}V · {Math.Abs(bat.BatteryAmps):F2}A" : "";
                    string eta = bat.IsCharging && bat.MinutesToFull.HasValue ? $"{L10n.S(L10nKey.EstChargeTime)} {SpeedFormatter.EtaMinutes(bat.MinutesToFull.Value, AppSettings.Shared.Language)}"
                        : !bat.IsPluggedIn && bat.MinutesRemaining.HasValue ? $"{L10n.S(L10nKey.EstUsageTime)} {SpeedFormatter.EtaMinutes(bat.MinutesRemaining.Value, AppSettings.Shared.Language)}" : "";
                    _rightSub.Text = string.Join(" · ", new[] { va, eta }.Where(x => !string.IsNullOrEmpty(x)));
                    _rightChart.SetSeries(_pal.IsDark, null, new ChartSeries { Label = "W", Unit = "W", Color = bat.IsCharging ? _pal.Green.Color : _pal.Orange.Color, Values = _snapshot.BatteryWattsHistory });

                    // Quick Windows Power Plan Switcher Bar
                    _rowsPanel.Children.Add(BuildPowerPlanRow(_snapshot.ActivePowerPlan));

                    double maxEn = Math.Max(1.0, _snapshot.EnergyApps.FirstOrDefault()?.EnergyImpact ?? 1);
                    foreach (var app in _snapshot.EnergyApps.Take(25))
                        _rowsPanel.Children.Add(BuildAppRow(app.Target, $"{L10n.S(L10nKey.EnergyImpact)} · CPU {app.CpuPercent:F1}%", $"{app.EnergyImpact:F1}", null, app.EnergyImpact / maxEn, _pal.Green));
                    SetEmptyAndFooter(false, "", bat.HealthPercent.HasValue ? $"{L10n.S(L10nKey.BatteryHealth)}: {bat.HealthPercent}%{(bat.CycleCount.HasValue ? $" · {bat.CycleCount} {L10n.S(L10nKey.BatteryCycles)}" : "")}" : L10n.S(L10nKey.PowerPlanLabel));
                    break;

                case MonitorTab.Connections:
                    _leftChart.Visibility = Visibility.Collapsed;
                    _rightChart.Visibility = Visibility.Collapsed;
                    _leftTitle.Text = L10n.S(L10nKey.ConnectionsTitle);
                    _leftValue.Text = $"{_snapshot.Connections.Count}";
                    _leftSub.Text = $"ESTABLISHED: {_snapshot.Connections.Count(c => c.State == "ESTABLISHED")} · LISTEN: {_snapshot.Connections.Count(c => c.State == "LISTEN")}";
                    _rightTitle.Text = "Socket Inspector";
                    _rightValue.Text = "TCP / IPv4";
                    _rightSub.Text = "Copy IP · Kill TCP Connection";

                    foreach (var conn in _snapshot.Connections.Take(50))
                        _rowsPanel.Children.Add(BuildConnectionRow(conn));
                    SetEmptyAndFooter(_snapshot.Connections.Count == 0, L10n.S(L10nKey.NoConnections), $"{_snapshot.Connections.Count} active sockets");
                    break;

                case MonitorTab.Blocked:
                    var blocked = PreviewBlockedOverride ?? AppNetworkBlocker.Shared.GetBlockedRecords();
                    _leftChart.Visibility = Visibility.Collapsed;
                    _rightChart.Visibility = Visibility.Collapsed;
                    _leftTitle.Text = L10n.S(L10nKey.TabBlocked);
                    _leftValue.Text = $"{blocked.Count}";
                    _leftSub.Text = L10n.S(L10nKey.BlockedFirewallBadge);
                    _rightTitle.Text = "Windows Firewall (WFP)";
                    _rightValue.Text = blocked.Count > 0 ? "Active" : "Idle";
                    _rightSub.Text = "Silent Admin Mode (0 extra UAC)";

                    foreach (var rec in blocked) _rowsPanel.Children.Add(BuildBlockedRow(rec));
                    SetEmptyAndFooter(blocked.Count == 0, L10n.S(L10nKey.NoBlockedApps), L10n.Format(L10nKey.BlockedCount, blocked.Count));
                    break;
            }
        }

        private void SetEmptyAndFooter(bool empty, string emptyText, string footerLeft)
        {
            _emptyLabel.Text = emptyText;
            _emptyLabel.Visibility = empty ? Visibility.Visible : Visibility.Collapsed;
            _footerLeft.Text = footerLeft;
        }

        private void AddInfoMetricRow(string title, string sub, string value, SolidColorBrush accent)
        {
            var g = new Grid { Height = 42, Margin = new Thickness(6, 0, 8, 0) };
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            left.Children.Add(new TextBlock { Text = title, FontSize = 11.8, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            left.Children.Add(new TextBlock { Text = sub, FontSize = 10.0, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });
            g.Children.Add(left);
            g.Children.Add(new TextBlock { Text = value, FontSize = 12.2, FontWeight = FontWeights.Bold, Foreground = accent, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center });
            _rowsPanel.Children.Add(new Border { CornerRadius = new CornerRadius(9), Background = _pal.CardBg, Margin = new Thickness(2, 2, 2, 2), Child = g });
        }

        private void AddBarRow(string title, string sub, string value, double frac, SolidColorBrush accent, SvgIcon? icon = null)
        {
            var outer = new Grid { Margin = new Thickness(8, 5, 8, 5) };
            if (icon.HasValue)
            {
                outer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(32) });
                outer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                var badge = UiFactory.TintedSvgBadge(icon.Value, accent, boxSize: 24, iconSize: 13);
                badge.HorizontalAlignment = HorizontalAlignment.Left;
                Grid.SetColumn(badge, 0);
                outer.Children.Add(badge);
            }

            var stack = new StackPanel();
            var top = new Grid();
            top.Children.Add(new TextBlock { Text = title, FontSize = 11.6, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new Thickness(0, 0, 74, 0) });
            top.Children.Add(new TextBlock { Text = value, FontSize = 11.6, FontWeight = FontWeights.Bold, Foreground = accent, HorizontalAlignment = HorizontalAlignment.Right });
            stack.Children.Add(top);
            stack.Children.Add(new TextBlock { Text = sub, FontSize = 10.0, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });

            var track = new Border { Height = 3.5, CornerRadius = new CornerRadius(2), Background = _pal.DividerBrush, Margin = new Thickness(0, 4, 0, 0) };
            track.Child = new Border { Height = 3.5, CornerRadius = new CornerRadius(2), Background = accent, HorizontalAlignment = HorizontalAlignment.Left, Width = Math.Max(6, Math.Clamp(frac, 0.02, 1.0) * (icon.HasValue ? 378 : 410)) };
            stack.Children.Add(track);
            if (icon.HasValue) Grid.SetColumn(stack, 1);
            outer.Children.Add(stack);

            _rowsPanel.Children.Add(new Border { CornerRadius = new CornerRadius(9), Background = _pal.CardBg, Margin = new Thickness(2, 2, 2, 2), Child = outer });
        }

        private Border BuildKeepAwakeCard()
        {
            var mgr = KeepAwakeManager.Shared;
            bool isOn = mgr.IsActive;
            var activePreset = mgr.Preset;
            var lang = AppSettings.Shared.Language;

            var outer = new StackPanel { Orientation = Orientation.Vertical };
            var topGrid = new Grid();
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var sunCol = isOn ? _pal.Orange.Color : _pal.TextSecondary.Color;
            var iconBadge = new Border
            {
                Width = 22, Height = 22, CornerRadius = new CornerRadius(6),
                Background = ThemePalette.B(isOn ? (byte)36 : (byte)18, sunCol.R, sunCol.G, sunCol.B),
                Margin = new Thickness(0, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center,
                Child = SvgIcons.Create(SvgIcon.AppSun, isOn ? _pal.Orange : _pal.TextSecondary, size: 12.5, strokeThickness: 1.9)
            };
            Grid.SetColumn(iconBadge, 0);
            topGrid.Children.Add(iconBadge);

            var titleStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleStack.Children.Add(new TextBlock
            {
                Text = L10n.S(L10nKey.KeepScreenAwake),
                FontSize = 11.8, FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center
            });
            titleStack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(6), Padding = new Thickness(6, 1.5, 6, 1.5),
                Margin = new Thickness(7, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center,
                Background = isOn ? ThemePalette.B(34, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : _pal.HoverBg,
                Child = new TextBlock
                {
                    Text = mgr.StatusBadge(lang),
                    FontSize = 9.8, FontWeight = FontWeights.SemiBold,
                    Foreground = isOn ? _pal.Orange : _pal.TextTertiary
                }
            });
            Grid.SetColumn(titleStack, 1);
            topGrid.Children.Add(titleStack);

            var sw = UiFactory.ToggleSwitch(isOn, _pal, on => { mgr.SetEnabled(on); RenderSnapshot(); });
            sw.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(sw, 2);
            topGrid.Children.Add(sw);
            outer.Children.Add(topGrid);

            var presets = Enum.GetValues<KeepAwakePreset>();
            var presetGrid = new Grid { Margin = new Thickness(0, 7, 0, 0) };
            for (int i = 0; i < presets.Length; i++)
                presetGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int i = 0; i < presets.Length; i++)
            {
                var p = presets[i];
                bool sel = p == activePreset;
                var chip = new Border
                {
                    CornerRadius = new CornerRadius(7), Padding = new Thickness(0, 4, 0, 4),
                    Margin = new Thickness(i == 0 ? 0 : 4, 0, 0, 0), Cursor = Cursors.Hand,
                    Background = sel
                        ? (isOn ? ThemePalette.B(42, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : _pal.AccentSoft)
                        : _pal.HoverBg,
                    BorderBrush = sel && isOn ? ThemePalette.B(90, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : Brushes.Transparent,
                    BorderThickness = new Thickness(1),
                    Child = new TextBlock
                    {
                        Text = p.ShortLabel(lang),
                        FontSize = p == KeepAwakePreset.Indefinite ? 12.5 : 10.5,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? (isOn ? _pal.Orange : _pal.Accent) : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
                    }
                };
                chip.MouseLeftButtonUp += (_, e) => { e.Handled = true; mgr.SelectPresetAndActivate(p); RenderSnapshot(); };
                Grid.SetColumn(chip, i);
                presetGrid.Children.Add(chip);
            }
            outer.Children.Add(presetGrid);

            return new Border
            {
                CornerRadius = new CornerRadius(11), Background = _pal.CardBg,
                BorderBrush = isOn ? ThemePalette.B(68, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : _pal.DividerBrush,
                BorderThickness = new Thickness(1), Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(2, 0, 2, 6), Child = outer
            };
        }

        private List<UIElement> BuildFanControlCards()
        {
            var items = new List<UIElement>();
            var d = AppSettings.Shared.Data;

            var presetGrid = new Grid();
            for (int i = 0; i < FanPresetSpec.BuiltIn.Length; i++)
                presetGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int i = 0; i < FanPresetSpec.BuiltIn.Length; i++)
            {
                var spec = FanPresetSpec.BuiltIn[i];
                bool sel = d.FanPreset == spec.Preset;
                var chip = new Border
                {
                    CornerRadius = new CornerRadius(8), Padding = new Thickness(2, 6, 2, 6),
                    Margin = new Thickness(i == 0 ? 0 : 4, 0, 0, 0), Cursor = Cursors.Hand,
                    Background = sel ? _pal.AccentSoft : _pal.HoverBg,
                    BorderBrush = sel ? ThemePalette.B(95, _pal.Accent.Color.R, _pal.Accent.Color.G, _pal.Accent.Color.B) : Brushes.Transparent,
                    BorderThickness = new Thickness(1),
                    Child = new TextBlock
                    {
                        Text = L10n.S(spec.NameKey), FontSize = 10.2,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? _pal.Accent : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis
                    }
                };
                chip.MouseLeftButtonUp += (_, e) => { e.Handled = true; FanControlEngine.Shared.ApplyPreset(spec.Preset); RenderSnapshot(); };
                Grid.SetColumn(chip, i);
                presetGrid.Children.Add(chip);
            }

            var modeStack = new StackPanel { Orientation = Orientation.Vertical };
            modeStack.Children.Add(presetGrid);

            var modeSeg = new Grid { Margin = new Thickness(0, 7, 0, 0) };
            var modes = new (FanControlMode Mode, L10nKey Key)[]
            {
                (FanControlMode.SystemAuto, L10nKey.FanModeSystem),
                (FanControlMode.Manual, L10nKey.FanModeManual),
                (FanControlMode.AutoTemp, L10nKey.FanModeAutoTemp)
            };
            for (int i = 0; i < modes.Length; i++)
                modeSeg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int i = 0; i < modes.Length; i++)
            {
                var m = modes[i];
                bool sel = d.FanMode == m.Mode;
                var segBtn = new Border
                {
                    CornerRadius = new CornerRadius(7), Padding = new Thickness(4, 4.5, 4, 4.5),
                    Margin = new Thickness(i == 0 ? 0 : 3, 0, 0, 0), Cursor = Cursors.Hand,
                    Background = sel ? _pal.AccentSoft : Brushes.Transparent,
                    Child = new TextBlock
                    {
                        Text = L10n.S(m.Key), FontSize = 10.8,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? _pal.Accent : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center
                    }
                };
                segBtn.MouseLeftButtonUp += (_, e) => { e.Handled = true; FanControlEngine.Shared.SetMode(m.Mode); RenderSnapshot(); };
                Grid.SetColumn(segBtn, i);
                modeSeg.Children.Add(segBtn);
            }
            modeStack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(9), Background = _pal.HoverBg,
                Padding = new Thickness(3), Margin = new Thickness(0, 6, 0, 0), Child = modeSeg
            });

            if (d.FanMode == FanControlMode.Manual)
            {
                int pct = Math.Clamp(d.FanManualPercent, 0, 100);
                var hdr = new Grid { Margin = new Thickness(2, 8, 2, 4) };
                hdr.Children.Add(new TextBlock { Text = L10n.S(L10nKey.FanManualSpeedLabel), FontSize = 11, Foreground = _pal.TextSecondary });
                hdr.Children.Add(new TextBlock { Text = $"{pct}%", FontSize = 11.8, FontWeight = FontWeights.Bold, Foreground = _pal.Cyan, HorizontalAlignment = HorizontalAlignment.Right });
                modeStack.Children.Add(hdr);

                var sliderRow = new Grid();
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var minusBtn = BuildFanMiniBtn("−", () => { FanControlEngine.Shared.SetManualPercent(pct - 5); RenderSnapshot(); });
                var plusBtn = BuildFanMiniBtn("+", () => { FanControlEngine.Shared.SetManualPercent(pct + 5); RenderSnapshot(); });
                var trackHost = new Grid { Height = 20, Margin = new Thickness(8, 0, 8, 0), Cursor = Cursors.Hand, Background = Brushes.Transparent };
                trackHost.Children.Add(new Border { Height = 6, CornerRadius = new CornerRadius(3), Background = _pal.DividerBrush, VerticalAlignment = VerticalAlignment.Center });
                trackHost.Children.Add(new Border { Height = 6, CornerRadius = new CornerRadius(3), Background = _pal.Cyan, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center, Width = Math.Max(6, 3.1 * pct) });
                trackHost.MouseLeftButtonDown += (_, e) =>
                {
                    double w = Math.Max(1, trackHost.ActualWidth);
                    int next = (int)Math.Round(Math.Clamp(e.GetPosition(trackHost).X / w, 0, 1) * 20) * 5;
                    FanControlEngine.Shared.SetManualPercent(next);
                    RenderSnapshot();
                };
                Grid.SetColumn(minusBtn, 0); Grid.SetColumn(trackHost, 1); Grid.SetColumn(plusBtn, 2);
                sliderRow.Children.Add(minusBtn); sliderRow.Children.Add(trackHost); sliderRow.Children.Add(plusBtn);
                modeStack.Children.Add(sliderRow);
            }
            else if (d.FanMode == FanControlMode.AutoTemp)
            {
                modeStack.Children.Add(BuildFanCurveRow(
                    L10n.S(L10nKey.FanCurveStartLabel), $"{d.FanCurveMinTempC}°C ({d.FanCurveMinPercent}%)",
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC - 2, d.FanCurveMaxTempC, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); },
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC + 2, d.FanCurveMaxTempC, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); }));
                modeStack.Children.Add(BuildFanCurveRow(
                    L10n.S(L10nKey.FanCurveMaxLabel), $"{d.FanCurveMaxTempC}°C ({d.FanCurveMaxPercent}%)",
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC, d.FanCurveMaxTempC - 2, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); },
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC, d.FanCurveMaxTempC + 2, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); }));
            }

            items.Add(new Border
            {
                CornerRadius = new CornerRadius(11), Background = _pal.CardBg,
                BorderBrush = _pal.DividerBrush, BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 8, 9, 8), Margin = new Thickness(2, 0, 2, 7),
                Child = modeStack
            });
            return items;
        }

        private Border BuildFanMiniBtn(string label, Action onClick)
        {
            var b = new Border
            {
                Width = 24, Height = 21, CornerRadius = new CornerRadius(6),
                Background = _pal.HoverBg, Cursor = Cursors.Hand,
                Child = new TextBlock { Text = label, FontSize = 12, FontWeight = FontWeights.Bold, Foreground = _pal.TextPrimary, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }
            };
            b.MouseEnter += (_, _) => b.Background = _pal.AccentSoft;
            b.MouseLeave += (_, _) => b.Background = _pal.HoverBg;
            b.MouseLeftButtonUp += (_, e) => { e.Handled = true; onClick(); };
            return b;
        }

        private Grid BuildFanCurveRow(string title, string valueText, Action onMinus, Action onPlus)
        {
            var g = new Grid { Margin = new Thickness(2, 6, 2, 0) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            g.Children.Add(new TextBlock { Text = title, FontSize = 11, Foreground = _pal.TextSecondary, VerticalAlignment = VerticalAlignment.Center });
            var right = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            right.Children.Add(BuildFanMiniBtn("−", onMinus));
            right.Children.Add(new TextBlock { Text = valueText, FontSize = 11, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, Width = 78, TextAlignment = TextAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
            right.Children.Add(BuildFanMiniBtn("+", onPlus));
            Grid.SetColumn(right, 1);
            g.Children.Add(right);
            return g;
        }

        private Border BuildPowerPlanRow(PowerPlanKind active)
        {
            var g = new Grid { Margin = new Thickness(8, 6, 8, 6) };
            var lblRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var bolt = SvgIcons.Create(SvgIcon.Bolt, _pal.Green, 13, 2.0);
            if (bolt is FrameworkElement bfe) bfe.Margin = new Thickness(0, 0, 5, 0);
            lblRow.Children.Add(bolt);
            lblRow.Children.Add(new TextBlock { Text = L10n.S(L10nKey.PowerPlanLabel), FontSize = 11.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            g.Children.Add(lblRow);

            var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            foreach (var (kind, key) in new[] { (PowerPlanKind.PowerSaver, L10nKey.PlanSaver), (PowerPlanKind.Balanced, L10nKey.PlanBalanced), (PowerPlanKind.HighPerformance, L10nKey.PlanHighPerf) })
            {
                var p = UiFactory.PillButton(L10n.S(key), kind == active ? _pal.Green : _pal.TextSecondary, () => SetPowerPlanRequested?.Invoke(kind), filled: kind == active, fontSize: 10, pad: new Thickness(7, 3, 7, 3));
                p.Margin = new Thickness(4, 0, 0, 0);
                btns.Children.Add(p);
            }
            g.Children.Add(btns);
            return new Border { CornerRadius = new CornerRadius(9), Background = _pal.CardBg, Margin = new Thickness(2, 2, 2, 5), Child = g };
        }

        private Border BuildConnectionRow(ActiveConnectionEntry conn)
        {
            var g = new Grid { Height = 44, Margin = new Thickness(6, 0, 6, 0) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 6, 0) };
            left.Children.Add(new TextBlock { Text = $"{conn.AppName} (PID {conn.Pid}) · {conn.State}", FontSize = 11.4, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, TextTrimming = TextTrimming.CharacterEllipsis });
            left.Children.Add(new TextBlock { Text = $"{conn.Protocol}  {conn.LocalEndpoint} → {conn.RemoteIp}:{conn.RemotePort}", FontSize = 9.8, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });
            Grid.SetColumn(left, 0);
            g.Children.Add(left);

            var acts = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            acts.Children.Add(UiFactory.PillButton(L10n.S(L10nKey.CopyIpBtn), _pal.Accent, () => { try { Clipboard.SetText($"{conn.RemoteIp}:{conn.RemotePort}"); } catch { } }, fontSize: 9.8, pad: new Thickness(6, 2, 6, 2)));
            if (conn.CanKillTcp)
            {
                var kill = UiFactory.PillButton(L10n.S(L10nKey.KillConnBtn), _pal.Red, () => KillConnectionRequested?.Invoke(conn), fontSize: 9.8, pad: new Thickness(6, 2, 6, 2));
                kill.Margin = new Thickness(4, 0, 0, 0);
                acts.Children.Add(kill);
            }
            Grid.SetColumn(acts, 1);
            g.Children.Add(acts);

            var row = new Border { CornerRadius = new CornerRadius(8), Background = Brushes.Transparent, Child = g };
            row.MouseEnter += (_, _) => row.Background = _pal.HoverBg;
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
            return row;
        }

        private Border BuildAppRow(AppTarget target, string subtitle, string primaryTop, string? primaryBottom, double frac, SolidColorBrush accent)
        {
            var grid = new Grid { Height = 46 };
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(86) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(54) });

            var iconSrc = AppIconCache.GetIcon(target.ExePath);
            if (iconSrc != null)
            {
                var img = new Image { Source = iconSrc, Width = 21, Height = 21, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(img, 0); grid.Children.Add(img);
            }
            else
            {
                var fb = UiFactory.AppFallbackBadge(target.DisplayName, _pal);
                Grid.SetColumn(fb, 0); grid.Children.Add(fb);
            }

            var info = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(2, 0, 4, 0) };
            info.Children.Add(new TextBlock { Text = target.DisplayName, FontSize = 12.0, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, TextTrimming = TextTrimming.CharacterEllipsis });
            info.Children.Add(new TextBlock { Text = subtitle, FontSize = 10.0, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });
            var barTrack = new Border { Height = 2.5, CornerRadius = new CornerRadius(1.2), Background = _pal.DividerBrush, Margin = new Thickness(0, 3, 0, 0) };
            barTrack.Child = new Border { Height = 2.5, CornerRadius = new CornerRadius(1.2), Background = accent, HorizontalAlignment = HorizontalAlignment.Left, Width = Math.Max(4, Math.Clamp(frac, 0.02, 1.0) * 210) };
            info.Children.Add(barTrack);
            Grid.SetColumn(info, 1); grid.Children.Add(info);

            var metric = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 0, 4, 0) };
            metric.Children.Add(new TextBlock { Text = primaryTop, FontSize = 11.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, HorizontalAlignment = HorizontalAlignment.Right });
            if (primaryBottom != null) metric.Children.Add(new TextBlock { Text = primaryBottom, FontSize = 10.0, Foreground = _pal.TextSecondary, HorizontalAlignment = HorizontalAlignment.Right });
            Grid.SetColumn(metric, 2); grid.Children.Add(metric);

            var act = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            if (target.IsProtectedSystem)
            {
                var sh = new Border { Width = 23, Height = 23, ToolTip = L10n.S(L10nKey.ProtectedAppTooltip), Child = SvgIcons.Create(SvgIcon.Shield, _pal.TextTertiary, 12.5, 1.9) };
                act.Children.Add(sh);
            }
            else
            {
                if (target.CanBlock)
                    act.Children.Add(UiFactory.SvgIconButton(SvgIcon.Block, L10n.S(L10nKey.BlockAppTooltip), _pal, () => BlockAppRequested?.Invoke(target), activeFg: AppNetworkBlocker.Shared.IsBlocked(target.Key) ? _pal.Orange : _pal.TextTertiary, hoverFg: _pal.Orange, size: 23, iconSize: 12.0));
                if (target.CanClose)
                    act.Children.Add(UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseAppTooltip), _pal, () => QuickCloseAppRequested?.Invoke(target), activeFg: _pal.TextTertiary, hoverFg: _pal.Red, size: 23, iconSize: 11.5));
            }
            Grid.SetColumn(act, 3); grid.Children.Add(act);

            var row = new Border { CornerRadius = new CornerRadius(9), Padding = new Thickness(2, 0, 4, 0), Background = Brushes.Transparent, Child = grid };
            row.MouseEnter += (_, _) => row.Background = _pal.HoverBg;
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
            return row;
        }

        private Border BuildBlockedRow(BlockedAppRecord rec)
        {
            var g = new Grid { Height = 46 };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var iconSrc = AppIconCache.GetIcon(rec.ExePath);
            if (iconSrc != null) { var img = new Image { Source = iconSrc, Width = 21, Height = 21 }; Grid.SetColumn(img, 0); g.Children.Add(img); }
            else { var fb = UiFactory.TintedSvgBadge(SvgIcon.Block, _pal.Orange, boxSize: 22, iconSize: 12); Grid.SetColumn(fb, 0); g.Children.Add(fb); }
            var txt = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(2, 0, 8, 0) };
            txt.Children.Add(new TextBlock { Text = rec.DisplayName, FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            txt.Children.Add(new TextBlock { Text = L10n.S(L10nKey.BlockedFirewallBadge), FontSize = 10, Foreground = _pal.Orange });
            Grid.SetColumn(txt, 1); g.Children.Add(txt);
            var btn = UiFactory.PillButton(L10n.S(L10nKey.UnblockButton), _pal.Green, () => UnblockAppRequested?.Invoke(rec.Key));
            btn.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(btn, 2); g.Children.Add(btn);

            var row = new Border { CornerRadius = new CornerRadius(9), Padding = new Thickness(4, 0, 8, 0), Background = Brushes.Transparent, Child = g };
            row.MouseEnter += (_, _) => row.Background = _pal.HoverBg;
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
            return row;
        }
    }

    // MARK: - Upgraded Desktop Widget

    public sealed class DesktopWidgetWindow : Window
    {
        private readonly Border _card, _closeHost;
        private readonly UIElement _fanIcon;
        private readonly StackPanel _fanRow;
        private readonly TextBlock _title, _downText, _upText, _cpuText, _gpuText, _ramText, _fanText, _batText;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public event Action? OpenMonitorRequested;
        public event Action? CloseWidgetRequested;

        public DesktopWidgetWindow()
        {
            Title = "Win11Netspeed Full Widget";
            Width = 282;
            Height = 156;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ResizeMode = ResizeMode.NoResize;
            Topmost = AppSettings.Shared.Data.PinDesktopWidgetOnTop;

            var grid = new Grid { Margin = new Thickness(12, 10, 12, 10) };
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            var header = new Grid();
            _title = new TextBlock { Text = "Win11Netspeed Full", FontSize = 11.2, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            _closeHost = new Border { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            header.Children.Add(_title); header.Children.Add(_closeHost);
            Grid.SetRow(header, 0); grid.Children.Add(header);

            var net = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            _downText = new TextBlock { Text = "↓ 0 KB/s", FontSize = 18, FontWeight = FontWeights.Bold };
            _upText = new TextBlock { Text = "↑ 0 KB/s", FontSize = 11.5 };
            net.Children.Add(_downText); net.Children.Add(_upText);
            Grid.SetRow(net, 1); grid.Children.Add(net);

            var row1 = new Grid { Margin = new Thickness(0, 2, 0, 2) };
            _cpuText = new TextBlock { Text = "CPU 0%", FontSize = 10.6, FontWeight = FontWeights.SemiBold };
            _gpuText = new TextBlock { Text = "GPU 0%", FontSize = 10.6, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Right };
            row1.Children.Add(_cpuText); row1.Children.Add(_gpuText);
            Grid.SetRow(row1, 2); grid.Children.Add(row1);

            var row2 = new Grid();
            var ramFan = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _ramText = new TextBlock { Text = "RAM 0%", FontSize = 10.6, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _fanIcon = SvgIcons.Create(SvgIcon.Fan, Brushes.DeepSkyBlue, 10.5, 2.0);
            if (_fanIcon is FrameworkElement ffe) ffe.Margin = new Thickness(5, 0, 2, 0);
            _fanText = new TextBlock { FontSize = 10.6, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
            _fanRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Collapsed };
            _fanRow.Children.Add(new TextBlock { Text = " ·", FontSize = 10.6, Foreground = ThemePalette.B(140, 148, 163, 184), VerticalAlignment = VerticalAlignment.Center });
            _fanRow.Children.Add(_fanIcon);
            _fanRow.Children.Add(_fanText);
            ramFan.Children.Add(_ramText);
            ramFan.Children.Add(_fanRow);

            _batText = new TextBlock { Text = "AC", FontSize = 10.6, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            row2.Children.Add(ramFan); row2.Children.Add(_batText);
            Grid.SetRow(row2, 3); grid.Children.Add(row2);

            _card = new Border
            {
                Margin = new Thickness(6), CornerRadius = new CornerRadius(15), BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 3, Opacity = 0.34, Color = Colors.Black },
                Child = grid
            };
            Content = _card;

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ClickCount == 2) { OpenMonitorRequested?.Invoke(); return; }
                if (e.ButtonState == MouseButtonState.Pressed) { DragMove(); AppSettings.Shared.Data.WidgetX = Left; AppSettings.Shared.Data.WidgetY = Top; AppSettings.Shared.Save(); }
            };
            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: true);
            RestorePosition();
            ApplyTheme();
        }

        public void RestorePosition()
        {
            var wa = SystemParameters.WorkArea;
            Left = AppSettings.Shared.Data.WidgetX ?? (wa.Right - Width - 20);
            Top = AppSettings.Shared.Data.WidgetY ?? (wa.Top + 24);
        }

        public void ApplyTheme()
        {
            _pal = ThemePalette.Resolve(AppSettings.Shared.Data.Theme);
            Topmost = AppSettings.Shared.Data.PinDesktopWidgetOnTop;
            _card.Background = _pal.WindowBg; _card.BorderBrush = _pal.BorderBrush;
            _title.Foreground = _pal.TextSecondary;
            _closeHost.Child = UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => CloseWidgetRequested?.Invoke(), hoverFg: _pal.Red, size: 20, iconSize: 10.5);
            _downText.Foreground = _pal.TextPrimary; _upText.Foreground = _pal.Cyan;
            _cpuText.Foreground = _pal.Orange; _gpuText.Foreground = _pal.Purple;
            _ramText.Foreground = _pal.Accent; _fanText.Foreground = _pal.Cyan;
            SvgIcons.SetColor(_fanIcon, _pal.Cyan);
            _batText.Foreground = _pal.Green;
        }

        public void UpdateMetrics(SessionMonitorSnapshot snap)
        {
            var hw = snap.Hardware;
            _downText.Text = $"↓ {SpeedFormatter.CompactRate(snap.SystemDownBps)}";
            _upText.Text = $"↑ {SpeedFormatter.CompactRate(snap.SystemUpBps)}";
            _cpuText.Text = $"CPU {snap.SystemCpuPercent:F0}%{(hw.CpuPackageTempC.HasValue ? $" · {hw.CpuPackageTempC:F0}°C" : "")}";
            _gpuText.Text = hw.Fps.IsActive ? $"GPU {hw.GpuLoadPercent:F0}% · {hw.Fps.CurrentFps:F0} FPS" : $"GPU {hw.GpuLoadPercent:F0}%{(hw.GpuCoreTempC.HasValue ? $" · {hw.GpuCoreTempC:F0}°C" : "")}";
            double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
            _ramText.Text = $"RAM {ramPct:F0}%";
            if (hw.PrimaryFanRpm.HasValue && hw.PrimaryFanRpm.Value > 0)
            {
                _fanText.Text = $"{hw.PrimaryFanRpm:F0}";
                _fanRow.Visibility = Visibility.Visible;
            }
            else _fanRow.Visibility = Visibility.Collapsed;
            var b = snap.Battery;
            _batText.Text = b.HasBattery ? $"{b.Percent}% · {Math.Abs(b.PowerWatts):F0}W" : "AC";
        }
    }

    // MARK: - Consolidated Full Settings Window (Taskbar Pro + Pinned Tabs Selector + Overheat Alerts + Updater + Credits)

    public sealed class SettingsWindow : Window
    {
        private readonly Border _outerCard;
        private readonly StackPanel _contentStack;
        private readonly TextBlock _headerTitle;
        private readonly ScrollViewer _scroll;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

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
            Width = 472;
            Height = 668;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Topmost = true;

            var grid = new Grid();
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(46) });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var header = new Grid { Margin = new Thickness(16, 10, 12, 4), Background = Brushes.Transparent };
            header.MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) DragMove(); };
            _headerTitle = new TextBlock { Text = L10n.S(L10nKey.Settings), FontSize = 14.5, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            var closeHost = new Border { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            header.Children.Add(_headerTitle); header.Children.Add(closeHost);
            Grid.SetRow(header, 0); grid.Children.Add(header);

            _contentStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14, 2, 8, 14) };
            _scroll = new ScrollViewer { Margin = new Thickness(0, 0, 5, 6), VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Content = _contentStack };
            Grid.SetRow(_scroll, 1); grid.Children.Add(_scroll);

            _outerCard = new Border
            {
                Margin = new Thickness(8), CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.36, Color = Colors.Black },
                Child = grid
            };
            Content = _outerCard;

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: false);
            Closing += (_, e) => { e.Cancel = true; Hide(); };

            closeHost.Child = UiFactory.SvgIconButton(SvgIcon.Close, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => Hide(), hoverFg: _pal.Red, size: 26, iconSize: 12);
            RebuildControls();
        }

        public void RebuildControls()
        {
            double savedOffset = _scroll.VerticalOffset;
            var s = AppSettings.Shared.Data;
            _pal = ThemePalette.Resolve(s.Theme);
            _outerCard.Background = _pal.WindowBg;
            _outerCard.BorderBrush = _pal.BorderBrush;
            _headerTitle.Text = $"{L10n.S(L10nKey.Settings)} · Full";
            _headerTitle.Foreground = _pal.TextPrimary;
            UiFactory.ApplyModernScrollBarStyle(_scroll, _pal);

            _contentStack.Children.Clear();

            // Section 1: Pinned Tabs & Gaming Overlay (each tab has its own crisp vector SVG!)
            AddSectionHeader(L10n.S(L10nKey.PinnedTabsSection));
            var pinRows = new List<UIElement>();
            foreach (var tab in Enum.GetValues<MonitorTab>())
            {
                bool pinned = s.PinnedTabs.Contains(tab);
                pinRows.Add(ToggleRow(L10n.S(L10n.TabKey(tab)), pinned, v =>
                {
                    if (v && !s.PinnedTabs.Contains(tab)) s.PinnedTabs.Add(tab);
                    else if (!v) s.PinnedTabs.Remove(tab);
                    AppSettings.Shared.Save();
                    PinnedTabsChanged?.Invoke();
                }, icon: SvgIcons.ForTab(tab), iconBrush: pinned ? _pal.Accent : _pal.TextSecondary));
            }
            pinRows.Add(ToggleRow(L10n.S(L10nKey.ClickThroughOverlay), s.PinnedOverlayClickThrough, v =>
            {
                s.PinnedOverlayClickThrough = v; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke();
            }, icon: SvgIcon.GpuGamepad, iconBrush: s.PinnedOverlayClickThrough ? _pal.Green : _pal.TextSecondary));
            pinRows.Add(ComboRow(L10n.S(L10nKey.OverlayOpacity), new[] { "60%", "75%", "85%", "94%", "100%" },
                s.PinnedOverlayOpacity <= 0.65 ? 0 : s.PinnedOverlayOpacity <= 0.8 ? 1 : s.PinnedOverlayOpacity <= 0.9 ? 2 : s.PinnedOverlayOpacity <= 0.97 ? 3 : 4,
                idx => { double[] ops = { 0.60, 0.75, 0.85, 0.94, 1.0 }; s.PinnedOverlayOpacity = ops[idx]; AppSettings.Shared.Save(); PinnedTabsChanged?.Invoke(); }));
            pinRows.Add(new TextBlock { Text = L10n.S(L10nKey.HotkeyHint), FontSize = 10.5, Foreground = _pal.TextTertiary, Margin = new Thickness(12, 6, 12, 8) });
            AddCard(pinRows.ToArray());

            // Section 2: Windows 11 Taskbar Pro Strip
            AddSectionHeader(L10n.S(L10nKey.SectionStatusBar));
            AddCard(new UIElement[]
            {
                ToggleRow(L10n.S(L10nKey.ShowTaskbarStrip), s.ShowTaskbarStrip, v => { s.ShowTaskbarStrip = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.TaskbarPositionLabel), new[] { L10n.S(L10nKey.AnchorNextToTray), L10n.S(L10nKey.AnchorLeftSide), L10n.S(L10nKey.AnchorFreeDrag) }, (int)s.TaskbarAnchor, idx => { s.TaskbarAnchor = (TaskbarAnchor)idx; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideInFullscreen), s.HideTaskbarInFullscreen, v => { s.HideTaskbarInFullscreen = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowUpload), s.ShowUpload, v => { s.ShowUpload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowDownload), s.ShowDownload, v => { s.ShowDownload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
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

            // Section 3: Overheat & Overload Alerts
            AddSectionHeader(L10n.S(L10nKey.SectionAlerts));
            int[] cpuLimits = { 75, 80, 85, 90, 95 };
            int[] diskLimits = { 55, 60, 65, 70, 75 };
            AddCard(new UIElement[]
            {
                ToggleRow(L10n.S(L10nKey.EnableOverheatAlerts), s.EnableOverheatAlerts, v => { s.EnableOverheatAlerts = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.CpuGpuTempLimit), cpuLimits.Select(x => $"{x}°C").ToArray(), Math.Max(0, Array.IndexOf(cpuLimits, s.CpuGpuAlertTempC)), idx => { s.CpuGpuAlertTempC = cpuLimits[idx]; AppSettings.Shared.Save(); }),
                ComboRow(L10n.S(L10nKey.DiskTempLimit), diskLimits.Select(x => $"{x}°C").ToArray(), Math.Max(0, Array.IndexOf(diskLimits, s.DiskAlertTempC)), idx => { s.DiskAlertTempC = diskLimits[idx]; AppSettings.Shared.Save(); })
            });

            // Section 4: Tracking, Logs & CSV Export
            AddSectionHeader(L10n.S(L10nKey.SectionTrackingLog));
            int intIdx = Math.Max(0, Array.FindIndex(AppSettings.SupportedIntervals, x => Math.Abs(x - s.SamplingInterval) < 0.05));
            var rets = Enum.GetValues<LogRetention>();
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.SamplingInterval), AppSettings.SupportedIntervals.Select(x => $"{x:0.#}s").ToArray(), intIdx, idx => { s.SamplingInterval = AppSettings.SupportedIntervals[idx]; AppSettings.Shared.Save(); SamplingIntervalChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.TrackingScope), new[] { L10n.S(L10nKey.SincePopupShort), L10n.S(L10nKey.SinceAppShort) }, s.TrackingMode == TrackingMode.SincePopupOpen ? 0 : 1, idx => { s.TrackingMode = idx == 0 ? TrackingMode.SincePopupOpen : TrackingMode.SinceAppLaunch; AppSettings.Shared.Save(); TrackingModeChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.LogAutoClear), rets.Select(r => L10n.S(r.LabelKey())).ToArray(), Math.Max(0, Array.IndexOf(rets, s.LogRetention)), idx => { s.LogRetention = rets[idx]; AppSettings.Shared.Save(); }),
                ActionRow(L10n.S(L10nKey.ExportCsv), L10n.S(L10nKey.ExportCsv), _pal.Teal, () => ExportCsvRequested?.Invoke()),
                ActionRow(L10n.S(L10nKey.ClearLogNow), L10n.S(L10nKey.ClearLogNow), _pal.Red, () => ClearLogNowRequested?.Invoke())
            });

            // Section 5: Appearance & Window
            AddSectionHeader(L10n.S(L10nKey.SectionAppearance));
            var themes = Enum.GetValues<AppTheme>();
            var langs = Enum.GetValues<AppLanguage>();
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.ThemeLabel), themes.Select(t => L10n.S(ThemePalette.ThemeLabelKey(t))).ToArray(), Math.Max(0, Array.IndexOf(themes, s.Theme)), idx => { s.Theme = themes[idx]; AppSettings.Shared.Save(); ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ComboRow(L10n.S(L10nKey.LanguageLabel), langs.Select(l => l.NativeName()).ToArray(), Math.Max(0, Array.IndexOf(langs, AppSettings.Shared.Language)), idx => { AppSettings.Shared.Language = langs[idx]; ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ToggleRow(L10n.S(L10nKey.LaunchAtStartup), AppSettings.Shared.LaunchAtStartup, v => AppSettings.Shared.LaunchAtStartup = v),
                ToggleRow(L10n.S(L10nKey.PinMonitorOnTop), s.PinMonitorOnTop, v => { s.PinMonitorOnTop = v; AppSettings.Shared.Save(); MonitorPinChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.DesktopWidget), s.ShowDesktopWidget, v => { s.ShowDesktopWidget = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.PinWidgetOnTop), s.PinDesktopWidgetOnTop, v => { s.PinDesktopWidgetOnTop = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); })
            });

            // Section 6: Updater & Credits
            AddSectionHeader(L10n.S(L10nKey.SectionUpdateAbout));
            AddCard(new UIElement[] { BuildUpdaterRow(), BuildCreditsRow() });

            // Section 7: 5 trisanghy Apps
            AddSectionHeader(L10n.S(L10nKey.SectionMoreApps));
            AddCard(ShowcaseApp.Catalog.Select(BuildShowcaseRow).ToArray());

            _scroll.ScrollToVerticalOffset(savedOffset);
        }

        private void AddSectionHeader(string title) => _contentStack.Children.Add(new TextBlock { Text = title, FontSize = 10.5, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextTertiary, Margin = new Thickness(4, 10, 0, 5) });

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
            var g = new Grid { Height = 35, Margin = new Thickness(12, 0, 12, 0) };
            if (icon.HasValue)
            {
                var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var el = SvgIcons.Create(icon.Value, iconBrush ?? _pal.TextSecondary, 13, 1.9);
                if (el is FrameworkElement fe) fe.Margin = new Thickness(0, 0, 8, 0);
                left.Children.Add(el);
                left.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
                g.Children.Add(left);
            }
            else
            {
                g.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            }
            var sw = UiFactory.ToggleSwitch(isOn, _pal, onChanged);
            sw.HorizontalAlignment = HorizontalAlignment.Right; sw.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(sw);
            return g;
        }

        private UIElement ComboRow(string label, string[] options, int selectedIdx, Action<int> onChanged)
        {
            var g = new Grid { Height = 36, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 11.8, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var dd = UiFactory.ModernDropdown(options, selectedIdx, _pal, onChanged, width: 168);
            dd.HorizontalAlignment = HorizontalAlignment.Right; dd.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(dd);
            return g;
        }

        private UIElement ActionRow(string label, string btnText, Brush accent, Action onClick)
        {
            var g = new Grid { Height = 36, Margin = new Thickness(12, 0, 12, 0) };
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
