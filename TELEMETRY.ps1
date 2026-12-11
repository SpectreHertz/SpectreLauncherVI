param(
    [string]$ProcessName = 'larp',
    [string]$SettingsPath = '',
    [string]$LogPath = '',
    [string]$Position = 'top-center',
    [double]$Scale = 1.0,
    [switch]$Extended
)
$ErrorActionPreference = 'SilentlyContinue'
$log = Join-Path $env:TEMP 'spectre-telemetry.log'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Management

$source = @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Management;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

public class SpectreTelemetry
{
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int count);

    const int WM_HOTKEY = 0x0312;
    const uint VK_F8 = 0x77;
    static readonly bool DebugOn = Environment.GetEnvironmentVariable("SPECTRE_TELEMETRY_DEBUG") == "1";

    public static void Run(string procName, string settingsPath, string logPath, string position, double scale, bool extended)
    {
        bool created;
        using (var mutex = new Mutex(true, "Local\\SpectreTelemetryVI", out created))
        {
            if (!created) return;
            var thread = new Thread(() =>
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new Overlay(procName, settingsPath, logPath, position, scale, extended));
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.IsBackground = true;
            thread.Start();
            thread.Join();
        }
    }

    class Overlay : Form
    {
        readonly string procName;
        readonly string settingsPath;
        readonly string logPath;
        double scale;
        readonly System.Windows.Forms.Timer timer;
        Font font;
        readonly string layoutPath;
        string lastPos;
        double lastScale;
        bool extended;
        long lastHotkeyTicks;
        string extendedText = "";
        string text = "FPS --  |  GPU --  |  CPU --  |  VRAM --  |  RAM --";
        int miss;
        int seen;
        int hotkey;

        public Overlay(string procName, string settingsPath, string logPath, string position, double scale, bool extended)
        {
            this.procName = procName;
            this.settingsPath = settingsPath;
            this.logPath = logPath;
            this.extended = extended;
            this.layoutPath = Path.Combine(Path.GetTempPath(), "spectre-telemetry-overlay.txt");
            this.lastPos = (position ?? "top-center").ToLowerInvariant();
            this.lastScale = scale <= 0 ? 1.0 : scale;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Color.Black;
            TransparencyKey = Color.Black;
            DoubleBuffered = true;
            ApplyLayout(this.lastPos, this.lastScale);
            timer = new System.Windows.Forms.Timer();
            timer.Interval = 1000;
            timer.Tick += (s, e) => { ReloadLayout(); UpdateText(); Invalidate(); };
            timer.Start();
        }

        void ApplyLayout(string pos, double sc)
        {
            if (sc <= 0) sc = 1.0;
            scale = sc;
            Width = (int)((extended ? 900 : 1200) * scale);
            Height = (int)((extended ? 96 : 42) * scale);
            if (font != null) { try { font.Dispose(); } catch { } }
            font = new Font("Segoe UI", (float)((extended ? 10.5f : 12f) * scale), FontStyle.Bold, GraphicsUnit.Point);
            var screen = Screen.PrimaryScreen;
            string p = (pos ?? "top-center").ToLowerInvariant();
            int margin = 26;
            if (p.Contains("left")) { Left = screen.Bounds.Left + margin; }
            else if (p.Contains("right")) { Left = screen.Bounds.Right - Width - margin; }
            else { Left = screen.Bounds.Left + (screen.Bounds.Width - Width) / 2; }
            if (p.Contains("bottom")) { Top = screen.Bounds.Bottom - Height - margin; }
            else { Top = screen.Bounds.Top + margin; }
            Invalidate();
        }

        void ReloadLayout()
        {
            try
            {
                if (!File.Exists(layoutPath)) return;
                string pos = lastPos;
                double sc = lastScale;
                foreach (var line in File.ReadAllLines(layoutPath))
                {
                    var t = line.Trim();
                    if (t.StartsWith("position=", StringComparison.OrdinalIgnoreCase)) pos = t.Substring(9).Trim();
                    else if (t.StartsWith("scale=", StringComparison.OrdinalIgnoreCase))
                    {
                        double v;
                        if (double.TryParse(t.Substring(6).Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out v)) sc = v;
                    }
                }
                if (string.IsNullOrEmpty(pos)) pos = lastPos;
                if (!string.Equals(pos, lastPos, StringComparison.OrdinalIgnoreCase) || Math.Abs(sc - lastScale) > 0.001)
                {
                    lastPos = pos;
                    lastScale = sc;
                    ApplyLayout(pos, sc);
                }
            }
            catch { }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= 0x20 | 0x80000 | 0x80; // transparent, layered, toolwindow
                return cp;
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try { hotkey = RegisterHotKey(Handle, 1, 0x4000, VK_F8) ? 1 : 0; } catch { hotkey = 0; }
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            try { if (hotkey == 1) UnregisterHotKey(Handle, 1); } catch { }
            try { timer.Stop(); timer.Dispose(); } catch { }
            try { font.Dispose(); } catch { }
            base.OnFormClosed(e);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == 1)
            {
                long now = DateTime.UtcNow.Ticks;
                if (lastHotkeyTicks != 0 && now - lastHotkeyTicks < TimeSpan.TicksPerMillisecond * 600)
                {
                    lastHotkeyTicks = 0;
                    extended = !extended;
                    ApplyLayout(lastPos, lastScale);
                    Visible = true;
                    UpdateText();
                    Invalidate();
                }
                else
                {
                    lastHotkeyTicks = now;
                    Visible = !Visible;
                    if (Visible) { UpdateText(); Invalidate(); }
                }
                return;
            }
            base.WndProc(ref m);
        }

        void UpdateText()
        {
            var game = FindGame();
            if (game == null)
            {
                int limit = seen == 0 ? 120 : 5;
                if (++miss > limit) { Close(); return; }
                return;
            }
            miss = 0;
            seen++;
            int pid = 0;
            try { pid = game.Id; } catch { }
            string title = TitleOf(game);
            double fps = 0, ms = 0;
            try
            {
                var mf = Regex.Match(title ?? "", @"(\d+(?:\.\d+)?)\s*fps", RegexOptions.IgnoreCase);
                if (mf.Success) double.TryParse(mf.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out fps);
                var mm = Regex.Match(title ?? "", @"([\d.]+)\s*ms/frame", RegexOptions.IgnoreCase);
                if (mm.Success) double.TryParse(mm.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out ms);
            }
            catch { }
            double cpuVal = CpuUsage();
            double gpu = GpuUsage(pid);
            double vram = VramUsed(pid);
            double ram = 0;
            try { ram = game.WorkingSet64 / 1073741824.0; } catch { }
            try { game.Dispose(); } catch { }
            string fpsText = fps > 0 ? fps.ToString("0", CultureInfo.InvariantCulture) : "--";
            string msText = ms > 0 ? " (" + ms.ToString("0.0", CultureInfo.InvariantCulture) + "ms)" : "";
            string fgText = FgStatus();
            text = string.Format(CultureInfo.InvariantCulture,
                "FPS {0}{1}   |   GPU {2}%   |   CPU {3}%   |   VRAM {4:0.0}G   |   RAM {5:0.0}G   |   FG {6}",
                fpsText, msText, gpu.ToString("0", CultureInfo.InvariantCulture), cpuVal.ToString("0", CultureInfo.InvariantCulture), vram, ram, fgText);
            if (extended)
            {
                try
                {
                    var ti = SpectreTemps.Read(pid, gpu, cpuVal, vram, ram, fps, ms, fgText);
                    extendedText = ti.ToText();
                }
                catch { extendedText = text; }
            }
            if (DebugOn) { try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "spectre-telemetry-text.log"), DateTime.Now.ToString("HH:mm:ss") + " " + (extended ? extendedText.Replace(Environment.NewLine, " || ") : text) + Environment.NewLine); } catch { } }
        }

        string FgStatus()
        {
            string fg = "";
            try
            {
                if (!string.IsNullOrEmpty(settingsPath) && File.Exists(settingsPath))
                {
                    foreach (var line in File.ReadAllLines(settingsPath))
                    {
                        var m = Regex.Match(line, @"^\s*frame_generation\s*=\s*(\S+)", RegexOptions.IgnoreCase);
                        if (m.Success) { fg = m.Groups[1].Value.Trim().ToLowerInvariant(); break; }
                    }
                }
            }
            catch { }
            string gen = "";
            try
            {
                if (!string.IsNullOrEmpty(logPath) && File.Exists(logPath))
                {
                    string head = ReadPart(logPath, 0, 16384);
                    string tail = "";
                    using (var fs = new FileStream(logPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                    {
                        long start = Math.Max(0, fs.Length - 65536);
                        fs.Seek(start, SeekOrigin.Begin);
                        var buf = new byte[fs.Length - start];
                        int read = fs.Read(buf, 0, buf.Length);
                        tail = Encoding.UTF8.GetString(buf, 0, read);
                    }
                    var mg = Regex.Match(head + "\n" + tail, @"frame generation by (FSR|DLSS) available", RegexOptions.IgnoreCase);
                    if (mg.Success) gen = mg.Groups[1].Value.ToUpperInvariant();
                    if (string.IsNullOrEmpty(fg) && Regex.IsMatch(head + "\n" + tail, @"frame generation off at the start", RegexOptions.IgnoreCase)) fg = "off";
                }
            }
            catch { }
            if (string.IsNullOrEmpty(fg)) return "--";
            if (fg == "off" || fg == "0") return "off";
            if (fg == "default" || fg == "auto") return "auto";
            if (Regex.IsMatch(fg, @"^\d+x$"))
            {
                if (gen == "DLSS") return "DLSS " + fg;
                if (gen == "FSR") return "FSR " + fg;
                return fg;
            }
            return fg;
        }

        static string ReadPart(string path, long offset, int count)
        {
            try
            {
                using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    if (offset >= fs.Length) return "";
                    fs.Seek(offset, SeekOrigin.Begin);
                    int len = (int)Math.Min(count, fs.Length - offset);
                    var buf = new byte[len];
                    int read = fs.Read(buf, 0, len);
                    return Encoding.UTF8.GetString(buf, 0, read);
                }
            }
            catch { return ""; }
        }

        static string TitleOf(Process p)
        {
            try { var t = p.MainWindowTitle; if (!string.IsNullOrEmpty(t)) return t; } catch { }
            try
            {
                if (p.MainWindowHandle != IntPtr.Zero)
                {
                    var sb = new StringBuilder(512);
                    if (GetWindowText(p.MainWindowHandle, sb, sb.Capacity) > 0) return sb.ToString();
                }
            }
            catch { }
            return "";
        }

        Process FindGame()
        {
            Process best = null;
            try
            {
                var ps = Process.GetProcessesByName(procName);
                foreach (var p in ps)
                {
                    if (best == null) { best = p; continue; }
                    bool pWin = false, bestWin = false;
                    try { pWin = p.MainWindowHandle != IntPtr.Zero; } catch { }
                    try { bestWin = best.MainWindowHandle != IntPtr.Zero; } catch { }
                    if (pWin && !bestWin) { try { best.Dispose(); } catch { } best = p; }
                    else { try { p.Dispose(); } catch { } }
                }
            }
            catch { }
            return best;
        }

        static double CpuUsage()
        {
            try
            {
                using (var s = new ManagementObjectSearcher("SELECT PercentProcessorTime FROM Win32_PerfFormattedData_PerfOS_Processor WHERE Name='_Total'"))
                using (var r = s.Get())
                {
                    foreach (ManagementObject mo in r)
                    {
                        var v = mo["PercentProcessorTime"];
                        if (v != null) return Convert.ToDouble(v, CultureInfo.InvariantCulture);
                    }
                }
            }
            catch { }
            return 0;
        }

        static double GpuUsage(int pid)
        {
            try
            {
                string prefix = "pid_" + pid.ToString(CultureInfo.InvariantCulture) + "_";
                double bestPid = -1, bestAll = -1;
                using (var s = new ManagementObjectSearcher("SELECT Name, UtilizationPercentage FROM Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine"))
                using (var r = s.Get())
                {
                    foreach (ManagementObject mo in r)
                    {
                        string n = Convert.ToString(mo["Name"], CultureInfo.InvariantCulture);
                        if (n == null || n.IndexOf("engtype_3D", StringComparison.OrdinalIgnoreCase) < 0) continue;
                        double v = Convert.ToDouble(mo["UtilizationPercentage"], CultureInfo.InvariantCulture);
                        if (v > bestAll) bestAll = v;
                        if (n.StartsWith(prefix, StringComparison.OrdinalIgnoreCase) && v > bestPid) bestPid = v;
                    }
                }
                double g = bestPid >= 0 ? bestPid : bestAll;
                if (g < 0) g = 0;
                if (g > 100) g = 100;
                return g;
            }
            catch { return 0; }
        }

        static double VramUsed(int pid)
        {
            try
            {
                string prefix = "pid_" + pid.ToString(CultureInfo.InvariantCulture) + "_";
                double sum = 0;
                using (var s = new ManagementObjectSearcher("SELECT Name, DedicatedUsage FROM Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory"))
                using (var r = s.Get())
                {
                    foreach (ManagementObject mo in r)
                    {
                        string n = Convert.ToString(mo["Name"], CultureInfo.InvariantCulture);
                        if (n == null || !n.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) continue;
                        sum += Convert.ToDouble(mo["DedicatedUsage"], CultureInfo.InvariantCulture);
                    }
                }
                if (sum > 0) return sum / 1073741824.0;
            }
            catch { }
            try
            {
                double sum = 0;
                using (var s = new ManagementObjectSearcher("SELECT DedicatedUsage FROM Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory"))
                using (var r = s.Get())
                {
                    foreach (ManagementObject mo in r) sum += Convert.ToDouble(mo["DedicatedUsage"], CultureInfo.InvariantCulture);
                }
                return sum / 1073741824.0;
            }
            catch { return 0; }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            e.Graphics.TextRenderingHint = TextRenderingHint.AntiAlias;
            if (extended)
            {
                var sf = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Near, FormatFlags = StringFormatFlags.NoWrap };
                using (var shadow = new SolidBrush(Color.FromArgb(235, 0, 0, 0)))
                using (var white = new SolidBrush(Color.White))
                {
                    var r = new Rectangle(8, 6, Math.Max(10, Width - 16), Math.Max(10, Height - 12));
                    var rs = new Rectangle(r.X + 2, r.Y + 2, r.Width, r.Height);
                    e.Graphics.DrawString(extendedText ?? text, font, shadow, rs, sf);
                    e.Graphics.DrawString(extendedText ?? text, font, white, r, sf);
                }
                sf.Dispose();
                return;
            }
            var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
            using (var shadow = new SolidBrush(Color.FromArgb(235, 0, 0, 0)))
            using (var white = new SolidBrush(Color.White))
            {
                var r = ClientRectangle;
                var rs = new Rectangle(r.X + 2, r.Y + 2, r.Width, r.Height);
                e.Graphics.DrawString(text, font, shadow, rs, sfCenter);
                e.Graphics.DrawString(text, font, white, r, sfCenter);
            }
            sfCenter.Dispose();
        }
    }
}

