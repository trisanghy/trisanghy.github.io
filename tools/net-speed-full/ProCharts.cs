using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;

namespace Win11NetspeedFull
{
    public sealed class ChartSeries
    {
        public string Label { get; init; } = "";
        public string Unit { get; init; } = "";
        public Color Color { get; init; } = Color.FromRgb(59, 130, 246);
        public IReadOnlyList<double> Values { get; init; } = Array.Empty<double>();
        public bool FillArea { get; init; } = true;
    }

    /// Upgraded Pro Spline Chart: smooth Catmull-Rom Cubic Bezier curves, multi-series overlay,
    /// subtle horizontal gridlines, Min/Avg/Peak readout, glow stroke, and interactive mouse hover tooltip!
    public sealed class ProChartCanvas : Grid
    {
        private readonly Canvas _drawCanvas;
        private readonly Border _tooltipBorder;
        private readonly TextBlock _tooltipText;
        private readonly Line _crosshair;
        private readonly TextBlock _statsFooter;

        private List<ChartSeries> _series = new();
        private double? _fixedMax;
        private bool _isDark = true;
        private double? _hoverX;

        public ProChartCanvas()
        {
            ClipToBounds = true;
            Background = Brushes.Transparent;

            _drawCanvas = new Canvas { ClipToBounds = true, IsHitTestVisible = false };
            _crosshair = new Line
            {
                StrokeThickness = 1,
                StrokeDashArray = new DoubleCollection { 2, 2 },
                Visibility = Visibility.Collapsed,
                IsHitTestVisible = false
            };

            _tooltipText = new TextBlock { FontSize = 9.5, FontWeight = FontWeights.SemiBold };
            _tooltipBorder = new Border
            {
                CornerRadius = new CornerRadius(5),
                Padding = new Thickness(6, 2, 6, 2),
                BorderThickness = new Thickness(1),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top,
                Visibility = Visibility.Collapsed,
                IsHitTestVisible = false,
                Child = _tooltipText
            };

            _statsFooter = new TextBlock
            {
                FontSize = 9.0,
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0, 0, 2, 0),
                IsHitTestVisible = false
            };

            Children.Add(_drawCanvas);
            Children.Add(_crosshair);
            Children.Add(_statsFooter);
            Children.Add(_tooltipBorder);

            SizeChanged += (_, _) => Redraw();
            MouseMove += (_, e) => { _hoverX = e.GetPosition(this).X; UpdateHoverOverlay(); };
            MouseLeave += (_, _) => { _hoverX = null; _crosshair.Visibility = Visibility.Collapsed; _tooltipBorder.Visibility = Visibility.Collapsed; };
        }

        public void SetSeries(bool isDark, double? fixedMax, params ChartSeries[] series)
        {
            _isDark = isDark;
            _fixedMax = fixedMax;
            _series = series.ToList();
            Redraw();
        }

        private void Redraw()
        {
            _drawCanvas.Children.Clear();
            double w = ActualWidth > 0 ? ActualWidth : Width;
            double h = ActualHeight > 0 ? ActualHeight : Height;
            if (double.IsNaN(w) || double.IsNaN(h) || w < 24 || h < 18 || _series.Count == 0) return;

            double topPad = 12;
            double botPad = 3;
            double plotH = Math.Max(8, h - topPad - botPad);

            // Subtle horizontal gridlines (3 lines)
            var gridBrush = new SolidColorBrush(_isDark ? Color.FromArgb(24, 255, 255, 255) : Color.FromArgb(22, 15, 23, 42));
            gridBrush.Freeze();
            for (int g = 0; g <= 2; g++)
            {
                double gy = topPad + plotH * (g / 2.0);
                _drawCanvas.Children.Add(new Line { X1 = 0, X2 = w, Y1 = gy, Y2 = gy, Stroke = gridBrush, StrokeThickness = 0.7 });
            }

            double maxVal = _fixedMax ?? Math.Max(1.0, _series.SelectMany(s => s.Values).DefaultIfEmpty(0).Max() * 1.15);

            // Stats summary for primary series (Min / Avg / Peak)
            var primary = _series[0];
            if (primary.Values.Count > 0)
            {
                double avg = primary.Values.Average();
                double peak = primary.Values.Max();
                string u = primary.Unit;
                _statsFooter.Text = $"Avg {avg:0.#}{u} · Peak {peak:0.#}{u}";
                _statsFooter.Foreground = new SolidColorBrush(_isDark ? Color.FromArgb(165, 203, 213, 225) : Color.FromArgb(180, 71, 85, 105));
            }
            else
            {
                _statsFooter.Text = "";
            }

            // Draw each series as smooth Catmull-Rom Cubic Bezier Spline + Multi-stop Area Fill
            foreach (var s in _series)
            {
                if (s.Values.Count < 2) continue;
                int n = s.Values.Count;
                double stepX = w / (n - 1);
                var pts = new Point[n];
                for (int i = 0; i < n; i++)
                {
                    double norm = RuntimeCompat.Clamp(s.Values[i] / maxVal, 0, 1);
                    pts[i] = new Point(i * stepX, topPad + plotH * (1.0 - norm));
                }

                var strokeGeo = BuildSmoothSplineGeometry(pts, closeToBottom: false, bottomY: topPad + plotH);

                if (s.FillArea)
                {
                    var fillGeo = BuildSmoothSplineGeometry(pts, closeToBottom: true, bottomY: topPad + plotH);
                    var areaBrush = new LinearGradientBrush
                    {
                        StartPoint = new Point(0, 0),
                        EndPoint = new Point(0, 1),
                        GradientStops = new GradientStopCollection
                        {
                            new GradientStop(Color.FromArgb(105, s.Color.R, s.Color.G, s.Color.B), 0.0),
                            new GradientStop(Color.FromArgb(36, s.Color.R, s.Color.G, s.Color.B), 0.65),
                            new GradientStop(Color.FromArgb(2, s.Color.R, s.Color.G, s.Color.B), 1.0)
                        }
                    };
                    areaBrush.Freeze();
                    _drawCanvas.Children.Add(new System.Windows.Shapes.Path { Data = fillGeo, Fill = areaBrush });
                }

                // Soft glow under-stroke + crisp main curve
                var glowBrush = new SolidColorBrush(Color.FromArgb(75, s.Color.R, s.Color.G, s.Color.B));
                glowBrush.Freeze();
                _drawCanvas.Children.Add(new System.Windows.Shapes.Path
                {
                    Data = strokeGeo,
                    Stroke = glowBrush,
                    StrokeThickness = 3.8,
                    StrokeLineJoin = PenLineJoin.Round
                });

                var lineBrush = new SolidColorBrush(s.Color);
                lineBrush.Freeze();
                _drawCanvas.Children.Add(new System.Windows.Shapes.Path
                {
                    Data = strokeGeo,
                    Stroke = lineBrush,
                    StrokeThickness = 1.9,
                    StrokeLineJoin = PenLineJoin.Round
                });

                // Live endpoint glowing dot
                var last = pts[^1];
                var dot = new Ellipse { Width = 5.5, Height = 5.5, Fill = lineBrush };
                Canvas.SetLeft(dot, last.X - 2.75);
                Canvas.SetTop(dot, last.Y - 2.75);
                _drawCanvas.Children.Add(dot);
            }

            if (_hoverX.HasValue) UpdateHoverOverlay();
        }

