# _wxcommon.ps1 - 公共库（体系重打磨 P1，2026-10-25）
# 单一真相源：客户端尺寸、按钮模板区、窗口查找、尺寸断言、模板匹配。
# 所有画面交互脚本 dot-source 本文件，禁止再在脚本内复制 P/Invoke 样板或区域常量。
# 修改本文件 = 修改全部脚本的共同行为；改动后必须过离线回归（基准：测试图片集/回归图片/ + 回归清单.md）。

# ---- 配置区（设计坐标系，改动须用户确认并同步 coords.md）----
# 设计坐标系：文档/区域常量/模板均以 1138x708 为基准，运行时由 Get-ClientGeometry 换算到实时屏幕。
$WX_DESIGN_W = 1138                 # 设计基准尺寸（2026-10-25 用户定版，布局严格等比）
$WX_DESIGN_H = 708
$WX_CLIENT_W = $WX_DESIGN_W         # 兼容旧名，含义等同设计基准
$WX_CLIENT_H = $WX_DESIGN_H
$WX_WINDOW_TITLE = '勇士之心'        # 窗口标题匹配针
$WX_BTN_X0 = 194; $WX_BTN_Y0 = 142  # 自动战斗按钮文字+图标区（**2026-11-08 15:4x 重新标定**）
$WX_BTN_X1 = 254; $WX_BTN_Y1 = 188  #    起因：练习模式战斗画面探针恒 UNKNOWN，实测白像素包围盒=(195,143)-(253,187) 59x45，
                                    #    与旧常量 (187,138)-(247,183) 整体偏了 8/5 px → 掩码错位、dist 恒 0.9+。
                                    #    判据改成「先灰度 min-max 归一化再二值化」也没救（0.79/0.90 仍不命中），
                                    #    因为病根是位置不是亮度。三张模板已按新区域从实拍重裁（61x47）。
                                    #    用户 2026-11-08 判断「按钮是半透明的，背景一换就不像」——这条仍成立，
                                    #    以后若跨场景再失配，先查包围盒漂移，再查亮度。
# ---- 齿轮（设置）按钮区（2026-11-02 00:0x 用户令新增，作为"战斗画面"的第二证据）----
# 用户口径：**只要是战斗画面，必然有齿轮 + 自动战斗这两个按钮**。
# 齿轮是**单态**（自动战斗开/关时齿轮都一样），只需一张模板，比两态自动按钮少一半故障面。
# 2026-11-08 15:4x 重标定：实测白像素包围盒 (211,77)-(237,103) 27x27，旧常量 (202,69)-(232,99)
#   同样偏了 8px；模板按新区域 30x29 重裁（四周各留 1px 容错）。
$WX_GEAR_X0 = 209; $WX_GEAR_Y0 = 76
$WX_GEAR_X1 = 238; $WX_GEAR_Y1 = 104
$WX_BTN_CLICK_X = 224; $WX_BTN_CLICK_Y = 181   # ⚠️ 已作废（v1.1.10 锚点=(215,172)）；仅存留勿用
# 微信小游戏内嵌标题栏（客户区顶部白条「勇士之心」+胶囊按钮）：固定高度，不随窗口缩放。
# 2026-10-26 wxcanvas.ps1 实测两尺寸（650x431 / 1967x1192）chrome 均=55px 坐实。
# 设计基准 1138x708 的 0-54 行即此标题栏；游戏画布=设计 55-707 行（653px 高，等比缩放）。
# 审计工具：wxcanvas.ps1（chrome/bars 实测，与常量不符时更新本值）。
$WX_CHROME_H = 55