public class TempInfo
{
    public double Fps = -1, Ms = -1, GpuLoad = -1, CpuLoad = -1;
    public double GpuTemp = -1, GpuHotspot = -1, GpuMemTemp = -1, CpuTemp = -1;
    public double GpuClock = -1, MemClock = -1, GpuPower = -1;
    public double VramUsed = -1, VramTotal = -1, RamUsed = -1, RamTotal = -1;
    public string GpuName = "", CpuName = "", Driver = "", Fg = "";

    public void CopyHardware(TempInfo o)
    {
        GpuLoad = o.GpuLoad; GpuTemp = o.GpuTemp; GpuHotspot = o.GpuHotspot; GpuMemTemp = o.GpuMemTemp;
        CpuTemp = o.CpuTemp; GpuClock = o.GpuClock; MemClock = o.MemClock; GpuPower = o.GpuPower;
        VramUsed = o.VramUsed; VramTotal = o.VramTotal; RamUsed = o.RamUsed; RamTotal = o.RamTotal;
        GpuName = o.GpuName; CpuName = o.CpuName; Driver = o.Driver;
    }

    static string N(double v, string fmt) { return v >= 0 ? v.ToString(fmt, CultureInfo.InvariantCulture) : "--"; }
    static string T(double v) { return v >= 0 ? v.ToString("0", CultureInfo.InvariantCulture) + "\u00B0C" : "--"; }

