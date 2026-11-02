$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"
function Get-BBox($bmp,[int]$x0,[int]$y0,[int]$x1,[int]$y1,[scriptblock]$pred) {
  Write-Host "  [GBX enter] pred-null=$(($null -eq $pred))"
  return "n=OK"
}
$bmp = New-Object System.Drawing.Bitmap "C:\Users\zhouyijie\WorkBuddy\游戏\冒烟测试\probe-recrop-2026-10-28\norm\battleOFF.png"
$pw = { param($c) $c.R -gt 200 -and $c.G -gt 200 -and $c.B -gt 200 }
Write-Host "T1 variable-block:"
$r = Get-BBox $bmp 150 130 330 230 $pw
Write-Host "  r=[$r]"
Write-Host "T2 inline-block:"
$r = Get-BBox $bmp 150 130 330 230 { param($c) $c.R -gt 200 }
Write-Host "  r=[$r]"
Write-Host "T3 named:"
$r = Get-BBox -bmp $bmp -x0 150 -y0 130 -x1 330 -y1 230 -pred $pw
Write-Host "  r=[$r]"
Write-Host "T4 pipe:"
Get-BBox $bmp 150 130 330 230 $pw | Out-Host
$bmp.Dispose()
"T5 done"