if (-not ('WXCommon' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class WXCommon {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern int GetWindowTextW(IntPtr h, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool AdjustWindowRect(ref RECT r, uint style, bool menu);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int nIndex);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static IntPtr Found = IntPtr.Zero;      // 标题匹配命中的窗口
  public static IntPtr Fallback = IntPtr.Zero;   // pid 下第一个可见窗口（兜底）
  public static int TargetPid = 0;
  public static string Needle = "";
  public static bool Cb(IntPtr h, IntPtr l) {
    if (!IsWindowVisible(h)) return true;
    uint pid; GetWindowThreadProcessId(h, out pid);
    if ((int)pid != TargetPid) return true;
    if (Found != IntPtr.Zero) return false;
    StringBuilder sb = new StringBuilder(256);
    GetWindowTextW(h, sb, 256);
    string t = sb.ToString();
    if (Needle.Length > 0 && t.Contains(Needle)) { Found = h; return false; }
    if (Fallback == IntPtr.Zero) Fallback = h;
    return true;
  }
}
'@
}
if (-not ('System.Drawing.Bitmap' -as [type])) { Add-Type -AssemblyName System.Drawing }

# ---- 窗口查找：Pid2>0 时在该进程内标题优先匹配；Pid2<=0 时按标题自动发现进程（P4 修复 wxshot 选错窗口 bug）----
function Find-GameWindow {
    param([int]$Pid2 = 0)
    [WXCommon]::SetProcessDPIAware() | Out-Null
    [WXCommon]::Found = [IntPtr]::Zero
    [WXCommon]::Fallback = [IntPtr]::Zero
    if ($Pid2 -gt 0) {
        $proc = Get-Process -Id $Pid2 -ErrorAction SilentlyContinue
        if (-not $proc) { return [IntPtr]::Zero }
        [WXCommon]::TargetPid = $Pid2
        [WXCommon]::Needle = $WX_WINDOW_TITLE
    } else {
        $proc = Get-Process WeChatAppEx -ErrorAction SilentlyContinue |
            Where-Object { $_.MainWindowTitle -like "*$WX_WINDOW_TITLE*" } | Select-Object -First 1
        if (-not $proc) { return [IntPtr]::Zero }
        [WXCommon]::TargetPid = $proc.Id
        [WXCommon]::Needle = $proc.MainWindowTitle
    }
    [WXCommon]::EnumWindows([WXCommon+EnumProc]{ param($h,$l) [WXCommon]::Cb($h,$l) }, [IntPtr]::Zero) | Out-Null
    if ([WXCommon]::Found -ne [IntPtr]::Zero) { return [WXCommon]::Found }
    return [WXCommon]::Fallback
}

# ---- 客户区几何：读尺寸+原点，并给出设计坐标→屏幕的换算参数 ----
# ═══════════════════════════════════════════════════════════════════
# 55px 内嵌标题栏模型（唯一权威表述，2026-10-26 wxcanvas 两尺寸实测定版）：
#   客户区物理结构 = [顶部 55 物理px 微信内嵌标题栏（白条「勇士之心」+胶囊按钮，固定不缩放）]
#                    + [游戏画布（随窗口等比缩放；横向居中留边 + **垂直居中留边，上下黑条等宽**，
#                       2026-10-28 用户定版——旧版漏记垂直居中，曾致 OCR 区域随窗口缩放漂移读空）]
#   设计坐标系 1138x708 = 虚拟截图坐标系：0-54 行「占位」表示标题栏（不属于游戏画面），
#   游戏内容全部在 设计 55-707 行（1138x653）。coords.md/模板/OCR 区域全部用设计坐标。
#   画布缩放 S = min(W/1138, (H-55)/653)——55 只出现在「减去」这一处，S 与标题栏无关。
# 换算公式（双向）：
#   正向(点击)  screen_x = OX + OFFX + x*S
#               screen_y = OY + 55 + (y-55)*S        ← 先减 55 再乘 S 再加回 55
#   反向(标定)  design_x = (screen_x - OX - OFFX)/S
#               design_y = 55 + (screen_y - OY - 55)/S  ← ⚠️ 漏掉内层 55 就会偏约 55*S 像素
#   实算例（客户区 1187x748 → S=1.043，设 OY=180）：设计(196,179) →
#     screen_y = 180 + 55 + (179-55)*1.043 = 180+55+129 = 364；
#     反向 364 → 55 + (364-180-55)/1.043 = 55 + 124 = 179 ✓ 闭环。
#   **运行时/标定一律调 ConvertTo-ScreenPoint / ConvertFrom-ScreenPoint，严禁手算**（铁律）。
# 基准 1138x708 时 S=1，与旧全客户区模型重合，已验证坐标零失效。换算公式对其它尺寸也算得出，
# 但 2026-12-08 起运行只按设计尺寸 1138x708，其它尺寸不再作为运行/验收口径。
# ⚠️ 三种抓图的坐标语义（混淆高发点，2026-10-27 23:0x 用户令固化）：
#   wxshot（无 -Raw）→ 1138x708 设计位图，量出来的坐标=设计坐标，直接对照 coords.md；
#   wxshot -Raw     → 仅画布实时尺寸（无标题栏），量出的 y 是画布相对值，design_y = 55 + y/S；
#   wxocr -Task     → 在归一化设计位图上裁剪，任务区域=设计坐标，无需任何换算。
# ═══════════════════════════════════════════════════════════════════
function Get-ClientGeometry {
    param([IntPtr]$h)
    $cr = New-Object WXCommon+RECT; [WXCommon]::GetClientRect($h, [ref]$cr) | Out-Null
    $pt = New-Object WXCommon+POINT; $pt.X = 0; $pt.Y = 0; [WXCommon]::ClientToScreen($h, [ref]$pt) | Out-Null
    $W = $cr.R; $H = $cr.B; $ch = $WX_CHROME_H
    $sx = $W / $WX_DESIGN_W
    $sy = ($H - $ch) / ($WX_DESIGN_H - $ch)
    $s = [math]::Min($sx, $sy)
    # ═══ 本函数**不做任何尺寸断言**（2026-11-01 22:3x 用户定版：S 上下界 + -Exact 全删）═══
    # 2026-12-08 用户口径变更：**运行只按设计尺寸 1138x708**，不再支持窗口缩放；本函数与换算函数
    #   保留，只作历史兼容、不再维护，原口径「只要客户区宽 ≥1000，任意尺寸都能跑」作废。
    # 代码行为不变：本函数仍不做尺寸断言、仍按实时几何等比换算；唯一守卫是 Test-WxMinClientW
    #   的「宽 <1000 → ExitCode 7」（2026-11-08 由 800 抬高），属历史兜底，不代表支持 1000 以上任意尺寸。
    # 尺寸对不对是开工前的事：运行前把窗口调回 1138x708，别靠换算去凑非设计尺寸。
    # 删掉的两条（别再捡回来）：
    #   · -Exact：要求客户区精确等于 1138x708，**全项目零调用者**的死开关。
    #   · S ∈ [0.40, 2.0]：下界够不着（宽 1000 时 S≈0.879，要掉到 0.40 需宽 455，早被 1000 线拦）；
    #     上界**会误伤正常用法**——2560x1440 窗口拉满时 S≈2.12 > 2.0，一最大化就误报停机。
    # 若将来真出现「宽够但高被压极矮」（S 被高度拖小）的畸形窗口，也不必在此断言：
    #   OCR 会读空 → 探针报 ERR → 调用方照常停机，且带 STOP 原因。
    $offX = ($W - $WX_DESIGN_W * $s) / 2
    # 画布物理顶边（2026-10-28 用户定版：游戏画布在标题栏下方区域**垂直居中**，上下黑条等宽）。
    # 垂直富余 = (H-55) - 653*S，恒 >=0（S 取 min 保证）；画布顶 = 55 + 富余/2。
    # ⚠️ OFFY 保持 = chrome(55)：历史档案坐标体系以「顶贴模型」语言标定，点击换算沿用旧语义
    #    （标定偏差与换算偏差互相抵消，实测准确，禁动）；CANVASTOP 仅供抓图归一化使用，
    #    保证归一化位图内容与窗口尺寸无关（根治 OCR 区域随缩放漂移）。
    $canvasTop = $ch + (($H - $ch) - ($WX_DESIGN_H - $ch) * $s) / 2
    [pscustomobject]@{ W = $W; H = $H; OX = $pt.X; OY = $pt.Y; S = $s; SX = $sx; SY = $sy; OFFX = $offX; OFFY = $ch; CANVASTOP = $canvasTop; CHROME = $ch }
}

# ---- 设计坐标 → 屏幕坐标（点击/采样前调用）----
# ⚠️ 唯一换算入口：设计坐标→屏幕一律走本函数，严禁在调用方手算 55px 偏移（见上方模型注释）
# 纵向：设计 0-54 行=标题栏（固定 55px 不缩放），画布行自设计 55 起以 S 缩放
function ConvertTo-ScreenPoint {
    param($g, [int]$x, [int]$y)
    [pscustomobject]@{
        X = [int][math]::Round($g.OX + $g.OFFX + $x * $g.S)
        Y = [int][math]::Round($g.OY + $g.OFFY + ($y - $g.OFFY) * $g.S)
    }
}

# ---- 屏幕坐标 → 设计坐标（诊断/截图标定用）----
# ⚠️ 唯一换算入口：屏幕坐标→设计一律走本函数（标定脚本也必须调它），严禁手算（见上方模型注释）
function ConvertFrom-ScreenPoint {
    param($g, [int]$x, [int]$y)
    [pscustomobject]@{
        X = [int][math]::Round(($x - $g.OX - $g.OFFX) / $g.S)
        Y = [int][math]::Round($g.OFFY + ($y - $g.OY - $g.OFFY) / $g.S)
    }
}

# ---- 前台守卫共享逻辑（2026-10-27 16:5x 用户定版）：检测到不在前台→log 留痕并拉回前台，
#      首拉 + 最多 2 次重试仍不在前台才判失败（是否 STOP 由调用方决定）；最小化先 SW_RESTORE。
#      log 走 Write-Host（信息流），不污染返回值管道。----
function Confirm-WxForeground([IntPtr]$h, [string]$label = 'game') {
    if ([WXCommon]::GetForegroundWindow() -eq $h) { return $true }
    Write-Host "WARN: $(Get-Date -Format 'HH:mm:ss') 检测到 $label 不在前台，拉回前台"
    if ([WXCommon]::IsIconic($h)) {
        [WXCommon]::ShowWindow($h, 9) | Out-Null    # SW_RESTORE
        Write-Host "WARN: $(Get-Date -Format 'HH:mm:ss') 窗口最小化中，已 SW_RESTORE"
    }
    for ($i = 1; $i -le 3; $i++) {                  # 首拉 + 2 次重试
        [WXCommon]::SetForegroundWindow($h) | Out-Null
        Start-Sleep -Milliseconds 600
        if ([WXCommon]::GetForegroundWindow() -eq $h) {
            Write-Host "WARN: $(Get-Date -Format 'HH:mm:ss') 第 $i 次拉回前台成功"
            return $true
        }
        Write-Host "WARN: $(Get-Date -Format 'HH:mm:ss') 第 $i 次拉回失败，仍不在前台"
    }
    return $false
}

# ---- 最小窗口宽度守卫：客户区宽 < 1000 判失败（exit 7 由调用方定）。
#      2026-12-08 起这是**历史兜底**：运行只按设计尺寸 1138x708（见 run-environment-pitfalls.md §4），
#      不再承诺其它尺寸；保留原值不改。旧理由（别再往下调）：
#      ① 800~999 这档缩放丢像素、1px 容差余量被压到 0.05 以内；
#      ② 1000 宽以下看不清关卡名，无操作价值。
#      历史：2026-10-27 定 800；2026-11-08 抬到 1000。
#      wxocr -Img 离线路径不受此限（不涉实时窗口）。----
$WX_MIN_CLIENT_W = 1000
function Test-WxMinClientW([int]$clientW) {
    if ($clientW -lt $WX_MIN_CLIENT_W) {
        Write-Host "WARN: client width $clientW < $WX_MIN_CLIENT_W（小窗缩放余量不足，用户定版停机线）"
        return $false
    }
    return $true
}

# ---- 运行尺寸强制对齐（2026-12-08 用户定版：只按设计尺寸 1138x708 运行）----
# 任务入口统一调用 Assert-WxDesignSize：客户区不是设计尺寸就自动调回，调不回来由调用方 exit 7。
#   · 已达标：只多一次 GetClientRect，约 10ms
#   · 不符：先还原（最小化/最大化状态改不了尺寸）→ 按 chrome 差值 SetWindowPos → 等 800ms 回读
#   · 回读差超容差就重试，共 2 次；仍不符返回 Ok=$false（禁止带错尺寸继续点）
# 只动窗口尺寸与位置：带 SWP_NOZORDER(0x0004) 不改 Z 序、带 SWP_NOACTIVATE(0x0010) 不激活窗口
#   （缺 NOACTIVATE 时 SetWindowPos 会顺带把目标窗口激活，抢走操作员当前焦点，2026-12-08 修）。
# -Img 离线验图路径不调用本函数（没有实时窗口）。
function Confirm-WxDesignSize {
    param([int]$Pid2 = 0, [int]$Tolerance = 2, [int]$WaitMs = 800, [int]$MaxAttempts = 2)
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) {
        return [pscustomobject]@{ Ok = $false; Action = 'NOWINDOW'; W = 0; H = 0; Attempts = 0; Message = 'window not found' }
    }
    $geo = Get-ClientGeometry $h
    if ([math]::Abs($geo.W - $WX_DESIGN_W) -le $Tolerance -and [math]::Abs($geo.H - $WX_DESIGN_H) -le $Tolerance) {
        return [pscustomobject]@{ Ok = $true; Action = 'OK'; W = $geo.W; H = $geo.H; Attempts = 0; Message = "client=$($geo.W)x$($geo.H)" }
    }
    $before = "$($geo.W)x$($geo.H)"
    $geo2 = $geo
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        if ([WXCommon]::IsIconic($h)) { [WXCommon]::ShowWindow($h, 9) | Out-Null; Start-Sleep -Milliseconds 300 }
        if ([WXCommon]::IsZoomed($h)) { [WXCommon]::ShowWindow($h, 9) | Out-Null; Start-Sleep -Milliseconds 300 }
        $geo = Get-ClientGeometry $h
        $wr = New-Object WXCommon+RECT
        [WXCommon]::GetWindowRect($h, [ref]$wr) | Out-Null
        $chromeW = ($wr.R - $wr.L) - $geo.W
        $chromeH = ($wr.B - $wr.T) - $geo.H
        $null = [WXCommon]::SetWindowPos($h, [IntPtr]::Zero, $wr.L, $wr.T, $WX_DESIGN_W + $chromeW, $WX_DESIGN_H + $chromeH, 0x0014)  # SWP_NOZORDER|SWP_NOACTIVATE
        Start-Sleep -Milliseconds $WaitMs
        $geo2 = Get-ClientGeometry $h
        if ([math]::Abs($geo2.W - $WX_DESIGN_W) -le $Tolerance -and [math]::Abs($geo2.H - $WX_DESIGN_H) -le $Tolerance) {
            Write-Host "FIX: 客户区 $before -> $($geo2.W)x$($geo2.H)（第 $attempt 次，目标 $($WX_DESIGN_W)x$($WX_DESIGN_H)）"
            return [pscustomobject]@{ Ok = $true; Action = 'RESIZED'; W = $geo2.W; H = $geo2.H; Attempts = $attempt; Message = "client=$($geo2.W)x$($geo2.H)" }
        }
    }
    return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; W = $geo2.W; H = $geo2.H; Attempts = $MaxAttempts; Message = "client=$($geo2.W)x$($geo2.H) 与设计 $($WX_DESIGN_W)x$($WX_DESIGN_H) 不符（已尝试 $MaxAttempts 次）" }
}

