using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Security.Cryptography;
using System.Threading.Tasks;

#if NETFRAMEWORK
namespace System.Runtime.CompilerServices
{
    internal static class IsExternalInit { }
}

namespace System
{
    internal readonly struct Index : IEquatable<Index>
    {
        private readonly int _value;
        public Index(int value, bool fromEnd = false)
        {
            if (value < 0) throw new ArgumentOutOfRangeException(nameof(value));
            _value = fromEnd ? ~value : value;
        }
        private Index(int value) => _value = value;
        public static Index Start => new(0);
        public static Index End => new(~0);
        public int Value => _value < 0 ? ~_value : _value;
        public bool IsFromEnd => _value < 0;
        public int GetOffset(int length) => IsFromEnd ? length - (~_value) : _value;
        public static implicit operator Index(int value) => new(value);
        public bool Equals(Index other) => _value == other._value;
        public override bool Equals(object? obj) => obj is Index other && _value == other._value;
        public override int GetHashCode() => _value;
    }

    internal readonly struct Range : IEquatable<Range>
    {
        public Index Start { get; }
        public Index End { get; }
        public Range(Index start, Index end) { Start = start; End = end; }
        public static Range StartAt(Index start) => new(start, Index.End);
        public static Range EndAt(Index end) => new(Index.Start, end);
        public static Range All => new(Index.Start, Index.End);
        public (int Offset, int Length) GetOffsetAndLength(int length)
        {
            int start = Start.GetOffset(length);
            int end = End.GetOffset(length);
            if ((uint)end > (uint)length || (uint)start > (uint)end)
                throw new ArgumentOutOfRangeException(nameof(length));
            return (start, end - start);
        }
        public bool Equals(Range other) => other.Start.Equals(Start) && other.End.Equals(End);
        public override bool Equals(object? obj) => obj is Range r && Equals(r);
        public override int GetHashCode() => Start.GetHashCode() * 31 + End.GetHashCode();
    }
}
#endif

namespace Win11NetspeedFull
{
#if NETFRAMEWORK
    internal static class Net48CollectionExtensions
    {
        public static TValue GetValueOrDefault<TKey, TValue>(this Dictionary<TKey, TValue> dict, TKey key, TValue defaultValue = default!)
            where TKey : notnull
            => dict.TryGetValue(key, out var val) ? val : defaultValue;
    }
#endif

    internal static class RuntimeCompat
    {
        public static string BuildFlavor
        {
            get
            {
#if NETFRAMEWORK
                return "net48";
#elif BUILD_LITE_RUNTIME
                return "lite-runtime";
#else
                return "standalone";
#endif
            }
        }

        public static string BuildFlavorLabel => BuildFlavor switch
        {
            "net48" => ".NET 4.8",
            "lite-runtime" => ".NET 8 Lite",
            _ => ".NET 8 Standalone"
        };

        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public static int Clamp(int value, int min, int max)
        {
#if NETFRAMEWORK
            return value < min ? min : (value > max ? max : value);
#else
            return Math.Clamp(value, min, max);
#endif
        }

        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public static double Clamp(double value, double min, double max)
        {
#if NETFRAMEWORK
            return value < min ? min : (value > max ? max : value);
#else
            return Math.Clamp(value, min, max);
#endif
        }

        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public static float Clamp(float value, float min, float max)
        {
#if NETFRAMEWORK
            return value < min ? min : (value > max ? max : value);
#else
            return Math.Clamp(value, min, max);
#endif
        }

        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public static long Clamp(long value, long min, long max)
        {
#if NETFRAMEWORK
            return value < min ? min : (value > max ? max : value);
#else
            return Math.Clamp(value, min, max);
#endif
        }

        public static void KillProcessTree(Process process)
        {
#if NETFRAMEWORK
            process.Kill();
#else
            process.Kill(entireProcessTree: true);
#endif
        }

#if NETFRAMEWORK
        private static readonly string? CachedProcessPath = ResolveProcessPath();
        private static readonly int CachedProcessId = Process.GetCurrentProcess().Id;

        private static string? ResolveProcessPath()
        {
            try
            {
                string? p = Process.GetCurrentProcess().MainModule?.FileName;
                if (!string.IsNullOrEmpty(p)) return p;
            }
            catch { }
            try
            {
                string? loc = Assembly.GetEntryAssembly()?.Location;
                if (!string.IsNullOrEmpty(loc)) return loc;
            }
            catch { }
            return null;
        }

        public static string? ProcessPath => CachedProcessPath;
        public static int ProcessId => CachedProcessId;

        public static T[] GetEnumValues<T>() where T : struct, Enum
            => (T[])Enum.GetValues(typeof(T));

        public static string Sha256Hex(byte[] data)
        {
            using var sha = SHA256.Create();
            return BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "");
        }

        public static Task WriteAllTextAsync(string path, string contents)
            => Task.Run(() => File.WriteAllText(path, contents));

        public static Task WriteAllBytesAsync(string path, byte[] bytes)
            => Task.Run(() => File.WriteAllBytes(path, bytes));
#else
        public static string? ProcessPath => Environment.ProcessPath;
        public static int ProcessId => Environment.ProcessId;

