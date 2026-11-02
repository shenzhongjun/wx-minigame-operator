# 探针字段 dump（2026-11-01，诊断件，常驻）
# 用途：对一张截图跑**全量**探针并打印全部计数字段，用来定位"为什么判成了这个状态"。
#       尤其用于查 SETTLE_PAGE / TOWER_PAGE 这对误判：看 Settle 计数与模板距离 distOn/distOff。
# 用法：powershell -ExecutionPolicy Bypass -File probe-dump-fields-20261101.ps1 -Img <png>
# 说明：wxprobe.ps1 薄壳只吐 STATE/PAGE 两行，看不到内部计数，所以需要这个。
param([Parameter(Mandatory = $true)][string]$Img, [switch]$Quick)
$s = "C:\Users\zhouyijie\.workbuddy\plugins\marketplaces\my-experts\plugins\wx-minigame-operator\skills\wechat-minigame-automation\scripts"
. (Join-Path $s '_wxcommon.ps1')
. (Join-Path $s '_wxcore.ps1')

$r = Invoke-WxProbe -Img $Img -Quick:$Quick
"--- 探针字段（$([System.IO.Path]::GetFileName($Img))$(if($Quick){'  Quick模式'}else{'  全量模式'})）---"
"State    = $($r.State)"
"Page     = $($r.Page)"
"Settle   = $($r.Settle)    (SETTLE 门槛 >=10；全量还要求战斗按钮可见)"
"Gold     = $($r.Gold)    (GOLD 门槛 >=450；TOWER 兜底要求 <100)"
"Stam     = $($r.Stam)    (STAMINA 门槛 >=60)"
"Side     = $($r.Side)"
"DistOn   = $($r.DistOn)"
"DistOff  = $($r.DistOff)"
"DistGear = $($r.DistGear)   (齿轮单态：<=0.60 即视为战斗画面)"
$齿轮可见 = ($r.DistGear -le 0.60)
$自动按钮可见 = (($r.DistOn -le 0.60 -and ($r.DistOff - $r.DistOn) -ge 0.10) -or ($r.DistOff -le 0.60 -and ($r.DistOn - $r.DistOff) -ge 0.10))
$战斗按钮可见 = ($齿轮可见 -or $自动按钮可见)
"战斗按钮可见 = $战斗按钮可见    (v1.1.28 双路：齿轮=[$齿轮可见] 或 自动按钮=[$自动按钮可见])"
"TownVotes= $($r.TownVotes)   (power=$($r.Power) welfare=$($r.Welfare) shop=$($r.Shop))"