    public string ToText()
    {
        string fps = Fps > 0 ? Fps.ToString("0", CultureInfo.InvariantCulture) : "--";
        string ms = Ms > 0 ? " (" + Ms.ToString("0.0", CultureInfo.InvariantCulture) + "ms)" : "";
        string gpu = N(GpuLoad, "0");
        string cpu = N(CpuLoad, "0");
        string detail = "";
        if (GpuHotspot >= 0) detail += " hotspot " + T(GpuHotspot);
        if (GpuMemTemp >= 0) detail += " mem " + T(GpuMemTemp);
        string line1 = "FPS " + fps + ms + "   |   GPU " + gpu + "% " + T(GpuTemp) + detail + "   |   CPU " + cpu + "% " + T(CpuTemp);
        string vram = N(VramUsed, "0.0") + "G";
        if (VramTotal > 0) vram = N(VramUsed, "0.0") + "/" + N(VramTotal, "0.0") + "G";
        string ram = N(RamUsed, "0.0") + "G";
        if (RamTotal > 0) ram = N(RamUsed, "0.0") + "/" + N(RamTotal, "0.0") + "G";
        string line2 = "VRAM " + vram + "   |   RAM " + ram + "   |   FG " + (string.IsNullOrEmpty(Fg) ? "--" : Fg)
            + "   |   GPU " + N(GpuClock, "0") + " MHz   |   MEM " + N(MemClock, "0") + " MHz   |   " + N(GpuPower, "0") + " W";
        string line3 = (string.IsNullOrEmpty(GpuName) ? "GPU" : GpuName) + "   |   " + (string.IsNullOrEmpty(CpuName) ? "CPU" : CpuName);
        if (!string.IsNullOrEmpty(Driver)) line3 += "   |   driver " + Driver;
        return line1 + Environment.NewLine + line2 + Environment.NewLine + line3;
    }
}