        public static T[] GetEnumValues<T>() where T : struct, Enum
            => Enum.GetValues<T>();

        public static string Sha256Hex(byte[] data)
            => Convert.ToHexString(SHA256.HashData(data));

        public static Task WriteAllTextAsync(string path, string contents)
            => File.WriteAllTextAsync(path, contents);

        public static Task WriteAllBytesAsync(string path, byte[] bytes)
            => File.WriteAllBytesAsync(path, bytes);
#endif
    }

#if NETFRAMEWORK
    internal static class Net48Bootstrap
    {
        private static readonly ConcurrentDictionary<string, Assembly?> Loaded = new(StringComparer.OrdinalIgnoreCase);
        private static string? _cacheDir;
        private static bool _installed;

        [System.Runtime.InteropServices.DllImport("user32.dll")]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr value);

        public static void Install()
        {
            if (_installed) return;
            _installed = true;

            try
            {
                // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = (IntPtr)(-4) on Windows 10 1703+ / Windows 11
                SetProcessDpiAwarenessContext(new IntPtr(-4));
            }
            catch { }

            try
            {
                // Enable TLS 1.2 (3072) and TLS 1.3 (12288) on .NET Framework 4.8 for GitHub API / update downloads
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)12288; } catch { }
            }
            catch { }

            try
            {
                AppContext.SetSwitch("Switch.System.Windows.DoNotScaleForDpiChanges", false);
                AppContext.SetSwitch("Switch.System.Windows.Media.EnableHardwareAccelerationInRdp", true);
            }
            catch { }

            AppDomain.CurrentDomain.AssemblyResolve += OnAssemblyResolve;
        }

        private static string GetCacheDir()
        {
            if (_cacheDir != null) return _cacheDir;
            string key = "v2.2.3";
            try
            {
                string? exe = RuntimeCompat.ProcessPath;
                if (!string.IsNullOrEmpty(exe) && File.Exists(exe))
                {
                    var fi = new FileInfo(exe);
                    key = $"{fi.Length:x}-{fi.LastWriteTimeUtc.Ticks:x}";
                }
            }
            catch { }

            string baseDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Win11NetspeedFull", ".net48-cache", key);
            _cacheDir = baseDir;
            return baseDir;
        }

        private static Assembly? OnAssemblyResolve(object? sender, ResolveEventArgs args)
        {
            string? simpleName;
            try { simpleName = new AssemblyName(args.Name).Name; }
            catch { return null; }

            if (string.IsNullOrEmpty(simpleName) || simpleName.EndsWith(".resources", StringComparison.OrdinalIgnoreCase))
                return null;

            return Loaded.GetOrAdd(simpleName, ResolveEmbeddedAssembly);
        }

        private static Assembly? ResolveEmbeddedAssembly(string simpleName)
        {
            try
            {
                foreach (var loaded in AppDomain.CurrentDomain.GetAssemblies())
                {
                    if (string.Equals(loaded.GetName().Name, simpleName, StringComparison.OrdinalIgnoreCase))
                        return loaded;
                }

                var entry = Assembly.GetExecutingAssembly();
                string targetRes = $"Net48Dep.{simpleName}.dll.gz";
                string? matched = null;
                foreach (var resName in entry.GetManifestResourceNames())
                {
                    if (string.Equals(resName, targetRes, StringComparison.OrdinalIgnoreCase))
                    {
                        matched = resName;
                        break;
                    }
                }
                if (matched == null) return null;

                // Extract each DLL into its own isolated subfolder so Assembly.Location stays valid
                // (for LibreHardwareMonitorLib) while avoiding LoadFrom sibling probing version mismatches
                // when no external .exe.config bindingRedirect file is present.
                try
                {
                    string depDir = Path.Combine(GetCacheDir(), simpleName);
                    Directory.CreateDirectory(depDir);
                    string targetPath = Path.Combine(depDir, simpleName + ".dll");
                    if (!File.Exists(targetPath))
                    {
                        string tmpPath = Path.Combine(depDir, $"{simpleName}.{Guid.NewGuid():N}.tmp");
                        using (var resStream = entry.GetManifestResourceStream(matched))
                        {
                            if (resStream == null) return null;
                            using var gz = new GZipStream(resStream, CompressionMode.Decompress);
                            using var fs = File.Create(tmpPath);
                            gz.CopyTo(fs);
                        }
                        try
                        {
                            if (!File.Exists(targetPath)) File.Move(tmpPath, targetPath);
                            else File.Delete(tmpPath);
                        }
                        catch
                        {
                            try { File.Delete(tmpPath); } catch { }
                        }
                    }
                    if (File.Exists(targetPath))
                        return Assembly.LoadFrom(targetPath);
                }
                catch { }

                using var memStream = entry.GetManifestResourceStream(matched);
                if (memStream == null) return null;
                using var gzMem = new GZipStream(memStream, CompressionMode.Decompress);
                using var ms = new MemoryStream();
                gzMem.CopyTo(ms);
                return Assembly.Load(ms.ToArray());
            }
            catch
            {
                return null;
            }
        }
    }
#endif
}
