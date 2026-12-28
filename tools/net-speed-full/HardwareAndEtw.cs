using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using LibreHardwareMonitor.Hardware;

namespace Win11NetspeedFull
{
    // MARK: - Rich Hardware Telemetry Models

    public sealed class ThermalSensorItem
    {
        public string Zone { get; init; } = "";     // CPU / GPU / Mainboard / Disk / Battery
        public string Name { get; init; } = "";
        public double TempC { get; init; }
        public double MaxTempC { get; init; }
    }

    public sealed class FanSensorItem
    {
        public string Source { get; init; } = "";   // CPU / GPU / Chassis
        public string Name { get; init; } = "";
        public double Rpm { get; init; }
        public double? DutyPercent { get; init; }
    }

    public sealed class DiskDriveTelemetry
    {
        public string Name { get; init; } = "";
        public double ReadMBps { get; init; }
        public double WriteMBps { get; init; }
        public double ActivePercent { get; init; }
        public double? TempC { get; init; }
        public double? SmartLifePercent { get; init; }
        public double? TotalWrittenGB { get; init; }
    }

    public sealed class PartitionTelemetry
    {
        public string Root { get; init; } = "";
        public string VolumeLabel { get; init; } = "";
        public ulong UsedBytes { get; init; }
        public ulong TotalBytes { get; init; } = 1;
        public double UsedPercent => UsedBytes * 100.0 / Math.Max(1UL, TotalBytes);
    }

    public sealed class FpsTelemetry
    {
        public bool IsActive { get; init; }
        public double CurrentFps { get; init; }
        public double OnePercentLowFps { get; init; }
        public double FrametimeMs { get; init; }
        public string ActiveAppName { get; init; } = "";
    }

    public sealed class HardwareSnapshot
    {
        public string CpuName { get; init; } = "CPU";
        public double? CpuPackageTempC { get; init; }
        public double? CpuAvgClockMHz { get; init; }
        public double? CpuBoostClockMHz { get; init; }
        public double? CpuPowerW { get; init; }

        public string GpuName { get; init; } = "GPU";
        public double GpuLoadPercent { get; init; }
        public double? GpuCoreTempC { get; init; }
        public double? GpuHotspotTempC { get; init; }
        public double? GpuCoreClockMHz { get; init; }
        public double? GpuMemClockMHz { get; init; }
        public double GpuVramUsedMB { get; init; }
        public double GpuVramTotalMB { get; init; }
        public double? GpuPowerW { get; init; }

        public double TotalDiskReadMBps { get; init; }
        public double TotalDiskWriteMBps { get; init; }
        public double DiskActivePercent { get; init; }

        public double? PrimaryFanRpm { get; init; }
        public List<ThermalSensorItem> Thermals { get; init; } = new();
        public List<FanSensorItem> Fans { get; init; } = new();
        public List<DiskDriveTelemetry> Drives { get; init; } = new();
        public List<PartitionTelemetry> Partitions { get; init; } = new();
        public FpsTelemetry Fps { get; init; } = new();

        public bool HasOverheatAlert { get; init; }
        public string AlertSummary { get; init; } = "";
    }

    public sealed class ActiveConnectionEntry
    {
        public int Pid { get; init; }
        public string AppName { get; init; } = "";
        public string? ExePath { get; init; }
        public string Protocol { get; init; } = "TCP";
        public string LocalEndpoint { get; init; } = "";
        public string RemoteIp { get; init; } = "";
        public int RemotePort { get; init; }
        public string State { get; init; } = "";
        public uint RawLocalAddr { get; init; }
        public uint RawLocalPort { get; init; }
        public uint RawRemoteAddr { get; init; }
        public uint RawRemotePort { get; init; }
        public bool CanKillTcp => Protocol == "TCP" && State == "ESTABLISHED" && RawRemoteAddr != 0;
    }

    // MARK: - LibreHardwareMonitor + Native Drive/Thermal Aggregator

    public sealed class HardwareSensorMonitor : IDisposable
    {
        private Computer? _computer;
        private readonly Dictionary<string, double> _maxTempByKey = new(StringComparer.OrdinalIgnoreCase);
        private readonly object _lock = new();
        private bool _initialized;

        private sealed class UpdateVisitor : IVisitor
        {
            public void VisitComputer(IComputer computer) => computer.Traverse(this);
            public void VisitHardware(IHardware hardware)
            {
                try
                {
                    hardware.Update();
                    foreach (var sub in hardware.SubHardware) sub.Accept(this);
                }
                catch { }
            }
            public void VisitSensor(ISensor sensor) { }
            public void VisitParameter(IParameter parameter) { }
        }

        private readonly UpdateVisitor _visitor = new();

        public void EnsureOpen()
        {
            lock (_lock)
            {
                if (_initialized) return;
                _initialized = true;
                try
                {
                    _computer = new Computer
                    {
                        IsCpuEnabled = true,
                        IsGpuEnabled = true,
                        IsMemoryEnabled = true,
                        IsMotherboardEnabled = true,
                        IsControllerEnabled = true,
                        IsStorageEnabled = true,
                        IsBatteryEnabled = false
                    };
                    _computer.Open();
                }
                catch
                {
                    _computer = null;
                }
            }
        }

