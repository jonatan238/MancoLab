// MancoLab - Native helpers (C# 5 compatible, compiled at runtime by PowerShell Add-Type)
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace MancoLab
{
    public class DisplayInfo
    {
        public string Device;
        public string Adapter;
        public string Monitor;
        public string MonitorPath;   // \\?\DISPLAY#GSM5B7F#5&xxx&0&UID4352#{...}: identifica el monitor físico
        public bool Primary;
        public int Width;
        public int Height;
        public int Hz;
        public int Bpp;
        public int MaxHz;
        public int NativeWidth;
        public int NativeHeight;
    }

    public class ProcInfo
    {
        public int Pid;
        public string Name;
        public double Cpu;
        public long Memory;      // working set privado (como el Administrador de tareas)
        public long WorkingSet;
        public int Threads;
        public double Io;        // bytes/s de lectura + escritura (disco y otras E/S) desde la consulta anterior
        public int BasePriority;
    }

    public static class Native
    {
        // ------------------------------------------------------------------ CPU total
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

        static long _pIdle, _pKernel, _pUser;
        static readonly object _cpuLock = new object();

        public static double GetCpuUsage()
        {
            long idle, kernel, user;
            if (!GetSystemTimes(out idle, out kernel, out user)) return -1;
            lock (_cpuLock)
            {
                long dIdle = idle - _pIdle, dKernel = kernel - _pKernel, dUser = user - _pUser;
                _pIdle = idle; _pKernel = kernel; _pUser = user;
                long total = dKernel + dUser;
                if (total <= 0) return 0;
                double v = (1.0 - (double)dIdle / total) * 100.0;
                return Math.Max(0, Math.Min(100, v));
            }
        }

        // ------------------------------------------------------------------ CPU por núcleo
        [DllImport("ntdll.dll")]
        static extern int NtQuerySystemInformation(int cls, IntPtr buf, int len, out int retLen);

        static long[] _cIdle, _cTotal;
        static readonly object _coreLock = new object();

        public static double[] GetCoreUsage()
        {
            int n = Environment.ProcessorCount;
            int size = 48 * n;
            IntPtr b = Marshal.AllocHGlobal(size);
            try
            {
                int ret;
                if (NtQuerySystemInformation(8, b, size, out ret) != 0) return new double[0];
                int count = Math.Min(n, ret / 48);
                double[] res = new double[count];
                lock (_coreLock)
                {
                    if (_cIdle == null || _cIdle.Length != count) { _cIdle = new long[count]; _cTotal = new long[count]; }
                    for (int i = 0; i < count; i++)
                    {
                        long idle = Marshal.ReadInt64(b, i * 48);
                        long kern = Marshal.ReadInt64(b, i * 48 + 8);
                        long user = Marshal.ReadInt64(b, i * 48 + 16);
                        long tot = kern + user;
                        long dI = idle - _cIdle[i], dT = tot - _cTotal[i];
                        res[i] = dT > 0 ? Math.Max(0, Math.Min(100, (1.0 - (double)dI / dT) * 100.0)) : 0;
                        _cIdle[i] = idle; _cTotal[i] = tot;
                    }
                }
                return res;
            }
            finally { Marshal.FreeHGlobal(b); }
        }

        // ------------------------------------------------------------------ Procesos (como el Administrador de tareas)
        static Dictionary<int, long> _pPrev = new Dictionary<int, long>();
        static Dictionary<int, long> _pPrevIo = new Dictionary<int, long>();
        static long _pTick;
        static readonly object _procLock = new object();

        public static List<ProcInfo> GetProcesses()
        {
            int len = 1 << 20;
            IntPtr buf = IntPtr.Zero;
            int ret;
            for (int attempt = 0; attempt < 6; attempt++)
            {
                buf = Marshal.AllocHGlobal(len);
                int st = NtQuerySystemInformation(5, buf, len, out ret);
                if (st == unchecked((int)0xC0000004)) { Marshal.FreeHGlobal(buf); buf = IntPtr.Zero; len = Math.Max(len * 2, ret + 65536); continue; }
                if (st != 0) { Marshal.FreeHGlobal(buf); return new List<ProcInfo>(); }
                break;
            }
            if (buf == IntPtr.Zero) return new List<ProcInfo>();
            try
            {
                List<ProcInfo> list = new List<ProcInfo>();
                Dictionary<int, long> cur = new Dictionary<int, long>();
                Dictionary<int, long> curIo = new Dictionary<int, long>();
                long now = Stopwatch.GetTimestamp();
                double elapsed;
                Dictionary<int, long> prev, prevIo;
                lock (_procLock) { elapsed = _pTick == 0 ? 0 : (now - _pTick) * 1e7 / Stopwatch.Frequency; prev = _pPrev; prevIo = _pPrevIo; }
                int cpus = Environment.ProcessorCount;
                long off = 0;
                while (true)
                {
                    IntPtr p = new IntPtr(buf.ToInt64() + off);
                    int next = Marshal.ReadInt32(p, 0);
                    ProcInfo pi = new ProcInfo();
                    pi.Threads = Marshal.ReadInt32(p, 4);
                    pi.Memory = Marshal.ReadInt64(p, 8);
                    long user = Marshal.ReadInt64(p, 40);
                    long kern = Marshal.ReadInt64(p, 48);
                    int nameLen = (ushort)Marshal.ReadInt16(p, 56);
                    IntPtr nameBuf = Marshal.ReadIntPtr(p, 64);
                    pi.Pid = (int)Marshal.ReadIntPtr(p, 80).ToInt64();
                    pi.WorkingSet = Marshal.ReadIntPtr(p, 144).ToInt64();
                    pi.BasePriority = Marshal.ReadInt32(p, 72);
                    long io = Marshal.ReadInt64(p, 232) + Marshal.ReadInt64(p, 240);   // ReadTransferCount + WriteTransferCount
                    curIo[pi.Pid] = io;
                    string name = nameBuf == IntPtr.Zero ? (pi.Pid == 0 ? "Idle" : "System") : Marshal.PtrToStringUni(nameBuf, nameLen / 2);
                    if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) name = name.Substring(0, name.Length - 4);
                    pi.Name = name;
                    long total = user + kern;
                    cur[pi.Pid] = total;
                    long pt;
                    if (elapsed > 0 && pi.Pid != 0 && prev.TryGetValue(pi.Pid, out pt))
                        pi.Cpu = Math.Max(0, Math.Min(100, (total - pt) / elapsed / cpus * 100.0));
                    long pio;
                    if (elapsed > 0 && pi.Pid != 0 && prevIo.TryGetValue(pi.Pid, out pio))
                        pi.Io = Math.Max(0, (io - pio) / (elapsed / 1e7));
                    list.Add(pi);
                    if (next == 0) break;
                    off += next;
                }
                lock (_procLock) { _pPrev = cur; _pPrevIo = curIo; _pTick = now; }
                return list;
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        // ------------------------------------------------------------------ Memoria
        [StructLayout(LayoutKind.Sequential)]
        public struct MEMORYSTATUSEX
        {
            public uint dwLength; public uint dwMemoryLoad;
            public ulong ullTotalPhys; public ulong ullAvailPhys; public ulong ullTotalPageFile; public ulong ullAvailPageFile;
            public ulong ullTotalVirtual; public ulong ullAvailVirtual; public ulong ullAvailExtendedVirtual;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX m);

        public static double[] GetMemory()
        {
            MEMORYSTATUSEX m = new MEMORYSTATUSEX();
            m.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
            if (!GlobalMemoryStatusEx(ref m)) return new double[] { 0, 0, 0 };
            return new double[] { (double)m.ullTotalPhys, (double)m.ullAvailPhys, (double)m.dwMemoryLoad };
        }

        [DllImport("kernel32.dll")]
        static extern ulong GetTickCount64();
        public static double UptimeSeconds() { return GetTickCount64() / 1000.0; }

        // ------------------------------------------------------------------ Temporizador
        [DllImport("ntdll.dll")]
        static extern int NtQueryTimerResolution(out uint minimum, out uint maximum, out uint current);
        [DllImport("ntdll.dll")]
        static extern int NtSetTimerResolution(uint desired, [MarshalAs(UnmanagedType.U1)] bool set, out uint current);

        public static double[] GetTimerResolution()
        {
            uint mn, mx, cur;
            if (NtQueryTimerResolution(out mn, out mx, out cur) != 0) return new double[] { 0, 0, 0 };
            return new double[] { cur / 10000.0, mn / 10000.0, mx / 10000.0 };
        }

        public static double SetTimerResolution(double ms, bool enable)
        {
            uint cur;
            NtSetTimerResolution((uint)(ms * 10000), enable, out cur);
            return cur / 10000.0;
        }

        // ------------------------------------------------------------------ Privilegios / listas de memoria
        [DllImport("ntdll.dll")]
        static extern int NtSetSystemInformation(int infoClass, ref int info, int length);
        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool OpenProcessToken(IntPtr process, int access, out IntPtr token);
        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool LookupPrivilegeValue(string host, string name, out long luid);
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        struct TOKPRIV { public int Count; public long Luid; public int Attr; }
        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TOKPRIV state, int len, IntPtr prev, IntPtr retLen);
        [DllImport("kernel32.dll")]
        static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")]
        static extern bool CloseHandle(IntPtr h);

        public static bool EnablePrivilege(string name)
        {
            IntPtr tok;
            if (!OpenProcessToken(GetCurrentProcess(), 0x0020 | 0x0008, out tok)) return false;
            try
            {
                TOKPRIV tp; tp.Count = 1; tp.Attr = 2;
                if (!LookupPrivilegeValue(null, name, out tp.Luid)) return false;
                if (!AdjustTokenPrivileges(tok, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) return false;
                return Marshal.GetLastWin32Error() == 0;
            }
            finally { CloseHandle(tok); }
        }

        // 2 = vaciar working sets, 3 = vaciar lista modificada, 4 = purgar standby
        public static int MemoryCommand(int command)
        {
            EnablePrivilege("SeProfileSingleProcessPrivilege");
            EnablePrivilege("SeIncreaseQuotaPrivilege");
            int c = command;
            return NtSetSystemInformation(80, ref c, 4);
        }

        // ------------------------------------------------------------------ Pantallas
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct DISPLAY_DEVICE
        {
            public int cb;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
            public int StateFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct DEVMODE
        {
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
            public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
            public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
            public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
            public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
            public int dmDisplayFlags; public int dmDisplayFrequency; public int dmICMMethod; public int dmICMIntent;
            public int dmMediaType; public int dmDitherType; public int dmReserved1; public int dmReserved2;
            public int dmPanningWidth; public int dmPanningHeight;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern bool EnumDisplayDevices(string device, uint index, ref DISPLAY_DEVICE dd, uint flags);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern bool EnumDisplaySettings(string device, int mode, ref DEVMODE dm);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int ChangeDisplaySettingsEx(string device, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr lparam);

        static DEVMODE NewDevMode()
        {
            DEVMODE d = new DEVMODE();
            d.dmDeviceName = new string('\0', 32);
            d.dmFormName = new string('\0', 32);
            d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
            return d;
        }

        public static List<DisplayInfo> GetDisplays()
        {
            List<DisplayInfo> list = new List<DisplayInfo>();
            for (uint i = 0; i < 32; i++)
            {
                DISPLAY_DEVICE dd = new DISPLAY_DEVICE();
                dd.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
                if (!EnumDisplayDevices(null, i, ref dd, 0)) break;
                if ((dd.StateFlags & 1) == 0) continue;
                DisplayInfo info = new DisplayInfo();
                info.Device = dd.DeviceName; info.Adapter = dd.DeviceString; info.Primary = (dd.StateFlags & 4) != 0;
                DISPLAY_DEVICE mon = new DISPLAY_DEVICE();
                mon.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
                if (EnumDisplayDevices(dd.DeviceName, 0, ref mon, 0)) info.Monitor = mon.DeviceString;
                DISPLAY_DEVICE monPath = new DISPLAY_DEVICE();
                monPath.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
                if (EnumDisplayDevices(dd.DeviceName, 0, ref monPath, 1)) info.MonitorPath = monPath.DeviceID;
                DEVMODE cur = NewDevMode();
                if (EnumDisplaySettings(dd.DeviceName, -1, ref cur))
                {
                    info.Width = cur.dmPelsWidth; info.Height = cur.dmPelsHeight; info.Hz = cur.dmDisplayFrequency; info.Bpp = cur.dmBitsPerPel;
                }
                int maxHz = info.Hz, nw = 0, nh = 0;
                for (int m = 0; m < 4000; m++)
                {
                    DEVMODE dm = NewDevMode();
                    if (!EnumDisplaySettings(dd.DeviceName, m, ref dm)) break;
                    if (dm.dmPelsWidth == info.Width && dm.dmPelsHeight == info.Height && dm.dmDisplayFrequency > maxHz) maxHz = dm.dmDisplayFrequency;
                    if ((long)dm.dmPelsWidth * dm.dmPelsHeight > (long)nw * nh) { nw = dm.dmPelsWidth; nh = dm.dmPelsHeight; }
                }
                info.MaxHz = maxHz; info.NativeWidth = nw; info.NativeHeight = nh;
                list.Add(info);
            }
            return list;
        }

        public static int SetRefreshRate(string device, int hz, bool test)
        {
            DEVMODE dm = NewDevMode();
            if (!EnumDisplaySettings(device, -1, ref dm)) return -100;
            dm.dmDisplayFrequency = hz;
            dm.dmFields = 0x400000 | 0x80000 | 0x100000;
            int r = ChangeDisplaySettingsEx(device, ref dm, IntPtr.Zero, 2, IntPtr.Zero);
            if (r != 0 || test) return r;
            return ChangeDisplaySettingsEx(device, ref dm, IntPtr.Zero, 1, IntPtr.Zero);
        }

        // ------------------------------------------------------------------ SystemParametersInfo
        [DllImport("user32.dll", SetLastError = true)]
        static extern bool SystemParametersInfo(uint action, uint param, int[] vparam, uint winIni);
        [DllImport("user32.dll", EntryPoint = "SystemParametersInfo", SetLastError = true)]
        static extern bool SystemParametersInfoPtr(uint action, uint param, IntPtr vparam, uint winIni);
        [DllImport("user32.dll", EntryPoint = "SystemParametersInfo", SetLastError = true)]
        static extern bool SystemParametersInfoRef(uint action, uint param, ref int vparam, uint winIni);
        [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool SystemParametersInfoStr(uint action, uint param, string vparam, uint winIni);

        public static bool SetMouseParams(int t1, int t2, int accel) { return SystemParametersInfo(0x0004, 0, new int[] { t1, t2, accel }, 3); }
        public static bool SetKeyboardDelay(int d) { return SystemParametersInfoPtr(0x0017, (uint)d, IntPtr.Zero, 3); }
        public static bool SetKeyboardSpeed(int s) { return SystemParametersInfoPtr(0x000B, (uint)s, IntPtr.Zero, 3); }
        public static bool SetWallpaper(string path) { return SystemParametersInfoStr(0x0014, 0, path, 3); }
        public static bool SetWindowAnimations(bool on) { return SystemParametersInfoPtr(0x1043, 0, new IntPtr(on ? 1 : 0), 3); }
        public static bool GetWindowAnimations() { int v = 1; SystemParametersInfoRef(0x1042, 0, ref v, 0); return v != 0; }

        // ------------------------------------------------------------------ Ventanas
        [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
        [DllImport("kernel32.dll")] static extern uint GetConsoleProcessList(uint[] list, uint count);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
        [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

        public static void HideOwnConsole()
        {
            IntPtr h = GetConsoleWindow();
            if (h == IntPtr.Zero) return;
            uint[] procs = new uint[8];
            if (GetConsoleProcessList(procs, 8) <= 1) ShowWindow(h, 0);
        }

        // Ventana que no recibe clics ni foco (overlay de FPS)
        public static void MakeClickThrough(IntPtr hwnd)
        {
            int ex = GetWindowLong(hwnd, -20);
            SetWindowLong(hwnd, -20, ex | 0x20 | 0x80 | 0x80000 | 0x08000000);
        }

        public static int ForegroundPid()
        {
            uint pid;
            GetWindowThreadProcessId(GetForegroundWindow(), out pid);
            return (int)pid;
        }

        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);

        // backdrop: 0 = ninguno, 2 = Mica, 3 = Acrílico, 4 = Mica alternativa
        public static bool StyleWindow(IntPtr hwnd, bool dark, int backdrop)
        {
            try
            {
                int d = dark ? 1 : 0;
                DwmSetWindowAttribute(hwnd, 20, ref d, 4);
                int round = 2;
                DwmSetWindowAttribute(hwnd, 33, ref round, 4);
                int border = unchecked((int)0xFFFFFFFE);
                DwmSetWindowAttribute(hwnd, 34, ref border, 4);
                if (backdrop >= 0)
                {
                    int b = backdrop;
                    return DwmSetWindowAttribute(hwnd, 38, ref b, 4) == 0;
                }
                return true;
            }
            catch { return false; }
        }

        // Desenfoque "detrás de la ventana" (ACCENT_ENABLE_BLURBEHIND). Se ve bastante más
        // transparente que el acrílico de Windows 11 y también funciona en Windows 10.
        [StructLayout(LayoutKind.Sequential)]
        struct AccentPolicy { public int AccentState; public int AccentFlags; public int GradientColor; public int AnimationId; }
        [StructLayout(LayoutKind.Sequential)]
        struct WinCompAttrData { public int Attribute; public IntPtr Data; public int SizeOfData; }
        [DllImport("user32.dll")]
        static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WinCompAttrData data);
        public static bool SetAccent(IntPtr hwnd, int state, int color)
        {
            try
            {
                AccentPolicy ap = new AccentPolicy();
                ap.AccentState = state; ap.AccentFlags = (state == 4) ? 2 : 0; ap.GradientColor = color;
                int size = Marshal.SizeOf(typeof(AccentPolicy));
                IntPtr p = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.StructureToPtr(ap, p, false);
                    WinCompAttrData d = new WinCompAttrData();
                    d.Attribute = 19; d.Data = p; d.SizeOfData = size;
                    return SetWindowCompositionAttribute(hwnd, ref d) != 0;
                }
                finally { Marshal.FreeHGlobal(p); }
            }
            catch { return false; }
        }

        // Extiende el "vidrio" de DWM a toda la ventana: necesario para que el fondo acrílico se vea
        [StructLayout(LayoutKind.Sequential)]
        struct Margins { public int L, R, T, B; }
        [DllImport("dwmapi.dll")]
        static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref Margins m);
        public static bool ExtendFrame(IntPtr h, bool on)
        {
            try { Margins m = new Margins(); int v = on ? -1 : 0; m.L = v; m.R = v; m.T = v; m.B = v; return DwmExtendFrameIntoClientArea(h, ref m) == 0; }
            catch { return false; }
        }

        // 3 = un juego Direct3D está en pantalla completa EXCLUSIVA: Windows no deja dibujar encima
        [DllImport("shell32.dll")]
        static extern int SHQueryUserNotificationState(out int state);
        public static int NotificationState()
        {
            try { int s; if (SHQueryUserNotificationState(out s) == 0) return s; } catch { }
            return 0;
        }

        // Mantiene una ventana por encima de todo (para el overlay de FPS)
        [DllImport("user32.dll")]
        static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        public static void BringToTopMost(IntPtr h)
        {
            try { SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 | 0x0040 | 0x0200); } catch { }
        }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        static extern int SetCurrentProcessExplicitAppUserModelID(string id);
        public static void SetAppId(string id) { try { SetCurrentProcessExplicitAppUserModelID(id); } catch { } }
    }

    // ====================================================================== Contador de FPS (ETW)
    // Cuenta los eventos Present de DXGI (DirectX 10/11/12) y Direct3D 9 por proceso,
    // igual que hacen PresentMon / CapFrameX. Requiere permisos de administrador.
    public static class Fps
    {
        const string SessionName = "MancoLabFpsSession";
        static ulong _session;
        static ulong _trace = ulong.MaxValue;
        static IntPtr _logfile = IntPtr.Zero;
        static IntPtr _loggerName = IntPtr.Zero;
        static Thread _thread;
        static EventRecordCallback _cb;
        static readonly object _lk = new object();
        static readonly double _freq = Stopwatch.Frequency;

        class PidData
        {
            public Queue<long> Recent = new Queue<long>();
            public long Last;
            public int LastSeenTick;
            public long Total;
            public bool Recording;
            public List<float> Frames = new List<float>();
            public int Dropped;                                  // fotogramas antiguos descartados (los índices siguen contando)
            public double Ema;                                   // frametime típico (media móvil)
            public List<double[]> Spikes = new List<double[]>(); // { hora (ticks), ms, típico ms }
        }
        static Dictionary<int, PidData> _data = new Dictionary<int, PidData>();

        public static string LastError = "";

        [UnmanagedFunctionPointer(CallingConvention.Winapi)]
        delegate void EventRecordCallback(IntPtr rec);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
        static extern uint StartTraceW(out ulong handle, string name, IntPtr props);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
        static extern uint ControlTraceW(ulong handle, string name, IntPtr props, uint code);
        [DllImport("advapi32.dll")]
        static extern uint EnableTraceEx2(ulong handle, ref Guid provider, uint code, byte level, ulong any, ulong all, uint timeout, IntPtr p);
        [DllImport("advapi32.dll")]
        static extern ulong OpenTraceW(IntPtr logfile);
        [DllImport("advapi32.dll")]
        static extern uint ProcessTrace(ulong[] handles, uint count, IntPtr start, IntPtr end);
        [DllImport("advapi32.dll")]
        static extern uint CloseTrace(ulong handle);

        static readonly Guid DxgiProvider = new Guid("CA11C036-0102-4A2D-A6AD-F03CFED5D3C9");
        static readonly Guid D3D9Provider = new Guid("783ACA0A-790E-4D7F-8451-AA850511C6B9");

        public static bool Running { get { return _thread != null && _thread.IsAlive; } }

        static IntPtr NewProps()
        {
            int size = 120 + (SessionName.Length + 1) * 2 + 16;
            IntPtr p = Marshal.AllocHGlobal(size);
            Marshal.Copy(new byte[size], 0, p, size);
            Marshal.WriteInt32(p, 0, size);       // Wnode.BufferSize
            Marshal.WriteInt32(p, 40, 1);         // ClientContext = QPC
            Marshal.WriteInt32(p, 44, 0x20000);   // WNODE_FLAG_TRACED_GUID
            Marshal.WriteInt32(p, 48, 64);        // BufferSize (KB)
            Marshal.WriteInt32(p, 52, 4);         // MinimumBuffers
            Marshal.WriteInt32(p, 56, 32);        // MaximumBuffers
            Marshal.WriteInt32(p, 64, 0x100);     // EVENT_TRACE_REAL_TIME_MODE
            Marshal.WriteInt32(p, 68, 1);         // FlushTimer (s)
            Marshal.WriteInt32(p, 116, 120);      // LoggerNameOffset
            return p;
        }

        public static bool Start()
        {
            lock (_lk)
            {
                if (Running) return true;
                LastError = "";
                IntPtr props = NewProps();
                try
                {
                    ControlTraceW(0, SessionName, props, 1); // detener una sesión anterior colgada
                    Marshal.FreeHGlobal(props);
                    props = NewProps();
                    uint r = StartTraceW(out _session, SessionName, props);
                    if (r != 0) { LastError = r == 5 ? "Se necesitan permisos de administrador" : "StartTrace error " + r; return false; }
                    Guid g = DxgiProvider;
                    EnableTraceEx2(_session, ref g, 1, 5, ulong.MaxValue, 0, 0, IntPtr.Zero);
                    g = D3D9Provider;
                    EnableTraceEx2(_session, ref g, 1, 5, ulong.MaxValue, 0, 0, IntPtr.Zero);

                    _logfile = Marshal.AllocHGlobal(448);
                    Marshal.Copy(new byte[448], 0, _logfile, 448);
                    _loggerName = Marshal.StringToHGlobalUni(SessionName);
                    Marshal.WriteIntPtr(_logfile, 8, _loggerName);
                    Marshal.WriteInt32(_logfile, 28, 0x100 | 0x10000000); // REAL_TIME | EVENT_RECORD
                    _cb = new EventRecordCallback(OnEvent);
                    Marshal.WriteIntPtr(_logfile, 424, Marshal.GetFunctionPointerForDelegate(_cb));
                    _trace = OpenTraceW(_logfile);
                    if (_trace == ulong.MaxValue) { LastError = "OpenTrace error " + Marshal.GetLastWin32Error(); StopInternal(); return false; }
                    ulong th = _trace;
                    _thread = new Thread(delegate () { try { ProcessTrace(new ulong[] { th }, 1, IntPtr.Zero, IntPtr.Zero); } catch { } });
                    _thread.IsBackground = true;
                    _thread.Start();
                    return true;
                }
                catch (Exception ex) { LastError = ex.Message; return false; }
                finally { Marshal.FreeHGlobal(props); }
            }
        }

        static void StopInternal()
        {
            IntPtr props = NewProps();
            try { ControlTraceW(0, SessionName, props, 1); } finally { Marshal.FreeHGlobal(props); }
            if (_trace != ulong.MaxValue) { try { CloseTrace(_trace); } catch { } _trace = ulong.MaxValue; }
        }

        public static void Stop()
        {
            lock (_lk)
            {
                StopInternal();
                _thread = null;
            }
        }

        static void OnEvent(IntPtr rec)
        {
            try
            {
                int d1 = Marshal.ReadInt32(rec, 24);
                int id = (ushort)Marshal.ReadInt16(rec, 40);
                bool present = (d1 == unchecked((int)0xCA11C036) && id == 42) || (d1 == 0x783ACA0A && id == 1);
                if (!present) return;
                int pid = Marshal.ReadInt32(rec, 12);
                long ts = Marshal.ReadInt64(rec, 16);
                lock (_data)
                {
                    PidData d;
                    if (!_data.TryGetValue(pid, out d)) { d = new PidData(); _data[pid] = d; }
                    d.Recent.Enqueue(ts);
                    long limit = ts - (long)(_freq * 2);
                    while (d.Recent.Count > 0 && d.Recent.Peek() < limit) d.Recent.Dequeue();
                    if (d.Recording && d.Last > 0)
                    {
                        double ms = (ts - d.Last) * 1000.0 / _freq;
                        if (ms > 0 && ms < 2000)
                        {
                            // partidas largas: se descartan los más antiguos en vez de dejar de grabar
                            if (d.Frames.Count >= 600000) { d.Frames.RemoveRange(0, 300000); d.Dropped += 300000; }
                            d.Frames.Add((float)ms);
                        }
                        if (ms > 0 && ms < 5000)
                        {
                            // tirón: un fotograma que tarda 2,5 veces lo normal y al menos 12 ms más (se nota a simple vista)
                            if (d.Ema > 0 && ms > d.Ema * 2.5 && ms > d.Ema + 12 && ms > 22 && d.Spikes.Count < 400)
                                d.Spikes.Add(new double[] { DateTime.Now.Ticks, ms, d.Ema });
                            d.Ema = d.Ema <= 0 ? ms : d.Ema * 0.97 + Math.Min(ms, d.Ema * 2) * 0.03;
                        }
                    }
                    d.Last = ts;
                    d.Total++;
                    d.LastSeenTick = Environment.TickCount;
                }
            }
            catch { }
        }

        // FPS del último segundo para un proceso (0 si no presenta fotogramas)
        public static double GetFps(int pid)
        {
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d)) return 0;
                if (Environment.TickCount - d.LastSeenTick > 2500) return 0;
                long from = d.Last - (long)_freq;
                int n = 0;
                foreach (long t in d.Recent) if (t > from) n++;
                return n;
            }
        }

        // Tiempo de fotograma medio de los últimos ~0.5 s (ms)
        public static double GetFrameTime(int pid)
        {
            double fps = GetFps(pid);
            return fps > 0 ? 1000.0 / fps : 0;
        }

        // PID que más fotogramas presenta ahora mismo (para detectar el juego activo)
        public static int TopPresenter(int[] exclude)
        {
            int best = 0; int bestCount = 0;
            lock (_data)
            {
                foreach (KeyValuePair<int, PidData> kv in _data)
                {
                    if (Environment.TickCount - kv.Value.LastSeenTick > 2500) continue;
                    if (exclude != null && Array.IndexOf(exclude, kv.Key) >= 0) continue;
                    if (kv.Value.Recent.Count > bestCount) { bestCount = kv.Value.Recent.Count; best = kv.Key; }
                }
            }
            return bestCount >= 20 ? best : 0;
        }

        public static void BeginRecording(int pid)
        {
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d)) { d = new PidData(); _data[pid] = d; }
                d.Frames.Clear(); d.Dropped = 0;
                d.Recording = true;
            }
        }

        // { fps medio, 1% low, 0.1% low, fotogramas, frametime máximo ms }
        public static double[] GetStats(int pid)
        {
            float[] arr;
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d) || d.Frames.Count < 10) return new double[] { 0, 0, 0, 0, 0 };
                arr = d.Frames.ToArray();
            }
            double sum = 0; double mx = 0;
            for (int i = 0; i < arr.Length; i++) { sum += arr[i]; if (arr[i] > mx) mx = arr[i]; }
            float[] sorted = (float[])arr.Clone();
            Array.Sort(sorted);
            double p99 = sorted[Math.Min(sorted.Length - 1, (int)(sorted.Length * 0.99))];
            double p999 = sorted[Math.Min(sorted.Length - 1, (int)(sorted.Length * 0.999))];
            return new double[] { 1000.0 / (sum / arr.Length), 1000.0 / p99, 1000.0 / p999, arr.Length, mx };
        }

        // Fotogramas grabados hasta ahora (para medir tramos sin borrar la grabación de la partida)
        public static int GetFrameCount(int pid)
        {
            lock (_data) { PidData d; return _data.TryGetValue(pid, out d) ? d.Dropped + d.Frames.Count : 0; }
        }

        // FPS de cada segundo completo dentro de los fotogramas [from, to)
        public static double[] GetSecondFps(int pid, int from, int to)
        {
            float[] arr;
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d)) return new double[0];
                from = Math.Max(0, from - d.Dropped); to = Math.Min(d.Frames.Count, to - d.Dropped);
                if (to - from < 2) return new double[0];
                arr = d.Frames.GetRange(from, to - from).ToArray();
            }
            List<double> res = new List<double>();
            double acc = 0; int n = 0;
            for (int i = 0; i < arr.Length; i++)
            {
                acc += arr[i]; n++;
                if (acc >= 1000.0) { res.Add(n * 1000.0 / acc); acc = 0; n = 0; }
            }
            return res.ToArray();
        }

        // { fps medio, 1% low, 0.1% low, fotogramas, frametime máx, desviación del frametime ms } de los fotogramas [from, to)
        public static double[] GetStatsRange(int pid, int from, int to)
        {
            float[] arr;
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d)) return new double[] { 0, 0, 0, 0, 0, 0 };
                from = Math.Max(0, from - d.Dropped); to = Math.Min(d.Frames.Count, to - d.Dropped);
                if (to - from < 10) return new double[] { 0, 0, 0, Math.Max(0, to - from), 0, 0 };
                arr = d.Frames.GetRange(from, to - from).ToArray();
            }
            double sum = 0, mx = 0;
            for (int i = 0; i < arr.Length; i++) { sum += arr[i]; if (arr[i] > mx) mx = arr[i]; }
            double mean = sum / arr.Length, var = 0;
            for (int i = 0; i < arr.Length; i++) { double dv = arr[i] - mean; var += dv * dv; }
            float[] s = (float[])arr.Clone(); Array.Sort(s);
            double p99 = s[Math.Min(s.Length - 1, (int)(s.Length * 0.99))], p999 = s[Math.Min(s.Length - 1, (int)(s.Length * 0.999))];
            return new double[] { 1000.0 / mean, 1000.0 / p99, 1000.0 / p999, arr.Length, mx, Math.Sqrt(var / arr.Length) };
        }

        // Tirones detectados desde la última llamada (y se vacía la lista)
        public static double[][] TakeSpikes(int pid)
        {
            lock (_data)
            {
                PidData d;
                if (!_data.TryGetValue(pid, out d) || d.Spikes.Count == 0) return new double[0][];
                double[][] r = d.Spikes.ToArray();
                d.Spikes.Clear();
                return r;
            }
        }

        public static void EndRecording(int pid)
        {
            lock (_data)
            {
                PidData d;
                if (_data.TryGetValue(pid, out d)) { d.Recording = false; }
            }
        }

        public static void Forget(int pid)
        {
            lock (_data) { _data.Remove(pid); }
        }
    }

    // ====================================================================== Frecuencia de sondeo del mouse
    // Cuenta los informes que envía el mouse (Raw Input) mientras se mueve. Una ventana invisible
    // de mensajes recibe WM_INPUT en su propio hilo; no afecta al resto de la app.
    public static class MouseRate
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct WNDCLASSEX
        {
            public uint cbSize; public uint style; public IntPtr lpfnWndProc; public int cbClsExtra; public int cbWndExtra;
            public IntPtr hInstance; public IntPtr hIcon; public IntPtr hCursor; public IntPtr hbrBackground;
            public string lpszMenuName; public string lpszClassName; public IntPtr hIconSm;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct RAWINPUTDEVICE { public ushort usUsagePage; public ushort usUsage; public uint dwFlags; public IntPtr hwndTarget; }
        [StructLayout(LayoutKind.Sequential)]
        struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
        delegate IntPtr WndProcDelegate(IntPtr h, uint m, IntPtr w, IntPtr l);

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern ushort RegisterClassExW(ref WNDCLASSEX wc);
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateWindowExW(uint ex, string cls, string name, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
        [DllImport("user32.dll")] static extern IntPtr DefWindowProcW(IntPtr h, uint m, IntPtr w, IntPtr l);
        [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] d, uint n, uint size);
        [DllImport("user32.dll")] static extern int GetMessageW(out MSG m, IntPtr h, uint min, uint max);
        [DllImport("user32.dll")] static extern bool TranslateMessage(ref MSG m);
        [DllImport("user32.dll")] static extern IntPtr DispatchMessageW(ref MSG m);
        [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] static extern bool DestroyWindow(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetRawInputData(IntPtr hRaw, uint cmd, IntPtr data, ref uint size, uint headerSize);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandleW(string name);

        static Thread _t;
        static IntPtr _hwnd = IntPtr.Zero;
        static WndProcDelegate _proc;
        static readonly object _lk = new object();
        static List<long> _ts = new List<long>();
        static List<long> _dev = new List<long>();
        static IntPtr _buf = IntPtr.Zero;
        public static string LastError = "";

        public static bool Running { get { return _t != null && _t.IsAlive; } }

        public static bool Start()
        {
            if (Running) return true;
            lock (_lk) { _ts.Clear(); _dev.Clear(); }
            LastError = "";
            ManualResetEvent ready = new ManualResetEvent(false);
            bool ok = false;
            _t = new Thread(delegate ()
            {
                try
                {
                    _proc = new WndProcDelegate(WndProc);
                    _buf = Marshal.AllocHGlobal(256);
                    WNDCLASSEX wc = new WNDCLASSEX();
                    wc.cbSize = (uint)Marshal.SizeOf(typeof(WNDCLASSEX));
                    wc.lpfnWndProc = Marshal.GetFunctionPointerForDelegate(_proc);
                    wc.hInstance = GetModuleHandleW(null);
                    wc.lpszClassName = "MancoLabMouseRate";
                    RegisterClassExW(ref wc);
                    _hwnd = CreateWindowExW(0, "MancoLabMouseRate", "", 0, 0, 0, 0, 0, new IntPtr(-3), IntPtr.Zero, wc.hInstance, IntPtr.Zero);
                    if (_hwnd == IntPtr.Zero) { LastError = "No se pudo crear la ventana (" + Marshal.GetLastWin32Error() + ")"; ready.Set(); return; }
                    RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
                    d[0].usUsagePage = 1; d[0].usUsage = 2; d[0].dwFlags = 0x100; d[0].hwndTarget = _hwnd;   // mouse, RIDEV_INPUTSINK
                    if (!RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)))) { LastError = "Raw Input no disponible (" + Marshal.GetLastWin32Error() + ")"; DestroyWindow(_hwnd); _hwnd = IntPtr.Zero; ready.Set(); return; }
                    ok = true;
                    ready.Set();
                    MSG m;
                    while (GetMessageW(out m, IntPtr.Zero, 0, 0) > 0) { TranslateMessage(ref m); DispatchMessageW(ref m); }
                }
                catch (Exception ex) { LastError = ex.Message; ready.Set(); }
                finally
                {
                    try
                    {
                        RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
                        d[0].usUsagePage = 1; d[0].usUsage = 2; d[0].dwFlags = 0x1; d[0].hwndTarget = IntPtr.Zero;  // RIDEV_REMOVE
                        RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
                    }
                    catch { }
                    if (_hwnd != IntPtr.Zero) { DestroyWindow(_hwnd); _hwnd = IntPtr.Zero; }
                    if (_buf != IntPtr.Zero) { Marshal.FreeHGlobal(_buf); _buf = IntPtr.Zero; }
                }
            });
            _t.IsBackground = true;
            _t.SetApartmentState(ApartmentState.STA);
            _t.Start();
            ready.WaitOne(3000);
            return ok;
        }

        static IntPtr WndProc(IntPtr h, uint m, IntPtr w, IntPtr l)
        {
            if (m == 0x00FF && _buf != IntPtr.Zero)
            {
                long ts = Stopwatch.GetTimestamp();
                uint size = 256;
                int hdr = IntPtr.Size == 8 ? 24 : 16;
                uint got = GetRawInputData(l, 0x10000003, _buf, ref size, (uint)hdr);   // RID_INPUT
                if (got != uint.MaxValue && got > 0 && Marshal.ReadInt32(_buf, 0) == 0)  // RIM_TYPEMOUSE
                {
                    int dx = Marshal.ReadInt32(_buf, hdr + 12), dy = Marshal.ReadInt32(_buf, hdr + 16);
                    if (dx != 0 || dy != 0)
                    {
                        long dev = Marshal.ReadIntPtr(_buf, 8).ToInt64();
                        lock (_lk) { if (_ts.Count < 200000) { _ts.Add(ts); _dev.Add(dev); } }
                    }
                }
            }
            return DefWindowProcW(h, m, w, l);
        }

        public static void Stop()
        {
            if (_hwnd != IntPtr.Zero) PostMessageW(_hwnd, 0x0012, IntPtr.Zero, IntPtr.Zero);   // WM_QUIT
            if (_t != null) _t.Join(2000);
            _t = null;
        }

        // { Hz típicos (mediana), Hz máximos sostenidos, informes contados, segundos con movimiento }
        public static double[] GetStats()
        {
            long[] ts; long[] dv;
            lock (_lk) { ts = _ts.ToArray(); dv = _dev.ToArray(); }
            if (ts.Length < 20) return new double[] { 0, 0, ts.Length, 0 };
            Dictionary<long, int> cnt = new Dictionary<long, int>();
            foreach (long d in dv) { int c; cnt.TryGetValue(d, out c); cnt[d] = c + 1; }
            long best = 0; int bc = -1;
            foreach (KeyValuePair<long, int> kv in cnt) if (kv.Value > bc) { bc = kv.Value; best = kv.Key; }
            List<double> iv = new List<double>();
            double freq = Stopwatch.Frequency; long prev = 0; double moving = 0;
            for (int i = 0; i < ts.Length; i++)
            {
                if (dv[i] != best) continue;
                if (prev != 0)
                {
                    double ms = (ts[i] - prev) * 1000.0 / freq;
                    if (ms > 0.05 && ms < 25) { iv.Add(ms); moving += ms; }   // pausas largas = el mouse quieto
                }
                prev = ts[i];
            }
            if (iv.Count < 20) return new double[] { 0, 0, iv.Count, moving / 1000.0 };
            iv.Sort();
            double med = iv[iv.Count / 2];
            double fast = iv[Math.Max(0, (int)(iv.Count * 0.10))];
            return new double[] { 1000.0 / med, 1000.0 / fast, iv.Count, moving / 1000.0 };
        }
    }

    // ====================================================================== Latencia de drivers (DPC / ISR)
    // Igual que LatencyMon: el registro del kernel de Windows (ETW) informa de cada rutina DPC e
    // interrupción con su duración; la dirección de la rutina dice a qué driver pertenece.
    public class DpcDriver
    {
        public string File; public long Count; public double MaxUs; public double TotalUs; public long IsrCount; public double IsrMaxUs;
    }

    public static class Dpc
    {
        const string LoggerName = "NT Kernel Logger";
        static readonly Guid SystemTraceGuid = new Guid("9e814aad-3204-11d2-9a82-006008a86939");
        static Dictionary<long, double[]> _routines = new Dictionary<long, double[]>();   // rutina -> { dpcs, max, total, isrs, isrMax }
        static readonly object _lk = new object();
        static readonly double _freq = Stopwatch.Frequency;
        static EventRecordCallback _cb;
        public static string LastError = "";
        public static long Events;

        [UnmanagedFunctionPointer(CallingConvention.Winapi)]
        delegate void EventRecordCallback(IntPtr rec);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern uint StartTraceW(out ulong handle, string name, IntPtr props);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern uint ControlTraceW(ulong handle, string name, IntPtr props, uint code);
        [DllImport("advapi32.dll")] static extern ulong OpenTraceW(IntPtr logfile);
        [DllImport("advapi32.dll")] static extern uint ProcessTrace(ulong[] handles, uint count, IntPtr start, IntPtr end);
        [DllImport("advapi32.dll")] static extern uint CloseTrace(ulong handle);
        [DllImport("psapi.dll")] static extern bool EnumDeviceDrivers([Out] IntPtr[] bases, int cb, out int needed);
        [DllImport("psapi.dll", CharSet = CharSet.Unicode)] static extern int GetDeviceDriverBaseNameW(IntPtr b, System.Text.StringBuilder name, int size);

        static IntPtr NewProps()
        {
            int size = 120 + (LoggerName.Length + 1) * 2 + 16;
            IntPtr p = Marshal.AllocHGlobal(size);
            Marshal.Copy(new byte[size], 0, p, size);
            Marshal.WriteInt32(p, 0, size);
            byte[] g = SystemTraceGuid.ToByteArray();
            Marshal.Copy(g, 0, new IntPtr(p.ToInt64() + 24), 16);   // Wnode.Guid
            Marshal.WriteInt32(p, 40, 1);         // reloj QPC
            Marshal.WriteInt32(p, 44, 0x20000);
            Marshal.WriteInt32(p, 48, 64);
            Marshal.WriteInt32(p, 52, 8);
            Marshal.WriteInt32(p, 56, 64);
            Marshal.WriteInt32(p, 64, 0x100);     // tiempo real
            Marshal.WriteInt32(p, 68, 1);
            Marshal.WriteInt32(p, 72, 0x20 | 0x40);   // EVENT_TRACE_FLAG_DPC | EVENT_TRACE_FLAG_INTERRUPT
            Marshal.WriteInt32(p, 116, 120);
            return p;
        }

        static void OnEvent(IntPtr rec)
        {
            try
            {
                int d1 = Marshal.ReadInt32(rec, 24);
                if (d1 != unchecked((int)0xce1dbfb4)) return;            // PerfInfo
                int op = Marshal.ReadByte(rec, 45);
                bool dpc = (op == 66 || op == 68 || op == 69);
                bool isr = (op == 67 || op == 50);
                if (!dpc && !isr) return;
                IntPtr ud = Marshal.ReadIntPtr(rec, 96);
                int len = (ushort)Marshal.ReadInt16(rec, 86);
                if (ud == IntPtr.Zero || len < 16) return;
                long ts = Marshal.ReadInt64(rec, 16);
                long init = Marshal.ReadInt64(ud, 0);
                long routine = Marshal.ReadInt64(ud, 8);
                double us = (ts - init) * 1e6 / _freq;
                if (us < 0 || us > 1e6) return;
                lock (_lk)
                {
                    double[] s;
                    if (!_routines.TryGetValue(routine, out s)) { s = new double[5]; _routines[routine] = s; }
                    if (dpc) { s[0]++; if (us > s[1]) s[1] = us; s[2] += us; }
                    else { s[3]++; if (us > s[4]) s[4] = us; }
                    Events++;
                }
            }
            catch { }
        }

        // Mide durante unos segundos y devuelve las estadísticas por driver (null si falla: mira LastError)
        public static List<DpcDriver> Measure(int seconds)
        {
            LastError = ""; Events = 0;
            lock (_lk) { _routines.Clear(); }
            Native.EnablePrivilege("SeSystemProfilePrivilege");
            Native.EnablePrivilege("SeDebugPrivilege");
            ulong session;
            IntPtr props = NewProps();
            IntPtr logfile = IntPtr.Zero, lname = IntPtr.Zero;
            ulong trace = ulong.MaxValue;
            try
            {
                uint r = StartTraceW(out session, LoggerName, props);
                if (r == 183) { LastError = "Otra herramienta (LatencyMon, xperf, Process Monitor…) está usando el registro del kernel. Ciérrala y vuelve a intentarlo."; return null; }
                if (r != 0) { LastError = r == 5 ? "Se necesitan permisos de administrador." : "No se pudo iniciar la medición (error " + r + ")."; return null; }
                logfile = Marshal.AllocHGlobal(448);
                Marshal.Copy(new byte[448], 0, logfile, 448);
                lname = Marshal.StringToHGlobalUni(LoggerName);
                Marshal.WriteIntPtr(logfile, 8, lname);
                Marshal.WriteInt32(logfile, 28, 0x100 | 0x10000000);
                _cb = new EventRecordCallback(OnEvent);
                Marshal.WriteIntPtr(logfile, 424, Marshal.GetFunctionPointerForDelegate(_cb));
                trace = OpenTraceW(logfile);
                if (trace == ulong.MaxValue) { LastError = "No se pudo leer el registro del kernel."; return null; }
                ulong th = trace;
                Thread t = new Thread(delegate () { try { ProcessTrace(new ulong[] { th }, 1, IntPtr.Zero, IntPtr.Zero); } catch { } });
                t.IsBackground = true; t.Start();
                Thread.Sleep(Math.Max(2, Math.Min(60, seconds)) * 1000);
                IntPtr p2 = NewProps();
                try { ControlTraceW(0, LoggerName, p2, 1); } finally { Marshal.FreeHGlobal(p2); }
                t.Join(4000);
            }
            finally
            {
                if (trace != ulong.MaxValue) { try { CloseTrace(trace); } catch { } }
                IntPtr p3 = NewProps();
                try { ControlTraceW(0, LoggerName, p3, 1); } catch { } finally { Marshal.FreeHGlobal(p3); }
                Marshal.FreeHGlobal(props);
                if (logfile != IntPtr.Zero) Marshal.FreeHGlobal(logfile);
                if (lname != IntPtr.Zero) Marshal.FreeHGlobal(lname);
            }
            // dirección de cada rutina -> driver que la contiene
            List<KeyValuePair<long, string>> mods = new List<KeyValuePair<long, string>>();
            try
            {
                int needed;
                EnumDeviceDrivers(null, 0, out needed);
                IntPtr[] bases = new IntPtr[Math.Max(1, needed / IntPtr.Size)];
                if (EnumDeviceDrivers(bases, bases.Length * IntPtr.Size, out needed))
                {
                    foreach (IntPtr b in bases)
                    {
                        if (b == IntPtr.Zero) continue;
                        System.Text.StringBuilder sb = new System.Text.StringBuilder(260);
                        if (GetDeviceDriverBaseNameW(b, sb, 260) > 0) mods.Add(new KeyValuePair<long, string>(b.ToInt64(), sb.ToString()));
                    }
                }
            }
            catch { }
            mods.Sort(delegate (KeyValuePair<long, string> a, KeyValuePair<long, string> b) { return ((ulong)a.Key).CompareTo((ulong)b.Key); });
            Dictionary<string, DpcDriver> by = new Dictionary<string, DpcDriver>(StringComparer.OrdinalIgnoreCase);
            lock (_lk)
            {
                foreach (KeyValuePair<long, double[]> kv in _routines)
                {
                    string name = "desconocido";
                    if (mods.Count > 0 && kv.Key != 0)
                    {
                        int lo = 0, hi = mods.Count - 1, found = -1;
                        while (lo <= hi) { int mid = (lo + hi) / 2; if ((ulong)mods[mid].Key <= (ulong)kv.Key) { found = mid; lo = mid + 1; } else hi = mid - 1; }
                        if (found >= 0) name = mods[found].Value;
                    }
                    DpcDriver d;
                    if (!by.TryGetValue(name, out d)) { d = new DpcDriver(); d.File = name; by[name] = d; }
                    d.Count += (long)kv.Value[0]; if (kv.Value[1] > d.MaxUs) d.MaxUs = kv.Value[1]; d.TotalUs += kv.Value[2];
                    d.IsrCount += (long)kv.Value[3]; if (kv.Value[4] > d.IsrMaxUs) d.IsrMaxUs = kv.Value[4];
                }
            }
            List<DpcDriver> list = new List<DpcDriver>(by.Values);
            list.Sort(delegate (DpcDriver a, DpcDriver b) { return Math.Max(b.MaxUs, b.IsrMaxUs).CompareTo(Math.Max(a.MaxUs, a.IsrMaxUs)); });
            if (Events == 0 && LastError == "") LastError = "Windows no entregó eventos del kernel durante la medición.";
            return list;
        }
    }

    // ====================================================================== Wi-Fi (API nativa de WLAN, independiente del idioma)
    public class WifiInfo
    {
        public string Ssid; public int Signal; public int Channel; public string Band; public string Phy; public long RxKbps; public long TxKbps; public string Interface;
    }

    public static class Wifi
    {
        [DllImport("wlanapi.dll")] static extern int WlanOpenHandle(uint ver, IntPtr res, out uint negotiated, out IntPtr handle);
        [DllImport("wlanapi.dll")] static extern int WlanCloseHandle(IntPtr handle, IntPtr res);
        [DllImport("wlanapi.dll")] static extern int WlanEnumInterfaces(IntPtr handle, IntPtr res, out IntPtr list);
        [DllImport("wlanapi.dll")] static extern int WlanQueryInterface(IntPtr handle, ref Guid iface, int opcode, IntPtr res, out int size, out IntPtr data, IntPtr type);
        [DllImport("wlanapi.dll")] static extern void WlanFreeMemory(IntPtr p);

        static readonly string[] PhyNames = { "?", "FHSS", "DSSS", "IR", "802.11a", "802.11b", "802.11g", "802.11n", "802.11ac", "802.11ad", "802.11ax", "802.11be" };

        // null si no hay Wi-Fi o no está conectado
        public static List<WifiInfo> Query()
        {
            List<WifiInfo> res = new List<WifiInfo>();
            IntPtr h; uint ver;
            try { if (WlanOpenHandle(2, IntPtr.Zero, out ver, out h) != 0) return res; }
            catch { return res; }   // equipos sin el servicio WLAN
            try
            {
                IntPtr list;
                if (WlanEnumInterfaces(h, IntPtr.Zero, out list) != 0) return res;
                try
                {
                    int n = Marshal.ReadInt32(list, 0);
                    for (int i = 0; i < n; i++)
                    {
                        IntPtr item = new IntPtr(list.ToInt64() + 8 + i * 532);   // WLAN_INTERFACE_INFO = GUID(16) + 256 WCHAR + estado(4)
                        byte[] gb = new byte[16]; Marshal.Copy(item, gb, 0, 16); Guid g = new Guid(gb);
                        string desc = Marshal.PtrToStringUni(new IntPtr(item.ToInt64() + 16));
                        int state = Marshal.ReadInt32(item, 16 + 512);
                        if (state != 1) continue;   // 1 = conectado
                        int size; IntPtr data;
                        if (WlanQueryInterface(h, ref g, 7, IntPtr.Zero, out size, out data, IntPtr.Zero) != 0) continue;   // current_connection
                        WifiInfo w = new WifiInfo(); w.Interface = desc;
                        try
                        {
                            // WLAN_CONNECTION_ATTRIBUTES: isState(4) mode(4) profile(512) assoc...
                            IntPtr assoc = new IntPtr(data.ToInt64() + 520);
                            int ssidLen = Marshal.ReadInt32(assoc, 0);
                            byte[] ssid = new byte[Math.Max(0, Math.Min(32, ssidLen))]; Marshal.Copy(new IntPtr(assoc.ToInt64() + 4), ssid, 0, ssid.Length);
                            w.Ssid = System.Text.Encoding.UTF8.GetString(ssid);
                            // DOT11_SSID(36) bssType(4) bssid(6)+pad(2) phyType(4) phyIndex(4) signal(4) rx(4) tx(4)
                            int phy = Marshal.ReadInt32(assoc, 48);
                            w.Phy = phy >= 0 && phy < PhyNames.Length ? PhyNames[phy] : "?";
                            w.Signal = Marshal.ReadInt32(assoc, 56);
                            w.RxKbps = (uint)Marshal.ReadInt32(assoc, 60);
                            w.TxKbps = (uint)Marshal.ReadInt32(assoc, 64);
                        }
                        finally { WlanFreeMemory(data); }
                        if (WlanQueryInterface(h, ref g, 8, IntPtr.Zero, out size, out data, IntPtr.Zero) == 0)   // channel_number
                        {
                            try { w.Channel = Marshal.ReadInt32(data, 0); } finally { WlanFreeMemory(data); }
                        }
                        w.Band = w.Channel <= 0 ? "?" : (w.Channel <= 14 ? "2,4 GHz" : "5 GHz");
                        res.Add(w);
                    }
                }
                finally { WlanFreeMemory(list); }
            }
            finally { WlanCloseHandle(h, IntPtr.Zero); }
            return res;
        }
    }

    // ====================================================================== carga de la línea (para medir bufferbloat)
    // Descarga o sube datos en varios hilos mientras se mide el ping. Cuenta los bytes reales
    // para saber si de verdad se cargó la línea (si no, la prueba no es válida).
    public static class LoadGen
    {
        static volatile bool _run;
        static long _bytes;
        static List<Thread> _threads = new List<Thread>();
        public static string LastError = "";

        public static void Start(string url, int streams, bool upload)
        {
            Stop();
            _run = true; Interlocked.Exchange(ref _bytes, 0); LastError = "";
            System.Net.ServicePointManager.SecurityProtocol = System.Net.SecurityProtocolType.Tls12;
            System.Net.ServicePointManager.DefaultConnectionLimit = Math.Max(System.Net.ServicePointManager.DefaultConnectionLimit, 16);
            for (int i = 0; i < streams; i++)
            {
                Thread t = new Thread(delegate ()
                {
                    byte[] buf = new byte[65536];
                    while (_run)
                    {
                        try
                        {
                            System.Net.HttpWebRequest req = (System.Net.HttpWebRequest)System.Net.WebRequest.Create(url);
                            req.UserAgent = "MancoLab"; req.Timeout = 15000; req.ReadWriteTimeout = 15000;
                            if (upload)
                            {
                                req.Method = "POST"; req.ContentType = "application/octet-stream";
                                req.SendChunked = true; req.AllowWriteStreamBuffering = false;
                                using (System.IO.Stream s = req.GetRequestStream())
                                {
                                    for (int k = 0; k < 400 && _run; k++) { s.Write(buf, 0, buf.Length); Interlocked.Add(ref _bytes, buf.Length); }
                                }
                                try { req.GetResponse().Close(); } catch { }
                            }
                            else
                            {
                                using (System.Net.WebResponse resp = req.GetResponse())
                                using (System.IO.Stream s = resp.GetResponseStream())
                                {
                                    int n;
                                    while (_run && (n = s.Read(buf, 0, buf.Length)) > 0) Interlocked.Add(ref _bytes, n);
                                }
                            }
                        }
                        catch (Exception ex) { LastError = ex.Message; if (_run) Thread.Sleep(300); }
                    }
                });
                t.IsBackground = true; t.Start(); _threads.Add(t);
            }
        }

        public static long Bytes { get { return Interlocked.Read(ref _bytes); } }

        public static void Stop()
        {
            _run = false;
            foreach (Thread t in _threads) { try { t.Join(1500); } catch { } }
            _threads.Clear();
        }
    }

    // ====================================================================== gráficos (2.10)
    // Calcular los puntos de las curvas en PowerShell (un objeto por punto) tardaba 10-25 ms por gráfico
    // cada segundo. Aquí se arma el texto «x,y x,y …» y WPF lo convierte de una vez (PointCollection.Parse).
    public static class Chart
    {
        static readonly System.Globalization.CultureInfo Inv = System.Globalization.CultureInfo.InvariantCulture;

        // misma fórmula que antes: 60 posiciones a lo ancho, el último valor pegado a la derecha
        public static string Spark(double[] hist, double w, double h, double max, bool area)
        {
            if (hist == null || hist.Length == 0 || max <= 0) return "";
            int cnt = hist.Length;
            double step = w / 59.0;
            System.Text.StringBuilder sb = new System.Text.StringBuilder(cnt * 16 + 32);
            double firstX = 0, lastX = 0;
            for (int i = 0; i < cnt; i++)
            {
                double v = Math.Min(max, Math.Max(0, hist[i]));
                double x = w - (cnt - 1 - i) * step;
                double y = h - (v / max) * (h - 4) - 2;
                if (i == 0) firstX = x;
                lastX = x;
                if (sb.Length > 0) sb.Append(' ');
                sb.Append(x.ToString("0.##", Inv)).Append(',').Append(y.ToString("0.##", Inv));
            }
            if (area && cnt > 1)
            {
                sb.Append(' ').Append(lastX.ToString("0.##", Inv)).Append(',').Append(h.ToString("0.##", Inv));
                sb.Append(' ').Append(firstX.ToString("0.##", Inv)).Append(',').Append(h.ToString("0.##", Inv));
            }
            return sb.ToString();
        }

        public static double Average(double[] v)
        {
            if (v == null || v.Length == 0) return 0;
            double s = 0; foreach (double d in v) s += d; return s / v.Length;
        }
    }
}