        private static StreamGeometry BuildSmoothSplineGeometry(Point[] pts, bool closeToBottom, double bottomY)
        {
            var geo = new StreamGeometry();
            using var ctx = geo.Open();
            ctx.BeginFigure(closeToBottom ? new Point(pts[0].X, bottomY) : pts[0], isFilled: closeToBottom, isClosed: closeToBottom);
            if (closeToBottom) ctx.LineTo(pts[0], isStroked: false, isSmoothJoin: false);

            // Catmull-Rom to Cubic Bezier conversion (tension = 0.22 for ultra-clean curves with zero overshoot)
            const double t = 0.22;
            for (int i = 0; i < pts.Length - 1; i++)
            {
                Point p0 = i > 0 ? pts[i - 1] : pts[i];
                Point p1 = pts[i];
                Point p2 = pts[i + 1];
                Point p3 = i + 2 < pts.Length ? pts[i + 2] : pts[i + 1];

                Point cp1 = new(p1.X + (p2.X - p0.X) * t, RuntimeCompat.Clamp(p1.Y + (p2.Y - p0.Y) * t, 2, bottomY));
                Point cp2 = new(p2.X - (p3.X - p1.X) * t, RuntimeCompat.Clamp(p2.Y - (p3.Y - p1.Y) * t, 2, bottomY));
                ctx.BezierTo(cp1, cp2, p2, isStroked: !closeToBottom, isSmoothJoin: true);
            }

            if (closeToBottom)
                ctx.LineTo(new Point(pts[^1].X, bottomY), isStroked: false, isSmoothJoin: false);

            geo.Freeze();
            return geo;
        }

        private void UpdateHoverOverlay()
        {
            double w = ActualWidth, h = ActualHeight;
            if (!_hoverX.HasValue || w < 24 || h < 18 || _series.Count == 0 || _series[0].Values.Count < 2) return;

            double x = RuntimeCompat.Clamp(_hoverX.Value, 0, w);
            int n = _series[0].Values.Count;
            int idx = (int)RuntimeCompat.Clamp(Math.Round((x / w) * (n - 1)), 0, n - 1);

            _crosshair.X1 = _crosshair.X2 = x;
            _crosshair.Y1 = 12;
            _crosshair.Y2 = h - 2;
            _crosshair.Stroke = new SolidColorBrush(_isDark ? Color.FromArgb(140, 255, 255, 255) : Color.FromArgb(140, 15, 23, 42));
            _crosshair.Visibility = Visibility.Visible;

            var parts = new List<string>();
            foreach (var s in _series)
            {
                if (idx < s.Values.Count)
                    parts.Add($"{s.Label}: {s.Values[idx]:0.#}{s.Unit}");
            }
            _tooltipText.Text = string.Join(" · ", parts);
            _tooltipText.Foreground = _isDark ? Brushes.White : Brushes.Black;
            _tooltipBorder.Background = new SolidColorBrush(_isDark ? Color.FromArgb(230, 18, 22, 32) : Color.FromArgb(240, 255, 255, 255));
            _tooltipBorder.BorderBrush = new SolidColorBrush(_isDark ? Color.FromArgb(90, 255, 255, 255) : Color.FromArgb(70, 0, 0, 0));
            _tooltipBorder.Margin = new Thickness(RuntimeCompat.Clamp(x - 40, 2, Math.Max(2, w - 130)), 14, 0, 0);
            _tooltipBorder.Visibility = Visibility.Visible;
        }
    }
}
