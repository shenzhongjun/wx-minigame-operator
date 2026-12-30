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
  [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
  [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFO lpmi);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }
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

# ---- 窗口位置夹紧到所在显示器工作区（2026-12-30 新增）----
# 纯计算目标左上角：窗口比工作区窄/矮时收进工作区，比工作区还大时贴左上。
function Get-WxClampedWindowPoint {
    param([int]$WinL, [int]$WinT, [int]$WinR, [int]$WinB, [int]$WorkL, [int]$WorkT, [int]$WorkR, [int]$WorkB)
    $winW = $WinR - $WinL
    $winH = $WinB - $WinT
    $targetX = $WinL
    $targetY = $WinT
    if ($winW -gt ($WorkR - $WorkL)) { $targetX = $WorkL }
    elseif ($WinL -lt $WorkL) { $targetX = $WorkL }
    elseif ($WinR -gt $WorkR) { $targetX = $WorkR - $winW }
    if ($winH -gt ($WorkB - $WorkT)) { $targetY = $WorkT }
    elseif ($WinT -lt $WorkT) { $targetY = $WorkT }
    elseif ($WinB -gt $WorkB) { $targetY = $WorkB - $winH }
    [pscustomobject]@{ X = $targetX; Y = $targetY; Moved = ($targetX -ne $WinL -or $targetY -ne $WinT) }
}

# 回读窗口外框确认完整落在工作区内（留 Tolerance 容边框像素）；失败明确返回 Ok=$false，由上层 exit 7 停手。
function Confirm-WxWindowPosition {
    param([IntPtr]$h, [int]$WaitMs = 300, [int]$Tolerance = 2)
    if ($h -eq [IntPtr]::Zero) { return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; Message = 'window handle is zero' } }
    if ([WXCommon]::IsIconic($h)) { [WXCommon]::ShowWindow($h, 9) | Out-Null; Start-Sleep -Milliseconds 300 }
    $wr = New-Object WXCommon+RECT
    [WXCommon]::GetWindowRect($h, [ref]$wr) | Out-Null
    $mon = [WXCommon]::MonitorFromWindow($h, 2)  # MONITOR_DEFAULTTONEAREST
    $mi = New-Object WXCommon+MONITORINFO
    $mi.cbSize = [Runtime.InteropServices.Marshal]::SizeOf($mi)
    if ($mon -eq [IntPtr]::Zero -or -not [WXCommon]::GetMonitorInfo($mon, [ref]$mi)) {
        return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; Message = 'GetMonitorInfo failed, cannot verify work area' }
    }
    $wk = $mi.rcWork
    $cl = Get-WxClampedWindowPoint -WinL $wr.L -WinT $wr.T -WinR $wr.R -WinB $wr.B -WorkL $wk.L -WorkT $wk.T -WorkR $wk.R -WorkB $wk.B
    if (-not $cl.Moved) {
        return [pscustomobject]@{ Ok = $true; Action = 'OK'; Message = "pos=$($wr.L),$($wr.T)" }
    }
    # SWP_NOSIZE(0x0001)|SWP_NOZORDER(0x0004)|SWP_NOACTIVATE(0x0010)=0x0015：只移位置，不改尺寸、不抢焦点。
    $setOk = [WXCommon]::SetWindowPos($h, [IntPtr]::Zero, $cl.X, $cl.Y, 0, 0, 0x0015)
    Start-Sleep -Milliseconds $WaitMs
    $wr2 = New-Object WXCommon+RECT
    [WXCommon]::GetWindowRect($h, [ref]$wr2) | Out-Null
    $inWork = ($wr2.L -ge ($wk.L - $Tolerance)) -and ($wr2.T -ge ($wk.T - $Tolerance)) -and
              ($wr2.R -le ($wk.R + $Tolerance)) -and ($wr2.B -le ($wk.B + $Tolerance))
    if ($setOk -and $inWork) {
        Write-Host "FIX: 窗口外框越界已移回工作区 ($($wr.L),$($wr.T)) -> ($($wr2.L),$($wr2.T))"
        return [pscustomobject]@{ Ok = $true; Action = 'MOVED'; Message = "pos=$($wr2.L),$($wr2.T)" }
    }
    return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; Message = "窗口仍在工作区外（rect=$($wr2.L),$($wr2.T),$($wr2.R),$($wr2.B)；work=$($wk.L),$($wk.T),$($wk.R),$($wk.B)，SetWindowPos=$setOk）" }
}

