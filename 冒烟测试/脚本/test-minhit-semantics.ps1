# 临时单测：验证 N 字命中容错语义（不 dot-source _wxcommon，避开沙箱 Add-Type 限制）
# 用完即删，不入包。
function Get-WxAutoMinHit([string]$kw) {
    $n = ($kw.ToCharArray() | Select-Object -Unique).Count
    if ($n -le 2) { return $n }
    if ($n -le 4) { return $n - 1 }
    if ($n -le 7) { return 3 }
    return 4
}
function Test-WxKwHit([string]$text, [string]$pool, [int]$minhit = 0) {
    if ($minhit -lt 1) { $minhit = Get-WxAutoMinHit $pool }
    $cnt = 0
    foreach ($ch in ($pool.ToCharArray() | Select-Object -Unique)) { if ($text.Contains([string]$ch)) { $cnt++ } }
    return ($cnt -ge $minhit)
}
$fail = 0
function Check([string]$name, $expect, $actual) {
    $ok = ("$expect" -eq "$actual")
    if (-not $ok) { $script:fail++ }
    Write-Host ("{0} {1}: expect={2} actual={3}" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $expect, $actual)
}
Check 'AutoMinHit(选角)=2 零容差' 2 (Get-WxAutoMinHit '选角')
Check '选鱼 对 选角 minhit=2 必须 MISS' 'False' (Test-WxKwHit '选鱼' '选角' 2)
Check '选角 对 选角 minhit=2 必须 HIT' 'True' (Test-WxKwHit '选角' '选角' 2)
Check '角选 对 选角 minhit=2 =HIT(字符池乱序全免疫，设计如此)' 'True' (Test-WxKwHit '角选' '选角' 2)
Check '巨龙山豚 对 巨龙山脉 minhit=3 容1错 HIT' 'True' (Test-WxKwHit '巨龙山豚' '巨龙山脉' 3)
Check '巨龙X豚 对 巨龙山脉 minhit=3 错2字=仅2命中 MISS' 'False' (Test-WxKwHit '巨龙X豚17' '巨龙山脉' 3)
Check '巨龙 对 巨龙山脉 minhit=3 仅2命中 MISS' 'False' (Test-WxKwHit '巨龙' '巨龙山脉' 3)
Check '选捧角色 对 选择角色 auto=3 HIT' 'True' (Test-WxKwHit '选捧角色' '选择角色')
Check '谲消自动 对 取消自动 auto=3 HIT' 'True' (Test-WxKwHit '谲消自动' '取消自动')
Check '选择角色 对 选角池 minhit=2 =HIT(字符池不防撞车，撞车由区域隔离防：town 区扫不到页标题)' 'True' (Test-WxKwHit '选择角色' '选角' 2)
Write-Host $(if ($fail -eq 0) { 'ALL PASS' } else { "FAILED: $fail" })