# 一行式入口：找不到窗口只告警（交给脚本原有窗口检查），尺寸对不齐返回 $false（调用方 exit 7）。
function Assert-WxDesignSize {
    param([int]$Pid2 = 0)
    $fit = Confirm-WxDesignSize -Pid2 $Pid2
    if ($fit.Action -eq 'NOWINDOW') { Write-Host 'WARN: 窗口未找到，跳过尺寸对齐'; return $true }
    if (-not $fit.Ok) {
        Write-Host "ERR: 窗口尺寸无法对齐设计尺寸（$($fit.Message)）"
        return $false
    }
    return $true
}

# ---- 礼包弹窗探测配置（2026-10-31 用户定版：弹窗一律归 wxpopup 判，wxprobe 只管场景状态）----
# 表驱动：以后遇到新礼包弹窗，标定完在这里追加一行即可，禁止在各脚本里散落坐标/阈值（单源）。
# 采样口径固定 x+=2 / y 逐行，阈值 = 全分辨率标定值 ÷ 2。
# 匹配顺序=数组顺序，先特异后兜底：带 Tag 的（如金卡，靠底部「今日不再弹出」白字区分）必须排在无 Tag 的前面。
#   CloseX/Y  = 关闭按钮（newbie 左上红叉 / jinka 左上金叉）
#   UncheckX/Y= 关闭前要点的勾选框（0,0 = 无）
#   Tag*      = 区分信号区与最小命中（TagMin=0 表示不判）
$WX_PACK_PROBES = @(
    # 金卡特权 ¥68：金钮区与 newbie 重合（实测宽谓词 5287 / 严谓词 4888），靠底部「今日不再弹出」白字区分（实测 309，新手礼包同区 0）
    # 金叉实测 bbox (273,201)-(295,221) → 中心 (284,211)；勾选框 (568,622) 为文字左界 585 左移推算
    # 2026-10-31 实机验证：金叉坐标点击后弹窗正确关闭 ✓；勾选已执行，能否生效需次日观察
    @{ Kind = 'jinka';  X0 = 529; Y0 = 520; X1 = 763; Y1 = 603; MinHit = 3000
       CloseX = 284; CloseY = 211; UncheckX = 568; UncheckY = 622
       TagX0 = 585; TagY0 = 612; TagX1 = 665; TagY1 = 635; TagMin = 150 }
    # 勇士启程 ¥30：全分辨率实测 9622 / 关闭后 2754；红叉 (160,192)
    # MinHit 1500→3000（2026-10-31 实机）：主城酒馆背景金钮区实测 1545 会误报，真弹窗 5101 仍有 1.7 倍余量
    @{ Kind = 'newbie'; X0 = 529; Y0 = 520; X1 = 763; Y1 = 603; MinHit = 3000
       CloseX = 160; CloseY = 192; UncheckX = 0; UncheckY = 0
       TagX0 = 0; TagY0 = 0; TagX1 = 0; TagY1 = 0; TagMin = 0 }
)
$WX_PRED_GOLD = { param($c) $c.R -ge 170 -and $c.G -ge 120 -and $c.B -le 140 -and ($c.R - $c.B) -ge 60 }
$WX_PACK_CLOSE_X = 160; $WX_PACK_CLOSE_Y = 192   # 兼容旧引用（新手礼包红叉）