public static class SpectreTemps
{
    static readonly object gate = new object();
    static TempInfo hw;
    static DateTime hwAt = DateTime.MinValue;
    static string vendor = "";
    static IntPtr adlCtx = IntPtr.Zero;
    static bool adlTried, adlOk;

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    public delegate IntPtr AdlAlloc(int size);
    static AdlAlloc adlAlloc = Marshal.AllocHGlobal;

    [DllImport("atiadlxx.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int ADL2_Main_Control_Create(AdlAlloc callback, int connectedAdapters, out IntPtr context);
    [DllImport("atiadlxx.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int ADL2_New_QueryPMLogData_Get(IntPtr context, int adapterIndex, ref ADLPMLogDataOutput data);

    [StructLayout(LayoutKind.Sequential)]
    struct ADLSensor { public int supported; public int value; }

    [StructLayout(LayoutKind.Sequential)]
    struct ADLPMLogDataOutput
    {
        public int size;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 256)]
        public ADLSensor[] sensors;
    }

    public static TempInfo Read(int pid, double gpuLoad, double cpuLoad, double vramGame, double ramGame, double fps, double ms, string fg)
    {
        lock (gate)
        {
            if (hw == null || (DateTime.UtcNow - hwAt).TotalMilliseconds > 1800)
            {
                hw = new TempInfo();
                ReadIdentity(hw);
                if (vendor == "AMD") ReadAmd(hw);
                else if (vendor == "NVIDIA") ReadNvidia(hw);
                if (hw.CpuTemp < 0) hw.CpuTemp = ReadCpuTemp();
                hwAt = DateTime.UtcNow;
            }
            var ti = new TempInfo();
            ti.CopyHardware(hw);
            ti.Fps = fps; ti.Ms = ms; ti.Fg = fg; ti.CpuLoad = cpuLoad;
            if (ti.GpuLoad < 0) ti.GpuLoad = gpuLoad;
            if (ti.VramUsed < 0) ti.VramUsed = vramGame;
            if (ti.RamUsed < 0) ti.RamUsed = ramGame;
            return ti;
        }
    }

    static void ReadIdentity(TempInfo o)
    {
        try
        {
            using (var s = new ManagementObjectSearcher("SELECT Name, DriverVersion FROM Win32_VideoController"))
            using (var r = s.Get())
            {
                foreach (ManagementObject mo in r)
                {
                    string n = Convert.ToString(mo["Name"], CultureInfo.InvariantCulture);
                    if (string.IsNullOrEmpty(n)) continue;
                    if (n.IndexOf("Microsoft", StringComparison.OrdinalIgnoreCase) >= 0) continue;
                    o.GpuName = n.Trim();
                    vendor = "";
                    if (n.IndexOf("NVIDIA", StringComparison.OrdinalIgnoreCase) >= 0 || n.IndexOf("GeForce", StringComparison.OrdinalIgnoreCase) >= 0 || n.IndexOf("RTX", StringComparison.OrdinalIgnoreCase) >= 0) vendor = "NVIDIA";
                    else if (n.IndexOf("AMD", StringComparison.OrdinalIgnoreCase) >= 0 || n.IndexOf("Radeon", StringComparison.OrdinalIgnoreCase) >= 0) vendor = "AMD";
                    else if (n.IndexOf("Intel", StringComparison.OrdinalIgnoreCase) >= 0 || n.IndexOf("Arc", StringComparison.OrdinalIgnoreCase) >= 0) vendor = "Intel";
                    o.Driver = Convert.ToString(mo["DriverVersion"], CultureInfo.InvariantCulture).Trim();
                    break;
                }
            }
        }
        catch { }
        try
        {
            using (var s = new ManagementObjectSearcher("SELECT Name FROM Win32_Processor"))
            using (var r = s.Get())
            {
                foreach (ManagementObject mo in r) { o.CpuName = Convert.ToString(mo["Name"], CultureInfo.InvariantCulture).Trim(); break; }
            }
        }
        catch { }
        try
        {
            using (var s = new ManagementObjectSearcher("SELECT TotalVisibleMemorySize, FreePhysicalMemory FROM Win32_OperatingSystem"))
            using (var r = s.Get())
            {
                foreach (ManagementObject mo in r)
                {
                    double totalKb = Convert.ToDouble(mo["TotalVisibleMemorySize"], CultureInfo.InvariantCulture);
                    double freeKb = Convert.ToDouble(mo["FreePhysicalMemory"], CultureInfo.InvariantCulture);
                    o.RamTotal = totalKb / 1048576.0;
                    o.RamUsed = (totalKb - freeKb) / 1048576.0;
                    break;
                }
            }
        }
        catch { }
    }

    static void ReadAmd(TempInfo o)
    {
        if (!adlTried)
        {
            adlTried = true;
            try { adlOk = ADL2_Main_Control_Create(adlAlloc, 1, out adlCtx) == 0; } catch { adlOk = false; }
        }
        if (!adlOk) return;
        try
        {
            var d = new ADLPMLogDataOutput();
            d.sensors = new ADLSensor[256];
            d.size = Marshal.SizeOf(typeof(ADLPMLogDataOutput));
            if (ADL2_New_QueryPMLogData_Get(adlCtx, 0, ref d) != 0) return;
            o.GpuTemp = Sensor(d, 8);
            o.GpuMemTemp = Sensor(d, 9);
            o.GpuHotspot = Sensor(d, 27);
            o.GpuClock = Sensor(d, 1);
            o.MemClock = Sensor(d, 2);
            o.GpuLoad = Sensor(d, 19);
            o.GpuPower = Sensor(d, 23);
            o.CpuTemp = Sensor(d, 32);
        }
        catch { }
    }

    static double Sensor(ADLPMLogDataOutput d, int id)
    {
        if (id < 0 || id >= d.sensors.Length) return -1;
        return d.sensors[id].supported != 0 ? d.sensors[id].value : -1;
    }

    static void ReadNvidia(TempInfo o)
    {
        string exe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "nvidia-smi.exe");
        if (!File.Exists(exe)) exe = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "NVIDIA Corporation", "NVSMI", "nvidia-smi.exe");
        try
        {
            var psi = new ProcessStartInfo(exe, "--query-gpu=name,temperature.gpu,temperature.memory,power.draw,clocks.sm,clocks.mem,utilization.gpu,memory.used,memory.total,driver_version --format=csv,noheader,nounits");
            psi.CreateNoWindow = true; psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
            using (var p = Process.Start(psi))
            {
                if (p == null) return;
                string line = p.StandardOutput.ReadLine();
                if (!p.WaitForExit(2000)) { try { p.Kill(); } catch { } return; }
                if (string.IsNullOrEmpty(line)) return;
                string[] a = line.Split(',');
                if (a.Length < 10) return;
                o.GpuName = a[0].Trim();
                o.GpuTemp = Num(a[1]);
                o.GpuMemTemp = Num(a[2]);
                o.GpuPower = Num(a[3]);
                o.GpuClock = Num(a[4]);
                o.MemClock = Num(a[5]);
                o.GpuLoad = Num(a[6]);
                o.VramUsed = Num(a[7]) / 1024.0;
                o.VramTotal = Num(a[8]) / 1024.0;
                o.Driver = a[9].Trim();
            }
        }
        catch { }
    }

    static double Num(string s)
    {
        double v;
        return double.TryParse((s ?? "").Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : -1;
    }

    static double ReadCpuTemp()
    {
        try
        {
            double best = -1;
            using (var s = new ManagementObjectSearcher(@"root\WMI", "SELECT CurrentTemperature FROM MSAcpi_ThermalZoneTemperature"))
            using (var r = s.Get())
            {
                foreach (ManagementObject mo in r)
                {
                    double v = Convert.ToDouble(mo["CurrentTemperature"], CultureInfo.InvariantCulture) / 10.0 - 273.15;
                    if (v > 0 && v < 150 && v > best) best = v;
                }
            }
            return best;
        }
        catch { return -1; }
    }
}

'@

try {
    if (-not ('SpectreTelemetry' -as [type])) {
        Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies 'System.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll', 'System.Management.dll'
    }
    [SpectreTelemetry]::Run($ProcessName, $SettingsPath, $LogPath, $Position, $Scale, [bool]$Extended)
} catch {
    try { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 's'), $_.Exception.Message) } catch { }
    exit 1
}
