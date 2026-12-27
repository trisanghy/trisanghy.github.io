using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Win11Netspeed
{
    // MARK: - Reusable Fluent UI Primitives

    public sealed class SparklineCanvas : Canvas
    {
        private List<double> _values = new() { 0, 0 };
        private Color _accent = Color.FromRgb(59, 130, 246);
        private double? _fixedMax;

        public SparklineCanvas()
        {
            ClipToBounds = true;
            SizeChanged += (_, _) => Redraw();
        }

        public void Update(IReadOnlyList<double> values, Color accent, double? fixedMax = null)
        {
            _values = values.Count >= 2 ? values.ToList() : new List<double> { 0, 0 };
            _accent = accent;
            _fixedMax = fixedMax;
            Redraw();
        }

        private void Redraw()
        {
            Children.Clear();
            double w = ActualWidth > 0 ? ActualWidth : Width;
            double h = ActualHeight > 0 ? ActualHeight : Height;
            if (double.IsNaN(w) || double.IsNaN(h) || w < 10 || h < 8 || _values.Count < 2) return;

            double maxVal = _fixedMax ?? Math.Max(1.0, _values.Max() * 1.15);
            double stepX = w / Math.Max(1, _values.Count - 1);

            var linePts = new PointCollection(_values.Count);
            var areaPts = new PointCollection(_values.Count + 2) { new Point(0, h) };

            for (int i = 0; i < _values.Count; i++)
            {
                double x = i * stepX;
                double norm = Math.Clamp(_values[i] / maxVal, 0, 1);
                double y = h - 2 - norm * (h - 6);
                var pt = new Point(x, y);
                linePts.Add(pt);
                areaPts.Add(pt);
            }
            areaPts.Add(new Point(w, h));

            var fill = new LinearGradientBrush(
                Color.FromArgb(85, _accent.R, _accent.G, _accent.B),
                Color.FromArgb(4, _accent.R, _accent.G, _accent.B),
                90);
            fill.Freeze();

            Children.Add(new Polygon { Points = areaPts, Fill = fill });
            Children.Add(new Polyline
            {
                Points = linePts,
                Stroke = new SolidColorBrush(_accent),
                StrokeThickness = 1.8,
                StrokeLineJoin = PenLineJoin.Round,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });
        }
    }

    internal static class UiFactory
    {
        public static void AttachClick(FrameworkElement el, Action onClick)
        {
            bool pressed = false;
            el.MouseLeftButtonDown += (_, e) =>
            {
                e.Handled = true;
                pressed = true;
            };
            el.MouseLeave += (_, _) => pressed = false;
            el.MouseLeftButtonUp += (_, e) =>
            {
                e.Handled = true;
                if (!pressed) return;
                pressed = false;
                onClick();
            };
        }

        public static bool SafeDragMove(Window win, MouseButtonEventArgs e)
        {
            if (e.Handled || e.ChangedButton != MouseButton.Left || e.ButtonState != MouseButtonState.Pressed || e.ClickCount != 1)
                return false;
            try
            {
                win.DragMove();
                return true;
            }
            catch
            {
                return false;
            }
        }

        public static Border IconButton(string glyph, string tooltip, ThemePalette pal, Action onClick,
            Brush? activeFg = null, Brush? hoverFg = null, double size = 26, double fontSize = 12.5)
        {
            var tb = new TextBlock
            {
                Text = glyph,
                FontSize = fontSize,
                FontWeight = FontWeights.SemiBold,
                Foreground = activeFg ?? pal.TextSecondary,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false
            };

            var b = new Border
            {
                Width = size,
                Height = size,
                CornerRadius = new CornerRadius(7),
                Background = Brushes.Transparent,
                Cursor = Cursors.Hand,
                ToolTip = tooltip,
                Child = tb
            };

            b.MouseEnter += (_, _) =>
            {
                b.Background = pal.HoverBg;
                if (hoverFg != null) tb.Foreground = hoverFg;
            };
            b.MouseLeave += (_, _) =>
            {
                b.Background = Brushes.Transparent;
                tb.Foreground = activeFg ?? pal.TextSecondary;
            };
            AttachClick(b, onClick);
            return b;
        }

        public static Viewbox VectorGlyph(string pathData, Brush stroke, double size = 13, double strokeThickness = 1.45, bool fill = false)
        {
            var path = new Path
            {
                Data = Geometry.Parse(pathData),
                Stroke = fill ? null : stroke,
                Fill = fill ? stroke : null,
                StrokeThickness = fill ? 0 : strokeThickness,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round,
                Width = 16,
                Height = 16,
                Stretch = Stretch.Uniform
            };
            return new Viewbox
            {
                Width = size,
                Height = size,
                Stretch = Stretch.Uniform,
                IsHitTestVisible = false,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = path
            };
        }

        public static Border VectorIconButton(string pathData, string tooltip, ThemePalette pal, Action onClick,
            Brush? activeFg = null, Brush? hoverFg = null, double size = 26, double iconSize = 13, double strokeThickness = 1.45, bool fill = false)
        {
            var normalBrush = activeFg ?? pal.TextSecondary;
            var path = new Path
            {
                Data = Geometry.Parse(pathData),
                Stroke = fill ? null : normalBrush,
                Fill = fill ? normalBrush : null,
                StrokeThickness = fill ? 0 : strokeThickness,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round,
                Width = 16,
                Height = 16,
                Stretch = Stretch.Uniform
            };
            var vb = new Viewbox
            {
                Width = iconSize,
                Height = iconSize,
                Stretch = Stretch.Uniform,
                IsHitTestVisible = false,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = path
            };

            var b = new Border
            {
                Width = size,
                Height = size,
                CornerRadius = new CornerRadius(7),
                Background = Brushes.Transparent,
                Cursor = Cursors.Hand,
                ToolTip = tooltip,
                Child = vb
            };

            b.MouseEnter += (_, _) =>
            {
                b.Background = pal.HoverBg;
                if (hoverFg != null)
                {
                    if (fill) path.Fill = hoverFg; else path.Stroke = hoverFg;
                }
            };
            b.MouseLeave += (_, _) =>
            {
                b.Background = Brushes.Transparent;
                if (fill) path.Fill = normalBrush; else path.Stroke = normalBrush;
            };
            AttachClick(b, onClick);
            return b;
        }

        private static readonly Color[] AvatarHues =
        {
            Color.FromRgb(59, 130, 246),  // Blue
            Color.FromRgb(16, 185, 129),  // Emerald
            Color.FromRgb(139, 92, 246),  // Purple
            Color.FromRgb(249, 115, 22),  // Orange
            Color.FromRgb(20, 184, 166),  // Teal
            Color.FromRgb(236, 72, 153)   // Rose
        };

        /// Renders real app icon when available, or a sleek rounded initials badge matching the active theme.
        public static FrameworkElement AppAvatar(string displayName, ImageSource? iconSrc, ThemePalette pal, double size = 24)
        {
            if (iconSrc != null)
            {
                var img = new Image
                {
                    Source = iconSrc,
                    Width = size,
                    Height = size,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                };
                RenderOptions.SetBitmapScalingMode(img, BitmapScalingMode.HighQuality);
                return img;
            }

            string clean = (displayName ?? "?").Trim();
            var parts = clean.Split(new[] { ' ', '-', '_', '.' }, StringSplitOptions.RemoveEmptyEntries);
            string initials = parts.Length >= 2
                ? $"{char.ToUpperInvariant(parts[0][0])}{char.ToUpperInvariant(parts[1][0])}"
                : (clean.Length >= 2 ? clean.Substring(0, 1).ToUpperInvariant() : (clean.Length == 1 ? clean.ToUpperInvariant() : "?"));

            uint hash = 2166136261u;
            foreach (char ch in clean.ToLowerInvariant())
            {
                hash ^= ch;
                hash *= 16777619u;
            }
            var hue = AvatarHues[hash % (uint)AvatarHues.Length];
            var bg = ThemePalette.B(pal.IsDark ? (byte)46 : (byte)30, hue.R, hue.G, hue.B);
            var border = ThemePalette.B(pal.IsDark ? (byte)76 : (byte)52, hue.R, hue.G, hue.B);
            var fg = pal.IsDark
                ? ThemePalette.B(255, (byte)Math.Min(255, hue.R + 75), (byte)Math.Min(255, hue.G + 75), (byte)Math.Min(255, hue.B + 75))
                : ThemePalette.B(255, (byte)(hue.R * 0.72), (byte)(hue.G * 0.72), (byte)(hue.B * 0.72));

            return new Border
            {
                Width = size,
                Height = size,
                CornerRadius = new CornerRadius(7),
                Background = bg,
                BorderBrush = border,
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = initials,
                    FontSize = initials.Length > 1 ? 9.5 : 11,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = fg,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
        }

        // Crisp 16x16 Fluent vector icon paths
        public const string IconPin = "M 9.6,2.2 L 13.8,6.4 L 10.6,9.6 L 10.6,12.2 L 9.4,13.4 L 6.4,10.4 L 2.6,14.2 L 1.8,13.4 L 5.6,9.6 L 2.6,6.6 L 3.8,5.4 L 6.4,5.4 Z";
        public const string IconWidget = "M 2.2,2.2 H 6.8 V 6.8 H 2.2 Z M 9.2,2.2 H 13.8 V 6.8 H 9.2 Z M 2.2,9.2 H 6.8 V 13.8 H 2.2 Z M 9.2,9.2 H 13.8 V 13.8 H 9.2 Z";
        public const string IconSettings = "M 8,5.3 A 2.7,2.7 0 1 0 8,10.7 A 2.7,2.7 0 1 0 8,5.3 M 8,1.7 V 3.2 M 8,12.8 V 14.3 M 1.7,8 H 3.2 M 12.8,8 H 14.3 M 3.5,3.5 L 4.6,4.6 M 11.4,11.4 L 12.5,12.5 M 12.5,3.5 L 11.4,4.6 M 4.6,11.4 L 3.5,12.5";
        public const string IconRefresh = "M 13.2,8 A 5.2,5.2 0 1 1 11.7,4.3 M 11.9,1.8 V 4.7 H 9.0";
        public const string IconMinimize = "M 3.5,8 H 12.5";
        public const string IconClose = "M 4,4 L 12,12 M 12,4 L 4,12";
        public const string IconBlock = "M 8,2.2 A 5.8,5.8 0 1 0 8,13.8 A 5.8,5.8 0 1 0 8,2.2 M 4.1,4.1 L 11.9,11.9";
        public const string IconShield = "M 8,1.8 L 13,3.8 V 7.8 C 13,11.1 10.8,13.4 8,14.4 C 5.2,13.4 3,11.1 3,7.8 V 3.8 Z";

        public static string ShowcaseIconPath(string appName)
        {
            if (appName.Contains("Clipboard", StringComparison.OrdinalIgnoreCase))
                return "M 5.5,3.2 H 4 C 3.2,3.2 2.6,3.8 2.6,4.6 V 13 C 2.6,13.8 3.2,14.4 4,14.4 H 12 C 12.8,14.4 13.4,13.8 13.4,13 V 4.6 C 13.4,3.8 12.8,3.2 12,3.2 H 10.5 M 5.8,2 H 10.2 C 10.6,2 11,2.4 11,2.8 V 4.2 H 5 V 2.8 C 5,2.4 5.4,2 5.8,2 Z M 5.2,8 H 10.8 M 5.2,10.8 H 9.2";
            if (appName.Contains("Screen", StringComparison.OrdinalIgnoreCase))
                return "M 8,5.2 A 2.8,2.8 0 1 0 8,10.8 A 2.8,2.8 0 1 0 8,5.2 M 8,1.6 V 3.1 M 8,12.9 V 14.4 M 1.6,8 H 3.1 M 12.9,8 H 14.4 M 3.5,3.5 L 4.6,4.6 M 11.4,11.4 L 12.5,12.5 M 12.5,3.5 L 11.4,4.6 M 4.6,11.4 L 3.5,12.5";
            if (appName.Contains("Media", StringComparison.OrdinalIgnoreCase))
                return "M 5,3.2 L 13,8 L 5,12.8 Z";
            if (appName.Contains("IPTV", StringComparison.OrdinalIgnoreCase))
                return "M 2.2,4.2 H 13.8 C 14.2,4.2 14.5,4.5 14.5,4.9 V 11.5 C 14.5,11.9 14.2,12.2 13.8,12.2 H 2.2 C 1.8,12.2 1.5,11.9 1.5,11.5 V 4.9 C 1.5,4.5 1.8,4.2 2.2,4.2 Z M 5.5,14.2 H 10.5 M 8,12.2 V 14.2 M 5.5,2 L 8,4.2 L 10.5,2";
            return "M 3,6.2 H 5.8 L 9.6,3.2 V 12.8 L 5.8,9.8 H 3 Z M 11.8,5.8 C 12.8,6.9 12.8,9.1 11.8,10.2 M 13.5,4.2 C 15.2,6.2 15.2,9.8 13.5,11.8";
        }

        public static Border PillButton(string text, Brush accent, Action onClick, bool filled = false)
        {
            var accentColor = (accent as SolidColorBrush)?.Color ?? Color.FromRgb(59, 130, 246);
            var normalBg = filled
                ? new SolidColorBrush(accentColor)
                : new SolidColorBrush(Color.FromArgb(34, accentColor.R, accentColor.G, accentColor.B));
            var hoverBg = filled
                ? new SolidColorBrush(Color.FromArgb(220, accentColor.R, accentColor.G, accentColor.B))
                : new SolidColorBrush(Color.FromArgb(60, accentColor.R, accentColor.G, accentColor.B));

            var tb = new TextBlock
            {
                Text = text,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = filled ? Brushes.White : accent,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };

            var b = new Border
            {
                Padding = new Thickness(10, 4, 10, 4),
                CornerRadius = new CornerRadius(11),
                Background = normalBg,
                Cursor = Cursors.Hand,
                Child = tb
            };
            b.MouseEnter += (_, _) => b.Background = hoverBg;
            b.MouseLeave += (_, _) => b.Background = normalBg;
            AttachClick(b, onClick);
            return b;
        }

        public static Border ToggleSwitch(bool isOn, ThemePalette pal, Action<bool> onChanged)
        {
            bool state = isOn;
            var knob = new Ellipse
            {
                Width = 14,
                Height = 14,
                Fill = Brushes.White,
                HorizontalAlignment = state ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                Margin = new Thickness(2)
            };
            var track = new Border
            {
                Width = 34,
                Height = 18,
                CornerRadius = new CornerRadius(9),
                Background = state ? pal.Accent : pal.BorderBrush,
                Cursor = Cursors.Hand,
                Child = knob
            };
            AttachClick(track, () =>
            {
                state = !state;
                track.Background = state ? pal.Accent : pal.BorderBrush;
                knob.HorizontalAlignment = state ? HorizontalAlignment.Right : HorizontalAlignment.Left;
                onChanged(state);
            });
            return track;
        }

        private static Style? _modernScrollBarStyle;

        private const string ModernScrollBarStyleXaml = @"
<Style xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation""
       xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml""
       TargetType=""{x:Type ScrollBar}"">
  <Setter Property=""Background"" Value=""Transparent""/>
  <Setter Property=""BorderThickness"" Value=""0""/>
  <Style.Triggers>
    <Trigger Property=""Orientation"" Value=""Vertical"">
      <Setter Property=""Width"" Value=""10""/>
      <Setter Property=""MinWidth"" Value=""10""/>
      <Setter Property=""Template"">
        <Setter.Value>
          <ControlTemplate TargetType=""{x:Type ScrollBar}"">
            <Grid Background=""Transparent"" Margin=""0,6,3,6"">
              <Track x:Name=""PART_Track"" IsDirectionReversed=""True"" Focusable=""False"">
                <Track.DecreaseRepeatButton>
                  <RepeatButton Command=""{x:Static ScrollBar.PageUpCommand}"" Focusable=""False"">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType=""{x:Type RepeatButton}"">
                        <Border Background=""Transparent""/>
                      </ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.DecreaseRepeatButton>
                <Track.Thumb>
                  <Thumb MinHeight=""32"" Cursor=""Hand"" Focusable=""False"">
                    <Thumb.Template>
                      <ControlTemplate TargetType=""{x:Type Thumb}"">
                        <Border x:Name=""Pill""
                                Width=""4.5""
                                HorizontalAlignment=""Center""
                                CornerRadius=""2.25""
                                Background=""{DynamicResource ModernScrollThumb}""
                                SnapsToDevicePixels=""True""/>
                        <ControlTemplate.Triggers>
                          <Trigger Property=""IsMouseOver"" Value=""True"">
                            <Setter TargetName=""Pill"" Property=""Background"" Value=""{DynamicResource ModernScrollThumbHover}""/>
                            <Setter TargetName=""Pill"" Property=""Width"" Value=""5.5""/>
                            <Setter TargetName=""Pill"" Property=""CornerRadius"" Value=""2.75""/>
                          </Trigger>
                          <Trigger Property=""IsDragging"" Value=""True"">
                            <Setter TargetName=""Pill"" Property=""Background"" Value=""{DynamicResource ModernScrollThumbHover}""/>
                            <Setter TargetName=""Pill"" Property=""Width"" Value=""5.5""/>
                            <Setter TargetName=""Pill"" Property=""CornerRadius"" Value=""2.75""/>
                          </Trigger>
                        </ControlTemplate.Triggers>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
                <Track.IncreaseRepeatButton>
                  <RepeatButton Command=""{x:Static ScrollBar.PageDownCommand}"" Focusable=""False"">
                    <RepeatButton.Template>
                      <ControlTemplate TargetType=""{x:Type RepeatButton}"">
                        <Border Background=""Transparent""/>
                      </ControlTemplate>
                    </RepeatButton.Template>
                  </RepeatButton>
                </Track.IncreaseRepeatButton>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Trigger>
  </Style.Triggers>
</Style>";

        /// Applies a sleek, borderless, arrow-free rounded pill scrollbar matching the active theme.
        public static void ApplyModernScrollBar(ScrollViewer sv, ThemePalette pal)
        {
            sv.Resources["ModernScrollThumb"] = pal.IsDark
                ? ThemePalette.B(70, 255, 255, 255)
                : ThemePalette.B(58, 15, 23, 42);
            sv.Resources["ModernScrollThumbHover"] = pal.IsDark
                ? ThemePalette.B(132, 255, 255, 255)
                : ThemePalette.B(116, 15, 23, 42);

            if (!sv.Resources.Contains(typeof(ScrollBar)))
            {
                _modernScrollBarStyle ??= (Style)XamlReader.Parse(ModernScrollBarStyleXaml);
                sv.Resources[typeof(ScrollBar)] = _modernScrollBarStyle;
            }
        }

        /// Borderless, same-tone, rounded Fluent dropdown replacing WPF's sharp white ComboBox.
        public static Border ModernDropdown(string[] options, int selectedIdx, ThemePalette pal, Action<int> onChanged, double width = 168)
        {
            int currentIdx = Math.Clamp(selectedIdx, 0, Math.Max(0, options.Length - 1));
            var normalBg = pal.IsDark ? ThemePalette.B(24, 255, 255, 255) : ThemePalette.B(14, 15, 23, 42);
            var hoverBg = pal.IsDark ? ThemePalette.B(38, 255, 255, 255) : ThemePalette.B(24, 15, 23, 42);
            var openBg = pal.IsDark ? ThemePalette.B(46, 255, 255, 255) : ThemePalette.B(32, 15, 23, 42);
            var sheenBorder = pal.IsDark ? ThemePalette.B(22, 255, 255, 255) : ThemePalette.B(24, 15, 23, 42);

            var labelText = new TextBlock
            {
                Text = options.Length > 0 ? options[currentIdx] : "",
                FontSize = 11.5,
                FontWeight = FontWeights.Medium,
                Foreground = pal.TextPrimary,
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };

            var chevron = new Path
            {
                Data = Geometry.Parse("M 0,0 L 4,4 L 8,0"),
                Stroke = pal.TextSecondary,
                StrokeThickness = 1.4,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Right,
                Margin = new Thickness(6, 1, 0, 0),
                IsHitTestVisible = false
            };

            var pillGrid = new Grid();
            pillGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            pillGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            Grid.SetColumn(labelText, 0);
            Grid.SetColumn(chevron, 1);
            pillGrid.Children.Add(labelText);
            pillGrid.Children.Add(chevron);

            var pill = new Border
            {
                Width = width,
                Height = 28,
                CornerRadius = new CornerRadius(9),
                Background = normalBg,
                BorderBrush = sheenBorder,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 0, 9, 0),
                Cursor = Cursors.Hand,
                Focusable = true,
                SnapsToDevicePixels = true,
                Child = pillGrid
            };

            var winColor = pal.WindowBg.Color;
            var popupSurface = ThemePalette.B(Math.Max((byte)246, winColor.A), winColor.R, winColor.G, winColor.B);
            var menuStack = new StackPanel { Orientation = Orientation.Vertical };
            var menuScroll = new ScrollViewer
            {
                MaxHeight = 228,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = menuStack
            };
            ApplyModernScrollBar(menuScroll, pal);

            var popupCard = new Border
            {
                MinWidth = width,
                Margin = new Thickness(8, 2, 8, 10),
                CornerRadius = new CornerRadius(11),
                Background = popupSurface,
                BorderBrush = pal.BorderBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(4),
                Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 4, Opacity = 0.32, Color = Colors.Black },
                Child = menuScroll
            };

            var popup = new Popup
            {
                PlacementTarget = pill,
                Placement = PlacementMode.Bottom,
                HorizontalOffset = -8,
                VerticalOffset = 2,
                StaysOpen = false,
                AllowsTransparency = true,
                PopupAnimation = PopupAnimation.Fade,
                Child = popupCard
            };

            DateTime lastClosedUtc = DateTime.MinValue;

            void RebuildMenuItems()
            {
                menuStack.Children.Clear();
                for (int i = 0; i < options.Length; i++)
                {
                    int idx = i;
                    bool isSel = idx == currentIdx;
                    var rowGrid = new Grid();
                    rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    var itemText = new TextBlock
                    {
                        Text = options[idx],
                        FontSize = 11.5,
                        FontWeight = isSel ? FontWeights.SemiBold : FontWeights.Normal,
                        Foreground = isSel ? pal.Accent : pal.TextPrimary,
                        VerticalAlignment = VerticalAlignment.Center,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    };
                    Grid.SetColumn(itemText, 0);
                    rowGrid.Children.Add(itemText);

                    if (isSel)
                    {
                        var check = new TextBlock
                        {
                            Text = "✓",
                            FontSize = 11,
                            FontWeight = FontWeights.Bold,
                            Foreground = pal.Accent,
                            Margin = new Thickness(8, 0, 0, 0),
                            VerticalAlignment = VerticalAlignment.Center
                        };
                        Grid.SetColumn(check, 1);
                        rowGrid.Children.Add(check);
                    }

                    var itemBorder = new Border
                    {
                        CornerRadius = new CornerRadius(7),
                        Background = isSel ? pal.AccentSoft : Brushes.Transparent,
                        Padding = new Thickness(9, 6, 9, 6),
                        Margin = new Thickness(0, 1, 0, 1),
                        Cursor = Cursors.Hand,
                        Child = rowGrid
                    };
                    itemBorder.MouseEnter += (_, _) =>
                    {
                        if (!isSel) itemBorder.Background = pal.HoverBg;
                    };
                    itemBorder.MouseLeave += (_, _) =>
                    {
                        itemBorder.Background = isSel ? pal.AccentSoft : Brushes.Transparent;
                    };
                    itemBorder.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        popup.IsOpen = false;
                        if (idx != currentIdx)
                        {
                            currentIdx = idx;
                            labelText.Text = options[currentIdx];
                            onChanged(currentIdx);
                        }
                    };
                    menuStack.Children.Add(itemBorder);
                }
            }

            popup.Closed += (_, _) =>
            {
                lastClosedUtc = DateTime.UtcNow;
                pill.Background = pill.IsMouseOver ? hoverBg : normalBg;
            };

            pill.MouseEnter += (_, _) =>
            {
                if (!popup.IsOpen) pill.Background = hoverBg;
            };
            pill.MouseLeave += (_, _) =>
            {
                if (!popup.IsOpen) pill.Background = normalBg;
            };
            pill.MouseLeftButtonDown += (_, e) =>
            {
                e.Handled = true;
                if (popup.IsOpen)
                {
                    popup.IsOpen = false;
                    return;
                }
                if ((DateTime.UtcNow - lastClosedUtc).TotalMilliseconds < 180)
                    return;
                RebuildMenuItems();
                pill.Background = openBg;
                popup.IsOpen = true;
            };
            pill.KeyDown += (_, e) =>
            {
                if (e.Key == Key.Enter || e.Key == Key.Space)
                {
                    e.Handled = true;
                    if (!popup.IsOpen)
                    {
                        RebuildMenuItems();
                        pill.Background = openBg;
                        popup.IsOpen = true;
                    }
                    else
                    {
                        popup.IsOpen = false;
                    }
                }
                else if (e.Key == Key.Down && options.Length > 0)
                {
                    e.Handled = true;
                    int next = (currentIdx + 1) % options.Length;
                    if (next != currentIdx)
                    {
                        currentIdx = next;
                        labelText.Text = options[currentIdx];
                        onChanged(currentIdx);
                    }
                }
                else if (e.Key == Key.Up && options.Length > 0)
                {
                    e.Handled = true;
                    int prev = (currentIdx - 1 + options.Length) % options.Length;
                    if (prev != currentIdx)
                    {
                        currentIdx = prev;
                        labelText.Text = options[currentIdx];
                        onChanged(currentIdx);
                    }
                }
            };

            return pill;
        }

        public static SolidColorBrush BrushFromHex(string hex)
        {
            try
            {
                var c = (Color)ColorConverter.ConvertFromString(hex);
                var b = new SolidColorBrush(c);
                b.Freeze();
                return b;
            }
            catch { return Brushes.DodgerBlue; }
        }

        public static void OpenUrl(string url)
        {
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); } catch { }
        }
    }

    // MARK: - Next-Gen Windows 11 Smart Taskbar Speed Strip (Outperforms TrafficMonitor on Win 11 24H2/25H2!)

    public sealed class TaskbarSpeedStripWindow : Window
    {
        private readonly Border _pillBorder;
        private readonly StackPanel _rootStack;
        private readonly StackPanel _netStack;
        private readonly TextBlock _upLabel;
        private readonly TextBlock _downLabel;
        private readonly TextBlock _cpuLabel;
        private readonly TextBlock _ramLabel;
        private readonly DispatcherTimer _guardTimer;

        private bool _isDragging;
        private bool _wasDragged;
        private Point _dragStartScreen;
        private double _winStartLeft, _winStartTop;
        private bool _isHovered;

        public event Action? ClickedToToggleMonitor;
        public event Action? RightClicked;

        public TaskbarSpeedStripWindow()
        {
            Title = "Win11Netspeed Taskbar";
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            Topmost = true;
            ResizeMode = ResizeMode.NoResize;
            SizeToContent = SizeToContent.WidthAndHeight;

            _upLabel = new TextBlock
            {
                FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI"),
                FontSize = 11.2,
                FontWeight = FontWeights.SemiBold,
                Text = "↑ 0.00 Mbps",
                LineHeight = 14,
                LineStackingStrategy = LineStackingStrategy.BlockLineHeight
            };
            _downLabel = new TextBlock
            {
                FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI"),
                FontSize = 11.2,
                FontWeight = FontWeights.SemiBold,
                Text = "↓ 0.00 Mbps",
                LineHeight = 14,
                LineStackingStrategy = LineStackingStrategy.BlockLineHeight
            };

            _netStack = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
            _netStack.Children.Add(_upLabel);
            _netStack.Children.Add(_downLabel);

            _cpuLabel = new TextBlock
            {
                FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI"),
                FontSize = 11.2,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(9, 0, 0, 0),
                Visibility = Visibility.Collapsed
            };
            _ramLabel = new TextBlock
            {
                FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI"),
                FontSize = 11.2,
                FontWeight = FontWeights.SemiBold,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(8, 0, 0, 0),
                Visibility = Visibility.Collapsed
            };

            _rootStack = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center
            };
            _rootStack.Children.Add(_netStack);
            _rootStack.Children.Add(_cpuLabel);
            _rootStack.Children.Add(_ramLabel);

            _pillBorder = new Border
            {
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(8, 3, 8, 3),
                Background = ThemePalette.B(1, 0, 0, 0), // alpha >= 1 so clicks between glyphs always hit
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
                    _winStartLeft = Left;
                    _winStartTop = Top;
                    CaptureMouse();
                }
            };
            MouseMove += (_, e) =>
            {
                if (!_isDragging) return;
                var cur = PointToScreen(e.GetPosition(this));
                double dx = cur.X - _dragStartScreen.X;
                double dy = cur.Y - _dragStartScreen.Y;
                if (Math.Abs(dx) > 4 || Math.Abs(dy) > 4) _wasDragged = true;
                if (_wasDragged)
                {
                    var m = PresentationSource.FromVisual(this)?.CompositionTarget?.TransformFromDevice ?? Matrix.Identity;
                    Left = _winStartLeft + dx * m.M11;
                    Top = _winStartTop + dy * m.M22;
                }
            };
            MouseLeftButtonUp += (_, _) =>
            {
                if (_isDragging)
                {
                    _isDragging = false;
                    ReleaseMouseCapture();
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
            MouseRightButtonUp += (_, e) =>
            {
                e.Handled = true;
                RightClicked?.Invoke();
            };

            SourceInitialized += (_, _) =>
            {
                Win11ShellHelper.ApplyWin11Dwm(this, ThemePalette.IsWindowsTaskbarDarkMode(), toolWindow: true, noActivate: true);
                SyncPositionToWin11Taskbar(forceTopmost: true);
            };

            SizeChanged += (_, _) => SyncPositionToWin11Taskbar(forceTopmost: false);

            // 3-layer topmost defense + Explorer restart recovery + fullscreen auto-hide (450ms)
            _guardTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(450) };
            _guardTimer.Tick += (_, _) => GuardTick();
            _guardTimer.Start();

            ApplyTaskbarColors();
        }

        private static SolidColorBrush? ResolveTaskbarCustomBrush(string preset) => (preset ?? "auto").ToLowerInvariant() switch
        {
            "white"  => ThemePalette.B(250, 248, 250, 252),
            "black"  => ThemePalette.B(250, 15, 23, 42),
            "cyan"   => ThemePalette.B(250, 56, 189, 248),
            "green"  => ThemePalette.B(250, 74, 222, 128),
            "amber"  => ThemePalette.B(250, 251, 191, 36),
            "violet" => ThemePalette.B(250, 192, 132, 252),
            "rose"   => ThemePalette.B(250, 251, 113, 133),
            _        => null
        };

        public void ApplyTaskbarColors()
        {
            var s = AppSettings.Shared.Data;
            bool darkTaskbar = s.TaskbarMatchWinTheme
                ? ThemePalette.IsWindowsTaskbarDarkMode()
                : ThemePalette.Resolve(s.Theme).IsDark;

            double fs = Math.Clamp(s.TaskbarFontSize, 8.5, 16.0);
            double lh = Math.Round(fs + 2.5, 1);
            _upLabel.FontSize = fs; _upLabel.LineHeight = lh;
            _downLabel.FontSize = fs; _downLabel.LineHeight = lh;
            _cpuLabel.FontSize = fs;
            _ramLabel.FontSize = fs;

            var custom = ResolveTaskbarCustomBrush(s.TaskbarColorPreset);
            var fg = custom ?? (darkTaskbar ? ThemePalette.B(248, 250, 252, 255) : ThemePalette.B(248, 20, 24, 32));
            var upColor = custom ?? (darkTaskbar ? ThemePalette.B(240, 147, 197, 253) : ThemePalette.B(245, 29, 78, 216));
            var downColor = custom ?? (darkTaskbar ? ThemePalette.B(245, 110, 231, 183) : ThemePalette.B(245, 21, 128, 61));

            _upLabel.Foreground = upColor;
            _downLabel.Foreground = downColor;
            _cpuLabel.Foreground = fg;
            _ramLabel.Foreground = fg;

            if (s.TaskbarHideBorder)
            {
                _pillBorder.BorderThickness = new Thickness(0);
                _pillBorder.BorderBrush = Brushes.Transparent;
                _pillBorder.Background = _isHovered
                    ? (darkTaskbar ? ThemePalette.B(28, 255, 255, 255) : ThemePalette.B(20, 0, 0, 0))
                    : ThemePalette.B(1, 0, 0, 0);
            }
            else if (_isHovered)
            {
                _pillBorder.BorderThickness = new Thickness(1);
                _pillBorder.Background = darkTaskbar ? ThemePalette.B(44, 255, 255, 255) : ThemePalette.B(28, 0, 0, 0);
                _pillBorder.BorderBrush = darkTaskbar ? ThemePalette.B(68, 255, 255, 255) : ThemePalette.B(48, 0, 0, 0);
            }
            else
            {
                _pillBorder.BorderThickness = new Thickness(1);
                _pillBorder.Background = darkTaskbar ? ThemePalette.B(195, 24, 28, 38) : ThemePalette.B(218, 244, 246, 250);
                _pillBorder.BorderBrush = darkTaskbar ? ThemePalette.B(54, 255, 255, 255) : ThemePalette.B(40, 0, 0, 0);
            }
        }

        public void UpdateMetrics(double downBps, double upBps, double cpuPct, double ramPct)
        {
            var s = AppSettings.Shared.Data;
            string upVal = SpeedFormatter.MenuBarValue(upBps, s.Unit, s.HideUnit);
            string downVal = SpeedFormatter.MenuBarValue(downBps, s.Unit, s.HideUnit);

            _upLabel.Visibility = s.ShowUpload ? Visibility.Visible : Visibility.Collapsed;
            _downLabel.Visibility = s.ShowDownload ? Visibility.Visible : Visibility.Collapsed;
            _upLabel.Text = s.HideArrows ? upVal : $"↑ {upVal}";
            _downLabel.Text = s.HideArrows ? downVal : $"↓ {downVal}";

            if (!s.ShowUpload && !s.ShowDownload && !s.ShowMenuCpu && !s.ShowMenuRam)
            {
                _downLabel.Visibility = Visibility.Visible;
                _downLabel.Text = "↑↓";
            }

            if (s.ShowMenuCpu)
            {
                _cpuLabel.Visibility = Visibility.Visible;
                string p = s.HideCpuRamPercent ? "" : "%";
                _cpuLabel.Text = s.HideCpuRamIcons ? $"{cpuPct:F0}{p}" : $"CPU {cpuPct:F0}{p}";
            }
            else _cpuLabel.Visibility = Visibility.Collapsed;

            if (s.ShowMenuRam)
            {
                _ramLabel.Visibility = Visibility.Visible;
                string p = s.HideCpuRamPercent ? "" : "%";
                _ramLabel.Text = s.HideCpuRamIcons ? $"{ramPct:F0}{p}" : $"RAM {ramPct:F0}{p}";
            }
            else _ramLabel.Visibility = Visibility.Collapsed;

            ApplyTaskbarColors();
        }

        public void SyncPositionToWin11Taskbar(bool forceTopmost)
        {
            if (_isDragging || !IsVisible) return;
            var s = AppSettings.Shared.Data;
            var src = PresentationSource.FromVisual(this);
            if (src?.CompositionTarget == null) return;
            var fromDev = src.CompositionTarget.TransformFromDevice;

            double myW = ActualWidth > 10 ? ActualWidth : 108;
            double myH = ActualHeight > 10 ? ActualHeight : 32;

            if (s.TaskbarAnchor == TaskbarAnchor.FreeDrag)
            {
                if (s.TaskbarFreeX.HasValue && s.TaskbarFreeY.HasValue)
                {
                    Left = s.TaskbarFreeX.Value;
                    Top = s.TaskbarFreeY.Value;
                }
                if (forceTopmost) Win11ShellHelper.ForceTopmost(new WindowInteropHelper(this).Handle);
                return;
            }

            IntPtr trayWnd = Win11ShellHelper.FindWindow("Shell_TrayWnd", null);
            if (trayWnd == IntPtr.Zero || !Win11ShellHelper.GetWindowRect(trayWnd, out var trayRect))
                return;

            var screenBounds = System.Windows.Forms.Screen.PrimaryScreen?.Bounds ?? new System.Drawing.Rectangle(0, 0, 1920, 1080);

            // Detect auto-hidden taskbar (slid off-screen)
            if (trayRect.Top >= screenBounds.Bottom - 4)
            {
                Opacity = 0;
                return;
            }
            Opacity = 1;

            double trayLeftDip = trayRect.Left * fromDev.M11;
            double trayTopDip = trayRect.Top * fromDev.M22;
            double trayRightDip = trayRect.Right * fromDev.M11;
            double trayHeightDip = (trayRect.Bottom - trayRect.Top) * fromDev.M22;

            double targetTop = trayTopDip + Math.Max(0, (trayHeightDip - myH) / 2.0);
            double targetLeft;

            if (s.TaskbarAnchor == TaskbarAnchor.LeftSide)
            {
                // Left corner of Windows 11 taskbar (great when taskbar icons are centered!)
                targetLeft = trayLeftDip + 12;
            }
            else
            {
                // Right beside TrayNotifyWnd (clock/system icons) — exact pixel geometry!
                IntPtr notifyWnd = Win11ShellHelper.FindWindowEx(trayWnd, IntPtr.Zero, "TrayNotifyWnd", null);
                if (notifyWnd != IntPtr.Zero && Win11ShellHelper.GetWindowRect(notifyWnd, out var notifyRect) && notifyRect.Left > trayRect.Left)
                {
                    double notifyLeftDip = notifyRect.Left * fromDev.M11;
                    targetLeft = notifyLeftDip - myW - 6;
                }
                else
                {
                    targetLeft = trayRightDip - myW - 190;
                }
            }

            targetLeft = Math.Max(trayLeftDip + 4, Math.Min(trayRightDip - myW - 4, targetLeft));
            if (Math.Abs(Left - targetLeft) > 0.5) Left = targetLeft;
            if (Math.Abs(Top - targetTop) > 0.5) Top = targetTop;

            if (forceTopmost)
            {
                var hwnd = new WindowInteropHelper(this).Handle;
                Win11ShellHelper.ForceTopmost(hwnd);
            }
        }

        private void GuardTick()
        {
            var s = AppSettings.Shared.Data;
            if (!s.ShowTaskbarStrip)
            {
                if (IsVisible) Hide();
                return;
            }

            if (s.HideTaskbarInFullscreen && Win11ShellHelper.IsFullscreenAppActive())
            {
                if (IsVisible) Hide();
                return;
            }

            if (!IsVisible) Show();
            SyncPositionToWin11Taskbar(forceTopmost: false);

            var hwnd = new WindowInteropHelper(this).Handle;
            if (hwnd != IntPtr.Zero && Win11ShellHelper.GetWindowRect(hwnd, out var myRect))
            {
                if (Win11ShellHelper.IsCoveredByOtherWindow(hwnd, myRect))
                {
                    Win11ShellHelper.ForceTopmost(hwnd);
                }
            }
        }
    }

    // MARK: - Borderless Fluent Glass Monitor HUD Popup

    public sealed class MonitorPopupWindow : Window
    {
        private readonly Border _outerCard;
        private readonly TextBlock _titleText;
        private readonly TextBlock _durationPill;
        private readonly StackPanel _headerActions;
        private readonly Border _tabStripBorder;
        private readonly Grid _tabGrid;
        private readonly RowDefinition _cardsRow;
        private readonly Border _leftCard, _rightCard;
        private readonly TextBlock _leftTitle, _leftValue, _leftSub;
        private readonly TextBlock _rightTitle, _rightValue, _rightSub;
        private readonly SparklineCanvas _leftChart, _rightChart;
        private readonly ScrollViewer _scrollViewer;
        private readonly StackPanel _rowsPanel;
        private readonly TextBlock _emptyLabel;
        private readonly TextBlock _footerLeft, _footerRight;

        private MonitorTab _selectedTab = MonitorTab.Network;
        private SessionMonitorSnapshot _snapshot = new();
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public event Action? TogglePinRequested;
        public event Action? ToggleWidgetRequested;
        public event Action? OpenSettingsRequested;
        public event Action? ResetSessionRequested;
        public event Action? HideRequested;
        public event Action<AppTarget>? QuickCloseAppRequested;
        public event Action<AppTarget>? BlockAppRequested;
        public event Action<string>? UnblockAppRequested;

        public MonitorPopupWindow()
        {
            Title = "Win11Netspeed Monitor";
            Width = 446;
            Height = 594;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ResizeMode = ResizeMode.NoResize;
            Topmost = AppSettings.Shared.Data.PinMonitorOnTop;

            var rootGrid = new Grid();
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(46) });   // Header
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(36) });   // Tabs
            _cardsRow = new RowDefinition { Height = new GridLength(116) };                   // Cards
            rootGrid.RowDefinitions.Add(_cardsRow);
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // List
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(30) });   // Footer

            // Row 0: Header (draggable)
            var header = new Grid { Margin = new Thickness(14, 10, 12, 4), Background = Brushes.Transparent };
            header.MouseLeftButtonDown += (_, e) => UiFactory.SafeDragMove(this, e);

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _titleText = new TextBlock { Text = "Win11Netspeed", FontSize = 14, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            _durationPill = new TextBlock { Text = "00:00", FontSize = 11, Margin = new Thickness(8, 2, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            titleRow.Children.Add(_titleText);
            titleRow.Children.Add(_durationPill);
            header.Children.Add(titleRow);

            _headerActions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            header.Children.Add(_headerActions);
            Grid.SetRow(header, 0);
            rootGrid.Children.Add(header);

            // Row 1: Segmented Tabs (Network, CPU, RAM, Battery, Fan, Blocked)
            _tabGrid = new Grid();
            for (int i = 0; i < 6; i++) _tabGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            _tabStripBorder = new Border
            {
                Margin = new Thickness(12, 2, 12, 4),
                CornerRadius = new CornerRadius(10),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(3),
                Child = _tabGrid
            };
            Grid.SetRow(_tabStripBorder, 1);
            rootGrid.Children.Add(_tabStripBorder);

            // Row 2: Dual Metric Cards
            var cardsGrid = new Grid { Margin = new Thickness(12, 4, 12, 6) };
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(8) });
            cardsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            (_leftCard, _leftTitle, _leftValue, _leftSub, _leftChart) = BuildMetricCard();
            (_rightCard, _rightTitle, _rightValue, _rightSub, _rightChart) = BuildMetricCard();
            Grid.SetColumn(_leftCard, 0);
            Grid.SetColumn(_rightCard, 2);
            cardsGrid.Children.Add(_leftCard);
            cardsGrid.Children.Add(_rightCard);
            Grid.SetRow(cardsGrid, 2);
            rootGrid.Children.Add(cardsGrid);

            // Row 3: Scrollable App List
            var listHost = new Grid { Margin = new Thickness(10, 0, 6, 2) };
            _rowsPanel = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 0, 2, 0) };
            _scrollViewer = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = _rowsPanel
            };
            _emptyLabel = new TextBlock
            {
                FontSize = 12,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Visibility = Visibility.Collapsed
            };
            listHost.Children.Add(_scrollViewer);
            listHost.Children.Add(_emptyLabel);
            Grid.SetRow(listHost, 3);
            rootGrid.Children.Add(listHost);

            // Row 4: Footer
            var footer = new Grid { Margin = new Thickness(14, 0, 14, 8) };
            _footerLeft = new TextBlock { FontSize = 11, VerticalAlignment = VerticalAlignment.Center };
            _footerRight = new TextBlock { FontSize = 10.5, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            footer.Children.Add(_footerLeft);
            footer.Children.Add(_footerRight);
            Grid.SetRow(footer, 4);
            rootGrid.Children.Add(footer);

            _outerCard = new Border
            {
                Margin = new Thickness(8),
                CornerRadius = new CornerRadius(16),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.35, Color = Colors.Black },
                Child = rootGrid
            };
            Content = _outerCard;

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: true);
            KeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; HideRequested?.Invoke(); } };
            Closing += (_, e) => { e.Cancel = true; HideRequested?.Invoke(); };
            ApplyThemeAndChrome();
        }

        private static (Border Card, TextBlock Title, TextBlock Value, TextBlock Sub, SparklineCanvas Chart) BuildMetricCard()
        {
            var g = new Grid();
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            g.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            var title = new TextBlock { FontSize = 10.5, FontWeight = FontWeights.Medium, TextTrimming = TextTrimming.CharacterEllipsis };
            var val = new TextBlock { FontSize = 16.5, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 1, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis };
            var sub = new TextBlock { FontSize = 10.5, Margin = new Thickness(0, 1, 0, 2), TextTrimming = TextTrimming.CharacterEllipsis };
            var chart = new SparklineCanvas { Height = 30, Margin = new Thickness(0, 2, 0, 0) };

            Grid.SetRow(title, 0); Grid.SetRow(val, 1); Grid.SetRow(sub, 2); Grid.SetRow(chart, 3);
            g.Children.Add(title); g.Children.Add(val); g.Children.Add(sub); g.Children.Add(chart);

            var card = new Border { CornerRadius = new CornerRadius(12), BorderThickness = new Thickness(1), Padding = new Thickness(10, 7, 10, 6), Child = g };
            return (card, title, val, sub, chart);
        }

        public void AnchorAboveTaskbarStrip(Window? strip)
        {
            var wa = SystemParameters.WorkArea;
            if (strip != null && strip.IsVisible)
            {
                double cx = strip.Left + strip.ActualWidth / 2.0;
                double left = Math.Clamp(cx - Width / 2.0, wa.Left + 6, wa.Right - Width - 6);
                double top = Math.Clamp(strip.Top - Height - 6, wa.Top + 6, wa.Bottom - Height - 6);
                Left = left;
                Top = top;
            }
            else
            {
                Left = wa.Right - Width - 12;
                Top = wa.Bottom - Height - 12;
            }
        }

        public void ApplyWindowLevel()
        {
            Topmost = AppSettings.Shared.Data.PinMonitorOnTop;
            RebuildHeaderButtons();
        }

        public void ApplyThemeAndChrome()
        {
            _pal = ThemePalette.Resolve(AppSettings.Shared.Data.Theme);
            _outerCard.Background = _pal.WindowBg;
            _outerCard.BorderBrush = _pal.BorderBrush;
            _titleText.Foreground = _pal.TextPrimary;
            _durationPill.Foreground = _pal.TextSecondary;
            _tabStripBorder.Background = _pal.CardBg;
            _tabStripBorder.BorderBrush = _pal.DividerBrush;
            _leftCard.Background = _pal.CardBg;
            _leftCard.BorderBrush = _pal.DividerBrush;
            _rightCard.Background = _pal.CardBg;
            _rightCard.BorderBrush = _pal.DividerBrush;
            _leftTitle.Foreground = _pal.TextSecondary;
            _leftValue.Foreground = _pal.TextPrimary;
            _leftSub.Foreground = _pal.TextSecondary;
            _rightTitle.Foreground = _pal.TextSecondary;
            _rightValue.Foreground = _pal.TextPrimary;
            _rightSub.Foreground = _pal.TextSecondary;
            _emptyLabel.Foreground = _pal.TextSecondary;
            _footerLeft.Foreground = _pal.TextSecondary;
            _footerRight.Foreground = _pal.TextTertiary;
            UiFactory.ApplyModernScrollBar(_scrollViewer, _pal);

            RebuildHeaderButtons();
            RebuildTabs();
            RenderSnapshot();
        }

        private void RebuildHeaderButtons()
        {
            _headerActions.Children.Clear();
            bool pinned = AppSettings.Shared.Data.PinMonitorOnTop;
            bool widgetOn = AppSettings.Shared.Data.ShowDesktopWidget;

            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconPin, L10n.S(L10nKey.PinMonitorTooltip), _pal,
                () => TogglePinRequested?.Invoke(), activeFg: pinned ? _pal.Accent : _pal.TextTertiary, hoverFg: _pal.Accent, iconSize: 13));
            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconWidget, L10n.S(L10nKey.WidgetTooltip), _pal,
                () => ToggleWidgetRequested?.Invoke(), activeFg: widgetOn ? _pal.Accent : _pal.TextSecondary, hoverFg: _pal.Accent, iconSize: 12.5));
            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconSettings, L10n.S(L10nKey.SettingsTooltip), _pal,
                () => OpenSettingsRequested?.Invoke(), hoverFg: _pal.Accent, iconSize: 13.5));
            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconRefresh, L10n.S(L10nKey.ResetTooltip), _pal,
                () => ResetSessionRequested?.Invoke(), hoverFg: _pal.Accent, iconSize: 13));
            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconMinimize, L10n.S(L10nKey.HidePopupTooltip), _pal,
                () => HideRequested?.Invoke(), hoverFg: _pal.TextPrimary, iconSize: 12));
            _headerActions.Children.Add(UiFactory.VectorIconButton(UiFactory.IconClose, L10n.S(L10nKey.CloseWindowTooltip), _pal,
                () => HideRequested?.Invoke(), hoverFg: _pal.Red, iconSize: 11.5));
        }

        private void RebuildTabs()
        {
            _tabGrid.Children.Clear();
            var items = new (MonitorTab Tab, L10nKey Key)[]
            {
                (MonitorTab.Network, L10nKey.TabNetwork),
                (MonitorTab.Cpu, L10nKey.TabCpu),
                (MonitorTab.Ram, L10nKey.TabRam),
                (MonitorTab.Battery, L10nKey.TabBattery),
                (MonitorTab.Fan, L10nKey.TabFan),
                (MonitorTab.Blocked, L10nKey.TabBlocked)
            };

            for (int i = 0; i < items.Length; i++)
            {
                var item = items[i];
                bool selected = item.Tab == _selectedTab;
                var tb = new TextBlock
                {
                    Text = L10n.S(item.Key),
                    FontSize = 11,
                    FontWeight = selected ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = selected ? _pal.Accent : _pal.TextSecondary,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                };
                var btn = new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = selected ? _pal.AccentSoft : Brushes.Transparent,
                    Cursor = Cursors.Hand,
                    Child = tb
                };
                btn.MouseLeftButtonUp += (_, _) =>
                {
                    _selectedTab = item.Tab;
                    RebuildTabs();
                    RenderSnapshot();
                };
                Grid.SetColumn(btn, i);
                _tabGrid.Children.Add(btn);
            }
        }

        public List<BlockedAppRecord>? PreviewBlockedOverride { get; set; }
        public FanTelemetrySnapshot? PreviewFanOverride { get; set; }

        public void SelectTab(MonitorTab tab)
        {
            _selectedTab = tab;
            RebuildTabs();
            RenderSnapshot();
        }

        public void UpdateSnapshot(SessionMonitorSnapshot snap)
        {
            _snapshot = snap;
            if (IsVisible) RenderSnapshot();
        }

        public void ForceUpdateSnapshot(SessionMonitorSnapshot snap)
        {
            _snapshot = snap;
            RenderSnapshot();
        }

        public void RenderSnapshot()
        {
            double elapsed = (DateTime.UtcNow - _snapshot.StartTime).TotalSeconds;
            string scope = AppSettings.Shared.Data.TrackingMode == TrackingMode.SinceAppLaunch
                ? L10n.S(L10nKey.SinceAppShort) : L10n.S(L10nKey.SincePopupShort);
            _durationPill.Text = $"{SpeedFormatter.Duration(elapsed)} · {scope}";
            _footerRight.Text = L10n.S(L10nKey.FooterLegend);

            _rowsPanel.Children.Clear();
            _cardsRow.Height = _selectedTab == MonitorTab.Blocked ? new GridLength(82) : new GridLength(116);
            _leftChart.Visibility = Visibility.Visible;
            _rightChart.Visibility = Visibility.Collapsed;

            switch (_selectedTab)
            {
                case MonitorTab.Network:
                    _leftTitle.Text = L10n.S(L10nKey.CurrentSpeed);
                    _leftValue.Text = $"↓ {SpeedFormatter.CompactRate(_snapshot.SystemDownBps)}";
                    _leftSub.Text = $"↑ {SpeedFormatter.CompactRate(_snapshot.SystemUpBps)}";
                    _leftChart.Update(_snapshot.NetSparkline, _pal.Accent.Color);

                    _rightTitle.Text = L10n.S(L10nKey.TotalTraffic);
                    _rightValue.Text = SpeedFormatter.DataSize(_snapshot.SessionTotalDownBytes + _snapshot.SessionTotalUpBytes);
                    _rightSub.Text = $"↓ {SpeedFormatter.DataSize(_snapshot.SessionTotalDownBytes)}  ↑ {SpeedFormatter.DataSize(_snapshot.SessionTotalUpBytes)}";

                    double maxNet = Math.Max(1.0, _snapshot.NetworkApps.FirstOrDefault()?.SessionTotalBytes ?? 1);
                    foreach (var app in _snapshot.NetworkApps.Take(40))
                    {
                        _rowsPanel.Children.Add(BuildAppRow(
                            app.Target,
                            $"{L10n.S(L10nKey.TotalPrefix)}: {SpeedFormatter.DataSize(app.SessionTotalBytes)} (↓{SpeedFormatter.DataSize(app.SessionDownBytes)} ↑{SpeedFormatter.DataSize(app.SessionUpBytes)})",
                            $"↓ {SpeedFormatter.CompactRate(app.LiveDownBps)}",
                            $"↑ {SpeedFormatter.CompactRate(app.LiveUpBps)}",
                            app.SessionTotalBytes / maxNet,
                            _pal.Accent));
                    }
                    _emptyLabel.Text = L10n.S(L10nKey.NoAppsYet);
                    _emptyLabel.Visibility = _snapshot.NetworkApps.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                    _footerLeft.Text = $"{L10n.S(L10nKey.Monitoring)} · {L10n.Format(L10nKey.AppsCount, _snapshot.NetworkApps.Count)}";
                    break;

                case MonitorTab.Cpu:
                    _leftTitle.Text = L10n.S(L10nKey.LiveCpu);
                    _leftValue.Text = $"{_snapshot.SystemCpuPercent:F1}%";
                    _leftSub.Text = $"{Environment.ProcessorCount} threads";
                    _leftChart.Update(_snapshot.CpuSparkline, _pal.Orange.Color, 100);

                    _rightTitle.Text = L10n.S(L10nKey.PeakCpu);
                    _rightValue.Text = $"{_snapshot.PeakSystemCpuPercent:F1}%";
                    _rightSub.Text = scope;

                    _rowsPanel.Children.Add(BuildKeepAwakeCard());

                    double maxCpu = Math.Max(1.0, _snapshot.CpuApps.FirstOrDefault()?.CurrentPercent ?? 1);
                    foreach (var app in _snapshot.CpuApps.Take(40))
                    {
                        _rowsPanel.Children.Add(BuildAppRow(
                            app.Target,
                            $"{L10n.S(L10nKey.PeakPrefix)}: {app.PeakPercent:F1}% · {app.Target.Pids.Count} proc",
                            $"{app.CurrentPercent:F1}%",
                            null,
                            app.CurrentPercent / maxCpu,
                            _pal.Orange));
                    }
                    _emptyLabel.Text = L10n.S(L10nKey.NoAppsYet);
                    _emptyLabel.Visibility = Visibility.Collapsed;
                    _footerLeft.Text = $"{L10n.S(L10nKey.Monitoring)} · {L10n.Format(L10nKey.AppsCount, _snapshot.CpuApps.Count)}";
                    break;

                case MonitorTab.Ram:
                    double ramPct = _snapshot.SystemRamUsedBytes * 100.0 / Math.Max(1UL, _snapshot.SystemRamTotalBytes);
                    _leftTitle.Text = L10n.S(L10nKey.LiveRam);
                    _leftValue.Text = $"{SpeedFormatter.DataSize(_snapshot.SystemRamUsedBytes)}";
                    _leftSub.Text = $"{ramPct:F0}% / {SpeedFormatter.DataSize(_snapshot.SystemRamTotalBytes)}";
                    _leftChart.Update(_snapshot.RamSparkline, _pal.Purple.Color, 100);

                    _rightTitle.Text = L10n.S(L10nKey.PeakRam);
                    _rightValue.Text = SpeedFormatter.DataSize(_snapshot.PeakSystemRamBytes);
                    _rightSub.Text = scope;

                    double maxRam = Math.Max(1.0, _snapshot.RamApps.FirstOrDefault()?.CurrentBytes ?? 1);
                    foreach (var app in _snapshot.RamApps.Take(40))
                    {
                        _rowsPanel.Children.Add(BuildAppRow(
                            app.Target,
                            $"{L10n.S(L10nKey.PeakPrefix)}: {SpeedFormatter.DataSize(app.PeakBytes)} · {app.Target.Pids.Count} proc",
                            SpeedFormatter.DataSize(app.CurrentBytes),
                            null,
                            app.CurrentBytes / maxRam,
                            _pal.Purple));
                    }
                    _emptyLabel.Text = L10n.S(L10nKey.NoAppsYet);
                    _emptyLabel.Visibility = _snapshot.RamApps.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                    _footerLeft.Text = $"{L10n.S(L10nKey.Monitoring)} · {L10n.Format(L10nKey.AppsCount, _snapshot.RamApps.Count)}";
                    break;

                case MonitorTab.Battery:
                    var bat = _snapshot.Battery;
                    _rightChart.Visibility = Visibility.Visible;

                    _leftTitle.Text = L10n.S(L10nKey.BatteryChart);
                    if (!bat.HasBattery)
                    {
                        _leftValue.Text = "AC 100%";
                        _leftSub.Text = L10n.S(L10nKey.AcPowerDesktop);
                    }
                    else
                    {
                        _leftValue.Text = $"{bat.Percent}%";
                        _leftSub.Text = bat.IsFullyCharged ? L10n.S(L10nKey.PluggedInFull)
                            : bat.IsCharging ? L10n.S(L10nKey.PluggedInCharging) : L10n.S(L10nKey.OnBattery);
                    }
                    _leftChart.Update(_snapshot.BatteryPercentHistory, _pal.Green.Color, 100);

                    _rightTitle.Text = L10n.S(L10nKey.ChargingPowerChart);
                    if (bat.HasBattery && Math.Abs(bat.PowerWatts) > 0.05)
                    {
                        string sign = bat.PowerWatts >= 0 ? "+" : "-";
                        _rightValue.Text = $"{sign}{Math.Abs(bat.PowerWatts):F1} W";
                        string va = bat.BatteryVoltageV > 1 ? $"{bat.BatteryVoltageV:F1}V · {Math.Abs(bat.BatteryAmps):F2}A" : "";
                        var lang = AppSettings.Shared.Language;
                        string fullPrefix = lang == AppLanguage.Vi ? "Đầy" : "Full";
                        string leftPrefix = lang == AppLanguage.Vi ? "Còn" : "Left";
                        string eta = bat.IsCharging && bat.MinutesToFull.HasValue
                            ? (string.IsNullOrEmpty(va)
                                ? $"{L10n.S(L10nKey.EstChargeTime)}: {SpeedFormatter.EtaMinutes(bat.MinutesToFull.Value, lang)}"
                                : $"{fullPrefix} {SpeedFormatter.EtaMinutes(bat.MinutesToFull.Value, lang)}")
                            : !bat.IsPluggedIn && bat.MinutesRemaining.HasValue
                                ? (string.IsNullOrEmpty(va)
                                    ? $"{L10n.S(L10nKey.EstUsageTime)}: {SpeedFormatter.EtaMinutes(bat.MinutesRemaining.Value, lang)}"
                                    : $"{leftPrefix} {SpeedFormatter.EtaMinutes(bat.MinutesRemaining.Value, lang)}")
                                : bat.HealthPercent.HasValue ? $"{L10n.S(L10nKey.BatteryHealth)}: {bat.HealthPercent}%" : "";
                        _rightSub.Text = string.IsNullOrEmpty(va) ? eta : (string.IsNullOrEmpty(eta) ? va : $"{va} · {eta}");
                    }
                    else
                    {
                        _rightValue.Text = bat.HasBattery ? "0.0 W" : "AC";
                        string health = bat.HealthPercent.HasValue ? $"{L10n.S(L10nKey.BatteryHealth)} {bat.HealthPercent}%" : "";
                        string cyc = bat.CycleCount.HasValue ? $" · {bat.CycleCount} {L10n.S(L10nKey.BatteryCycles)}" : "";
                        string tmp = bat.TemperatureC.HasValue ? $" · {bat.TemperatureC:F1}°C" : "";
                        _rightSub.Text = $"{health}{cyc}{tmp}".Trim(' ', '·');
                    }
                    _rightChart.Update(_snapshot.BatteryWattsHistory, bat.IsCharging ? _pal.Green.Color : _pal.Orange.Color);

                    double maxEn = Math.Max(1.0, _snapshot.EnergyApps.FirstOrDefault()?.EnergyImpact ?? 1);
                    foreach (var app in _snapshot.EnergyApps.Take(35))
                    {
                        _rowsPanel.Children.Add(BuildAppRow(
                            app.Target,
                            $"{L10n.S(L10nKey.EnergyImpact)} · CPU {app.CpuPercent:F1}%",
                            $"{app.EnergyImpact:F1}",
                            null,
                            app.EnergyImpact / maxEn,
                            _pal.Green));
                    }
                    _emptyLabel.Text = L10n.S(L10nKey.NoAppsYet);
                    _emptyLabel.Visibility = _snapshot.EnergyApps.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                    _footerLeft.Text = bat.HasBattery && bat.HealthPercent.HasValue
                        ? $"{L10n.S(L10nKey.BatteryHealth)}: {bat.HealthPercent}%{(bat.CycleCount.HasValue ? $" · {bat.CycleCount} {L10n.S(L10nKey.BatteryCycles)}" : "")}"
                        : L10n.Format(L10nKey.AppsCount, _snapshot.EnergyApps.Count);
                    break;

                case MonitorTab.Fan:
                    var fan = PreviewFanOverride ?? _snapshot.Fan;
                    var fd = AppSettings.Shared.Data;
                    _rightChart.Visibility = Visibility.Visible;

                    _leftTitle.Text = L10n.S(L10nKey.FanSpeedTitle);
                    if (fan.Fans.Count > 0)
                    {
                        var primary = fan.Fans[0];
                        _leftValue.Text = $"{primary.CurrentRpm:N0} RPM";
                        _leftSub.Text = fd.FanMode == FanControlMode.SystemAuto
                            ? $"{fan.Fans.Count} fan · {primary.Percent:F0}%"
                            : $"{primary.Percent:F0}% · Target {fan.TargetPercent:F0}%";
                    }
                    else
                    {
                        _leftValue.Text = fd.FanMode == FanControlMode.SystemAuto ? "Auto" : $"{fan.TargetPercent:F0}%";
                        _leftSub.Text = fd.FanMode == FanControlMode.Manual
                            ? L10n.S(L10nKey.FanModeManual)
                            : (fd.FanMode == FanControlMode.AutoTemp ? L10n.S(L10nKey.FanModeAutoTemp) : L10n.S(L10nKey.FanModeSystem));
                    }
                    _leftChart.Update(_snapshot.FanRpmHistory.Count >= 2 ? _snapshot.FanRpmHistory : new List<double> { 1200, 1200 }, _pal.Teal.Color);

                    _rightTitle.Text = L10n.S(L10nKey.CpuTempTitle);
                    _rightValue.Text = fan.CpuTempC.HasValue ? $"{fan.CpuTempC:F1} °C" : "-- °C";
                    _rightSub.Text = fd.FanMode == FanControlMode.AutoTemp
                        ? $"{fd.FanCurveMinTempC}°C → {fd.FanCurveMaxTempC}°C ({fd.FanCurveMinPercent}–{fd.FanCurveMaxPercent}%)"
                        : (fan.GpuTempC.HasValue ? $"GPU {fan.GpuTempC:F1} °C" : L10n.S(FanPresetLabelKey(fd.FanPreset)));
                    _rightChart.Update(_snapshot.CpuTempHistory.Count >= 2 ? _snapshot.CpuTempHistory : new List<double> { 40, 40 }, _pal.Orange.Color, 100);

                    foreach (var card in BuildFanControlBody(fan))
                        _rowsPanel.Children.Add(card);

                    _emptyLabel.Visibility = Visibility.Collapsed;
                    _footerLeft.Text = fan.SensorSource;
                    _footerRight.Text = AppSettings.Shared.Language == AppLanguage.Vi ? "Tự động lưu cài đặt" : "Settings auto-saved";
                    break;

                case MonitorTab.Blocked:
                    var blocked = PreviewBlockedOverride ?? AppNetworkBlocker.Shared.GetBlockedRecords();
                    _leftChart.Visibility = Visibility.Collapsed;
                    _rightChart.Visibility = Visibility.Collapsed;
                    _leftTitle.Text = L10n.S(L10nKey.TabBlocked);
                    _leftValue.Text = $"{blocked.Count}";
                    _leftSub.Text = "Windows Firewall (WFP)";

                    _rightTitle.Text = "Firewall Status";
                    _rightValue.Text = blocked.Count > 0 ? "Active" : "Idle";
                    _rightSub.Text = "Outbound + Inbound Block";

                    foreach (var rec in blocked)
                        _rowsPanel.Children.Add(BuildBlockedRow(rec));

                    _emptyLabel.Text = L10n.S(L10nKey.NoBlockedApps);
                    _emptyLabel.Visibility = blocked.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                    _footerLeft.Text = L10n.Format(L10nKey.BlockedCount, blocked.Count);
                    _footerRight.Text = "";
                    break;
            }
        }

        private Border BuildAppRow(AppTarget target, string subtitle, string primaryTop, string? primaryBottom, double frac, SolidColorBrush accent)
        {
            var grid = new Grid { Height = 48 };
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(84) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(56) });

            // Real exe icon or sleek rounded initials badge
            var avatar = UiFactory.AppAvatar(target.DisplayName, AppIconCache.GetIcon(target.ExePath), _pal, 24);
            Grid.SetColumn(avatar, 0);
            grid.Children.Add(avatar);

            // Name + subtitle + hairline progress bar
            var infoStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(2, 0, 4, 0) };
            infoStack.Children.Add(new TextBlock
            {
                Text = target.DisplayName,
                FontSize = 12.2,
                FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextPrimary,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            infoStack.Children.Add(new TextBlock
            {
                Text = subtitle,
                FontSize = 10.2,
                Foreground = _pal.TextSecondary,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            var barTrack = new Border { Height = 2.5, CornerRadius = new CornerRadius(1.2), Background = _pal.DividerBrush, Margin = new Thickness(0, 3, 0, 0) };
            var barFill = new Border
            {
                Height = 2.5,
                CornerRadius = new CornerRadius(1.2),
                Background = accent,
                HorizontalAlignment = HorizontalAlignment.Left,
                Width = Math.Max(4, Math.Clamp(frac, 0.02, 1.0) * 180)
            };
            barTrack.Child = barFill;
            infoStack.Children.Add(barTrack);
            Grid.SetColumn(infoStack, 1);
            grid.Children.Add(infoStack);

            // Right metrics
            var metricStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 0, 4, 0) };
            metricStack.Children.Add(new TextBlock { Text = primaryTop, FontSize = 11.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, HorizontalAlignment = HorizontalAlignment.Right });
            if (primaryBottom != null)
                metricStack.Children.Add(new TextBlock { Text = primaryBottom, FontSize = 10.2, Foreground = _pal.TextSecondary, HorizontalAlignment = HorizontalAlignment.Right });
            Grid.SetColumn(metricStack, 2);
            grid.Children.Add(metricStack);

            // Action buttons (Shield ONLY for critical Windows system processes!)
            var actPanel = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            if (target.IsProtectedSystem)
            {
                var shieldHost = new Border
                {
                    Width = 24, Height = 24,
                    ToolTip = L10n.S(L10nKey.ProtectedAppTooltip),
                    Margin = new Thickness(0, 0, 2, 0),
                    Child = UiFactory.VectorGlyph(UiFactory.IconShield, _pal.TextTertiary, size: 13, strokeThickness: 1.45)
                };
                actPanel.Children.Add(shieldHost);
            }
            else
            {
                if (target.CanBlock)
                {
                    bool blocked = AppNetworkBlocker.Shared.IsBlocked(target.Key);
                    actPanel.Children.Add(UiFactory.VectorIconButton(UiFactory.IconBlock, L10n.S(L10nKey.BlockAppTooltip), _pal,
                        () => BlockAppRequested?.Invoke(target),
                        activeFg: blocked ? _pal.Orange : _pal.TextTertiary,
                        hoverFg: _pal.Orange, size: 24, iconSize: 12.5));
                }
                if (target.CanClose)
                {
                    actPanel.Children.Add(UiFactory.VectorIconButton(UiFactory.IconClose, L10n.S(L10nKey.CloseAppTooltip), _pal,
                        () => QuickCloseAppRequested?.Invoke(target),
                        activeFg: _pal.TextTertiary, hoverFg: _pal.Red, size: 24, iconSize: 10.5));
                }
            }
            Grid.SetColumn(actPanel, 3);
            grid.Children.Add(actPanel);

            var row = new Border { CornerRadius = new CornerRadius(9), Padding = new Thickness(2, 0, 4, 0), Background = Brushes.Transparent, Child = grid };
            row.MouseEnter += (_, _) => row.Background = _pal.HoverBg;
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
            return row;
        }

        private Border BuildBlockedRow(BlockedAppRecord rec)
        {
            var grid = new Grid { Height = 48 };
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var avatar = UiFactory.AppAvatar(rec.DisplayName, AppIconCache.GetIcon(rec.ExePath), _pal, 24);
            Grid.SetColumn(avatar, 0);
            grid.Children.Add(avatar);

            var textStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(2, 0, 8, 0) };
            textStack.Children.Add(new TextBlock { Text = rec.DisplayName, FontSize = 12.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary, TextTrimming = TextTrimming.CharacterEllipsis });
            textStack.Children.Add(new TextBlock { Text = L10n.S(L10nKey.BlockedFirewallBadge), FontSize = 10.2, Foreground = _pal.Orange, TextTrimming = TextTrimming.CharacterEllipsis });
            Grid.SetColumn(textStack, 1);
            grid.Children.Add(textStack);

            var unblockBtn = UiFactory.PillButton(L10n.S(L10nKey.UnblockButton), _pal.Green, () => UnblockAppRequested?.Invoke(rec.Key));
            unblockBtn.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(unblockBtn, 2);
            grid.Children.Add(unblockBtn);

            var row = new Border { CornerRadius = new CornerRadius(9), Padding = new Thickness(4, 0, 8, 0), Background = Brushes.Transparent, Child = grid };
            row.MouseEnter += (_, _) => row.Background = _pal.HoverBg;
            row.MouseLeave += (_, _) => row.Background = Brushes.Transparent;
            return row;
        }

        private static L10nKey FanPresetLabelKey(FanPreset p) => p switch
        {
            FanPreset.System => L10nKey.FanPresetSystem,
            FanPreset.Silent => L10nKey.FanPresetSilent,
            FanPreset.Balanced => L10nKey.FanPresetBalanced,
            FanPreset.Performance => L10nKey.FanPresetPerformance,
            FanPreset.MaxCool => L10nKey.FanPresetMaxCool,
            _ => L10nKey.FanPresetCustom
        };

        private Border BuildKeepAwakeCard()
        {
            var mgr = KeepAwakeManager.Shared;
            bool isOn = mgr.IsActive;
            var activePreset = mgr.Preset;
            var lang = AppSettings.Shared.Language;

            var outer = new StackPanel { Orientation = Orientation.Vertical };

            // Top row: Sun icon + title + live countdown badge + pill toggle switch
            var topGrid = new Grid();
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var sunColor = isOn ? _pal.Orange.Color : _pal.TextSecondary.Color;
            var iconBadge = new Border
            {
                Width = 22, Height = 22, CornerRadius = new CornerRadius(6),
                Background = ThemePalette.B(isOn ? (byte)36 : (byte)18, sunColor.R, sunColor.G, sunColor.B),
                Margin = new Thickness(0, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = UiFactory.VectorGlyph(UiFactory.ShowcaseIconPath("Screen"), isOn ? _pal.Orange : _pal.TextSecondary, size: 12.5, strokeThickness: 1.5)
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
            var statusPill = new Border
            {
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Margin = new Thickness(7, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Background = isOn ? ThemePalette.B(34, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : _pal.HoverBg,
                Child = new TextBlock
                {
                    Text = mgr.StatusBadge(lang),
                    FontSize = 9.8, FontWeight = FontWeights.SemiBold,
                    Foreground = isOn ? _pal.Orange : _pal.TextTertiary
                }
            };
            titleStack.Children.Add(statusPill);
            Grid.SetColumn(titleStack, 1);
            topGrid.Children.Add(titleStack);

            var sw = UiFactory.ToggleSwitch(isOn, _pal, enabled =>
            {
                mgr.SetEnabled(enabled);
                RenderSnapshot();
            });
            sw.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(sw, 2);
            topGrid.Children.Add(sw);
            outer.Children.Add(topGrid);

            // Bottom row: 6 quick duration preset chips (15p, 30p, 1g, 2g, 4g, ∞)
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
                    CornerRadius = new CornerRadius(7),
                    Padding = new Thickness(0, 4, 0, 4),
                    Margin = new Thickness(i == 0 ? 0 : 4, 0, 0, 0),
                    Cursor = Cursors.Hand,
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
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                chip.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    mgr.SelectPresetAndActivate(p);
                    RenderSnapshot();
                };
                Grid.SetColumn(chip, i);
                presetGrid.Children.Add(chip);
            }
            outer.Children.Add(presetGrid);

            return new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = _pal.CardBg,
                BorderBrush = isOn ? ThemePalette.B(68, _pal.Orange.Color.R, _pal.Orange.Color.G, _pal.Orange.Color.B) : _pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(2, 0, 2, 6),
                Child = outer
            };
        }

        private List<UIElement> BuildFanControlBody(FanTelemetrySnapshot fan)
        {
            var items = new List<UIElement>();
            var d = AppSettings.Shared.Data;

            // 1. Quick Presets Card (5 built-in presets)
            items.Add(new TextBlock
            {
                Text = L10n.S(L10nKey.FanPresetsTitle),
                FontSize = 9.8, FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextTertiary, Margin = new Thickness(6, 2, 0, 4)
            });

            var presetGrid = new Grid();
            for (int i = 0; i < FanPresetSpec.BuiltIn.Length; i++)
                presetGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int i = 0; i < FanPresetSpec.BuiltIn.Length; i++)
            {
                var spec = FanPresetSpec.BuiltIn[i];
                bool sel = d.FanPreset == spec.Preset;
                var chip = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Padding = new Thickness(2, 6, 2, 6),
                    Margin = new Thickness(i == 0 ? 0 : 4, 0, 0, 0),
                    Cursor = Cursors.Hand,
                    Background = sel ? _pal.AccentSoft : _pal.HoverBg,
                    BorderBrush = sel ? ThemePalette.B(95, _pal.Accent.Color.R, _pal.Accent.Color.G, _pal.Accent.Color.B) : Brushes.Transparent,
                    BorderThickness = new Thickness(1),
                    Child = new TextBlock
                    {
                        Text = L10n.S(spec.NameKey),
                        FontSize = 10.2,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? _pal.Accent : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    }
                };
                chip.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    FanControlEngine.Shared.ApplyPreset(spec.Preset);
                    RenderSnapshot();
                };
                Grid.SetColumn(chip, i);
                presetGrid.Children.Add(chip);
            }
            items.Add(new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = _pal.CardBg,
                BorderBrush = _pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6),
                Margin = new Thickness(2, 0, 2, 8),
                Child = presetGrid
            });

            // 2. Control Mode Card (System / Manual Slider / Auto-Temp Curve)
            items.Add(new TextBlock
            {
                Text = L10n.S(L10nKey.FanControlModeTitle),
                FontSize = 9.8, FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextTertiary, Margin = new Thickness(6, 0, 0, 4)
            });

            var modeStack = new StackPanel { Orientation = Orientation.Vertical };
            var modeSeg = new Grid();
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
                    CornerRadius = new CornerRadius(7),
                    Padding = new Thickness(4, 5, 4, 5),
                    Margin = new Thickness(i == 0 ? 0 : 3, 0, 0, 0),
                    Cursor = Cursors.Hand,
                    Background = sel ? _pal.AccentSoft : Brushes.Transparent,
                    Child = new TextBlock
                    {
                        Text = L10n.S(m.Key),
                        FontSize = 11,
                        FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                        Foreground = sel ? _pal.Accent : _pal.TextSecondary,
                        HorizontalAlignment = HorizontalAlignment.Center
                    }
                };
                segBtn.MouseLeftButtonUp += (_, e) =>
                {
                    e.Handled = true;
                    FanControlEngine.Shared.SetMode(m.Mode);
                    RenderSnapshot();
                };
                Grid.SetColumn(segBtn, i);
                modeSeg.Children.Add(segBtn);
            }
            modeStack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = _pal.HoverBg,
                Padding = new Thickness(3),
                Child = modeSeg
            });

            if (d.FanMode == FanControlMode.Manual)
            {
                int pct = Math.Clamp(d.FanManualPercent, 0, 100);
                var hdr = new Grid { Margin = new Thickness(2, 9, 2, 5) };
                hdr.Children.Add(new TextBlock { Text = L10n.S(L10nKey.FanManualSpeedLabel), FontSize = 11.2, Foreground = _pal.TextSecondary });
                hdr.Children.Add(new TextBlock { Text = $"{pct}%", FontSize = 12, FontWeight = FontWeights.Bold, Foreground = _pal.Teal, HorizontalAlignment = HorizontalAlignment.Right });
                modeStack.Children.Add(hdr);

                // Interactive rounded pill slider track
                var sliderRow = new Grid { Margin = new Thickness(0, 0, 0, 2) };
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                sliderRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var minusBtn = BuildMiniStepButton("−", () => { FanControlEngine.Shared.SetManualPercent(pct - 5); RenderSnapshot(); });
                var plusBtn = BuildMiniStepButton("+", () => { FanControlEngine.Shared.SetManualPercent(pct + 5); RenderSnapshot(); });

                var trackHost = new Grid { Height = 22, Margin = new Thickness(8, 0, 8, 0), Cursor = Cursors.Hand, Background = Brushes.Transparent };
                var trackBg = new Border { Height = 6, CornerRadius = new CornerRadius(3), Background = _pal.DividerBrush, VerticalAlignment = VerticalAlignment.Center };
                var trackFill = new Border
                {
                    Height = 6, CornerRadius = new CornerRadius(3), Background = _pal.Teal,
                    HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center,
                    Width = Math.Max(6, 2.75 * pct)
                };
                trackHost.Children.Add(trackBg);
                trackHost.Children.Add(trackFill);
                trackHost.MouseLeftButtonDown += (_, e) =>
                {
                    double w = Math.Max(1, trackHost.ActualWidth);
                    int next = (int)Math.Round(Math.Clamp(e.GetPosition(trackHost).X / w, 0, 1) * 20) * 5;
                    FanControlEngine.Shared.SetManualPercent(next);
                    RenderSnapshot();
                };

                Grid.SetColumn(minusBtn, 0);
                Grid.SetColumn(trackHost, 1);
                Grid.SetColumn(plusBtn, 2);
                sliderRow.Children.Add(minusBtn);
                sliderRow.Children.Add(trackHost);
                sliderRow.Children.Add(plusBtn);
                modeStack.Children.Add(sliderRow);
            }
            else if (d.FanMode == FanControlMode.AutoTemp)
            {
                modeStack.Children.Add(BuildCurveStepperRow(
                    L10n.S(L10nKey.FanCurveStartLabel),
                    $"{d.FanCurveMinTempC}°C ({d.FanCurveMinPercent}%)",
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC - 2, d.FanCurveMaxTempC, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); },
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC + 2, d.FanCurveMaxTempC, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); }));

                modeStack.Children.Add(new Border { Height = 1, Background = _pal.DividerBrush, Margin = new Thickness(2, 4, 2, 4) });

                modeStack.Children.Add(BuildCurveStepperRow(
                    L10n.S(L10nKey.FanCurveMaxLabel),
                    $"{d.FanCurveMaxTempC}°C ({d.FanCurveMaxPercent}%)",
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC, d.FanCurveMaxTempC - 2, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); },
                    () => { FanControlEngine.Shared.SetCurveRange(d.FanCurveMinTempC, d.FanCurveMaxTempC + 2, d.FanCurveMinPercent, d.FanCurveMaxPercent); RenderSnapshot(); }));
            }
            else
            {
                modeStack.Children.Add(new TextBlock
                {
                    Text = AppSettings.Shared.Language == AppLanguage.Vi
                        ? "Hệ thống tự động quản lý tốc độ quạt theo đường cong nhiệt mặc định."
                        : "System firmware automatically manages fan speed.",
                    FontSize = 10.5, Foreground = _pal.TextSecondary,
                    TextWrapping = TextWrapping.Wrap, Margin = new Thickness(4, 8, 4, 2)
                });
            }

            items.Add(new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = _pal.CardBg,
                BorderBrush = _pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(2, 0, 2, 8),
                Child = modeStack
            });

            // 3. Per-Fan & Thermal Sensors Card
            items.Add(new TextBlock
            {
                Text = L10n.S(L10nKey.FanSensorsTitle),
                FontSize = 9.8, FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextTertiary, Margin = new Thickness(6, 0, 0, 4)
            });

            var sensorStack = new StackPanel { Orientation = Orientation.Vertical };
            if (fan.Fans.Count > 0)
            {
                for (int i = 0; i < fan.Fans.Count; i++)
                {
                    var f = fan.Fans[i];
                    var row = new StackPanel { Margin = new Thickness(2, i == 0 ? 0 : 6, 2, 0) };
                    var top = new Grid();
                    top.Children.Add(new TextBlock { Text = f.Name, FontSize = 11.5, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
                    top.Children.Add(new TextBlock { Text = $"{f.CurrentRpm:N0} RPM · {f.Percent:F0}%", FontSize = 11, Foreground = _pal.Teal, HorizontalAlignment = HorizontalAlignment.Right });
                    row.Children.Add(top);

                    var barTrack = new Border { Height = 3, CornerRadius = new CornerRadius(1.5), Background = _pal.DividerBrush, Margin = new Thickness(0, 4, 0, 0) };
                    barTrack.Child = new Border
                    {
                        Height = 3, CornerRadius = new CornerRadius(1.5), Background = _pal.Teal,
                        HorizontalAlignment = HorizontalAlignment.Left,
                        Width = Math.Max(6, 3.6 * f.Percent)
                    };
                    row.Children.Add(barTrack);
                    sensorStack.Children.Add(row);
                }
            }
            else
            {
                sensorStack.Children.Add(new TextBlock
                {
                    Text = L10n.S(L10nKey.FanPassiveNote),
                    FontSize = 10.5, Foreground = _pal.TextSecondary,
                    TextWrapping = TextWrapping.Wrap, Margin = new Thickness(2)
                });
            }

            items.Add(new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = _pal.CardBg,
                BorderBrush = _pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(2, 0, 2, 4),
                Child = sensorStack
            });

            return items;
        }

        private Border BuildMiniStepButton(string label, Action onClick)
        {
            var b = new Border
            {
                Width = 24, Height = 22, CornerRadius = new CornerRadius(6),
                Background = _pal.HoverBg, Cursor = Cursors.Hand,
                Child = new TextBlock
                {
                    Text = label, FontSize = 12, FontWeight = FontWeights.Bold,
                    Foreground = _pal.TextPrimary,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            b.MouseEnter += (_, _) => b.Background = _pal.AccentSoft;
            b.MouseLeave += (_, _) => b.Background = _pal.HoverBg;
            b.MouseLeftButtonUp += (_, e) => { e.Handled = true; onClick(); };
            return b;
        }

        private Grid BuildCurveStepperRow(string title, string valueText, Action onMinus, Action onPlus)
        {
            var g = new Grid { Margin = new Thickness(2, 6, 2, 2) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            g.Children.Add(new TextBlock { Text = title, FontSize = 11.2, Foreground = _pal.TextSecondary, VerticalAlignment = VerticalAlignment.Center });

            var right = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            right.Children.Add(BuildMiniStepButton("−", onMinus));
            right.Children.Add(new TextBlock
            {
                Text = valueText, FontSize = 11.2, FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextPrimary, Width = 78, TextAlignment = TextAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });
            right.Children.Add(BuildMiniStepButton("+", onPlus));
            Grid.SetColumn(right, 1);
            g.Children.Add(right);
            return g;
        }
    }

    // MARK: - Floating Fluent Desktop Widget

    public sealed class DesktopWidgetWindow : Window
    {
        private readonly Border _card;
        private readonly TextBlock _title, _closeBtn, _downText, _upText, _cpuText, _ramText, _batText;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public event Action? OpenMonitorRequested;
        public event Action? CloseWidgetRequested;

        public DesktopWidgetWindow()
        {
            Title = "Win11Netspeed Widget";
            Width = 264;
            Height = 148;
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

            var header = new Grid();
            _title = new TextBlock { Text = "Win11Netspeed", FontSize = 11.5, FontWeight = FontWeights.Bold };
            _closeBtn = new TextBlock { Text = "✕", FontSize = 11, HorizontalAlignment = HorizontalAlignment.Right, Cursor = Cursors.Hand };
            UiFactory.AttachClick(_closeBtn, () => CloseWidgetRequested?.Invoke());
            header.Children.Add(_title);
            header.Children.Add(_closeBtn);
            Grid.SetRow(header, 0);
            grid.Children.Add(header);

            var netStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            _downText = new TextBlock { Text = "↓ 0 KB/s", FontSize = 18, FontWeight = FontWeights.Bold };
            _upText = new TextBlock { Text = "↑ 0 KB/s", FontSize = 12, Margin = new Thickness(0, 1, 0, 0) };
            netStack.Children.Add(_downText);
            netStack.Children.Add(_upText);
            Grid.SetRow(netStack, 1);
            grid.Children.Add(netStack);

            var pills = new UniformGridCompat();
            _cpuText = new TextBlock { Text = "CPU 0%", FontSize = 10.8, FontWeight = FontWeights.SemiBold };
            _ramText = new TextBlock { Text = "RAM 0%", FontSize = 10.8, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center };
            _batText = new TextBlock { Text = "AC 100%", FontSize = 10.8, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Right };
            pills.SetItems(_cpuText, _ramText, _batText);
            Grid.SetRow(pills, 2);
            grid.Children.Add(pills);

            _card = new Border
            {
                Margin = new Thickness(6),
                CornerRadius = new CornerRadius(15),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 14, ShadowDepth = 3, Opacity = 0.3, Color = Colors.Black },
                Child = grid
            };
            Content = _card;

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.Handled) return;
                if (e.ClickCount == 2) { OpenMonitorRequested?.Invoke(); return; }
                if (UiFactory.SafeDragMove(this, e))
                {
                    AppSettings.Shared.Data.WidgetX = Left;
                    AppSettings.Shared.Data.WidgetY = Top;
                    AppSettings.Shared.Save();
                }
            };

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: true);
            RestorePosition();
            ApplyTheme();
        }

        private sealed class UniformGridCompat : Grid
        {
            public UniformGridCompat()
            {
                for (int i = 0; i < 3; i++) ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            }
            public void SetItems(UIElement a, UIElement b, UIElement c)
            {
                Grid.SetColumn(a, 0); Grid.SetColumn(b, 1); Grid.SetColumn(c, 2);
                Children.Add(a); Children.Add(b); Children.Add(c);
            }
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
            _card.Background = _pal.WindowBg;
            _card.BorderBrush = _pal.BorderBrush;
            _title.Foreground = _pal.TextSecondary;
            _closeBtn.Foreground = _pal.TextSecondary;
            _downText.Foreground = _pal.TextPrimary;
            _upText.Foreground = _pal.Accent;
            _cpuText.Foreground = _pal.Orange;
            _ramText.Foreground = _pal.Purple;
            _batText.Foreground = _pal.Green;
        }

        public void UpdateMetrics(SessionMonitorSnapshot snap)
        {
            _downText.Text = $"↓ {SpeedFormatter.CompactRate(snap.SystemDownBps)}";
            _upText.Text = $"↑ {SpeedFormatter.CompactRate(snap.SystemUpBps)}";
            _cpuText.Text = $"CPU {snap.SystemCpuPercent:F0}%";
            double ramPct = snap.SystemRamUsedBytes * 100.0 / Math.Max(1UL, snap.SystemRamTotalBytes);
            _ramText.Text = $"RAM {ramPct:F0}%";
            var b = snap.Battery;
            _batText.Text = b.HasBattery
                ? (Math.Abs(b.PowerWatts) > 0.2 ? $"{b.Percent}% · {Math.Abs(b.PowerWatts):F0}W" : $"{b.Percent}%")
                : "AC";
        }
    }

    // MARK: - Consolidated Fluent Settings Window (with Updater & trisanghy Showcase)

    public sealed class SettingsWindow : Window
    {
        private readonly Border _outerCard;
        private readonly StackPanel _contentStack;
        private readonly TextBlock _headerTitle;
        private readonly Border _closeBtnHost;
        private readonly ScrollViewer _scroll;
        private ThemePalette _pal = ThemePalette.Resolve(AppTheme.System);

        public event Action? SettingsChanged;
        public event Action? SamplingIntervalChanged;
        public event Action? TrackingModeChanged;
        public event Action? ClearLogNowRequested;
        public event Action? ThemeOrLanguageChanged;
        public event Action? MonitorPinChanged;
        public event Action? WidgetChanged;

        public SettingsWindow()
        {
            Title = "Win11Netspeed Settings";
            Width = 458;
            Height = 650;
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
            header.MouseLeftButtonDown += (_, e) => UiFactory.SafeDragMove(this, e);
            _headerTitle = new TextBlock { Text = L10n.S(L10nKey.Settings), FontSize = 14.5, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
            _closeBtnHost = new Border { HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            header.Children.Add(_headerTitle);
            header.Children.Add(_closeBtnHost);
            Grid.SetRow(header, 0);
            grid.Children.Add(header);

            _contentStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14, 2, 6, 14) };
            _scroll = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = _contentStack
            };
            Grid.SetRow(_scroll, 1);
            grid.Children.Add(_scroll);

            _outerCard = new Border
            {
                Margin = new Thickness(8),
                CornerRadius = new CornerRadius(16),
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.35, Color = Colors.Black },
                Child = grid
            };
            Content = _outerCard;

            SourceInitialized += (_, _) => Win11ShellHelper.ApplyWin11Dwm(this, _pal.IsDark, toolWindow: false);
            KeyDown += (_, e) => { if (e.Key == Key.Escape) { e.Handled = true; Hide(); } };
            Closing += (_, e) => { e.Cancel = true; Hide(); };

            RebuildControls();
        }

        private UIElement BuildTaskbarColorRow(AppSettingsData s, bool isVi)
        {
            var g = new Grid { Margin = new Thickness(12, 7, 12, 7) };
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
                        Height = 20, Padding = new Thickness(6, 0, 6, 0), Margin = new Thickness(0, 0, 4, 0),
                        CornerRadius = new CornerRadius(10), Cursor = Cursors.Hand, ToolTip = p.Tip,
                        Background = active ? _pal.Accent : _pal.HoverBg,
                        BorderBrush = active ? _pal.Accent : _pal.BorderBrush, BorderThickness = new Thickness(1),
                        Child = new TextBlock { Text = "Auto", FontSize = 10.0, FontWeight = FontWeights.SemiBold, Foreground = active ? Brushes.White : _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center }
                    };
                }
                else
                {
                    chip = new Border
                    {
                        Width = 17, Height = 17, Margin = new Thickness(0, 0, 4, 0),
                        CornerRadius = new CornerRadius(8.5), Cursor = Cursors.Hand, ToolTip = p.Tip,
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

        public void RebuildControls()
        {
            double savedOffset = _scroll.VerticalOffset;
            var s = AppSettings.Shared.Data;
            bool isVi = AppSettings.Shared.Language == AppLanguage.Vi;
            _pal = ThemePalette.Resolve(s.Theme);
            _outerCard.Background = _pal.WindowBg;
            _outerCard.BorderBrush = _pal.BorderBrush;
            _headerTitle.Text = L10n.S(L10nKey.Settings);
            _headerTitle.Foreground = _pal.TextPrimary;
            _closeBtnHost.Child = UiFactory.VectorIconButton(UiFactory.IconClose, L10n.S(L10nKey.CloseWindowTooltip), _pal, () => Hide(), hoverFg: _pal.Red, iconSize: 11.5);
            UiFactory.ApplyModernScrollBar(_scroll, _pal);

            _contentStack.Children.Clear();

            // Section 1: Windows 11 Taskbar & Speed Bar
            double[] fontSizes = { 9.0, 10.0, 11.0, 12.0, 13.0, 14.0 };
            int fsIdx = Math.Max(0, Array.FindIndex(fontSizes, x => Math.Abs(x - s.TaskbarFontSize) < 0.4));
            AddSectionHeader(L10n.S(L10nKey.SectionStatusBar));
            AddCard(new UIElement[]
            {
                ToggleRow(L10n.S(L10nKey.ShowTaskbarStrip), s.ShowTaskbarStrip, v => { s.ShowTaskbarStrip = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(isVi ? "Bỏ viền & khung nền trên Taskbar" : "Borderless Taskbar Strip (Hide Frame)", s.TaskbarHideBorder, v => { s.TaskbarHideBorder = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(isVi ? "Cỡ chữ trên Taskbar" : "Taskbar Font Size", fontSizes.Select(x => $"{x:0} pt").ToArray(), fsIdx,
                    idx => { s.TaskbarFontSize = fontSizes[idx]; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                BuildTaskbarColorRow(s, isVi),
                ComboRow(L10n.S(L10nKey.TaskbarPositionLabel),
                    new[] { L10n.S(L10nKey.AnchorNextToTray), L10n.S(L10nKey.AnchorLeftSide), L10n.S(L10nKey.AnchorFreeDrag) },
                    (int)s.TaskbarAnchor,
                    idx => { s.TaskbarAnchor = (TaskbarAnchor)idx; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideInFullscreen), s.HideTaskbarInFullscreen, v => { s.HideTaskbarInFullscreen = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowUpload), s.ShowUpload, v => { s.ShowUpload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowDownload), s.ShowDownload, v => { s.ShowDownload = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideArrows), s.HideArrows, v => { s.HideArrows = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideUnit), s.HideUnit, v => { s.HideUnit = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.UnitLabel), new[] { "Mbps", "MB/s" }, s.Unit == SpeedUnit.Mbps ? 0 : 1,
                    idx => { s.Unit = idx == 0 ? SpeedUnit.Mbps : SpeedUnit.MBs; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuCpu), s.ShowMenuCpu, v => { s.ShowMenuCpu = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.ShowMenuRam), s.ShowMenuRam, v => { s.ShowMenuRam = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideCpuRamIcons), s.HideCpuRamIcons, v => { s.HideCpuRamIcons = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.HideCpuRamPercent), s.HideCpuRamPercent, v => { s.HideCpuRamPercent = v; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); })
            });

            // Section 2: Tracking & Logs
            AddSectionHeader(L10n.S(L10nKey.SectionTrackingLog));
            int intIdx = Array.FindIndex(AppSettings.SupportedIntervals, x => Math.Abs(x - s.SamplingInterval) < 0.05);
            if (intIdx < 0) intIdx = 1;
            var rets = Enum.GetValues<LogRetention>();
            int retIdx = Array.IndexOf(rets, s.LogRetention);
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.SamplingInterval),
                    AppSettings.SupportedIntervals.Select(x => $"{x:0.#}s").ToArray(), intIdx,
                    idx => { s.SamplingInterval = AppSettings.SupportedIntervals[idx]; AppSettings.Shared.Save(); SamplingIntervalChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.TrackingScope),
                    new[] { L10n.S(L10nKey.SincePopupShort), L10n.S(L10nKey.SinceAppShort) },
                    s.TrackingMode == TrackingMode.SincePopupOpen ? 0 : 1,
                    idx => { s.TrackingMode = idx == 0 ? TrackingMode.SincePopupOpen : TrackingMode.SinceAppLaunch; AppSettings.Shared.Save(); TrackingModeChanged?.Invoke(); }),
                ComboRow(L10n.S(L10nKey.LogAutoClear),
                    rets.Select(r => L10n.S(r.LabelKey())).ToArray(), Math.Max(0, retIdx),
                    idx => { s.LogRetention = rets[idx]; AppSettings.Shared.Save(); SettingsChanged?.Invoke(); }),
                ActionRow(L10n.S(L10nKey.ClearLogNow), L10n.S(L10nKey.ClearLogNow), _pal.Red, () => ClearLogNowRequested?.Invoke())
            });

            // Section 3: Appearance & Window
            AddSectionHeader(L10n.S(L10nKey.SectionAppearance));
            var themes = Enum.GetValues<AppTheme>();
            var langs = Enum.GetValues<AppLanguage>();
            AddCard(new UIElement[]
            {
                ComboRow(L10n.S(L10nKey.ThemeLabel),
                    themes.Select(t => L10n.S(ThemePalette.ThemeLabelKey(t))).ToArray(),
                    Math.Max(0, Array.IndexOf(themes, s.Theme)),
                    idx => { s.Theme = themes[idx]; AppSettings.Shared.Save(); ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ComboRow(L10n.S(L10nKey.LanguageLabel),
                    langs.Select(l => l.NativeName()).ToArray(),
                    Math.Max(0, Array.IndexOf(langs, AppSettings.Shared.Language)),
                    idx => { AppSettings.Shared.Language = langs[idx]; ThemeOrLanguageChanged?.Invoke(); RebuildControls(); }),
                ToggleRow(L10n.S(L10nKey.LaunchAtStartup), AppSettings.Shared.LaunchAtStartup, v => AppSettings.Shared.LaunchAtStartup = v),
                ToggleRow(L10n.S(L10nKey.PinMonitorOnTop), s.PinMonitorOnTop, v => { s.PinMonitorOnTop = v; AppSettings.Shared.Save(); MonitorPinChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.DesktopWidget), s.ShowDesktopWidget, v => { s.ShowDesktopWidget = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); }),
                ToggleRow(L10n.S(L10nKey.PinWidgetOnTop), s.PinDesktopWidgetOnTop, v => { s.PinDesktopWidgetOnTop = v; AppSettings.Shared.Save(); WidgetChanged?.Invoke(); })
            });

            // Section 3.5: Global Hotkeys (System Override)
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
                    isVi ? "Bật / Tắt Giữ sáng màn hình" : "Toggle Keep Screen Awake",
                    s.HotkeyToggleAwake ?? HotkeyBinding.DefaultToggleAwake,
                    HotkeyBinding.DefaultToggleAwake,
                    _pal,
                    next => { s.HotkeyToggleAwake = next; AppSettings.Shared.Save(); })
            });

            // Section 4: Verified Updater & Credits
            AddSectionHeader(L10n.S(L10nKey.SectionUpdateAbout));
            AddCard(new UIElement[] { BuildUpdaterRow(), BuildCreditsRow() });

            // Section 5: More Apps by trisanghy
            AddSectionHeader(L10n.S(L10nKey.SectionMoreApps));
            AddCard(ShowcaseApp.Catalog.Select(BuildShowcaseRow).ToArray());

            _scroll.ScrollToVerticalOffset(savedOffset);
        }

        private void AddSectionHeader(string title)
        {
            _contentStack.Children.Add(new TextBlock
            {
                Text = title,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = _pal.TextTertiary,
                Margin = new Thickness(4, 8, 0, 4)
            });
        }

        private void AddCard(UIElement[] rows)
        {
            var stack = new StackPanel { Orientation = Orientation.Vertical };
            for (int i = 0; i < rows.Length; i++)
            {
                stack.Children.Add(rows[i]);
                if (i < rows.Length - 1)
                    stack.Children.Add(new Border { Height = 1, Background = _pal.DividerBrush, Margin = new Thickness(12, 0, 12, 0) });
            }
            _contentStack.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(12),
                Background = _pal.CardBg,
                BorderBrush = _pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(0, 2, 0, 2),
                Child = stack
            });
        }

        private UIElement ToggleRow(string label, bool isOn, Action<bool> onChanged)
        {
            var g = new Grid { Height = 36, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 12, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var sw = UiFactory.ToggleSwitch(isOn, _pal, onChanged);
            sw.HorizontalAlignment = HorizontalAlignment.Right;
            sw.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(sw);
            return g;
        }

        private UIElement ComboRow(string label, string[] options, int selectedIdx, Action<int> onChanged)
        {
            var g = new Grid { Height = 38, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 12, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var dd = UiFactory.ModernDropdown(options, selectedIdx, _pal, onChanged, width: 168);
            dd.HorizontalAlignment = HorizontalAlignment.Right;
            dd.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(dd);
            return g;
        }

        private UIElement ActionRow(string label, string btnText, Brush accent, Action onClick)
        {
            var g = new Grid { Height = 38, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = label, FontSize = 12, Foreground = _pal.TextPrimary, VerticalAlignment = VerticalAlignment.Center });
            var btn = UiFactory.PillButton(btnText, accent, onClick);
            btn.HorizontalAlignment = HorizontalAlignment.Right;
            btn.VerticalAlignment = VerticalAlignment.Center;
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
                _ => $"Win11Netspeed {L10n.S(L10nKey.CurrentVersionLabel)} v{AppUpdater.CurrentVersion}"
            };

            string btnText = u.Phase == UpdatePhase.Available ? L10n.S(L10nKey.UpdateNowBtn) : L10n.S(L10nKey.CheckUpdateBtn);
            Brush btnAccent = u.Phase == UpdatePhase.Available ? _pal.Green : _pal.Accent;

            var g = new Grid { Height = 48, Margin = new Thickness(12, 0, 12, 0) };
            var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            left.Children.Add(new TextBlock { Text = $"Win11Netspeed v{AppUpdater.CurrentVersion}", FontSize = 12.2, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            left.Children.Add(new TextBlock { Text = statusText, FontSize = 10.5, Foreground = u.Phase == UpdatePhase.Available ? _pal.Green : _pal.TextSecondary });
            g.Children.Add(left);

            var btn = UiFactory.PillButton(btnText, btnAccent, () =>
            {
                if (u.Phase == UpdatePhase.Available && u.AvailableRelease != null)
                    u.DownloadAndInstall(u.AvailableRelease);
                else if (u.Phase != UpdatePhase.Checking && u.Phase != UpdatePhase.Downloading && u.Phase != UpdatePhase.Installing)
                    u.CheckForUpdates();
            }, filled: u.Phase == UpdatePhase.Available);
            btn.HorizontalAlignment = HorizontalAlignment.Right;
            btn.VerticalAlignment = VerticalAlignment.Center;
            g.Children.Add(btn);
            return g;
        }

        private UIElement BuildCreditsRow()
        {
            var g = new Grid { Height = 40, Margin = new Thickness(12, 0, 12, 0) };
            g.Children.Add(new TextBlock { Text = L10n.S(L10nKey.DevelopedBy), FontSize = 12, FontWeight = FontWeights.Medium, Foreground = _pal.TextSecondary, VerticalAlignment = VerticalAlignment.Center });

            var btns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            var site = UiFactory.PillButton("Website", _pal.Accent, () => UiFactory.OpenUrl("https://trisanghy.github.io"));
            site.Margin = new Thickness(0, 0, 6, 0);
            var gh = UiFactory.PillButton("GitHub", _pal.TextSecondary, () => UiFactory.OpenUrl("https://github.com/trisanghy"));
            btns.Children.Add(site);
            btns.Children.Add(gh);
            g.Children.Add(btns);
            return g;
        }

        private UIElement BuildShowcaseRow(ShowcaseApp item)
        {
            var accent = UiFactory.BrushFromHex(item.AccentHex);
            var g = new Grid { Height = 46, Margin = new Thickness(10, 0, 12, 0) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(34) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var ac = accent.Color;
            bool fillIcon = item.Name.Contains("Media", StringComparison.OrdinalIgnoreCase);
            var iconBox = new Border
            {
                Width = 26, Height = 26, CornerRadius = new CornerRadius(7),
                Background = ThemePalette.B(_pal.IsDark ? (byte)36 : (byte)24, ac.R, ac.G, ac.B),
                BorderBrush = ThemePalette.B(_pal.IsDark ? (byte)58 : (byte)42, ac.R, ac.G, ac.B),
                BorderThickness = new Thickness(1),
                Child = UiFactory.VectorGlyph(UiFactory.ShowcaseIconPath(item.Name), accent, size: 13.5, strokeThickness: 1.45, fill: fillIcon)
            };
            Grid.SetColumn(iconBox, 0);
            g.Children.Add(iconBox);

            var txt = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 8, 0) };
            txt.Children.Add(new TextBlock { Text = item.Name, FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = _pal.TextPrimary });
            txt.Children.Add(new TextBlock { Text = item.Subtitle(), FontSize = 10.2, Foreground = _pal.TextSecondary, TextTrimming = TextTrimming.CharacterEllipsis });
            Grid.SetColumn(txt, 1);
            g.Children.Add(txt);

            var openBtn = UiFactory.PillButton(L10n.S(L10nKey.OpenLinkBtn), accent, () => UiFactory.OpenUrl(item.Url));
            openBtn.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(openBtn, 2);
            g.Children.Add(openBtn);
            return g;
        }
    }
}