# ---- 位图像素缓冲（2026-10-31 性能重写，wxprobe / wxpopup 共用）----
# 逐像素 $bmp.GetPixel() 单次 ~0.2ms，一笔 probe 4.3 万次 ≈ 9s；改 LockBits 一次取整图字节后按索引读。
# 锁位用图像自身 PixelFormat（24bpp=Rgb / 32bpp=Argb 都是 BGR 顺序），不做格式转换，避免 ±1 色彩漂移。
$script:PxBuf = $null; $script:PxStride = 0; $script:PxBpp = 4
function Init-PxBuf([System.Drawing.Bitmap]$bmp) {
    $rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
    $bpp = [int]([System.Drawing.Image]::GetPixelFormatSize($bmp.PixelFormat) / 8)
    $work = $bmp; $disposeWork = $false
    if ($bpp -lt 3) {
        $work = New-Object System.Drawing.Bitmap $bmp.Width, $bmp.Height, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $gg = [System.Drawing.Graphics]::FromImage($work)
        $gg.DrawImage($bmp, 0, 0, $bmp.Width, $bmp.Height); $gg.Dispose()
        $bpp = 4; $disposeWork = $true
    }
    $data = $work.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $work.PixelFormat)
    $script:PxStride = $data.Stride
    $script:PxBpp = $bpp
    $script:PxBuf = New-Object byte[] ($data.Stride * $bmp.Height)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $script:PxBuf, 0, $script:PxBuf.Length)
    $work.UnlockBits($data)
    if ($disposeWork) { $work.Dispose() }
}
# 区域内计数：stepX/stepY 采样步长；pred: 1=金按钮 3=白 5=town金 7=严金(gold2)
function Count-PxBox([int]$x0, [int]$y0, [int]$x1, [int]$y1, [int]$pred, [int]$stepX = 1, [int]$stepY = 1) {
    $buf = $script:PxBuf; $st = $script:PxStride; $bp = $script:PxBpp; $n = 0
    for ($y = $y0; $y -le $y1; $y += $stepY) {
        $row = $y * $st
        for ($x = $x0; $x -le $x1; $x += $stepX) {
            $i = $row + ($x * $bp)
            $b = $buf[$i]; $g = $buf[$i+1]; $r = $buf[$i+2]
            if ($pred -eq 1) { if ($r -gt 200 -and $g -gt 140 -and $b -lt 110 -and ($r-$b) -gt 90) { $n++ } }
            elseif ($pred -eq 3) { if ($r -ge 205 -and $g -ge 205 -and $b -ge 205) { $n++ } }
            elseif ($pred -eq 7) { if ($r -ge 215 -and $g -ge 185 -and $b -le 120 -and ($r-$b) -ge 100) { $n++ } }
            else { if ($r -ge 170 -and $g -ge 120 -and $b -le 140 -and ($r-$b) -ge 60) { $n++ } }
        }
    }
    return $n
}

