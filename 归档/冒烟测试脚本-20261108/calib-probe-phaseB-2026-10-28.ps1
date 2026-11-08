# calib-probe-phaseB-2026-10-28.ps1
# Phase B: 归一化 PNG (1138x708) 上离线实测 probe 特征
# 输出: 每状态 旧区域旧阈值 debug 值 + 各特征真实 bbox
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$dir = "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm"
$states = @("town","charsel","tower","battleOFF","battleON","settle2col","settle3col","popupTop","login")

function CountPixels($bmp,[int]$x0,[int]$y0,[int]$x1,[int]$y1,[scriptblock]$pred) {
  $n = 0
  for ($y=$y0; $y -le $y1; $y+=2) { for ($x=$x0; $x -le $x1; $x+=2) {
    if (& $pred $bmp.GetPixel($x,$y)) { $n++ }
  }}
  return $n
}
function Get-BBox($bmp,[int]$x0,[int]$y0,[int]$x1,[int]$y1,[scriptblock]$pred) {
  $mnx=-1;$mny=-1;$mxx=-1;$mxy=-1;$n=0
  for ($y=$y0; $y -le $y1; $y++) { for ($x=$x0; $x -le $x1; $x++) {
    if (& $pred $bmp.GetPixel($x,$y)) { $n++
      if ($mnx -lt 0 -or $x -lt $mnx) {$mnx=$x}
      if ($mxx -lt $x) {$mxx=$x}
      if ($mny -lt 0) {$mny=$y}
      $mxy=$y
    }
  }}
  $s = "n=$n bbox=($mnx,$mny)-($mxx,$mxy)"
  return $s
}

$predGold  = { param($c) $c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R-$c.B) -gt 90 }
$predStam  = { param($c) $c.G -gt 170 -and ($c.G-$c.R) -gt 50 -and ($c.G-$c.B) -gt 50 }
$predWhite = { param($c) $c.R -gt 215 -and $c.G -gt 215 -and $c.B -gt 215 }
$predHp    = { param($c) (($c.G -gt 140 -and ($c.G-$c.R) -gt 40 -and ($c.G-$c.B) -gt 40)) -or ($c.R -gt 170 -and ($c.R-$c.G) -gt 60) }
$predSettle= { param($c) $c.R -gt 100 -and ($c.R-$c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78 }

foreach ($st in $states) {
  $bmp = New-Object System.Drawing.Bitmap (Join-Path $dir ($st + ".png"))
  "== $st =="
  $gold = CountPixels $bmp 440 470 800 560 $predGold
  $stam = CountPixels $bmp 420 380 760 540 $predStam
  $side = CountPixels $bmp 30 130 160 520 $predWhite
  $hp   = CountPixels $bmp 480 655 700 680 $predHp
  $dtab = CountPixels $bmp 30 140 160 205 $predGold
  # 结算带三点采样（旧语义）
  $nSettle = 0
  for ($y=225; $y -lt 445; $y+=3) {
    $hit = 0
    foreach ($dx in @(-25,0,25)) { if (& $predSettle $bmp.GetPixel((915+$dx),$y)) { $hit++ } }
    if ($hit -ge 2) { $nSettle++ }
  }
  "  old-regions: gold=$gold stam=$stam side=$side hp=$hp dtab=$dtab settle=$nSettle"
  # AUTO 按钮白字 bbox（宽扫 150-330, 130-230）
  $r1 = Get-BBox $bmp 150 130 330 230 { param($c) $c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200 }
  Write-Host "  autoWhite: $r1"
  # 结算暗红面板 bbox（右半 700-1100, 180-480）
  $r2 = Get-BBox $bmp 700 180 1100 480 $predSettle
  Write-Host "  settleRed: $r2"
  # 金弹窗 bbox（400-880, 380-620）
  $r3 = Get-BBox $bmp 400 380 880 620 $predGold
  Write-Host "  goldBtn:   $r3"
  # 血条 bbox（350-850, 630-700）
  $r4 = Get-BBox $bmp 350 630 850 700 $predHp
  Write-Host "  hpBar:     $r4"
  # 金tab bbox（10-250, 120-260）
  $r5 = Get-BBox $bmp 10 120 250 260 $predGold
  Write-Host "  dtabGold:  $r5"
  $bmp.Dispose()
}
"DONE"
