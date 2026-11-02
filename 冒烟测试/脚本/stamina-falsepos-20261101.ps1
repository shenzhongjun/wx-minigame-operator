# STAMINA_POP 误报排查（2026-11-01）
# 对多张历史截图跑 Invoke-WxProbe -Img，打印各区域计数，判断 STAM 判定能否区分真假。
$ErrorActionPreference = 'Stop'
$scripts = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $scripts '_wxcommon.ps1')
. (Join-Path $scripts '_wxcore.ps1')

$root = "C:\Users\zhouyijie\WorkBuddy\游戏"
$cases = @(
    @{ P = "$root\wx-verify\grind-2026-11-01-1546-体力弹窗后.png"; Tag = '误报现场(战斗中满屏伤害)' },
    @{ P = "$root\冒烟测试\norm-负-战斗中.png";                     Tag = '普通战斗' },
    @{ P = "$root\wx-verify\stam_c1_five.png";                     Tag = '真体力弹窗?' },
    @{ P = "$root\wx-verify\d26_c2_staminapop.png";                Tag = '真体力弹窗?' },
    @{ P = "$root\wx-verify\stam_c4_zero.png";                     Tag = '真体力弹窗?' },
    @{ P = "$root\wx-verify\d26_c2_staminapop2.png";               Tag = '真体力弹窗?' },
    @{ P = "$root\wx-verify\刷图-第1轮结算页-20261030-0117.png";    Tag = '结算页(负样本)' }
)
"{0,-30} {1,-14} {2,6} {3,6} {4,6}" -f 'Tag','State','GOLD','STAM','SETTLE'
foreach ($c in $cases) {
    if (-not (Test-Path $c.P)) { "[SKIP] $($c.Tag) 文件不存在"; continue }
    $r = Invoke-WxProbe -Img $c.P
    "{0,-30} {1,-14} {2,6} {3,6} {4,6}" -f $c.Tag, $r.State, $r.Gold, $r.Stam, $r.Settle
}