# jinka-calib-20261031.ps1 — 金卡特权礼包弹窗标定（开发侧，2026-10-31）
# 用途：抓设计坐标图 + 扫描三个控件（左上金叉 / ¥68 金色按钮 / 「今日不再弹出」复选框）的精确 bbox 中心
# 用法：powershell -File jinka-calib-20261031.ps1            # 实时抓图并存档
#       powershell -File jinka-calib-20261031.ps1 -Img xxx.png  # 分析已有图
param([string]$Img = "")
$ErrorActionPreference = 'Stop'
$scriptsDir = 'C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $scriptsDir '_wxcommon.ps1')

if ($Img -eq "") {
  $h = Find-GameWindow -Pid2 0
  if ($h -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
  # 前台守卫（必须）：Get-DesignBitmap 不做前台检查，窗口被遮挡时会抓到上层窗口画面
  if (-not (Confirm-WxForeground $h 'calib')) { "ERR: 游戏不在前台，抓图会取到遮挡画面"; exit 7 }
  $geo = Get-ClientGeometry $h
  "client=$($geo.W)x$($geo.H) scale=$([math]::Round($geo.S,4))"
  $bmp = Get-DesignBitmap $geo
  $out = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\运行截图\金卡特权礼包弹窗-$(Get-Date -Format 'yyyyMMdd-HHmmss').png"
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  "saved=$out"
} else {
  $bmp = New-Object System.Drawing.Bitmap $Img
  "img=$($bmp.Width)x$($bmp.Height)"
}

$rect = New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height
$data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $bmp.PixelFormat)
$bpp = [int]([System.Drawing.Image]::GetPixelFormatSize($bmp.PixelFormat) / 8)
$stride = $data.Stride
$buf = New-Object byte[] ($stride * $bmp.Height)
[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $buf, 0, $buf.Length)
$bmp.UnlockBits($data)

function ScanBox([int]$x0, [int]$y0, [int]$x1, [int]$y1, [string]$kind) {
  $minX = 99999; $minY = 99999; $maxX = -1; $maxY = -1; $n = 0
  for ($y = $y0; $y -le $y1; $y++) {
    $row = $y * $stride
    for ($x = $x0; $x -le $x1; $x++) {
      $i = $row + $x * $bpp
      $b = $buf[$i]; $g = $buf[$i+1]; $r = $buf[$i+2]
      $hit = $false
      if ($kind -eq 'gold') { $hit = ($r -ge 180 -and $g -ge 130 -and $b -le 130 -and ($r - $b) -ge 80) }
      elseif ($kind -eq 'gold2') { $hit = ($r -ge 215 -and $g -ge 185 -and $b -le 120 -and ($r - $b) -ge 100) }
      elseif ($kind -eq 'red') { $hit = ($r -ge 150 -and $g -le 110 -and $b -le 110 -and ($r - $g) -ge 80) }
      elseif ($kind -eq 'white') { $hit = ($r -ge 205 -and $g -ge 205 -and $b -ge 205) }
      if ($hit) {
        $n++
        if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }
        if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }
      }
    }
  }
  if ($n -eq 0) { return "  $kind : n=0 区域无命中" }
  $cx = [int](($minX + $maxX) / 2); $cy = [int](($minY + $maxY) / 2)
  return "  $kind : n=$n bbox=($minX,$minY)-($maxX,$maxY) center=($cx,$cy)"
}

"--- 左上金叉（预估区 250-350 / 160-260）---"
ScanBox 250 160 350 260 'gold'
"--- ¥68 金色按钮（预估区 620-860 / 505-590）---"
ScanBox 620 505 860 590 'gold'
"--- 今日不再弹出 复选框（预估区 520-620 / 575-645）---"
ScanBox 520 575 620 645 'white'
ScanBox 520 575 620 645 'gold'

# 字符密度图：每 step 像素一格，'#'=白/亮 '+'=金 '.'=暗，用于肉眼定位小控件
function DumpMap([int]$x0, [int]$y0, [int]$x1, [int]$y1, [int]$step, [string]$title) {
  ""; "=== $title ($x0,$y0)-($x1,$y1) step=$step ==="
  $hdr = "     "
  for ($x = $x0; $x -le $x1; $x += $step) { $hdr += [string]([int]($x / 10) % 10) }
  $hdr
  for ($y = $y0; $y -le $y1; $y += $step) {
    $line = "{0,4} " -f $y
    for ($x = $x0; $x -le $x1; $x += $step) {
      $i = ($y * $stride) + ($x * $bpp)
      if ($i + 2 -ge $buf.Length) { $line += '?'; continue }
      $b = $buf[$i]; $g = $buf[$i+1]; $r = $buf[$i+2]
      if ($r -ge 200 -and $g -ge 200 -and $b -ge 200) { $line += '#' }
      elseif ($r -ge 170 -and $g -ge 120 -and $b -le 140 -and ($r - $b) -ge 60) { $line += '+' }
      elseif ($r -lt 90 -and $g -lt 90 -and $b -lt 90) { $line += '.' }
      else { $line += ' ' }
    }
    $line
  }
}

# 两弹窗区分特征对比：红叉区(新手礼包) vs 金叉区(金卡特权)
"--- 区分特征对比 ---"
"红叉区 (152,184)-(168,200):"
ScanBox 152 184 168 200 'red'
ScanBox 152 184 168 200 'gold'
"金叉区 (270,198)-(300,225):"
ScanBox 270 198 300 225 'red'
ScanBox 270 198 300 225 'gold'
"Y30 金钮区 (529,520)-(763,603) 采样:"
ScanBox 529 520 763 603 'gold2'
"今日不再弹出 文字区 (585,612)-(665,635) [金卡特有]:"
ScanBox 585 612 665 635 'white'