# ---- OCR 关键字 N 字命中容错（2026-10-27 20:3x 用户定版：所有 OCR 匹配点统一 N 字命中，宁宽勿严）----
# N 按关键字长度自动定：2字=2（无法再宽，1字必撞车）；3-4字=N-1（容1错字）；5-7字=3；8字+=4
# 依据：不同字段重复概率很小（用户原话）；autobtn 两词共享「自动」2字 < 3，N=3 无交叉误判
function Get-WxAutoMinHit([string]$kw) {
    $n = ($kw.ToCharArray() | Select-Object -Unique).Count
    if ($n -le 2) { return $n }
    if ($n -le 4) { return $n - 1 }
    if ($n -le 7) { return 3 }
    return 4
}
# 字符池命中判定：pool 去重字符在 text 中命中数 >= minhit 即 $true；minhit<=0 时按长度自动定
function Test-WxKwHit([string]$text, [string]$pool, [int]$minhit = 0) {
    if ($minhit -lt 1) { $minhit = Get-WxAutoMinHit $pool }
    $cnt = 0
    foreach ($ch in ($pool.ToCharArray() | Select-Object -Unique)) { if ($text.Contains([string]$ch)) { $cnt++ } }
    return ($cnt -ge $minhit)
}

# ---- 最近邻缩放：保留原始 RGB，避免插值灰度污染色彩阈值与白掩码 ----
function Resize-WxBitmapNearest {
    param([System.Drawing.Bitmap]$src, [int]$w, [int]$h)
    if ($src.Width -eq $w -and $src.Height -eq $h) { return $src }
    $dst = New-Object System.Drawing.Bitmap $w, $h
    $gr = [System.Drawing.Graphics]::FromImage($dst)
    $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $gr.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    $gr.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, $w, $h))
    $gr.Dispose()
    return $dst
}