        public HardwareSnapshot Sample(FpsTelemetry fps, double ramUsedPct)
        {
            EnsureOpen();

            string cpuName = "CPU";
            double? cpuPkgTemp = null, cpuPower = null;
            var cpuClocks = new List<double>();

            string gpuName = "GPU";
            double gpuLoad = 0, gpuVramUsed = 0, gpuVramTotal = 0;
            double? gpuCoreTemp = null, gpuHotspot = null, gpuCoreClock = null, gpuMemClock = null, gpuPower = null;

            var thermals = new List<ThermalSensorItem>();
            var fans = new List<FanSensorItem>();
            var drives = new List<DiskDriveTelemetry>();

            lock (_lock)
            {
                if (_computer != null)
                {
                    try
                    {
                        _computer.Accept(_visitor);
                        foreach (var hw in _computer.Hardware)
                        {
                            CollectHardware(hw,
                                ref cpuName, ref cpuPkgTemp, ref cpuPower, cpuClocks,
                                ref gpuName, ref gpuLoad, ref gpuCoreTemp, ref gpuHotspot,
                                ref gpuCoreClock, ref gpuMemClock, ref gpuVramUsed, ref gpuVramTotal, ref gpuPower,
                                thermals, fans, drives);
                        }
                    }
                    catch { }
                }
            }

            // Fallback CPU clock via registry MHz if sensor driver blocked (e.g. VM)
            double? cpuAvgClock = cpuClocks.Count > 0 ? cpuClocks.Average() : ReadRegistryBaseCpuMHz();
            double? cpuBoostClock = cpuClocks.Count > 0 ? cpuClocks.Max() : cpuAvgClock;

            // Partitions via DriveInfo (always works on every Windows 11 PC & VM!)
            var partitions = new List<PartitionTelemetry>();
            try
            {
                foreach (var d in DriveInfo.GetDrives())
                {
                    if (!d.IsReady || (d.DriveType != DriveType.Fixed && d.DriveType != DriveType.Removable)) continue;
                    ulong tot = (ulong)Math.Max(1, d.TotalSize);
                    ulong free = (ulong)Math.Max(0, d.TotalFreeSpace);
                    partitions.Add(new PartitionTelemetry
                    {
                        Root = d.Name.TrimEnd('\\'),
                        VolumeLabel = string.IsNullOrWhiteSpace(d.VolumeLabel) ? "Local Disk" : d.VolumeLabel,
                        UsedBytes = tot >= free ? tot - free : 0,
                        TotalBytes = tot
                    });
                }
            }
            catch { }

            double totalRead = drives.Sum(d => d.ReadMBps);
            double totalWrite = drives.Sum(d => d.WriteMBps);
            double maxDiskAct = drives.Count > 0 ? drives.Max(d => d.ActivePercent) : 0;
            double? primaryFan = fans.OrderByDescending(f => f.Rpm).FirstOrDefault()?.Rpm;

            // Overheat & Overload Alert evaluation
            var s = AppSettings.Shared.Data;
            var alerts = new List<string>();
            if (s.EnableOverheatAlerts)
            {
                if (cpuPkgTemp.HasValue && cpuPkgTemp.Value >= s.CpuGpuAlertTempC)
                    alerts.Add($"CPU {cpuPkgTemp.Value:F0}°C");
                if (gpuCoreTemp.HasValue && gpuCoreTemp.Value >= s.CpuGpuAlertTempC)
                    alerts.Add($"GPU {gpuCoreTemp.Value:F0}°C");
                foreach (var dr in drives)
                {
                    if (dr.TempC.HasValue && dr.TempC.Value >= s.DiskAlertTempC)
                        alerts.Add($"{dr.Name} {dr.TempC.Value:F0}°C");
                }
                if (ramUsedPct >= s.RamAlertPercent)
                    alerts.Add($"RAM {ramUsedPct:F0}%");
            }

            return new HardwareSnapshot
            {
                CpuName = cpuName,
                CpuPackageTempC = cpuPkgTemp,
                CpuAvgClockMHz = cpuAvgClock,
                CpuBoostClockMHz = cpuBoostClock,
                CpuPowerW = cpuPower,
                GpuName = gpuName,
                GpuLoadPercent = gpuLoad,
                GpuCoreTempC = gpuCoreTemp,
                GpuHotspotTempC = gpuHotspot,
                GpuCoreClockMHz = gpuCoreClock,
                GpuMemClockMHz = gpuMemClock,
                GpuVramUsedMB = gpuVramUsed,
                GpuVramTotalMB = gpuVramTotal,
                GpuPowerW = gpuPower,
                TotalDiskReadMBps = totalRead,
                TotalDiskWriteMBps = totalWrite,
                DiskActivePercent = maxDiskAct,
                PrimaryFanRpm = primaryFan,
                Thermals = thermals.OrderByDescending(t => t.TempC).ToList(),
                Fans = fans.OrderByDescending(f => f.Rpm).ToList(),
                Drives = drives,
                Partitions = partitions,
                Fps = fps,
                HasOverheatAlert = alerts.Count > 0,
                AlertSummary = string.Join(" · ", alerts)
            };
        }

