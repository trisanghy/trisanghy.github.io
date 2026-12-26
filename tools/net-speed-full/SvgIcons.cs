using System;
using System.Collections.Concurrent;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

namespace Win11NetspeedFull
{
    public enum SvgIcon
    {
        Pin,
        PinFilled,
        DownloadCsv,
        Widget,
        Settings,
        Refresh,
        Minimize,
        Close,
        Block,
        Shield,
        ChevronDown,
        Check,
        AlertTriangle,
        ExternalLink,
        Network,
        Cpu,
        GpuGamepad,
        Ram,
        Disk,
        Thermometer,
        Fan,
        Battery,
        Bolt,
        Connections,
        AppWindow,
        AppClipboard,
        AppSun,
        AppPlay,
        AppTv,
        AppSpeaker,
        ChartSpline,
        WinLogo,
        Search,
        Folder,
        Globe,
        Terminal,
        Wifi
    }

    public static class SvgIcons
    {
        private static readonly ConcurrentDictionary<SvgIcon, Geometry> GeoCache = new();

        public static SvgIcon ForTab(MonitorTab tab) => tab switch
        {
            MonitorTab.Network => SvgIcon.Network,
            MonitorTab.Cpu => SvgIcon.Cpu,
            MonitorTab.GpuFps => SvgIcon.GpuGamepad,
            MonitorTab.Ram => SvgIcon.Ram,
            MonitorTab.Disk => SvgIcon.Disk,
            MonitorTab.ThermalFan => SvgIcon.Thermometer,
            MonitorTab.Battery => SvgIcon.Battery,
            MonitorTab.Connections => SvgIcon.Connections,
            MonitorTab.Blocked => SvgIcon.Block,
            _ => SvgIcon.Network
        };

        /// <summary>
        /// Renders a crisp 24x24 viewBox pure vector SVG Path (Lucide / SF Symbols stroke geometry).
        /// </summary>
        public static UIElement Create(SvgIcon icon, Brush brush, double size = 14, double strokeThickness = 1.9, bool filled = false)
        {
            var geo = GeoCache.GetOrAdd(icon, key =>
            {
                var g = Geometry.Parse(GetPathData(key));
                g.Freeze();
                return g;
            });

            var path = new Path
            {
                Data = geo,
                Width = 24,
                Height = 24,
                Stretch = Stretch.None,
                IsHitTestVisible = false
            };

            if (filled || IsSolidFill(icon))
            {
                path.Fill = brush;
                path.Stroke = null;
            }
            else
            {
                path.Fill = Brushes.Transparent;
                path.Stroke = brush;
                path.StrokeThickness = strokeThickness;
                path.StrokeStartLineCap = PenLineCap.Round;
                path.StrokeEndLineCap = PenLineCap.Round;
                path.StrokeLineJoin = PenLineJoin.Round;
            }

            return new Viewbox
            {
                Width = size,
                Height = size,
                Stretch = Stretch.Uniform,
                IsHitTestVisible = false,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center,
                Child = new Canvas { Width = 24, Height = 24, Children = { path } }
            };
        }

        public static void SetColor(UIElement iconElement, Brush brush)
        {
            if (iconElement is Viewbox vb && vb.Child is Canvas cv && cv.Children.Count > 0 && cv.Children[0] is Path p)
            {
                if (p.Stroke != null) p.Stroke = brush;
                if (p.Fill != null && p.Fill != Brushes.Transparent) p.Fill = brush;
            }
        }

        private static bool IsSolidFill(SvgIcon icon) => icon is SvgIcon.PinFilled or SvgIcon.WinLogo or SvgIcon.AppPlay;

