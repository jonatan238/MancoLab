// MancoLab.exe - lanzador. Contiene la aplicación completa como recursos incrustados,
// la extrae a %LOCALAPPDATA%\MancoLab\app\<versión> y la ejecuta sin ventana de consola.
// 2.10: muestra una pantalla de carga al instante mientras PowerShell arranca. MancoLab le va
// contando en qué paso está (memoria compartida «Local\MancoLab.Splash») y la cierra al mostrarse.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("MancoLab")]
[assembly: AssemblyProduct("MancoLab")]
[assembly: AssemblyDescription("Optimizador de FPS e input lag para gamers")]
[assembly: AssemblyCompany("MancoLab")]
[assembly: AssemblyCopyright("MancoLab")]
[assembly: AssemblyVersion("2.3.0.0")]
[assembly: AssemblyFileVersion("2.3.0.0")]

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string version;
            using (Stream s = asm.GetManifestResourceStream("payload.version"))
            using (StreamReader r = new StreamReader(s)) { version = r.ReadToEnd().Trim(); }

            bool minimized = false;
            string extra = "";
            foreach (string a in args)
            {
                if (a.Equals("-minimized", StringComparison.OrdinalIgnoreCase) || a.Equals("/minimized", StringComparison.OrdinalIgnoreCase)) { extra += " -Minimized"; minimized = true; }
            }

            // la pantalla de carga aparece antes de extraer nada (la primera vez tras actualizar tarda más)
            Splash splash = null;
            MemoryMappedFile mmf = null;
            if (!minimized)
            {
                try
                {
                    mmf = MemoryMappedFile.CreateOrOpen(@"Local\MancoLab.Splash", 512);
                    Splash.Write(mmf, "4|Preparando MancoLab…");
                    Application.EnableVisualStyles();
                    splash = new Splash(asm, version, mmf);
                    splash.Show();
                    Application.DoEvents();
                }
                catch { splash = null; }
            }

            string baseDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MancoLab");
            string dir = Path.Combine(Path.Combine(baseDir, "app"), version);
            string entry = Path.Combine(dir, "MancoLab.ps1");
            if (!File.Exists(Path.Combine(dir, ".ok")))
            {
                if (mmf != null) Splash.Write(mmf, "6|Instalando la versión nueva…");
                foreach (string name in asm.GetManifestResourceNames())
                {
                    if (!name.StartsWith("app/")) continue;
                    string target = Path.Combine(dir, name.Substring(4).Replace('/', Path.DirectorySeparatorChar));
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    using (Stream src = asm.GetManifestResourceStream(name))
                    using (FileStream dst = File.Create(target)) { src.CopyTo(dst); }
                    if (splash != null) Application.DoEvents();
                }
                File.WriteAllText(Path.Combine(dir, ".ok"), version);
                // limpiar versiones anteriores
                try
                {
                    foreach (string old in Directory.GetDirectories(Path.Combine(baseDir, "app")))
                        if (!string.Equals(Path.GetFileName(old), version, StringComparison.OrdinalIgnoreCase)) Directory.Delete(old, true);
                }
                catch { }
            }

            if (mmf != null) Splash.Write(mmf, "10|Iniciando el motor…");
            string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            ProcessStartInfo psi = new ProcessStartInfo(ps, "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + entry + "\"" + extra);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = dir;
            psi.EnvironmentVariables["MANCOLAB_EXE"] = Application.ExecutablePath;
            if (splash != null) psi.EnvironmentVariables["MANCOLAB_SPLASH"] = "1";
            // la ventana de MancoLab (otro proceso) puede ponerse al frente al cerrar la pantalla de carga
            NativeDrag.AllowForeground();
            Process proc = Process.Start(psi);

            if (splash != null)
            {
                // se cierra cuando MancoLab escribe «100|…», si PowerShell termina (error) o a los 60 s
                splash.Watch(proc);
                Application.Run(splash);
            }
            if (mmf != null) mmf.Dispose();
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("No se pudo iniciar MancoLab:\n" + ex.Message, "MancoLab", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}

class Splash : Form
{
    readonly MemoryMappedFile mmf;
    readonly Image logo;
    readonly string ver;
    readonly Timer timer = new Timer();
    readonly Stopwatch clock = Stopwatch.StartNew();
    readonly float k;
    Process proc;
    string status = "Preparando MancoLab…";
    double target = 4, shown = 0;
    double fade = 0;      // 0..1 al aparecer y al irse
    bool closing;

