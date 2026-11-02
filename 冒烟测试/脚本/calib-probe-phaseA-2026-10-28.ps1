# calib-probe-phaseA-2026-10-28.ps1
# Phase A: 9 张用户截图 -> 尺寸 + chrome 高度检测 + 新管线归一化位图落盘 (1138x708 PNG)
# 归一化语义 = Get-DesignBitmap (v1.1.11 CANVASTOP 垂直居中管线)，修复 wxprobe -Img 旧整图直缩
# 输出目录: probe-recrop-2026-10-28\norm\{state}.png
# 注意: 本文件曾因无 BOM 被 GBK 误读致中文路径乱化（产物曾落乱码目录，已迁移清理）；
#       现为修正后干净版本，产物已就位正确路径，重跑仅作幂等复核。
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$srcDir = "C:\Users\zhouyijie\.workbuddy\clipboard-images"
$outDir = "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$map = [ordered]@{
  "827Z" = "town";      "830Z" = "charsel";  "832Z" = "tower";
  "835Z" = "battleOFF"; "836Z" = "battleON"; "839Z" = "settle2col";
  "841Z" = "settle3col";"844Z" = "popupTop"; "847Z" = "login"
}

function Find-ChromeH($bmp) {
  # 标题「勇士之心」白字行定位: 中央 |x-W/2|<250 内白像素(RGB>200)行组，首个行组
  $W = $bmp.Width
  $rows = @()
  for ($y = 0; $y -lt 100; $y++) {
    $n = 0
    for ($x = [int]($W/2)-250; $x -lt [int]($W/2)+250; $x += 2) {
      $c = $bmp.GetPixel($x, $y)
      if ($c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200) { $n++ }
    }
    if ($n -ge 4) { $rows += $y }
  }
  if ($rows.Count -eq 0) { return -1 }
  $t0 = $rows[0]; $t1 = $rows[0]
  foreach ($r in $rows) { if ($r - $t1 -le 2) { $t1 = $r } else { break } }
  return $t0 + $t1 + 1   # 文字垂直中心 ≈ chrome/2
}

foreach ($k in $map.Keys) {
  $f = Join-Path $srcDir ("clipboard-2026-10-28T07-16-06-" + $k + "*.jpg")
  $path = (Get-ChildItem $f | Select-Object -First 1).FullName
  $bmp = New-Object System.Drawing.Bitmap $path
  $W = $bmp.Width; $H = $bmp.Height
  $chrome = Find-ChromeH $bmp
  $sx = $W / 1138.0; $sy = ($H - $chrome) / 653.0
  $s = [math]::Min($sx, $sy)
  $slack = ($H - $chrome) - 653.0 * $s
  $canvasTop = $chrome + $slack / 2.0
  "{0}: {1}x{2} chrome={3} S={4} slack={5} canvasTop={6}" -f $map[$k], $W, $H, $chrome, [math]::Round($s,4), [math]::Round($slack,1), [math]::Round($canvasTop,1)
  $vw = [int][math]::Round(1138 * $s); $vh = [int][math]::Round(653 * $s)
  $cx = [int][math]::Round(($W - $vw) / 2.0); $cy = [int][math]::Round($canvasTop)
  $src = New-Object System.Drawing.Bitmap $vw, $vh
  $gr = [System.Drawing.Graphics]::FromImage($src)
  $gr.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0,0,$vw,$vh), $cx, $cy, $vw, $vh, [System.Drawing.GraphicsUnit]::Pixel)
  $gr.Dispose()
  $canvas = Resize-WxBitmapNearest $src 1138 653
  if (-not [object]::ReferenceEquals($canvas, $src)) { $src.Dispose() }
  $dst = New-Object System.Drawing.Bitmap 1138, 708
  $g2 = [System.Drawing.Graphics]::FromImage($dst)
  $g2.Clear([System.Drawing.Color]::White)
  $g2.DrawImage($canvas, 0, 55)
  $g2.Dispose(); $canvas.Dispose(); $bmp.Dispose()
  $out = Join-Path $outDir ($map[$k] + ".png")
  $dst.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $dst.Dispose()
  "   saved -> $out"
}
"DONE"