        private static string GetPathData(SvgIcon icon) => icon switch
        {
            // Pushpin (outline)
            SvgIcon.Pin => "M12 17v5 M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z",
            // Pushpin (filled badge)
            SvgIcon.PinFilled => "M16 3a1 1 0 0 1 0 2h-1v4.76l2.33 1.17A2 2 0 0 1 18.5 12.7V14a1 1 0 0 1-1 1H13v6a1 1 0 1 1-2 0v-6H6.5a1 1 0 0 1-1-1v-1.3a2 2 0 0 1 1.17-1.77L9 9.76V5H8a1 1 0 0 1 0-2h8z",
            // Export CSV / Download tray
            SvgIcon.DownloadCsv => "M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4 M7 10l5 5 5-5 M12 15V3",
            // Layout grid (Desktop Widget)
            SvgIcon.Widget => "M3 3h7v7H3z M14 3h7v7h-7z M14 14h7v7h-7z M3 14h7v7H3z",
            // Crisp Gear (Settings)
            SvgIcon.Settings => "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.01a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.01a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z",
            // Circular Refresh
            SvgIcon.Refresh => "M3 12a9 9 0 1 0 3-6.7L3 8 M3 3v5h5",
            // Minimize dash
            SvgIcon.Minimize => "M5 12h14",
            // Close X
            SvgIcon.Close => "M18 6L6 18 M6 6l12 12",
            // Block circle-slash
            SvgIcon.Block => "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M4.93 4.93l14.14 14.14",
            // Security Shield (System protected)
            SvgIcon.Shield => "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z",
            // Smooth Chevron Down
            SvgIcon.ChevronDown => "M6 9l6 6 6-6",
            // Checkmark
            SvgIcon.Check => "M20 6L9 17l-5-5",
            // Alert Triangle (Overheat)
            SvgIcon.AlertTriangle => "M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z M12 9v4 M12 17h.01",
            // External Link arrow
            SvgIcon.ExternalLink => "M7 17L17 7 M8 7h9v9",
            // Network up/down arrows
            SvgIcon.Network => "M7 16V4m0 0L3 8m4-4l4 4 M17 8v12m0 0l4-4m-4 4l-4-4",
            // CPU Microchip
            SvgIcon.Cpu => "M6 6h12v12H6z M9 9h6v6H9z M9 2v4 M15 2v4 M9 18v4 M15 18v4 M2 9h4 M2 15h4 M18 9h4 M18 15h4",
            // GPU / Gaming Controller
            SvgIcon.GpuGamepad => "M6 12h4 M8 10v4 M15 13h.01 M18 11h.01 M17.32 5H6.68a4 4 0 0 0-3.978 3.59c-.006.052-.01.101-.017.152C2.604 9.416 2 14.456 2 16a3 3 0 0 0 3 3c1 0 1.5-.5 2-1l1.414-1.414A2 2 0 0 1 9.828 16h4.344a2 2 0 0 1 1.414.586L17 18c.5.5 1 1 2 1a3 3 0 0 0 3-3c0-1.545-.604-6.584-.685-7.258-.007-.05-.011-.1-.017-.151A4 4 0 0 0 17.32 5z",
            // RAM DIMM stick
            SvgIcon.Ram => "M3 7h18v10H3z M7 17v3 M11 17v3 M15 17v3 M19 17v3 M7 10v4 M11 10v4 M15 10v4",
            // Hard Drive / NVMe Disk
            SvgIcon.Disk => "M22 12H2 M5.45 5.11L2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.45-6.89A2 2 0 0 0 16.76 4H7.24a2 2 0 0 0-1.79 1.11z M6 16h.01 M10 16h.01",
            // Thermometer
            SvgIcon.Thermometer => "M14 14.76V3.5a2.5 2.5 0 0 0-5 0v11.26a4.5 4.5 0 1 0 5 0z",
            // Cooling Fan (4-blade turbine)
            SvgIcon.Fan => "M10.827 16.379a6.082 6.082 0 0 1-8.618-7.002l5.412 1.45a6.082 6.082 0 0 1 7.002-8.618l-1.45 5.412a6.082 6.082 0 0 1 8.618 7.002l-5.412-1.45a6.082 6.082 0 0 1-7.002 8.618l1.45-5.412z M12 12h.01",
            // Battery
            SvgIcon.Battery => "M17 6H3a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2z M22 10v4 M10 9l-2 3h4l-2 3",
            // Lightning Bolt (Power Plan)
            SvgIcon.Bolt => "M13 2L3 14h9l-1 8 10-12h-9l1-8z",
            // Live TCP/UDP Connections (Nodes / Socket)
            SvgIcon.Connections => "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71 M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71",
            // Default App Window
            SvgIcon.AppWindow => "M4 5h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z M2 9h20",
            // Showcase: Clipboard
            SvgIcon.AppClipboard => "M9 4h6a1 1 0 0 1 1 1v2H8V5a1 1 0 0 1 1-1z M16 5h2a2 2 0 0 1 2 2v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h2 M9 12h6 M9 16h4",
            // Showcase: Sun (Keep Screen On)
            SvgIcon.AppSun => "M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M12 2v2 M12 20v2 M4.93 4.93l1.41 1.41 M17.66 17.66l1.41 1.41 M2 12h2 M20 12h2 M6.34 17.66l-1.41 1.41 M19.07 4.93l-1.41 1.41",
            // Showcase: Play (Open Media Player)
            SvgIcon.AppPlay => "M7 4.8c0-1.1 1.2-1.8 2.2-1.2l10.2 6.2c.9.6.9 1.8 0 2.4L9.2 18.4c-1 .6-2.2-.1-2.2-1.2V4.8z",
            // Showcase: TV (Open IPTV Pro)
            SvgIcon.AppTv => "M4 7h16a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2z M17 2l-5 5-5-5",
            // Showcase: Speaker (UE BOOM Control)
            SvgIcon.AppSpeaker => "M11 5L6 9H2v6h4l5 4V5z M15.54 8.46a5 5 0 0 1 0 7.07 M19.07 4.93a10 10 0 0 1 0 14.14",
            // Smooth Spline Chart
            SvgIcon.ChartSpline => "M3 3v18h18 M7 15c2-4 4-4 6-1s4-5 6-7",
            // Windows 11 4-pane logo
            SvgIcon.WinLogo => "M3 3h8.2v8.2H3z M12.8 3H21v8.2h-8.2z M3 12.8h8.2V21H3z M12.8 12.8H21V21h-8.2z",
            // Search glass
            SvgIcon.Search => "M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z M21 21l-4.35-4.35",
            // Folder
            SvgIcon.Folder => "M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z",
            // Globe
            SvgIcon.Globe => "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M2 12h20 M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z",
            // Terminal
            SvgIcon.Terminal => "M4 17l6-6-6-6 M12 19h8",
            // Wi-Fi
            SvgIcon.Wifi => "M5 12.55a11 11 0 0 1 14.08 0 M1.42 9a16 16 0 0 1 21.16 0 M8.53 16.11a6 6 0 0 1 6.95 0 M12 20h.01",
            _ => "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z"
        };
    }
}
