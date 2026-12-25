param(
    [string]$ProcessName = 'larp',
    [string]$SettingsPath = '',
    [string]$LogPath = '',
    [string]$Position = 'bottom-right',
    [double]$Scale = 1.0,
    [switch]$Extended,
    [string]$SpeedPath = '',
    [int]$TelemetryEnabled = 1,
    [int]$Speedometer = 0,
    [string]$SpeedUnit = 'kmh',
    [string]$Lang = 'it'
)
$ErrorActionPreference = 'SilentlyContinue'
$log = Join-Path $env:TEMP 'spectre-telemetry.log'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Management

$source = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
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
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int count);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    const int WM_HOTKEY = 0x0312;
    const uint VK_F8 = 0x77;
    static readonly bool DebugOn = Environment.GetEnvironmentVariable("SPECTRE_TELEMETRY_DEBUG") == "1";

    public static string BrandDir = "";

    public static void Run(string procName, string settingsPath, string logPath, string position, double scale, bool extended, string speedPath, bool telemetryEnabled, bool speedometer, string speedUnit, string lang)
    {
        bool created;
        using (var mutex = new Mutex(true, "Local\\SpectreTelemetryVI", out created))
        {
            if (!created) return;
            var thread = new Thread(() =>
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new Overlay(procName, settingsPath, logPath, position, scale, extended, speedPath, telemetryEnabled, speedometer, speedUnit, lang));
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
        readonly System.Windows.Forms.Timer hotkeyTimer;
        Font labelFont;
        Font valueFont;
        Font subFont;
        Font extFont;
        readonly string layoutPath;
        readonly string speedPath;
        bool telemetryEnabled;
        bool lastSpeedometerEnabled;
        string lastSpeedUnit;
        string lastLang;
        SpeedoForm speedForm;
        string lastPos;
        double lastScale;
        volatile bool extended;
        volatile bool userVisible = true;
        volatile bool gameForeground;
        volatile bool closeRequested;
        volatile bool dirty;
        readonly object sync = new object();
        int gamePid;
        int uiTick;
        bool dwmRounded;
        long lastHotkeyTicks;
        string extendedText = "";
        string text = "FPS --   |   GPU --%   |   CPU --%   |   VRAM --G   |   RAM --G   |   FG --";
        string fpsVal = "--";
        string fpsSub = "";
        string gpuVal = "--%";
        string cpuVal = "--%";
        string vramVal = "--G";
        string ramVal = "--G";
        string fgVal = "--";
        int miss;
        int seen;
        int hotkey;

        static string NormalizeLang(string value)
        {
            return string.Equals((value ?? "").Trim(), "en", StringComparison.OrdinalIgnoreCase) ? "en" : "it";
        }

        public Overlay(string procName, string settingsPath, string logPath, string position, double scale, bool extended, string speedPath, bool telemetryEnabled, bool speedometer, string speedUnit, string lang)
        {
            this.procName = procName;
            this.settingsPath = settingsPath;
            this.logPath = logPath;
            this.extended = extended;
            this.speedPath = speedPath ?? "";
            this.telemetryEnabled = telemetryEnabled;
            this.lastSpeedometerEnabled = speedometer;
            this.lastSpeedUnit = string.Equals(speedUnit, "mph", StringComparison.OrdinalIgnoreCase) ? "mph" : "kmh";
            this.lastLang = NormalizeLang(lang);
            this.layoutPath = Path.Combine(Path.GetTempPath(), "spectre-telemetry-overlay.txt");
            this.lastPos = (position ?? "bottom-right").ToLowerInvariant();
            this.lastScale = scale <= 0 ? 1.0 : scale;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Color.FromArgb(12, 16, 27);
            DoubleBuffered = true;
            AutoScaleMode = AutoScaleMode.None;
            Opacity = 0.72;
            ApplyLayout(this.lastPos, this.lastScale);
            if (!string.IsNullOrEmpty(this.speedPath))
            {
                speedForm = new SpeedoForm(procName, this.speedPath, speedometer, this.lastSpeedUnit, this.lastScale, this.lastLang, () => gameForeground, () => { try { UpdateVisibility(); } catch { } });
            }
            hotkeyTimer = new System.Windows.Forms.Timer();
            hotkeyTimer.Interval = 260;
            hotkeyTimer.Tick += (s, e) =>
            {
                hotkeyTimer.Stop();
                lastHotkeyTicks = 0;
                userVisible = !userVisible;
                if (gamePid > 0) { try { gameForeground = IsForegroundProcess(gamePid); } catch { } }
                UpdateVisibility();
                if (Visible) Invalidate();
            };
            timer = new System.Windows.Forms.Timer();
            timer.Interval = 100;
            timer.Tick += (s, e) => { UiTick(); };
        }

        protected override bool ShowWithoutActivation
        {
            get { return true; }
        }

        static GraphicsPath RoundedPath(Rectangle bounds, int radius)
        {
            var path = new GraphicsPath();
            int d = radius * 2;
            if (d <= 0 || bounds.Width < d || bounds.Height < d) { path.AddRectangle(bounds); return path; }
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        void DisposeFonts()
        {
            foreach (var f in new[] { labelFont, valueFont, subFont, extFont })
            {
                try { if (f != null) f.Dispose(); } catch { }
            }
            labelFont = null; valueFont = null; subFont = null; extFont = null;
        }

        void UpdateRoundedRegion()
        {
            try
            {
                if (dwmRounded)
                {
                    var old = Region;
                    Region = null;
                    if (old != null) old.Dispose();
                    return;
                }
                int rad = (int)Math.Max(8, (extended ? 12f : 15f) * scale);
                using (var path = RoundedPath(new Rectangle(0, 0, Width, Height), rad))
                {
                    var old = Region;
                    Region = new Region(path);
                    if (old != null) old.Dispose();
                }
            }
            catch { }
        }

        void ApplyLayout(string pos, double sc)
        {
            if (sc <= 0) sc = 1.0;
            if (sc < 0.6) sc = 0.6;
            if (sc > 2.0) sc = 2.0;
            scale = sc;
            DisposeFonts();
            float s = (float)scale;
            Opacity = extended ? 0.80 : 0.72;
            labelFont = new Font("Segoe UI", 7.2f * s, FontStyle.Bold, GraphicsUnit.Point);
            valueFont = new Font("Segoe UI", 9.3f * s, FontStyle.Bold, GraphicsUnit.Point);
            subFont = new Font("Segoe UI", 7f * s, FontStyle.Regular, GraphicsUnit.Point);
            extFont = new Font("Segoe UI", 8.8f * s, FontStyle.Regular, GraphicsUnit.Point);
            Width = (int)Math.Ceiling((extended ? 840 : 384) * scale);
            Height = (int)Math.Ceiling((extended ? 84 : 30) * scale);
            var area = Screen.PrimaryScreen.WorkingArea;
            string p = (pos ?? "bottom-right").ToLowerInvariant();
            int margin = (int)(10 * scale);
            if (p.Contains("left")) { Left = area.Left + margin; }
            else if (p.Contains("right")) { Left = area.Right - Width - margin; }
            else { Left = area.Left + (area.Width - Width) / 2; }
            if (p.Contains("bottom")) { Top = area.Bottom - Height - margin - (int)(12 * scale); }
            else { Top = area.Top + margin; }
            UpdateRoundedRegion();
            Invalidate();
        }

        static bool IsTruthy(string raw)
        {
            string v = (raw ?? "").Trim().ToLowerInvariant();
            return v == "1" || v == "true" || v == "on" || v == "yes";
        }

        void ReloadLayout()
        {
            try
            {
                if (!File.Exists(layoutPath)) return;
                string pos = lastPos;
                double sc = lastScale;
                bool tel = telemetryEnabled;
                bool sp = lastSpeedometerEnabled;
                string spUnit = lastSpeedUnit;
                string spLang = lastLang;
                foreach (var line in File.ReadAllLines(layoutPath))
                {
                    var t = line.Trim();
                    if (t.StartsWith("position=", StringComparison.OrdinalIgnoreCase)) pos = t.Substring(9).Trim();
                    else if (t.StartsWith("scale=", StringComparison.OrdinalIgnoreCase))
                    {
                        double v;
                        if (double.TryParse(t.Substring(6).Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out v)) sc = v;
                    }
                    else if (t.StartsWith("telemetry=", StringComparison.OrdinalIgnoreCase)) tel = IsTruthy(t.Substring(10));
                    else if (t.StartsWith("speedometer=", StringComparison.OrdinalIgnoreCase)) sp = IsTruthy(t.Substring(12));
                    else if (t.StartsWith("speedunit=", StringComparison.OrdinalIgnoreCase)) spUnit = t.Substring(10).Trim();
                    else if (t.StartsWith("lang=", StringComparison.OrdinalIgnoreCase)) spLang = t.Substring(5).Trim();
                }
                if (string.IsNullOrEmpty(pos)) pos = lastPos;
                if (string.IsNullOrEmpty(spUnit)) spUnit = lastSpeedUnit;
                spUnit = string.Equals(spUnit, "mph", StringComparison.OrdinalIgnoreCase) ? "mph" : "kmh";
                spLang = NormalizeLang(spLang);
                bool layoutChanged = !string.Equals(pos, lastPos, StringComparison.OrdinalIgnoreCase) || Math.Abs(sc - lastScale) > 0.001 || sp != lastSpeedometerEnabled;
                bool otherChanged = tel != telemetryEnabled || sp != lastSpeedometerEnabled || !string.Equals(spUnit, lastSpeedUnit, StringComparison.OrdinalIgnoreCase) || !string.Equals(spLang, lastLang, StringComparison.OrdinalIgnoreCase);
                if (otherChanged)
                {
                    telemetryEnabled = tel;
                    lastSpeedUnit = spUnit;
                    lastLang = spLang;
                    UpdateVisibility();
                }
                if (layoutChanged)
                {
                    lastPos = pos;
                    lastScale = sc;
                    lastSpeedometerEnabled = sp;
                    ApplyLayout(pos, sc);
                    if (speedForm != null) speedForm.Configure(lastSpeedometerEnabled, lastSpeedUnit, sc, lastLang);
                }
                else if (otherChanged && speedForm != null)
                {
                    speedForm.Configure(lastSpeedometerEnabled, lastSpeedUnit, lastScale, lastLang);
                }
            }
            catch { }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                // click-through, layered, toolwindow, never activate (does not steal focus from the game)
                cp.ExStyle |= 0x20 | 0x80000 | 0x80 | 0x08000000;
                return cp;
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            try
            {
                int pref = 2; // DWMWCP_ROUND
                dwmRounded = DwmSetWindowAttribute(Handle, 33, ref pref, sizeof(int)) == 0;
            }
            catch { dwmRounded = false; }
            UpdateRoundedRegion();
            try { hotkey = RegisterHotKey(Handle, 1, 0x4000, VK_F8) ? 1 : 0; } catch { hotkey = 0; }
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            if (!telemetryEnabled) { try { Visible = false; } catch { } }
            if (speedForm != null) speedForm.StartMonitoring();
            var sampler = new Thread(SampleLoop);
            sampler.IsBackground = true;
            sampler.Start();
            timer.Start();
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            closeRequested = true;
            try { if (speedForm != null) { speedForm.StopMonitoring(); speedForm.Close(); speedForm.Dispose(); } } catch { }
            try { if (hotkey == 1) UnregisterHotKey(Handle, 1); } catch { }
            try { timer.Stop(); timer.Dispose(); } catch { }
            try { hotkeyTimer.Stop(); hotkeyTimer.Dispose(); } catch { }
            DisposeFonts();
            base.OnFormClosed(e);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == 1)
            {
                long now = DateTime.UtcNow.Ticks;
                if (lastHotkeyTicks != 0 && now - lastHotkeyTicks < TimeSpan.TicksPerMillisecond * 550)
                {
                    lastHotkeyTicks = 0;
                    try { hotkeyTimer.Stop(); } catch { }
                    extended = !extended;
                    userVisible = true;
                    lock (sync) { extendedText = text; }
                    dirty = true;
                    ApplyLayout(lastPos, lastScale);
                    if (gamePid > 0) { try { gameForeground = IsForegroundProcess(gamePid); } catch { } }
                    UpdateVisibility();
                    Invalidate();
                }
                else
                {
                    lastHotkeyTicks = now;
                    try { hotkeyTimer.Stop(); hotkeyTimer.Start(); } catch { }
                }
                return;
            }
            base.WndProc(ref m);
        }

        void UpdateVisibility()
        {
            try
            {
                // While the in-vehicle speedometer is on screen, keep the telemetry bar hidden.
                // Hide both overlays during cutscenes / cinematic camera.
                bool speedShowing = speedForm != null && speedForm.IsShowing;
                bool cutHide = speedForm != null && speedForm.InCutscene;
                bool show = telemetryEnabled && userVisible && gameForeground && !speedShowing && !cutHide;
                if (Visible != show) { Visible = show; }
            }
            catch { }
        }

        static bool IsForegroundProcess(int pid)
        {
            try
            {
                IntPtr h = GetForegroundWindow();
                if (h == IntPtr.Zero) return false;
                uint fgPid;
                GetWindowThreadProcessId(h, out fgPid);
                return fgPid == (uint)pid;
            }
            catch { return true; }
        }

        void UiTick()
        {
            try
            {
                uiTick++;
                if (uiTick % 5 == 0) ReloadLayout();
                if (gamePid > 0)
                {
                    try { gameForeground = IsForegroundProcess(gamePid); } catch { }
                }
                UpdateVisibility();
                if (closeRequested)
                {
                    Close();
                    return;
                }
                if (dirty) { dirty = false; Invalidate(); }
            }
            catch { }
        }

        void SampleLoop()
        {
            while (!closeRequested)
            {
                try { SampleOnce(); } catch { }
                for (int i = 0; i < 10 && !closeRequested; i++) Thread.Sleep(100);
            }
        }

        void SampleOnce()
        {
            var game = FindGame();
            if (game == null)
            {
                gamePid = 0;
                gameForeground = false;
                int limit = seen == 0 ? 120 : 5;
                if (++miss > limit) { closeRequested = true; return; }
                return;
            }
            miss = 0;
            seen++;
            int pid = 0;
            try { pid = game.Id; } catch { }
            gamePid = pid;
            try { gameForeground = IsForegroundProcess(pid); } catch { gameForeground = true; }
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
            double cpuPct = CpuUsage();
            double gpu = GpuUsage(pid);
            double vram = VramUsed(pid);
            double ram = 0;
            try { ram = game.WorkingSet64 / 1073741824.0; } catch { }
            try { game.Dispose(); } catch { }
            string fpsText = fps > 0 ? fps.ToString("0", CultureInfo.InvariantCulture) : "--";
            string msText = ms > 0 ? " (" + ms.ToString("0.0", CultureInfo.InvariantCulture) + "ms)" : "";
            string fgText = FgStatus();
            string full = string.Format(CultureInfo.InvariantCulture,
                "FPS {0}{1}   |   GPU {2}%   |   CPU {3}%   |   VRAM {4:0.0}G   |   RAM {5:0.0}G   |   FG {6}",
                fpsText, msText, gpu.ToString("0", CultureInfo.InvariantCulture), cpuPct.ToString("0", CultureInfo.InvariantCulture), vram, ram, fgText);
            string ext = null;
            if (extended)
            {
                try
                {
                    var ti = SpectreTemps.Read(pid, gpu, cpuPct, vram, ram, fps, ms, fgText);
                    ext = ti.ToText();
                }
                catch { ext = full; }
            }
            lock (sync)
            {
                text = full;
                fpsVal = fpsText;
                fpsSub = ms > 0 ? ms.ToString("0.0", CultureInfo.InvariantCulture) + " ms" : "";
                gpuVal = gpu.ToString("0", CultureInfo.InvariantCulture) + "%";
                cpuVal = cpuPct.ToString("0", CultureInfo.InvariantCulture) + "%";
                vramVal = vram.ToString("0.0", CultureInfo.InvariantCulture) + "G";
                ramVal = ram.ToString("0.0", CultureInfo.InvariantCulture) + "G";
                fgVal = fgText;
                if (ext != null) extendedText = ext;
            }
            dirty = true;
            if (DebugOn) { try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "spectre-telemetry-text.log"), DateTime.Now.ToString("HH:mm:ss") + " " + (extended ? ((ext ?? full).Replace(Environment.NewLine, " || ")) : full) + Environment.NewLine); } catch { } }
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
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            float s = (float)scale;
            var rect = new Rectangle(0, 0, Width, Height);
            int rad = (int)Math.Max(8, (extended ? 12f : 15f) * scale);
            using (var path = RoundedPath(rect, rad))
            {
                using (var bg = new LinearGradientBrush(rect, Color.FromArgb(16, 22, 36), Color.FromArgb(9, 13, 22), LinearGradientMode.Vertical))
                {
                    g.FillPath(bg, path);
                }
                using (var border = new Pen(Color.FromArgb(44, 148, 163, 184), Math.Max(1f, s)))
                {
                    g.DrawPath(border, path);
                }
            }
            if (extended) { DrawExtended(g, s); return; }
            DrawCompact(g, s);
        }

        void DrawCompact(Graphics g, float s)
        {
            string[] labels = { "FPS", "GPU", "CPU", "VRAM", "RAM", "FG" };
            string[] values = { fpsVal, gpuVal, cpuVal, vramVal, ramVal, fgVal };
            float[] widths = { 46f, 60f, 58f, 66f, 64f, 66f };
            float totalCols = 360f * s;
            float pad = Math.Max(0f, (Width - totalCols) / 2f);
            using (var sf = new StringFormat { LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var dotBrush = new SolidBrush(Color.FromArgb(60, 148, 163, 184)))
            using (var labelBrush = new SolidBrush(Color.FromArgb(168, 148, 163, 184)))
            using (var valueBrush = new SolidBrush(Color.FromArgb(232, 238, 246)))
            using (var fpsBrush = new SolidBrush(Color.FromArgb(212, 232, 247)))
            using (var fgOnBrush = new SolidBrush(Color.FromArgb(226, 200, 132)))
            using (var fgOffBrush = new SolidBrush(Color.FromArgb(140, 152, 168)))
            {
                float x = pad;
                float cy = Height / 2f;
                for (int i = 0; i < labels.Length; i++)
                {
                    float w = widths[i] * s;
                    if (i > 0) g.FillEllipse(dotBrush, x - 6.2f * s, cy - 1f * s, 2f * s, 2f * s);
                    float lw = g.MeasureString(labels[i], labelFont).Width;
                    g.DrawString(labels[i], labelFont, labelBrush, new RectangleF(x, 0, lw + 4f * s, Height), sf);
                    Brush vb = valueBrush;
                    if (i == 0) vb = fpsBrush;
                    else if (i == labels.Length - 1) vb = (fgVal == "--" || fgVal == "off") ? fgOffBrush : fgOnBrush;
                    g.DrawString(values[i], valueFont, vb, new RectangleF(x + lw + 3f * s, 0, w - lw - 2f * s, Height), sf);
                    x += w;
                }
            }
        }

        void DrawExtended(Graphics g, float s)
        {
            string raw = string.IsNullOrEmpty(extendedText) ? text : extendedText;
            string[] lines = (raw ?? "").Replace("\r", "").Split('\n');
            using (var brush = new SolidBrush(Color.FromArgb(222, 230, 238, 246)))
            using (var accent = new SolidBrush(Color.FromArgb(145, 140, 185, 220)))
            using (var sf = new StringFormat(StringFormatFlags.NoWrap))
            {
                g.FillRectangle(accent, new RectangleF(9f * s, 10f * s, 2f * s, Height - 20f * s));
                float x = 19f * s;
                float top = 9f * s;
                float lineH = 19f * s;
                for (int i = 0; i < lines.Length && i < 6; i++)
                {
                    g.DrawString(lines[i], extFont, brush, new RectangleF(x, top + i * lineH, Width - x - 12f * s, lineH + 4f * s), sf);
                }
            }
        }
    }

    class SpeedoForm : Form
    {
        [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
        [StructLayout(LayoutKind.Sequential)]
        struct NativeRect { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)]
        struct NativePoint { public int X, Y; }
        [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hWnd, out NativeRect rect);
        [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hWnd, ref NativePoint point);
        [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);

        Rectangle GetGameClientRect()
        {
            try
            {
                Process[] list = Process.GetProcessesByName(procName);
                foreach (Process p in list)
                {
                    try
                    {
                        if (p.MainWindowHandle == IntPtr.Zero) continue;
                        NativeRect cr;
                        if (!GetClientRect(p.MainWindowHandle, out cr)) continue;
                        int w = cr.Right - cr.Left;
                        int h = cr.Bottom - cr.Top;
                        if (w < 320 || h < 240) continue;
                        NativePoint pt = new NativePoint();
                        if (!ClientToScreen(p.MainWindowHandle, ref pt)) continue;
                        gameWindowHandle = p.MainWindowHandle;
                        return new Rectangle(pt.X, pt.Y, w, h);
                    }
                    catch { }
                    finally { try { p.Dispose(); } catch { } }
                }
            }
            catch { }
            gameWindowHandle = IntPtr.Zero;
            var b = Screen.PrimaryScreen.Bounds;
            return new Rectangle(b.X, b.Y, b.Width, b.Height);
        }

        readonly string procName;
        readonly string speedPath;
        readonly Func<bool> gameActive;
        readonly Action visibilityChanged;
        readonly System.Windows.Forms.Timer timer;
        readonly System.Windows.Forms.Timer fadeTimer;
        readonly Regex inCarRe = new Regex("\"inCar\"\\s*:\\s*(true|false)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex speedRe = new Regex("\"speed\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex gearRe = new Regex("\"gear\"\\s*:\\s*\"([^\"]*)\"", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex rpmRe = new Regex("\"rpm\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex kindRe = new Regex("\"kind\"\\s*:\\s*\"([^\"]*)\"", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex gpsRe = new Regex("\"gps\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex altRe = new Regex("\"alt\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex hdgRe = new Regex("\"hdg\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex fuelRe = new Regex("\"fuel\"\\s*:\\s*(-?[0-9]+)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex engRe = new Regex("\"eng\"\\s*:\\s*(-?[0-9]+)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex engOnRe = new Regex("\"engOn\"\\s*:\\s*(true|false)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex tempRe = new Regex("\"temp\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex timeRe = new Regex("\"time\"\\s*:\\s*\"([^\"]*)\"", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex odoRe = new Regex("\"odo\"\\s*:\\s*(-?[0-9]+(?:\\.[0-9]+)?)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex cutRe = new Regex("\"cut\"\\s*:\\s*(true|false)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex boostRe = new Regex("\"boost\"\\s*:\\s*(-?[0-9]+)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        readonly Regex makeRe = new Regex("\"make\"\\s*:\\s*\"([^\"]*)\"", RegexOptions.IgnoreCase | RegexOptions.Compiled);
        volatile bool inCutscene;
        bool enabled;
        string unit;
        string lang;
        double scale;
        float drawScale = 1f;
        Font bigFont;
        Font unitFont;
        Font gearFont;
        Font gearSmallFont;
        Font badgeFont;
        Font smallFont;
        Font tinyFont;
        Font dialFont;
        Font headingFont;
        Font compassFont;
        Font altFont;
        Font brandFont;
        int shownValue = -1;
        string shownUnit;
        string shownGear = "-";
        int shownRpm = 0;
        string shownKind = "car";
        int shownGps = -1;
        int shownAlt = 0;
        int shownHdg = 0;
        int shownFuel = -1;
        int shownEng = -1;
        bool shownEngOn = false;
        int shownTempHalf = -198;
        string shownTime = "";
        int shownOdoDeci = 0;
        int shownBoost = 0;
        string shownMake = "";
        double needleRpm = 0.0;
        int flashTick = 0;
        bool dirty;
        bool started;
        bool wantVisible;
        double fadeAlpha;
        double baseOpacity = 0.80;
        string lastDebug = "";
        Rectangle gameClientRect;
        IntPtr gameWindowHandle = IntPtr.Zero;
        float hudScale = 1f;
        int baseLeft = 0;
        int baseTop = 0;
        int targetTop = 0;
        DateTime lastStackCheck = DateTime.MinValue;
        Bitmap stackBmp;
        int candTop = 0;
        int candHits = 0;
        int candMisses = 0;
        bool raisedTarget = false;
        readonly Dictionary<string, Bitmap> brandLogos = new Dictionary<string, Bitmap>();
        readonly Dictionary<string, bool> brandLogoTried = new Dictionary<string, bool>();

        static void SpeedoDebug(string msg)
        {
            if (!DebugOn) return;
            try
            {
                File.AppendAllText(Path.Combine(Path.GetTempPath(), "spectre-telemetry-speed.log"),
                    DateTime.Now.ToString("HH:mm:ss.fff") + " " + msg + Environment.NewLine);
            }
            catch { }
        }

        static string NormalizeLang(string value)
        {
            return string.Equals((value ?? "").Trim(), "en", StringComparison.OrdinalIgnoreCase) ? "en" : "it";
        }

        string L(string it, string en)
        {
            return lang == "en" ? en : it;
        }

        public SpeedoForm(string procName, string speedPath, bool enabled, string unit, double scale, string lang, Func<bool> gameActive, Action visibilityChanged)
        {
            this.procName = procName ?? "";
            this.speedPath = speedPath ?? "";
            this.gameActive = gameActive;
            this.visibilityChanged = visibilityChanged;
            this.enabled = enabled;
            this.unit = NormalizeUnit(unit);
            this.lang = NormalizeLang(lang);
            this.shownUnit = this.unit;
            this.scale = scale <= 0 ? 1.0 : scale;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Color.FromArgb(31, 28, 51);
            DoubleBuffered = true;
            AutoScaleMode = AutoScaleMode.None;
            Opacity = 0.88;
            Visible = false;
            ApplyGeometry();
            timer = new System.Windows.Forms.Timer();
            timer.Interval = 100;
            timer.Tick += (s, e) => { SpeedoTick(); };
            fadeTimer = new System.Windows.Forms.Timer();
            fadeTimer.Interval = 30;
            fadeTimer.Tick += (s, e) => { FadeTick(); };
        }

        public bool IsShowing
        {
            get { return Visible; }
        }

        public bool InCutscene
        {
            get { return inCutscene; }
        }

        static string NormalizeUnit(string value)
        {
            return string.Equals(value, "mph", StringComparison.OrdinalIgnoreCase) ? "mph" : "kmh";
        }

        static string NormalizeKind(string value)
        {
            string k = (value ?? "").Trim().ToLowerInvariant();
            if (k == "moto" || k == "air" || k == "boat" || k == "jetski" || k == "car") return k;
            return "car";
        }

        static Color AccentFor(string kind)
        {
            if (kind == "moto") return Color.FromArgb(255, 138, 61);
            if (kind == "air") return Color.FromArgb(79, 195, 247);
            if (kind == "boat") return Color.FromArgb(45, 212, 191);
            if (kind == "jetski") return Color.FromArgb(163, 230, 53);
            return Color.FromArgb(255, 61, 139);
        }

        static double RpmScaleFor(string kind)
        {
            if (kind == "moto") return 8200.0;
            if (kind == "boat") return 6800.0;
            if (kind == "jetski") return 8000.0;
            if (kind == "air") return 7600.0;
            return 8000.0;
        }

        protected override bool ShowWithoutActivation
        {
            get { return true; }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                // click-through, layered, toolwindow, never activate (does not steal focus from the game)
                cp.ExStyle |= 0x20 | 0x80000 | 0x80 | 0x08000000;
                return cp;
            }
        }

        void DisposeFonts()
        {
            try { if (bigFont != null) bigFont.Dispose(); } catch { }
            try { if (unitFont != null) unitFont.Dispose(); } catch { }
            try { if (gearFont != null) gearFont.Dispose(); } catch { }
            try { if (gearSmallFont != null) gearSmallFont.Dispose(); } catch { }
            try { if (badgeFont != null) badgeFont.Dispose(); } catch { }
            try { if (smallFont != null) smallFont.Dispose(); } catch { }
            try { if (tinyFont != null) tinyFont.Dispose(); } catch { }
            try { if (dialFont != null) dialFont.Dispose(); } catch { }
            try { if (headingFont != null) headingFont.Dispose(); } catch { }
            try { if (compassFont != null) compassFont.Dispose(); } catch { }
            try { if (altFont != null) altFont.Dispose(); } catch { }
            try { if (brandFont != null) brandFont.Dispose(); } catch { }
            brandFont = null;
            bigFont = null;
            unitFont = null;
            gearFont = null;
            gearSmallFont = null;
            badgeFont = null;
            smallFont = null;
            tinyFont = null;
            dialFont = null;
            headingFont = null;
            compassFont = null;
            altFont = null;
        }

        static GraphicsPath RoundedPath(Rectangle bounds, int radius)
        {
            var path = new GraphicsPath();
            int d = Math.Max(1, radius * 2);
            if (d > bounds.Width) d = bounds.Width;
            if (d > bounds.Height) d = bounds.Height;
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        void ApplyGeometry()
        {
            double sc = scale;
            if (sc <= 0) sc = 1.0;
            if (sc < 0.6) sc = 0.6;
            if (sc > 2.0) sc = 2.0;
            scale = sc;
            DisposeFonts();
            Rectangle game = GetGameClientRect();
            float hud = game.Height / 1080f;
            if (hud < 0.5f) hud = 0.5f;
            if (hud > 4f) hud = 4f;
            float ui = (float)(scale * hud);
            drawScale = ui;
            bigFont = new Font("Segoe UI", 18f * ui, FontStyle.Bold, GraphicsUnit.Point);
            smallFont = new Font("Segoe UI", 12.5f * ui, FontStyle.Regular, GraphicsUnit.Point);
            brandFont = new Font("Segoe UI", 18f * ui, FontStyle.Bold | FontStyle.Italic, GraphicsUnit.Point);
            Width = (int)Math.Ceiling(300f * ui);
            Height = (int)Math.Ceiling(62f * ui);
            // Base position directly above the minimap; the HUD stack detector raises it when needed.
            gameClientRect = game;
            hudScale = hud;
            baseLeft = game.Left + (int)Math.Round(32f * hud);
            int minimapTop = game.Bottom - (int)Math.Round(201f * hud);
            baseTop = minimapTop - Height - (int)Math.Round(4f * hud);
            targetTop = baseTop;
            Left = baseLeft;
            Top = baseTop;
            lastStackCheck = DateTime.MinValue;
            baseOpacity = 1.0;
            try { Opacity = baseOpacity * fadeAlpha; } catch { }
            try
            {
                int radius = Math.Max(6, (int)Math.Round(10f * ui));
                GraphicsPath path = RoundedPath(new Rectangle(0, 0, Width, Height), radius);
                using (path)
                {
                    var old = Region;
                    Region = new Region(path);
                    if (old != null) old.Dispose();
                }
            }
            catch { }
        }

        static bool IsPanelDark(int r, int g, int b)
        {
            return Math.Abs(r - g) <= 6 && r >= 16 && r <= 56 && b - r >= 5 && b - r <= 22 && b >= 24 && b <= 78;
        }

        static bool IsTealTile(int r, int g, int b)
        {
            return g >= 165 && b >= 140 && r <= 120 && (g - r) >= 60 && Math.Abs(g - b) <= 80;
        }

        static bool IsGreenIcon(int r, int g, int b)
        {
            return g >= 120 && g >= r + 22 && g >= b - 18;
        }

        static bool IsBlueIcon(int r, int g, int b)
        {
            return b >= 125 && b >= r + 28 && b >= g - 20;
        }

        static bool IsAccentPixel(int r, int g, int b)
        {
            int mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b));
            return mx >= 120 && mx - mn >= 38;
        }

        static bool IsBrightPixel(int r, int g, int b)
        {
            return r >= 190 && g >= 190 && b >= 190;
        }

        // Finds the top edge of the native HUD elements that sit directly above
        // the minimap in the game's 300 px column. Two elements are recognized:
        // the navigation turn panel (solid teal arrow tile) and the vehicle info
        // strip (green/green/blue status rings under two white title lines).
        // Anything else is ignored, so a dark road, sky or street marking cannot
        // raise the speedometer when no HUD element is actually there.
        static int DetectHudStackTop(Bitmap bmp, int cw, int ch)
        {
            if (bmp == null || cw < 320 || ch < 240) return 0;
            float hud = ch / 1080f;
            int x0 = (int)Math.Round(32f * hud);
            int x1 = (int)Math.Round(332f * hud);
            if (x1 > cw) x1 = cw;
            if (x1 - x0 < 80 || x1 < 40) return 0;
            int minimapTop = ch - (int)Math.Round(201f * hud);
            int scanMax = Math.Min(ch - 1, minimapTop - 2);
            int scanMin = Math.Max(0, minimapTop - (int)Math.Round(500f * hud));
            if (scanMax <= scanMin) return 0;
            int step = Math.Max(1, (int)Math.Round(2f * hud));
            int rw = x1 - x0;
            int rh = scanMax - scanMin + 1;
            int[] px = new int[rw * rh];
            BitmapData bd = bmp.LockBits(new Rectangle(0, 0, cw, ch), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            try
            {
                for (int ry = 0; ry < rh; ry++)
                    Marshal.Copy(IntPtr.Add(bd.Scan0, (scanMin + ry) * bd.Stride + x0 * 4), px, ry * rw, rw);
            }
            finally { bmp.UnlockBits(bd); }

            // 1) Navigation turn panel: the teal arrow tile is a solid block on
            //    the rightmost 64 px of the HUD column and is about 60 px tall.
            int tealTop = 0;
            int tileW = Math.Max(8, (int)Math.Round(64f * hud));
            int tileX0 = Math.Max(x0, x1 - tileW);
            int tileStep = Math.Max(1, tileW / 24);
            int minTealH = Math.Max(6, (int)Math.Round(22f * hud));
            int tealRun = 0;
            int tealGap = 0;
            int maxTealGap = Math.Max(2, (int)Math.Round(3f * hud));
            for (int y = scanMax; y >= scanMin; y--)
            {
                int tn = 0, tt = 0;
                int rowOff = (y - scanMin) * rw;
                for (int x = tileX0; x < x1; x += tileStep)
                {
                    int v = px[rowOff + x - x0]; tt++;
                    if (IsTealTile((v >> 16) & 255, (v >> 8) & 255, v & 255)) tn++;
                }
                // The dark turn arrow covers part of the tile; 36% of its width is
                // still teal on every tile row, including rows through the arrow.
                bool ok = tt > 0 && tn * 100 >= tt * 36;
                if (ok)
                {
                    tealRun++;
                    tealGap = 0;
                    if (tealRun >= minTealH) tealTop = y;
                }
                else if (tealTop != 0)
                {
                    tealGap++;
                    if (tealGap > maxTealGap) break;
                }
                else
                {
                    tealRun = 0;
                    tealGap = 0;
                }
            }

            // 2) Vehicle info strip: three status rings (green, green, blue)
            //    above two lines of white title text on a dark panel.
            int samples = 0;
            for (int x = x0; x < x1; x += step) samples++;
            if (samples < 20) return tealTop;
            int minBandH = Math.Max(6, (int)Math.Round(16f * hud));
            int maxBandGap = Math.Max(2, (int)Math.Round(4f * hud));
            int minSpan = (int)Math.Round(78f * hud);
            int rowCount = scanMax - scanMin + 1;
            bool[] iconRows = new bool[rowCount];
            for (int y = scanMax; y >= scanMin; y--)
            {
                int gc = 0, bc = 0, ac = 0, minX = int.MaxValue, maxX = -1;
                int rowOff = (y - scanMin) * rw;
                for (int x = x0; x < x1; x += step)
                {
                    int v = px[rowOff + x - x0];
                    int r = (v >> 16) & 255, g = (v >> 8) & 255, b = v & 255;
                    if (IsGreenIcon(r, g, b)) gc++;
                    if (IsBlueIcon(r, g, b)) bc++;
                    if (IsAccentPixel(r, g, b))
                    {
                        ac++;
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                    }
                }
                if (gc >= 3 && bc >= 2 && ac >= 5 && maxX >= 0 && (maxX - minX) >= minSpan)
                    iconRows[y - scanMin] = true;
            }
            int bandTop = 0, bandBottom = 0;
            int runTop = 0, runBottom = 0, runRows = 0, lastIconY = 0;
            for (int y = scanMax; y >= scanMin; y--)
            {
                if (!iconRows[y - scanMin]) continue;
                if (runRows == 0)
                {
                    runTop = y; runBottom = y; runRows = 1; lastIconY = y;
                }
                else if ((lastIconY - y) <= maxBandGap + 1)
                {
                    runTop = y; runRows++; lastIconY = y;
                }
                else
                {
                    if (runBottom - runTop + 1 >= minBandH) { bandTop = runTop; bandBottom = runBottom; break; }
                    runTop = y; runBottom = y; runRows = 1; lastIconY = y;
                }
            }
            if (bandTop == 0 && runRows > 0 && (runBottom - runTop + 1 >= minBandH))
            {
                bandTop = runTop; bandBottom = runBottom;
            }
            int stripTop = 0;
            if (bandTop > 0)
            {
                // The strip always has bright title text above its icon row.
                int minTitle = Math.Max(3, (int)Math.Round(5f * hud));
                int titleHit = 0;
                int tLo = Math.Max(scanMin, bandTop - (int)Math.Round(102f * hud));
                int tHi = Math.Max(tLo, bandTop - (int)Math.Round(18f * hud));
                for (int y = tLo; y <= tHi; y++)
                {
                    int bright = 0;
                    int rowOff = (y - scanMin) * rw;
                    for (int x = x0; x < x1; x += step)
                    {
                        int v = px[rowOff + x - x0];
                        if (IsBrightPixel((v >> 16) & 255, (v >> 8) & 255, v & 255)) bright++;
                    }
                    if (bright >= Math.Max(3, samples * 4 / 100)) titleHit++;
                }
                if (titleHit >= minTitle)
                {
                    int minWalk = (int)Math.Round(44f * hud);
                    int maxWalk = (int)Math.Round(82f * hud);
                    int walkTop = bandTop;
                    int miss = 0;
                    for (int y = bandTop - 1; y >= Math.Max(scanMin, bandTop - maxWalk); y--)
                    {
                        int pc = 0, br = 0;
                        int rowOff = (y - scanMin) * rw;
                        for (int x = x0; x < x1; x += step)
                        {
                            int v = px[rowOff + x - x0];
                            int r = (v >> 16) & 255, g = (v >> 8) & 255, b = v & 255;
                            if (IsPanelDark(r, g, b)) pc++;
                            else if (IsBrightPixel(r, g, b)) br++;
                        }
                        bool panelRow = pc >= samples * 18 / 100 || (br >= samples * 4 / 100 && pc >= samples * 10 / 100);
                        if (panelRow) { walkTop = y; miss = 0; }
                        else { miss++; if (miss > 2) break; }
                    }
                    if (bandTop - walkTop >= minWalk)
                        stripTop = Math.Max(walkTop, bandTop - maxWalk);
                    else
                        stripTop = bandTop - (int)Math.Round(77f * hud);
                    if (stripTop < scanMin) stripTop = scanMin;
                }
            }
            if (tealTop > 0 && stripTop > 0) return Math.Min(tealTop, stripTop);
            if (tealTop > 0) return tealTop;
            if (stripTop > 0) return stripTop;
            return 0;
        }

        int MeasureHudStackTop()
        {
            IntPtr h = gameWindowHandle;
            if (h == IntPtr.Zero) return 0;
            NativeRect cr;
            if (!GetClientRect(h, out cr)) return 0;
            int cw = cr.Right - cr.Left, ch = cr.Bottom - cr.Top;
            if (cw < 320 || ch < 240) return 0;
            try
            {
                if (stackBmp == null || stackBmp.Width != cw || stackBmp.Height != ch)
                {
                    if (stackBmp != null) stackBmp.Dispose();
                    stackBmp = new Bitmap(cw, ch, PixelFormat.Format32bppArgb);
                }
                using (var gr = Graphics.FromImage(stackBmp))
                {
                    IntPtr hdc = gr.GetHdc();
                    bool ok = PrintWindow(h, hdc, 2);
                    gr.ReleaseHdc(hdc);
                    if (!ok) return 0;
                }
                return DetectHudStackTop(stackBmp, cw, ch);
            }
            catch { return 0; }
        }

        void UpdateHudStackTarget()
        {
            DateTime now = DateTime.UtcNow;
            if ((now - lastStackCheck).TotalMilliseconds >= 120)
            {
                lastStackCheck = now;
                try
                {
                    int top = MeasureHudStackTop();
                    float hud = hudScale > 0 ? hudScale : 1f;
                    int tol = Math.Max(4, (int)Math.Round(8f * hud));
                    if (top > 0)
                    {
                        candMisses = 0;
                        if (candHits > 0 && Math.Abs(top - candTop) <= tol) { candTop = top; candHits++; }
                        else { candTop = top; candHits = 1; }
                        if (candHits >= 2)
                        {
                            int gap = (int)Math.Round(5f * hud);
                            int want = gameClientRect.Top + candTop - gap - Height;
                            if (want > baseTop) want = baseTop;
                            if (want < gameClientRect.Top + 4) want = gameClientRect.Top + 4;
                            targetTop = want;
                            raisedTarget = want < baseTop;
                        }
                    }
                    else
                    {
                        candHits = 0;
                        candTop = 0;
                        if (raisedTarget)
                        {
                            candMisses++;
                            if (candMisses >= 2) { targetTop = baseTop; raisedTarget = false; candMisses = 0; }
                        }
                        else
                        {
                            targetTop = baseTop;
                            candMisses = 0;
                        }
                    }
                }
                catch { candHits = 0; candMisses = 0; raisedTarget = false; targetTop = baseTop; }
            }
            if (Top != targetTop)
            {
                int diff = targetTop - Top;
                int step = Math.Max(3, (int)Math.Ceiling(Math.Abs(diff) * 0.42));
                if (step > Math.Abs(diff)) step = Math.Abs(diff);
                Top += diff > 0 ? step : -step;
            }
            if (Left != baseLeft) Left = baseLeft;
        }

        public void StartMonitoring()
        {
            if (started) return;
            started = true;
            timer.Start();
            SpeedoTick();
        }

        public void StopMonitoring()
        {
            try { timer.Stop(); timer.Dispose(); } catch { }
            try { if (fadeTimer != null) { fadeTimer.Stop(); fadeTimer.Dispose(); } } catch { }
            try { if (stackBmp != null) { stackBmp.Dispose(); stackBmp = null; } } catch { }
            started = false;
        }

        public void Configure(bool isEnabled, string newUnit, double newScale, string newLang)
        {
            if (newScale <= 0) newScale = 1.0;
            string norm = NormalizeUnit(newUnit);
            if (norm != unit) { unit = norm; dirty = true; }
            string nlang = NormalizeLang(newLang);
            if (nlang != lang) { lang = nlang; dirty = true; Invalidate(); }
            enabled = isEnabled;
            if (Math.Abs(newScale - scale) > 0.001)
            {
                scale = newScale;
                ApplyGeometry();
                dirty = true;
            }
            bool wasVisible = Visible || wantVisible;
            if (!enabled) HideNow();
            if (wasVisible != Visible && visibilityChanged != null) { try { visibilityChanged(); } catch { } }
        }

        void HideNow()
        {
            wantVisible = false;
            shownValue = -1;
            needleRpm = 0.0;
            fadeAlpha = 0.0;
            try { if (fadeTimer != null) fadeTimer.Stop(); } catch { }
            try { Opacity = 0.0; } catch { }
            if (Visible) Visible = false;
            targetTop = baseTop;
            Left = baseLeft;
            Top = baseTop;
            lastStackCheck = DateTime.MinValue;
            candTop = 0;
            candHits = 0;
            candMisses = 0;
            raisedTarget = false;
        }

        void StartFade()
        {
            if (fadeTimer == null) return;
            if (!fadeTimer.Enabled) fadeTimer.Start();
        }

        void ShowWithFade()
        {
            if (!wantVisible)
            {
                wantVisible = true;
                if (!Visible)
                {
                    fadeAlpha = 0.0;
                    try { Opacity = 0.0; } catch { }
                    Visible = true;
                }
                StartFade();
            }
            else if (!Visible)
            {
                fadeAlpha = 0.0;
                try { Opacity = 0.0; } catch { }
                Visible = true;
                StartFade();
            }
        }

        void HideWithFade()
        {
            if (wantVisible)
            {
                wantVisible = false;
                if (Visible && fadeAlpha > 0.001) StartFade();
                else
                {
                    fadeAlpha = 0.0;
                    try { if (fadeTimer != null) fadeTimer.Stop(); Opacity = 0.0; } catch { }
                    if (Visible) Visible = false;
                }
            }
            else if (Visible && fadeAlpha > 0.001)
            {
                StartFade();
            }
            else if (Visible)
            {
                fadeAlpha = 0.0;
                try { Opacity = 0.0; } catch { }
                Visible = false;
            }
        }

        void FadeTick()
        {
            try
            {
                if (wantVisible)
                {
                    fadeAlpha = Math.Min(1.0, fadeAlpha + 0.085);
                    if (!Visible) Visible = true;
                }
                else
                {
                    fadeAlpha = Math.Max(0.0, fadeAlpha - 0.065);
                }
                try { Opacity = Math.Max(0.0, Math.Min(1.0, baseOpacity * fadeAlpha)); } catch { }
                if (wantVisible)
                {
                    if (fadeAlpha >= 1.0 && fadeTimer != null) fadeTimer.Stop();
                }
                else if (fadeAlpha <= 0.0)
                {
                    if (fadeTimer != null) fadeTimer.Stop();
                    try { Opacity = 0.0; } catch { }
                    if (Visible) Visible = false;
                }
            }
            catch { }
        }

        bool IsGameProcessForeground()
        {
            try
            {
                if (gameActive != null && !gameActive()) return false;
                IntPtr h = GetForegroundWindow();
                if (h == IntPtr.Zero) return false;
                uint fgPid;
                GetWindowThreadProcessId(h, out fgPid);
                if (fgPid == 0) return false;
                using (var p = Process.GetProcessById((int)fgPid))
                {
                    return string.Equals(p.ProcessName, procName, StringComparison.OrdinalIgnoreCase);
                }
            }
            catch { return false; }
        }

        void SpeedoTick()
        {
            try
            {
                bool wasVisible = Visible;
                bool wasWant = wantVisible;
                bool wasCut = inCutscene;
                bool cutParsed = false;
                bool fg = IsGameProcessForeground();
                bool shouldShow = enabled && !string.IsNullOrEmpty(speedPath) && fg;
                int value = 0;
                string gearOut = "-";
                int rpmOut = 0;
                string kindOut = "car";
                int gpsOut = -1;
                int altOut = 0;
                int hdgOut = 0;
                int fuelOut = -1;
                int engOut = -1;
                bool engOnOut = false;
                int tempHalfOut = -198;
                string timeOut = "";
                int odoDeciOut = 0;
                int boostOut = 0;
                string makeOut = "";
                bool haveData = false;
                bool fileExists = false;
                bool fresh = false;
                if (shouldShow)
                {
                    try
                    {
                        if (File.Exists(speedPath))
                        {
                            fileExists = true;
                            DateTime mtime = File.GetLastWriteTimeUtc(speedPath);
                            fresh = (DateTime.UtcNow - mtime).TotalSeconds <= 3.0;
                            if (fresh)
                            {
                                string raw = "";
                                using (var fs = new FileStream(speedPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                                using (var sr = new StreamReader(fs, Encoding.UTF8))
                                {
                                    raw = sr.ReadToEnd();
                                }
                                var mcut = cutRe.Match(raw ?? "");
                                inCutscene = mcut.Success && string.Equals(mcut.Groups[1].Value, "true", StringComparison.OrdinalIgnoreCase);
                                cutParsed = true;
                                var mc = inCarRe.Match(raw ?? "");
                                var ms = speedRe.Match(raw ?? "");
                                if (mc.Success && ms.Success)
                                {
                                    bool inCar = string.Equals(mc.Groups[1].Value, "true", StringComparison.OrdinalIgnoreCase);
                                    double mps = 0;
                                    double.TryParse(ms.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out mps);
                                    if (inCar && mps >= 0 && !inCutscene)
                                    {
                                        double converted = unit == "mph" ? mps * 2.2369362920544 : mps * 3.6;
                                        value = (int)Math.Round(converted);
                                        if (value < 0) value = 0;
                                        if (value > 999) value = 999;
                                        var mg = gearRe.Match(raw ?? "");
                                        if (mg.Success)
                                        {
                                            string g = (mg.Groups[1].Value ?? "").Trim();
                                            if (g.Length >= 1 && g.Length <= 2) gearOut = g.ToUpperInvariant();
                                        }
                                        var mr = rpmRe.Match(raw ?? "");
                                        if (mr.Success)
                                        {
                                            double rpmVal = 0;
                                            double.TryParse(mr.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out rpmVal);
                                            if (rpmVal > 0) rpmOut = (int)Math.Round(rpmVal);
                                            if (rpmOut > 9999) rpmOut = 9999;
                                        }
                                        var mk = kindRe.Match(raw ?? "");
                                        if (mk.Success) kindOut = NormalizeKind(mk.Groups[1].Value);
                                        var mgp = gpsRe.Match(raw ?? "");
                                        if (mgp.Success)
                                        {
                                            double gpsVal = -1;
                                            double.TryParse(mgp.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out gpsVal);
                                            if (gpsVal >= 0) gpsOut = (int)Math.Round(gpsVal);
                                            if (gpsOut > 99999999) gpsOut = 99999999;
                                        }
                                        var ma = altRe.Match(raw ?? "");
                                        if (ma.Success)
                                        {
                                            double av = 0;
                                            double.TryParse(ma.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out av);
                                            if (av > -1000 && av < 100000) altOut = (int)Math.Round(av);
                                        }
                                        var mh = hdgRe.Match(raw ?? "");
                                        if (mh.Success)
                                        {
                                            double hv = 0;
                                            double.TryParse(mh.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out hv);
                                            hdgOut = (((int)Math.Round(hv) % 360) + 360) % 360;
                                        }
                                        var mfl = fuelRe.Match(raw ?? "");
                                        if (mfl.Success)
                                        {
                                            int fv = -1;
                                            int.TryParse(mfl.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out fv);
                                            fuelOut = fv < 0 ? -1 : Math.Min(100, fv);
                                        }
                                        var men = engRe.Match(raw ?? "");
                                        if (men.Success)
                                        {
                                            int ev = -1;
                                            int.TryParse(men.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out ev);
                                            engOut = ev < 0 ? -1 : Math.Min(100, ev);
                                        }
                                        var meo = engOnRe.Match(raw ?? "");
                                        if (meo.Success) engOnOut = string.Equals(meo.Groups[1].Value, "true", StringComparison.OrdinalIgnoreCase);
                                        var mtp = tempRe.Match(raw ?? "");
                                        if (mtp.Success)
                                        {
                                            double tv = -99;
                                            double.TryParse(mtp.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out tv);
                                            if (tv > -90 && tv < 80) tempHalfOut = (int)Math.Round(tv * 2.0);
                                        }
                                        var mti = timeRe.Match(raw ?? "");
                                        if (mti.Success)
                                        {
                                            string tv2 = (mti.Groups[1].Value ?? "").Trim();
                                            if (tv2.Length >= 4 && tv2.Length <= 5) timeOut = tv2;
                                        }
                                        var mod = odoRe.Match(raw ?? "");
                                        if (mod.Success)
                                        {
                                            double ov = 0;
                                            double.TryParse(mod.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out ov);
                                            if (ov >= 0) odoDeciOut = (int)Math.Round(ov * 10.0);
                                        }
                                        var mbo = boostRe.Match(raw ?? "");
                                        if (mbo.Success)
                                        {
                                            int bv = 0;
                                            int.TryParse(mbo.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out bv);
                                            boostOut = bv < 0 ? 0 : Math.Min(2, bv);
                                        }
                                        var mmk = makeRe.Match(raw ?? "");
                                        if (mmk.Success) makeOut = NormalizeBrandKey(mmk.Groups[1].Value);
                                        haveData = true;
                                    }
                                }
                            }
                        }
                    }
                    catch { }
                }
                if (!cutParsed) inCutscene = false;
                shouldShow = shouldShow && haveData;
                if (shouldShow)
                {
                    bool geometryChanged = !string.Equals(shownKind, kindOut, StringComparison.Ordinal);
                    bool changed = geometryChanged || shownValue != value || !string.Equals(shownUnit, unit, StringComparison.OrdinalIgnoreCase) || !string.Equals(shownGear, gearOut, StringComparison.Ordinal) || shownRpm != rpmOut || shownGps != gpsOut || shownAlt != altOut || shownHdg != hdgOut || shownFuel != fuelOut || shownEng != engOut || shownEngOn != engOnOut || shownTempHalf != tempHalfOut || !string.Equals(shownTime, timeOut, StringComparison.Ordinal) || shownOdoDeci != odoDeciOut || shownBoost != boostOut || !string.Equals(shownMake, makeOut, StringComparison.Ordinal);
                    shownValue = value;
                    shownUnit = unit;
                    shownGear = gearOut;
                    shownRpm = rpmOut;
                    shownGps = gpsOut;
                    shownAlt = altOut;
                    shownHdg = hdgOut;
                    shownFuel = fuelOut;
                    shownEng = engOut;
                    shownEngOn = engOnOut;
                    shownTempHalf = tempHalfOut;
                    shownTime = timeOut;
                    shownOdoDeci = odoDeciOut;
                    shownBoost = boostOut;
                    shownMake = makeOut;
                    if (geometryChanged)
                    {
                        shownKind = kindOut;
                        ApplyGeometry();
                        needleRpm = rpmOut;
                        changed = true;
                    }
                    bool becameVisible = !wantVisible;
                    if (becameVisible)
                    {
                        needleRpm = rpmOut;
                    }
                    else
                    {
                        double target = rpmOut;
                        double diff = target - needleRpm;
                        if (Math.Abs(diff) <= 12.0) needleRpm = target;
                        else needleRpm += diff * 0.42;
                        if (Math.Abs(needleRpm - target) >= 6.0) changed = true;
                    }
                    flashTick++;
                    if ((shownKind == "moto" || shownKind == "jetski") && shownRpm >= 0.94 * RpmScaleFor(shownKind)) changed = true;
                    if (changed)
                    {
                        dirty = true;
                    }
                    ShowWithFade();
                    UpdateHudStackTarget();
                    if (dirty) { dirty = false; Invalidate(); }
                }
                else
                {
                    HideWithFade();
                }
                string dbg = "enabled=" + enabled + " fg=" + fg + " file=" + fileExists + " fresh=" + fresh + " data=" + haveData + " value=" + value + " gear=" + gearOut + " rpm=" + rpmOut + " kind=" + kindOut + " gps=" + gpsOut + " alt=" + altOut + " hdg=" + hdgOut + " fuel=" + fuelOut + " eng=" + engOut + " on=" + engOnOut + " tempHalf=" + tempHalfOut + " time=" + timeOut + " odoDeci=" + odoDeciOut + " boost=" + boostOut + " make=" + makeOut + " show=" + shouldShow + " visible=" + Visible + " unit=" + unit + " scale=" + scale;
                if (dbg != lastDebug) { lastDebug = dbg; SpeedoDebug(dbg); }
                if ((wasVisible != Visible || wasWant != wantVisible || wasCut != inCutscene) && visibilityChanged != null) { try { visibilityChanged(); } catch { } }
            }
            catch (Exception ex) { SpeedoDebug("error " + ex.Message); }
        }

        static Color RpmColor(int rpm, int maxRpm, Color accent)
        {
            double frac = maxRpm > 0 ? (double)rpm / maxRpm : 0.0;
            if (frac >= 0.93) return Color.FromArgb(255, 92, 92);
            if (frac >= 0.86) return Color.FromArgb(255, 177, 92);
            return accent;
        }

        static PointF Polar(PointF c, float r, double deg)
        {
            double rad = deg * Math.PI / 180.0;
            return new PointF(c.X + (float)Math.Cos(rad) * r, c.Y + (float)Math.Sin(rad) * r);
        }

        static string CompassLetter(int deg)
        {
            string[] dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
            int d = ((deg % 360) + 360) % 360;
            int idx = (int)Math.Round(d / 45.0) % 8;
            if (idx < 0) idx += 8;
            return dirs[idx];
        }

        static string HeadingText(int deg)
        {
            int d = ((deg % 360) + 360) % 360;
            return d.ToString("000", CultureInfo.InvariantCulture) + "\u00B0 " + CompassLetter(d);
        }

        static string FormatGps(int meters, string unit)
        {
            if (meters < 0) return "";
            if (unit == "mph")
            {
                double miles = meters / 1609.344;
                if (miles >= 10.0) return miles.ToString("0", CultureInfo.InvariantCulture) + " mi";
                if (miles >= 0.1) return miles.ToString("0.0", CultureInfo.InvariantCulture) + " mi";
                return ((int)Math.Round(meters * 3.28084)).ToString(CultureInfo.InvariantCulture) + " ft";
            }
            if (meters >= 10000) return (meters / 1000.0).ToString("0", CultureInfo.InvariantCulture) + " km";
            if (meters >= 1000) return (meters / 1000.0).ToString("0.0", CultureInfo.InvariantCulture) + " km";
            return meters.ToString(CultureInfo.InvariantCulture) + " m";
        }

        static string FormatAlt(int meters, string unit)
        {
            if (unit == "mph") return ((int)Math.Round(meters * 3.28084)).ToString(CultureInfo.InvariantCulture) + " ft";
            return meters.ToString(CultureInfo.InvariantCulture) + " m";
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            DrawHudDash(g, drawScale, NormalizeKind(shownKind));
        }

        static readonly Dictionary<string, string> BrandAliases = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            { "benefac", "benefactor" }, { "ubermach", "ubermacht" }, { "dundrear", "dundreary" },
            { "gallivan", "gallivanter" }, { "inverto", "invetero" }
        };

        static readonly Dictionary<string, string> BrandNames = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            { "albany", "Albany" }, { "annis", "Annis" }, { "ascot", "Ascot" }, { "benefactor", "Benefactor" },
            { "bf", "BF" }, { "bombora", "Bombora" }, { "bravado", "Bravado" }, { "brute", "Brute" },
            { "buckingham", "Buckingham" }, { "calder", "Calder" }, { "canis", "Canis" }, { "clarion", "Clarion" },
            { "classique", "Classique" }, { "coil", "Coil" }, { "declasse", "Declasse" }, { "dinka", "Dinka" },
            { "dundreary", "Dundreary" }, { "emperor", "Emperor" }, { "fathom", "Fathom" }, { "gallivanter", "Gallivanter" },
            { "granforma", "Granforma" }, { "grotti", "Grotti" }, { "hvy", "HVY" }, { "imponte", "Imponte" },
            { "invetero", "Invetero" }, { "jobuilt", "JoBuilt" }, { "karin", "Karin" }, { "maibatsu", "Maibatsu" },
            { "mammoth", "Mammoth" }, { "mercan", "Mer-Can" }, { "mtl", "MTL" }, { "nagasaki", "Nagasaki" },
            { "obey", "Obey" }, { "ocelot", "Ocelot" }, { "pegassi", "Pegassi" }, { "pfister", "Pfister" },
            { "piccia", "Piccia" }, { "principe", "Principe" }, { "progen", "Progen" }, { "reynolds", "Reynolds" },
            { "schyster", "Schyster" }, { "seashark", "Seashark" }, { "sirius", "Sirius" }, { "truffade", "Truffade" },
            { "ubermacht", "Ubermacht" }, { "vapid", "Vapid" }, { "western", "Western" }, { "willard", "Willard" }
        };

        static string NormalizeBrandKey(string value)
        {
            if (string.IsNullOrEmpty(value)) return "";
            var sb = new StringBuilder();
            foreach (char c in value)
                if (char.IsLetterOrDigit(c)) sb.Append(char.ToLowerInvariant(c));
            string key = sb.ToString();
            string alias;
            return BrandAliases.TryGetValue(key, out alias) ? alias : key;
        }

        static string BrandLabel(string key)
        {
            string label;
            return BrandNames.TryGetValue(key ?? "", out label) ? label : "";
        }

        Bitmap GetBrandLogo(string key)
        {
            if (string.IsNullOrEmpty(key)) return null;
            if (brandLogoTried.ContainsKey(key))
            {
                Bitmap cached;
                brandLogos.TryGetValue(key, out cached);
                return cached;
            }
            brandLogoTried[key] = true;
            Bitmap loaded = null;
            try
            {
                string dir = SpectreTelemetry.BrandDir;
                if (!string.IsNullOrEmpty(dir))
                {
                    string path = Path.Combine(dir, key + ".png");
                    if (File.Exists(path))
                    {
                        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                        using (var src = Image.FromStream(fs))
                            loaded = new Bitmap(src);
                    }
                }
            }
            catch { loaded = null; }
            brandLogos[key] = loaded;
            return loaded;
        }

        void DrawBrandWatermark(Graphics g, float s)
        {
            string key = NormalizeBrandKey(shownMake);
            if (key == "") return;
            float panelW = Width - 66f * s;
            Bitmap logo = GetBrandLogo(key);
            if (logo != null)
            {
                float maxH = 44f * s;
                float maxW = 96f * s;
                float ratio = Math.Min(maxW / logo.Width, maxH / logo.Height);
                float w = logo.Width * ratio, h = logo.Height * ratio;
                float cx = panelW * 0.5f + 8f * s;
                float cy = Height * 0.5f + 1f * s;
                using (var ia = new ImageAttributes())
                {
                    ColorMatrix cm = new ColorMatrix(new float[][] {
                        new float[] { 1f, 0f, 0f, 0f, 0f },
                        new float[] { 0f, 1f, 0f, 0f, 0f },
                        new float[] { 0f, 0f, 1f, 0f, 0f },
                        new float[] { 0f, 0f, 0f, 0.22f, 0f },
                        new float[] { 0f, 0f, 0f, 0f, 1f }
                    });
                    ia.SetColorMatrix(cm);
                    Rectangle dest = new Rectangle((int)Math.Round(cx - w * 0.5f), (int)Math.Round(cy - h * 0.5f), Math.Max(1, (int)Math.Round(w)), Math.Max(1, (int)Math.Round(h)));
                    g.DrawImage(logo, dest, 0f, 0f, (float)logo.Width, (float)logo.Height, GraphicsUnit.Pixel, ia);
                }
                return;
            }
            string label = BrandLabel(key);
            if (label == "" || brandFont == null) return;
            string text = label.ToUpperInvariant();
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var brush = new SolidBrush(Color.FromArgb(42, 255, 255, 255)))
            {
                SizeF measured = g.MeasureString(text, brandFont, 1000, StringFormat.GenericTypographic);
                float fit = 1f;
                if (measured.Width > panelW - 32f * s) fit = Math.Max(0.45f, (panelW - 32f * s) / measured.Width);
                var st = g.Save();
                try
                {
                    g.TranslateTransform(panelW * 0.5f + 6f * s, Height * 0.5f + 1f * s);
                    g.ScaleTransform(fit, fit);
                    g.DrawString(text, brandFont, brush, new PointF(0f, 0f), sf);
                }
                finally { g.Restore(st); }
            }
        }

        void DrawHudDash(Graphics g, float s, string kind)
        {
            Color panel = Color.FromArgb(32, 32, 44);
            Color teal = Color.FromArgb(34, 232, 205);
            Color text = Color.FromArgb(250, 249, 253);
            Color muted = Color.FromArgb(232, 232, 240);
            float tileW = 66f * s;
            using (var panelBrush = new SolidBrush(panel))
            using (var tealBrush = new SolidBrush(teal))
            using (var textBrush = new SolidBrush(text))
            using (var mutedBrush = new SolidBrush(muted))
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap, Trimming = StringTrimming.EllipsisCharacter })
            {
                g.FillRectangle(panelBrush, 0, 0, Width, Height);
                using (var hi = new SolidBrush(Color.FromArgb(18, 255, 255, 255)))
                {
                    var wmState = g.Save();
                    try
                    {
                        g.SetClip(new RectangleF(1f, 1f, Width - tileW - 2f, Height - 2f));
                        DrawBrandWatermark(g, s);
                    }
                    finally { g.Restore(wmState); }
                    g.FillRectangle(hi, 0, 0, Width - tileW, Math.Max(1f, 1f * s));
                }
                g.FillRectangle(tealBrush, Width - tileW, 0, tileW, Height);
                string unitText = unit == "mph" ? "mph" : "km/h";
                string speedText = (shownValue >= 0 ? shownValue.ToString(CultureInfo.InvariantCulture) : "--") + " " + unitText;
                float textX = 12f * s;
                float textW = Math.Max(20f, Width - tileW - textX - 8f * s);
                float speedW = 0f;
                if (bigFont != null)
                {
                    g.DrawString(speedText, bigFont, textBrush, new RectangleF(textX, 4f * s, textW, 31f * s), sfLeft);
                    speedW = g.MeasureString(speedText, bigFont, 1000, StringFormat.GenericTypographic).Width;
                }
                float iconD = 21f * s;
                float iconGap = 4.5f * s;
                float iconStart = textX + speedW + 12f * s;
                if (speedW > 0f && iconStart + iconD * 3f + iconGap * 2f <= Width - tileW - 3f * s)
                {
                    float iconCy = 19.5f * s;
                    Color engColor = Color.FromArgb(82, 214, 124);
                    if (!shownEngOn) engColor = Color.FromArgb(128, 132, 148);
                    else if (shownEng >= 0 && shownEng < 35) engColor = Color.FromArgb(248, 90, 90);
                    else if (shownEng >= 0 && shownEng < 70) engColor = Color.FromArgb(251, 191, 36);
                    Color fuelColor = Color.FromArgb(82, 214, 124);
                    if (shownFuel < 0) fuelColor = Color.FromArgb(128, 132, 148);
                    else if (shownFuel <= 15) fuelColor = Color.FromArgb(248, 90, 90);
                    else if (shownFuel <= 30) fuelColor = Color.FromArgb(251, 191, 36);
                    Color boostColor = Color.FromArgb(128, 132, 148);
                    if (shownBoost == 2) boostColor = Color.FromArgb(112, 226, 255);
                    else if (shownBoost == 1) boostColor = Color.FromArgb(74, 184, 236);
                    DrawSmallStatusIcon(g, s, "engine", iconStart + iconD * 0.5f, iconCy, iconD, engColor);
                    DrawSmallStatusIcon(g, s, "fuel", iconStart + iconD * 1.5f + iconGap, iconCy, iconD, fuelColor);
                    DrawSmallStatusIcon(g, s, "turbo", iconStart + iconD * 2.5f + iconGap * 2f, iconCy, iconD, boostColor);
                }
                string sub;
                if (kind == "air")
                {
                    sub = "HDG " + HeadingText(shownHdg) + "  \u00B7  ALT " + FormatAlt(shownAlt, unit);
                }
                else if (kind == "boat")
                {
                    sub = "HDG " + HeadingText(shownHdg);
                    if (shownGps >= 0) sub += "  \u00B7  GPS " + FormatGps(shownGps, unit);
                }
                else
                {
                    string gtxt = string.IsNullOrEmpty(shownGear) || shownGear == "-" ? "N" : shownGear;
                    sub = L("Marcia ", "Gear ") + gtxt;
                    if (shownGps >= 0) sub += "  \u00B7  GPS " + FormatGps(shownGps, unit);
                    else sub += "  \u00B7  " + HeadingText(shownHdg);
                }
                if (smallFont != null)
                {
                    g.DrawString(sub, smallFont, mutedBrush, new RectangleF(textX, 34f * s, textW, 22f * s), sfLeft);
                }
                DrawHudIcon(g, s, kind, Width - tileW / 2f, Height / 2f, panel, teal);
                using (var border = new Pen(Color.FromArgb(80, 80, 90), Math.Max(1f, 1.15f * s)))
                {
                    border.Alignment = PenAlignment.Inset;
                    using (var bp = RoundedPath(new Rectangle(0, 0, Width, Height), Math.Max(6, (int)Math.Round(10f * s))))
                    {
                        g.DrawPath(border, bp);
                    }
                }
            }
        }

        void DrawSmallStatusIcon(Graphics g, float s, string kind, float cx, float cy, float d, Color color)
        {
            using (var pen = new Pen(color, Math.Max(1.2f, 2.0f * s)))
            using (var br = new SolidBrush(color))
            {
                pen.StartCap = LineCap.Round;
                pen.EndCap = LineCap.Round;
                pen.LineJoin = LineJoin.Round;
                float r = d / 2f;
                g.DrawEllipse(pen, cx - r, cy - r, d, d);
                if (kind == "engine")
                {
                    // Classic engine silhouette: left pulley ring, block, top cover, exhaust and oil pan.
                    using (var thin = new Pen(color, Math.Max(1.2f, 1.8f * s)))
                    {
                        thin.StartCap = LineCap.Round;
                        thin.EndCap = LineCap.Round;
                        g.DrawEllipse(thin, cx - 7.4f * s, cy - 1.5f * s, 3.4f * s, 3.4f * s);
                    }
                    g.FillRectangle(br, cx - 4.0f * s, cy - 2.3f * s, 7.6f * s, 4.6f * s);
                    g.FillRectangle(br, cx - 1.6f * s, cy - 4.9f * s, 3.6f * s, 2.2f * s);
                    g.FillRectangle(br, cx + 3.6f * s, cy - 1.3f * s, 2.4f * s, 2.5f * s);
                    g.FillRectangle(br, cx - 2.6f * s, cy + 2.7f * s, 4.6f * s, 1.5f * s);
                    using (var cut = new SolidBrush(Color.FromArgb(32, 32, 44)))
                    {
                        g.FillRectangle(cut, cx - 3.1f * s, cy - 1.1f * s, 5.8f * s, 0.8f * s);
                    }
                }
                else if (kind == "fuel")
                {
                    // Fuel pump: tall body, top cap, hose and nozzle on the right.
                    g.FillRectangle(br, cx - 4.4f * s, cy - 4.2f * s, 6.2f * s, 8.6f * s);
                    g.FillRectangle(br, cx - 2.8f * s, cy - 5.8f * s, 3.2f * s, 1.8f * s);
                    g.DrawLines(pen, new PointF[] {
                        new PointF(cx + 2.4f * s, cy - 2.0f * s),
                        new PointF(cx + 5.6f * s, cy - 2.0f * s),
                        new PointF(cx + 5.6f * s, cy + 3.0f * s)
                    });
                }
                else
                {
                    // Boost: bold double upward chevron.
                    using (var chevPen = new Pen(color, Math.Max(1.2f, 2.2f * s)))
                    {
                        chevPen.StartCap = LineCap.Round;
                        chevPen.EndCap = LineCap.Round;
                        chevPen.LineJoin = LineJoin.Round;
                        for (int i = 0; i < 2; i++)
                        {
                            float apexY = cy - 4.0f * s + i * 4.6f * s;
                            g.DrawLines(chevPen, new PointF[] {
                                new PointF(cx - 4.5f * s, apexY + 3.4f * s),
                                new PointF(cx, apexY),
                                new PointF(cx + 4.5f * s, apexY + 3.4f * s)
                            });
                        }
                    }
                }
            }
        }

        void DrawHudIcon(Graphics g, float s, string kind, float cx, float cy, Color ink, Color tile)
        {
            using (var inkBrush = new SolidBrush(ink))
            using (var tileBrush = new SolidBrush(tile))
            {
                if (kind == "car")
                {
                    PointF[] body = {
                        new PointF(cx - 20f * s, cy + 5f * s), new PointF(cx - 20f * s, cy - 1f * s),
                        new PointF(cx - 12f * s, cy - 2f * s), new PointF(cx - 8f * s, cy - 8f * s),
                        new PointF(cx + 4f * s, cy - 8f * s), new PointF(cx + 10f * s, cy - 2f * s),
                        new PointF(cx + 19f * s, cy - 1f * s), new PointF(cx + 20f * s, cy + 3f * s),
                        new PointF(cx + 20f * s, cy + 5f * s)
                    };
                    g.FillPolygon(inkBrush, body);
                    PointF[] win1 = { new PointF(cx - 7f * s, cy - 6f * s), new PointF(cx - 1f * s, cy - 6f * s), new PointF(cx - 1f * s, cy - 2f * s), new PointF(cx - 10f * s, cy - 2f * s) };
                    PointF[] win2 = { new PointF(cx + 1f * s, cy - 6f * s), new PointF(cx + 4f * s, cy - 6f * s), new PointF(cx + 8f * s, cy - 2f * s), new PointF(cx + 1f * s, cy - 2f * s) };
                    g.FillPolygon(tileBrush, win1);
                    g.FillPolygon(tileBrush, win2);
                    float wr = 4.2f * s;
                    g.FillEllipse(inkBrush, cx - 11f * s - wr, cy + 5f * s - wr, wr * 2f, wr * 2f);
                    g.FillEllipse(inkBrush, cx + 11f * s - wr, cy + 5f * s - wr, wr * 2f, wr * 2f);
                    float hr = 1.4f * s;
                    g.FillEllipse(tileBrush, cx - 11f * s - hr, cy + 5f * s - hr, hr * 2f, hr * 2f);
                    g.FillEllipse(tileBrush, cx + 11f * s - hr, cy + 5f * s - hr, hr * 2f, hr * 2f);
                    return;
                }
                if (kind == "air")
                {
                    PointF[] plane = {
                        new PointF(cx + 20f * s, cy), new PointF(cx + 4f * s, cy - 3f * s),
                        new PointF(cx - 2f * s, cy - 13f * s), new PointF(cx - 6f * s, cy - 13f * s),
                        new PointF(cx - 2f * s, cy - 3f * s), new PointF(cx - 12f * s, cy - 3f * s),
                        new PointF(cx - 16f * s, cy - 8f * s), new PointF(cx - 19f * s, cy - 8f * s),
                        new PointF(cx - 16f * s, cy), new PointF(cx - 19f * s, cy + 8f * s),
                        new PointF(cx - 16f * s, cy + 8f * s), new PointF(cx - 12f * s, cy + 3f * s),
                        new PointF(cx - 2f * s, cy + 3f * s), new PointF(cx - 6f * s, cy + 13f * s),
                        new PointF(cx - 2f * s, cy + 13f * s), new PointF(cx + 4f * s, cy + 3f * s)
                    };
                    g.FillPolygon(inkBrush, plane);
                    return;
                }
                if (kind == "boat")
                {
                    PointF[] sail = { new PointF(cx - 1f * s, cy - 14f * s), new PointF(cx - 1f * s, cy - 2f * s), new PointF(cx - 13f * s, cy - 2f * s) };
                    PointF[] sail2 = { new PointF(cx + 2f * s, cy - 11f * s), new PointF(cx + 2f * s, cy - 2f * s), new PointF(cx + 11f * s, cy - 2f * s) };
                    PointF[] hull = { new PointF(cx - 17f * s, cy + 2f * s), new PointF(cx + 17f * s, cy + 2f * s), new PointF(cx + 11f * s, cy + 8f * s), new PointF(cx - 11f * s, cy + 8f * s) };
                    g.FillPolygon(inkBrush, sail);
                    g.FillPolygon(inkBrush, sail2);
                    g.FillPolygon(inkBrush, hull);
                    return;
                }
                using (var pen = new Pen(ink, 3.2f * s))
                {
                    pen.StartCap = LineCap.Round;
                    pen.EndCap = LineCap.Round;
                    pen.LineJoin = LineJoin.Round;
                    if (kind == "jetski")
                    {
                        PointF[] hull = { new PointF(cx - 18f * s, cy + 3f * s), new PointF(cx + 12f * s, cy + 3f * s), new PointF(cx + 9f * s, cy + 8f * s), new PointF(cx - 13f * s, cy + 8f * s) };
                        g.FillPolygon(inkBrush, hull);
                        g.DrawLine(pen, cx + 2f * s, cy - 2f * s, cx + 2f * s, cy - 10f * s);
                        g.DrawLine(pen, cx - 4f * s, cy - 10f * s, cx + 8f * s, cy - 10f * s);
                    }
                    else
                    {
                        float wr = 5.1f * s;
                        g.DrawEllipse(pen, cx - 12f * s - wr, cy + 5f * s - wr, wr * 2f, wr * 2f);
                        g.DrawEllipse(pen, cx + 12f * s - wr, cy + 5f * s - wr, wr * 2f, wr * 2f);
                        float hr = 1.7f * s;
                        g.FillEllipse(tileBrush, cx - 12f * s - hr, cy + 5f * s - hr, hr * 2f, hr * 2f);
                        g.FillEllipse(tileBrush, cx + 12f * s - hr, cy + 5f * s - hr, hr * 2f, hr * 2f);
                        PointF[] body = {
                            new PointF(cx - 9f * s, cy + 2f * s), new PointF(cx - 6f * s, cy - 3f * s),
                            new PointF(cx - 1f * s, cy - 4.5f * s), new PointF(cx + 5f * s, cy - 2f * s),
                            new PointF(cx + 8f * s, cy + 1f * s), new PointF(cx + 4f * s, cy + 4f * s),
                            new PointF(cx - 3f * s, cy + 4f * s)
                        };
                        g.FillPolygon(inkBrush, body);
                        PointF[] screen = {
                            new PointF(cx + 4.5f * s, cy - 1.8f * s), new PointF(cx + 9.5f * s, cy - 4f * s),
                            new PointF(cx + 8f * s, cy - 0.4f * s)
                        };
                        g.FillPolygon(tileBrush, screen);
                        g.DrawLine(pen, cx + 6f * s, cy - 1.5f * s, cx + 12f * s, cy + 5f * s);
                        g.DrawLine(pen, cx + 3.5f * s, cy - 6.5f * s, cx + 10f * s, cy - 6.5f * s);
                        g.DrawLine(pen, cx + 5.5f * s, cy - 2f * s, cx + 4.5f * s, cy - 6.5f * s);
                        g.DrawLine(pen, cx - 11f * s, cy + 0.5f * s, cx - 7f * s, cy + 0.5f * s);
                    }
                }
            }
        }

        void FillPanel(Graphics g, RectangleF rect, int radius, Color accent)
        {
            using (var path = RoundedPath(Rectangle.Round(rect), radius))
            {
                Color top = Color.FromArgb(Math.Min(255, 14 + accent.R / 14), Math.Min(255, 20 + accent.G / 14), Math.Min(255, 34 + accent.B / 14));
                using (var bg = new LinearGradientBrush(rect, top, Color.FromArgb(8, 12, 21), LinearGradientMode.Vertical))
                {
                    g.FillPath(bg, path);
                }
                using (var border = new Pen(Color.FromArgb(110, accent.R, accent.G, accent.B), Math.Max(1f, (float)(1.2 * scale))))
                {
                    g.DrawPath(border, path);
                }
            }
        }

        void DrawCarDash(Graphics g, float s, Color accent)
        {
            FillPanel(g, new RectangleF(0, 0, Width, Height), (int)Math.Max(8, 16 * scale), accent);
            using (var white = new SolidBrush(Color.FromArgb(244, 248, 255)))
            using (var accentBrush = new SolidBrush(accent))
            using (var muted = new SolidBrush(Color.FromArgb(198, 208, 226)))
            using (var faint = new SolidBrush(Color.FromArgb(118, 214, 224, 240)))
            using (var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                // ---- Left column: fuel, engine state, odometer ----
                float lx = 14f * s;
                if (tinyFont != null)
                {
                    g.DrawString(L("BENZINA", "FUEL"), tinyFont, accentBrush, new RectangleF(lx, 9f * s, 90f * s, 12f * s), sfLeft);
                    g.DrawString(L("MOTORE", "ENGINE"), tinyFont, accentBrush, new RectangleF(lx, 37f * s, 90f * s, 12f * s), sfLeft);
                    g.DrawString(L("PERCORSI", "ODO"), tinyFont, accentBrush, new RectangleF(lx, 73f * s, 90f * s, 12f * s), sfLeft);
                }
                RectangleF fuelBar = new RectangleF(lx, 22f * s, 58f * s, 6f * s);
                using (var barBg = new SolidBrush(Color.FromArgb(44, 148, 163, 184)))
                using (var bp = RoundedPath(Rectangle.Round(fuelBar), (int)Math.Max(2, 3 * scale)))
                {
                    g.FillPath(barBg, bp);
                }
                if (shownFuel >= 0)
                {
                    double ff = Math.Min(1.0, Math.Max(0.0, shownFuel / 100.0));
                    if (ff > 0.005)
                    {
                        Color fc = shownFuel <= 15 ? Color.FromArgb(248, 90, 90) : (shownFuel <= 30 ? Color.FromArgb(251, 191, 36) : Color.FromArgb(74, 222, 128));
                        RectangleF fill = new RectangleF(fuelBar.X, fuelBar.Y, (float)(fuelBar.Width * ff), fuelBar.Height);
                        using (var fb = new SolidBrush(fc))
                        using (var fp = RoundedPath(Rectangle.Round(fill), (int)Math.Max(2, 3 * scale)))
                        {
                            g.FillPath(fb, fp);
                        }
                    }
                    if (smallFont != null) g.DrawString(shownFuel.ToString(CultureInfo.InvariantCulture) + "%", smallFont, white, new RectangleF(lx + 62f * s, 17f * s, 36f * s, 16f * s), sfLeft);
                }
                else if (smallFont != null)
                {
                    g.DrawString("--%", smallFont, muted, new RectangleF(lx + 62f * s, 17f * s, 36f * s, 16f * s), sfLeft);
                }
                if (smallFont != null)
                {
                    string engText;
                    Color engColor = Color.FromArgb(226, 234, 246);
                    if (!shownEngOn)
                    {
                        engText = L("SPENTO", "OFF");
                        engColor = Color.FromArgb(150, 160, 178);
                    }
                    else if (shownEng >= 0)
                    {
                        if (shownEng >= 70)
                        {
                            engText = "OK " + shownEng.ToString(CultureInfo.InvariantCulture) + "%";
                        }
                        else if (shownEng >= 35)
                        {
                            engText = L("DANNO ", "DAMAGE ") + shownEng.ToString(CultureInfo.InvariantCulture) + "%";
                            engColor = Color.FromArgb(251, 191, 36);
                        }
                        else
                        {
                            engText = L("CRITICO ", "CRITICAL ") + shownEng.ToString(CultureInfo.InvariantCulture) + "%";
                            engColor = Color.FromArgb(248, 90, 90);
                        }
                    }
                    else
                    {
                        engText = "OK";
                    }
                    using (var eb = new SolidBrush(engColor))
                    {
                        g.DrawString(engText, smallFont, eb, new RectangleF(lx, 50f * s, 94f * s, 16f * s), sfLeft);
                    }
                    double odoKm = shownOdoDeci / 10.0;
                    string odoText = unit == "mph"
                        ? (odoKm * 0.621371).ToString("0.0", CultureInfo.InvariantCulture) + " mi"
                        : odoKm.ToString("0.0", CultureInfo.InvariantCulture) + " km";
                    g.DrawString(odoText, smallFont, white, new RectangleF(lx, 86f * s, 94f * s, 16f * s), sfLeft);
                }

                // ---- Center column: speed, GPS, heading in transparency ----
                string numberText = shownValue >= 0 ? shownValue.ToString(CultureInfo.InvariantCulture) : "0";
                if (bigFont != null)
                {
                    g.DrawString(numberText, bigFont, white, new RectangleF(120f * s, 7f * s, 120f * s, 46f * s), sfCenter);
                }
                if (unitFont != null)
                {
                    g.DrawString(unit == "mph" ? "MPH" : "km/h", unitFont, accentBrush, new RectangleF(140f * s, 49f * s, 80f * s, 17f * s), sfCenter);
                }
                if (smallFont != null)
                {
                    if (shownGps >= 0)
                    {
                        g.DrawString("GPS " + FormatGps(shownGps, unit), smallFont, muted, new RectangleF(118f * s, 69f * s, 124f * s, 16f * s), sfCenter);
                    }
                    g.DrawString(HeadingText(shownHdg), smallFont, faint, new RectangleF(118f * s, 87f * s, 124f * s, 16f * s), sfCenter);
                }

                // ---- Right column: time, temperature, gear, RPM bar ----
                if (tinyFont != null)
                {
                    g.DrawString(L("ORA", "TIME"), tinyFont, accentBrush, new RectangleF(254f * s, 9f * s, 40f * s, 12f * s), sfLeft);
                    g.DrawString("TEMP", tinyFont, accentBrush, new RectangleF(254f * s, 25f * s, 40f * s, 12f * s), sfLeft);
                    g.DrawString("RPM", tinyFont, accentBrush, new RectangleF(298f * s, 42f * s, 48f * s, 12f * s), sfLeft);
                }
                if (headingFont != null)
                {
                    string timeText = string.IsNullOrEmpty(shownTime) ? "--:--" : shownTime;
                    g.DrawString(timeText, headingFont, white, new RectangleF(286f * s, 8f * s, 60f * s, 16f * s), sfRight);
                }
                if (smallFont != null)
                {
                    string tempText = "--";
                    if (shownTempHalf > -180)
                    {
                        if (unit == "mph")
                        {
                            tempText = ((int)Math.Round(shownTempHalf / 2.0 * 9.0 / 5.0 + 32.0)).ToString(CultureInfo.InvariantCulture) + "\u00B0F";
                        }
                        else
                        {
                            tempText = ((int)Math.Round(shownTempHalf / 2.0)).ToString(CultureInfo.InvariantCulture) + "\u00B0C";
                        }
                    }
                    g.DrawString(tempText, smallFont, white, new RectangleF(286f * s, 24f * s, 60f * s, 16f * s), sfRight);
                }
                RectangleF gearRect = new RectangleF(254f * s, 46f * s, 38f * s, 36f * s);
                using (var gBg = new SolidBrush(Color.FromArgb(60, accent.R, accent.G, accent.B)))
                using (var gBorder = new Pen(Color.FromArgb(210, accent.R, accent.G, accent.B), Math.Max(1f, 1.3f * s)))
                using (var gp = RoundedPath(Rectangle.Round(gearRect), (int)Math.Max(4, 8 * scale)))
                {
                    g.FillPath(gBg, gp);
                    g.DrawPath(gBorder, gp);
                }
                if (gearFont != null)
                {
                    g.DrawString(string.IsNullOrEmpty(shownGear) ? "-" : shownGear, gearFont, white, gearRect, sfCenter);
                }
                double maxRpm = 8000.0;
                double frac = Math.Max(0.0, Math.Min(1.0, (double)shownRpm / maxRpm));
                int segs = 8;
                float barX = 298f * s;
                float barW = 48f * s;
                float segStep = barW / segs;
                float segW = Math.Max(2f, segStep - 2f * s);
                float segH = 8f * s;
                float barY = 56f * s;
                int litSegs = (int)Math.Round(frac * segs);
                bool flash = (flashTick % 2) == 0;
                using (var segOff = new SolidBrush(Color.FromArgb(38, 148, 163, 184)))
                using (var segGreen = new SolidBrush(accent))
                using (var segAmber = new SolidBrush(Color.FromArgb(251, 191, 36)))
                using (var segRed = new SolidBrush(Color.FromArgb(248, 90, 90)))
                {
                    for (int i = 0; i < segs; i++)
                    {
                        RectangleF r = new RectangleF(barX + i * segStep, barY, segW, segH);
                        using (var bgp = RoundedPath(Rectangle.Round(r), (int)Math.Max(1, 1.5 * scale)))
                        {
                            g.FillPath(segOff, bgp);
                        }
                        bool on = i < litSegs;
                        if (shownRpm >= 0.94 * maxRpm && i >= segs - 2) on = flash;
                        if (on)
                        {
                            Brush b = segGreen;
                            if (i >= segs - 2) b = segRed;
                            else if (i >= segs - 4) b = segAmber;
                            using (var fp = RoundedPath(Rectangle.Round(r), (int)Math.Max(1, 1.5 * scale)))
                            {
                                g.FillPath(b, fp);
                            }
                        }
                    }
                }
                if (smallFont != null)
                {
                    using (var rpmBrush = new SolidBrush(shownRpm >= 0.86 * maxRpm ? RpmColor(shownRpm, (int)maxRpm, accent) : Color.FromArgb(206, 216, 232)))
                    {
                        g.DrawString(Math.Max(0, shownRpm).ToString(CultureInfo.InvariantCulture), smallFont, rpmBrush, new RectangleF(298f * s, 68f * s, 48f * s, 16f * s), sfRight);
                    }
                }
            }
        }

        void DrawStripDash(Graphics g, float s, Color accent, bool isJetski)
        {
            FillPanel(g, new RectangleF(0, 0, Width, Height), (int)Math.Max(8, 18 * scale), accent);
            string kind = isJetski ? "jetski" : "moto";
            double maxRpm = RpmScaleFor(kind);
            double frac = Math.Max(0.0, Math.Min(1.0, (double)shownRpm / maxRpm));
            int leds = 16;
            int lit = (int)Math.Round(frac * leds);
            bool flash = (flashTick % 2) == 0;
            float startX = 16f * s;
            float span = Width - 32f * s;
            float step = span / leds;
            float ledW = Math.Max(4f, step - 4f * s);
            float ledH = 6f * s;
            float ledY = 12f * s;
            using (var off = new SolidBrush(Color.FromArgb(46, 148, 163, 184)))
            using (var green = new SolidBrush(isJetski ? Color.FromArgb(163, 230, 53) : Color.FromArgb(74, 222, 128)))
            using (var amber = new SolidBrush(Color.FromArgb(251, 191, 36)))
            using (var red = new SolidBrush(Color.FromArgb(248, 113, 113)))
            using (var hot = new SolidBrush(Color.FromArgb(125, 211, 252)))
            {
                for (int i = 0; i < leds; i++)
                {
                    RectangleF r = new RectangleF(startX + i * step, ledY, ledW, ledH);
                    g.FillRectangle(off, r);
                    bool on = i < lit;
                    if (shownRpm >= 0.94 * maxRpm && i >= leds - 2 && !flash) on = false;
                    if (on)
                    {
                        Brush b = green;
                        if (i >= leds - 3) b = (shownRpm >= 0.97 * maxRpm && flash) ? hot : red;
                        else if (i >= leds - 6) b = amber;
                        using (var p = RoundedPath(Rectangle.Round(r), (int)Math.Max(1, 2 * scale)))
                        {
                            g.FillPath(b, p);
                        }
                    }
                }
            }
            RectangleF boxRect = new RectangleF(14f * s, 34f * s, 56f * s, 62f * s);
            using (var boxBg = new SolidBrush(Color.FromArgb(60, accent.R, accent.G, accent.B)))
            using (var boxBorder = new Pen(Color.FromArgb(205, accent.R, accent.G, accent.B), Math.Max(1f, 1.4f * s)))
            using (var bp = RoundedPath(Rectangle.Round(boxRect), (int)Math.Max(5, 12 * scale)))
            {
                g.FillPath(boxBg, bp);
                g.DrawPath(boxBorder, bp);
            }
            using (var white = new SolidBrush(Color.FromArgb(242, 247, 255)))
            using (var accentBrush = new SolidBrush(accent))
            using (var muted = new SolidBrush(Color.FromArgb(198, 208, 226)))
            using (var rpmBrush = new SolidBrush(shownRpm >= 0.86 * maxRpm ? RpmColor(shownRpm, (int)maxRpm, accent) : Color.FromArgb(198, 208, 226)))
            using (var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                if (isJetski)
                {
                    if (badgeFont != null) g.DrawString("JET", badgeFont, white, boxRect, sfCenter);
                }
                else
                {
                    if (gearFont != null) g.DrawString(string.IsNullOrEmpty(shownGear) ? "-" : shownGear, gearFont, white, boxRect, sfCenter);
                }
                if (bigFont != null)
                {
                    string numberText = shownValue >= 0 ? shownValue.ToString(CultureInfo.InvariantCulture) : "0";
                    g.DrawString(numberText, bigFont, white, new RectangleF(80f * s, 26f * s, 102f * s, 52f * s), sfRight);
                }
                if (unitFont != null)
                {
                    string unitText = unit == "mph" ? "MPH" : "km/h";
                    g.DrawString(unitText, unitFont, accentBrush, new RectangleF(184f * s, 50f * s, 46f * s, 24f * s), sfLeft);
                }
                float rowY = 82f * s;
                if (smallFont != null)
                {
                    if (shownGps >= 0)
                    {
                        g.DrawString("GPS " + FormatGps(shownGps, unit), smallFont, muted, new RectangleF(80f * s, rowY, 92f * s, 18f * s), sfLeft);
                    }
                    g.DrawString(Math.Max(0, shownRpm).ToString(CultureInfo.InvariantCulture) + " RPM", smallFont, rpmBrush, new RectangleF(150f * s, rowY, Width - 166f * s, 18f * s), sfRight);
                }
            }
        }

        void DrawBottomRow(Graphics g, float s, Color accent, double maxRpm, float rowY, float barY, float leftX, float rightX)
        {
            float width = rightX - leftX;
            using (var muted = new SolidBrush(Color.FromArgb(198, 208, 226)))
            using (var rpmBrush = new SolidBrush(shownRpm >= 0.86 * maxRpm ? RpmColor(shownRpm, (int)maxRpm, accent) : Color.FromArgb(198, 208, 226)))
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                if (smallFont != null)
                {
                    if (shownGps >= 0)
                    {
                        g.DrawString("GPS " + FormatGps(shownGps, unit), smallFont, muted, new RectangleF(leftX, rowY * s, width * 0.56f, 16f * s), sfLeft);
                    }
                    g.DrawString(Math.Max(0, shownRpm).ToString(CultureInfo.InvariantCulture) + " RPM", smallFont, rpmBrush, new RectangleF(leftX + width * 0.44f, rowY * s, width * 0.56f, 16f * s), sfRight);
                }
            }
            RectangleF barRect = new RectangleF(leftX, barY * s, width, 5f * s);
            using (var barBg = new SolidBrush(Color.FromArgb(44, 148, 163, 184)))
            using (var bp = RoundedPath(Rectangle.Round(barRect), (int)Math.Max(2, 3 * scale)))
            {
                g.FillPath(barBg, bp);
            }
            double frac = Math.Max(0.0, Math.Min(1.0, (double)shownRpm / maxRpm));
            if (frac > 0.002)
            {
                RectangleF fill = new RectangleF(barRect.X, barRect.Y, (float)(barRect.Width * frac), barRect.Height);
                using (var fb = new SolidBrush(RpmColor(shownRpm, (int)maxRpm, accent)))
                using (var fp = RoundedPath(Rectangle.Round(fill), (int)Math.Max(2, 3 * scale)))
                {
                    g.FillPath(fb, fp);
                }
            }
        }

        void DrawAirDash(Graphics g, float s, Color accent)
        {
            FillPanel(g, new RectangleF(0, 0, Width, Height), (int)Math.Max(8, 18 * scale), accent);
            double maxRpm = RpmScaleFor("air");
            using (var white = new SolidBrush(Color.FromArgb(242, 247, 255)))
            using (var accentBrush = new SolidBrush(accent))
            using (var muted = new SolidBrush(Color.FromArgb(198, 208, 226)))
            using (var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                RectangleF badgeRect = new RectangleF(14f * s, 11f * s, 46f * s, 22f * s);
                using (var bbg = new SolidBrush(Color.FromArgb(60, accent.R, accent.G, accent.B)))
                using (var bborder = new Pen(Color.FromArgb(205, accent.R, accent.G, accent.B), Math.Max(1f, 1.3f * s)))
                using (var bp = RoundedPath(Rectangle.Round(badgeRect), (int)Math.Max(4, 7 * scale)))
                {
                    g.FillPath(bbg, bp);
                    g.DrawPath(bborder, bp);
                }
                if (badgeFont != null) g.DrawString("VOL", badgeFont, white, badgeRect, sfCenter);
                if (headingFont != null)
                {
                    g.DrawString("HDG " + HeadingText(shownHdg), headingFont, muted, new RectangleF(110f * s, 11f * s, Width - 124f * s, 22f * s), sfRight);
                }
                string numberText = shownValue >= 0 ? shownValue.ToString(CultureInfo.InvariantCulture) : "0";
                if (bigFont != null) g.DrawString(numberText, bigFont, white, new RectangleF(14f * s, 38f * s, 96f * s, 48f * s), sfRight);
                if (unitFont != null) g.DrawString(unit == "mph" ? "MPH" : "km/h", unitFont, accentBrush, new RectangleF(114f * s, 60f * s, 44f * s, 22f * s), sfLeft);
                if (tinyFont != null) g.DrawString("ALT", tinyFont, accentBrush, new RectangleF(158f * s, 38f * s, Width - 172f * s, 14f * s), sfRight);
                if (altFont != null) g.DrawString(FormatAlt(shownAlt, unit), altFont, white, new RectangleF(146f * s, 52f * s, Width - 160f * s, 28f * s), sfRight);
                DrawBottomRow(g, s, accent, maxRpm, 90f, 109f, 14f * s, Width - 14f * s);
            }
        }

        void DrawBoatDash(Graphics g, float s, Color accent)
        {
            FillPanel(g, new RectangleF(0, 0, Width, Height), (int)Math.Max(8, 18 * scale), accent);
            double maxRpm = RpmScaleFor("boat");
            using (var white = new SolidBrush(Color.FromArgb(242, 247, 255)))
            using (var accentBrush = new SolidBrush(accent))
            using (var muted = new SolidBrush(Color.FromArgb(198, 208, 226)))
            using (var sfCenter = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfRight = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            using (var sfLeft = new StringFormat { Alignment = StringAlignment.Near, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap })
            {
                RectangleF badgeRect = new RectangleF(14f * s, 11f * s, 46f * s, 22f * s);
                using (var bbg = new SolidBrush(Color.FromArgb(60, accent.R, accent.G, accent.B)))
                using (var bborder = new Pen(Color.FromArgb(205, accent.R, accent.G, accent.B), Math.Max(1f, 1.3f * s)))
                using (var bp = RoundedPath(Rectangle.Round(badgeRect), (int)Math.Max(4, 7 * scale)))
                {
                    g.FillPath(bbg, bp);
                    g.DrawPath(bborder, bp);
                }
                if (badgeFont != null) g.DrawString("SEA", badgeFont, white, badgeRect, sfCenter);
                if (headingFont != null)
                {
                    g.DrawString("HDG " + HeadingText(shownHdg), headingFont, muted, new RectangleF(110f * s, 11f * s, Width - 124f * s, 22f * s), sfRight);
                }
                string numberText = shownValue >= 0 ? shownValue.ToString(CultureInfo.InvariantCulture) : "0";
                if (bigFont != null) g.DrawString(numberText, bigFont, white, new RectangleF(14f * s, 36f * s, 96f * s, 48f * s), sfRight);
                if (unitFont != null) g.DrawString(unit == "mph" ? "MPH" : "km/h", unitFont, accentBrush, new RectangleF(114f * s, 58f * s, 44f * s, 22f * s), sfLeft);
                if (compassFont != null)
                {
                    g.DrawString(CompassLetter(shownHdg), compassFont, accentBrush, new RectangleF(154f * s, 36f * s, Width - 168f * s, 26f * s), sfRight);
                }
                if (headingFont != null)
                {
                    int d = ((shownHdg % 360) + 360) % 360;
                    g.DrawString(d.ToString("000", CultureInfo.InvariantCulture) + "\u00B0", headingFont, muted, new RectangleF(154f * s, 62f * s, Width - 168f * s, 16f * s), sfRight);
                }
                DrawBottomRow(g, s, accent, maxRpm, 86f, 103f, 14f * s, Width - 14f * s);
            }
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
    [SpectreTelemetry]::BrandDir = Join-Path $PSScriptRoot 'brands'
    [SpectreTelemetry]::Run($ProcessName, $SettingsPath, $LogPath, $Position, $Scale, [bool]$Extended, $SpeedPath, ($TelemetryEnabled -ne 0), ($Speedometer -ne 0), $SpeedUnit, $Lang)
} catch {
    try { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 's'), $_.Exception.Message) } catch { }
    exit 1
}
