param(
    [string]$ProcessName = 'larp'
)
$ErrorActionPreference = 'SilentlyContinue'
$log = Join-Path $env:TEMP 'spectre-telemetry.log'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$source = @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Text;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

public class SpectreTelemetry
{
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    const int WM_HOTKEY = 0x0312;
    const uint VK_F8 = 0x77;

    public static void Run(string procName)
    {
        bool created;
        using (var mutex = new Mutex(true, "Local\\SpectreTelemetryVI", out created))
        {
            if (!created) return;
            var thread = new Thread(() =>
            {
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new Overlay(procName));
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
        readonly System.Windows.Forms.Timer timer;
        readonly Font font;
        PerformanceCounter cpu;
        Process game;
        string text = "FPS --  |  GPU --  |  CPU --  |  VRAM --  |  RAM --";
        int miss;
        int seen;
        int hotkey;

        public Overlay(string procName)
        {
            this.procName = procName;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            BackColor = Color.Black;
            TransparencyKey = Color.Black;
            DoubleBuffered = true;
            Width = 1100;
            Height = 42;
            font = new Font("Segoe UI", 12f, FontStyle.Bold, GraphicsUnit.Point);
            var screen = Screen.PrimaryScreen;
            Left = screen.Bounds.Left + (screen.Bounds.Width - Width) / 2;
            Top = screen.Bounds.Top + 26;
            try { cpu = new PerformanceCounter("Processor", "% Processor Time", "_Total", true); cpu.NextValue(); } catch { cpu = null; }
            timer = new System.Windows.Forms.Timer();
            timer.Interval = 1000;
            timer.Tick += (s, e) => { UpdateText(); Invalidate(); };
            timer.Start();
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
            try { if (cpu != null) cpu.Dispose(); } catch { }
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
            if (game == null || game.HasExited) game = FindGame();
            if (game == null)
            {
                int limit = seen == 0 ? 120 : 5;
                if (++miss > limit) { Close(); return; }
                return;
            }
            miss = 0;
            seen++;
            double fps = 0, ms = 0;
            try
            {
                var title = game.MainWindowTitle ?? "";
                var mf = Regex.Match(title, @"(\d+(?:\.\d+)?)\s*fps", RegexOptions.IgnoreCase);
                if (mf.Success) double.TryParse(mf.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out fps);
                var mm = Regex.Match(title, @"([\d.]+)\s*ms/frame", RegexOptions.IgnoreCase);
                if (mm.Success) double.TryParse(mm.Groups[1].Value, NumberStyles.Float, CultureInfo.InvariantCulture, out ms);
            }
            catch { }
            double cpuVal = 0;
            try { if (cpu != null) cpuVal = cpu.NextValue(); } catch { }
            double gpu = GpuUsage();
            double vram = VramUsed(game.Id);
            double ram = 0;
            try { ram = game.WorkingSet64 / 1073741824.0; } catch { }
            string fpsText = fps > 0 ? fps.ToString("0", CultureInfo.InvariantCulture) : "--";
            string msText = ms > 0 ? " (" + ms.ToString("0.0", CultureInfo.InvariantCulture) + "ms)" : "";
            text = string.Format(CultureInfo.InvariantCulture,
                "FPS {0}{1}   |   GPU {2}%   |   CPU {3}%   |   VRAM {4:0.0}G   |   RAM {5:0.0}G",
                fpsText, msText, gpu.ToString("0", CultureInfo.InvariantCulture), cpuVal.ToString("0", CultureInfo.InvariantCulture), vram, ram);
        }

        Process FindGame()
        {
            try
            {
                var ps = Process.GetProcessesByName(procName);
                if (ps.Length == 0) return null;
                foreach (var p in ps) { try { if (p.MainWindowHandle != IntPtr.Zero) return p; } catch { } }
                return ps[0];
            }
            catch { return null; }
        }

        double GpuUsage()
        {
            try
            {
                var cat = new PerformanceCounterCategory("GPU Engine");
                double sum = 0;
                foreach (var n in cat.GetInstanceNames())
                {
                    if (n.IndexOf("engtype_3D", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    try { using (var pc = new PerformanceCounter("GPU Engine", "Utilization Percentage", n, true)) sum += pc.NextValue(); } catch { }
                }
                if (sum > 100) sum = 100;
                return sum;
            }
            catch { return 0; }
        }

        double VramUsed(int pid)
        {
            try
            {
                var cat = new PerformanceCounterCategory("GPU Process Memory");
                double sum = 0;
                string prefix = "pid_" + pid.ToString(CultureInfo.InvariantCulture) + "_";
                foreach (var n in cat.GetInstanceNames())
                {
                    if (!n.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) continue;
                    try { using (var pc = new PerformanceCounter("GPU Process Memory", "Dedicated Usage", n, true)) sum += pc.NextValue(); } catch { }
                }
                if (sum > 0) return sum / 1073741824.0;
            }
            catch { }
            try
            {
                var cat = new PerformanceCounterCategory("GPU Adapter Memory");
                double sum = 0;
                foreach (var n in cat.GetInstanceNames())
                {
                    try { using (var pc = new PerformanceCounter("GPU Adapter Memory", "Dedicated Usage", n, true)) sum += pc.NextValue(); } catch { }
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
        Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies 'System.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll'
    }
    [SpectreTelemetry]::Run($ProcessName)
} catch {
    try { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 's'), $_.Exception.Message) } catch { }
    exit 1
}