# ---- 运行尺寸与可见位置强制对齐（2026-12-08 定尺寸；2026-12-30 补位置夹紧）----
# 任务入口统一调用 Assert-WxDesignSize：客户区须为设计尺寸 1138x708，且窗口外框须在工作区内；调不回来 exit 7。
#   · 尺寸已达标：仍查一次窗口位置（修复「尺寸对、右边在屏幕外」直接放行的漏洞），位置正常只多一次 GetWindowRect
#   · 尺寸不符：先还原（最小化/最大化状态改不了尺寸）→ 按 chrome 差值 SetWindowPos → 等 800ms 回读，再夹紧位置
#   · 回读差超容差就重试，共 2 次；尺寸或位置仍不符返回 Ok=$false（禁止带错尺寸/越界位置继续点）
# 只动窗口尺寸与位置：带 SWP_NOZORDER(0x0004) 不改 Z 序、带 SWP_NOACTIVATE(0x0010) 不激活窗口。
# -Img 离线验图路径不调用本函数（没有实时窗口）。
function Confirm-WxDesignSize {
    param([int]$Pid2 = 0, [int]$Tolerance = 2, [int]$WaitMs = 800, [int]$MaxAttempts = 2)
    $h = Find-GameWindow -Pid2 $Pid2
    if ($h -eq [IntPtr]::Zero) {
        return [pscustomobject]@{ Ok = $false; Action = 'NOWINDOW'; W = 0; H = 0; Attempts = 0; Message = 'window not found' }
    }
    $geo = Get-ClientGeometry $h
    if ([math]::Abs($geo.W - $WX_DESIGN_W) -le $Tolerance -and [math]::Abs($geo.H - $WX_DESIGN_H) -le $Tolerance) {
        $pos = Confirm-WxWindowPosition -h $h
        if (-not $pos.Ok) {
            return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; W = $geo.W; H = $geo.H; Attempts = 0; Message = $pos.Message }
        }
        $geoNow = Get-ClientGeometry $h
        if ([math]::Abs($geoNow.W - $WX_DESIGN_W) -le $Tolerance -and [math]::Abs($geoNow.H - $WX_DESIGN_H) -le $Tolerance) {
            $act = if ($pos.Action -eq 'MOVED') { 'MOVED' } else { 'OK' }
            return [pscustomobject]@{ Ok = $true; Action = $act; W = $geoNow.W; H = $geoNow.H; Attempts = 0; Message = "client=$($geoNow.W)x$($geoNow.H); $($pos.Message)" }
        }
        $geo = $geoNow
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
            $pos = Confirm-WxWindowPosition -h $h
            if (-not $pos.Ok) {
                return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; W = $geo2.W; H = $geo2.H; Attempts = $attempt; Message = $pos.Message }
            }
            Write-Host "FIX: 客户区 $before -> $($geo2.W)x$($geo2.H)（第 $attempt 次，目标 $($WX_DESIGN_W)x$($WX_DESIGN_H)）；$($pos.Message)"
            return [pscustomobject]@{ Ok = $true; Action = 'RESIZED'; W = $geo2.W; H = $geo2.H; Attempts = $attempt; Message = "client=$($geo2.W)x$($geo2.H); $($pos.Message)" }
        }
    }
    return [pscustomobject]@{ Ok = $false; Action = 'FAIL'; W = $geo2.W; H = $geo2.H; Attempts = $MaxAttempts; Message = "client=$($geo2.W)x$($geo2.H) 与设计 $($WX_DESIGN_W)x$($WX_DESIGN_H) 不符（已尝试 $MaxAttempts 次）" }
}

# 一行式入口：找不到窗口只告警（交给脚本原有窗口检查），尺寸或位置对不齐返回 $false（调用方 exit 7）。
function Assert-WxDesignSize {
    param([int]$Pid2 = 0)
    $fit = Confirm-WxDesignSize -Pid2 $Pid2
    if ($fit.Action -eq 'NOWINDOW') { Write-Host 'WARN: 窗口未找到，跳过尺寸对齐'; return $true }
    if (-not $fit.Ok) {
        Write-Host "ERR: 窗口尺寸或位置无法对齐（$($fit.Message)）"
        return $false
    }
    return $true
}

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


