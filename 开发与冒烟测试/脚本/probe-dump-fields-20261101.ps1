# 判定字段 dump（2026-12-27 改版：原探针字段 dump，现改调统一判定 Invoke-WxScreenJudge）
# 状态：进行中（常驻离线诊断件）
# 复用：反复使用
# 用途：对一张截图跑统一判定并打印全部证据字段（Kind:Value / Gold / GoldBtn / Stam / Raw），
#       用来定位“为什么判成了这个结果”。
# 用法：powershell -ExecutionPolicy Bypass -File probe-dump-fields-20261101.ps1 -Img <png>
param([Parameter(Mandatory = $true)][string]$Img)
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$s = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
. (Join-Path $s '_wxcommon.ps1')
. (Join-Path $s '_wxcore.ps1')

$r = Invoke-WxScreenJudge -Img $Img
"--- 判定字段（$([System.IO.Path]::GetFileName($Img))）---"
if ($r.Err) { "Err      = $($r.Err) (exit $($r.ExitCode))"; exit 1 }
"Screen   = $($r.Kind):$($r.Value)"
"Gold     = $($r.Gold)    (金框诊断像素，不参与判定)"
"GoldBtn  = $($r.GoldBtn)    (金确定钮带像素；>=400 才算疑似弹窗去读正文)"
"Stam     = $($r.Stam)    (绿字区像素；>=60 才算体力/门票弹窗)"
"Raw      = [$($r.Raw)]    (弹窗正文/结算按钮/选角标题等，按判定类型填)"
