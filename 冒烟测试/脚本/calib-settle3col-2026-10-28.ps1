# calib-settle3col-2026-10-28.ps1 - 普通图三栏结算按钮行实测（B 模式只读，2026-10-28）
# 判据复用 wxgrind Find-RetryY 暗红扫描（R>100,R-B>50,22<G<78，x=915+-25 三取样，hits>=2）
# 输出扫描带 y200-460 全部暗红行块（起点/终点/高/中心，设计坐标 1138x708）
. "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts\_wxcommon.ps1"

$hwnd = Find-GameWindow -Pid2 0
if ($hwnd -eq [IntPtr]::Zero) { "ERR: window not found"; exit 1 }
if (-not (Confirm-WxForeground $hwnd)) { "ERR: not foreground after pull"; exit 7 }
$geo = Get-ClientGeometry $hwnd
if (-not (Test-WxMinClientW $geo.W)) { "ERR: too small $($geo.W)x$($geo.H)"; exit 7 }
Write-Host "client=$($geo.W)x$($geo.H) scale=$([math]::Round($geo.S,4))"

$bmp = Get-DesignBitmap $geo
$bx = 915; $y0 = 200; $scanH = 260
$hits = New-Object bool[] $scanH
for ($i = 0; $i -lt $scanH; $i++) {
    $n = 0
    foreach ($dx in @(-25, 0, 25)) {
        $c = $bmp.GetPixel($bx + $dx, $y0 + $i)
        if ($c.R -gt 100 -and ($c.R - $c.B) -gt 50 -and $c.G -gt 22 -and $c.G -lt 78) { $n++ }
    }
    $hits[$i] = ($n -ge 2)
}
$bmp.Dispose()
$i = 0; $runIdx = 0
while ($i -lt $scanH) {
    if (-not $hits[$i]) { $i++; continue }
    $s = $i; $e = $i; $gap = 0
    $j = $i + 1
    while ($j -lt $scanH) {
        if ($hits[$j]) { $e = $j; $gap = 0 } else { $gap++; if ($gap -gt 6) { break } }
        $j++
    }
    $h = $e - $s + 1
    $runIdx++
    $mid = $y0 + [int](($s + $e) / 2)
    Write-Host "run#$runIdx y=$($y0+$s)-$($y0+$e) h=$h center=$mid"
    $i = $e + 1
}
Write-Host "SCAN_DONE runs=$runIdx"
