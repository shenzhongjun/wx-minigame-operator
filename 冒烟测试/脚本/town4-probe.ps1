# town4-probe.ps1 — 三探针 town 判定 + 新手礼包弹窗探测（对已归一化 1138x708 图离线运行）
# 用法：powershell -File town4-probe.ps1 -Img <norm.png>
# 判定：战力条/福利/商城 三探针，≥2 阳性 = TOWN_HIT（2026-10-31 用户定版，OCR 弃用）
param([string]$Img = "")
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap $Img
$regPower  = @(230,132,370,172);   $thrPower=300
$regWelfare= @(658,60,735,155);    $thrWelfare=100
$regShop   = @(848,80,895,115);    $thrShop=60
$regPack   = @(529,520,763,603);   $thrPack=3000   # 新手礼包弹窗 ¥30 金钮
$predGold    = { param($c) ($c.R -ge 170 -and $c.G -ge 120 -and $c.B -le 140 -and ($c.R - $c.B) -ge 60) }
$predDarkRed = { param($c) ($c.R -ge 100 -and $c.R -le 235 -and $c.G -lt 80 -and $c.B -lt 80 -and ($c.R - $c.G) -gt 60) }
function Count-Pred($bmp, $reg, $pred) {
    $n = 0
    for ($y = $reg[1]; $y -le $reg[3]; $y++) { for ($x = $reg[0]; $x -le $reg[2]; $x++) {
        if (& $pred $bmp.GetPixel($x, $y)) { $n++ }
    } }
    return $n
}
$cP = Count-Pred $bmp $regPower $predDarkRed
$cW = Count-Pred $bmp $regWelfare $predGold
$cS = Count-Pred $bmp $regShop $predGold
$cPack = Count-Pred $bmp $regPack $predGold
$bmp.Dispose()
$votes = 0; if ($cP -ge $thrPower) { $votes++ }; if ($cW -ge $thrWelfare) { $votes++ }; if ($cS -ge $thrShop) { $votes++ }
"PROBE power=$cP welfare=$cW shop=$cS votes=$votes -> $(if ($votes -ge 2) { 'TOWN_HIT' } else { 'TOWN_MISS' })"
"PACK thirty=$cPack -> $(if ($cPack -ge $thrPack) { 'NEWBIE_PACK Popup' } else { 'NO_PACK_POPUP' })"
