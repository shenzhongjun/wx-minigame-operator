# Wait-WxState「真实探针接线」用例（2026-11-01，事件23 专用反短路件）
#
# 为什么要有这一件：
#   P5 的 8 个用例全部注入 -Probe，会在 _wxflow.ps1 的 `if ($Probe) { return }` 处提前 return，
#   **第 97 行真实调用 `Invoke-WxProbeHeal` 永远不执行**——事件23（GetNewClosure 夺走脚本作用域函数）
#   正是死在这条盲区里：8/8 全过、Parser 全过，实机一跑就刷屏「无法识别」。
#   本件故意**不传 -Probe**，强制走真实接线，专门覆盖那几行。
#
# 判据（两条腿）：
#   A) 假 pid（999999，窗口必然不存在）→ 必须 Result=ERR。
#      ERR 只可能来自 `$r.Err`，即「第 97 行确实执行且拿到了返回对象」。
#      若闭包再坏，$r 恒空 → $st 恒空 → 退化成 TIMEOUT。ERR 与 TIMEOUT 是能一刀切的判别器。
#   B) 真 pid（0=按标题自动发现）→ Result 在允许集合内，且 State 非空，
#      环境里不得出现 CommandNotFound / 无法识别 / 未识别。
#
# 用法：& '本件路径'，游戏在任意画面均可跑（不点击、不改窗口）。
# 退出码：0=全过；3=有失败

$ErrorActionPreference = 'Stop'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')
. (Join-Path $scripts '_wxflow.ps1')

$fail = 0
function Judge([string]$name, [bool]$ok, [string]$detail) {
    if (-not $ok) { $script:fail++ }
    "{0} {1,-30} {2}" -f $(if ($ok) { "[OK  ]" } else { "[FAIL]" }), $name, $detail
}
$badPattern = 'CommandNotFound|无法识别|未识别|不是内部或外部'

# ---------- A) 假 pid：证明第 97 行真的跑通 ----------
$Error.Clear()
$wa = $null
try {
    $wa = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 3 -Pid2 999999
} catch {
    Judge 'A 假pid走真实探针' $false ("抛异常（疑接线断裂）: " + $_)
}
if ($wa) {
    Judge 'A 假pid走真实探针' ($wa.Result -eq 'ERR') "Result=$($wa.Result) State=$($wa.State) 期望ERR（TIMEOUT=闭包又坏了）"
}
$aBad = @($Error | Where-Object { "$_" -match $badPattern })
Judge 'A 无命令解析失败' ($aBad.Count -eq 0) "命中=$($aBad.Count)$(if ($aBad.Count -gt 0) { ' 首条: ' + $aBad[0] } else { '' })"

# ---------- B) 真 pid：证明真实探针在真实会话里也能调起来 ----------
$Error.Clear()
$wb = $null
try {
    $wb = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 2 -Pid2 0 -NoSleep
} catch {
    Judge 'B 真pid走真实探针' $false ("抛异常（疑接线断裂）: " + $_)
}
if ($wb) {
    $allow = @('OK', 'ERR', 'TIMEOUT', 'GOLD', 'STAMINA', 'LOGIN')
    Judge 'B 真pid走真实探针' ($allow -contains $wb.Result) "Result=$($wb.Result) State=$($wb.State) 允许=$($allow -join '/')"
    Judge 'B State 非空' ([string]$wb.State -ne '') "State='$($wb.State)'（空=探针返回值没接上）"
}
$bBad = @($Error | Where-Object { "$_" -match $badPattern })
Judge 'B 无命令解析失败' ($bBad.Count -eq 0) "命中=$($bBad.Count)$(if ($bBad.Count -gt 0) { ' 首条: ' + $bBad[0] } else { '' })"

# ---------- C) 真实路径深探：不注入探针，走 server OCR 判据 ----------
# 背景：深探原本读 `$full -eq "LOGIN_PAGE"`，而 Invoke-WxProbe 从不产出该状态（登录页像素判据
#   2026-10-27 已退役）→ 死分支。2026-11-01 改成 Invoke-WxOcr -Task server 判据。
# 判据：当前画面只要不是登录页，就**不应**返回 LOGIN（应当 TIMEOUT）；且不得抛异常。
# 注意：若游戏恰好停在登录页，这条会返回 LOGIN —— 那也是正确行为，重跑前先回主城。
$Error.Clear()
$wc = $null
try {
    $wc = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 6 -Pid2 0 -NoSleep -UnknownDeepN 2
} catch {
    Judge 'C 真实深探(server OCR)' $false ("抛异常（疑接线断裂）: " + $_)
}
if ($wc) {
    Judge 'C 真实深探不误判登录页' ($wc.Result -ne 'LOGIN') "Result=$($wc.Result) State=$($wc.State)（登录页才会 LOGIN）"
}
$cBad = @($Error | Where-Object { "$_" -match $badPattern })
Judge 'C 无命令解析失败' ($cBad.Count -eq 0) "命中=$($cBad.Count)$(if ($cBad.Count -gt 0) { ' 首条: ' + $cBad[0] } else { '' })"

if ($fail -gt 0) { "FAIL: $fail 项"; exit 3 }
"ALL PASS"
exit 0
