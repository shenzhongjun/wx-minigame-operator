# calib-probe-phaseC-2026-10-28.ps1
# Phase C: fine profiles for AUTO btn / settle band / dungeon gold tab
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$dir = "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm"

function RowProfile($bmp,[string]$tag,[int]$x0,[int]$x1,[int]$y0,[int]$y1,[scriptblock]$pred) {
  $out = @()
  for ($y=$y0; $y -le $y1; $y++) {
    $n = 0
    for ($x=$x0; $x -le $x1; $x++) { if (& $pred $bmp.GetPixel($x,$y)) { $n++ } }
    if ($n -gt 0) { $out += ("{0} y={1} n={2}" -f $tag,$y,$n) }
  }
  return $out
}
function ColProfile($bmp,[string]$tag,[int]$x0,[int]$x1,[int]$y0,[int]$y1,[scriptblock]$pred) {
  $out = @()
  for ($x=$x0; $x -le $x1; $x++) {
    $n = 0
    for ($y=$y0; $y -le $y1; $y++) { if (& $pred $bmp.GetPixel($x,$y)) { $n++ } }
    if ($n -gt 2) { $out += ("{0} x={1} n={2}" -f $tag,$x,$n) }
  }
  return $out
}

$predWhite = { param($c) $c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200 }
$predSettle= { param($c) $c.R -gt 100 -and ($c.R-$c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78 }
$predGold  = { param($c) $c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R-$c.B) -gt 90 }

Write-Host "### AUTO btn row profile (x180-280) battleOFF"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "battleOFF.png")
RowProfile $bmp "OFF" 180 280 130 240 $predWhite | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### AUTO btn row profile (x180-280) battleON"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "battleON.png")
RowProfile $bmp "ON" 180 280 130 240 $predWhite | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### AUTO btn col profile battleON (y143-186)"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "battleON.png")
ColProfile $bmp "ON" 180 280 143 186 $predWhite | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### settle col profile settle2col (y210-460)"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "settle2col.png")
ColProfile $bmp "S2" 780 1100 210 460 $predSettle | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### settle col profile settle3col (y210-460)"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "settle3col.png")
ColProfile $bmp "S3" 780 1100 210 460 $predSettle | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### settle row profile settle2col (x830-970)"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "settle2col.png")
RowProfile $bmp "S2" 830 970 190 480 $predSettle | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### dtab row profile tower (x30-160)"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "tower.png")
RowProfile $bmp "TW" 30 160 120 280 $predGold | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "### dtab row profile battleOFF (x30-160) - negative sample"
$bmp = New-Object System.Drawing.Bitmap (Join-Path $dir "battleOFF.png")
RowProfile $bmp "BO" 30 160 120 280 $predGold | ForEach-Object { Write-Host $_ }
$bmp.Dispose()

Write-Host "DONE"