# ---- 实时抓图并归一化回设计尺寸：后续像素判定/模板匹配零改动 ----
# 只抓游戏画布区（客户区去掉 55px 标题栏），归一化到 1138x653 后贴回 1138x708 画布、
# 顶部 0-54 行填白（模拟标题栏）——输出即标准设计坐标位图，所有区域常量零改动。
# -Raw 保留画布实时尺寸（诊断缩放用；不含标题栏）。
function Get-DesignBitmap {
    param($g, [switch]$Raw)
    $vw = [int][math]::Round($WX_DESIGN_W * $g.S)
    $vh = [int][math]::Round(($WX_DESIGN_H - $g.CHROME) * $g.S)
    $cx = [int][math]::Round($g.OFFX)
    $src = New-Object System.Drawing.Bitmap $vw, $vh
    $gr = [System.Drawing.Graphics]::FromImage($src)
    # 从画布真实顶边（垂直居中位置）抓取，归一化后内容与窗口尺寸无关（2026-10-28 根治）
    $gr.CopyFromScreen($g.OX + $cx, $g.OY + $g.CANVASTOP, 0, 0, (New-Object System.Drawing.Size $vw, $vh))
    $gr.Dispose()
    if ($Raw) { return $src }
    $canvas = Resize-WxBitmapNearest $src $WX_DESIGN_W ($WX_DESIGN_H - $g.CHROME)
    if (-not [object]::ReferenceEquals($canvas, $src)) { $src.Dispose() }
    $dst = New-Object System.Drawing.Bitmap $WX_DESIGN_W, $WX_DESIGN_H
    $g2 = [System.Drawing.Graphics]::FromImage($dst)
    $g2.Clear([System.Drawing.Color]::White)
    $g2.DrawImage($canvas, 0, $g.CHROME)
    $g2.Dispose()
    if (-not [object]::ReferenceEquals($canvas, $dst)) { $canvas.Dispose() }
    return $dst
}

