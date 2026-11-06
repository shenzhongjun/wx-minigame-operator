# 结算按钮扫描验证件（2026-11-01，P4）
# 离线：对历史截图验 -Img 路径——结算页应扫到(Auto=true)，非结算页应回退固定坐标(Auto=false)。
# 实时（-Live）：对当前窗口验 -EnableScan 抓图路径。**只抓图不点击**，安全。
# 退出码：0=全部符合预期；3=有偏差；9=脚本异常
param([switch]$Live)
$ErrorActionPreference = 'Stop'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')

$root = "C:\Users\zhouyijie\WorkBuddy\游戏"
$cases = @(
    @{ P = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\刷图-第1轮结算页-20261030-0117.png"; Expect = $true;  Desc = '结算页(10-30 实测r1)' },
    @{ P = "$root\wx-verify\结算三栏布局-20261028.png";          Expect = $true;  Desc = '结算三栏' },
    @{ P = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\norm-负-结算两栏.png";                 Expect = $true;  Desc = '结算两栏' },
    @{ P = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\norm-负-战斗中.png";                   Expect = $false; Desc = '战斗中(不应有结算按钮)' },
    @{ P = "C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\标定图片\norm-负-选角页.png";                   Expect = $false; Desc = '选角页(不应有)' }
)

$fail = 0
"=== 离线验图（-Img）==="
foreach ($c in $cases) {
    if (-not (Test-Path $c.P)) { "[SKIP] {0,-26} 文件不存在" -f $c.Desc; continue }
    $r = Resolve-WxRetryCoords -Img $c.P -FallbackX 936 -FallbackY 269
    $ok = ($r.Auto -eq $c.Expect)
    if (-not $ok) { $fail++ }
    "{0} {1,-26} Auto={2,-5} -> ({3},{4}) {5}" -f $(if($ok){"[OK  ]"}else{"[FAIL]"}), $c.Desc, $r.Auto, $r.X, $r.Y, $(if($r.Err){"ERR: $($r.Err)"}else{""})
}

if ($Live) {
    "=== 实时窗口（-EnableScan，只抓图不点击）==="
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $lr = Resolve-WxRetryCoords -Pid2 0 -EnableScan
    $sw.Stop()
    "live Auto=$($lr.Auto) -> ($($lr.X),$($lr.Y)) Err=[$($lr.Err)] ms=$($sw.ElapsedMilliseconds)"
    "=== 不传 EnableScan（应直接回退，不起抓图）==="
    $sw2 = [Diagnostics.Stopwatch]::StartNew()
    $nr = Resolve-WxRetryCoords -Pid2 0
    $sw2.Stop()
    "noflag Auto=$($nr.Auto) -> ($($nr.X),$($nr.Y)) ms=$($sw2.ElapsedMilliseconds)"
    if ($nr.Auto -or $nr.X -ne 936 -or $nr.Y -ne 269) { "[FAIL] 默认应回退 (936,269) 且不起抓图"; $fail++ }
    "=== 不存在的图（应回退并带 Err）==="
    $er = Resolve-WxRetryCoords -Img "C:\nonexist-xyz.png"
    "missing Auto=$($er.Auto) -> ($($er.X),$($er.Y)) Err=[$($er.Err)]"
    if (-not $er.Err) { "[FAIL] 缺失图应返回 Err"; $fail++ }
}

if ($fail -gt 0) { "FAIL: $fail 项不符预期"; exit 3 }
"ALL PASS"
exit 0