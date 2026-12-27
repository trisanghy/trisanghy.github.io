using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace Win11NetspeedFull
{
    [Flags]
    public enum HotkeyMods
    {
        None = 0,
        Alt = 1,
        Ctrl = 2,
        Shift = 4,
        Win = 8
    }

    public sealed class HotkeyBinding
    {
        public int VkCode { get; set; }
        public HotkeyMods Mods { get; set; }
        public bool Enabled { get; set; } = true;

        public static HotkeyBinding DefaultTogglePopup => new() { VkCode = 0x4D, Mods = HotkeyMods.Ctrl | HotkeyMods.Shift, Enabled = true };   // Ctrl+Shift+M
        public static HotkeyBinding DefaultTrimRam => new() { VkCode = 0x52, Mods = HotkeyMods.Ctrl | HotkeyMods.Shift, Enabled = true };       // Ctrl+Shift+R
        public static HotkeyBinding DefaultToggleOverlay => new() { VkCode = 0x4F, Mods = HotkeyMods.Ctrl | HotkeyMods.Shift, Enabled = true }; // Ctrl+Shift+O

        public string DisplayString()
        {
            if (!Enabled || VkCode == 0) return "Tắt";
            var parts = new System.Collections.Generic.List<string>();
            if ((Mods & HotkeyMods.Ctrl) != 0) parts.Add("Ctrl");
            if ((Mods & HotkeyMods.Alt) != 0) parts.Add("Alt");
            if ((Mods & HotkeyMods.Shift) != 0) parts.Add("Shift");
            if ((Mods & HotkeyMods.Win) != 0) parts.Add("Win");
            parts.Add(KeyNameFromVk(VkCode));
            return string.Join("+", parts);
        }

        public static string KeyNameFromVk(int vk)
        {
            if (vk >= 0x30 && vk <= 0x39) return ((char)vk).ToString();
            if (vk >= 0x41 && vk <= 0x5A) return ((char)vk).ToString();
            if (vk >= 0x70 && vk <= 0x7B) return $"F{vk - 0x6F}";
            return vk switch
            {
                0x20 => "Space",
                0x0D => "Enter",
                0x09 => "Tab",
                0xC0 => "`",
                0xBD => "-",
                0xBB => "=",
                _ => $"Key{vk:X2}"
            };
        }
    }

    /// <summary>
    /// Low-level WH_KEYBOARD_LL global hotkey manager: truly overrides Windows & foreground app shortcuts.
    /// </summary>
    public sealed class GlobalSystemHotkeyManager
    {
        public static readonly GlobalSystemHotkeyManager Shared = new();

        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_SYSKEYDOWN = 0x0104;

        private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct KBDLLHOOKSTRUCT
        {
            public uint vkCode;
            public uint scanCode;
            public uint flags;
            public uint time;
            public UIntPtr dwExtraInfo;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool UnhookWindowsHookEx(IntPtr hhk);

        [DllImport("user32.dll")]
        private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        private static extern IntPtr GetModuleHandle(string? lpModuleName);

        [DllImport("psapi.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool EmptyWorkingSet(IntPtr hProcess);

        private IntPtr _hookId = IntPtr.Zero;
        private LowLevelKeyboardProc? _proc;
        public bool IsRecording { get; set; }

        public event Action? TogglePopupTriggered;
        public event Action? TrimRamTriggered;
        public event Action? ToggleOverlayTriggered;

        private GlobalSystemHotkeyManager() { }

        public void Start()
        {
            if (_hookId != IntPtr.Zero) return;
            _proc = HookCallback;
            using var curProc = Process.GetCurrentProcess();
            using var curMod = curProc.MainModule;
            _hookId = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(curMod?.ModuleName), 0);
        }

        public void Stop()
        {
            if (_hookId != IntPtr.Zero)
            {
                UnhookWindowsHookEx(_hookId);
                _hookId = IntPtr.Zero;
            }
        }

        private static HotkeyMods CurrentMods()
        {
            var m = HotkeyMods.None;
            if ((GetAsyncKeyState(0x11) & 0x8000) != 0) m |= HotkeyMods.Ctrl;
            if ((GetAsyncKeyState(0x12) & 0x8000) != 0) m |= HotkeyMods.Alt;
            if ((GetAsyncKeyState(0x10) & 0x8000) != 0) m |= HotkeyMods.Shift;
            if ((GetAsyncKeyState(0x5B) & 0x8000) != 0 || (GetAsyncKeyState(0x5C) & 0x8000) != 0) m |= HotkeyMods.Win;
            return m;
        }

        private IntPtr HookCallback(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0 && !IsRecording && (wParam == (IntPtr)WM_KEYDOWN || wParam == (IntPtr)WM_SYSKEYDOWN))
            {
                var info = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
                int vk = (int)info.vkCode;
                if (vk != 0x10 && vk != 0x11 && vk != 0x12 && vk != 0x5B && vk != 0x5C &&
                    vk != 0xA0 && vk != 0xA1 && vk != 0xA2 && vk != 0xA3 && vk != 0xA4 && vk != 0xA5)
                {
                    var mods = CurrentMods();
                    var d = AppSettings.Shared.Data;
                    Action? hit = null;
                    if (Matches(d.HotkeyTogglePopup, vk, mods)) hit = () => TogglePopupTriggered?.Invoke();
                    else if (Matches(d.HotkeyTrimRam, vk, mods)) hit = () => TrimRamTriggered?.Invoke();
                    else if (Matches(d.HotkeyToggleOverlay, vk, mods)) hit = () => ToggleOverlayTriggered?.Invoke();

                    if (hit != null)
                    {
                        var disp = Application.Current?.Dispatcher;
                        if (disp != null) disp.BeginInvoke(hit);
                        else hit();
                        return (IntPtr)1; // Swallow key to override system/app shortcut!
                    }
                }
            }
            return CallNextHookEx(_hookId, nCode, wParam, lParam);
        }

        public static bool Matches(HotkeyBinding? b, int vk, HotkeyMods mods)
        {
            return b != null && b.Enabled && b.VkCode == vk && b.Mods == mods;
        }

        public static void TrimWorkingSetsBackground()
        {
            System.Threading.Tasks.Task.Run(() =>
            {
                foreach (var p in Process.GetProcesses())
                {
                    try { EmptyWorkingSet(p.Handle); } catch { }
                    finally { try { p.Dispose(); } catch { } }
                }
            });
        }

        public static UIElement BuildRecorderRow(string label, HotkeyBinding current, HotkeyBinding fallback, ThemePalette pal, Action<HotkeyBinding> onChanged)
        {
            var g = new Grid { Height = 36, Margin = new Thickness(12, 0, 12, 0) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var tb = new TextBlock
            {
                Text = label,
                FontSize = 12,
                Foreground = pal.TextPrimary,
                VerticalAlignment = VerticalAlignment.Center
            };
            g.Children.Add(tb);

            var recBtn = new Button
            {
                Content = current.DisplayString(),
                MinWidth = 112,
                Height = 24,
                Padding = new Thickness(10, 0, 10, 0),
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                Foreground = Brushes.White,
                Background = current.Enabled ? pal.Accent : pal.TextTertiary,
                BorderThickness = new Thickness(0),
                Cursor = Cursors.Hand,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 6, 0)
            };
            Grid.SetColumn(recBtn, 1);

            bool capturing = false;
            recBtn.Click += (_, _) =>
            {
                capturing = !capturing;
                Shared.IsRecording = capturing;
                recBtn.Content = capturing ? "Nhấn phím..." : current.DisplayString();
                recBtn.Background = capturing ? pal.Orange : (current.Enabled ? pal.Accent : pal.TextTertiary);
                if (capturing) recBtn.Focus();
            };
            recBtn.LostKeyboardFocus += (_, _) =>
            {
                if (!capturing) return;
                capturing = false;
                Shared.IsRecording = false;
                recBtn.Content = current.DisplayString();
                recBtn.Background = current.Enabled ? pal.Accent : pal.TextTertiary;
            };
            recBtn.PreviewKeyDown += (_, e) =>
            {
                if (!capturing) return;
                e.Handled = true;
                var key = (e.Key == Key.System) ? e.SystemKey : e.Key;
                if (key == Key.LeftCtrl || key == Key.RightCtrl || key == Key.LeftAlt || key == Key.RightAlt ||
                    key == Key.LeftShift || key == Key.RightShift || key == Key.LWin || key == Key.RWin)
                    return;

                if (key == Key.Escape)
                {
                    capturing = false;
                    Shared.IsRecording = false;
                    recBtn.Content = current.DisplayString();
                    recBtn.Background = current.Enabled ? pal.Accent : pal.TextTertiary;
                    return;
                }

                if (key == Key.Back && Keyboard.Modifiers == ModifierKeys.None)
                {
                    var off = new HotkeyBinding { VkCode = 0, Mods = HotkeyMods.None, Enabled = false };
                    current = off;
                    capturing = false;
                    Shared.IsRecording = false;
                    recBtn.Content = off.DisplayString();
                    recBtn.Background = pal.TextTertiary;
                    onChanged(off);
                    return;
                }

                var mods = HotkeyMods.None;
                if ((Keyboard.Modifiers & ModifierKeys.Control) != 0) mods |= HotkeyMods.Ctrl;
                if ((Keyboard.Modifiers & ModifierKeys.Alt) != 0) mods |= HotkeyMods.Alt;
                if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0) mods |= HotkeyMods.Shift;
                if ((Keyboard.Modifiers & ModifierKeys.Windows) != 0) mods |= HotkeyMods.Win;

                int vk = KeyInterop.VirtualKeyFromKey(key);
                bool isFn = vk >= 0x70 && vk <= 0x7B;
                if (mods == HotkeyMods.None && !isFn) return;

                var next = new HotkeyBinding { VkCode = vk, Mods = mods, Enabled = true };
                current = next;
                capturing = false;
                Shared.IsRecording = false;
                recBtn.Content = next.DisplayString();
                recBtn.Background = pal.Accent;
                onChanged(next);
            };
            g.Children.Add(recBtn);

            var rstBtn = new Button
            {
                Content = "↺",
                Width = 26,
                Height = 24,
                FontSize = 12,
                Foreground = pal.TextSecondary,
                Background = Brushes.Transparent,
                BorderBrush = pal.DividerBrush,
                BorderThickness = new Thickness(1),
                Cursor = Cursors.Hand,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(rstBtn, 2);
            rstBtn.Click += (_, _) =>
            {
                capturing = false;
                Shared.IsRecording = false;
                current = fallback;
                recBtn.Content = fallback.DisplayString();
                recBtn.Background = pal.Accent;
                onChanged(fallback);
            };
            g.Children.Add(rstBtn);

            return g;
        }
    }
}
