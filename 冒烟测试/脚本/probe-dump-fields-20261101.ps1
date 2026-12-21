# 探针字段 dump（2026-11-01，诊断件，常驻）
# 状态：进行中（常驻离线诊断件）
# 复用：反复使用
# 用途：对一张截图跑**全量**探针并打印全部计数字段（Settle/Gold/Stam、模板距离 distOn/distOff 等），
#       用来定位“为什么判成了这个状态”。
#       2026-12-19 注：TOWER_PAGE 已删，紫场景战斗/结算现在如实落 UNKNOWN，排查走 settlebtn OCR（见 Invoke-WxSettleProbe）。
# 用法：powershell -ExecutionPolicy Bypass -File probe-dump-fields-20261101.ps1 -Img <png>
# 说明：wxprobe.ps1 薄壳只吐 STATE/PAGE 两行，看不到内部计数，所以需要这个。
param([Parameter(Mandatory = $true)][string]$Img, [switch]$Quick)
# 2026-12-19：原硬编码 ~\.workbuddy 货架副本路径，源码改了没发版时会静默拿旧代码 dump；
#             改为开发目录 packages/ 源码（与 regress-baseline-audit 同款相对定位）。
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$s = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $s '_wxcommon.ps1')
. (Join-Path $s '_wxcore.ps1')

$r = Invoke-WxProbe -Img $Img -Quick:$Quick
"--- 探针字段（$([System.IO.Path]::GetFileName($Img))$(if($Quick){'  Quick模式'}else{'  全量模式'})）---"
"State    = $($r.State)"
"Page     = $($r.Page)"
"Settle   = $($r.Settle)    (SETTLE 门槛 >=10；全量还要求战斗按钮可见)"
"Gold     = $($r.Gold)    (GOLD_DIALOG 门槛 >=450)"
"Stam     = $($r.Stam)    (STAMINA 门槛 >=60)"
"Side     = $($r.Side)"
"DistOn   = $($r.DistOn)"
"DistOff  = $($r.DistOff)"
"DistGear = $($r.DistGear)   (齿轮单态：<=0.60 即视为战斗画面)"
# 2026-11-08 定版口径：齿轮 <=0.20 **且** 按钮两态取小 <=0.25（AND），不再是"任一 0.60"
$齿轮可见 = ($r.DistGear -le 0.20)
$自动按钮可见 = ([math]::Min($r.DistOn, $r.DistOff) -le 0.25)
$战斗按钮可见 = ($齿轮可见 -and $自动按钮可见)
"战斗按钮可见 = $战斗按钮可见    (齿轮<=0.20=[$齿轮可见] AND 按钮最小<=0.25=[$自动按钮可见])"
# 2026-11-10 起主城改 OCR 身份区判（旧 TownVotes/Power/Welfare/Shop 字段已删除）
"TownTop = $($r.TownTop)   TownBot = $($r.TownBot)   (顶部四按钮/底部四按钮命中数；-1=未评估，顶部满票短路)"
