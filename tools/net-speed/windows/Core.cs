using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using Microsoft.Win32;

namespace Win11Netspeed
{
    public enum SpeedUnit { Mbps, MBs }
    public enum MonitorTab { Network, Cpu, Ram, Battery, Fan, Blocked }
    public enum TrackingMode { SincePopupOpen, SinceAppLaunch }
    public enum TaskbarAnchor { NextToTray, LeftSide, FreeDrag }

    public enum LogRetention
    {
        OneHour,
        SixHours,
        OneDay,
        OneWeek,
        Never
    }

    public static class LogRetentionExt
    {
        public static double Seconds(this LogRetention r) => r switch
        {
            LogRetention.OneHour => 3600,
            LogRetention.SixHours => 21600,
            LogRetention.OneDay => 86400,
            LogRetention.OneWeek => 604800,
            _ => 0
        };

        public static L10nKey LabelKey(this LogRetention r) => r switch
        {
            LogRetention.OneHour => L10nKey.Ret1h,
            LogRetention.SixHours => L10nKey.Ret6h,
            LogRetention.OneDay => L10nKey.Ret1d,
            LogRetention.OneWeek => L10nKey.Ret1w,
            _ => L10nKey.RetNever
        };
    }

    public enum AppTheme
    {
        System,
        Light,
        Dark,
        Amoled,
        Transparent,
        MidnightBlue,
        Emerald,
        SunsetRose,
        Nord
    }

    public enum AppLanguage
    {
        Vi, En, ZhHans, ZhHant, Ja, Ko, Es, Fr, De, Ru, Pt
    }

    public static class AppLanguageExt
    {
        public static string NativeName(this AppLanguage lang) => lang switch
        {
            AppLanguage.Vi => "Tiếng Việt",
            AppLanguage.En => "English",
            AppLanguage.ZhHans => "简体中文",
            AppLanguage.ZhHant => "繁體中文",
            AppLanguage.Ja => "日本語",
            AppLanguage.Ko => "한국어",
            AppLanguage.Es => "Español",
            AppLanguage.Fr => "Français",
            AppLanguage.De => "Deutsch",
            AppLanguage.Ru => "Русский",
            AppLanguage.Pt => "Português",
            _ => "English"
        };

        public static AppLanguage DetectSystem()
        {
            var code = CultureInfo.CurrentUICulture.Name.ToLowerInvariant();
            if (code.StartsWith("vi")) return AppLanguage.Vi;
            if (code.StartsWith("zh-hant") || code.StartsWith("zh-tw") || code.StartsWith("zh-hk")) return AppLanguage.ZhHant;
            if (code.StartsWith("zh")) return AppLanguage.ZhHans;
            if (code.StartsWith("ja")) return AppLanguage.Ja;
            if (code.StartsWith("ko")) return AppLanguage.Ko;
            if (code.StartsWith("es")) return AppLanguage.Es;
            if (code.StartsWith("fr")) return AppLanguage.Fr;
            if (code.StartsWith("de")) return AppLanguage.De;
            if (code.StartsWith("ru")) return AppLanguage.Ru;
            if (code.StartsWith("pt")) return AppLanguage.Pt;
            return AppLanguage.En;
        }
    }

    public sealed class AppSettingsData
    {
        public bool ShowUpload { get; set; } = true;
        public bool ShowDownload { get; set; } = true;
        public bool HideArrows { get; set; } = false;
        public bool HideUnit { get; set; } = false;
        public SpeedUnit Unit { get; set; } = SpeedUnit.Mbps;

        public bool ShowMenuCpu { get; set; } = false;
        public bool ShowMenuRam { get; set; } = false;
        public bool HideCpuRamIcons { get; set; } = false;
        public bool HideCpuRamPercent { get; set; } = false;

        public bool ShowTaskbarStrip { get; set; } = true;
        public TaskbarAnchor TaskbarAnchor { get; set; } = TaskbarAnchor.NextToTray;
        public bool HideTaskbarInFullscreen { get; set; } = true;
        public bool TaskbarMatchWinTheme { get; set; } = true;
        public bool TaskbarHideBorder { get; set; } = true;
        public double TaskbarFontSize { get; set; } = 11.0;
        public string TaskbarColorPreset { get; set; } = "auto";
        public double? TaskbarFreeX { get; set; }
        public double? TaskbarFreeY { get; set; }

        public double SamplingInterval { get; set; } = 1.0;
        public TrackingMode TrackingMode { get; set; } = TrackingMode.SincePopupOpen;
        public LogRetention LogRetention { get; set; } = LogRetention.OneDay;

        public AppTheme Theme { get; set; } = AppTheme.System;
        public AppLanguage? Language { get; set; }

        public bool PinMonitorOnTop { get; set; } = true;
        public bool ShowDesktopWidget { get; set; } = false;
        public bool PinDesktopWidgetOnTop { get; set; } = true;
        public double? WidgetX { get; set; }
        public double? WidgetY { get; set; }

        // Fan Control & Thermal Curve settings (persisted)
        public FanControlMode FanMode { get; set; } = FanControlMode.SystemAuto;
        public FanPreset FanPreset { get; set; } = FanPreset.System;
        public int FanManualPercent { get; set; } = 50;
        public int FanCurveMinTempC { get; set; } = 45;
        public int FanCurveMaxTempC { get; set; } = 82;
        public int FanCurveMinPercent { get; set; } = 30;
        public int FanCurveMaxPercent { get; set; } = 90;

        // Keep Screen Awake preferred preset (persisted)
        public KeepAwakePreset KeepAwakePreset { get; set; } = KeepAwakePreset.Hour1;

        // Global System-Override Hotkeys (persisted)
        public HotkeyBinding HotkeyTogglePopup { get; set; } = HotkeyBinding.DefaultTogglePopup;
        public HotkeyBinding HotkeyTrimRam { get; set; } = HotkeyBinding.DefaultTrimRam;
        public HotkeyBinding HotkeyToggleAwake { get; set; } = HotkeyBinding.DefaultToggleAwake;
    }

    public sealed class AppSettings
    {
        public static readonly AppSettings Shared = new AppSettings();
        public static readonly double[] SupportedIntervals = { 0.5, 1.0, 2.0, 3.0, 5.0 };

        public static string AppDataDir
        {
            get
            {
                var dir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                    "Win11Netspeed");
                try { Directory.CreateDirectory(dir); } catch { }
                return dir;
            }
        }

        private static string SettingsPath => Path.Combine(AppDataDir, "settings.json");
        private const string StartupRunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string StartupValueName = "Win11Netspeed";

        public AppSettingsData Data { get; private set; }

        private AppSettings()
        {
            Data = Load();
        }

        public AppLanguage Language
        {
            get => Data.Language ?? AppLanguageExt.DetectSystem();
            set { Data.Language = value; Save(); }
        }

