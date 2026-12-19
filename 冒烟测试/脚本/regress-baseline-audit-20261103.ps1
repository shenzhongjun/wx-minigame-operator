# regress-baseline-audit-20261103.ps1 — 回归基准图实测审计（离线，一次性）
# 目的：以脚本现有判据为准，逐张跑出真实输出，用于核对《回归清单》的期望是否成立。
# 用法：powershell.exe -NoProfile -ExecutionPolicy Bypass -File <本文件>
# 特性：单进程跑完全部图片；OCR 引擎只初始化一次（避免每图重建 2s）。
# 产出：表A（状态探针+弹窗分类+结算扫描）、表B（OCR 七个任务命中矩阵）
# 注意：本脚本只读图片，不抓屏、不点鼠标、不碰游戏窗口。

param(
    [string]$ImgDir = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator\测试图片集\回归图片',
    [string]$PkgScripts = '',
    [switch]$SkipOcr
)

# 默认加载**源码**（packages/），不加载货架已部署副本。
# 2026-11-21 修正：原默认值指向 ~\.workbuddy\plugins\marketplaces\... 的已部署副本，
#   源码改了但没发版时，回归会静默拿旧代码跑出「全绿」，等于闸门失效。
if ($PkgScripts -eq '') {
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $PkgScripts = Join-Path $root 'packages\wx-minigame-operator\skills\wechat-minigame-automation\scripts'
}

$ErrorActionPreference = 'Stop'
. (Join-Path $PkgScripts '_wxcommon.ps1')
. (Join-Path $PkgScripts '_wxcore.ps1')

$tasks = @('charsel', 'town', 'server', 'autobtn', 'scr1w', 'scr2w', 'settlebtn')

function Get-ImgSize([string]$p) {
    $b = New-Object System.Drawing.Bitmap $p
    $s = "$($b.Width)x$($b.Height)"
    $b.Dispose()
    return $s
}

$files = Get-ChildItem -Path $ImgDir -File | Where-Object { $_.Extension -in @('.png', '.jpg') } | Sort-Object Name
Write-Host "== 基准图审计 共 $($files.Count) 张 =="
Write-Host ""

$rowsA = @()
$rowsP = @()
$rowsB = @()
$i = 0
foreach ($f in $files) {
    $i++
    $p = $f.FullName
    Write-Host ("[{0}/{1}] {2}" -f $i, $files.Count, $f.Name)

    $sz = Get-ImgSize $p
    $pr = Invoke-WxProbe -Img $p
    $po = Invoke-WxPopup -Img $p
    $rc = Resolve-WxRetryCoords -Img $p

    $rowsA += [pscustomobject]@{
        图     = $f.Name
        尺寸   = $sz
        状态   = if ($pr.Err) { "错误:$($pr.Err)" } else { $pr.State }
        页面   = $pr.Page
        金     = $pr.Gold
        体     = $pr.Stam
        结     = $pr.Settle
        齿轮差 = $pr.DistGear
        开差   = $pr.DistOn
        关差   = $pr.DistOff
    }
    $rowsP += [pscustomobject]@{
        图       = $f.Name
        弹窗     = if ($po.Err) { "错误:$($po.Err)" } else { $po.Popup }
        型号     = $po.Kind
        金钮     = $po.GoldBtn
        再点Y    = $rc.Y
        自动扫   = $rc.Auto
        正文     = $po.OcrRaw
    }

    if ($SkipOcr) { continue }

    $cells = @{}
    foreach ($t in $tasks) {
        $o = Invoke-WxOcr -Img $p -Task $t
        if ($o.Err) { $cells[$t] = 'ERR'; continue }
        if ($o.Kind -eq 'auto') { $cells[$t] = "$($o.Class)"; continue }
        # kw 类：命中给 HIT，并把识别原文附在命中行（便于核对误报）
        $cells[$t] = if ($o.Hit) { 'HIT' } else { 'MISS' }
    }
    # 弹窗正文原文（分类器已读过一次，这里直接取结果里的）
    $rowsB += [pscustomobject]@{
        图     = $f.Name
        选角页 = $cells['charsel']
        主城   = $cells['town']
        区服   = $cells['server']
        自动战 = $cells['autobtn']
        第一屏 = $cells['scr1w']
        第二屏 = $cells['scr2w']
        结算钮 = $cells['settlebtn']
        弹窗正文 = $po.OcrRaw
    }
}

Write-Host ""
Write-Host "== 表A1 状态探针 =="
$rowsA | Format-Table -AutoSize | Out-String -Width 200 | Write-Host

Write-Host "== 表A2 弹窗分类 / 结算按钮扫描 =="
$rowsP | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host

if (-not $SkipOcr) {
    Write-Host "== 表B OCR 七任务命中矩阵（HIT=读到关键词）=="
    $rowsB | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
}

Write-Host "== 完成 =="
