# _wxcommon.ps1 — pet-reroll 公共库
# 单一真相源：设计尺寸、窗口查找、客户区几何、设计坐标换算、OCR 关键字容错、设计位图抓取。
# 所有运行时脚本 dot-source 本文件，禁止在脚本内复制 P/Invoke 样板或区域常量。

# ---- 配置区（设计坐标系）----
# 设计坐标系：OCR 区域与点击坐标均以 1138x708 为基准，运行时由 Get-ClientGeometry 换算到实时屏幕。
$WX_DESIGN_W = 1138
$WX_DESIGN_H = 708
$WX_WINDOW_TITLE = '勇士之心'        # 窗口标题匹配针
# 微信小游戏内嵌标题栏（客户区顶部白条「勇士之心」+胶囊按钮）：固定高度，不随窗口缩放。
# 设计基准 1138x708 的 0-54 行即此标题栏；游戏画布=设计 55-707 行（653px 高，等比缩放）。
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
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int nCmdShow);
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

# ---- 窗口查找：Pid2>0 时在该进程内标题优先匹配；Pid2<=0 时按标题自动发现进程 ----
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
# 客户区 = 顶部 55px 微信内嵌标题栏（固定不缩放） + 游戏画布（等比缩放，横向/垂直居中留边）。
# 设计坐标系 1138x708：0-54 行占位标题栏，游戏内容在设计 55-707 行（1138x653）。
# 画布缩放 S = min(W/1138, (H-55)/653)。
# 正向(点击)：screen_x = OX + OFFX + x*S
#             screen_y = OY + 55 + (y-55)*S
# 设计坐标→屏幕一律调 ConvertTo-ScreenPoint，严禁手算。
function Get-ClientGeometry {
    param([IntPtr]$h)
    $cr = New-Object WXCommon+RECT; [WXCommon]::GetClientRect($h, [ref]$cr) | Out-Null
    $pt = New-Object WXCommon+POINT; $pt.X = 0; $pt.Y = 0; [WXCommon]::ClientToScreen($h, [ref]$pt) | Out-Null
    $W = $cr.R; $H = $cr.B; $ch = $WX_CHROME_H
    $sx = $W / $WX_DESIGN_W
    $sy = ($H - $ch) / ($WX_DESIGN_H - $ch)
    $s = [math]::Min($sx, $sy)
    # 本函数只负责换算，不做尺寸断言；宽 <1000 由 Test-WxMinClientW 在 OCR/点击入口拦截。
    $offX = ($W - $WX_DESIGN_W * $s) / 2
    # 画布垂直居中；CANVASTOP 用于抓图归一化，OFFY 保持 55 供点击换算沿用既有坐标语义。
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

# ---- 最小窗口宽度守卫：客户区宽 < 1000 判失败（exit 7 由调用方定）----
# 小窗缩放丢像素、OCR 余量不足；宽 >=1000 才允许运行。
$WX_MIN_CLIENT_W = 1000
function Test-WxMinClientW([int]$clientW) {
    if ($clientW -lt $WX_MIN_CLIENT_W) {
        Write-Host "WARN: client width $clientW < $WX_MIN_CLIENT_W（小窗缩放余量不足，用户定版停机线）"
        return $false
    }
    return $true
}

# ---- OCR 关键字 N 字命中容错（2026-10-27 20:3x 用户定版：所有 OCR 匹配点统一 N 字命中，宁宽勿严）----
# N 按关键字长度自动定：2字=2（无法再宽，1字必撞车）；3-4字=N-1（容1错字）；5-7字=3；8字+=4
# 依据：不同字段重复概率很小（用户原话）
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

# ---- 实时抓图并归一化回设计尺寸 ----
# 只抓游戏画布区（客户区去掉 55px 标题栏），归一化到 1138x653 后贴回 1138x708 画布、顶部填白。
function Get-DesignBitmap {
    param($g)
    $vw = [int][math]::Round($WX_DESIGN_W * $g.S)
    $vh = [int][math]::Round(($WX_DESIGN_H - $g.CHROME) * $g.S)
    $cx = [int][math]::Round($g.OFFX)
    $src = New-Object System.Drawing.Bitmap $vw, $vh
    $gr = [System.Drawing.Graphics]::FromImage($src)
    # 从画布真实顶边（垂直居中位置）抓取，归一化后内容与窗口尺寸无关（2026-10-28 根治）
    $gr.CopyFromScreen($g.OX + $cx, $g.OY + $g.CANVASTOP, 0, 0, (New-Object System.Drawing.Size $vw, $vh))
    $gr.Dispose()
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