        private void CollectHardware(
            IHardware hw,
            ref string cpuName, ref double? cpuPkgTemp, ref double? cpuPower, List<double> cpuClocks,
            ref string gpuName, ref double gpuLoad, ref double? gpuCoreTemp, ref double? gpuHotspot,
            ref double? gpuCoreClock, ref double? gpuMemClock, ref double gpuVramUsed, ref double gpuVramTotal, ref double? gpuPower,
            List<ThermalSensorItem> thermals, List<FanSensorItem> fans, List<DiskDriveTelemetry> drives)
        {
            void AddThermal(string zone, string name, double val)
            {
                if (val <= 0 || val > 140) return;
                string k = $"{zone}:{name}";
                double max = Math.Max(_maxTempByKey.GetValueOrDefault(k), val);
                _maxTempByKey[k] = max;
                thermals.Add(new ThermalSensorItem { Zone = zone, Name = name, TempC = val, MaxTempC = max });
            }

            if (hw.HardwareType == HardwareType.Cpu)
            {
                cpuName = hw.Name;
                foreach (var sen in hw.Sensors)
                {
                    if (!sen.Value.HasValue) continue;
                    double v = sen.Value.Value;
                    if (sen.SensorType == SensorType.Temperature && v > 0)
                    {
                        AddThermal("CPU", sen.Name, v);
                        if (sen.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) ||
                            sen.Name.Contains("Tctl", StringComparison.OrdinalIgnoreCase) ||
                            cpuPkgTemp == null)
                            cpuPkgTemp = v;
                    }
                    else if (sen.SensorType == SensorType.Clock && v > 100 && !sen.Name.Contains("Bus", StringComparison.OrdinalIgnoreCase))
                    {
                        cpuClocks.Add(v);
                    }
                    else if (sen.SensorType == SensorType.Power && sen.Name.Contains("Package", StringComparison.OrdinalIgnoreCase))
                    {
                        cpuPower = v;
                    }
                }
            }
            else if (hw.HardwareType is HardwareType.GpuNvidia or HardwareType.GpuAmd or HardwareType.GpuIntel)
            {
                // Prefer discrete GPU over integrated if multiple GPUs exist
                bool replaceGpu = gpuName == "GPU" || hw.HardwareType != HardwareType.GpuIntel;
                if (replaceGpu) gpuName = hw.Name;
                double? localGpuFanRpm = null, localGpuFanPct = null;

                foreach (var sen in hw.Sensors)
                {
                    if (!sen.Value.HasValue) continue;
                    double v = sen.Value.Value;
                    if (sen.SensorType == SensorType.Load && sen.Name.Contains("Core", StringComparison.OrdinalIgnoreCase))
                    {
                        if (replaceGpu) gpuLoad = Math.Max(gpuLoad, v);
                    }
                    else if (sen.SensorType == SensorType.Temperature && v > 0)
                    {
                        AddThermal("GPU", sen.Name, v);
                        if (replaceGpu)
                        {
                            if (sen.Name.Contains("Hot", StringComparison.OrdinalIgnoreCase)) gpuHotspot = v;
                            else if (gpuCoreTemp == null || sen.Name.Contains("Core", StringComparison.OrdinalIgnoreCase)) gpuCoreTemp = v;
                        }
                    }
                    else if (sen.SensorType == SensorType.Clock && replaceGpu)
                    {
                        if (sen.Name.Contains("Core", StringComparison.OrdinalIgnoreCase)) gpuCoreClock = v;
                        else if (sen.Name.Contains("Mem", StringComparison.OrdinalIgnoreCase)) gpuMemClock = v;
                    }
                    else if (sen.SensorType == SensorType.SmallData && replaceGpu)
                    {
                        if (sen.Name.Contains("Memory Used", StringComparison.OrdinalIgnoreCase)) gpuVramUsed = v;
                        else if (sen.Name.Contains("Memory Total", StringComparison.OrdinalIgnoreCase)) gpuVramTotal = v;
                    }
                    else if (sen.SensorType == SensorType.Power && replaceGpu)
                    {
                        gpuPower = v;
                    }
                    else if (sen.SensorType == SensorType.Fan && v > 0)
                    {
                        localGpuFanRpm = v;
                    }
                    else if (sen.SensorType == SensorType.Control && sen.Name.Contains("Fan", StringComparison.OrdinalIgnoreCase))
                    {
                        localGpuFanPct = v;
                    }
                }

                if (localGpuFanRpm.HasValue || localGpuFanPct.HasValue)
                {
                    fans.Add(new FanSensorItem
                    {
                        Source = "GPU",
                        Name = $"{hw.Name} Fan",
                        Rpm = localGpuFanRpm ?? 0,
                        DutyPercent = localGpuFanPct
                    });
                }
            }
            else if (hw.HardwareType is HardwareType.Motherboard or HardwareType.SuperIO or HardwareType.Cooler)
            {
                var controls = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
                foreach (var sen in hw.Sensors)
                {
                    if (!sen.Value.HasValue) continue;
                    if (sen.SensorType == SensorType.Control) controls[sen.Name] = sen.Value.Value;
                }
                foreach (var sen in hw.Sensors)
                {
                    if (!sen.Value.HasValue) continue;
                    double v = sen.Value.Value;
                    if (sen.SensorType == SensorType.Temperature && v > 5 && v < 130)
                        AddThermal("Mainboard", sen.Name, v);
                    else if (sen.SensorType == SensorType.Fan && v > 50)
                    {
                        controls.TryGetValue(sen.Name, out var pwm);
                        fans.Add(new FanSensorItem { Source = "System", Name = sen.Name, Rpm = v, DutyPercent = pwm > 0 ? pwm : null });
                    }
                }
            }
            else if (hw.HardwareType == HardwareType.Storage)
            {
                double readMB = 0, writeMB = 0, active = 0;
                double? temp = null, life = null, written = null;
                foreach (var sen in hw.Sensors)
                {
                    if (!sen.Value.HasValue) continue;
                    double v = sen.Value.Value;
                    if (sen.SensorType == SensorType.Temperature && v > 5 && v < 120)
                    {
                        temp ??= v;
                        AddThermal("SSD/Disk", $"{hw.Name}", v);
                    }
                    else if (sen.SensorType == SensorType.Throughput)
                    {
                        double mbps = v / (1024.0 * 1024.0);
                        if (sen.Name.Contains("Read", StringComparison.OrdinalIgnoreCase)) readMB = mbps;
                        else if (sen.Name.Contains("Write", StringComparison.OrdinalIgnoreCase)) writeMB = mbps;
                    }
                    else if (sen.SensorType == SensorType.Load && sen.Name.Contains("Total Activity", StringComparison.OrdinalIgnoreCase))
                    {
                        active = v;
                    }
                    else if (sen.SensorType == SensorType.Level && sen.Name.Contains("Life", StringComparison.OrdinalIgnoreCase))
                    {
                        life = v;
                    }
                    else if (sen.SensorType == SensorType.Data && sen.Name.Contains("Written", StringComparison.OrdinalIgnoreCase))
                    {
                        written = v;
                    }
                }
                drives.Add(new DiskDriveTelemetry
                {
                    Name = hw.Name,
                    ReadMBps = readMB,
                    WriteMBps = writeMB,
                    ActivePercent = active,
                    TempC = temp,
                    SmartLifePercent = life,
                    TotalWrittenGB = written
                });
            }

