# calib-autobtn-sweep-2026-10-27.ps1
# autobtn OCR 区域/参数离线扫参：对两张素材图（OFF/ON）跑 wxocr 自由扫描，
# 找让「取消自动」「自动战斗」都稳定读出的区域+F 组合。
# 用自由扫描（-X0..-Y1 -F）取 raw，本地按 N=3 判定（4字→3）。
$scr = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
$imgOff = "C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-198Z-df7f7026.jpg"
$imgOn  = "C:\Users\zhouyijie\.workbuddy\clipboard-images\clipboard-2026-10-27T15-46-18-200Z-666e1898.jpg"

function Test-Kw([string]$text, [string]$kw) {
    # N 字命中：4字→3（与 _wxcommon Get-WxAutoMinHit 一致）
    $pool = $kw.ToCharArray() | Sort-Object -Unique
    $hit = 0
    foreach ($ch in $pool) { if ($text.Contains($ch)) { $hit++ } }
    return ($hit -ge 3)
}
$regions = @(
    @{ n = "A(175,158)-(275,195)"; x0 = 175; y0 = 158; x1 = 275; y1 = 195 },
    @{ n = "B(172,162)-(262,188)"; x0 = 172; y0 = 162; x1 = 262; y1 = 188 },
    @{ n = "C(168,155)-(270,190)"; x0 = 168; y0 = 155; x1 = 270; y1 = 190 },
    @{ n = "D(170,160)-(280,200)"; x0 = 170; y0 = 160; x1 = 280; y1 = 200 }
)
foreach ($r in $regions) {
    foreach ($f in @(8, 12)) {
        $rOff = & powershell -NoProfile -ExecutionPolicy Bypass -File "$scr\wxocr.ps1" -Img $imgOff -X0 $r.x0 -Y0 $r.y0 -X1 $r.x1 -Y1 $r.y1 -F $f
        $rOn  = & powershell -NoProfile -ExecutionPolicy Bypass -File "$scr\wxocr.ps1" -Img $imgOn  -X0 $r.x0 -Y0 $r.y0 -X1 $r.x1 -Y1 $r.y1 -F $f
        $tOff = ($rOff | ForEach-Object { "$_" }) -join ' '
        $tOn  = ($rOn  | ForEach-Object { "$_" }) -join ' '
        if ($tOff -match 'OCR_RAW=\[(.*?)\]') { $vOff = $Matches[1] } else { $vOff = "" }
        if ($tOn  -match 'OCR_RAW=\[(.*?)\]') { $vOn  = $Matches[1] } else { $vOn = "" }
        $okOff = Test-Kw $vOff '自动战斗'
        $okOn  = Test-Kw $vOn  '取消自动'
        Write-Host ("{0} F={1}: OFF_raw=[{2}]判={3}  ON_raw=[{4}]判={5}" -f $r.n, $f, $vOff, $(if ($okOff) {'OFF√'} else {'MISS'}), $vOn, $(if ($okOn) {'ON√'} else {'MISS'}))
    }
}
