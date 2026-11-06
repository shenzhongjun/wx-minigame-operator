# docrefs.ps1 — 文档引用面扫描 / 同步（doc-governor v1.0）
# 用途：改名或移动文档前，先扫出「谁在引用它」；确认后再统一替换，避免断链。
# 默认只扫描不修改。加 -Apply 才落盘（必须同时给 -Replace）。
# 范围：项目根下 *.md / *.ps1（排除 backup、.git）+ 工作区 .workbuddy/memory/MEMORY.md
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File docrefs.ps1 -Pattern "旧文件名"
#   powershell -NoProfile -ExecutionPolicy Bypass -File docrefs.ps1 -Pattern "旧文件名" -Replace "新文件名" -Apply
# 退出码：0=成功；1=参数非法。

param(
  [Parameter(Mandatory = $true)]
  [string]$Pattern,

  [string]$Replace = '',
  [string]$Root = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator',
  [string]$MemoryFile = 'C:\Users\zhouyijie\WorkBuddy\游戏\.workbuddy\memory\MEMORY.md',
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'

if ($Apply -and $Replace.Length -eq 0) {
  Write-Host '[FAIL] 加 -Apply 必须同时给 -Replace' -ForegroundColor Red
  exit 1
}
if ($Pattern.Length -lt 3) {
  Write-Host '[FAIL] -Pattern 太短（<3 字符），容易误伤，请给完整文件名或足够长的片段' -ForegroundColor Red
  exit 1
}
if (-not (Test-Path $Root)) {
  Write-Host "[FAIL] 项目根不存在：$Root" -ForegroundColor Red
  exit 1
}

$files = New-Object System.Collections.ArrayList
foreach ($f in (Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.md, *.ps1)) {
  if ($f.FullName -match '\\backup\\|\\\.git\\|\\归档\\') { continue }
  [void]$files.Add($f)
}
if (Test-Path $MemoryFile) {
  [void]$files.Add((Get-Item -LiteralPath $MemoryFile))
}

$hits = New-Object System.Collections.ArrayList
$totalHits = 0

foreach ($f in $files) {
  $t = [System.IO.File]::ReadAllText($f.FullName)
  $ms = [regex]::Matches($t, [regex]::Escape($Pattern))
  if ($ms.Count -eq 0) { continue }

  $lines = New-Object System.Collections.ArrayList
  $i = 0
  foreach ($ln in ($t -split "`n")) {
    $i++
    if ($ln.Contains($Pattern) -and $lines.Count -lt 3) { [void]$lines.Add([string]$i) }
  }
  $totalHits += $ms.Count
  $rel = $f.FullName
  if ($rel.StartsWith($Root + '\')) { $rel = $rel.Substring($Root.Length + 1) }
  [void]$hits.Add([pscustomobject]@{ 文件 = $rel; 命中 = $ms.Count; 行号 = ($lines -join ',') })
}

Write-Host '=== docrefs 引用面扫描 ==='
Write-Host "搜索：$Pattern"
Write-Host "文件：$($files.Count) 份；命中：$totalHits 处"
Write-Host ''

if ($hits.Count -eq 0) {
  Write-Host '[INFO] 0 命中——可以安全改动，无引用需同步' -ForegroundColor Green
  exit 0
}

$hits | Format-Table -AutoSize | Out-String -Width 200 | Write-Host

if (-not $Apply) {
  Write-Host 'DRY-RUN 只扫描未修改；确认清单无误后加 -Replace <新名> -Apply 执行' -ForegroundColor Yellow
  exit 0
}

$changed = 0
$replaced = 0
foreach ($f in $files) {
  $t = [System.IO.File]::ReadAllText($f.FullName)
  if (-not $t.Contains($Pattern)) { continue }
  $n = [regex]::Matches($t, [regex]::Escape($Pattern)).Count
  $nt = $t.Replace($Pattern, $Replace)
  if ($nt -eq $t) { continue }
  $isPs1 = $f.Extension -eq '.ps1'
  $enc = New-Object System.Text.UTF8Encoding($isPs1)
  [System.IO.File]::WriteAllText($f.FullName, $nt, $enc)
  $changed++
  $replaced += $n
}

Write-Host "[OK] 已替换 $replaced 处，涉及 $changed 份文件" -ForegroundColor Green
Write-Host '    下一步：跑 doccheck.ps1 复验断链（必须 0 违规）。'
exit 0
