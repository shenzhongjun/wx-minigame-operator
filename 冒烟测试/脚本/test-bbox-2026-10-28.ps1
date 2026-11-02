$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
function Get-BBox([System.Drawing.Bitmap]$bmp,[int]$x0,[int]$y0,[int]$x1,[int]$y1,[scriptblock]$pred) {
  $mnx=-1;$mny=-1;$mxx=-1;$mxy=-1;$n=0
  for ($y=$y0; $y -le $y1; $y++) { for ($x=$x0; $x -le $x1; $x++) {
    $c = $bmp.GetPixel($x,$y)
    if (& $pred $c) { $n++
      if ($mnx -lt 0 -or $x -lt $mnx) {$mnx=$x}
      if ($mxx -lt $x) {$mxx=$x}
      if ($mny -lt 0) {$mny=$y}
      $mxy=$y
    }
  }}
  $s = "n=$n bbox=($mnx,$mny)-($mxx,$mxy)"
  Write-Output $s
}
$bmp = New-Object System.Drawing.Bitmap "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm\battleOFF.png"
Write-Host "img=$($bmp.Width)x$($bmp.Height)"
$pr = { param($c) $c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200 }
$r = Get-BBox $bmp 150 130 330 230 $pr
Write-Host "r=[$r]"
$r2 = Get-BBox $bmp 150 130 330 230 { param($c) $c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200 }
Write-Host "r2=[$r2]"
$bmp.Dispose()