            foreach (var sub in hw.SubHardware)
            {
                CollectHardware(sub,
                    ref cpuName, ref cpuPkgTemp, ref cpuPower, cpuClocks,
                    ref gpuName, ref gpuLoad, ref gpuCoreTemp, ref gpuHotspot,
                    ref gpuCoreClock, ref gpuMemClock, ref gpuVramUsed, ref gpuVramTotal, ref gpuPower,
                    thermals, fans, drives);
            }
        }

        private static double? ReadRegistryBaseCpuMHz()
        {
            try
            {
                using var k = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0");
                if (k?.GetValue("~MHz") is int mhz && mhz > 100) return mhz;
            }
            catch { }
            return null;
        }

        /// Drives LibreHardwareMonitor PWM fan controls directly (SetDefault for SystemAuto, SetSoftware for Manual/AutoTemp).
        public int ApplyFanControl(bool systemAuto, float targetPercent)
        {
            EnsureOpen();
            int controlled = 0;
            lock (_lock)
            {
                if (_computer == null) return 0;
                foreach (var hw in _computer.Hardware)
                    controlled += ApplyFanControlRecursive(hw, systemAuto, targetPercent);
            }
            return controlled;
        }

        private static int ApplyFanControlRecursive(IHardware hw, bool systemAuto, float targetPercent)
        {
            int count = 0;
            try
            {
                foreach (var sen in hw.Sensors)
                {
                    if (sen.SensorType == SensorType.Control && sen.Control != null)
                    {
                        try
                        {
                            if (systemAuto)
                            {
                                sen.Control.SetDefault();
                            }
                            else
                            {
                                float lo = sen.Control.MinSoftwareValue;
                                float hi = sen.Control.MaxSoftwareValue;
                                if (hi <= lo) { lo = 0f; hi = 100f; }
                                float clamped = RuntimeCompat.Clamp(targetPercent, lo, hi);
                                sen.Control.SetSoftware(clamped);
                            }
                            count++;
                        }
                        catch { }
                    }
                }
                foreach (var sub in hw.SubHardware)
                    count += ApplyFanControlRecursive(sub, systemAuto, targetPercent);
            }
            catch { }
            return count;
        }

