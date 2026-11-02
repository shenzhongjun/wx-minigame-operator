# Wait-WxState 离线单测（2026-11-01，P5b 验证件）
# 用注入探针模拟状态序列，覆盖各出口与计数器行为。-NoSleep 让测试瞬间完成。
# 退出码：0=全过；3=有失败
$ErrorActionPreference = 'Stop'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')
. (Join-Path $scripts '_wxflow.ps1')

$fail = 0
function Case([string]$name, [string]$expect, $w, [string]$extra = "") {
    $ok = ($w.Result -eq $expect)
    if (-not $ok) { $script:fail++ }
    "{0} {1,-34} Result={2,-8} State={3,-12} {4}" -f $(if($ok){"[OK  ]"}else{"[FAIL]"}), $name, $w.Result, $w.State, $extra
}

# 1) 首探即达标
$s1 = @{ i = 0 }; $q1 = @('SETTLE_PAGE')
$p1 = { param($q) $v = $q1[[Math]::Min($s1.i, $q1.Count-1)]; $s1.i++; return $v }.GetNewClosure()
Case '首探即 SETTLE_PAGE' 'OK' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p1) "probes=$($s1.i)"

# 2) 两轮 UNKNOWN 后达标
$s2 = @{ i = 0 }; $q2 = @('UNKNOWN','UNKNOWN','SETTLE_PAGE')
$p2 = { param($q) $v = $q2[[Math]::Min($s2.i, $q2.Count-1)]; $s2.i++; return $v }.GetNewClosure()
Case 'UNKNOWN x2 后达标' 'OK' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p2) "probes=$($s2.i)"

# 3) 体力弹窗持续 → 连击确认后才停
$s3 = @{ i = 0 }; $q3 = @('STAMINA_POP')
$p3 = { param($q) $v = $q3[[Math]::Min($s3.i, $q3.Count-1)]; $s3.i++; return $v }.GetNewClosure()
Case '体力弹窗(持续) 连击确认' 'STAMINA' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p3) "probes=$($s3.i)"

# 3b) 体力弹窗只闪 1 帧 → 不应停机，继续到达标（2026-11-01 圣殿误报回归）
$s3b = @{ i = 0 }; $q3b = @('STAMINA_POP','SETTLE_PAGE')
$p3b = { param($q) $v = $q3b[[Math]::Min($s3b.i, $q3b.Count-1)]; $s3b.i++; return $v }.GetNewClosure()
Case '体力弹窗瞬闪1帧不误停' 'OK' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p3b) "probes=$($s3b.i)"

# 4) UNKNOWN 连击触发全量深探 → 登录页
$s4 = @{ i = 0 }; $q4 = @('UNKNOWN')
$p4 = { param($q) if (-not $q) { return 'LOGIN_PAGE' }; $s4.i++; return $q4[0] }.GetNewClosure()
Case 'UNKNOWN x3 深探登录页' 'LOGIN' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 20 -NoSleep -Probe $p4 -UnknownDeepN 3) "quickProbes=$($s4.i)"

# 5) 一直 UNKNOWN → 超时
$s5 = @{ i = 0 }; $q5 = @('UNKNOWN')
$p5 = { param($q) if (-not $q) { return 'UNKNOWN' }; $s5.i++; return $q5[0] }.GetNewClosure()
Case '一直 UNKNOWN 超时' 'TIMEOUT' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 5 -NoSleep -Probe $p5 -UnknownDeepN 999) "quickProbes=$($s5.i)"

# 6) GOLD 连击但未开守卫 → GOLD
$s6 = @{ i = 0 }; $q6 = @('GOLD_DIALOG')
$p6 = { param($q) if (-not $q) { return 'GOLD_DIALOG' }; $s6.i++; return $q6[0] }.GetNewClosure()
Case 'GOLD x3 无守卫' 'GOLD' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 20 -NoSleep -Probe $p6 -GoldConfirmN 3) "probes=$($s6.i)"

# 7) 探针故障 → ERR
$s7 = @{ i = 0 }
$p7 = { param($q) $s7.i++; return 'ERR' }.GetNewClosure()
Case '探针 ERR' 'ERR' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p7)

# 8) GOLD 连击不足阈值就恢复 → 达标（验证 goldStreak 正确归零）
$s8 = @{ i = 0 }; $q8 = @('GOLD_DIALOG','GOLD_DIALOG','UNKNOWN','SETTLE_PAGE')
$p8 = { param($q) $v = $q8[[Math]::Min($s8.i, $q8.Count-1)]; $s8.i++; return $v }.GetNewClosure()
Case 'GOLD x2 后恢复达标' 'OK' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p8) "probes=$($s8.i)"

# 9) GOLD 与 STAMINA 交替闪 → 不得凑成"三连"（2026-11-01 修复回归）
#    修复前：STAMINA 分支不清 $goldStreak，序列 GOLD,STAMINA,GOLD,STAMINA,GOLD 会凑够 3 个金帧
#    触发守卫（未开 -GoldGuard 时直接 return GOLD）。修复后第 2/3 个 GOLD 前已被 STAMINA 归零。
$s9 = @{ i = 0 }; $q9 = @('GOLD_DIALOG', 'STAMINA_POP', 'GOLD_DIALOG', 'STAMINA_POP', 'GOLD_DIALOG', 'SETTLE_PAGE')
$p9 = { param($q) $v = $q9[[Math]::Min($s9.i, $q9.Count-1)]; $s9.i++; return $v }.GetNewClosure()
Case 'GOLD/STAMINA 交替不误触守卫' 'OK' (Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -Probe $p9) "probes=$($s9.i) 修复前会误报 GOLD"

if ($fail -gt 0) { "FAIL: $fail 项"; exit 3 }
"ALL PASS"
exit 0