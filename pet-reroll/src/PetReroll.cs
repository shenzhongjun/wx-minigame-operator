using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace PetReroll
{
    static class Program
    {
        [DllImport("user32.dll")]
        static extern bool SetProcessDPIAware();

        [STAThread]
        static void Main(string[] args)
        {
            try { SetProcessDPIAware(); } catch { }
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += (s, e) => LogCrash("UI", e.Exception);
            AppDomain.CurrentDomain.UnhandledException += (s, e) => LogCrash("Domain", e.ExceptionObject as Exception);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            var form = new MainForm();
            bool auto = Array.IndexOf(args, "--auto") >= 0;
            for (int i = 0; i < args.Length - 1; i++)
            {
                int v;
                if (args[i] == "--seg" && int.TryParse(args[i + 1], out v) && v > 0) MainForm.segmentOverride = v;
            }
            if (auto) form.Shown += (s, e) => form.AutoStart();
            Application.Run(form);
        }

        internal static void LogCrash(string src, Exception ex)
        {
            try
            {
                string d = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PetReroll");
                Directory.CreateDirectory(d);
                File.AppendAllText(Path.Combine(d, "crash.log"),
                    DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " [" + src + "] " +
                    (ex == null ? "unknown" : ex.ToString()) + Environment.NewLine);
            }
            catch { }
        }
    }

    public class MainForm : Form
    {
        // 每段运行时长（秒）。跑满自动续下一段，进度不丢。
        // 命令参数 --seg N 可覆盖，仅用于测试短段。
        internal static int segmentOverride = 0;
        static int SegmentSec()
        {
            return segmentOverride > 0 ? segmentOverride : 900;
        }

        readonly string dataDir;
        readonly string runtimeDir;

        Button btnStart, btnStop, btnShots;
        Label lblStatus, lblKeep, lblRounds, lblRate, lblBest, lblPre;
        TextBox txtLog;
        PictureBox picShot;

        Process worker;
        volatile bool running;
        int rounds, light, best;
        string lastShot;
        // 脚本自己打印的退出码（比 Process.ExitCode 可靠：-Command 包装会把退出码改掉）
        int lastScriptExit = -1;

        public MainForm()
        {
            dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PetReroll");
            runtimeDir = Path.Combine(dataDir, "runtime");

            Text = "宠物升星洗练器";
            StartPosition = FormStartPosition.Manual;
            Location = new Point(0, 0);
            ClientSize = new Size(900, 640);
            MinimumSize = new Size(820, 560);
            BackColor = Color.FromArgb(30, 32, 38);
            ForeColor = Color.White;
            Font = new Font("Microsoft YaHei", 10F);

            BuildUi();
            ExtractRuntime();

            // 进度以状态文件为准：脚本 -Quiet 时不逐轮输出，靠这个定时刷新
            var statsTimer = new System.Windows.Forms.Timer { Interval = 1000 };
            statsTimer.Tick += (s, e) => RefreshFromState();
            statsTimer.Start();

            AppendLog("就绪。请把游戏画面停在「宠物 → 宠物培养 → 升星」页，然后点「开始」。");
        }

        void BuildUi()
        {
            btnStart = new Button
            {
                Text = "开始", Left = 16, Top = 14, Width = 110, Height = 38,
                BackColor = Color.FromArgb(46, 139, 87), ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat
            };
            btnStart.Click += (s, e) => StartFlow();

            btnStop = new Button
            {
                Text = "停止", Left = 134, Top = 14, Width = 110, Height = 38, Enabled = false,
                BackColor = Color.FromArgb(150, 50, 50), ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat
            };
            btnStop.Click += (s, e) => StopFlow("已手动停止");

            btnShots = new Button
            {
                Text = "截图文件夹", Left = 752, Top = 14, Width = 132, Height = 38,
                FlatStyle = FlatStyle.Flat, ForeColor = Color.White
            };
            btnShots.Click += (s, e) =>
            {
                string d = Path.Combine(dataDir, "screenshots");
                Directory.CreateDirectory(d);
                try { Process.Start("explorer.exe", d); } catch { }
            };

            lblStatus = new Label
            {
                Text = "未开始", Left = 260, Top = 24, Width = 470, Height = 24,
                ForeColor = Color.FromArgb(200, 200, 200)
            };

            lblKeep = new Label
            {
                Text = "连击 0 / 4", Left = 16, Top = 68, Width = 300, Height = 60,
                Font = new Font("Microsoft YaHei", 26F, FontStyle.Bold),
                ForeColor = Color.FromArgb(90, 200, 255)
            };
            lblRounds = new Label
            {
                Text = "轮数 0", Left = 330, Top = 74, Width = 180, Height = 30,
                Font = new Font("Microsoft YaHei", 13F)
            };
            lblRate = new Label
            {
                Text = "出光率 -", Left = 330, Top = 106, Width = 180, Height = 26,
                ForeColor = Color.FromArgb(180, 180, 180)
            };
            lblBest = new Label
            {
                Text = "最高连击 0", Left = 516, Top = 74, Width = 200, Height = 30,
                Font = new Font("Microsoft YaHei", 13F)
            };
            lblPre = new Label
            {
                Text = "", Left = 516, Top = 106, Width = 368, Height = 26,
                ForeColor = Color.FromArgb(160, 160, 160)
            };

            picShot = new PictureBox
            {
                Left = 16, Top = 146, Width = 868, Height = 196,
                SizeMode = PictureBoxSizeMode.Zoom,
                BorderStyle = BorderStyle.FixedSingle,
                BackColor = Color.FromArgb(20, 20, 24)
            };

            txtLog = new TextBox
            {
                Left = 16, Top = 356, Width = 868, Height = 268,
                Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical,
                BackColor = Color.FromArgb(22, 24, 28), ForeColor = Color.FromArgb(200, 200, 200),
                Font = new Font("Consolas", 9F), BorderStyle = BorderStyle.FixedSingle
            };

            Controls.AddRange(new Control[] {
                btnStart, btnStop, btnShots, lblStatus,
                lblKeep, lblRounds, lblRate, lblBest, lblPre,
                picShot, txtLog
            });
        }

        // 把内嵌的脚本资源释放到 %LOCALAPPDATA%\PetReroll\runtime
        void ExtractRuntime()
        {
            try
            {
                Directory.CreateDirectory(runtimeDir);
                var asm = Assembly.GetExecutingAssembly();
                foreach (var res in asm.GetManifestResourceNames())
                {
                    using (Stream s = asm.GetManifestResourceStream(res))
                    {
                        if (s == null) continue;
                        // 逻辑名形如 assets.btn_auto_off.png / petworker.ps1
                        string rel = res.StartsWith("assets.")
                            ? Path.Combine("assets", res.Substring(7))
                            : res;
                        string dest = Path.Combine(runtimeDir, rel);
                        string dir = Path.GetDirectoryName(dest);
                        if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                        // 每次启动覆盖，保证脚本与 exe 同版本
                        using (var fs = new FileStream(dest, FileMode.Create, FileAccess.Write))
                            s.CopyTo(fs);
                    }
                }
            }
            catch (Exception ex)
            {
                AppendLog("释放运行脚本失败：" + ex.Message);
            }
        }

        ProcessStartInfo MakePsi(string extraArgs)
        {
            string script = Path.Combine(runtimeDir, "petworker.ps1");
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -ExecutionPolicy Bypass -Command \"[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; & '" + script + "' -Pid2 0 " + extraArgs + "\"",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            psi.EnvironmentVariables["PET_REROLL_DATA"] = dataDir;
            return psi;
        }

        bool RunPreflight(out string reason)
        {
            reason = "";
            try
            {
                using (var p = Process.Start(MakePsi("-Preflight")))
                {
                    string output = p.StandardOutput.ReadToEnd();
                    p.WaitForExit(90000);
                    foreach (var raw in output.Split('\n'))
                    {
                        string line = raw.Trim();
                        if (line.Length > 0) AppendLog("[自检] " + line);
                    }
                    if (output.Contains("PF_RESULT=PASS")) return true;
                    var m = Regex.Match(output, @"PF_REASON=(.+)");
                    reason = m.Success ? m.Groups[1].Value.Trim() : "自检未通过，详见日志";
                    return false;
                }
            }
            catch (Exception ex)
            {
                reason = "自检执行失败：" + ex.Message;
                return false;
            }
        }

        public void AutoStart()
        {
            var t = new System.Windows.Forms.Timer { Interval = 1200 };
            t.Tick += (a, b) => { t.Stop(); t.Dispose(); StartFlow(); };
            t.Start();
        }

        void StartFlow()
        {
            if (running) return;
            btnStart.Enabled = false;
            lblStatus.Text = "自检中...";
            AppendLog("==== 开机自检 ====");

            string reason;
            if (!RunPreflight(out reason))
            {
                lblStatus.Text = "自检失败";
                lblPre.Text = "自检未通过";
                MessageBox.Show(this,
                    "自检未通过：\n" + reason +
                    "\n\n请确认：\n1. 游戏画面停在「宠物 → 宠物培养 → 升星」页\n2. 游戏窗口宽度不小于 1000 像素\n3. 系统已安装中文 OCR 语言包",
                    "无法开始", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                btnStart.Enabled = true;
                return;
            }

            lblPre.Text = "自检通过";
            running = true;
            btnStop.Enabled = true;
            StartSegment();
        }

        void StartSegment()
        {
            if (!running) return;
            lastScriptExit = -1;
            lblStatus.Text = "运行中";
            try
            {
                var p = Process.Start(MakePsi("-MaxSec " + SegmentSec() + " -Quiet"));
                worker = p;
                p.OutputDataReceived += (s, e) =>
                {
                    if (e.Data != null) SafeInvoke(() => OnLine(e.Data));
                };
                p.ErrorDataReceived += (s, e) =>
                {
                    if (e.Data != null) SafeInvoke(() => AppendLog("[err] " + e.Data));
                };
                p.EnableRaisingEvents = true;
                p.Exited += (s, e) =>
                {
                    int code = -1;
                    try { code = p.ExitCode; } catch { }
                    SafeInvoke(() => OnWorkerExited(code));
                };
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
            }
            catch (Exception ex)
            {
                StopFlow("启动失败：" + ex.Message);
            }
        }

        void StopFlow(string msg)
        {
            running = false;
            btnStop.Enabled = false;
            btnStart.Enabled = true;
            RequestStop();
            lblStatus.Text = msg;
            AppendLog(msg);
        }

        // 先写停止标志让脚本跑完当前这轮自己退，超时才强杀，避免留半截弹窗
        void RequestStop()
        {
            try { File.WriteAllText(Path.Combine(dataDir, "stop.flag"), "1"); } catch { }
            var p = worker;
            if (p == null) return;
            System.Threading.Tasks.Task.Run(() =>
            {
                try { if (!p.WaitForExit(8000)) p.Kill(); } catch { }
            });
        }

        void OnWorkerExited(int code)
        {
            if (!running) return;
            int effective = lastScriptExit >= 0 ? lastScriptExit : code;
            lastScriptExit = -1;
            if (effective == 0)
            {
                running = false;
                btnStop.Enabled = false;
                btnStart.Enabled = true;
                lblStatus.Text = "完成：已连续 4 次光属性强化";
                ShowLatestShot();
                MessageBox.Show(this,
                    "洗成了！\n已连续 4 次出现「光属性强化」。\n截图已保存到截图文件夹。",
                    "成功", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            if (effective == 2)
            {
                AppendLog("本段跑完，自动继续下一段...");
                StartSegment();
                return;
            }
            running = false;
            btnStop.Enabled = false;
            btnStart.Enabled = true;
            lblStatus.Text = "已停机（退出码 " + effective + "）";
            MessageBox.Show(this,
                "脚本停机，退出码 " + effective + "。\n请查看下方日志里的 STOP 说明。",
                "停机", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }

        void OnLine(string line)
        {
            if (line.StartsWith("ROUND="))
            {
                var m = Regex.Match(line, @"ROUND=(\d+) RESULT=(\w+) raw=\[(.*?)\] keep=(\d+)");
                if (m.Success)
                {
                    rounds = int.Parse(m.Groups[1].Value);
                    int keep = int.Parse(m.Groups[4].Value);
                    if (m.Groups[2].Value == "LIGHT")
                    {
                        if (keep > best) best = keep;
                        AppendLog(line);
                    }
                    UpdateStats(keep);
                    return;
                }
            }
            if (line.StartsWith("SHOT"))
            {
                var m = Regex.Match(line, @"SHOT tag=(\S+) path=(.+)");
                if (m.Success)
                {
                    lastShot = m.Groups[2].Value.Trim();
                    ShowShot(lastShot);
                }
                AppendLog(line);
                return;
            }
            if (line.StartsWith("STOP"))
            {
                lblStatus.Text = "停机：" + line;
                AppendLog(line);
                return;
            }
            if (line.StartsWith("PET_START") || line.StartsWith("PET_END") ||
                line.StartsWith("PET_DONE") || line.StartsWith("WARN"))
            {
                var me = Regex.Match(line, @"PET_END exit=(\d+)");
                if (me.Success) lastScriptExit = int.Parse(me.Groups[1].Value);
                AppendLog(line);
                return;
            }
            AppendLog(line);
        }

        void RefreshFromState()
        {
            try
            {
                string f = Path.Combine(dataDir, "state.json");
                if (!File.Exists(f)) return;
                string json = File.ReadAllText(f);
                var mR = Regex.Match(json, "\"rounds\":(\\d+)");
                var mK = Regex.Match(json, "\"keep\":(\\d+)");
                var mL = Regex.Match(json, "\"light\":(\\d+)");
                if (mR.Success) rounds = int.Parse(mR.Groups[1].Value);
                if (mL.Success) light = int.Parse(mL.Groups[1].Value);
                int k = mK.Success ? int.Parse(mK.Groups[1].Value) : 0;
                if (k > best) best = k;
                UpdateStats(k);
            }
            catch { }
        }

        void UpdateStats(int keep)
        {
            lblKeep.Text = "连击 " + keep + " / 4";
            lblRounds.Text = "轮数 " + rounds;
            lblRate.Text = rounds > 0
                ? "出光率 " + (100.0 * light / rounds).ToString("0.0") + "%"
                : "出光率 -";
            lblBest.Text = "最高连击 " + best;
        }

        void ShowLatestShot()
        {
            try
            {
                string dir = Path.Combine(dataDir, "screenshots");
                if (!Directory.Exists(dir)) return;
                var files = Directory.GetFiles(dir, "*.png");
                if (files.Length == 0) return;
                Array.Sort(files);
                ShowShot(files[files.Length - 1]);
            }
            catch { }
        }

        void ShowShot(string path)
        {
            try
            {
                if (!File.Exists(path)) return;
                using (var tmp = new Bitmap(path)) picShot.Image = new Bitmap(tmp);
            }
            catch { }
        }

        void AppendLog(string s)
        {
            if (txtLog.Lines.Length > 2000)
            {
                var keep = new string[txtLog.Lines.Length - 1000];
                Array.Copy(txtLog.Lines, 1000, keep, 0, keep.Length);
                txtLog.Lines = keep;
            }
            string line = DateTime.Now.ToString("HH:mm:ss") + "  " + s;
            txtLog.AppendText(line + Environment.NewLine);
            try
            {
                string f = Path.Combine(dataDir, "worker.log");
                if (File.Exists(f) && new FileInfo(f).Length > 5 * 1024 * 1024) File.Delete(f);
                File.AppendAllText(f, line + Environment.NewLine);
            }
            catch { }
        }

        void SafeInvoke(Action a)
        {
            if (IsDisposed) return;
            try
            {
                if (InvokeRequired) BeginInvoke(a);
                else a();
            }
            catch { }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            AppendLog("程序关闭，停止运行");
            running = false;
            try { File.WriteAllText(Path.Combine(dataDir, "stop.flag"), "1"); } catch { }
            var p = worker;
            if (p != null)
            {
                try { if (!p.WaitForExit(4000)) p.Kill(); } catch { }
            }
            base.OnFormClosing(e);
        }
    }
}
