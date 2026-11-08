# calib-settle3col-v3-2026-10-28.ps1 - 结算面板下两钮颜色采样+宽松行剖（B 模式只读）
# 背景：升级中小号结算第一栏=【主线】通关下一关金色横幅（非再来一次，2026-10-28 用户定版）；
#       暗红判据只命中横幅（y237-297），其它关卡/返回城镇两钮颜色不同，需实测。
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$hwnd = Find-GameWindow -Pid2 0
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
if (-not (Confirm-WxForeground $hwnd)) { "ERR: not foreground after pull"; exit 7 }
$geo = Get-ClientGeometry $hwnd
if (-not (Test-WxMinClientW $geo.W)) { "ERR: too small $($geo.W)x$($geo.H)"; exit 7 }
Write-Host "client=$($geo.W)x$($geo.H) scale=$([math]::Round($geo.S,4))"

$bmp = Get-DesignBitmap $geo
Write-Host "--- point samples x=910, y295..430 step5 ---"
for ($y = 295; $y -le 430; $y += 5) {
    $c = $bmp.GetPixel(910, $y)
    Write-Host ("y={0}  R={1} G={2} B={3}" -f $y, $c.R, $c.G, $c.B)
}
Write-Host "--- loose profile: cnt(R>60,R-B>25,G<95) x849-971 step2, bands cnt>=10 gap<=8 h>=12 ---"
$y0 = 290; $scanH = 150
$cntArr = New-Object int[] $scanH
for ($i = 0; $i -lt $scanH; $i++) {
    $n = 0
    for ($x = 849; $x -le 971; $x += 2) {
        $c = $bmp.GetPixel($x, $y0 + $i)
        if ($c.R -gt 60 -and ($c.R - $c.B) -gt 25 -and $c.G -lt 95) { $n++ }
    }
    $cntArr[$i] = $n
}
$bmp.Dispose()
$i = 0; $band = 0
while ($i -lt $scanH) {
    if ($cntArr[$i] -lt 10) { $i++; continue }
    $s = $i; $e = $i; $gap = 0; $max = 0
    $j = $i
    while ($j -lt $scanH) {
        if ($cntArr[$j] -ge 10) { $e = $j; if ($cntArr[$j] -gt $max) { $max = $cntArr[$j] }; $gap = 0 }
        else { $gap++; if ($gap -gt 8) { break } }
        $j++
    }
    $h = $e - $s + 1
    if ($h -ge 12) {
        $band++
        $mid = $y0 + [int](($s + $e) / 2)
        Write-Host "band#$band y=$($y0+$s)-$($y0+$e) h=$h center=$mid maxcnt=$max"
    }
    $i = $e + 1
}
Write-Host "SCAN_DONE bands=$band"
