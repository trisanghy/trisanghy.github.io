using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Win11NetspeedFull
{
    internal static class NativeWin32
    {
        [StructLayout(LayoutKind.Sequential)]
        public struct FILETIME { public uint Low; public uint High; public ulong ToUInt64() => ((ulong)High << 32) | Low; }

        [StructLayout(LayoutKind.Sequential)]
        public struct MEMORYSTATUSEX
        {
            public uint dwLength, dwMemoryLoad;
            public ulong ullTotalPhys, ullAvailPhys, ullTotalPageFile, ullAvailPageFile, ullTotalVirtual, ullAvailVirtual, ullAvailExtendedVirtual;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct SYSTEM_POWER_STATUS
        {
            public byte ACLineStatus, BatteryFlag, BatteryLifePercent, SystemStatusFlag;
            public int BatteryLifeTime, BatteryFullLifeTime;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct IO_COUNTERS
        {
            public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
            public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
        }

        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GetSystemTimes(out FILETIME idleTime, out FILETIME kernelTime, out FILETIME userTime);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS lpSystemPowerStatus);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GetProcessIoCounters(IntPtr hProcess, out IO_COUNTERS ioCounters);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern bool QueryFullProcessImageName(IntPtr hProcess, uint dwFlags, StringBuilder lpExeName, ref uint lpdwSize);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool CloseHandle(IntPtr hObject);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr hObject);

        public const int AF_INET = 2;
        public const int AF_INET6 = 23;
        public const int TCP_TABLE_OWNER_PID_ALL = 5;
        public const int UDP_TABLE_OWNER_PID = 1;

        [DllImport("iphlpapi.dll", SetLastError = true)] public static extern uint GetExtendedTcpTable(IntPtr pTcpTable, ref int dwOutBufLen, bool sort, int ipVersion, int tblClass, uint reserved);
        [DllImport("iphlpapi.dll", SetLastError = true)] public static extern uint GetExtendedUdpTable(IntPtr pUdpTable, ref int dwOutBufLen, bool sort, int ipVersion, int tblClass, uint reserved);

        public static readonly Guid GUID_DEVCLASS_BATTERY = new(0x72631e54, 0x78a4, 0x11d0, 0xbc, 0xf7, 0x00, 0xaa, 0x00, 0xb7, 0xb3, 0x2a);
        public const uint DIGCF_PRESENT = 0x02, DIGCF_DEVICEINTERFACE = 0x10;
        public const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
        public const uint FILE_SHARE_READ = 1, FILE_SHARE_WRITE = 2, OPEN_EXISTING = 3, FILE_ATTRIBUTE_NORMAL = 0x80;
        public const uint IOCTL_BATTERY_QUERY_TAG = 0x00294040, IOCTL_BATTERY_QUERY_INFORMATION = 0x00294044, IOCTL_BATTERY_QUERY_STATUS = 0x0029404C;

        [StructLayout(LayoutKind.Sequential)] public struct SP_DEVICE_INTERFACE_DATA { public uint cbSize; public Guid InterfaceClassGuid; public uint Flags; public IntPtr Reserved; }
        [StructLayout(LayoutKind.Sequential)] public struct BATTERY_QUERY_INFORMATION { public uint BatteryTag; public int InformationLevel; public int AtRate; }
        [StructLayout(LayoutKind.Sequential)]
        public struct BATTERY_INFORMATION
        {
            public uint Capabilities; public byte Technology;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 3)] public byte[] Reserved;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 4)] public byte[] Chemistry;
            public uint DesignedCapacity, FullChargedCapacity, DefaultAlert1, DefaultAlert2, CriticalBias, CycleCount;
        }
        [StructLayout(LayoutKind.Sequential)] public struct BATTERY_WAIT_STATUS { public uint BatteryTag, Timeout, PowerState, LowCapacity, HighCapacity; }
        [StructLayout(LayoutKind.Sequential)] public struct BATTERY_STATUS { public uint PowerState, Capacity, Voltage; public int Rate; }

        [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern IntPtr SetupDiGetClassDevs(ref Guid classGuid, IntPtr enumerator, IntPtr hwndParent, uint flags);
        [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern bool SetupDiEnumDeviceInterfaces(IntPtr deviceInfoSet, IntPtr deviceInfoData, ref Guid interfaceClassGuid, uint memberIndex, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData);
        [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr deviceInfoSet, ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData, IntPtr detailData, uint detailDataSize, out uint requiredSize, IntPtr deviceInfoData);
        [DllImport("setupapi.dll", SetLastError = true)] public static extern bool SetupDiDestroyDeviceInfoList(IntPtr deviceInfoSet);
        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern IntPtr CreateFile(string lpFileName, uint dwDesiredAccess, uint dwShareMode, IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool DeviceIoControl(IntPtr hDevice, uint dwIoControlCode, IntPtr lpInBuffer, uint nInBufferSize, IntPtr lpOutBuffer, uint nOutBufferSize, out uint lpBytesReturned, IntPtr lpOverlapped);

        public static string? GetProcessExePath(int pid)
        {
            if (pid <= 4) return null;
            IntPtr h = OpenProcess(0x1000, false, pid);
            if (h == IntPtr.Zero) return null;
            try
            {
                var sb = new StringBuilder(1024);
                uint sz = (uint)sb.Capacity;
                if (QueryFullProcessImageName(h, 0, sb, ref sz)) return sb.ToString();
            }
            catch { }
            finally { CloseHandle(h); }
            return null;
        }

        public static ulong GetProcessTotalIoBytes(int pid)
        {
            if (pid <= 4) return 0;
            IntPtr h = OpenProcess(0x1000, false, pid);
            if (h == IntPtr.Zero) return 0;
            try { if (GetProcessIoCounters(h, out var io)) return io.ReadTransferCount + io.WriteTransferCount + io.OtherTransferCount; }
            catch { }
            finally { CloseHandle(h); }
            return 0;
        }

        public static Dictionary<int, int> GetActiveSocketCountsByPid()
        {
            var counts = new Dictionary<int, int>();
            ScanTable(AF_INET, TCP_TABLE_OWNER_PID_ALL, true, 24, 20, counts);
            ScanTable(AF_INET6, TCP_TABLE_OWNER_PID_ALL, true, 56, 52, counts);
            ScanTable(AF_INET, UDP_TABLE_OWNER_PID, false, 12, 8, counts);
            ScanTable(AF_INET6, UDP_TABLE_OWNER_PID, false, 28, 24, counts);
            return counts;
        }

        private static void ScanTable(int af, int tblClass, bool isTcp, int rowSize, int pidOffset, Dictionary<int, int> counts)
        {
            try
            {
                int bufSize = 0;
                _ = isTcp ? GetExtendedTcpTable(IntPtr.Zero, ref bufSize, false, af, tblClass, 0)
                          : GetExtendedUdpTable(IntPtr.Zero, ref bufSize, false, af, tblClass, 0);
                if (bufSize <= 4 || bufSize > 16 * 1024 * 1024) return;
                IntPtr buf = Marshal.AllocHGlobal(bufSize);
                try
                {
                    uint ret = isTcp ? GetExtendedTcpTable(buf, ref bufSize, false, af, tblClass, 0)
                                     : GetExtendedUdpTable(buf, ref bufSize, false, af, tblClass, 0);
                    if (ret != 0) return;
                    int count = Math.Min(Marshal.ReadInt32(buf), (bufSize - 4) / rowSize);
                    IntPtr rowPtr = IntPtr.Add(buf, 4);
                    for (int i = 0; i < count; i++)
                    {
                        int pid = Marshal.ReadInt32(rowPtr, pidOffset);
                        if (pid > 4) counts[pid] = counts.TryGetValue(pid, out var c) ? c + 1 : 1;
                        rowPtr = IntPtr.Add(rowPtr, rowSize);
                    }
                }
                finally { Marshal.FreeHGlobal(buf); }
            }
            catch { }
        }
    }

    public sealed class BatteryStatus
    {
        public bool HasBattery { get; init; }
        public int Percent { get; init; } = 100;
        public bool IsCharging { get; init; }
        public bool IsPluggedIn { get; init; } = true;
        public bool IsFullyCharged { get; init; } = true;
        public double PowerWatts { get; init; }
        public double BatteryVoltageV { get; init; }
        public double BatteryAmps { get; init; }
        public int? HealthPercent { get; init; }
        public int? CycleCount { get; init; }
        public double? TemperatureC { get; init; }
        public int? MinutesRemaining { get; init; }
        public int? MinutesToFull { get; init; }

        public static readonly BatteryStatus DesktopAC = new() { HasBattery = false, Percent = 100, IsPluggedIn = true, IsFullyCharged = true };
    }

    public static class BatteryMonitor
    {
        public static BatteryStatus Read()
        {
            if (!NativeWin32.GetSystemPowerStatus(out var sps)) return BatteryStatus.DesktopAC;
            bool hasBattery = (sps.BatteryFlag & 128) == 0 && sps.BatteryLifePercent <= 100;
            if (!hasBattery) return BatteryStatus.DesktopAC;

            int pct = RuntimeCompat.Clamp((int)sps.BatteryLifePercent, 0, 100);
            bool plugged = sps.ACLineStatus == 1;
            bool charging = (sps.BatteryFlag & 8) != 0;
            bool full = plugged && pct >= 99 && !charging;

            double powerWatts = 0, voltageV = 0, amps = 0;
            int? healthPct = null, cycles = null, minToFull = null;
            double? tempC = null;
            int? minRem = (!plugged && sps.BatteryLifeTime > 0 && sps.BatteryLifeTime < 86400 * 3) ? sps.BatteryLifeTime / 60 : null;

            try
            {
                Guid guid = NativeWin32.GUID_DEVCLASS_BATTERY;
                IntPtr hdev = NativeWin32.SetupDiGetClassDevs(ref guid, IntPtr.Zero, IntPtr.Zero, NativeWin32.DIGCF_PRESENT | NativeWin32.DIGCF_DEVICEINTERFACE);
                if (hdev != IntPtr.Zero && hdev != new IntPtr(-1))
                {
                    try
                    {
                        var did = new NativeWin32.SP_DEVICE_INTERFACE_DATA { cbSize = (uint)Marshal.SizeOf<NativeWin32.SP_DEVICE_INTERFACE_DATA>() };
                        if (NativeWin32.SetupDiEnumDeviceInterfaces(hdev, IntPtr.Zero, ref guid, 0, ref did))
                        {
                            NativeWin32.SetupDiGetDeviceInterfaceDetail(hdev, ref did, IntPtr.Zero, 0, out uint reqSize, IntPtr.Zero);
                            if (reqSize > 4 && reqSize <= 4096)
                            {
                                IntPtr detailBuf = Marshal.AllocHGlobal((int)reqSize);
                                try
                                {
                                    Marshal.WriteInt32(detailBuf, IntPtr.Size == 8 ? 8 : 6);
                                    if (NativeWin32.SetupDiGetDeviceInterfaceDetail(hdev, ref did, detailBuf, reqSize, out _, IntPtr.Zero))
                                    {
                                        string? devPath = Marshal.PtrToStringUni(IntPtr.Add(detailBuf, 4));
                                        if (!string.IsNullOrEmpty(devPath))
                                        {
                                            IntPtr hBat = NativeWin32.CreateFile(devPath, NativeWin32.GENERIC_READ | NativeWin32.GENERIC_WRITE,
                                                NativeWin32.FILE_SHARE_READ | NativeWin32.FILE_SHARE_WRITE, IntPtr.Zero, NativeWin32.OPEN_EXISTING, NativeWin32.FILE_ATTRIBUTE_NORMAL, IntPtr.Zero);
                                            if (hBat != IntPtr.Zero && hBat != new IntPtr(-1))
                                            {
                                                try
                                                {
                                                    IntPtr pWait = Marshal.AllocHGlobal(4), pTag = Marshal.AllocHGlobal(4);
                                                    uint tag = 0;
                                                    try
                                                    {
                                                        Marshal.WriteInt32(pWait, 0);
                                                        if (NativeWin32.DeviceIoControl(hBat, NativeWin32.IOCTL_BATTERY_QUERY_TAG, pWait, 4, pTag, 4, out _, IntPtr.Zero))
                                                            tag = (uint)Marshal.ReadInt32(pTag);
                                                    }
                                                    finally { Marshal.FreeHGlobal(pWait); Marshal.FreeHGlobal(pTag); }

                                                    if (tag != 0)
                                                    {
                                                        uint fullCap = 0;
                                                        var bqi = new NativeWin32.BATTERY_QUERY_INFORMATION { BatteryTag = tag, InformationLevel = 0 };
                                                        IntPtr pBqi = Marshal.AllocHGlobal(Marshal.SizeOf<NativeWin32.BATTERY_QUERY_INFORMATION>());
                                                        IntPtr pBi = Marshal.AllocHGlobal(Marshal.SizeOf<NativeWin32.BATTERY_INFORMATION>());
                                                        try
                                                        {
                                                            Marshal.StructureToPtr(bqi, pBqi, false);
                                                            if (NativeWin32.DeviceIoControl(hBat, NativeWin32.IOCTL_BATTERY_QUERY_INFORMATION,
                                                                pBqi, (uint)Marshal.SizeOf<NativeWin32.BATTERY_QUERY_INFORMATION>(),
                                                                pBi, (uint)Marshal.SizeOf<NativeWin32.BATTERY_INFORMATION>(), out _, IntPtr.Zero))
                                                            {
                                                                var bi = Marshal.PtrToStructure<NativeWin32.BATTERY_INFORMATION>(pBi);
                                                                fullCap = bi.FullChargedCapacity;
                                                                if (bi.DesignedCapacity > 0 && bi.FullChargedCapacity > 0)
                                                                    healthPct = RuntimeCompat.Clamp((int)Math.Round(bi.FullChargedCapacity * 100.0 / bi.DesignedCapacity), 1, 100);
                                                                if (bi.CycleCount > 0) cycles = (int)bi.CycleCount;
                                                            }
                                                            bqi.InformationLevel = 2;
                                                            Marshal.StructureToPtr(bqi, pBqi, false);
                                                            IntPtr pTemp = Marshal.AllocHGlobal(4);
                                                            try
                                                            {
                                                                if (NativeWin32.DeviceIoControl(hBat, NativeWin32.IOCTL_BATTERY_QUERY_INFORMATION,
                                                                    pBqi, (uint)Marshal.SizeOf<NativeWin32.BATTERY_QUERY_INFORMATION>(), pTemp, 4, out _, IntPtr.Zero))
                                                                {
                                                                    double c = (uint)Marshal.ReadInt32(pTemp) / 10.0 - 273.15;
                                                                    if (c > -10 && c < 95) tempC = c;
                                                                }
                                                            }
                                                            finally { Marshal.FreeHGlobal(pTemp); }
                                                        }
                                                        finally { Marshal.FreeHGlobal(pBqi); Marshal.FreeHGlobal(pBi); }

                                                        var bws = new NativeWin32.BATTERY_WAIT_STATUS { BatteryTag = tag };
                                                        IntPtr pBws = Marshal.AllocHGlobal(Marshal.SizeOf<NativeWin32.BATTERY_WAIT_STATUS>());
                                                        IntPtr pBs = Marshal.AllocHGlobal(Marshal.SizeOf<NativeWin32.BATTERY_STATUS>());
                                                        try
                                                        {
                                                            Marshal.StructureToPtr(bws, pBws, false);
                                                            if (NativeWin32.DeviceIoControl(hBat, NativeWin32.IOCTL_BATTERY_QUERY_STATUS,
                                                                pBws, (uint)Marshal.SizeOf<NativeWin32.BATTERY_WAIT_STATUS>(),
                                                                pBs, (uint)Marshal.SizeOf<NativeWin32.BATTERY_STATUS>(), out _, IntPtr.Zero))
                                                            {
                                                                var bs = Marshal.PtrToStructure<NativeWin32.BATTERY_STATUS>(pBs);
                                                                if (bs.Voltage > 1000 && bs.Voltage < 50000) voltageV = bs.Voltage / 1000.0;
                                                                if (bs.Rate != int.MinValue && Math.Abs(bs.Rate) < 500_000)
                                                                {
                                                                    powerWatts = bs.Rate / 1000.0;
                                                                    if (!plugged && powerWatts > 0) powerWatts = -powerWatts;
                                                                    if (voltageV > 1.0) amps = powerWatts / voltageV;
                                                                }
                                                                if (charging && powerWatts > 0.5 && fullCap > bs.Capacity && bs.Capacity > 0)
                                                                {
                                                                    int mins = (int)Math.Round((fullCap - bs.Capacity) / (powerWatts * 1000.0) * 60.0);
                                                                    if (mins > 0 && mins < 1440) minToFull = mins;
                                                                }
                                                            }
                                                        }
                                                        finally { Marshal.FreeHGlobal(pBws); Marshal.FreeHGlobal(pBs); }
                                                    }
                                                }
                                                finally { NativeWin32.CloseHandle(hBat); }
                                            }
                                        }
                                    }
                                }
                                finally { Marshal.FreeHGlobal(detailBuf); }
                            }
                        }
                    }
                    finally { NativeWin32.SetupDiDestroyDeviceInfoList(hdev); }
                }
            }
            catch { }

            return new BatteryStatus
            {
                HasBattery = true, Percent = pct, IsCharging = charging, IsPluggedIn = plugged, IsFullyCharged = full,
                PowerWatts = powerWatts, BatteryVoltageV = voltageV, BatteryAmps = amps,
                HealthPercent = healthPct, CycleCount = cycles, TemperatureC = tempC,
                MinutesRemaining = minRem, MinutesToFull = minToFull
            };
        }
    }

    public sealed class SystemNetworkMonitor
    {
        private ulong _prevRx, _prevTx;
        private double _prevSec;
        private bool _hasBaseline;

        public void Reset() => _hasBaseline = false;

        public (double DownBps, double UpBps, ulong DeltaRx, ulong DeltaTx) Sample()
        {
            ulong rx = 0, tx = 0;
            try
            {
                foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (nic.OperationalStatus != OperationalStatus.Up) continue;
                    if (nic.NetworkInterfaceType is NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel) continue;
                    var stats = nic.GetIPStatistics();
                    if (stats.BytesReceived > 0) rx += (ulong)stats.BytesReceived;
                    if (stats.BytesSent > 0) tx += (ulong)stats.BytesSent;
                }
            }
            catch { }

            double now = Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
            if (!_hasBaseline) { _prevRx = rx; _prevTx = tx; _prevSec = now; _hasBaseline = true; return (0, 0, 0, 0); }

            double dt = Math.Max(0.2, now - _prevSec);
            ulong dRx = rx >= _prevRx ? rx - _prevRx : 0;
            ulong dTx = tx >= _prevTx ? tx - _prevTx : 0;
            _prevRx = rx; _prevTx = tx; _prevSec = now;
            return (dRx / dt, dTx / dt, dRx, dTx);
        }
    }

    public sealed class SystemResourceSampler
    {
        private ulong _prevIdle, _prevKernel, _prevUser;
        private bool _hasCpuBaseline;

        public void Reset() => _hasCpuBaseline = false;

        public double SampleCpuPercent()
        {
            if (!NativeWin32.GetSystemTimes(out var idle, out var kernel, out var user)) return 0;
            ulong i = idle.ToUInt64(), k = kernel.ToUInt64(), u = user.ToUInt64();
            if (!_hasCpuBaseline) { _prevIdle = i; _prevKernel = k; _prevUser = u; _hasCpuBaseline = true; return 0; }
            ulong dIdle = i >= _prevIdle ? i - _prevIdle : 0;
            ulong dKernel = k >= _prevKernel ? k - _prevKernel : 0;
            ulong dUser = u >= _prevUser ? u - _prevUser : 0;
            _prevIdle = i; _prevKernel = k; _prevUser = u;
            ulong total = dKernel + dUser;
            return total == 0 ? 0 : RuntimeCompat.Clamp(((total > dIdle ? total - dIdle : 0UL) * 100.0) / total, 0, 100);
        }

        public (ulong UsedBytes, ulong TotalBytes) SampleMemory()
        {
            var mem = new NativeWin32.MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<NativeWin32.MEMORYSTATUSEX>() };
            if (!NativeWin32.GlobalMemoryStatusEx(ref mem)) return (0, 1);
            return (mem.ullTotalPhys >= mem.ullAvailPhys ? mem.ullTotalPhys - mem.ullAvailPhys : 0, mem.ullTotalPhys);
        }
    }

    public static class SystemSafetyGuard
    {
        private static readonly HashSet<string> CriticalProcessNames = new(StringComparer.OrdinalIgnoreCase)
        {
            "system", "idle", "registry", "memory compression", "secure system",
            "smss", "csrss", "wininit", "winlogon", "services", "lsass", "lsaiso",
            "svchost", "dwm", "explorer", "fontdrvhost", "sihost", "ctfmon",
            "taskhostw", "audiodg", "conhost", "runtimebroker", "shellhost",
            "startmenuexperiencehost", "shellexperiencehost", "searchhost",
            "textinputhost", "msmpeng", "nissrv", "securityhealthservice",
            "wudfhost", "spoolsv", "dashost", "dllhost", "win11netspeedfull", "win11netspeed"
        };

        public static bool IsProtectedSystemTarget(string displayName, string? exePath, IReadOnlyCollection<int> pids)
        {
            int selfPid = RuntimeCompat.ProcessId;
            foreach (var p in pids) if (p <= 4 || p == selfPid) return true;
            if (CriticalProcessNames.Contains(Path.GetFileNameWithoutExtension(displayName.Trim()))) return true;
            if (!string.IsNullOrEmpty(exePath))
            {
                string safeExe = exePath!;
                if (CriticalProcessNames.Contains(Path.GetFileNameWithoutExtension(safeExe))) return true;
                string lower = safeExe.ToLowerInvariant();
                if (lower.Contains(@"\windows\system32\") &&
                    (lower.EndsWith("svchost.exe") || lower.EndsWith("lsass.exe") || lower.EndsWith("csrss.exe") ||
                     lower.EndsWith("dwm.exe") || lower.EndsWith("services.exe") || lower.EndsWith("winlogon.exe")))
                    return true;
            }
            return false;
        }
    }

    public sealed class AppTarget
    {
        public string Key { get; init; } = "";
        public string DisplayName { get; init; } = "";
        public string? ExePath { get; init; }
        public List<int> Pids { get; init; } = new();

        public bool IsProtectedSystem => SystemSafetyGuard.IsProtectedSystemTarget(DisplayName, ExePath, Pids);
        public bool CanBlock => !IsProtectedSystem && !string.IsNullOrEmpty(ExePath);
        public bool CanClose => !IsProtectedSystem && Pids.Count > 0;
    }

    public static class AppTerminator
    {
        public static void TerminateAll(AppTarget target, Action? onDone = null)
        {
            if (target.IsProtectedSystem) { onDone?.Invoke(); return; }
            Task.Run(() =>
            {
                int selfPid = RuntimeCompat.ProcessId;
                var pids = new HashSet<int>(target.Pids.Where(p => p > 4 && p != selfPid));
                if (!string.IsNullOrEmpty(target.ExePath))
                {
                    foreach (var p in Process.GetProcesses())
                    {
                        try
                        {
                            if (p.Id <= 4 || p.Id == selfPid) continue;
                            var ep = NativeWin32.GetProcessExePath(p.Id);
                            if (!string.IsNullOrEmpty(ep) && string.Equals(ep, target.ExePath, StringComparison.OrdinalIgnoreCase))
                                pids.Add(p.Id);
                        }
                        catch { }
                        finally { p.Dispose(); }
                    }
                }
                foreach (var pid in pids) { try { using var p = Process.GetProcessById(pid); p.CloseMainWindow(); } catch { } }
                Thread.Sleep(250);
                foreach (var pid in pids) { try { using var p = Process.GetProcessById(pid); if (!p.HasExited) RuntimeCompat.KillProcessTree(p); } catch { } }
                Thread.Sleep(100);
                if (onDone != null) Application.Current?.Dispatcher.BeginInvoke(onDone);
            });
        }
    }

    public sealed class BlockedAppRecord
    {
        public string Key { get; set; } = "";
        public string DisplayName { get; set; } = "";
        public string ExePath { get; set; } = "";
        public string RuleBaseName { get; set; } = "";
        public DateTime BlockedAt { get; set; } = DateTime.UtcNow;
    }

    public sealed class AppNetworkBlocker
    {
        public static readonly AppNetworkBlocker Shared = new();
        private static string StorePath => Path.Combine(AppSettings.AppDataDir, "blocked_apps.json");

        private readonly object _lock = new();
        private readonly Dictionary<string, BlockedAppRecord> _records = new(StringComparer.OrdinalIgnoreCase);
        public event Action? BlockedListChanged;

        private AppNetworkBlocker() { Load(); }

        public static bool IsElevated()
        {
            try { using var id = WindowsIdentity.GetCurrent(); return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator); }
            catch { return false; }
        }

        public static string MakeRuleBaseName(string exePath)
        {
            var hex = RuntimeCompat.Sha256Hex(Encoding.UTF8.GetBytes(exePath.ToLowerInvariant()))[..12];
            return $"Win11NetspeedFull_Block_{hex}";
        }

        public static string BuildFirewallAddCommands(string ruleBase, string exePath)
        {
            string safePath = exePath.Replace("\"", "");
            return
                $"netsh advfirewall firewall delete rule name=\"{ruleBase}_OUT\" >nul 2>&1 & " +
                $"netsh advfirewall firewall delete rule name=\"{ruleBase}_IN\" >nul 2>&1 & " +
                $"netsh advfirewall firewall add rule name=\"{ruleBase}_OUT\" dir=out action=block program=\"{safePath}\" enable=yes profile=any & " +
                $"netsh advfirewall firewall add rule name=\"{ruleBase}_IN\" dir=in action=block program=\"{safePath}\" enable=yes profile=any";
        }

        public static string BuildFirewallDeleteCommands(string ruleBase) =>
            $"netsh advfirewall firewall delete rule name=\"{ruleBase}_OUT\" & netsh advfirewall firewall delete rule name=\"{ruleBase}_IN\"";

        public List<BlockedAppRecord> GetBlockedRecords() { lock (_lock) return _records.Values.OrderByDescending(r => r.BlockedAt).ToList(); }
        public bool IsBlocked(string key) { lock (_lock) return _records.ContainsKey(key); }

        public void Block(AppTarget target, Action<bool>? onDone = null)
        {
            if (!target.CanBlock || string.IsNullOrEmpty(target.ExePath)) { onDone?.Invoke(false); return; }
            string exePath = target.ExePath!;
            string ruleBase = MakeRuleBaseName(exePath);
            Task.Run(() =>
            {
                bool ok = RunFirewallCommand(BuildFirewallAddCommands(ruleBase, exePath));
                if (ok)
                {
                    lock (_lock) _records[target.Key] = new BlockedAppRecord { Key = target.Key, DisplayName = target.DisplayName, ExePath = exePath, RuleBaseName = ruleBase, BlockedAt = DateTime.UtcNow };
                    Save();
                    Application.Current?.Dispatcher.BeginInvoke(() => BlockedListChanged?.Invoke());
                }
                if (onDone != null) Application.Current?.Dispatcher.BeginInvoke(() => onDone(ok));
            });
        }

        public void Unblock(string key, Action<bool>? onDone = null)
        {
            BlockedAppRecord? removed;
            lock (_lock) { if (!_records.TryGetValue(key, out removed)) { onDone?.Invoke(false); return; } }
            Task.Run(() =>
            {
                bool ok = RunFirewallCommand(BuildFirewallDeleteCommands(removed.RuleBaseName));
                if (ok)
                {
                    lock (_lock) _records.Remove(key);
                    Save();
                    Application.Current?.Dispatcher.BeginInvoke(() => BlockedListChanged?.Invoke());
                }
                if (onDone != null) Application.Current?.Dispatcher.BeginInvoke(() => onDone(ok));
            });
        }

        private static bool RunFirewallCommand(string cmdArgs)
        {
            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "cmd.exe", Arguments = $"/c {cmdArgs}",
                    CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden,
                    UseShellExecute = !IsElevated()
                };
                if (!IsElevated()) psi.Verb = "runas";
                using var proc = Process.Start(psi);
                if (proc == null) return false;
                proc.WaitForExit(15000);
                return proc.ExitCode == 0;
            }
            catch { return false; }
        }

        private void Load()
        {
            try
            {
                if (!File.Exists(StorePath)) return;
                var list = JsonSerializer.Deserialize<List<BlockedAppRecord>>(File.ReadAllText(StorePath));
                if (list == null) return;
                lock (_lock) foreach (var item in list) _records[item.Key] = item;
            }
            catch { }
        }

        private void Save()
        {
            try
            {
                List<BlockedAppRecord> list;
                lock (_lock) list = _records.Values.ToList();
                File.WriteAllText(StorePath, JsonSerializer.Serialize(list, new JsonSerializerOptions { WriteIndented = true }));
            }
            catch { }
        }
    }

    public static class AppIconCache
    {
        private static readonly ConcurrentDictionary<string, ImageSource?> Cache = new(StringComparer.OrdinalIgnoreCase);

        public static ImageSource? GetIcon(string? exePath)
        {
            if (string.IsNullOrEmpty(exePath)) return null;
            return Cache.GetOrAdd(exePath!, path =>
            {
                try
                {
                    if (!File.Exists(path)) return null;
                    using var icon = Icon.ExtractAssociatedIcon(path);
                    if (icon == null) return null;
                    using var bmp = icon.ToBitmap();
                    IntPtr hBmp = bmp.GetHbitmap();
                    try
                    {
                        var src = Imaging.CreateBitmapSourceFromHBitmap(hBmp, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                        src.Freeze();
                        return src;
                    }
                    finally { NativeWin32.DeleteObject(hBmp); }
                }
                catch { return null; }
            });
        }
    }

    public sealed class AppNetworkEntry
    {
        public AppTarget Target { get; init; } = new();
        public double LiveDownBps { get; init; }
        public double LiveUpBps { get; init; }
        public ulong SessionDownBytes { get; init; }
        public ulong SessionUpBytes { get; init; }
        public double LiveTotalBps => LiveDownBps + LiveUpBps;
        public ulong SessionTotalBytes => SessionDownBytes + SessionUpBytes;
    }

    public sealed class AppCpuEntry { public AppTarget Target { get; init; } = new(); public double CurrentPercent { get; init; } public double PeakPercent { get; init; } }
    public sealed class AppRamEntry { public AppTarget Target { get; init; } = new(); public ulong CurrentBytes { get; init; } public ulong PeakBytes { get; init; } }
    public sealed class AppEnergyEntry { public AppTarget Target { get; init; } = new(); public double EnergyImpact { get; init; } public double PeakImpact { get; init; } public double CpuPercent { get; init; } }

    public sealed class SessionSampleRow
    {
        public DateTime Timestamp { get; init; }
        public double DownKBps { get; init; }
        public double UpKBps { get; init; }
        public double CpuPct { get; init; }
        public double? CpuTempC { get; init; }
        public double? CpuMHz { get; init; }
        public double GpuPct { get; init; }
        public double? GpuTempC { get; init; }
        public double RamPct { get; init; }
        public double DiskReadMBs { get; init; }
        public double DiskWriteMBs { get; init; }
        public double Fps { get; init; }
        public double FrametimeMs { get; init; }
        public double? FanRpm { get; init; }
        public int BatteryPct { get; init; }
        public double BatteryW { get; init; }
    }

    public sealed class SessionMonitorSnapshot
    {
        public DateTime StartTime { get; init; } = DateTime.UtcNow;
        public bool HasInitialized { get; init; }
        public double SystemDownBps { get; init; }
        public double SystemUpBps { get; init; }
        public ulong SessionTotalDownBytes { get; init; }
        public ulong SessionTotalUpBytes { get; init; }
        public double SystemCpuPercent { get; init; }
        public double PeakSystemCpuPercent { get; init; }
        public ulong SystemRamUsedBytes { get; init; }
        public ulong SystemRamTotalBytes { get; init; } = 1;
        public ulong PeakSystemRamBytes { get; init; }
        public BatteryStatus Battery { get; init; } = BatteryStatus.DesktopAC;
        public PowerPlanKind ActivePowerPlan { get; init; } = PowerPlanKind.Balanced;
        public HardwareSnapshot Hardware { get; init; } = new();
        public PingTelemetry Ping { get; init; } = new();
        public List<double> PingHistory { get; init; } = new();
        public List<DailyUsageEntry> Last7Days { get; init; } = new();
        public ulong MonthTotalBytes { get; init; }
        public bool IsQuotaExceeded { get; init; }

        // Rich multi-series histories for smooth Spline ProChartCanvas!
        public List<double> NetDownHistory { get; init; } = new();
        public List<double> NetUpHistory { get; init; } = new();
        public List<double> CpuHistory { get; init; } = new();
        public List<double> CpuTempHistory { get; init; } = new();
        public List<double> GpuLoadHistory { get; init; } = new();
        public List<double> GpuTempHistory { get; init; } = new();
        public List<double> FpsHistory { get; init; } = new();
        public List<double> FrametimeHistory { get; init; } = new();
        public List<double> RamHistory { get; init; } = new();
        public List<double> DiskReadHistory { get; init; } = new();
        public List<double> DiskWriteHistory { get; init; } = new();
        public List<double> BatteryPercentHistory { get; init; } = new();
        public List<double> BatteryWattsHistory { get; init; } = new();

        public List<AppNetworkEntry> NetworkApps { get; init; } = new();
        public List<AppCpuEntry> CpuApps { get; init; } = new();
        public List<AppRamEntry> RamApps { get; init; } = new();
        public List<AppEnergyEntry> EnergyApps { get; init; } = new();
        public List<ActiveConnectionEntry> Connections { get; init; } = new();
    }

    public sealed class SessionMonitorEngine : IDisposable
    {
        private const int MaxPoints = 48;
        private static string LogPath => Path.Combine(AppSettings.AppDataDir, "session_log.json");

        private sealed class PersistedAppNet { public string Key { get; set; } = ""; public string DisplayName { get; set; } = ""; public string? ExePath { get; set; } public ulong DownBytes { get; set; } public ulong UpBytes { get; set; } }
        private sealed class PersistedLog { public DateTime StartTime { get; set; } public ulong SysDownBytes { get; set; } public ulong SysUpBytes { get; set; } public double PeakSysCpu { get; set; } public ulong PeakSysRam { get; set; } public List<PersistedAppNet> NetApps { get; set; } = new(); }
        private sealed class AppNetAccum { public string Key = ""; public string DisplayName = ""; public string? ExePath; public HashSet<int> Pids = new(); public ulong DownBytes, UpBytes; public double LiveDownBps, LiveUpBps; }

        private readonly object _lock = new();
        private readonly SystemNetworkMonitor _netSampler = new();
        private readonly SystemResourceSampler _resSampler = new();
        private readonly HardwareSensorMonitor _hwMonitor = new();
        private readonly NativeEtwEngine _etwEngine = new();
        private readonly PingMonitor _pingMonitor = new();
        private readonly DailyDataUsageStore _dailyUsage = new();

        private bool _isActive;
        private int _isPolling;
        private bool _hasInitialized;
        private DateTime _startTime = DateTime.UtcNow;
        private DateTime _lastPersist = DateTime.MinValue;

        private readonly Dictionary<int, (TimeSpan Cpu, double Sec)> _prevProcCpu = new();
        private readonly Dictionary<int, ulong> _prevProcIo = new();
        private readonly Dictionary<string, string> _displayNameCache = new(StringComparer.OrdinalIgnoreCase);

        private readonly Dictionary<string, AppNetAccum> _netByKey = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, double> _peakCpuByKey = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, ulong> _peakRamByKey = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, double> _peakEnergyByKey = new(StringComparer.OrdinalIgnoreCase);

        private ulong _sysDownTotal, _sysUpTotal;
        private double _liveDownBps, _liveUpBps, _liveCpu, _peakCpu;
        private ulong _liveRamUsed, _liveRamTotal = 1, _peakRam;
        private BatteryStatus _latestBattery = BatteryStatus.DesktopAC;
        private PowerPlanKind _activePlan = PowerPlanKind.Balanced;
        private HardwareSnapshot _latestHw = new();

        private readonly List<double> _netDownHist = new() { 0, 0 }, _netUpHist = new() { 0, 0 };
        private readonly List<double> _cpuHist = new() { 0, 0 }, _cpuTempHist = new() { 0, 0 };
        private readonly List<double> _gpuLoadHist = new() { 0, 0 }, _gpuTempHist = new() { 0, 0 };
        private readonly List<double> _fpsHist = new() { 0, 0 }, _ftHist = new() { 0, 0 };
        private readonly List<double> _ramHist = new() { 0, 0 };
        private readonly List<double> _diskReadHist = new() { 0, 0 }, _diskWriteHist = new() { 0, 0 };
        private readonly List<double> _batPctHist = new(), _batWattHist = new();
        private readonly List<SessionSampleRow> _csvHistory = new();

        private List<AppNetworkEntry> _latestNetApps = new();
        private List<AppCpuEntry> _latestCpuApps = new();
        private List<AppRamEntry> _latestRamApps = new();
        private List<AppEnergyEntry> _latestEnergyApps = new();
        private List<ActiveConnectionEntry> _latestConnections = new();

        private volatile bool _disposed;
        private Task? _inflightTask;

        public bool IsActive { get { lock (_lock) return _isActive; } }

        public SessionMonitorEngine()
        {
            _etwEngine.Start();
            _pingMonitor.Start();
        }

        public void StartOrResetSession(bool restorePersisted = false, bool clearDisk = false, Action? onUpdate = null)
        {
            if (_disposed) return;
            _inflightTask = Task.Run(() =>
            {
                if (_disposed) return;
                if (clearDisk) { try { File.Delete(LogPath); } catch { } }
                PersistedLog? restored = null;
                if (restorePersisted && !clearDisk && File.Exists(LogPath))
                {
                    try
                    {
                        var dec = JsonSerializer.Deserialize<PersistedLog>(File.ReadAllText(LogPath));
                        if (dec != null)
                        {
                            double ret = AppSettings.Shared.Data.LogRetention.Seconds();
                            if (ret == 0 || (DateTime.UtcNow - dec.StartTime).TotalSeconds < ret) restored = dec;
                            else try { File.Delete(LogPath); } catch { }
                        }
                    }
                    catch { }
                }

                lock (_lock)
                {
                    _isActive = true;
                    _hasInitialized = false;
                    _netByKey.Clear(); _peakCpuByKey.Clear(); _peakRamByKey.Clear(); _peakEnergyByKey.Clear();
                    _csvHistory.Clear();
                    _liveDownBps = _liveUpBps = _liveCpu = 0;
                    ResetHist(_netDownHist); ResetHist(_netUpHist);
                    ResetHist(_cpuHist); ResetHist(_cpuTempHist);
                    ResetHist(_gpuLoadHist); ResetHist(_gpuTempHist);
                    ResetHist(_fpsHist); ResetHist(_ftHist);
                    ResetHist(_ramHist); ResetHist(_diskReadHist); ResetHist(_diskWriteHist);

                    if (restored != null)
                    {
                        _startTime = restored.StartTime;
                        _sysDownTotal = restored.SysDownBytes; _sysUpTotal = restored.SysUpBytes;
                        _peakCpu = restored.PeakSysCpu; _peakRam = restored.PeakSysRam;
                        foreach (var a in restored.NetApps)
                            _netByKey[a.Key] = new AppNetAccum { Key = a.Key, DisplayName = a.DisplayName, ExePath = a.ExePath, DownBytes = a.DownBytes, UpBytes = a.UpBytes };
                    }
                    else
                    {
                        _startTime = DateTime.UtcNow;
                        _sysDownTotal = _sysUpTotal = 0; _peakCpu = 0; _peakRam = 0;
                    }
                }

                if (_disposed) return;
                _netSampler.Reset(); _resSampler.Reset();
                _ = _netSampler.Sample(); _ = _resSampler.SampleCpuPercent();
                PollNowInternal(onUpdate);
            });
        }

        private static void ResetHist(List<double> h) { h.Clear(); h.Add(0); h.Add(0); }

        public void StopSession() { lock (_lock) _isActive = false; }

        public void PollIfActive(Action? onUpdate)
        {
            if (_disposed || !IsActive) return;
            if (Interlocked.CompareExchange(ref _isPolling, 1, 0) != 0) return;
            _inflightTask = Task.Run(() =>
            {
                try { if (!_disposed) PollNowInternal(onUpdate); }
                finally { Interlocked.Exchange(ref _isPolling, 0); }
            });
        }

        public void RemoveClosedApp(string key)
        {
            lock (_lock)
            {
                _latestCpuApps.RemoveAll(x => string.Equals(x.Target.Key, key, StringComparison.OrdinalIgnoreCase));
                _latestRamApps.RemoveAll(x => string.Equals(x.Target.Key, key, StringComparison.OrdinalIgnoreCase));
                _latestNetApps.RemoveAll(x => string.Equals(x.Target.Key, key, StringComparison.OrdinalIgnoreCase));
                _latestEnergyApps.RemoveAll(x => string.Equals(x.Target.Key, key, StringComparison.OrdinalIgnoreCase));
            }
        }

        public string ExportCsvToDocuments()
        {
            List<SessionSampleRow> rows;
            lock (_lock) rows = new List<SessionSampleRow>(_csvHistory);

            var docs = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            Directory.CreateDirectory(docs);
            var file = Path.Combine(docs, $"Win11NetspeedFull-Log-{DateTime.Now:yyyyMMdd-HHmmss}.csv");

            var sb = new StringBuilder();
            sb.AppendLine("Timestamp,Down_KBps,Up_KBps,CPU_Pct,CPU_Temp_C,CPU_MHz,GPU_Pct,GPU_Temp_C,RAM_Pct,DiskRead_MBs,DiskWrite_MBs,FPS,Frametime_ms,Fan_RPM,Battery_Pct,Battery_W");
            foreach (var r in rows)
            {
                sb.AppendLine(string.Join(",",
                    r.Timestamp.ToString("yyyy-MM-dd HH:mm:ss"),
                    $"{r.DownKBps:F1}", $"{r.UpKBps:F1}", $"{r.CpuPct:F1}",
                    r.CpuTempC.HasValue ? $"{r.CpuTempC:F1}" : "",
                    r.CpuMHz.HasValue ? $"{r.CpuMHz:F0}" : "",
                    $"{r.GpuPct:F1}",
                    r.GpuTempC.HasValue ? $"{r.GpuTempC:F1}" : "",
                    $"{r.RamPct:F1}", $"{r.DiskReadMBs:F2}", $"{r.DiskWriteMBs:F2}",
                    $"{r.Fps:F0}", $"{r.FrametimeMs:F1}",
                    r.FanRpm.HasValue ? $"{r.FanRpm:F0}" : "",
                    $"{r.BatteryPct}", $"{r.BatteryW:F1}"));
            }
            File.WriteAllText(file, sb.ToString(), Encoding.UTF8);
            return file;
        }

        public SessionMonitorSnapshot GetSnapshot()
        {
            var ping = _pingMonitor.Latest;
            var pingHist = _pingMonitor.History;
            var days7 = _dailyUsage.GetLast7Days();
            ulong monthBytes = _dailyUsage.GetCurrentMonthTotalBytes();
            int quotaGb = AppSettings.Shared.Data.MonthlyDataQuotaGB;
            bool quotaExceeded = quotaGb > 0 && (monthBytes / (1024.0 * 1024.0 * 1024.0)) >= quotaGb;

            lock (_lock)
            {
                return new SessionMonitorSnapshot
                {
                    StartTime = _startTime, HasInitialized = _hasInitialized,
                    SystemDownBps = _liveDownBps, SystemUpBps = _liveUpBps,
                    SessionTotalDownBytes = _sysDownTotal, SessionTotalUpBytes = _sysUpTotal,
                    SystemCpuPercent = _liveCpu, PeakSystemCpuPercent = _peakCpu,
                    SystemRamUsedBytes = _liveRamUsed, SystemRamTotalBytes = _liveRamTotal, PeakSystemRamBytes = _peakRam,
                    Battery = _latestBattery, ActivePowerPlan = _activePlan, Hardware = _latestHw,
                    Ping = ping, PingHistory = pingHist, Last7Days = days7, MonthTotalBytes = monthBytes, IsQuotaExceeded = quotaExceeded,
                    NetDownHistory = new(_netDownHist), NetUpHistory = new(_netUpHist),
                    CpuHistory = new(_cpuHist), CpuTempHistory = new(_cpuTempHist),
                    GpuLoadHistory = new(_gpuLoadHist), GpuTempHistory = new(_gpuTempHist),
                    FpsHistory = new(_fpsHist), FrametimeHistory = new(_ftHist),
                    RamHistory = new(_ramHist), DiskReadHistory = new(_diskReadHist), DiskWriteHistory = new(_diskWriteHist),
                    BatteryPercentHistory = new(_batPctHist), BatteryWattsHistory = new(_batWattHist),
                    NetworkApps = new(_latestNetApps), CpuApps = new(_latestCpuApps),
                    RamApps = new(_latestRamApps), EnergyApps = new(_latestEnergyApps),
                    Connections = new(_latestConnections)
                };
            }
        }

        public void PersistIfNeeded(bool force = false)
        {
            if (AppSettings.Shared.Data.TrackingMode != TrackingMode.SinceAppLaunch) return;
            if (!force && (DateTime.UtcNow - _lastPersist).TotalSeconds < 25) return;
            _lastPersist = DateTime.UtcNow;

            PersistedLog payload;
            lock (_lock)
            {
                payload = new PersistedLog
                {
                    StartTime = _startTime, SysDownBytes = _sysDownTotal, SysUpBytes = _sysUpTotal,
                    PeakSysCpu = _peakCpu, PeakSysRam = _peakRam,
                    NetApps = _netByKey.Values.Select(a => new PersistedAppNet { Key = a.Key, DisplayName = a.DisplayName, ExePath = a.ExePath, DownBytes = a.DownBytes, UpBytes = a.UpBytes }).ToList()
                };
            }
            try { File.WriteAllText(LogPath, JsonSerializer.Serialize(payload)); } catch { }
        }

        private string ResolveFriendlyName(string procName, string? exePath)
        {
            if (!string.IsNullOrEmpty(exePath))
            {
                string safePath = exePath!;
                if (_displayNameCache.TryGetValue(safePath, out var cached)) return cached;
                try
                {
                    var vi = FileVersionInfo.GetVersionInfo(safePath);
                    var desc = !string.IsNullOrWhiteSpace(vi.ProductName) ? vi.ProductName.Trim()
                             : !string.IsNullOrWhiteSpace(vi.FileDescription) ? vi.FileDescription.Trim()
                             : Path.GetFileNameWithoutExtension(safePath);
                    if (desc.Length > 34) desc = Path.GetFileNameWithoutExtension(safePath);
                    _displayNameCache[safePath] = desc;
                    return desc;
                }
                catch { }
                var fb = Path.GetFileNameWithoutExtension(safePath);
                _displayNameCache[safePath] = fb;
                return fb;
            }
            return procName;
        }

        private void PollNowInternal(Action? onUpdate)
        {
            var (downBps, upBps, deltaRx, deltaTx) = _netSampler.Sample();
            double sysCpu = _resSampler.SampleCpuPercent();
            var (ramUsed, ramTotal) = _resSampler.SampleMemory();
            double ramPct = ramUsed * 100.0 / Math.Max(1UL, ramTotal);
            var bat = BatteryMonitor.Read();
            var plan = WindowsPowerPlanController.GetActivePlan();
            var fps = _etwEngine.SampleFps();
            if (FanControlEngine.Shared.HardwarePwmWriter == null)
                FanControlEngine.Shared.HardwarePwmWriter = (autoMode, pct) => _hwMonitor.ApplyFanControl(autoMode, pct);
            var hw = _hwMonitor.Sample(fps, ramPct);
            double? hotTemp = (hw.CpuPackageTempC, hw.GpuCoreTempC) switch
            {
                (double c, double g) => Math.Max(c, g),
                (double c, null) => c,
                (null, double g) => g,
                _ => null
            };
            FanControlEngine.Shared.EvaluateAndApply(hotTemp, forceWrite: false);
            KeepAwakeManager.Shared.RefreshAssertionIfNeeded();
            var socketsByPid = NativeWin32.GetActiveSocketCountsByPid();
            var conns = NetworkConnectionsReader.ReadAll(60);

            double nowSec = Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
            int coreCount = Math.Max(1, Environment.ProcessorCount);

            var livePidsByKey = new Dictionary<string, HashSet<int>>(StringComparer.OrdinalIgnoreCase);
            var cpuByKey = new Dictionary<string, (string Name, string? Exe, HashSet<int> Pids, double Cpu)>(StringComparer.OrdinalIgnoreCase);
            var ramByKey = new Dictionary<string, (string Name, string? Exe, HashSet<int> Pids, ulong Ram)>(StringComparer.OrdinalIgnoreCase);
            var netWeightByKey = new Dictionary<string, (string Name, string? Exe, HashSet<int> Pids, double Weight)>(StringComparer.OrdinalIgnoreCase);
            var alivePids = new HashSet<int>();

            foreach (var p in Process.GetProcesses())
            {
                try
                {
                    int pid = p.Id;
                    if (pid <= 0) continue;
                    alivePids.Add(pid);

                    string? exePath = NativeWin32.GetProcessExePath(pid);
                    string key = !string.IsNullOrEmpty(exePath) ? exePath! : $"proc:{p.ProcessName}";
                    string display = ResolveFriendlyName(p.ProcessName, exePath);

                    if (!livePidsByKey.TryGetValue(key, out var lp)) { lp = new HashSet<int>(); livePidsByKey[key] = lp; }
                    lp.Add(pid);

                    ulong ws = (ulong)Math.Max(0, p.WorkingSet64);
                    if (ws > 0)
                    {
                        if (ramByKey.TryGetValue(key, out var re)) { re.Pids.Add(pid); ramByKey[key] = (re.Name, re.Exe, re.Pids, re.Ram + ws); }
                        else ramByKey[key] = (display, exePath, new HashSet<int> { pid }, ws);
                    }

                    try
                    {
                        var totalCpu = p.TotalProcessorTime;
                        double procCpu = 0;
                        if (_prevProcCpu.TryGetValue(pid, out var prev))
                        {
                            double dt = Math.Max(0.15, nowSec - prev.Sec);
                            double d = (totalCpu - prev.Cpu).TotalSeconds;
                            if (d > 0) procCpu = RuntimeCompat.Clamp((d / (dt * coreCount)) * 100.0, 0, 100);
                        }
                        _prevProcCpu[pid] = (totalCpu, nowSec);
                        if (procCpu > 0.05)
                        {
                            if (cpuByKey.TryGetValue(key, out var ce)) { ce.Pids.Add(pid); cpuByKey[key] = (ce.Name, ce.Exe, ce.Pids, ce.Cpu + procCpu); }
                            else cpuByKey[key] = (display, exePath, new HashSet<int> { pid }, procCpu);
                        }
                    }
                    catch { }

                    if (socketsByPid.TryGetValue(pid, out int sc) && sc > 0)
                    {
                        ulong ioTotal = NativeWin32.GetProcessTotalIoBytes(pid);
                        ulong ioDelta = (_prevProcIo.TryGetValue(pid, out ulong prevIo) && ioTotal >= prevIo) ? ioTotal - prevIo : 0;
                        _prevProcIo[pid] = ioTotal;
                        double w = ioDelta > 0 ? ioDelta : sc * 256.0;
                        if (netWeightByKey.TryGetValue(key, out var ne)) { ne.Pids.Add(pid); netWeightByKey[key] = (ne.Name, ne.Exe, ne.Pids, ne.Weight + w); }
                        else netWeightByKey[key] = (display, exePath, new HashSet<int> { pid }, w);
                    }
                }
                catch { }
                finally { p.Dispose(); }
            }

            foreach (var k in _prevProcCpu.Keys.Where(id => !alivePids.Contains(id)).ToList()) _prevProcCpu.Remove(k);
            foreach (var k in _prevProcIo.Keys.Where(id => !alivePids.Contains(id)).ToList()) _prevProcIo.Remove(k);

            double totalWeight = netWeightByKey.Values.Sum(x => x.Weight);

            lock (_lock)
            {
                foreach (var acc in _netByKey.Values) { acc.LiveDownBps = 0; acc.LiveUpBps = 0; }

                if (totalWeight > 0 && (deltaRx > 0 || deltaTx > 0))
                {
                    foreach (var kv in netWeightByKey)
                    {
                        double frac = kv.Value.Weight / totalWeight;
                        ulong aRx = (ulong)Math.Round(deltaRx * frac);
                        ulong aTx = (ulong)Math.Round(deltaTx * frac);
                        if (!_netByKey.TryGetValue(kv.Key, out var acc))
                        {
                            acc = new AppNetAccum { Key = kv.Key, DisplayName = kv.Value.Name, ExePath = kv.Value.Exe };
                            _netByKey[kv.Key] = acc;
                        }
                        acc.DownBytes += aRx; acc.UpBytes += aTx;
                        acc.LiveDownBps = downBps * frac; acc.LiveUpBps = upBps * frac;
                    }
                }

                foreach (var kv in _netByKey)
                    kv.Value.Pids = livePidsByKey.TryGetValue(kv.Key, out var lp) ? new HashSet<int>(lp) : new HashSet<int>();
                foreach (var kv in netWeightByKey)
                    if (!_netByKey.ContainsKey(kv.Key))
                        _netByKey[kv.Key] = new AppNetAccum { Key = kv.Key, DisplayName = kv.Value.Name, ExePath = kv.Value.Exe, Pids = new HashSet<int>(kv.Value.Pids) };

                foreach (var kv in cpuByKey) _peakCpuByKey[kv.Key] = Math.Max(_peakCpuByKey.GetValueOrDefault(kv.Key), kv.Value.Cpu);
                foreach (var kv in ramByKey) _peakRamByKey[kv.Key] = Math.Max(_peakRamByKey.GetValueOrDefault(kv.Key), kv.Value.Ram);

                _latestNetApps = _netByKey.Values
                    .Where(a => a.DownBytes + a.UpBytes > 0 || a.Pids.Count > 0)
                    .Select(a => new AppNetworkEntry { Target = new AppTarget { Key = a.Key, DisplayName = a.DisplayName, ExePath = a.ExePath, Pids = a.Pids.ToList() }, LiveDownBps = a.LiveDownBps, LiveUpBps = a.LiveUpBps, SessionDownBytes = a.DownBytes, SessionUpBytes = a.UpBytes })
                    .OrderByDescending(x => x.SessionTotalBytes).ThenByDescending(x => x.LiveTotalBps).ToList();

                _latestCpuApps = cpuByKey
                    .Select(kv => new AppCpuEntry { Target = new AppTarget { Key = kv.Key, DisplayName = kv.Value.Name, ExePath = kv.Value.Exe, Pids = kv.Value.Pids.ToList() }, CurrentPercent = kv.Value.Cpu, PeakPercent = _peakCpuByKey.GetValueOrDefault(kv.Key, kv.Value.Cpu) })
                    .OrderByDescending(x => x.CurrentPercent).ToList();

                _latestRamApps = ramByKey
                    .Select(kv => new AppRamEntry { Target = new AppTarget { Key = kv.Key, DisplayName = kv.Value.Name, ExePath = kv.Value.Exe, Pids = kv.Value.Pids.ToList() }, CurrentBytes = kv.Value.Ram, PeakBytes = _peakRamByKey.GetValueOrDefault(kv.Key, kv.Value.Ram) })
                    .OrderByDescending(x => x.CurrentBytes).ToList();

                var enList = new List<AppEnergyEntry>();
                foreach (var kv in cpuByKey)
                {
                    double rGb = (ramByKey.TryGetValue(kv.Key, out var re) ? re.Ram : 0UL) / 1_073_741_824.0;
                    double nMB = (_netByKey.TryGetValue(kv.Key, out var na) ? (na.LiveDownBps + na.LiveUpBps) : 0.0) / 1_048_576.0;
                    double imp = kv.Value.Cpu * 1.1 + nMB * 8.0 + rGb * 1.5;
                    if (imp < 0.2) continue;
                    _peakEnergyByKey[kv.Key] = Math.Max(_peakEnergyByKey.GetValueOrDefault(kv.Key), imp);
                    enList.Add(new AppEnergyEntry { Target = new AppTarget { Key = kv.Key, DisplayName = kv.Value.Name, ExePath = kv.Value.Exe, Pids = kv.Value.Pids.ToList() }, EnergyImpact = imp, PeakImpact = _peakEnergyByKey[kv.Key], CpuPercent = kv.Value.Cpu });
                }
                _latestEnergyApps = enList.OrderByDescending(x => x.EnergyImpact).ToList();
                _latestConnections = conns;

                _liveDownBps = downBps; _liveUpBps = upBps;
                _sysDownTotal += deltaRx; _sysUpTotal += deltaTx;
                _dailyUsage.RecordDelta(deltaRx, deltaTx);
                _liveCpu = sysCpu; _peakCpu = Math.Max(_peakCpu, sysCpu);
                _liveRamUsed = ramUsed; _liveRamTotal = Math.Max(1, ramTotal); _peakRam = Math.Max(_peakRam, ramUsed);
                _latestBattery = bat; _activePlan = plan; _latestHw = hw;
                _hasInitialized = true;

                Push(_netDownHist, downBps / 1024.0);
                Push(_netUpHist, upBps / 1024.0);
                Push(_cpuHist, sysCpu);
                Push(_cpuTempHist, hw.CpuPackageTempC ?? 0);
                Push(_gpuLoadHist, hw.GpuLoadPercent);
                Push(_gpuTempHist, hw.GpuCoreTempC ?? 0);
                Push(_fpsHist, fps.CurrentFps);
                Push(_ftHist, fps.FrametimeMs);
                Push(_ramHist, ramPct);
                Push(_diskReadHist, hw.TotalDiskReadMBps);
                Push(_diskWriteHist, hw.TotalDiskWriteMBps);
                Push(_batPctHist, bat.Percent);
                Push(_batWattHist, Math.Abs(bat.PowerWatts));

                _csvHistory.Add(new SessionSampleRow
                {
                    Timestamp = DateTime.Now, DownKBps = downBps / 1024.0, UpKBps = upBps / 1024.0,
                    CpuPct = sysCpu, CpuTempC = hw.CpuPackageTempC, CpuMHz = hw.CpuAvgClockMHz,
                    GpuPct = hw.GpuLoadPercent, GpuTempC = hw.GpuCoreTempC, RamPct = ramPct,
                    DiskReadMBs = hw.TotalDiskReadMBps, DiskWriteMBs = hw.TotalDiskWriteMBps,
                    Fps = fps.CurrentFps, FrametimeMs = fps.FrametimeMs, FanRpm = hw.PrimaryFanRpm,
                    BatteryPct = bat.Percent, BatteryW = bat.PowerWatts
                });
                if (_csvHistory.Count > 7200) _csvHistory.RemoveAt(0);
            }

            PersistIfNeeded();
            if (onUpdate != null) Application.Current?.Dispatcher.BeginInvoke(onUpdate);
        }

        private static void Push(List<double> list, double val) { list.Add(val); if (list.Count > MaxPoints) list.RemoveAt(0); }

        public void Dispose()
        {
            _disposed = true;
            lock (_lock) _isActive = false;
            try { _inflightTask?.Wait(3000); } catch { }
            _pingMonitor.Dispose();
            _dailyUsage.Save();
            _etwEngine.Dispose();
            _hwMonitor.Dispose();
        }
    }

    // MARK: - Verified In-App Updater (targets win11netspeed-full-v*)

    public sealed class UpdateReleaseInfo { public string Version { get; init; } = ""; public string TagName { get; init; } = ""; public string ExeUrl { get; init; } = ""; public string ExeFileName { get; init; } = ""; public string? Sha256Url { get; init; } public string ReleasePageUrl { get; init; } = ""; }
    public enum UpdatePhase { Idle, Checking, UpToDate, Available, Downloading, Installing, Failed }

    public sealed class AppUpdater
    {
        public static readonly AppUpdater Shared = new();
        public const string CurrentVersion = "2.2.3";
        private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(25) };

        public static string PreferredAssetSuffix()
        {
            if (RuntimeCompat.BuildFlavor == "net48")
                return "win-net48.exe";
            string rid = RuntimeInformation.ProcessArchitecture == Architecture.Arm64 ? "win-arm64" : "win-x64";
            return RuntimeCompat.BuildFlavor == "lite-runtime" ? $"{rid}-lite-runtime.exe" : $"{rid}.exe";
        }

        public UpdatePhase Phase { get; private set; } = UpdatePhase.Idle;
        public UpdateReleaseInfo? AvailableRelease { get; private set; }
        public string? ErrorMessage { get; private set; }
        public event Action? StateChanged;

        static AppUpdater()
        {
            Http.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", $"Win11NetspeedFull/{CurrentVersion}");
            Http.DefaultRequestHeaders.TryAddWithoutValidation("Accept", "application/vnd.github+json");
        }

        public static int CompareVersions(string a, string b)
        {
            var pa = a.Split('.').Select(s => int.TryParse(s, out var v) ? v : 0).ToArray();
            var pb = b.Split('.').Select(s => int.TryParse(s, out var v) ? v : 0).ToArray();
            int n = Math.Max(pa.Length, pb.Length);
            for (int i = 0; i < n; i++)
            {
                int va = i < pa.Length ? pa[i] : 0, vb = i < pb.Length ? pb[i] : 0;
                if (va != vb) return va > vb ? 1 : -1;
            }
            return 0;
        }

        private void SetState(UpdatePhase phase, UpdateReleaseInfo? info = null, string? error = null)
        {
            Phase = phase;
            if (info != null) AvailableRelease = info;
            ErrorMessage = error;
            Application.Current?.Dispatcher.BeginInvoke(new Action(() => StateChanged?.Invoke()));
        }

        public void CheckForUpdates()
        {
            SetState(UpdatePhase.Checking);
            Task.Run(async () =>
            {
                try
                {
                    long ts = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
                    string json = await Http.GetStringAsync($"https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=50&_t={ts}");
                    using var doc = JsonDocument.Parse(json);
                    string preferredSuffix = PreferredAssetSuffix();
                    string fallbackSuffix = RuntimeCompat.BuildFlavor == "lite-runtime" ? "win-x64-lite-runtime.exe" : "win-x64.exe";

                    UpdateReleaseInfo? best = null;
                    foreach (var rel in doc.RootElement.EnumerateArray())
                    {
                        if (rel.TryGetProperty("draft", out var d) && d.GetBoolean()) continue;
                        string? tag = rel.TryGetProperty("tag_name", out var t) ? t.GetString() : null;
                        if (string.IsNullOrEmpty(tag) || !tag!.StartsWith("win11netspeed-full-v")) continue;
                        string ver = tag["win11netspeed-full-v".Length..];
                        string htmlUrl = rel.TryGetProperty("html_url", out var h) ? h.GetString() ?? "" : "";
                        string? exeUrl = null, exeName = null, shaUrl = null;
                        if (rel.TryGetProperty("assets", out var assets))
                        {
                            foreach (var a in assets.EnumerateArray())
                            {
                                string name = a.TryGetProperty("name", out var n) ? n.GetString() ?? "" : "";
                                string dl = a.TryGetProperty("browser_download_url", out var u) ? u.GetString() ?? "" : "";
                                if (name.EndsWith(preferredSuffix, StringComparison.OrdinalIgnoreCase)) { exeUrl = dl; exeName = name; }
                                else if (exeUrl == null && name.EndsWith(fallbackSuffix, StringComparison.OrdinalIgnoreCase)) { exeUrl = dl; exeName = name; }
                                else if (exeUrl == null && name.EndsWith("win-x64.exe", StringComparison.OrdinalIgnoreCase)) { exeUrl = dl; exeName = name; }
                                else if (name.Equals("SHA256SUMS", StringComparison.OrdinalIgnoreCase)) shaUrl = dl;
                            }
                        }
                        if (string.IsNullOrEmpty(exeUrl) || string.IsNullOrEmpty(exeName)) continue;
                        var cand = new UpdateReleaseInfo { Version = ver, TagName = tag, ExeUrl = exeUrl!, ExeFileName = exeName!, Sha256Url = shaUrl, ReleasePageUrl = htmlUrl };
                        if (best == null || CompareVersions(cand.Version, best.Version) > 0) best = cand;
                    }
                    if (best != null && CompareVersions(best.Version, CurrentVersion) > 0) SetState(UpdatePhase.Available, best);
                    else SetState(UpdatePhase.UpToDate);
                }
                catch (Exception ex) { SetState(UpdatePhase.Failed, error: ex.Message); }
            });
        }

        public void DownloadAndInstall(UpdateReleaseInfo info)
        {
            SetState(UpdatePhase.Downloading, info);
            Task.Run(async () =>
            {
                string tmpDir = Path.Combine(Path.GetTempPath(), $"Win11NetspeedFull-upd-{Guid.NewGuid():N}");
                try
                {
                    Directory.CreateDirectory(tmpDir);
                    string dlPath = Path.Combine(tmpDir, info.ExeFileName);
                    var exeBytes = await Http.GetByteArrayAsync(info.ExeUrl);
                    await RuntimeCompat.WriteAllBytesAsync(dlPath, exeBytes);

                    if (!string.IsNullOrEmpty(info.Sha256Url))
                    {
                        string shaText = await Http.GetStringAsync(info.Sha256Url);
                        string? expectedHash = shaText.Split('\n')
                            .FirstOrDefault(l => l.Contains(info.ExeFileName, StringComparison.OrdinalIgnoreCase))?
                            .Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
                        if (!string.IsNullOrEmpty(expectedHash) &&
                            !string.Equals(RuntimeCompat.Sha256Hex(exeBytes), expectedHash, StringComparison.OrdinalIgnoreCase))
                        {
                            try { Directory.Delete(tmpDir, true); } catch { }
                            SetState(UpdatePhase.Failed, info, "SHA-256 mismatch");
                            return;
                        }
                    }

                    SetState(UpdatePhase.Installing, info);
                    string targetExe = RuntimeCompat.ProcessPath ?? Path.Combine(
                        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                        "Programs", "Win11NetspeedFull", "Win11NetspeedFull.exe");
                    int pid = RuntimeCompat.ProcessId;
                    string batPath = Path.Combine(tmpDir, "update.cmd");
                    string bat = $"@echo off\r\n:w\r\ntasklist /FI \"PID eq {pid}\" 2>NUL | find /I \"{pid}\" >NUL\r\nif not errorlevel 1 (timeout /t 1 /nobreak >NUL & goto w)\r\ncopy /Y \"{dlPath}\" \"{targetExe}\" >NUL\r\nstart \"\" \"{targetExe}\"\r\nrmdir /S /Q \"{tmpDir}\"\r\n";
                    await RuntimeCompat.WriteAllTextAsync(batPath, bat);
                    Process.Start(new ProcessStartInfo { FileName = "cmd.exe", Arguments = $"/c \"{batPath}\"", CreateNoWindow = true, WindowStyle = ProcessWindowStyle.Hidden, UseShellExecute = false });
                    Application.Current?.Dispatcher.BeginInvoke(new Action(() => Application.Current.Shutdown()));
                }
                catch (Exception ex) { try { Directory.Delete(tmpDir, true); } catch { } SetState(UpdatePhase.Failed, info, ex.Message); }
            });
        }
    }

    public sealed class ShowcaseApp
    {
        public string Name { get; init; } = "";
        public SvgIcon Icon { get; init; } = SvgIcon.AppWindow;
        public string AccentHex { get; init; } = "#3B82F6";
        public string SubtitleVi { get; init; } = "";
        public string SubtitleEn { get; init; } = "";
        public string Url { get; init; } = "";
        public string Subtitle(AppLanguage? lang = null) => (lang ?? AppSettings.Shared.Language) == AppLanguage.Vi ? SubtitleVi : SubtitleEn;

        public static readonly ShowcaseApp[] Catalog =
        {
            new() { Name = "Open Clipboard Pro", Icon = SvgIcon.AppClipboard, AccentHex = "#3B82F6", SubtitleVi = "Quản lý lịch sử clipboard, ghim & ghi chú nổi (macOS / Win)", SubtitleEn = "Native clipboard manager, pinned items & floating notes", Url = "https://github.com/trisanghy/open-clipboard-pro" },
            new() { Name = "Keep Screen On & Schedule", Icon = SvgIcon.AppSun, AccentHex = "#F97316", SubtitleVi = "Giữ sáng màn hình & hẹn giờ tắt/mở app, nguồn (macOS / Win)", SubtitleEn = "Screen awake & app/power task scheduler (macOS / Win)", Url = "https://github.com/trisanghy/keep-screen-on-apps-schedule" },
            new() { Name = "Open Media Player", Icon = SvgIcon.AppPlay, AccentHex = "#A855F7", SubtitleVi = "Trình phát nhạc, video, ảnh và IPTV đa năng", SubtitleEn = "All-in-one music, video, photos & IPTV player", Url = "https://github.com/trisanghy/open-media-player" },
            new() { Name = "Open IPTV Pro", Icon = SvgIcon.AppTv, AccentHex = "#14B8A6", SubtitleVi = "Xem IPTV chuyên nghiệp: EPG, Timeshift, DVR, MultiView", SubtitleEn = "Pro IPTV player with EPG, Timeshift, DVR & MultiView", Url = "https://github.com/trisanghy/open-iptv-pro" },
            new() { Name = "UE BOOM Control", Icon = SvgIcon.AppSpeaker, AccentHex = "#22C55E", SubtitleVi = "Điều khiển loa Ultimate Ears BOOM 3 native trên macOS", SubtitleEn = "Native macOS controller for Ultimate Ears BOOM 3", Url = "https://github.com/trisanghy/ue-boom-control" }
        };
    }
}