    public static void Write(MemoryMappedFile m, string s)
    {
        try
        {
            byte[] b = Encoding.UTF8.GetBytes(s + "\0");
            using (MemoryMappedViewStream v = m.CreateViewStream(0, 512)) { v.Write(b, 0, Math.Min(b.Length, 511)); }
        }
        catch { }
    }

    static string Read(MemoryMappedFile m)
    {
        try
        {
            byte[] b = new byte[512];
            using (MemoryMappedViewStream v = m.CreateViewStream(0, 512)) { v.Read(b, 0, 512); }
            int n = Array.IndexOf(b, (byte)0); if (n < 0) n = 512;
            return Encoding.UTF8.GetString(b, 0, n);
        }
        catch { return ""; }
    }

    public Splash(Assembly asm, string version, MemoryMappedFile m)
    {
        mmf = m;
        ver = "v" + version.Split('-')[0];
        try { using (Stream s = asm.GetManifestResourceStream("splash.png")) { if (s != null) logo = new Bitmap(Image.FromStream(s)); } } catch { }
        try { using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) { k = g.DpiX / 96f; } } catch { k = 1f; }
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ShowInTaskbar = true;
        TopMost = true;   // queda encima de la ventana de MancoLab hasta que el Inicio está dibujado
        Text = "MancoLab";
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        AutoScaleMode = AutoScaleMode.None;
        ClientSize = new Size((int)(440 * k), (int)(270 * k));
        BackColor = Color.FromArgb(9, 12, 20);
        Opacity = 0;
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true);
        using (GraphicsPath gp = Round(new RectangleF(0, 0, ClientSize.Width, ClientSize.Height), 18 * k)) { Region = new Region(gp); }
        timer.Interval = 16;
        timer.Tick += OnTick;
        timer.Start();
    }

    public void Watch(Process p) { proc = p; }

    void OnTick(object sender, EventArgs e)
    {
        string s = Read(mmf);
        int bar = s.IndexOf('|');
        if (bar > 0)
        {
            double p;
            if (double.TryParse(s.Substring(0, bar), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out p)) target = Math.Max(target, p);
            string t = s.Substring(bar + 1); if (t.Length > 0) status = t;
        }
        // mientras PowerShell arranca no llegan mensajes: la barra avanza sola, despacio, hasta el 30 %
        if (target < 30) target = Math.Min(30, target + 0.06);
        shown += (target - shown) * 0.12;
        bool exited = false; try { exited = proc != null && proc.HasExited; } catch { }
        if (!closing && (target >= 100 || exited || clock.Elapsed.TotalSeconds > 60)) closing = true;
        if (closing) { fade -= 0.12; if (fade <= 0) { timer.Stop(); Close(); return; } }
        else if (fade < 1) fade = Math.Min(1, fade + 0.1);
        Opacity = fade;
        Invalidate();
    }

    static GraphicsPath Round(RectangleF r, float rad)
    {
        GraphicsPath gp = new GraphicsPath(); float d = rad * 2;
        gp.AddArc(r.X, r.Y, d, d, 180, 90); gp.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        gp.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); gp.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        gp.CloseFigure(); return gp;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        float W = ClientSize.Width, H = ClientSize.Height;
        double t = clock.Elapsed.TotalSeconds;

        // fondo con luces suaves azul/cian que respiran (como el ambiente de MancoLab)
        using (LinearGradientBrush bg = new LinearGradientBrush(new RectangleF(0, 0, W, H), Color.FromArgb(16, 22, 38), Color.FromArgb(6, 8, 14), 70f)) g.FillRectangle(bg, 0, 0, W, H);
        Glow(g, W * 0.18f + (float)Math.Sin(t * 0.8) * 14 * k, H * 0.12f, 200 * k, Color.FromArgb(80, 46, 107, 255));
        Glow(g, W * 0.88f, H * 0.95f + (float)Math.Cos(t * 0.7) * 10 * k, 180 * k, Color.FromArgb(60, 34, 211, 238));
        using (GraphicsPath gp = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 18 * k))
        using (Pen border = new Pen(Color.FromArgb(40, 255, 255, 255), 1)) g.DrawPath(border, gp);

        // logo con un leve «latido»
        float pulse = 1f + 0.025f * (float)Math.Sin(t * 3.2);
        float ls = 76 * k * pulse, lx = (W - ls) / 2, ly = 40 * k + (76 * k - ls) / 2;
        if (logo != null) g.DrawImage(logo, lx, ly, ls, ls);

        // título MancoLab
        using (Font f = new Font("Segoe UI Semibold", 20f * k, FontStyle.Regular, GraphicsUnit.Pixel))
        using (Font fl = new Font("Segoe UI Light", 20f * k, FontStyle.Regular, GraphicsUnit.Pixel))
        {
            StringFormat tf = StringFormat.GenericTypographic;
            SizeF a = g.MeasureString("Manco", f, 1000, tf), b = g.MeasureString("Lab", fl, 1000, tf);
            float gap = -3 * k;   // «Lab» pegado a «Manco», como en el logo de la app
            float tx = (W - a.Width - b.Width - gap) / 2, ty = 40 * k + 76 * k + 12 * k;
            using (SolidBrush w = new SolidBrush(Color.FromArgb(240, 244, 255))) g.DrawString("Manco", f, w, tx, ty, tf);
            using (SolidBrush w2 = new SolidBrush(Color.FromArgb(160, 185, 230))) g.DrawString("Lab", fl, w2, tx + a.Width + gap, ty, tf);
        }

        // barra de progreso con un brillo que la recorre
        float bw = 260 * k, bh = 5 * k, bx = (W - bw) / 2, by = H - 64 * k;
        using (GraphicsPath track = Round(new RectangleF(bx, by, bw, bh), bh / 2))
        using (SolidBrush tb = new SolidBrush(Color.FromArgb(34, 255, 255, 255))) g.FillPath(tb, track);
        float fw = (float)Math.Max(bh, bw * Math.Min(1, shown / 100));
        using (GraphicsPath fill = Round(new RectangleF(bx, by, fw, bh), bh / 2))
        using (LinearGradientBrush fb = new LinearGradientBrush(new RectangleF(bx, by, bw, bh), Color.FromArgb(77, 141, 255), Color.FromArgb(34, 211, 238), 0f))
        {
            g.FillPath(fb, fill);
            float sx = bx + (float)((t * 0.9) % 1.4 - 0.2) * fw;
            RectangleF sr = new RectangleF(sx - 30 * k, by, 60 * k, bh);
            using (LinearGradientBrush sh = new LinearGradientBrush(sr, Color.White, Color.White, 0f))
            {
                ColorBlend cb = new ColorBlend(3);
                cb.Colors = new Color[] { Color.FromArgb(0, 255, 255, 255), Color.FromArgb(150, 255, 255, 255), Color.FromArgb(0, 255, 255, 255) };
                cb.Positions = new float[] { 0f, 0.5f, 1f };
                sh.InterpolationColors = cb;
                Region old = g.Clip; g.SetClip(fill); g.FillRectangle(sh, sr); g.Clip = old;
            }
        }

        // qué está haciendo + versión y porcentaje
        using (Font fs = new Font("Segoe UI", 12.5f * k, FontStyle.Regular, GraphicsUnit.Pixel))
        using (SolidBrush sb = new SolidBrush(Color.FromArgb(155, 170, 200)))
        {
            StringFormat c = new StringFormat(); c.Alignment = StringAlignment.Center;
            g.DrawString(status, fs, sb, new RectangleF(0, by + 14 * k, W, 22 * k), c);
        }
        using (Font fv = new Font("Segoe UI", 11f * k, FontStyle.Regular, GraphicsUnit.Pixel))
        using (SolidBrush vb = new SolidBrush(Color.FromArgb(85, 100, 130)))
        {
            g.DrawString(ver, fv, vb, 16 * k, H - 26 * k);
            string pct = ((int)Math.Round(shown)).ToString() + " %";
            SizeF ps = g.MeasureString(pct, fv);
            g.DrawString(pct, fv, vb, W - ps.Width - 16 * k, H - 26 * k);
        }
    }

    static void Glow(Graphics g, float cx, float cy, float r, Color c)
    {
        using (GraphicsPath gp = new GraphicsPath())
        {
            gp.AddEllipse(cx - r, cy - r, r * 2, r * 2);
            using (PathGradientBrush pb = new PathGradientBrush(gp))
            {
                pb.CenterColor = c; pb.SurroundColors = new Color[] { Color.FromArgb(0, c) };
                g.FillPath(pb, gp);
            }
        }
    }

    // arrastrar la pantalla de carga con el mouse
    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left) NativeDrag.Release(Handle);
    }
}

static class NativeDrag
{
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool ReleaseCapture();
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
    public static void Release(IntPtr h) { ReleaseCapture(); SendMessage(h, 0xA1, (IntPtr)2, IntPtr.Zero); }
    public static void AllowForeground() { try { AllowSetForegroundWindow(-1); } catch { } }
}
