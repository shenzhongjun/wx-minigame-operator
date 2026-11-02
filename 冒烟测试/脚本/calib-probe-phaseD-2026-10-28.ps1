# calib-probe-phaseD-2026-10-28.ps1
# Phase D: candidate params verify + AUTO template re-crop + state machine dry-run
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
$predSettle= { param($c) $c.R -gt 100 -and ($c.R-$c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78 }
$predGold  = { param($c) $c.R -gt 200 -and $c.G -gt 140 -and $c.B -lt 110 -and ($c.R-$c.B) -gt 90 }

function SettleCount($bmp,[int]$bx,[int]$by0,[int]$bh) {
  $n = 0
  for ($y=$by0; $y -lt ($by0+$bh); $y+=3) {
    $hit = 0
    foreach ($dx in @(-25,0,25)) {
      $c = $bmp.GetPixel($bx+$dx,$y)
      if (& $predSettle $c) { $hit++ }
    }
    if ($hit -ge 2) { $n++ }
  }
  return $n
}

Write-Host "### settle band candidates (rows counted, >=10 threshold)"
$cands = @(
  @{n="old  915/225/220"; bx=915; by=225; bh=220},
  @{n="candA 900/225/220"; bx=900; by=225; bh=220},
  @{n="candB 900/230/110"; bx=900; by=230; bh=110},
  @{n="candC 900/225/160"; bx=900; by=225; bh=160}
)
$table = @{}
foreach ($st in $states) {
  $bmp = New-Object System.Drawing.Bitmap (Join-Path $dir ($st + ".png"))
  $row = foreach ($cd in $cands) { "{0}={1}" -f $cd.n, (SettleCount $bmp $cd.bx $cd.by $cd.bh) }
  Write-Host ("  {0,-11} {1}" -f $st, ($row -join "  "))
  $bmp.Dispose()
}

Write-Host "### dtab region candidates (gold count, DUNGEON threshold 40)"
$dregs = @(
  @{n="old 30-160/140-205"; x0=30; y0=140; x1=160; y1=205},
  @{n="candA 10-200/155-265"; x0=10; y0=155; x1=200; y1=265},
  @{n="candB 10-200/140-265"; x0=10; y0=140; x1=200; y1=265}
)
foreach ($st in $states) {
  $bmp = New-Object System.Drawing.Bitmap (Join-Path $dir ($st + ".png"))
  $row = foreach ($rg in $dregs) { "{0}={1}" -f $rg.n, (CountPixels $bmp $rg.x0 $rg.y0 $rg.x1 $rg.y1 $predGold) }
  Write-Host ("  {0,-11} {1}" -f $st, ($row -join "  "))
  $bmp.Dispose()
}

Write-Host "### AUTO template re-crop (196,143)-(252,187) + Jaccard dry-run"
$a = Get-WxAssetsDir
$bx0=196; $by0=143; $bx1=252; $by1=187
foreach ($pair in @(@("battleOFF","btn_auto_off"), @("battleON","btn_auto_on"))) {
  $src = New-Object System.Drawing.Bitmap (Join-Path $dir ($pair[0] + ".png"))
  $w = $bx1-$bx0+1; $h = $by1-$by0+1
  $crop = New-Object System.Drawing.Bitmap $w, $h
  $gr = [System.Drawing.Graphics]::FromImage($crop)
  $gr.DrawImage($src, (New-Object System.Drawing.Rectangle 0,0,$w,$h), $bx0, $by0, $w, $h, [System.Drawing.GraphicsUnit]::Pixel)
  $gr.Dispose()
  $out = Join-Path $a ($pair[1] + ".png.new1178")
  $crop.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $crop.Dispose(); $src.Dispose()
  Write-Host ("  cropped {0} -> {1}" -f $pair[0], $out)
}

# dry-run: compute dist_on/dist_off for each state with NEW region + NEW templates
$WX_BTN_X0=196; $WX_BTN_Y0=143; $WX_BTN_X1=252; $WX_BTN_Y1=187
$tplOff = Get-WxBmpMask (New-Object System.Drawing.Bitmap (Join-Path $a "btn_auto_off.png.new1178")) 0 0
$tplOn  = Get-WxBmpMask (New-Object System.Drawing.Bitmap (Join-Path $a "btn_auto_on.png.new1178")) 0 0
foreach ($st in $states) {
  $bmp = New-Object System.Drawing.Bitmap (Join-Path $dir ($st + ".png"))
  $live = Get-WxBmpMask $bmp $WX_BTN_X0 $WX_BTN_Y0
  $dOn  = [math]::Round((Get-WxJaccard $live $tplOn), 3)
  $dOff = [math]::Round((Get-WxJaccard $live $tplOff), 3)
  $战斗按钮可见 = (($dOn -le 0.60 -and ($dOff - $dOn) -ge 0.10) -or ($dOff -le 0.60 -and ($dOn - $dOff) -ge 0.10))
  $stExpect = switch -regex ($st) {
    "battleOFF" { "want AUTO_OFF" }
    "battleON"  { "want AUTO_ON" }
    default     { "want no-AUTO" }
  }
  Write-Host ("  {0,-11} dOn={1} dOff={2} match={3}  {4}" -f $st, $dOn, $dOff, $战斗按钮可见, $stExpect)
  $bmp.Dispose()
}
Write-Host "DONE"
