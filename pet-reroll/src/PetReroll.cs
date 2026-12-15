using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace PetReroll
{
    static class Program
    {
        [DllImport("user32.dll")]
        static extern bool SetProcessDPIAware();

        // 单实例锁：双开会各自起 worker 抢鼠标、共写同一个 state.json，必须拦住
        static Mutex singleInstance;

        [STAThread]
        static void Main(string[] args)
        {
            try { SetProcessDPIAware(); } catch { }
            bool createdNew;
            singleInstance = new Mutex(true, "PetReroll.SingleInstance", out createdNew);
            if (!createdNew)
            {
                MessageBox.Show("宠物升星洗练器已经在运行，请勿重复打开。\n\n如果找不到窗口，请用 Alt+Tab 切回或看任务栏。",
                    "已在运行", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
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
                if (args[i] == "--attr") { MainForm.defaultAttr = args[i + 1]; MainForm.attrGiven = true; }
                if (args[i] == "--demo-success" && int.TryParse(args[i + 1], out v) && v > 0) MainForm.demoSuccess = v;
            }
            if (auto) form.Shown += (s, e) => form.AutoStart();
            if (MainForm.demoSuccess > 0) form.Shown += (s, e) => form.ShowDemoSuccess();
            MainForm.autoMode = auto;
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

    // 免费版试用限制：每台电脑最多洗成 3 只宠物。
    // 许可数据两份互证：%LOCALAPPDATA%\PetReroll\license.dat 与 HKCU\Software\PetReroll\License。
    // 密钥由本机 MachineGuid + 内置盐派生，离线校验。任一份缺失、签名不对或两份不一致 → 锁定，
    // 不做「归零」处理，避免删文件就成了白嫖入口。两份都被清空时按首次运行处理（无法与全新安装区分）。
    static class License
    {
        internal const int MaxPets = 3;
        const string Salt = "PetReroll-free-2026-11-25-a7f3c9";
        const string RegSubKey = @"Software\PetReroll";
        const string RegValueName = "License";
        static readonly string DataDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PetReroll");
        static string FilePath { get { return Path.Combine(DataDir, "license.dat"); } }

        internal static int Used { get; private set; }
        internal static int Seq { get; private set; }
        internal static bool Locked { get; private set; }
        internal static string LockReason { get; private set; }

        static byte[] Key()
        {
            string guid = "";
            try
            {
                object v = Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography", "MachineGuid", "");
                guid = v == null ? "" : v.ToString();
            }
            catch { }
            using (var sha = SHA256.Create())
                return sha.ComputeHash(Encoding.UTF8.GetBytes("PetReroll|" + guid + "|" + Salt));
        }

        static string Sign(string payload)
        {
            using (var h = new HMACSHA256(Key()))
                return Convert.ToBase64String(h.ComputeHash(Encoding.UTF8.GetBytes(payload)));
        }

        static string Serialize(int used, int seq)
        {
            string payload = "v=1|used=" + used + "|seq=" + seq + "|t=" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
            return payload + "|sig=" + Sign(payload);
        }

        static bool TryParse(string text, out int used, out int seq)
        {
            used = 0;
            seq = 0;
            if (string.IsNullOrEmpty(text)) return false;
            string[] p = text.Trim().Split('|');
            if (p.Length != 5) return false;
            if (!p[1].StartsWith("used=") || !p[2].StartsWith("seq=") || !p[4].StartsWith("sig=")) return false;
            if (!int.TryParse(p[1].Substring(5), out used)) return false;
            if (!int.TryParse(p[2].Substring(4), out seq)) return false;
            string payload = string.Join("|", p, 0, 4);
            return p[4] == "sig=" + Sign(payload);
        }

        internal static void Load()
        {
            Used = 0;
            Seq = 0;
            Locked = false;
            LockReason = "";
            string fileText = null;
            bool fileExists = false;
            try
            {
                if (File.Exists(FilePath)) { fileText = File.ReadAllText(FilePath); fileExists = true; }
            }
            catch { fileExists = true; }   // 文件在但读不出，按损坏处理
            string regText = null;
            bool regExists = false;
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(RegSubKey))
                {
                    if (k != null)
                    {
                        object v = k.GetValue(RegValueName);
                        if (v != null) { regText = v.ToString(); regExists = true; }
                    }
                }
            }
            catch { }

            if (!fileExists && !regExists) return;   // 首次运行：从头开始
            if (!fileExists || !regExists)
            {
                Lock(fileExists ? "注册表中的许可记录被删除" : "许可文件被删除");
                return;
            }
            int u1, s1, u2, s2;
            if (!TryParse(fileText, out u1, out s1)) { Lock("许可文件校验失败（内容被修改）"); return; }
            if (!TryParse(regText, out u2, out s2)) { Lock("注册表许可校验失败（内容被修改）"); return; }
            if (u1 != u2 || s1 != s2) { Lock("两份许可数据不一致（疑似回滚或篡改）"); return; }
            if (u1 < 0 || s1 < 0 || s1 < u1) { Lock("许可数据异常"); return; }
            Used = u1;
            Seq = s1;
        }

        // 洗成一只 → used+1。两份都写成功才算落地；失败也要在内存里记上，避免本次运行被反复利用。
        internal static bool Consume(out string error)
        {
            error = "";
            if (Locked) { error = "许可已锁定：" + LockReason; return false; }
            int used = Used + 1, seq = Seq + 1;
            string data = Serialize(used, seq);
            bool fileOk = false, regOk = false;
            try
            {
                Directory.CreateDirectory(DataDir);
                File.WriteAllText(FilePath, data, new UTF8Encoding(false));
                fileOk = true;
            }
            catch (Exception ex) { error = "写入许可文件失败：" + ex.Message; }
            try
            {
                using (var k = Registry.CurrentUser.CreateSubKey(RegSubKey))
                {
                    k.SetValue(RegValueName, data, RegistryValueKind.String);
                    regOk = true;
                }
            }
            catch (Exception ex) { if (error.Length == 0) error = "写入注册表失败：" + ex.Message; }
            Used = used;
            Seq = seq;
            return fileOk && regOk;
        }

        static void Lock(string reason)
        {
            Locked = true;
            LockReason = reason;
            Used = 0;
        }
    }

    public class MainForm : Form
    {
        // 每段运行时长（秒）。跑满自动续下一段，进度不丢。
        // 命令参数 --seg N 可覆盖，仅用于测试短段。
        internal static int segmentOverride = 0;
        // 目标属性：默认火（用户 2026-11-22 定）；进程参数用 ASCII 键，界面显示中文
        internal static string defaultAttr = "fire";
        // 命令行是否显式给了 --attr；没给时界面按 state.json 上次的目标属性选，接着上次接着洗
        internal static bool attrGiven = false;
        // --auto 启动时跳过开始前确认弹窗
        internal static bool autoMode = false;
        static readonly string[] AttrKeys = { "fire", "light", "ice", "dark" };
        static readonly string[] AttrNames = { "火", "光", "冰", "暗" };
        static int SegmentSec()
        {
            return segmentOverride > 0 ? segmentOverride : 900;
        }

        readonly string dataDir;
        readonly string runtimeDir;

        Button btnToggle, btnQrGuild, btnQrAuthor;
        ComboBox cboAttr;
        Label lblStatus, lblKeep, lblRounds, lblExpect, lblCum, lblRate, lblBest, lblBrand, lblCredit, lblShotHint, lblResult;
        TextBox txtLog, txtGuide;
        PictureBox picShot;

        Process worker;
        volatile bool running;
        int rounds, hits, attempt, best;
        // 开发演示：--demo-success N 直接把界面摆成「洗成 N 轮」的结果，不启动 worker、不扣次数、不写状态
        internal static int demoSuccess = 0;
        System.Windows.Forms.Timer statsTimer;
        // 本次洗炼的最终轮数（从 PET_DONE 解析，成功成绩单用）
        int lastAttempt = -1;
        // 累计成功率缓存：本次轮数没变就不重算 DP
        int cumAttempt = -1;
        double cumProb;
        string lastShot;
        // 脚本自己打印的退出码（比 Process.ExitCode 可靠：-Command 包装会把退出码改掉）
        int lastScriptExit = -1;

        // 全局热键：紧急停止（窗口不必在前台，游戏占着鼠标也能按），固定 Ctrl+Shift+F12
        [DllImport("user32.dll")]
        static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
        [DllImport("user32.dll")]
        static extern bool UnregisterHotKey(IntPtr hWnd, int id);
        const int WM_HOTKEY = 0x0312;
        const int HotkeyId = 0x5A17;
        const uint ModAlt = 0x0001, ModCtrl = 0x0002, ModShift = 0x0004, ModNoRepeat = 0x4000;
        const uint HotkeyMods = ModCtrl | ModShift | ModNoRepeat;
        const uint HotkeyVk = 0x7B;                    // F12
        const string HotkeyLabel = "Ctrl+Shift+F12";
        bool hotkeyOk;

        public MainForm()
        {
            dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PetReroll");
            runtimeDir = Path.Combine(dataDir, "runtime");

            Text = "宠物升星洗练器";
            StartPosition = FormStartPosition.Manual;
            Location = new Point(0, 0);
            ClientSize = new Size(900, 600);
            // 固定窗口：不允许拖拽缩放/最大化（界面按固定像素排版，放大后会留白错位）
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            BackColor = Color.FromArgb(30, 32, 38);
            ForeColor = Color.White;
            Font = new Font("Microsoft YaHei", 10F);
            // 窗口/任务栏图标用 exe 自带的 win32 图标，避免显示成默认图标
            try { this.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            BuildUi();
            ExtractRuntime();
            License.Load();
            statsTimer = new System.Windows.Forms.Timer { Interval = 1000 };
            statsTimer.Tick += (s, e) => RefreshFromState();
            statsTimer.Start();

            AppendLog("就绪。请把游戏画面停在「宠物 → 宠物培养 → 升星」页，然后点「开始」。");
        }

        void BuildUi()
        {
            // 开始/停止合并成一个按钮：运行中点它就是停止
            btnToggle = new Button
            {
                Text = "开始", Left = 16, Top = 14, Width = 110, Height = 38,
                BackColor = Color.FromArgb(46, 139, 87), ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat
            };
            btnToggle.Click += (s, e) => { if (running) StopFlow("已手动停止"); else StartFlow(); };

            // 目标属性：开始按钮右边，运行中禁用
            cboAttr = new ComboBox
            {
                Left = 134, Top = 17, Width = 106,
                DropDownStyle = ComboBoxStyle.DropDownList,
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(45, 48, 56),
                ForeColor = Color.White
            };
            cboAttr.Items.AddRange(new object[] { "火属性", "光属性", "冰属性", "暗属性" });
            int attrIdx = Array.IndexOf(AttrKeys, defaultAttr);
            if (!attrGiven) { int saved = ReadStateAttrIndex(); if (saved >= 0) attrIdx = saved; }
            cboAttr.SelectedIndex = Math.Max(0, attrIdx);
            cboAttr.SelectedIndexChanged += (s, e) => RefreshFromState();

            lblStatus = new Label
            {
                Text = "未开始", Left = 252, Top = 24, Width = 200, Height = 24,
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
                Text = "轮数 0", Left = 330, Top = 74, Width = 140, Height = 30,
                Font = new Font("Microsoft YaHei", 13F)
            };
            // 单次命中率按 10% 估算，连续 4 条的期望轮数 = (1-p^4)/((1-p)*p^4) ≈ 11110
            lblExpect = new Label
            {
                Text = "预期轮数 11110", Left = 520, Top = 74, Width = 190, Height = 30,
                Font = new Font("Microsoft YaHei", 13F),
                ForeColor = Color.White,
                TextAlign = ContentAlignment.MiddleLeft
            };
            // 累积成功率：本次已洗轮数内至少出现一次连续 4 条的概率（随轮数上升，不是单轮概率变高）
            lblCum = new Label
            {
                Text = "累积成功率 -", Left = 462, Top = 17, Width = 210, Height = 30,
                Font = new Font("Microsoft YaHei", 14F),
                ForeColor = Color.FromArgb(175, 220, 175)
            };
            lblRate = new Label
            {
                Text = "目标命中率 -", Left = 330, Top = 106, Width = 180, Height = 26,
                Font = new Font("Microsoft YaHei", 11F),
                ForeColor = Color.FromArgb(180, 180, 180)
            };
            lblBest = new Label
            {
                Text = "最高连击 0", Left = 520, Top = 104, Width = 160, Height = 30,
                Font = new Font("Microsoft YaHei", 11F),
                ForeColor = Color.FromArgb(160, 200, 220),
                TextAlign = ContentAlignment.MiddleLeft
            };
            // 成绩单：紧挨累积成功率右侧，同一行；洗成后才显示文字
            lblResult = new Label
            {
                Text = "", Left = 682, Top = 12, Width = 202, Height = 44,
                ForeColor = Color.FromArgb(255, 226, 150),
                Font = new Font("Microsoft YaHei", 9F, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleLeft
            };

            // 左侧操作说明（横向 4/5）：标题加粗 + 正文只读文本
            var guidePanel = new Panel
            {
                Left = 16, Top = 146, Width = 690, Height = 196,
                BackColor = Color.FromArgb(24, 27, 33),
                BorderStyle = BorderStyle.FixedSingle
            };
            var lblGuideTitle = new Label
            {
                Text = "使用说明：", Left = 8, Top = 6, Width = 300, Height = 24,
                Font = new Font("Microsoft YaHei", 10F, FontStyle.Bold),
                ForeColor = Color.White,
                BackColor = Color.Transparent
            };
            txtGuide = new TextBox
            {
                Left = 4, Top = 30, Width = 678, Height = 160,
                Multiline = true, ReadOnly = true, WordWrap = true, ScrollBars = ScrollBars.None,
                BackColor = Color.FromArgb(24, 27, 33), ForeColor = Color.FromArgb(208, 208, 208),
                BorderStyle = BorderStyle.None,
                Font = new Font("Microsoft YaHei", 9.5F)
            };
            txtGuide.Text =
                "1. 请开启游戏，游戏窗口不要太小，让角色走出酒馆（防意外掉线）。\r\n" +
                "2.【重点】：打开宠物界面，把要洗炼的宠物设置为出战，点击宠物培养-升星，【确认已备好升星所需全部材料】。\r\n" +
                "3. 选择想要的属强，点击开始键，程序会洗炼到连续4条目标天赋后停止运行并保存截图。\r\n" +
                "【注意】：洗炼过程会一直占用鼠标（1~3天），如果需要临时停止运行，按下Ctrl+Shift+F12即可。";
            guidePanel.Controls.Add(lblGuideTitle);
            guidePanel.Controls.Add(txtGuide);

            picShot = new PictureBox
            {
                Left = 714, Top = 146, Width = 170, Height = 196,
                SizeMode = PictureBoxSizeMode.Zoom,
                BorderStyle = BorderStyle.FixedSingle,
                BackColor = Color.FromArgb(20, 20, 24)
            };
            lblShotHint = new Label
            {
                Text = "洗炼中...", Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleCenter,
                ForeColor = Color.FromArgb(150, 150, 150),
                BackColor = Color.Transparent
            };
            picShot.Controls.Add(lblShotHint);
            picShot.Click += (s, e) =>
            {
                if (lastShot != null && File.Exists(lastShot))
                {
                    try { Process.Start(lastShot); } catch { }
                }
            };

            txtLog = new TextBox
            {
                Left = 16, Top = 356, Width = 868, Height = 134,
                Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical,
                BackColor = Color.FromArgb(22, 24, 28), ForeColor = Color.FromArgb(200, 200, 200),
                Font = new Font("Consolas", 9F), BorderStyle = BorderStyle.FixedSingle
            };

            // 日志下方的版本/公会信息，右侧两个二维码入口
            lblBrand = new Label
            {
                Text = "小程序洗宠物v0.1.0测试版", Left = 16, Top = 507, Width = 660, Height = 24,
                Font = new Font("Microsoft YaHei", 10F),
                ForeColor = Color.FromArgb(185, 185, 185)
            };
            lblCredit = new Label
            {
                Text = "巨龙17|勇士之心公会（133189）|养生团（155387973）出品",
                Left = 16, Top = 534, Width = 670, Height = 26,
                Font = new Font("Microsoft YaHei", 10.5F),
                ForeColor = Color.FromArgb(240, 240, 240)
            };
            // 免责声明：小字单独一行，避免被误解为官方或商业程序
            var lblDisclaimer = new Label
            {
                Text = "本程序免费分享，仅供学习交流与个人游戏便利使用，请勿用于商业用途。",
                Left = 16, Top = 561, Width = 675, Height = 22,
                Font = new Font("Microsoft YaHei", 8F),
                ForeColor = Color.FromArgb(145, 145, 145)
            };
            btnQrGuild = new Button
            {
                Text = "加公会|加交流群", Left = 700, Top = 504, Width = 184, Height = 32,
                FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Color.FromArgb(45, 48, 56)
            };
            btnQrGuild.FlatAppearance.BorderColor = Color.FromArgb(70, 74, 84);
            btnQrGuild.Click += (s, e) => ShowQr(Path.Combine(runtimeDir, "assets", "qr_guild.png"), "加公会 / 加交流群");
            btnQrAuthor = new Button
            {
                Text = "联系作者|BUG反馈", Left = 700, Top = 542, Width = 184, Height = 32,
                FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Color.FromArgb(45, 48, 56)
            };
            btnQrAuthor.FlatAppearance.BorderColor = Color.FromArgb(70, 74, 84);
            btnQrAuthor.Click += (s, e) => ShowQr(Path.Combine(runtimeDir, "assets", "qr_author.jpg"), "联系作者 / BUG反馈");

            Controls.AddRange(new Control[] {
                btnToggle, cboAttr, lblStatus,
                lblKeep, lblRounds, lblExpect, lblCum, lblRate, lblBest,
                guidePanel, picShot, txtLog, lblResult,
                lblBrand, lblCredit, lblDisclaimer, btnQrGuild, btnQrAuthor
            });
        }

        // 把内嵌的图片资源释放到 %LOCALAPPDATA%\PetReroll\runtime。
        // 脚本不再落盘：petbundle.txt 只留在 exe 资源里，由 MakePsi 引导 powershell 从自身读取执行。
        void ExtractRuntime()
        {
            try
            {
                Directory.CreateDirectory(runtimeDir);
                // 清掉旧版本释放过的明文脚本，避免用户继续改那些文件或误以为它们在生效
                foreach (var old in Directory.GetFiles(runtimeDir, "*.ps1"))
                {
                    try { File.Delete(old); } catch { }
                }
                var asm = Assembly.GetExecutingAssembly();
                foreach (var res in asm.GetManifestResourceNames())
                {
                    if (res == "petbundle.txt") continue;
                    using (Stream s = asm.GetManifestResourceStream(res))
                    {
                        if (s == null) continue;
                        // 逻辑名形如 assets.btn_auto_off.png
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
                AppendLog("释放运行资源失败：" + ex.Message);
            }
        }

        // 当前选择的目标属性（进程参数值 / 界面显示名）
        string SelectedAttr
        {
            get
            {
                int i = cboAttr == null ? -1 : cboAttr.SelectedIndex;
                return (i >= 0 && i < AttrKeys.Length) ? AttrKeys[i] : "fire";
            }
        }
        string SelectedAttrName
        {
            get
            {
                int i = cboAttr == null ? 0 : cboAttr.SelectedIndex;
                return AttrNames[(i >= 0 && i < AttrNames.Length) ? i : 0];
            }
        }

        // 引导壳文件很短，用 -EncodedCommand 传入；完整脚本从 exe 自身资源读出后在内存执行，不落盘。
        // 参数经环境变量传，避免长命令行（Windows 命令行上限 32767 字符，装不下 100KB+ 的脚本）。
        ProcessStartInfo MakePsi(string extraArgs)
        {
            string stub =
                "[Console]::OutputEncoding=[Text.Encoding]::UTF8\r\n" +
                "$a=[Reflection.Assembly]::LoadFile($env:PET_REROLL_EXE)\r\n" +
                "$s=$a.GetManifestResourceStream('petbundle.txt')\r\n" +
                "$r=New-Object IO.StreamReader($s,[Text.Encoding]::UTF8,$true)\r\n" +
                "$c=$r.ReadToEnd()\r\n" +
                "$r.Dispose()\r\n" +
                "Invoke-Expression ('& {'+$c+'} '+$env:PET_REROLL_ARGS)\r\n";
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand " +
                    Convert.ToBase64String(Encoding.Unicode.GetBytes(stub)),
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            psi.EnvironmentVariables["PET_REROLL_DATA"] = dataDir;
            psi.EnvironmentVariables["PET_REROLL_RUNTIME"] = runtimeDir;
            psi.EnvironmentVariables["PET_REROLL_ASSETS_DIR"] = Path.Combine(runtimeDir, "assets");
            psi.EnvironmentVariables["PET_REROLL_EXE"] = Application.ExecutablePath;
            psi.EnvironmentVariables["PET_REROLL_ARGS"] = "-Pid2 0 -TargetAttr " + SelectedAttr + " " + extraArgs;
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

        // 开发演示：--demo-success N 把界面直接摆成「洗成 N 轮」的结果。
        // 不走 worker、不写 state.json、不扣免费次数，只动界面和内存里的统计值。
        internal void ShowDemoSuccess()
        {
            if (demoSuccess <= 0) return;
            statsTimer.Stop();   // 否则一秒后会被 state.json 的真实进度覆盖
            int n = demoSuccess;
            rounds = n;
            hits = (int)Math.Round(n * 0.10);
            attempt = n;
            best = 4;
            lastAttempt = n;
            lblStatus.Text = "完成：已洗成" + SelectedAttrName + "属性";
            UpdateStats(4);
            string raw = SelectedAttrName + "属性强化";
            AppendLog("==== 开机自检 ====");
            AppendLog("[自检] PF_RESULT=PASS");
            AppendLog("ROUND=" + (n - 1) + " RESULT=HIT attr=" + SelectedAttr + " raw=[" + raw + "] keep=3");
            AppendLog("ROUND=" + n + " RESULT=HIT attr=" + SelectedAttr + " raw=[" + raw + "] keep=4");
            AppendLog("PET_DONE attr=" + SelectedAttr + " keep=4 attempt=" + n + " rounds=" + n + "（只在此处收工，未点重置）");
            AppendLog("PET_END exit=0 attr=" + SelectedAttr + " keep=4 rounds=" + n + " hits=" + hits + " elapsed=6842s");
            ShowResult();
            ShowLatestShot();
        }

        // 开始前的三条风险提醒（--auto 模式跳过）
        bool ConfirmStart()
        {
            string stopLine = hotkeyOk
                ? "如需强行中断，按下" + HotkeyLabel + "即可，也可迅速点击停止键或关闭小游戏。"
                : "如需强行中断，请迅速点击停止键或关闭小游戏（本机" + HotkeyLabel + "注册失败）。";
            string msg =
                "1. 本程序为模拟鼠标点击，请确保程序和小游戏全程前台运行，切勿锁屏和睡眠。\n\n" +
                "2. 程序运行期间会持续占用鼠标，请用户切勿抢鼠标点击，抢鼠标造成的后果自行负责。\n\n" +
                "3. 洗4属强平均需点击1w次，平均约十几个小时，建议电脑闲置时间执行。\n\n" +
                stopLine;
            return MessageBox.Show(this, msg, "开始前请确认",
                MessageBoxButtons.OKCancel, MessageBoxIcon.Warning) == DialogResult.OK;
        }

        // 免费版限制：许可损坏/被改 → 锁定；洗满 3 只 → 提示联系作者。两种都不进入自检、不启动 worker。
        bool CheckLicense()
        {
#if UNLIMITED
            // 内部无限版：不做免费次数与许可校验，直接放行
            return true;
#else
            if (License.Locked)
            {
                MessageBox.Show(this,
                    "许可校验未通过：" + License.LockReason + "\n\n程序已锁定，不能继续洗炼。\n如需继续使用，请联系作者获取更多支持。",
                    "免费版已锁定", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                ShowQr(Path.Combine(runtimeDir, "assets", "qr_author.jpg"), "联系作者 / BUG反馈");
                return false;
            }
            if (License.Used >= License.MaxPets)
            {
                MessageBox.Show(this,
                    "测试版免费次数已用完，请联系作者获取更多支持。",
                    "免费次数已用完", MessageBoxButtons.OK, MessageBoxIcon.Information);
                ShowQr(Path.Combine(runtimeDir, "assets", "qr_author.jpg"), "联系作者 / BUG反馈");
                return false;
            }
            return true;
#endif
        }

        void StartFlow()
        {
            if (running) return;
            if (!CheckLicense()) return;
            if (!autoMode && !ConfirmStart()) return;
            btnToggle.Enabled = false;   // 自检同步执行，避免连点
            cboAttr.Enabled = false;
            lblStatus.Text = "自检中...";
            AppendLog("==== 开机自检 ====");

            string reason;
            if (!RunPreflight(out reason))
            {
                lblStatus.Text = "自检失败";
                MessageBox.Show(this,
                    "自检未通过：\n" + reason +
                    "\n\n请确认：\n1. 游戏画面停在「宠物 → 宠物培养 → 升星」页\n2. 游戏窗口宽度不小于 1000 像素\n3. 系统已安装中文 OCR 语言包",
                    "无法开始", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                SetRunningUi(false);
                return;
            }

            // 新一次洗炼开始，清掉上一次的成绩单
            lblResult.Text = "";
            // 清掉可能残留的停止标志（上次关程序/停止时写的）；否则 worker 一启动就判「收到停止信号」，
            // 表现为刚开始就 exit=3 停机（2026-11-22 实测两次：重开程序后第一次必停）。
            string stopFile = Path.Combine(dataDir, "stop.flag");
            if (File.Exists(stopFile))
            {
                try { File.Delete(stopFile); AppendLog("已清理上次残留的停止标志"); } catch { }
            }
            running = true;
            ResetShotBox();
            SetRunningUi(true);
            StartSegment();
        }

        // 开始/停止是同一个按钮，这里统一改文字、颜色和属性选择器的可用状态
        void SetRunningUi(bool run)
        {
            btnToggle.Enabled = true;
            btnToggle.Text = run ? "停止" : "开始";
            btnToggle.BackColor = run ? Color.FromArgb(150, 50, 50) : Color.FromArgb(46, 139, 87);
            cboAttr.Enabled = !run;
        }

        void StartSegment()
        {
            if (!running) return;
            lastScriptExit = -1;
            lastAttempt = -1;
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
                    // 等异步输出排空，保证 PET_DONE/PET_END 先被 OnLine 处理，再判退出码
                    try { p.WaitForExit(); } catch { }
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
            SetRunningUi(false);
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
            int effective = lastScriptExit >= 0 ? lastScriptExit : code;
            lastScriptExit = -1;
            if (effective == 0)
            {
                // 成功必须计数：即使这一刻用户刚好点了停止，也不能漏记，
                // 否则「洗成瞬间点停止/关窗」就能少扣一次。
                running = false;
#if UNLIMITED
                // 无限版不记许可次数
                string licErr = "";
                bool licSaved = true;
#else
                string licErr;
                bool licSaved = License.Consume(out licErr);
#endif
                if (IsDisposed || Disposing) return;
                SetRunningUi(false);
                lblStatus.Text = "完成：已洗成" + SelectedAttrName + "属性";
                ShowResult();
                ShowLatestShot();
                string msg = "洗成了！\n已连续 4 次出现「" + SelectedAttrName + "属性强化」。\n截图已保存到截图文件夹。";
                if (!licSaved) msg += "\n\n[警告] 许可计数保存失败：" + licErr;
                MessageBox.Show(this, msg, "成功", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            // 非成功分支：用户已经手动停止时忽略迟到的退出码，避免覆盖「已停止」状态
            if (!running) return;
            if (effective == 2)
            {
                AppendLog("本段跑完，自动继续下一段...");
                StartSegment();
                return;
            }
            if (effective == 3)
            {
                // 收到停止信号（按钮/热键/关程序）；正常手动停止已在 StopFlow 提前返回，走到这里多是非人工信号
                running = false;
                SetRunningUi(false);
                lblStatus.Text = "已停止";
                AppendLog("已停止（收到停止信号）");
                return;
            }
            running = false;
            SetRunningUi(false);
            lblStatus.Text = "已停机（退出码 " + effective + "）";
            MessageBox.Show(this,
                "脚本停机，退出码 " + effective + "。\n请查看下方日志里的 STOP 说明。",
                "停机", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }

        void OnLine(string line)
        {
            if (line.StartsWith("ROUND="))
            {
                // attr= 是四属性版新增字段（旧版没有）；RESULT 旧版是 LIGHT、新版是 HIT。
                // 最高连击必须跟着每条能解析出来的 keep 走，不能只在 RESULT=HIT 时才更新，
                // 否则旧版 LIGHT 行会让「连击」涨到 3 而「最高连击」一直是 0（2026-11-25 实测）。
                var m = Regex.Match(line, @"ROUND=(\d+) RESULT=(\w+)(?: attr=\w+)? raw=\[(.*?)\] keep=(\d+)");
                if (m.Success)
                {
                    rounds = int.Parse(m.Groups[1].Value);
                    int keep = int.Parse(m.Groups[4].Value);
                    if (keep > best) best = keep;
                    AppendLog(line);
                    UpdateStats(keep);
                    return;
                }
            }
            if (line.StartsWith("SHOT"))
            {
                var m = Regex.Match(line, @"SHOT tag=(\S+) path=(.+)");
                // 只把洗成留证的 final 图放进缩略图；盲点调试截图只记日志
                if (m.Success && m.Groups[1].Value == "final")
                {
                    lastShot = m.Groups[2].Value.Trim();
                    ShowShot(lastShot);
                }
                AppendLog(line);
                return;
            }
            if (line.StartsWith("STOP"))
            {
                lblStatus.Text = "停机（详见日志）";
                AppendLog(line);
                return;
            }
            if (line.StartsWith("PET_START") || line.StartsWith("PET_END") ||
                line.StartsWith("PET_DONE") || line.StartsWith("WARN"))
            {
                var me = Regex.Match(line, @"PET_END exit=(\d+)");
                if (me.Success) lastScriptExit = int.Parse(me.Groups[1].Value);
                var md = Regex.Match(line, @"PET_DONE .*?attempt=(\d+)");
                if (md.Success) lastAttempt = int.Parse(md.Groups[1].Value);
                AppendLog(line);
                return;
            }
            AppendLog(line);
        }

        // 从 state.json 读上次的目标属性，界面启动时默认选它；读不到就用命令行默认值
        int ReadStateAttrIndex()
        {
            try
            {
                string f = Path.Combine(dataDir, "state.json");
                if (!File.Exists(f)) return -1;
                var m = Regex.Match(File.ReadAllText(f), "\"attr\":\"(\\w+)\"");
                return m.Success ? Array.IndexOf(AttrKeys, m.Groups[1].Value) : -1;
            }
            catch { return -1; }
        }

        void RefreshFromState()
        {
            try
            {
                string f = Path.Combine(dataDir, "state.json");
                if (!File.Exists(f)) { rounds = 0; hits = 0; attempt = 0; UpdateStats(0); return; }
                string json = File.ReadAllText(f);
                // worker 正在写文件时会读到半截 JSON：直接跳过，保持上一次的值，别让轮数瞬间掉 0
                if (!json.TrimEnd().EndsWith("}")) return;
                string attr = SelectedAttr;
                bool legacy = !json.Contains("\"stats\"");
                // 历史 rounds/hits（算命中率）与本次 attempt（算轮数/累积成功率）分开取
                var mb = Regex.Match(json, "\"" + attr + "\":\\{\"rounds\":(\\d+),\"hits\":(\\d+),\"attempt\":(\\d+)\\}");
                if (mb.Success)
                {
                    rounds = int.Parse(mb.Groups[1].Value);
                    hits = int.Parse(mb.Groups[2].Value);
                    attempt = int.Parse(mb.Groups[3].Value);
                }
                else
                {
                    // 迁移前的老桶没有 attempt：本次轮数先按历史轮数兜底
                    var mb2 = Regex.Match(json, "\"" + attr + "\":\\{\"rounds\":(\\d+),\"hits\":(\\d+)\\}");
                    if (mb2.Success)
                    {
                        rounds = int.Parse(mb2.Groups[1].Value);
                        hits = int.Parse(mb2.Groups[2].Value);
                        attempt = rounds;
                    }
                    else if (legacy && attr == "light")
                    {
                        var mR = Regex.Match(json, "\"rounds\":(\\d+)");
                        var mH = Regex.Match(json, "\"light\":(\\d+)");
                        rounds = mR.Success ? int.Parse(mR.Groups[1].Value) : 0;
                        hits = mH.Success ? int.Parse(mH.Groups[1].Value) : 0;
                        attempt = rounds;
                    }
                    else
                    {
                        rounds = 0;
                        hits = 0;
                        attempt = 0;
                    }
                }
                // 连击只对当前目标属性有效
                var mK = Regex.Match(json, "\"keep\":(\\d+)");
                var mA = Regex.Match(json, "\"attr\":\"(\\w+)\"");
                bool sameAttr = (mA.Success && mA.Groups[1].Value == attr) || (legacy && attr == "light");
                int k = (mK.Success && sameAttr) ? int.Parse(mK.Groups[1].Value) : 0;
                if (k > best) best = k;
                UpdateStats(k);
            }
            catch { }
        }

        void UpdateStats(int keep)
        {
            lblKeep.Text = "连击 " + keep + " / 4";
            lblRounds.Text = "轮数 " + attempt;
            lblRate.Text = rounds > 0
                ? "目标命中率 " + (100.0 * hits / rounds).ToString("0.0") + "%"
                : "目标命中率 -";
            lblBest.Text = "最高连击 " + best;
            if (attempt > 0)
            {
                if (attempt != cumAttempt) { cumProb = RunSuccessProb(4, 0.10, attempt); cumAttempt = attempt; }
                lblCum.Text = "累积成功率 " + (cumProb * 100).ToString("0.0") + "%";
            }
            else
            {
                lblCum.Text = "累积成功率 -";
            }
        }

        // 洗成成绩单：按本次轮数算「比多少人快」= 1 - 累积成功率；写日志 + 右侧文本框
        void ShowResult()
        {
            int n = lastAttempt > 0 ? lastAttempt : attempt;
            if (n <= 0) return;
            double exceed = (1.0 - RunSuccessProb(4, 0.10, n)) * 100.0;
            int pct = (int)Math.Round(exceed, MidpointRounding.AwayFromZero);
            if (pct < 0) pct = 0;
            if (pct > 100) pct = 100;
            string phrase;
            if (pct > 90) phrase = "恭喜成功，夯爆了！";
            else if (pct > 80) phrase = "顶级！";
            else if (pct > 70) phrase = "人上人~";
            else if (pct > 30) phrase = "NPC~";
            else if (pct > 10) phrase = "非洲人，";
            else if (pct > 3) phrase = "非酋，";
            else phrase = "拉完了！";
            lblResult.Text = phrase + "\r\n洗炼速度超越" + pct + "%的人。";
            AppendLog("洗炼成功：本次共 " + n + " 轮，洗炼速度超越 " + pct + "% 的人。");
        }

        // 连续 k 次命中（单次概率 p）在 n 轮内**至少出现一次**的累计概率。
        // 注意：单轮命中率始终是 p，不会越洗越高；这里算的是「n 轮里出现过一次 4 连」的概率，
        // 所以它会随轮数不断上升，只是累计口径，不是游戏给了隐藏加成。
        static double RunSuccessProb(int k, double p, int n)
        {
            if (n <= 0) return 0;
            var v = new double[k + 1];
            var nv = new double[k + 1];
            v[0] = 1;
            for (int t = 0; t < n; t++)
            {
                Array.Clear(nv, 0, nv.Length);
                for (int i = 0; i < k; i++)
                {
                    nv[i + 1] += v[i] * p;
                    nv[0] += v[i] * (1 - p);
                }
                nv[k] += v[k];              // 已成功的概率吸收，不再变化
                var tmp = v; v = nv; nv = tmp;
                if (v[k] > 0.9999995) break;
            }
            return v[k];
        }

        void ShowLatestShot()
        {
            try
            {
                if (lastShot != null && File.Exists(lastShot)) { ShowShot(lastShot); return; }
                string dir = Path.Combine(dataDir, "screenshots");
                if (!Directory.Exists(dir)) return;
                var files = Directory.GetFiles(dir, "*-final-*.png");
                if (files.Length == 0) return;
                Array.Sort(files, (a, b) => File.GetLastWriteTimeUtc(b).CompareTo(File.GetLastWriteTimeUtc(a)));
                ShowShot(files[0]);
            }
            catch { }
        }

        void ShowShot(string path)
        {
            try
            {
                if (!File.Exists(path)) return;
                // 记录当前展示的图片路径，点击缩略图才能打开原图（演示模式没有 SHOT 日志行，靠这里补上）
                lastShot = path;
                using (var tmp = new Bitmap(path))
                {
                    var old = picShot.Image;
                    picShot.Image = new Bitmap(tmp);
                    if (old != null) old.Dispose();
                }
                lblShotHint.Visible = false;
                picShot.Cursor = Cursors.Hand;
            }
            catch { }
        }

        // 开始新一轮洗炼：截图框回到「洗炼中...」
        void ResetShotBox()
        {
            var old = picShot.Image;
            picShot.Image = null;
            if (old != null) old.Dispose();
            lastShot = null;
            lblShotHint.Visible = true;
            picShot.Cursor = Cursors.Default;
        }

        // 二维码弹窗：点主界面按钮后出现，Esc 或右上角关闭
        void ShowQr(string path, string title)
        {
            try
            {
                if (!File.Exists(path))
                {
                    MessageBox.Show(this, "二维码图片缺失：" + path, "提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }
                var img = new Bitmap(path);
                var f = new Form
                {
                    Text = title,
                    StartPosition = FormStartPosition.CenterParent,
                    ClientSize = new Size(360, 420),
                    BackColor = Color.FromArgb(30, 32, 38),
                    ForeColor = Color.White,
                    FormBorderStyle = FormBorderStyle.FixedDialog,
                    MaximizeBox = false,
                    MinimizeBox = false,
                    ShowInTaskbar = false,
                    KeyPreview = true
                };
                try { f.Icon = this.Icon; } catch { }
                var pb = new PictureBox { Dock = DockStyle.Fill, SizeMode = PictureBoxSizeMode.Zoom, Image = img };
                var tip = new Label
                {
                    Text = "微信扫一扫", Dock = DockStyle.Bottom, Height = 28,
                    TextAlign = ContentAlignment.MiddleCenter, ForeColor = Color.FromArgb(180, 180, 180)
                };
                f.Controls.Add(pb);
                f.Controls.Add(tip);
                f.KeyDown += (s, e) => { if (e.KeyCode == Keys.Escape) f.Close(); };
                f.FormClosed += (s, e) => { pb.Image = null; img.Dispose(); };
                f.ShowDialog(this);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "打开二维码失败：" + ex.Message, "提示", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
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
                // 演示模式的假日志只留在界面里，别写进真实 worker.log 干扰以后排查
                if (demoSuccess <= 0)
                {
                    string f = Path.Combine(dataDir, "worker.log");
                    if (File.Exists(f) && new FileInfo(f).Length > 5 * 1024 * 1024) File.Delete(f);
                    File.AppendAllText(f, line + Environment.NewLine);
                }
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

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            hotkeyOk = RegisterHotKey(Handle, HotkeyId, HotkeyMods, HotkeyVk);
            if (txtLog != null)
            {
                AppendLog(hotkeyOk
                    ? "紧急停止快捷键：" + HotkeyLabel + "（运行中随时可用）"
                    : "[热键] " + HotkeyLabel + " 注册失败（可能被其他程序占用），请用停止键或关闭小游戏");
            }
        }

        protected override void OnHandleDestroyed(EventArgs e)
        {
            if (hotkeyOk) { UnregisterHotKey(Handle, HotkeyId); hotkeyOk = false; }
            base.OnHandleDestroyed(e);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == HotkeyId)
            {
                if (running) StopFlow("已按键停止");
                else AppendLog("收到 " + HotkeyLabel + "，但当前未在运行");
                return;
            }
            base.WndProc(ref m);
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            AppendLog("程序关闭，停止运行");
            running = false;
            var p = worker;
            if (p != null)
            {
                // 只有确实有 worker 在跑才写停止标志，避免关程序后留下残旗影响下一次启动
                try { File.WriteAllText(Path.Combine(dataDir, "stop.flag"), "1"); } catch { }
                try { if (!p.WaitForExit(4000)) p.Kill(); } catch { }
            }
            base.OnFormClosing(e);
        }
    }
}