        public bool LaunchAtStartup
        {
            get
            {
                try
                {
                    using var key = Registry.CurrentUser.OpenSubKey(StartupRunKey, false);
                    return key?.GetValue(StartupValueName) is string s && !string.IsNullOrWhiteSpace(s);
                }
                catch { return false; }
            }
            set
            {
                try
                {
                    using var key = Registry.CurrentUser.OpenSubKey(StartupRunKey, true);
                    if (key == null) return;
                    if (value)
                    {
                        var exe = Environment.ProcessPath;
                        if (!string.IsNullOrEmpty(exe))
                            key.SetValue(StartupValueName, $"\"{exe}\"");
                    }
                    else
                    {
                        key.DeleteValue(StartupValueName, false);
                    }
                }
                catch { }
            }
        }

        public void Save()
        {
            try
            {
                var json = JsonSerializer.Serialize(Data, new JsonSerializerOptions
                {
                    WriteIndented = true,
                    Converters = { new JsonStringEnumConverter() }
                });
                File.WriteAllText(SettingsPath, json);
            }
            catch { }
        }

        private static AppSettingsData Load()
        {
            try
            {
                if (File.Exists(SettingsPath))
                {
                    var json = File.ReadAllText(SettingsPath);
                    var parsed = JsonSerializer.Deserialize<AppSettingsData>(json, new JsonSerializerOptions
                    {
                        Converters = { new JsonStringEnumConverter() }
                    });
                    if (parsed != null) return parsed;
                }
            }
            catch { }
            return new AppSettingsData();
        }
    }

    public sealed class ThemePalette
    {
        public bool IsDark { get; init; }
        public SolidColorBrush WindowBg { get; init; } = Brushes.Black;
        public SolidColorBrush CardBg { get; init; } = Brushes.Black;
        public SolidColorBrush HoverBg { get; init; } = Brushes.Black;
        public SolidColorBrush BorderBrush { get; init; } = Brushes.Gray;
        public SolidColorBrush DividerBrush { get; init; } = Brushes.Gray;
        public SolidColorBrush TextPrimary { get; init; } = Brushes.White;
        public SolidColorBrush TextSecondary { get; init; } = Brushes.LightGray;
        public SolidColorBrush TextTertiary { get; init; } = Brushes.Gray;
        public SolidColorBrush Accent { get; init; } = Brushes.DodgerBlue;
        public SolidColorBrush AccentSoft { get; init; } = Brushes.SteelBlue;
        public SolidColorBrush Green { get; init; } = Brushes.LimeGreen;
        public SolidColorBrush Orange { get; init; } = Brushes.Orange;
        public SolidColorBrush Red { get; init; } = Brushes.IndianRed;
        public SolidColorBrush Purple { get; init; } = Brushes.MediumPurple;
        public SolidColorBrush Teal { get; init; } = Brushes.MediumTurquoise;

        public static SolidColorBrush B(byte a, byte r, byte g, byte b)
        {
            var br = new SolidColorBrush(Color.FromArgb(a, r, g, b));
            br.Freeze();
            return br;
        }

        public static bool IsWindowsAppsDarkMode()
        {
            try
            {
                using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
                if (key?.GetValue("AppsUseLightTheme") is int v) return v == 0;
            }
            catch { }
            return true;
        }

        /// Reads Windows 11 Taskbar theme independently (`SystemUsesLightTheme`), so the taskbar strip
        /// ALWAYS matches the exact taskbar color (even when user runs Dark Taskbar + Light Apps!).
        public static bool IsWindowsTaskbarDarkMode()
        {
            try
            {
                using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
                if (key?.GetValue("SystemUsesLightTheme") is int v) return v == 0;
            }
            catch { }
            return true;
        }

        public static ThemePalette Resolve(AppTheme theme)
        {
            if (theme == AppTheme.System)
                theme = IsWindowsAppsDarkMode() ? AppTheme.Dark : AppTheme.Light;

            return theme switch
            {
                AppTheme.Light => new ThemePalette
                {
                    IsDark = false,
                    WindowBg = B(246, 248, 250, 254),
                    CardBg = B(255, 255, 255, 255),
                    HoverBg = B(18, 15, 23, 42),
                    BorderBrush = B(46, 15, 23, 42),
                    DividerBrush = B(24, 15, 23, 42),
                    TextPrimary = B(255, 17, 24, 39),
                    TextSecondary = B(255, 75, 85, 99),
                    TextTertiary = B(255, 130, 140, 155),
                    Accent = B(255, 14, 116, 244),
                    AccentSoft = B(32, 14, 116, 244),
                    Green = B(255, 22, 163, 74),
                    Orange = B(255, 234, 88, 12),
                    Red = B(255, 220, 38, 38),
                    Purple = B(255, 124, 58, 237),
                    Teal = B(255, 13, 148, 136)
                },
                AppTheme.Amoled => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(255, 0, 0, 0),
                    CardBg = B(255, 14, 14, 18),
                    HoverBg = B(28, 255, 255, 255),
                    BorderBrush = B(44, 255, 255, 255),
                    DividerBrush = B(26, 255, 255, 255),
                    TextPrimary = B(255, 248, 250, 252),
                    TextSecondary = B(255, 160, 168, 180),
                    TextTertiary = B(255, 108, 116, 128),
                    Accent = B(255, 56, 152, 255),
                    AccentSoft = B(44, 56, 152, 255),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 146, 60),
                    Red = B(255, 248, 113, 113),
                    Purple = B(255, 167, 139, 250),
                    Teal = B(255, 45, 212, 191)
                },
                AppTheme.Transparent => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(168, 18, 22, 30),
                    CardBg = B(28, 255, 255, 255),
                    HoverBg = B(34, 255, 255, 255),
                    BorderBrush = B(64, 255, 255, 255),
                    DividerBrush = B(30, 255, 255, 255),
                    TextPrimary = B(255, 248, 250, 252),
                    TextSecondary = B(225, 203, 213, 225),
                    TextTertiary = B(170, 148, 163, 184),
                    Accent = B(255, 64, 169, 255),
                    AccentSoft = B(52, 64, 169, 255),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 146, 60),
                    Red = B(255, 248, 113, 113),
                    Purple = B(255, 192, 132, 252),
                    Teal = B(255, 45, 212, 191)
                },
                AppTheme.MidnightBlue => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(242, 13, 22, 42),
                    CardBg = B(235, 21, 34, 62),
                    HoverBg = B(32, 147, 197, 253),
                    BorderBrush = B(54, 147, 197, 253),
                    DividerBrush = B(28, 147, 197, 253),
                    TextPrimary = B(255, 239, 246, 255),
                    TextSecondary = B(255, 156, 182, 218),
                    TextTertiary = B(255, 104, 132, 174),
                    Accent = B(255, 59, 130, 246),
                    AccentSoft = B(56, 59, 130, 246),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 146, 60),
                    Red = B(255, 248, 113, 113),
                    Purple = B(255, 167, 139, 250),
                    Teal = B(255, 56, 189, 248)
                },
                AppTheme.Emerald => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(242, 10, 29, 24),
                    CardBg = B(235, 16, 44, 37),
                    HoverBg = B(30, 110, 231, 183),
                    BorderBrush = B(52, 110, 231, 183),
                    DividerBrush = B(26, 110, 231, 183),
                    TextPrimary = B(255, 236, 253, 245),
                    TextSecondary = B(255, 148, 201, 183),
                    TextTertiary = B(255, 94, 148, 131),
                    Accent = B(255, 16, 185, 129),
                    AccentSoft = B(54, 16, 185, 129),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 191, 36),
                    Red = B(255, 248, 113, 113),
                    Purple = B(255, 167, 139, 250),
                    Teal = B(255, 45, 212, 191)
                },
                AppTheme.SunsetRose => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(242, 34, 16, 26),
                    CardBg = B(235, 52, 24, 39),
                    HoverBg = B(30, 251, 113, 133),
                    BorderBrush = B(54, 251, 113, 133),
                    DividerBrush = B(28, 251, 113, 133),
                    TextPrimary = B(255, 255, 241, 242),
                    TextSecondary = B(255, 218, 168, 182),
                    TextTertiary = B(255, 160, 112, 126),
                    Accent = B(255, 244, 63, 94),
                    AccentSoft = B(54, 244, 63, 94),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 146, 60),
                    Red = B(255, 251, 113, 133),
                    Purple = B(255, 192, 132, 252),
                    Teal = B(255, 45, 212, 191)
                },
                AppTheme.Nord => new ThemePalette
                {
                    IsDark = true,
                    WindowBg = B(244, 36, 41, 51),
                    CardBg = B(240, 46, 52, 64),
                    HoverBg = B(28, 136, 192, 208),
                    BorderBrush = B(50, 136, 192, 208),
                    DividerBrush = B(28, 216, 222, 233),
                    TextPrimary = B(255, 236, 239, 244),
                    TextSecondary = B(255, 184, 194, 210),
                    TextTertiary = B(255, 129, 143, 164),
                    Accent = B(255, 136, 192, 208),
                    AccentSoft = B(52, 136, 192, 208),
                    Green = B(255, 163, 190, 140),
                    Orange = B(255, 208, 135, 112),
                    Red = B(255, 191, 97, 106),
                    Purple = B(255, 180, 142, 173),
                    Teal = B(255, 143, 188, 187)
                },
                _ => new ThemePalette // Dark (Windows 11 Fluent Slate)
                {
                    IsDark = true,
                    WindowBg = B(242, 26, 28, 34),
                    CardBg = B(236, 38, 41, 49),
                    HoverBg = B(24, 255, 255, 255),
                    BorderBrush = B(46, 255, 255, 255),
                    DividerBrush = B(24, 255, 255, 255),
                    TextPrimary = B(255, 243, 244, 246),
                    TextSecondary = B(255, 166, 173, 186),
                    TextTertiary = B(255, 115, 123, 138),
                    Accent = B(255, 59, 130, 246),
                    AccentSoft = B(50, 59, 130, 246),
                    Green = B(255, 52, 211, 153),
                    Orange = B(255, 251, 146, 60),
                    Red = B(255, 248, 113, 113),
                    Purple = B(255, 167, 139, 250),
                    Teal = B(255, 45, 212, 191)
                }
            };
        }

        public static L10nKey ThemeLabelKey(AppTheme t) => t switch
        {
            AppTheme.System => L10nKey.ThemeSystem,
            AppTheme.Light => L10nKey.ThemeLight,
            AppTheme.Dark => L10nKey.ThemeDark,
            AppTheme.Amoled => L10nKey.ThemeAmoled,
            AppTheme.Transparent => L10nKey.ThemeTransparent,
            AppTheme.MidnightBlue => L10nKey.ThemeMidnight,
            AppTheme.Emerald => L10nKey.ThemeEmerald,
            AppTheme.SunsetRose => L10nKey.ThemeSunset,
            AppTheme.Nord => L10nKey.ThemeNord,
            _ => L10nKey.ThemeSystem
        };
    }

    public static class Win11ShellHelper
    {
        public const int GWL_EXSTYLE = -20;
        public const int WS_EX_TOOLWINDOW = 0x00000080;
        public const int WS_EX_NOACTIVATE = 0x08000000;
        public const uint SWP_NOSIZE = 0x0001;
        public const uint SWP_NOMOVE = 0x0002;
        public const uint SWP_NOACTIVATE = 0x0010;
        public const uint SWP_SHOWWINDOW = 0x0040;
        public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT { public int Left, Top, Right, Bottom; }

        [StructLayout(LayoutKind.Sequential)]
        public struct POINT { public int X, Y; }

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr FindWindow(string? lpClassName, string? lpWindowName);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr FindWindowEx(IntPtr hwndParent, IntPtr hwndChildAfter, string? lpszClass, string? lpszWindow);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr WindowFromPoint(POINT pt);

        [DllImport("user32.dll")]
        public static extern IntPtr GetAncestor(IntPtr hwnd, uint gaFlags);

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

        [DllImport("user32.dll")]
        public static extern int GetWindowLong(IntPtr hWnd, int nIndex);

        [DllImport("user32.dll")]
        public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

        [DllImport("shell32.dll")]
        private static extern int SHQueryUserNotificationState(out int pquns);

        public static void ApplyWin11Dwm(Window window, bool dark, bool toolWindow = true, bool noActivate = false)
        {
            try
            {
                var hwnd = new WindowInteropHelper(window).Handle;
                if (hwnd == IntPtr.Zero) return;
                int darkVal = dark ? 1 : 0;
                DwmSetWindowAttribute(hwnd, 20, ref darkVal, sizeof(int));
                if (window.AllowsTransparency)
                {
                    int noRound = 1; // DWMWCP_DONOTROUND (prevents Win11 DWM outer gray frame on transparent layered windows)
                    DwmSetWindowAttribute(hwnd, 33, ref noRound, sizeof(int));
                    int noBorder = unchecked((int)0xFFFFFFFE); // DWMWA_COLOR_NONE
                    DwmSetWindowAttribute(hwnd, 34, ref noBorder, sizeof(int));
                }
                else
                {
                    int corner = 2; // DWMWCP_ROUND
                    DwmSetWindowAttribute(hwnd, 33, ref corner, sizeof(int));
                }

                int ex = GetWindowLong(hwnd, GWL_EXSTYLE);
                if (toolWindow) ex |= WS_EX_TOOLWINDOW;
                if (noActivate) ex |= WS_EX_NOACTIVATE;
                SetWindowLong(hwnd, GWL_EXSTYLE, ex);
            }
            catch { }
        }

        public static void ForceTopmost(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return;
            try
            {
                SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            }
            catch { }
        }

        /// Detects fullscreen games / fullscreen video (D3D or borderless fullscreen matching monitor bounds).
        public static bool IsFullscreenAppActive()
        {
            try
            {
                // QUNS_BUSY (2), QUNS_RUNNING_D3D_FULL_SCREEN (3), QUNS_PRESENTATION_MODE (4)
                if (SHQueryUserNotificationState(out int state) == 0 && (state == 2 || state == 3 || state == 4))
                    return true;

                var fg = GetForegroundWindow();
                if (fg == IntPtr.Zero) return false;
                var tray = FindWindow("Shell_TrayWnd", null);
                if (fg == tray) return false;

                if (GetWindowRect(fg, out var r))
                {
                    var screen = System.Windows.Forms.Screen.FromHandle(fg);
                    var b = screen.Bounds;
                    if (r.Left <= b.Left && r.Top <= b.Top && r.Right >= b.Right && r.Bottom >= b.Bottom)
                    {
                        // Ignore desktop WorkerW / Progman
                        var progman = FindWindow("Progman", null);
                        if (fg != progman) return true;
                    }
                }
            }
            catch { }
            return false;
        }

        public static bool IsCoveredByOtherWindow(IntPtr selfHwnd, RECT selfRect)
        {
            try
            {
                int midY = (selfRect.Top + selfRect.Bottom) / 2;
                int[] xs = { selfRect.Left + 8, (selfRect.Left + selfRect.Right) / 2, selfRect.Right - 8 };
                foreach (var x in xs)
                {
                    var hit = WindowFromPoint(new POINT { X = x, Y = midY });
                    if (hit == IntPtr.Zero) continue;
                    var root = GetAncestor(hit, 2 /* GA_ROOT */);
                    if (hit != selfHwnd && root != selfHwnd)
                        return true;
                }
            }
            catch { }
            return false;
        }
    }

    public static class SpeedFormatter
    {
        public static string MenuBarValue(double bytesPerSec, SpeedUnit unit, bool hideUnit)
        {
            var bps = Math.Max(0, bytesPerSec);
            if (unit == SpeedUnit.Mbps)
            {
                var mbps = (bps * 8.0) / 1_000_000.0;
                if (mbps >= 1000) return hideUnit ? $"{mbps / 1000.0:F2}" : $"{mbps / 1000.0:F2} Gbps";
                return hideUnit ? $"{mbps:F2}" : $"{mbps:F2} Mbps";
            }
            else
            {
                var mbs = bps / 1_000_000.0;
                if (mbs >= 1000) return hideUnit ? $"{mbs / 1000.0:F2}" : $"{mbs / 1000.0:F2} GB/s";
                return hideUnit ? $"{mbs:F2}" : $"{mbs:F2} MB/s";
            }
        }

        public static string CompactRate(double bytesPerSec)
        {
            var bps = Math.Max(0, bytesPerSec);
            if (bps < 1024) return $"{bps:F0} B/s";
            if (bps < 1024 * 1024) return $"{bps / 1024.0:F0} KB/s";
            if (bps < 1024.0 * 1024.0 * 1024.0) return $"{bps / (1024.0 * 1024.0):F2} MB/s";
            return $"{bps / (1024.0 * 1024.0 * 1024.0):F2} GB/s";
        }

        public static string DataSize(ulong bytes)
        {
            double b = bytes;
            if (b < 1024) return $"{b:F0} B";
            if (b < 1024 * 1024) return $"{b / 1024.0:F1} KB";
            if (b < 1024.0 * 1024.0 * 1024.0) return $"{b / (1024.0 * 1024.0):F2} MB";
            return $"{b / (1024.0 * 1024.0 * 1024.0):F2} GB";
        }

        public static string Duration(double seconds)
        {
            int total = Math.Max(0, (int)seconds);
            int h = total / 3600;
            int m = (total % 3600) / 60;
            int s = total % 60;
            return h > 0 ? $"{h:D2}:{m:D2}:{s:D2}" : $"{m:D2}:{s:D2}";
        }

        public static string EtaMinutes(int minutes, AppLanguage lang)
        {
            if (minutes <= 0) return "--";
            int h = minutes / 60;
            int m = minutes % 60;
            if (lang == AppLanguage.Vi)
                return h > 0 ? $"{h}g {m:D2}p" : $"{m} phút";
            if (lang == AppLanguage.Ja)
                return h > 0 ? $"{h}時間{m}分" : $"{m}分";
            if (lang == AppLanguage.Ko)
                return h > 0 ? $"{h}시간 {m}분" : $"{m}분";
            if (lang == AppLanguage.ZhHans || lang == AppLanguage.ZhHant)
                return h > 0 ? $"{h}小时{m}分" : $"{m}分钟";
            return h > 0 ? $"{h}h {m:D2}m" : $"{m}m";
        }
    }

    public enum L10nKey
    {
        OpenMonitor, DesktopWidget, Settings, Quit,
        TabNetwork, TabCpu, TabRam, TabBattery, TabFan, TabBlocked,
        CurrentSpeed, TotalTraffic, LiveCpu, PeakCpu, LiveRam, PeakRam,
        BatteryLevel, ChargingPower, BatteryChart, ChargingPowerChart,
        EstUsageTime, EstChargeTime, BatteryHealth, BatteryCycles,
        PluggedInCharging, PluggedInFull, OnBattery, AcPowerDesktop,
        EnergyImpact, IntoBattery, SystemDraw,
        FanSpeedTitle, CpuTempTitle, FanPresetsTitle, FanControlModeTitle,
        FanPresetSystem, FanPresetSilent, FanPresetBalanced, FanPresetPerformance, FanPresetMaxCool, FanPresetCustom,
        FanModeSystem, FanModeManual, FanModeAutoTemp,
        FanManualSpeedLabel, FanCurveStartLabel, FanCurveMaxLabel, FanSensorsTitle, FanPassiveNote,
        KeepScreenAwake, KeepAwakeIndefinite,
        Monitoring, AppsCount, BlockedCount, NoAppsYet, NoBlockedApps,
        FooterLegend, CloseAppTooltip, BlockAppTooltip, ProtectedAppTooltip,
        PinMonitorTooltip, WidgetTooltip, SettingsTooltip, ResetTooltip, HidePopupTooltip, CloseWindowTooltip,
        UnblockButton, BlockedFirewallBadge,
        TotalPrefix, PeakPrefix, SinceAppShort, SincePopupShort,
        SectionStatusBar, ShowUpload, ShowDownload, HideArrows, HideUnit, UnitLabel,
        ShowMenuCpu, ShowMenuRam, HideCpuRamIcons, HideCpuRamPercent,
        ShowTaskbarStrip, TaskbarPositionLabel, AnchorNextToTray, AnchorLeftSide, AnchorFreeDrag,
        HideInFullscreen,
        SectionTrackingLog, SamplingInterval, TrackingScope, LogAutoClear, ClearLogNow,
        Ret1h, Ret6h, Ret1d, Ret1w, RetNever,
        SectionAppearance, ThemeLabel, LanguageLabel, LaunchAtStartup, PinMonitorOnTop, PinWidgetOnTop,
        ThemeSystem, ThemeLight, ThemeDark, ThemeAmoled, ThemeTransparent,
        ThemeMidnight, ThemeEmerald, ThemeSunset, ThemeNord,
        SectionUpdateAbout, SectionMoreApps, CurrentVersionLabel,
        CheckUpdateBtn, CheckingUpdate, UpToDateStatus, UpdateAvailableStatus, UpdateNowBtn,
        DownloadingUpdate, InstallingUpdate, UpdateFailedStatus, DevelopedBy, OpenLinkBtn
    }

    public static class L10n
    {
        private static readonly Dictionary<AppLanguage, Dictionary<L10nKey, string>> Table = new()
        {
            [AppLanguage.Vi] = new()
            {
                [L10nKey.OpenMonitor] = "Mở bảng theo dõi",
                [L10nKey.DesktopWidget] = "Widget Desktop",
                [L10nKey.Settings] = "Cài đặt",
                [L10nKey.Quit] = "Thoát Win11Netspeed",
                [L10nKey.TabNetwork] = "Mạng",
                [L10nKey.TabCpu] = "CPU",
                [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Pin",
                [L10nKey.TabFan] = "Quạt",
                [L10nKey.TabBlocked] = "Đã chặn",
                [L10nKey.CurrentSpeed] = "Tốc độ hiện tại",
                [L10nKey.TotalTraffic] = "Tổng lưu lượng",
                [L10nKey.LiveCpu] = "CPU hệ thống",
                [L10nKey.PeakCpu] = "Đỉnh phiên",
                [L10nKey.LiveRam] = "RAM đang dùng",
                [L10nKey.PeakRam] = "Đỉnh RAM",
                [L10nKey.BatteryLevel] = "Mức pin",
                [L10nKey.ChargingPower] = "Công suất pin",
                [L10nKey.BatteryChart] = "Biểu đồ pin",
                [L10nKey.ChargingPowerChart] = "Biểu đồ công suất (W)",
                [L10nKey.EstUsageTime] = "Thời gian sử dụng",
                [L10nKey.EstChargeTime] = "Thời gian sạc đầy",
                [L10nKey.BatteryHealth] = "Sức khoẻ pin",
                [L10nKey.BatteryCycles] = "Chu kỳ",
                [L10nKey.PluggedInCharging] = "Đang cắm sạc",
                [L10nKey.PluggedInFull] = "Pin đầy · Đang cắm sạc",
                [L10nKey.OnBattery] = "Đang dùng pin",
                [L10nKey.AcPowerDesktop] = "Nguồn điện trực tiếp (PC)",
                [L10nKey.EnergyImpact] = "Tiêu thụ năng lượng",
                [L10nKey.IntoBattery] = "Vào pin",
                [L10nKey.SystemDraw] = "Công suất",
                [L10nKey.FanSpeedTitle] = "Tốc độ quạt",
                [L10nKey.CpuTempTitle] = "Nhiệt độ CPU",
                [L10nKey.FanPresetsTitle] = "PRESET QUẠT NHANH",
                [L10nKey.FanControlModeTitle] = "CHẾ ĐỘ ĐIỀU KHIỂN",
                [L10nKey.FanPresetSystem] = "Hệ thống",
                [L10nKey.FanPresetSilent] = "Yên tĩnh",
                [L10nKey.FanPresetBalanced] = "Cân bằng",
                [L10nKey.FanPresetPerformance] = "Hiệu năng",
                [L10nKey.FanPresetMaxCool] = "Mát tối đa",
                [L10nKey.FanPresetCustom] = "Tuỳ chỉnh",
                [L10nKey.FanModeSystem] = "Hệ thống",
                [L10nKey.FanModeManual] = "Thủ công",
                [L10nKey.FanModeAutoTemp] = "Theo nhiệt độ",
                [L10nKey.FanManualSpeedLabel] = "Tốc độ mục tiêu",
                [L10nKey.FanCurveStartLabel] = "Bắt đầu tăng (°C)",
                [L10nKey.FanCurveMaxLabel] = "Quạt tối đa (°C)",
                [L10nKey.FanSensorsTitle] = "QUẠT & CẢM BIẾN NHIỆT",
                [L10nKey.FanPassiveNote] = "Đang áp dụng Windows Cooling Policy (chạy LibreHardwareMonitor để đọc RPM chi tiết)",
                [L10nKey.KeepScreenAwake] = "Giữ sáng màn hình",
                [L10nKey.KeepAwakeIndefinite] = "Vô hạn",
                [L10nKey.Monitoring] = "Đang theo dõi",
                [L10nKey.AppsCount] = "{0} ứng dụng",
                [L10nKey.BlockedCount] = "{0} ứng dụng đã chặn",
                [L10nKey.NoAppsYet] = "Đang thu thập dữ liệu ứng dụng...",
                [L10nKey.NoBlockedApps] = "Chưa có ứng dụng nào bị chặn mạng",
                [L10nKey.FooterLegend] = "⊘ chặn mạng · ✕ tắt hẳn",
                [L10nKey.CloseAppTooltip] = "Tắt toàn bộ tiến trình ứng dụng",
                [L10nKey.BlockAppTooltip] = "Chặn mạng triệt để bằng Windows Firewall (WFP)",
                [L10nKey.ProtectedAppTooltip] = "Tiến trình hệ thống Windows được bảo vệ",
                [L10nKey.PinMonitorTooltip] = "Bật / tắt luôn nổi trên cùng",
                [L10nKey.WidgetTooltip] = "Bật / tắt Widget Desktop",
                [L10nKey.SettingsTooltip] = "Mở Cài đặt",
                [L10nKey.ResetTooltip] = "Đặt lại log phiên",
                [L10nKey.HidePopupTooltip] = "Ẩn bảng theo dõi",
                [L10nKey.CloseWindowTooltip] = "Đóng cửa sổ",
                [L10nKey.UnblockButton] = "Bỏ chặn",
                [L10nKey.BlockedFirewallBadge] = "Đã chặn mạng (Windows Firewall WFP)",
                [L10nKey.TotalPrefix] = "Tổng",
                [L10nKey.PeakPrefix] = "Đỉnh",
                [L10nKey.SinceAppShort] = "Từ lúc mở app",
                [L10nKey.SincePopupShort] = "Từ lúc mở popup",
                [L10nKey.SectionStatusBar] = "THANH TASKBAR WINDOWS 11",
                [L10nKey.ShowUpload] = "Hiện tốc độ tải lên (↑)",
                [L10nKey.ShowDownload] = "Hiện tốc độ tải xuống (↓)",
                [L10nKey.HideArrows] = "Ẩn biểu tượng mũi tên",
                [L10nKey.HideUnit] = "Ẩn đơn vị (Mbps / MB/s)",
                [L10nKey.UnitLabel] = "Đơn vị tốc độ",
                [L10nKey.ShowMenuCpu] = "Hiện CPU trên Taskbar",
                [L10nKey.ShowMenuRam] = "Hiện RAM trên Taskbar",
                [L10nKey.HideCpuRamIcons] = "Ẩn biểu tượng CPU / RAM",
                [L10nKey.HideCpuRamPercent] = "Ẩn ký hiệu % của CPU / RAM",
                [L10nKey.ShowTaskbarStrip] = "Hiện tốc độ trên thanh Taskbar Win 11",
                [L10nKey.TaskbarPositionLabel] = "Vị trí trên Taskbar",
                [L10nKey.AnchorNextToTray] = "Cạnh khay (Phải)",
                [L10nKey.AnchorLeftSide] = "Góc trái",
                [L10nKey.AnchorFreeDrag] = "Kéo tự do",
                [L10nKey.HideInFullscreen] = "Tự ẩn khi xem phim / chơi game toàn màn hình",
                [L10nKey.SectionTrackingLog] = "THEO DÕI & NHẬT KÝ",
                [L10nKey.SamplingInterval] = "Thời gian lấy mẫu",
                [L10nKey.TrackingScope] = "Tính lưu lượng từ",
                [L10nKey.LogAutoClear] = "Tự động xoá log sau",
                [L10nKey.ClearLogNow] = "Xoá log ngay",
                [L10nKey.Ret1h] = "1 giờ",
                [L10nKey.Ret6h] = "6 giờ",
                [L10nKey.Ret1d] = "1 ngày",
                [L10nKey.Ret1w] = "1 tuần",
                [L10nKey.RetNever] = "Không tự xoá",
                [L10nKey.SectionAppearance] = "GIAO DIỆN & CỬA SỔ",
                [L10nKey.ThemeLabel] = "Chủ đề (Theme)",
                [L10nKey.LanguageLabel] = "Ngôn ngữ",
                [L10nKey.LaunchAtStartup] = "Tự chạy cùng Windows",
                [L10nKey.PinMonitorOnTop] = "Ghim bảng theo dõi luôn nổi",
                [L10nKey.PinWidgetOnTop] = "Ghim Widget luôn nổi trên cùng",
                [L10nKey.ThemeSystem] = "Theo hệ thống",
                [L10nKey.ThemeLight] = "Sáng (Light)",
                [L10nKey.ThemeDark] = "Tối (Dark)",
                [L10nKey.ThemeAmoled] = "AMOLED Đen sâu",
                [L10nKey.ThemeTransparent] = "Trong suốt (Glass)",
                [L10nKey.ThemeMidnight] = "Xanh Đêm (Midnight)",
                [L10nKey.ThemeEmerald] = "Ngọc Lục Bảo (Emerald)",
                [L10nKey.ThemeSunset] = "Hoàng Hôn (Sunset Rose)",
                [L10nKey.ThemeNord] = "Nord Bắc Âu",
                [L10nKey.SectionUpdateAbout] = "CẬP NHẬT & THÔNG TIN",
                [L10nKey.SectionMoreApps] = "CÁC ỨNG DỤNG KHÁC CỦA TRISANGHY",
                [L10nKey.CurrentVersionLabel] = "Phiên bản",
                [L10nKey.CheckUpdateBtn] = "Kiểm tra",
                [L10nKey.CheckingUpdate] = "Đang kiểm tra bản mới...",
                [L10nKey.UpToDateStatus] = "Đang dùng bản mới nhất",
                [L10nKey.UpdateAvailableStatus] = "Có bản mới v{0}",
                [L10nKey.UpdateNowBtn] = "Cập nhật ngay",
                [L10nKey.DownloadingUpdate] = "Đang tải & xác minh SHA-256...",
                [L10nKey.InstallingUpdate] = "Đang cài đặt & khởi động lại...",
                [L10nKey.UpdateFailedStatus] = "Lỗi cập nhật: {0}",
                [L10nKey.DevelopedBy] = "Phát triển bởi trisanghy",
                [L10nKey.OpenLinkBtn] = "Xem ↗"
            },
            [AppLanguage.En] = new()
            {
                [L10nKey.OpenMonitor] = "Open Monitor",
                [L10nKey.DesktopWidget] = "Desktop Widget",
                [L10nKey.Settings] = "Settings",
                [L10nKey.Quit] = "Quit Win11Netspeed",
                [L10nKey.TabNetwork] = "Network",
                [L10nKey.TabCpu] = "CPU",
                [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Battery",
                [L10nKey.TabFan] = "Fan",
                [L10nKey.TabBlocked] = "Blocked",
                [L10nKey.CurrentSpeed] = "Live Speed",
                [L10nKey.TotalTraffic] = "Total Traffic",
                [L10nKey.LiveCpu] = "System CPU",
                [L10nKey.PeakCpu] = "Session Peak",
                [L10nKey.LiveRam] = "Memory Used",
                [L10nKey.PeakRam] = "Peak Memory",
                [L10nKey.BatteryLevel] = "Battery Level",
                [L10nKey.ChargingPower] = "Battery Power",
                [L10nKey.BatteryChart] = "Battery Chart",
                [L10nKey.ChargingPowerChart] = "Power Chart (W)",
                [L10nKey.EstUsageTime] = "Est. Usage",
                [L10nKey.EstChargeTime] = "Time to Full",
                [L10nKey.BatteryHealth] = "Battery Health",
                [L10nKey.BatteryCycles] = "Cycles",
                [L10nKey.PluggedInCharging] = "Charging",
                [L10nKey.PluggedInFull] = "Fully Charged · AC",
                [L10nKey.OnBattery] = "On Battery",
                [L10nKey.AcPowerDesktop] = "AC Power (Desktop)",
                [L10nKey.EnergyImpact] = "Energy Impact",
                [L10nKey.IntoBattery] = "To battery",
                [L10nKey.SystemDraw] = "Power",
                [L10nKey.FanSpeedTitle] = "Fan Speed",
                [L10nKey.CpuTempTitle] = "CPU Temp",
                [L10nKey.FanPresetsTitle] = "QUICK FAN PRESETS",
                [L10nKey.FanControlModeTitle] = "CONTROL MODE",
                [L10nKey.FanPresetSystem] = "System",
                [L10nKey.FanPresetSilent] = "Silent",
                [L10nKey.FanPresetBalanced] = "Balanced",
                [L10nKey.FanPresetPerformance] = "Performance",
                [L10nKey.FanPresetMaxCool] = "Max Cool",
                [L10nKey.FanPresetCustom] = "Custom",
                [L10nKey.FanModeSystem] = "System",
                [L10nKey.FanModeManual] = "Manual",
                [L10nKey.FanModeAutoTemp] = "Auto Temp",
                [L10nKey.FanManualSpeedLabel] = "Target Speed",
                [L10nKey.FanCurveStartLabel] = "Ramp Start (°C)",
                [L10nKey.FanCurveMaxLabel] = "Max Fan (°C)",
                [L10nKey.FanSensorsTitle] = "FANS & THERMAL SENSORS",
                [L10nKey.FanPassiveNote] = "Using Windows Cooling Policy (run LibreHardwareMonitor for live RPM sensors)",
                [L10nKey.KeepScreenAwake] = "Keep Screen Awake",
                [L10nKey.KeepAwakeIndefinite] = "Indefinite",
                [L10nKey.Monitoring] = "Monitoring",
                [L10nKey.AppsCount] = "{0} apps",
                [L10nKey.BlockedCount] = "{0} blocked apps",
                [L10nKey.NoAppsYet] = "Collecting app metrics...",
                [L10nKey.NoBlockedApps] = "No blocked applications",
                [L10nKey.FooterLegend] = "⊘ block network · ✕ force quit",
                [L10nKey.CloseAppTooltip] = "Force quit all app processes",
                [L10nKey.BlockAppTooltip] = "Block outbound & inbound network via Windows Firewall",
                [L10nKey.ProtectedAppTooltip] = "Protected Windows system process",
                [L10nKey.PinMonitorTooltip] = "Toggle always on top",
                [L10nKey.WidgetTooltip] = "Toggle Desktop Widget",
                [L10nKey.SettingsTooltip] = "Open Settings",
                [L10nKey.ResetTooltip] = "Reset session log",
                [L10nKey.HidePopupTooltip] = "Hide monitor",
                [L10nKey.CloseWindowTooltip] = "Close window",
                [L10nKey.UnblockButton] = "Unblock",
                [L10nKey.BlockedFirewallBadge] = "Network Blocked (Windows Firewall WFP)",
                [L10nKey.TotalPrefix] = "Total",
                [L10nKey.PeakPrefix] = "Peak",
                [L10nKey.SinceAppShort] = "Since app launch",
                [L10nKey.SincePopupShort] = "Since popup open",
                [L10nKey.SectionStatusBar] = "WINDOWS 11 TASKBAR STRIP",
                [L10nKey.ShowUpload] = "Show Upload Speed (↑)",
                [L10nKey.ShowDownload] = "Show Download Speed (↓)",
                [L10nKey.HideArrows] = "Hide Arrow Icons",
                [L10nKey.HideUnit] = "Hide Speed Unit",
                [L10nKey.UnitLabel] = "Speed Unit",
                [L10nKey.ShowMenuCpu] = "Show CPU on Taskbar",
                [L10nKey.ShowMenuRam] = "Show RAM on Taskbar",
                [L10nKey.HideCpuRamIcons] = "Hide CPU / RAM Icons",
                [L10nKey.HideCpuRamPercent] = "Hide CPU / RAM % Sign",
                [L10nKey.ShowTaskbarStrip] = "Show Speed Strip on Win 11 Taskbar",
                [L10nKey.TaskbarPositionLabel] = "Taskbar Position",
                [L10nKey.AnchorNextToTray] = "Next to Tray",
                [L10nKey.AnchorLeftSide] = "Left Corner",
                [L10nKey.AnchorFreeDrag] = "Free Drag",
                [L10nKey.HideInFullscreen] = "Auto-hide in Fullscreen Games / Video",
                [L10nKey.SectionTrackingLog] = "TRACKING & LOGS",
                [L10nKey.SamplingInterval] = "Sampling Interval",
                [L10nKey.TrackingScope] = "Track Traffic",
                [L10nKey.LogAutoClear] = "Auto-clear Log After",
                [L10nKey.ClearLogNow] = "Clear Log Now",
                [L10nKey.Ret1h] = "1 hour",
                [L10nKey.Ret6h] = "6 hours",
                [L10nKey.Ret1d] = "1 day",
                [L10nKey.Ret1w] = "1 week",
                [L10nKey.RetNever] = "Never",
                [L10nKey.SectionAppearance] = "APPEARANCE & WINDOW",
                [L10nKey.ThemeLabel] = "Theme",
                [L10nKey.LanguageLabel] = "Language",
                [L10nKey.LaunchAtStartup] = "Launch at Windows Startup",
                [L10nKey.PinMonitorOnTop] = "Keep Monitor Always on Top",
                [L10nKey.PinWidgetOnTop] = "Pin Widget Always on Top",
                [L10nKey.ThemeSystem] = "System",
                [L10nKey.ThemeLight] = "Light",
                [L10nKey.ThemeDark] = "Dark",
                [L10nKey.ThemeAmoled] = "AMOLED Black",
                [L10nKey.ThemeTransparent] = "Transparent Glass",
                [L10nKey.ThemeMidnight] = "Midnight Blue",
                [L10nKey.ThemeEmerald] = "Emerald",
                [L10nKey.ThemeSunset] = "Sunset Rose",
                [L10nKey.ThemeNord] = "Nord",
                [L10nKey.SectionUpdateAbout] = "UPDATE & ABOUT",
                [L10nKey.SectionMoreApps] = "MORE APPS BY TRISANGHY",
                [L10nKey.CurrentVersionLabel] = "Version",
                [L10nKey.CheckUpdateBtn] = "Check",
                [L10nKey.CheckingUpdate] = "Checking for updates...",
                [L10nKey.UpToDateStatus] = "You are up to date",
                [L10nKey.UpdateAvailableStatus] = "New version v{0} available",
                [L10nKey.UpdateNowBtn] = "Update Now",
                [L10nKey.DownloadingUpdate] = "Downloading & verifying SHA-256...",
                [L10nKey.InstallingUpdate] = "Installing & relaunching...",
                [L10nKey.UpdateFailedStatus] = "Update failed: {0}",
                [L10nKey.DevelopedBy] = "Developed by trisanghy",
                [L10nKey.OpenLinkBtn] = "Open ↗"
            },
            [AppLanguage.ZhHans] = new()
            {
                [L10nKey.OpenMonitor] = "打开监控面板", [L10nKey.DesktopWidget] = "桌面小组件",
                [L10nKey.Settings] = "设置", [L10nKey.Quit] = "退出 Win11Netspeed",
                [L10nKey.TabNetwork] = "网络", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "内存",
                [L10nKey.TabBattery] = "电池", [L10nKey.TabFan] = "风扇", [L10nKey.TabBlocked] = "已拦截",
                [L10nKey.KeepScreenAwake] = "保持屏幕常亮",
                [L10nKey.CurrentSpeed] = "当前网速", [L10nKey.TotalTraffic] = "总流量",
                [L10nKey.UnblockButton] = "解除拦截", [L10nKey.CheckUpdateBtn] = "检查更新",
                [L10nKey.UpdateNowBtn] = "立即更新", [L10nKey.DevelopedBy] = "由 trisanghy 开发",
                [L10nKey.OpenLinkBtn] = "查看 ↗"
            },
            [AppLanguage.ZhHant] = new()
            {
                [L10nKey.OpenMonitor] = "開啟監控面板", [L10nKey.DesktopWidget] = "桌面小工具",
                [L10nKey.Settings] = "設定", [L10nKey.Quit] = "結束 Win11Netspeed",
                [L10nKey.TabNetwork] = "網路", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "記憶體",
                [L10nKey.TabBattery] = "電池", [L10nKey.TabFan] = "風扇", [L10nKey.TabBlocked] = "已封鎖",
                [L10nKey.KeepScreenAwake] = "保持螢幕恆亮",
                [L10nKey.CurrentSpeed] = "目前網速", [L10nKey.TotalTraffic] = "總流量",
                [L10nKey.UnblockButton] = "解除封鎖", [L10nKey.CheckUpdateBtn] = "檢查更新",
                [L10nKey.UpdateNowBtn] = "立即更新", [L10nKey.DevelopedBy] = "由 trisanghy 開發",
                [L10nKey.OpenLinkBtn] = "查看 ↗"
            },
            [AppLanguage.Ja] = new()
            {
                [L10nKey.OpenMonitor] = "モニターを開く", [L10nKey.DesktopWidget] = "デスクトップウィジェット",
                [L10nKey.Settings] = "設定", [L10nKey.Quit] = "終了",
                [L10nKey.TabNetwork] = "通信", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "メモリ",
                [L10nKey.TabBattery] = "バッテリー", [L10nKey.TabFan] = "ファン", [L10nKey.TabBlocked] = "遮断済み",
                [L10nKey.KeepScreenAwake] = "画面をスリープしない",
                [L10nKey.CurrentSpeed] = "現在速度", [L10nKey.TotalTraffic] = "合計通信量",
                [L10nKey.UnblockButton] = "解除", [L10nKey.CheckUpdateBtn] = "確認",
                [L10nKey.UpdateNowBtn] = "今すぐ更新", [L10nKey.DevelopedBy] = "開発: trisanghy",
                [L10nKey.OpenLinkBtn] = "開く ↗"
            },
            [AppLanguage.Ko] = new()
            {
                [L10nKey.OpenMonitor] = "모니터 열기", [L10nKey.DesktopWidget] = "데스크톱 위젯",
                [L10nKey.Settings] = "설정", [L10nKey.Quit] = "종료",
                [L10nKey.TabNetwork] = "네트워크", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "배터리", [L10nKey.TabFan] = "팬", [L10nKey.TabBlocked] = "차단됨",
                [L10nKey.KeepScreenAwake] = "화면 켜짐 유지",
                [L10nKey.CurrentSpeed] = "현재 속도", [L10nKey.TotalTraffic] = "총 사용량",
                [L10nKey.UnblockButton] = "해제", [L10nKey.CheckUpdateBtn] = "확인",
                [L10nKey.UpdateNowBtn] = "지금 업데이트", [L10nKey.DevelopedBy] = "개발: trisanghy",
                [L10nKey.OpenLinkBtn] = "열기 ↗"
            },
            [AppLanguage.Es] = new()
            {
                [L10nKey.OpenMonitor] = "Abrir monitor", [L10nKey.DesktopWidget] = "Widget de escritorio",
                [L10nKey.Settings] = "Configuración", [L10nKey.Quit] = "Salir",
                [L10nKey.TabNetwork] = "Red", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Batería", [L10nKey.TabFan] = "Vent.", [L10nKey.TabBlocked] = "Bloqueados",
                [L10nKey.KeepScreenAwake] = "Mantener pantalla activa",
                [L10nKey.UnblockButton] = "Desbloquear", [L10nKey.CheckUpdateBtn] = "Buscar",
                [L10nKey.UpdateNowBtn] = "Actualizar", [L10nKey.DevelopedBy] = "Desarrollado por trisanghy",
                [L10nKey.OpenLinkBtn] = "Ver ↗"
            },
            [AppLanguage.Fr] = new()
            {
                [L10nKey.OpenMonitor] = "Ouvrir le moniteur", [L10nKey.DesktopWidget] = "Widget bureau",
                [L10nKey.Settings] = "Paramètres", [L10nKey.Quit] = "Quitter",
                [L10nKey.TabNetwork] = "Réseau", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Batterie", [L10nKey.TabFan] = "Vent.", [L10nKey.TabBlocked] = "Bloqués",
                [L10nKey.KeepScreenAwake] = "Garder l’écran allumé",
                [L10nKey.UnblockButton] = "Débloquer", [L10nKey.CheckUpdateBtn] = "Vérifier",
                [L10nKey.UpdateNowBtn] = "Mettre à jour", [L10nKey.DevelopedBy] = "Développé par trisanghy",
                [L10nKey.OpenLinkBtn] = "Voir ↗"
            },
            [AppLanguage.De] = new()
            {
                [L10nKey.OpenMonitor] = "Monitor öffnen", [L10nKey.DesktopWidget] = "Desktop-Widget",
                [L10nKey.Settings] = "Einstellungen", [L10nKey.Quit] = "Beenden",
                [L10nKey.TabNetwork] = "Netzwerk", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Akku", [L10nKey.TabFan] = "Lüfter", [L10nKey.TabBlocked] = "Gesperrt",
                [L10nKey.KeepScreenAwake] = "Bildschirm wach halten",
                [L10nKey.UnblockButton] = "Freigeben", [L10nKey.CheckUpdateBtn] = "Prüfen",
                [L10nKey.UpdateNowBtn] = "Jetzt aktualisieren", [L10nKey.DevelopedBy] = "Entwickelt von trisanghy",
                [L10nKey.OpenLinkBtn] = "Öffnen ↗"
            },
            [AppLanguage.Ru] = new()
            {
                [L10nKey.OpenMonitor] = "Открыть монитор", [L10nKey.DesktopWidget] = "Виджет рабочего стола",
                [L10nKey.Settings] = "Настройки", [L10nKey.Quit] = "Выход",
                [L10nKey.TabNetwork] = "Сеть", [L10nKey.TabCpu] = "ЦП", [L10nKey.TabRam] = "ОЗУ",
                [L10nKey.TabBattery] = "Батарея", [L10nKey.TabFan] = "Вент.", [L10nKey.TabBlocked] = "Заблокировано",
                [L10nKey.KeepScreenAwake] = "Не выключать экран",
                [L10nKey.UnblockButton] = "Разблокировать", [L10nKey.CheckUpdateBtn] = "Проверить",
                [L10nKey.UpdateNowBtn] = "Обновить", [L10nKey.DevelopedBy] = "Разработано trisanghy",
                [L10nKey.OpenLinkBtn] = "Открыть ↗"
            },
            [AppLanguage.Pt] = new()
            {
                [L10nKey.OpenMonitor] = "Abrir monitor", [L10nKey.DesktopWidget] = "Widget da área de trabalho",
                [L10nKey.Settings] = "Configurações", [L10nKey.Quit] = "Sair",
                [L10nKey.TabNetwork] = "Rede", [L10nKey.TabCpu] = "CPU", [L10nKey.TabRam] = "RAM",
                [L10nKey.TabBattery] = "Bateria", [L10nKey.TabFan] = "Vent.", [L10nKey.TabBlocked] = "Bloqueados",
                [L10nKey.KeepScreenAwake] = "Manter tela ligada",
                [L10nKey.UnblockButton] = "Desbloquear", [L10nKey.CheckUpdateBtn] = "Verificar",
                [L10nKey.UpdateNowBtn] = "Atualizar agora", [L10nKey.DevelopedBy] = "Desenvolvido por trisanghy",
                [L10nKey.OpenLinkBtn] = "Abrir ↗"
            }
        };

        public static string S(L10nKey key, AppLanguage? langOverride = null)
        {
            var lang = langOverride ?? AppSettings.Shared.Language;
            if (Table.TryGetValue(lang, out var dict) && dict.TryGetValue(key, out var val))
                return val;
            if (Table[AppLanguage.En].TryGetValue(key, out var en))
                return en;
            return key.ToString();
        }

        public static string Format(L10nKey key, params object[] args)
            => string.Format(S(key), args);
    }
}