# ---- 抓取设计坐标区域并归一化到该区域设计尺寸（自动战斗按钮等小区域用）----
# 纵向按画布映射：screen_y = OY + 画布顶(垂直居中) + (design_y-55)*S（区域恒在设计 55 行以下）
function Get-DesignRegion {
    param($g, [int]$x0, [int]$y0, [int]$x1, [int]$y1)
    $dw = $x1 - $x0 + 1; $dh = $y1 - $y0 + 1
    $sw = [math]::Max(1, [int][math]::Round($dw * $g.S))
    $sh = [math]::Max(1, [int][math]::Round($dh * $g.S))
    $sx = [int][math]::Round($g.OFFX + $x0 * $g.S)
    $sy = [int][math]::Round($g.CANVASTOP + ($y0 - $g.CHROME) * $g.S)
    $src = New-Object System.Drawing.Bitmap $sw, $sh
    $gr = [System.Drawing.Graphics]::FromImage($src)
    $gr.CopyFromScreen($g.OX + $sx, $g.OY + $sy, 0, 0, (New-Object System.Drawing.Size $sw, $sh))
    $gr.Dispose()
    $dst = Resize-WxBitmapNearest $src $dw $dh
    if (-not [object]::ReferenceEquals($dst, $src)) { $src.Dispose() }
    return $dst
}

# ---- 资产目录（包内相对定位，禁止绝对路径）----
function Get-WxAssetsDir { Join-Path (Split-Path -Parent $PSScriptRoot) 'assets' }

# ---- 自动战斗按钮模板匹配（唯一判据=按钮文字；与血量/tip/底色零关系）----
function Get-WxBmpMask([System.Drawing.Bitmap]$b, [int]$ox, [int]$oy, [int]$w = 0, [int]$h = 0) {
    # w/h 省略时用自动战斗按钮区尺寸（历史调用点零改动）；传值则按指定尺寸取样（齿轮等其它模板用）
    if ($w -le 0) { $w = $WX_BTN_X1 - $WX_BTN_X0 + 1 }
    if ($h -le 0) { $h = $WX_BTN_Y1 - $WX_BTN_Y0 + 1 }
    $m = New-Object bool[] ($w * $h)
    for ($y = 0; $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) {
        $c = $b.GetPixel($ox + $x, $oy + $y)
        if ($c.R -gt 170 -and $c.G -gt 170 -and $c.B -gt 170) { $m[$y * $w + $x] = $true }
    } }
    return $m
}
function Get-WxJaccard($a, $b) {
    $inter = 0; $uni = 0
    for ($i = 0; $i -lt $a.Count; $i++) {
        if ($a[$i] -or $b[$i]) { $uni++ }
        if ($a[$i] -and $b[$i]) { $inter++ }
    }
    if ($uni -eq 0) { return 1.0 }
    return 1.0 - ($inter / $uni)
}

