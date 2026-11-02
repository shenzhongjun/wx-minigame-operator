# 金弹窗守卫冒烟（2026-11-01，模块化 P3 验证件，P3b 扩充）
# A. 分支映射测试：传入已知分类，只验 Verdict 映射，**不探针、不点击**（STOP/NONE 分支无副作用）
#      POPUP_RELOGIN / POPUP_EXTEND / POPUP_UNKNOWN → 期望 STOP
#      POPUP_NONE                                  → 期望 NONE
#      （POPUP_IDLE 故意不测：它会真的点确定）
# B. 真实画面红线路径：探针非 GOLD 时调 Guard（自己探分类），预期 STOP 或 NONE，绝不点击
#      若当前真是 GOLD_DIALOG 则跳过 B，避免误点真实弹窗
# 退出码：0=全过；2=安全闸拦下（当前有金弹窗，B 跳过但 A 已过）；3=映射不符；9=探针故障
param([int]$Pid2 = 0)
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')
. (Join-Path $scripts '_wxflow.ps1')

$fail = 0
"=== A. 分支映射（传入分类，不点击）==="
$cases = @(
    @{ Cls = 'POPUP_RELOGIN'; Expect = 'STOP'; Desc = '顶号弹窗' },
    @{ Cls = 'POPUP_EXTEND';  Expect = 'STOP'; Desc = '扩展券' },
    @{ Cls = 'POPUP_UNKNOWN'; Expect = 'STOP'; Desc = '未知弹窗' },
    @{ Cls = 'POPUP_NONE';    Expect = 'NONE'; Desc = '假金（事件20）' }
)
foreach ($c in $cases) {
    $g = Invoke-WxGoldGuard -Pid2 $Pid2 -Cls $c.Cls
    $ok = ($g.Verdict -eq $c.Expect) -and (-not $g.Dismissed)
    if (-not $ok) { $fail++ }
    "{0} {1,-15} -> Verdict={2} Dismissed={3} (期望 {4} / 未点击)" -f $(if($ok){"[OK  ]"}else{"[FAIL]"}), $c.Cls, $g.Verdict, $g.Dismissed, $c.Expect
}

"=== B. 真实画面红线路径 ==="
$pr = Invoke-WxProbe -Pid2 $Pid2
if ($pr.Err) { "ERR: probe -> $($pr.Err)"; exit 9 }
"probe state=$($pr.State)"
if ($pr.State -eq "GOLD_DIALOG") {
    "SKIP: 当前确有金弹窗，B 段会真点确定，跳过（A 段结果如上）"
    if ($fail -gt 0) { exit 3 }
    exit 2
}
$sw = [Diagnostics.Stopwatch]::StartNew()
$g = Invoke-WxGoldGuard -Pid2 $Pid2 -VerifyLogin
$sw.Stop()
"GUARD verdict=$($g.Verdict) cls=$($g.Cls) dismissed=$($g.Dismissed) ms=$($sw.ElapsedMilliseconds)"
if ($g.Verdict -eq "OK" -or $g.Verdict -eq "LOGIN") { "UNEXPECTED: 无金弹窗却走了点击路径（误判 IDLE）"; exit 3 }
"PASS: 正确走红线未点击"

if ($fail -gt 0) { "FAIL: $fail 个映射不符"; exit 3 }
"ALL PASS"
exit 0