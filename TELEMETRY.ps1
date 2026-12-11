param(
    [string]$ProcessName = 'larp',
    [string]$SettingsPath = '',
    [string]$LogPath = '',
    [string]$Position = 'top-center',
    [double]$Scale = 1.0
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

    public static void Run(string procName, string settingsPath, string logPath, string position, double scale)
    {
        bool created;
        using (var mutex = new Mutex(true, "Local\\SpectreTelemetryVI", out created))
        {
            if (!created) return;
            var thread = new Thread(() =>
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new Overlay(procName, settingsPath, logPath, position, scale));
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
        string text = "FPS --  |  GPU --  |  CPU --  |  VRAM --  |  RAM --";
        int miss;
        int seen;
        int hotkey;

        public Overlay(string procName, string settingsPath, string logPath, string position, double scale)
        {
            this.procName = procName;
            this.settingsPath = settingsPath;
            this.logPath = logPath;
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
            Width = (int)(1200 * scale);
            Height = (int)(42 * scale);
            if (font != null) { try { font.Dispose(); } catch { } }
            font = new Font("Segoe UI", (float)(12f * scale), FontStyle.Bold, GraphicsUnit.Point);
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
            try { hotkey = RegisterHotKey(Handle, 1, 0, VK_F8) ? 1 : 0; } catch { hotkey = 0; }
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
                Visible = !Visible;
                if (Visible) { UpdateText(); Invalidate(); }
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
            text = string.Format(CultureInfo.InvariantCulture,
                "FPS {0}{1}   |   GPU {2}%   |   CPU {3}%   |   VRAM {4:0.0}G   |   RAM {5:0.0}G   |   FG {6}",
                fpsText, msText, gpu.ToString("0", CultureInfo.InvariantCulture), cpuVal.ToString("0", CultureInfo.InvariantCulture), vram, ram, FgStatus());
            if (DebugOn) { try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "spectre-telemetry-text.log"), DateTime.Now.ToString("HH:mm:ss") + " " + text + Environment.NewLine); } catch { } }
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
            var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap };
            using (var shadow = new SolidBrush(Color.FromArgb(235, 0, 0, 0)))
            using (var white = new SolidBrush(Color.White))
            {
                var r = ClientRectangle;
                var rs = new Rectangle(r.X + 2, r.Y + 2, r.Width, r.Height);
                e.Graphics.DrawString(text, font, shadow, rs, sf);
                e.Graphics.DrawString(text, font, white, r, sf);
            }
            sf.Dispose();
        }
    }
}
'@

try {
    if (-not ('SpectreTelemetry' -as [type])) {
        Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies 'System.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll', 'System.Management.dll'
    }
    [SpectreTelemetry]::Run($ProcessName, $SettingsPath, $LogPath, $Position, $Scale)
} catch {
    try { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 's'), $_.Exception.Message) } catch { }
    exit 1
}