# ---- 容差匹配距离（2026-11-08 19:2x 新增，根治窗口缩放诱发的一像素错位）----
# 为什么需要：Get-WxJaccard 要求像素**完全重合**，白掩码只占区域 15~20%，对 1px 错位极端敏感——
#   同一张图人为平移 1px，实测 0.000 → 0.520（横）/0.472（纵）。而窗口不是设计尺寸时，1px 错位是必然的：
#     ① Get-DesignBitmap 抓图起点用 Round(OFFX)，左右黑边 0.51px 被取整成 1px，整幅左移半像素；
#     ② raw 1023 → 设计 1138 是非整数倍（×1.11241），最近邻按 1.1124 复制行列，局部相位在 0~1.1px 摆动，
#        所以错位**不是整体统一平移**，容差搜索的 dx/dy 补偿不掉。
#   ⇒ 实测窗口 1024x642（S=0.899）自动按钮 Jaccard 0.481（离阈值 0.60 只剩 0.12），加 1px 容差后 0.024。
# 算法：双向 F1，双方各自的像素只要落在对方 r 像素邻域内就算命中；返回 1-F1（越小越像）。
#   不用显式膨胀数组（省一次分配）：逐点查邻域即可，白点约 500 个，单次约 15~30ms。
# 实测分离度（1px）：正样本 0.000~0.079 / 负样本（主城、选角页、关卡详情页）0.888~1.000。
function Get-WxTolDist {
    param($live, $tpl, [int]$w, [int]$h, [int]$r = 1)
    $nl = 0; $nt = 0; $hitL = 0; $hitT = 0
    for ($y = 0; $y -lt $h; $y++) {
        $y0 = $y - $r; if ($y0 -lt 0) { $y0 = 0 }
        $y1 = $y + $r; if ($y1 -ge $h) { $y1 = $h - 1 }
        for ($x = 0; $x -lt $w; $x++) {
            $i = $y * $w + $x
            $lv = $live[$i]; $tv = $tpl[$i]
            if (-not $lv -and -not $tv) { continue }
            $x0 = $x - $r; if ($x0 -lt 0) { $x0 = 0 }
            $x1 = $x + $r; if ($x1 -ge $w) { $x1 = $w - 1 }
            if ($lv) {
                $nl++
                if ($tv) { $hitL++ }
                else {
                    $found = $false
                    for ($yy = $y0; $yy -le $y1 -and -not $found; $yy++) {
                        $base = $yy * $w
                        for ($xx = $x0; $xx -le $x1; $xx++) { if ($tpl[$base + $xx]) { $found = $true; break } }
                    }
                    if ($found) { $hitL++ }
                }
            }
            if ($tv) {
                $nt++
                if ($lv) { $hitT++ }
                else {
                    $found = $false
                    for ($yy = $y0; $yy -le $y1 -and -not $found; $yy++) {
                        $base = $yy * $w
                        for ($xx = $x0; $xx -le $x1; $xx++) { if ($live[$base + $xx]) { $found = $true; break } }
                    }
                    if ($found) { $hitT++ }
                }
            }
        }
    }
    if ($nl -eq 0 -or $nt -eq 0) { return 1.0 }
    $p = $hitL / $nl; $rc = $hitT / $nt
    if (($p + $rc) -eq 0) { return 1.0 }
    return 1.0 - (2 * $p * $rc / ($p + $rc))
}
function Import-WxBtnTemplates {
    $a = Get-WxAssetsDir
    $gw = $WX_GEAR_X1 - $WX_GEAR_X0 + 1; $gh = $WX_GEAR_Y1 - $WX_GEAR_Y0 + 1
    @{
        Off  = Get-WxBmpMask (New-Object System.Drawing.Bitmap "$a\btn_auto_off.png") 0 0
        On   = Get-WxBmpMask (New-Object System.Drawing.Bitmap "$a\btn_auto_on.png") 0 0
        Gear = Get-WxBmpMask (New-Object System.Drawing.Bitmap "$a\btn_gear.png") 0 0 $gw $gh
    }
}
