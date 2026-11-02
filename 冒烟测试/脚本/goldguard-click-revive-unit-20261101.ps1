# 守卫点击返回值 + 复活边界 离线单测（2026-11-01，v1.1.27 验证件）
# 覆盖开发侧待办 9（守卫丢弃 Invoke-WxClick 返回值）+ 待办 2 的两条未验边界（配额用尽 / -Revive $false）。
#
# 设计要点（防「注入式测试只证明逻辑分支对」）：
#   1) mock 的返回值一律用**真实的** New-WxClickResult / New-WxPopupResult 构造，不手写 pscustomobject
#      —— 这样字段名写错（ExitCode 拼成 Code 之类）会当场 FAIL，而不是永远绿。
#   2) 全程不碰鼠标：Invoke-WxClick 被换成计数桩，只记 Steps 不点。
#   3) 每条负例都标注「修复前会怎样」，否则看不出这条用例有没有价值。
# 退出码：0=全过；3=有失败
$ErrorActionPreference = 'Stop'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')
. (Join-Path $scripts '_wxflow.ps1')

$fail = 0
function Case([string]$name, [bool]$ok, [string]$detail = "") {
    if (-not $ok) { $script:fail++ }
    "{0} {1,-44} {2}" -f $(if ($ok) { "[OK  ]" } else { "[FAIL]" }), $name, $detail
}

# ---------- 桩：点击与弹窗 ----------
$script:clickCalls = New-Object System.Collections.ArrayList
$script:clickExit = 0
$script:clickErr = ""
function Invoke-WxClick {
    param([string]$Steps = "", [int]$Pid2 = 0)
    [void]$script:clickCalls.Add($Steps)
    # 用真实构造函数，保证字段名与生产代码一致
    return (New-WxClickResult -ExitCode $script:clickExit -Err $script:clickErr -Log @("STUB"))
}
$script:popupCls = "POPUP_IDLE"
function Invoke-WxPopup {
    param([int]$Pid2 = 0)
    return (New-WxPopupResult -Popup $script:popupCls -GoldBtn 1277)
}
function Reset-Stubs([int]$exit = 0, [string]$err = "", [string]$cls = "POPUP_IDLE") {
    $script:clickCalls.Clear()
    $script:clickExit = $exit
    $script:clickErr = $err
    $script:popupCls = $cls
}
function Get-ClickCount { return $script:clickCalls.Count }

# ========== 一、挂机弹窗「确定」点击 ==========
Reset-Stubs -exit 0 -cls "POPUP_IDLE"
$g = Invoke-WxGoldGuard -Pid2 0
Case 'IDLE + 点击成功 -> OK' ($g.Verdict -eq "OK") "Verdict=$($g.Verdict) clicks=$(Get-ClickCount)"

Reset-Stubs -exit 7 -err "game not foreground" -cls "POPUP_IDLE"
$g = Invoke-WxGoldGuard -Pid2 0
Case 'IDLE + 点击被守卫拒(7) -> NONE(继续等)' ($g.Verdict -eq "NONE" -and $g.Err -ne "") `
    "Verdict=$($g.Verdict) Err='$($g.Err)' [不得 STOP：前台被抢是暂时状态，属§七「可原地重试」]"

Reset-Stubs -exit 1 -err "window not found" -cls "POPUP_IDLE"
$g = Invoke-WxGoldGuard -Pid2 0
Case 'IDLE + 窗口丢失(1) -> NONE(继续等)' ($g.Verdict -eq "NONE") "Verdict=$($g.Verdict) Err='$($g.Err)'"

# 点击返回 $null（模拟函数异常）也不得判 STOP
Reset-Stubs -cls "POPUP_IDLE"
function Invoke-WxClick { param([string]$Steps = "", [int]$Pid2 = 0) [void]$script:clickCalls.Add($Steps); return $null }
$g = Invoke-WxGoldGuard -Pid2 0
Case 'IDLE + 点击返回null -> NONE(不停机)' ($g.Verdict -eq "NONE") "Verdict=$($g.Verdict) Err='$($g.Err)'"
# 恢复点击桩
function Invoke-WxClick {
    param([string]$Steps = "", [int]$Pid2 = 0)
    [void]$script:clickCalls.Add($Steps)
    return (New-WxClickResult -ExitCode $script:clickExit -Err $script:clickErr -Log @("STUB"))
}

# ========== 二、复活弹窗点击 ==========
Reset-Stubs -exit 0 -cls "POPUP_REVIVE"
$g = Invoke-WxGoldGuard -Pid2 0 -AllowRevive
Case 'REVIVE + 授权 + 点击成功 -> REVIVE' ($g.Verdict -eq "REVIVE" -and $g.Revived) "Verdict=$($g.Verdict) clicks=$(Get-ClickCount)"

Reset-Stubs -exit 7 -err "game not foreground" -cls "POPUP_REVIVE"
$g = Invoke-WxGoldGuard -Pid2 0 -AllowRevive
Case 'REVIVE + 点击被拒(7) -> NONE 不返回REVIVE' ($g.Verdict -eq "NONE") `
    "Verdict=$($g.Verdict) Err='$($g.Err)' [关键：不得 REVIVE(会白扣配额)，也不得 STOP(会让整链停机)]"

