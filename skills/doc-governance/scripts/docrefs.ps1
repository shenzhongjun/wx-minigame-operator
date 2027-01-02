# docrefs.ps1 — 文档引用面扫描 / 同步（doc-governor v1.1）
# 用途：改名或移动文档前，先扫出「谁在引用它」；确认后再统一替换，避免断链。
# 范围：.md 全文 + .ps1 的 # 注释行（排除 归档、.git、.trae，原 backup/ 2027-01-02 并入归档）+ 可选 MEMORY.md；-Apply 也严格只改这些位置。
# 默认只扫描不修改。加 -Apply 才落盘（必须同时给 -Replace）。
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File docrefs.ps1 -Pattern "旧文件名"
#   powershell -NoProfile -ExecutionPolicy Bypass -File docrefs.ps1 -Pattern "旧文件名" -Replace "新文件名" -Apply
# 退出码：0=成功；1=参数非法或路径不存在。

param(
  [Parameter(Mandatory = $true)]
  [string]$Pattern,

  [string]$Replace = '',
  # 留空则按脚本位置推导（scripts → doc-governance → skills → 项目根）
  [string]$Root = '',
  # 留空则取项目根上一级的 .workbuddy/memory/MEMORY.md（存在才纳入）
  [string]$MemoryFile = '',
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
if (-not $Root) {
  $Root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
}
if (-not (Test-Path -LiteralPath $Root)) {
  Write-Host "[FAIL] 项目根不存在：$Root" -ForegroundColor Red
  exit 1
}
$Root = (Resolve-Path -LiteralPath $Root).Path
if (-not $MemoryFile) {
  $parentDir = Split-Path -Parent $Root
  $MemoryFile = Join-Path $parentDir '.workbuddy\memory\MEMORY.md'
}

$files = New-Object System.Collections.ArrayList
$seen = @{}
$excludePat = '\\backup\\|\\\.git\\|\\归档\\|\\\.trae\\'
foreach ($f in (Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.md, *.ps1)) {
  if ($f.FullName -match $excludePat) { continue }
  [void]$files.Add($f)
  $seen[$f.FullName] = $true
}
if ((Test-Path -LiteralPath $MemoryFile) -and -not $seen.ContainsKey($MemoryFile)) {
  $mf = Get-Item -LiteralPath $MemoryFile
  [void]$files.Add($mf)
}

$escaped = [regex]::Escape($Pattern)
$hits = New-Object System.Collections.ArrayList
$totalHits = 0

foreach ($f in $files) {
  $lines = [System.IO.File]::ReadAllLines($f.FullName)
  $lineNums = New-Object System.Collections.ArrayList
  $fileHits = 0
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $ln = $lines[$i]
    # .ps1 只统计 # 开头的注释行，代码行和字符串字面量一律不算
    if ($f.Extension -eq '.ps1' -and $ln -notmatch '^\s*#') { continue }
    $c = [regex]::Matches($ln, $escaped).Count
    if ($c -gt 0) {
      $fileHits += $c
      if ($lineNums.Count -lt 3) { [void]$lineNums.Add([string]($i + 1)) }
    }
  }
  if ($fileHits -eq 0) { continue }
  $totalHits += $fileHits
  $rel = $f.FullName
  if ($rel.StartsWith($Root + '\')) { $rel = $rel.Substring($Root.Length + 1) }
  [void]$hits.Add([pscustomobject]@{ 文件 = $rel; 命中 = $fileHits; 行号 = ($lineNums -join ',') })
}

Write-Host '=== docrefs 引用面扫描 ==='
Write-Host "搜索：$Pattern"
Write-Host "范围：.md 全文 + .ps1 注释行（排除 归档/.trae）；文件：$($files.Count) 份；命中：$totalHits 处"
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
  $raw = [System.IO.File]::ReadAllText($f.FullName)
  $lines = [System.IO.File]::ReadAllLines($f.FullName)
  $fileChanged = 0
  $isPs1 = $f.Extension -eq '.ps1'
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $ln = $lines[$i]
    if ($isPs1 -and $ln -notmatch '^\s*#') { continue }
    if (-not $ln.Contains($Pattern)) { continue }
    $fileChanged += [regex]::Matches($ln, $escaped).Count
    $lines[$i] = $ln.Replace($Pattern, $Replace)
  }
  if ($fileChanged -eq 0) { continue }
  $nt = [string]::Join("`r`n", $lines)
  if ($raw.EndsWith("`n")) { $nt += "`r`n" }
  $enc = New-Object System.Text.UTF8Encoding($isPs1)
  [System.IO.File]::WriteAllText($f.FullName, $nt, $enc)
  $changed++
  $replaced += $fileChanged
}

Write-Host "[OK] 已替换 $replaced 处，涉及 $changed 份文件（仅 .md 正文与 .ps1 注释行）" -ForegroundColor Green
Write-Host '    下一步：跑 doccheck.ps1 复验断链（脚本范围内 0 违规）。'
exit 0