        public void Dispose()
        {
            try { ApplyFanControl(systemAuto: true, targetPercent: 0f); } catch { }
            lock (_lock)
            {
                try { _computer?.Close(); } catch { }
                _computer = null;
            }
        }
    }

    // MARK: - Pure Native Win32 ETW Engine (Kernel Per-PID Network Bytes + Anti-Cheat-Safe DXGI FPS)

    public sealed class NativeEtwEngine : IDisposable
    {
        private const string NetSessionName = "Win11NetspeedFull_KernelNet";
        private const string FpsSessionName = "Win11NetspeedFull_DxgiFps";

        private static readonly Guid DxgiProviderGuid = new("CA11C036-0102-4A2D-A6AD-F03CFED5D3C9");
        private static readonly Guid DwmCoreProviderGuid = new("9E9BBA3C-2E38-40CB-99F4-9E8281425164");
        private static readonly Guid TcpIpGuid = new("9A280AC0-C8E0-11D1-84E2-00C04FB998A2");
        private static readonly Guid UdpIpGuid = new("BF3A50C5-A9C9-4988-A005-2DF0B7C80F80");
        private static readonly Guid SystemTraceControlGuid = new("9E814AAD-3204-11D2-9A82-006008A86939");

        private const uint WNODE_FLAG_TRACED_GUID = 0x00020000;
        private const uint EVENT_TRACE_REAL_TIME_MODE = 0x00000100;
        private const uint EVENT_TRACE_FLAG_NETWORK_TCPIP = 0x00010000;
        private const uint PROCESS_TRACE_MODE_REAL_TIME = 0x00000100;
        private const uint PROCESS_TRACE_MODE_EVENT_RECORD = 0x10000000;

        [StructLayout(LayoutKind.Sequential)]
        private struct WNODE_HEADER
        {
            public uint BufferSize;
            public uint ProviderId;
            public ulong HistoricalContext;
            public long TimeStamp;
            public Guid Guid;
            public uint ClientContext;
            public uint Flags;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_TRACE_PROPERTIES
        {
            public WNODE_HEADER Wnode;
            public uint BufferSize;
            public uint MinimumBuffers;
            public uint MaximumBuffers;
            public uint MaximumFileSize;
            public uint LogFileMode;
            public uint FlushTimer;
            public uint EnableFlags;
            public int AgeLimit;
            public uint NumberOfBuffers;
            public uint FreeBuffers;
            public uint EventsLost;
            public uint BuffersWritten;
            public uint LogBuffersLost;
            public uint RealTimeBuffersLost;
            public IntPtr LoggerThreadId;
            public uint LogFileNameOffset;
            public uint LoggerNameOffset;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_DESCRIPTOR
        {
            public ushort Id;
            public byte Version;
            public byte Channel;
            public byte Level;
            public byte Opcode;
            public ushort Task;
            public ulong Keyword;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_HEADER
        {
            public ushort Size;
            public ushort HeaderType;
            public ushort Flags;
            public ushort EventProperty;
            public uint ThreadId;
            public uint ProcessId;
            public long TimeStamp;
            public Guid ProviderId;
            public EVENT_DESCRIPTOR EventDescriptor;
            public ulong ProcessorTime;
            public Guid ActivityId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_RECORD
        {
            public EVENT_HEADER EventHeader;
            public uint BufferContext;
            public ushort ExtendedDataCount;
            public ushort UserDataLength;
            public IntPtr ExtendedData;
            public IntPtr UserData;
            public IntPtr UserContext;
        }

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        private delegate void EventRecordCallback(ref EVENT_RECORD record);

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_TRACE_HEADER
        {
            public ushort Size;
            public ushort FieldTypeFlags;
            public uint Version;
            public uint ThreadId;
            public uint ProcessId;
            public long TimeStamp;
            public Guid Guid;
            public ulong ClientContext;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_TRACE
        {
            public EVENT_TRACE_HEADER Header;
            public uint InstanceId;
            public uint ParentInstanceId;
            public Guid ParentGuid;
            public IntPtr MofData;
            public uint MofLength;
            public uint BufferContext;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SYSTEMTIME
        {
            public ushort Year, Month, DayOfWeek, Day, Hour, Minute, Second, Milliseconds;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct TIME_ZONE_INFORMATION
        {
            public int Bias;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 32)] public ushort[] StandardName;
            public SYSTEMTIME StandardDate;
            public int StandardBias;
            [MarshalAs(UnmanagedType.ByValArray, SizeConst = 32)] public ushort[] DaylightName;
            public SYSTEMTIME DaylightDate;
            public int DaylightBias;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct TRACE_LOGFILE_HEADER
        {
            public uint BufferSize;
            public uint Version;
            public uint ProviderVersion;
            public uint NumberOfProcessors;
            public long EndTime;
            public uint TimerResolution;
            public uint MaximumFileSize;
            public uint LogFileMode;
            public uint BuffersWritten;
            public Guid LogInstanceGuid;
            public IntPtr LoggerName;
            public IntPtr LogFileName;
            public TIME_ZONE_INFORMATION TimeZone;
            public long BootTime;
            public long PerfFreq;
            public long StartTime;
            public uint ReservedFlags;
            public uint BuffersLost;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct EVENT_TRACE_LOGFILE
        {
            public IntPtr LogFileName;
            public IntPtr LoggerName;
            public long CurrentTime;
            public uint BuffersRead;
            public uint ProcessTraceMode;
            public EVENT_TRACE CurrentEvent;
            public TRACE_LOGFILE_HEADER LogfileHeader;
            public IntPtr BufferCallback;
            public uint BufferSize;
            public uint Filled;
            public uint EventsLost;
            public IntPtr EventRecordCallback;
            public uint IsKernelTrace;
            public IntPtr Context;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
        private static extern uint StartTrace(out ulong sessionHandle, string sessionName, IntPtr properties);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
        private static extern uint ControlTrace(ulong sessionHandle, string sessionName, IntPtr properties, uint controlCode);

        [DllImport("advapi32.dll")]
        private static extern uint EnableTraceEx2(ulong traceHandle, ref Guid providerId, uint controlCode, byte level, ulong matchAnyKeyword, ulong matchAllKeyword, uint timeout, IntPtr enableParams);

        [DllImport("advapi32.dll", EntryPoint = "OpenTraceW")]
        private static extern ulong OpenTrace(IntPtr logfile);

        [DllImport("advapi32.dll")]
        private static extern uint ProcessTrace(ulong[] handleArray, uint handleCount, IntPtr startTime, IntPtr endTime);

        [DllImport("advapi32.dll")]
        private static extern uint CloseTrace(ulong traceHandle);

        private readonly ConcurrentDictionary<int, (long Rx, long Tx)> _pidNetBytes = new();
        private readonly ConcurrentDictionary<int, Queue<long>> _fpsTimestampsByPid = new();
        private readonly object _fpsLock = new();

        private ulong _fpsSessionHandle;
        private ulong _fpsTraceHandle;
        private EventRecordCallback? _fpsCallbackPin;
        private IntPtr _fpsLogFilePtr;
        private IntPtr _fpsLoggerNamePtr;
        private Thread? _fpsThread;
        private volatile bool _disposed;

        public bool IsEtwFpsActive { get; private set; }
        public bool IsEtwNetActive { get; private set; }

        public void Start()
        {
            // Start anti-cheat-safe DXGI Present FPS ETW session in background thread
            try
            {
                StartDxgiFpsSession();
            }
            catch { IsEtwFpsActive = false; }
        }

        private void StartDxgiFpsSession()
        {
            StopSessionByName(FpsSessionName);

            int propSize = Marshal.SizeOf<EVENT_TRACE_PROPERTIES>() + 1024;
            IntPtr propsPtr = Marshal.AllocHGlobal(propSize);
            try
            {
                for (int i = 0; i < propSize; i++) Marshal.WriteByte(propsPtr, i, 0);
                var props = new EVENT_TRACE_PROPERTIES
                {
                    Wnode = new WNODE_HEADER { BufferSize = (uint)propSize, Flags = WNODE_FLAG_TRACED_GUID, ClientContext = 1 },
                    LogFileMode = EVENT_TRACE_REAL_TIME_MODE,
                    BufferSize = 64,
                    MinimumBuffers = 4,
                    MaximumBuffers = 16,
                    FlushTimer = 1,
                    LoggerNameOffset = (uint)Marshal.SizeOf<EVENT_TRACE_PROPERTIES>()
                };
                Marshal.StructureToPtr(props, propsPtr, false);

                uint res = StartTrace(out _fpsSessionHandle, FpsSessionName, propsPtr);
                if (res != 0) return;

                var dxgi = DxgiProviderGuid;
                var dwm = DwmCoreProviderGuid;
                EnableTraceEx2(_fpsSessionHandle, ref dxgi, 1, 4, ulong.MaxValue, 0, 0, IntPtr.Zero);
                EnableTraceEx2(_fpsSessionHandle, ref dwm, 1, 4, 0x20, 0, 0, IntPtr.Zero);

                _fpsCallbackPin = OnFpsEventRecord;
                PinnedCallbacks.Add(_fpsCallbackPin);
                _fpsLoggerNamePtr = Marshal.StringToHGlobalUni(FpsSessionName);
                int lfSize = Marshal.SizeOf<EVENT_TRACE_LOGFILE>();
                _fpsLogFilePtr = Marshal.AllocHGlobal(lfSize);
                for (int i = 0; i < lfSize; i++) Marshal.WriteByte(_fpsLogFilePtr, i, 0);

                var logFile = new EVENT_TRACE_LOGFILE
                {
                    LoggerName = _fpsLoggerNamePtr,
                    ProcessTraceMode = PROCESS_TRACE_MODE_REAL_TIME | PROCESS_TRACE_MODE_EVENT_RECORD,
                    EventRecordCallback = Marshal.GetFunctionPointerForDelegate(_fpsCallbackPin),
                    LogfileHeader = new TRACE_LOGFILE_HEADER
                    {
                        TimeZone = new TIME_ZONE_INFORMATION
                        {
                            StandardName = new ushort[32],
                            DaylightName = new ushort[32]
                        }
                    }
                };
                Marshal.StructureToPtr(logFile, _fpsLogFilePtr, false);

                _fpsTraceHandle = OpenTrace(_fpsLogFilePtr);
                if (_fpsTraceHandle == ulong.MaxValue || _fpsTraceHandle == 0) return;

                IsEtwFpsActive = true;
                _fpsThread = new Thread(() =>
                {
                    try { ProcessTrace(new[] { _fpsTraceHandle }, 1, IntPtr.Zero, IntPtr.Zero); }
                    catch { }
                })
                { IsBackground = true, Name = "Win11Netspeed-ETW-FPS" };
                _fpsThread.Start();
            }
            finally
            {
                Marshal.FreeHGlobal(propsPtr);
            }
        }

        private void OnFpsEventRecord(ref EVENT_RECORD rec)
        {
            if (_disposed) return;
            try
            {
                // DXGI Present Start (42/43) or DWM Present
                ushort id = rec.EventHeader.EventDescriptor.Id;
                if (rec.EventHeader.ProviderId == DxgiProviderGuid && (id == 42 || id == 43))
                {
                    int pid = (int)rec.EventHeader.ProcessId;
                    if (pid <= 4) return;
                    long nowTicks = Stopwatch.GetTimestamp();
                    lock (_fpsLock)
                    {
                        if (!_fpsTimestampsByPid.TryGetValue(pid, out var q))
                        {
                            q = new Queue<long>(256);
                            _fpsTimestampsByPid[pid] = q;
                        }
                        q.Enqueue(nowTicks);
                        long cutoff = nowTicks - Stopwatch.Frequency * 2;
                        while (q.Count > 0 && q.Peek() < cutoff) q.Dequeue();
                    }
                }
            }
            catch { }
        }

        public FpsTelemetry SampleFps()
        {
            long now = Stopwatch.GetTimestamp();
            long oneSecAgo = now - Stopwatch.Frequency;
            int bestPid = 0;
            List<long>? bestFrames = null;

            lock (_fpsLock)
            {
                foreach (var kv in _fpsTimestampsByPid.ToList())
                {
                    while (kv.Value.Count > 0 && kv.Value.Peek() < oneSecAgo) kv.Value.Dequeue();
                    if (kv.Value.Count == 0) { _fpsTimestampsByPid.TryRemove(kv.Key, out _); continue; }
                    if (bestFrames == null || kv.Value.Count > bestFrames.Count)
                    {
                        bestPid = kv.Key;
                        bestFrames = kv.Value.ToList();
                    }
                }
            }

            if (bestFrames == null || bestFrames.Count < 2)
                return new FpsTelemetry { IsActive = false };

            double fps = bestFrames.Count;
            var deltasMs = new List<double>(bestFrames.Count - 1);
            for (int i = 1; i < bestFrames.Count; i++)
                deltasMs.Add((bestFrames[i] - bestFrames[i - 1]) * 1000.0 / Stopwatch.Frequency);

            double avgFt = deltasMs.Average();
            deltasMs.Sort();
            double p99Ft = deltasMs[(int)Math.Min(deltasMs.Count - 1, Math.Floor(deltasMs.Count * 0.99))];
            double low1Pct = p99Ft > 0.1 ? 1000.0 / p99Ft : fps;

            string appName = "";
            try { using var p = Process.GetProcessById(bestPid); appName = p.ProcessName; } catch { }

            return new FpsTelemetry
            {
                IsActive = true,
                CurrentFps = fps,
                OnePercentLowFps = Math.Min(fps, low1Pct),
                FrametimeMs = avgFt,
                ActiveAppName = appName
            };
        }

        public Dictionary<int, (ulong Rx, ulong Tx)> DrainEtwNetworkDeltas()
        {
            var res = new Dictionary<int, (ulong, ulong)>();
            foreach (var key in _pidNetBytes.Keys.ToList())
            {
                if (_pidNetBytes.TryRemove(key, out var val))
                    res[key] = ((ulong)Math.Max(0, val.Rx), (ulong)Math.Max(0, val.Tx));
            }
            return res;
        }

        private static void StopSessionByName(string name)
        {
            int propSize = Marshal.SizeOf<EVENT_TRACE_PROPERTIES>() + 1024;
            IntPtr propsPtr = Marshal.AllocHGlobal(propSize);
            try
            {
                for (int i = 0; i < propSize; i++) Marshal.WriteByte(propsPtr, i, 0);
                var props = new EVENT_TRACE_PROPERTIES
                {
                    Wnode = new WNODE_HEADER { BufferSize = (uint)propSize },
                    LoggerNameOffset = (uint)Marshal.SizeOf<EVENT_TRACE_PROPERTIES>()
                };
                Marshal.StructureToPtr(props, propsPtr, false);
                ControlTrace(0, name, propsPtr, 1 /* EVENT_TRACE_CONTROL_STOP */);
            }
            catch { }
            finally { Marshal.FreeHGlobal(propsPtr); }
        }

        private static readonly ConcurrentBag<EventRecordCallback> PinnedCallbacks = new();

        public void Dispose()
        {
            _disposed = true;
            StopSessionByName(FpsSessionName);
            StopSessionByName(NetSessionName);
            try { if (_fpsTraceHandle != 0 && _fpsTraceHandle != ulong.MaxValue) CloseTrace(_fpsTraceHandle); } catch { }
            bool exited = true;
            try { if (_fpsThread != null && _fpsThread.IsAlive) exited = _fpsThread.Join(1500); } catch { exited = false; }
            if (exited)
            {
                if (_fpsLogFilePtr != IntPtr.Zero) { Marshal.FreeHGlobal(_fpsLogFilePtr); _fpsLogFilePtr = IntPtr.Zero; }
                if (_fpsLoggerNamePtr != IntPtr.Zero) { Marshal.FreeHGlobal(_fpsLoggerNamePtr); _fpsLoggerNamePtr = IntPtr.Zero; }
            }
            GC.KeepAlive(_fpsCallbackPin);
        }
    }

    // MARK: - Live TCP/UDP Connections Table & Windows Power Plan Switcher

    public static class NetworkConnectionsReader
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct MIB_TCPROW_OWNER_PID
        {
            public uint State;
            public uint LocalAddr;
            public uint LocalPort;
            public uint RemoteAddr;
            public uint RemotePort;
            public uint OwningPid;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MIB_TCPROW
        {
            public uint State;
            public uint LocalAddr;
            public uint LocalPort;
            public uint RemoteAddr;
            public uint RemotePort;
        }

        [DllImport("iphlpapi.dll", SetLastError = true)]
        private static extern uint SetTcpEntry(ref MIB_TCPROW pTcpRow);

        private static int NetworkToHostPort(uint rawPort) =>
            (int)(((rawPort & 0xFF) << 8) | ((rawPort >> 8) & 0xFF));

        private static string TcpStateName(uint s) => s switch
        {
            1 => "CLOSED",
            2 => "LISTEN",
            3 => "SYN_SENT",
            4 => "SYN_RCVD",
            5 => "ESTABLISHED",
            6 => "FIN_WAIT1",
            7 => "FIN_WAIT2",
            8 => "CLOSE_WAIT",
            9 => "CLOSING",
            10 => "LAST_ACK",
            11 => "TIME_WAIT",
            _ => "OTHER"
        };

        public static List<ActiveConnectionEntry> ReadAll(int maxRows = 80)
        {
            var list = new List<ActiveConnectionEntry>();
            var procNames = new Dictionary<int, (string Name, string? Exe)>();

            (string Name, string? Exe) GetProc(int pid)
            {
                if (procNames.TryGetValue(pid, out var cached)) return cached;
                string? exe = NativeWin32.GetProcessExePath(pid);
                string name = !string.IsNullOrEmpty(exe) ? Path.GetFileNameWithoutExtension(exe) : $"PID {pid}";
                try
                {
                    if (string.IsNullOrEmpty(exe))
                    {
                        using var p = Process.GetProcessById(pid);
                        name = p.ProcessName;
                    }
                }
                catch { }
                procNames[pid] = (name, exe);
                return (name, exe);
            }

            try
            {
                int bufSize = 0;
                NativeWin32.GetExtendedTcpTable(IntPtr.Zero, ref bufSize, true, NativeWin32.AF_INET, NativeWin32.TCP_TABLE_OWNER_PID_ALL, 0);
                if (bufSize > 4 && bufSize < 16 * 1024 * 1024)
                {
                    IntPtr buf = Marshal.AllocHGlobal(bufSize);
                    try
                    {
                        if (NativeWin32.GetExtendedTcpTable(buf, ref bufSize, true, NativeWin32.AF_INET, NativeWin32.TCP_TABLE_OWNER_PID_ALL, 0) == 0)
                        {
                            int count = Marshal.ReadInt32(buf);
                            int rowSize = Marshal.SizeOf<MIB_TCPROW_OWNER_PID>();
                            int safeCount = Math.Min(count, (bufSize - 4) / rowSize);
                            IntPtr ptr = IntPtr.Add(buf, 4);
                            for (int i = 0; i < safeCount; i++)
                            {
                                var row = Marshal.PtrToStructure<MIB_TCPROW_OWNER_PID>(ptr);
                                ptr = IntPtr.Add(ptr, rowSize);
                                int pid = (int)row.OwningPid;
                                if (pid <= 4) continue;
                                var (name, exe) = GetProc(pid);
                                var localIp = new IPAddress(row.LocalAddr).ToString();
                                var remoteIp = new IPAddress(row.RemoteAddr).ToString();
                                int lPort = NetworkToHostPort(row.LocalPort);
                                int rPort = NetworkToHostPort(row.RemotePort);
                                list.Add(new ActiveConnectionEntry
                                {
                                    Pid = pid,
                                    AppName = name,
                                    ExePath = exe,
                                    Protocol = "TCP",
                                    LocalEndpoint = $"{localIp}:{lPort}",
                                    RemoteIp = remoteIp,
                                    RemotePort = rPort,
                                    State = TcpStateName(row.State),
                                    RawLocalAddr = row.LocalAddr,
                                    RawLocalPort = row.LocalPort,
                                    RawRemoteAddr = row.RemoteAddr,
                                    RawRemotePort = row.RemotePort
                                });
                            }
                        }
                    }
                    finally { Marshal.FreeHGlobal(buf); }
                }
            }
            catch { }

            return list
                .OrderByDescending(c => c.State == "ESTABLISHED")
                .ThenByDescending(c => c.RemoteIp != "0.0.0.0" && c.RemoteIp != "127.0.0.1")
                .ThenBy(c => c.AppName)
                .Take(maxRows)
                .ToList();
        }

        public static bool CloseTcpConnection(ActiveConnectionEntry entry)
        {
            if (!entry.CanKillTcp) return false;
            try
            {
                var row = new MIB_TCPROW
                {
                    State = 12, // MIB_TCP_STATE_DELETE_TCB
                    LocalAddr = entry.RawLocalAddr,
                    LocalPort = entry.RawLocalPort,
                    RemoteAddr = entry.RawRemoteAddr,
                    RemotePort = entry.RawRemotePort
                };
                return SetTcpEntry(ref row) == 0;
            }
            catch { return false; }
        }
    }

    public static class WindowsPowerPlanController
    {
        private static readonly Guid SaverGuid = new("a1841308-3541-4fab-bc81-f71556f20b4a");
        private static readonly Guid BalancedGuid = new("381b4222-f694-41f0-9685-ff5bb260df2e");
        private static readonly Guid HighPerfGuid = new("8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c");

        [DllImport("powrprof.dll")]
        private static extern uint PowerGetActiveScheme(IntPtr userRootPowerKey, out IntPtr activePolicyGuid);

        [DllImport("powrprof.dll")]
        private static extern uint PowerSetActiveScheme(IntPtr userRootPowerKey, ref Guid schemeGuid);

        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr hMem);

        public static PowerPlanKind GetActivePlan()
        {
            try
            {
                if (PowerGetActiveScheme(IntPtr.Zero, out IntPtr ptr) == 0 && ptr != IntPtr.Zero)
                {
                    try
                    {
                        var g = Marshal.PtrToStructure<Guid>(ptr);
                        if (g == SaverGuid) return PowerPlanKind.PowerSaver;
                        if (g == HighPerfGuid) return PowerPlanKind.HighPerformance;
                    }
                    finally { LocalFree(ptr); }
                }
            }
            catch { }
            return PowerPlanKind.Balanced;
        }

        public static bool SetPlan(PowerPlanKind plan)
        {
            try
            {
                Guid g = plan switch
                {
                    PowerPlanKind.PowerSaver => SaverGuid,
                    PowerPlanKind.HighPerformance => HighPerfGuid,
                    _ => BalancedGuid
                };
                return PowerSetActiveScheme(IntPtr.Zero, ref g) == 0;
            }
            catch { return false; }
        }
    }
}
