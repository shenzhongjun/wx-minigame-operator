# wxshotclean.ps1 — 清理「测试图片集\运行截图」里超过保留期的截图
# 用途：清理「测试图片集\运行截图」里超过 15 天保留期的截图（回归图片/标定图片绝不碰）。
# 规则：运行截图只留最近 15 天（2026-11-02 定 5 天，2026-12-26 用户改 15 天）；回归图片/ 与 标定图片/ 永久保留，本脚本绝不碰。
# 用法：默认只列清单不删除；确认后加 -Apply 才真删。
#   例：powershell -ExecutionPolicy Bypass -File wxshotclean.ps1
#       powershell -ExecutionPolicy Bypass -File wxshotclean.ps1 -Apply
# 状态：进行中（常驻维护工具；保留规则 2026-12-26 改为 15 天）
# 复用：反复使用（默认只列清单不删除，-Apply 才真删）
param(
    [int]$Days = 15,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'

# 项目根 = scripts 的上两级（开发与冒烟测试\脚本 -> 项目根）
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$run  = Join-Path $root '测试图片集\运行截图'
$reg  = Join-Path $root '测试图片集\回归图片'

if (-not (Test-Path $run)) {
    Write-Host "FAIL 目录不存在：$run"
    exit 2
}
# 安全闸：只准清 运行截图，路径里绝不能出现 回归图片
if ($run -notmatch '运行截图$' -or $run -match '回归图片') {
    Write-Host "FAIL 目标路径不安全，已中止：$run"
    exit 3
}

$limit = (Get-Date).AddDays(-$Days)

# 保护闸：被任何脚本或文档按文件名引用的图，一律不动（它们是标定/回归素材，不是过程截图）
# 2026-11-06 扩围：改扫全仓 *.md/*.ps1（排除 归档/.git，原 backup/ 已并入 归档）。此前只扫 冒烟测试+开发文档，
# 漏掉包内 coords.md 的引用，导致 金卡特权礼包弹窗-20261031.png 被误删（开发待办 #21）
$refText = ''
foreach ($f in (Get-ChildItem $root -Recurse -File -Include *.ps1, *.md)) {
    if ($f.FullName -match '\\归档\\|\\.git\\') { continue }
    $refText += [System.IO.File]::ReadAllText($f.FullName)
}

$all   = Get-ChildItem $run -File
$old   = $all | Where-Object { $_.LastWriteTime -lt $limit } | Sort-Object LastWriteTime
$keep  = @(); $del = @()
foreach ($f in $old) {
    if ($refText.Contains($f.Name)) { $keep += $f } else { $del += $f }
}

Write-Host "保留期：$Days 天（早于 $($limit.ToString('yyyy-MM-dd HH:mm')) 的将被清理）"
Write-Host "目标：$run"
Write-Host "当前 $($all.Count) 张：过期 $($old.Count) 张，其中被脚本/文档引用 $($keep.Count) 张（跳过），实际待清理 $($del.Count) 张"

if ($keep.Count -gt 0) {
    Write-Host '—— 以下过期但被引用，已跳过 ——'
    foreach ($f in $keep) { Write-Host ("  {0}  {1}" -f $f.LastWriteTime.ToString('yyyy-MM-dd'), $f.Name) }
}

if ($del.Count -eq 0) {
    Write-Host "OK 没有可清理的截图"
    exit 0
}

$sum = 0
Write-Host '—— 待清理 ——'
foreach ($f in $del) {
    $sum += $f.Length
    Write-Host ("  {0}  {1}  {2:N0} KB" -f $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), $f.Name, ($f.Length / 1KB))
}
Write-Host ("合计 {0:N1} MB" -f ($sum / 1MB))

if (-not $Apply) {
    Write-Host "DRY-RUN 只报告未删除；确认无误后加 -Apply 执行"
    exit 0
}

foreach ($f in $del) { Remove-Item -LiteralPath $f.FullName -Force }
Write-Host "DONE 已删除 $($del.Count) 张，剩余 $((Get-ChildItem $run -File).Count) 张"
if (Test-Path $reg) { Write-Host "回归图片未受影响：$((Get-ChildItem $reg -File).Count) 张" }
exit 0