# 未授权：不得点击（这条防「-Revive $false 却照样烧羽毛」）
Reset-Stubs -exit 0 -cls "POPUP_REVIVE"
$g = Invoke-WxGoldGuard -Pid2 0
Case 'REVIVE + 未授权 -> STOP 且零点击' ($g.Verdict -eq "STOP" -and (Get-ClickCount) -eq 0) `
    "Verdict=$($g.Verdict) clicks=$(Get-ClickCount)"

# ========== 三、状态机层：复活授权/配额边界 ==========
# 探针持续报 GOLD_DIALOG，弹窗分类固定 REVIVE
function New-GoldProbe {
    param([string]$cls)
    return { param($q) return 'GOLD_DIALOG' }
}

# 3a) 授权 + 点击成功 -> 状态机返回 REVIVED（正例，确认修完没把正常路径弄坏）
Reset-Stubs -exit 0 -cls "POPUP_REVIVE"
$w = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -GoldGuard -AllowRevive -Probe (New-GoldProbe 'POPUP_REVIVE')
Case 'Wait + 授权 + 点击成功 -> REVIVED' ($w.Result -eq "REVIVED") "Result=$($w.Result) clicks=$(Get-ClickCount)"

# 3b) 配额用尽（-AllowRevive 不传）-> 走 GOLD 红线，且**一次都不点**
#     对应 wxgrind 里 $reviveLeft 递减到 0 之后的路径。
Reset-Stubs -exit 0 -cls "POPUP_REVIVE"
$w = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -GoldGuard -Probe (New-GoldProbe 'POPUP_REVIVE')
Case 'Wait + 配额用尽 -> GOLD 且零点击' ($w.Result -eq "GOLD" -and (Get-ClickCount) -eq 0) `
    "Result=$($w.Result) clicks=$(Get-ClickCount) Detail=$($w.Detail)"

# 3c) -Revive $false（等价于 AllowRevive 恒假）-> 同上红线，不得出现 REVIVED
#     这是「不想花羽毛」的用户开关，走的是同一条路径但必须单独断言结果语义。
Reset-Stubs -exit 0 -cls "POPUP_REVIVE"
$w = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -GoldGuard -AllowRevive:$false -Probe (New-GoldProbe 'POPUP_REVIVE')
Case 'Wait + Revive开关关 -> 不复活(GOLD)' ($w.Result -eq "GOLD" -and $w.Result -ne "REVIVED") `
    "Result=$($w.Result) clicks=$(Get-ClickCount)"

# 3d) 授权但点击**一直失败** -> 状态机必须继续等到底（TIMEOUT），绝不能返回 GOLD（=STOP 停机）
#     这是「点击失败不得停机」的核心守卫：若有人把 NONE 改回 STOP，这里会变成 GOLD 而 FAIL。
Reset-Stubs -exit 7 -err "game not foreground" -cls "POPUP_REVIVE"
$w = Wait-WxState -Target 'SETTLE_PAGE' -TimeoutSec 10 -NoSleep -GoldGuard -AllowRevive -Probe (New-GoldProbe 'POPUP_REVIVE')
Case 'Wait + 点击一直失败 -> 等到TIMEOUT不停机' ($w.Result -eq "TIMEOUT") `
    "Result=$($w.Result) Detail=$($w.Detail) [GOLD/STOP=挂机被一次抖动打断，绝对不许]"

# ========== 四、结果对象契约 ==========
$r = New-WxGuardResult -Verdict "STOP" -Cls "X" -Err "e"
Case 'GuardResult 含 Err 字段（新契约）' ($null -ne $r.PSObject.Properties['Err'] -and $r.Err -eq "e") `
    "props=$($r.PSObject.Properties.Name -join ',')"

if ($fail -gt 0) { "FAIL: $fail 项"; exit 3 }
"ALL PASS"
exit 0
