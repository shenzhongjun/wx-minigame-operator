# devbom.ps1 — .ps1 落盘双校验：UTF-8 BOM + Parser 语法（wx-dev v0.1）
# 用途：批量检查 .ps1 是否带 BOM、语法是否 0 错误；-FixBom 字节级补 BOM（绝不用 Get-Content 写回，那会固化乱码）。
# 铁律参考：工作区记忆「.ps1 落盘必须 BOM+Parser 双校验后才准执行，无例外」；全仓体检不含 归档（史料不追溯，原 backup/ 2027-01-02 并入归档）。
# 用法：
#   全仓体检：powershell -NoProfile -ExecutionPolicy Bypass -File devbom.ps1
#   单件校验：powershell -NoProfile -ExecutionPolicy Bypass -File devbom.ps1 -Path <文件或目录>
#   补 BOM：  powershell -NoProfile -ExecutionPolicy Bypass -File devbom.ps1 -Path <文件> -FixBom
# 退出码：0=零违规；1=有违规；2=路径不存在或不是 .ps1。

param(
  [string]$Root = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator',
  [string]$Path = '',
  [switch]$FixBom
)

$ErrorActionPreference = 'Stop'

# --- 排除目录（史料与图片，不追溯）---
$script:excludeDirs = @('.git', 'backup', '归档', '.screenshots', '测试图片集', 'node_modules')

function Test-Excluded([string]$root, [string]$full) {
  $rel = $full.Substring($root.Length).TrimStart('\')
  foreach ($s in ($rel -split '\\')) {
    if ($script:excludeDirs -contains $s) { return $true }
  }
  return $false
}

function Get-Disp([string]$p) {
  if ($p.StartsWith($Root, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $p.Substring($Root.Length).TrimStart('\').Replace('\', '/')
  }
  return $p
}

# --- 收集待检文件 ---
$targets = @()
$scopeLabel = ''
if ($Path -ne '') {
  if (-not (Test-Path -LiteralPath $Path)) {
    Write-Host "[FAIL] 路径不存在：$Path" -ForegroundColor Red
    exit 2
  }
  $item = Get-Item -LiteralPath $Path
  if ($item.PSIsContainer) {
    $targets = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Filter *.ps1)
    $scopeLabel = "指定目录：$($item.FullName)"
  } else {
    if ($item.Extension -ne '.ps1') {
      Write-Host "[FAIL] 不是 .ps1：$Path" -ForegroundColor Red
      exit 2
    }
    $targets = @($item)
    $scopeLabel = "指定文件：$($item.FullName)"
  }
} else {
  if (-not (Test-Path -LiteralPath $Root)) {
    Write-Host "[FAIL] 项目根不存在：$Root" -ForegroundColor Red
    exit 2
  }
  foreach ($f in (Get-ChildItem -LiteralPath $Root -Recurse -File -Filter *.ps1)) {
    if (-not (Test-Excluded $Root $f.FullName)) { $targets += $f }
  }
  $scopeLabel = "$Root（不含 归档）"
}

# --- 检查函数 ---
function Test-HasBom([string]$p) {
  $fs = [System.IO.File]::OpenRead($p)
  try {
    $buf = New-Object byte[] 3
    $n = $fs.Read($buf, 0, 3)
    return ($n -ge 3 -and $buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF)
  } finally { $fs.Dispose() }
}

function Add-BomBytes([string]$p) {
  # 字节级前插 BOM：读全部字节 → 拼 EF BB BF → 整体写回。全程不经文本编码，杜绝 Get-Content 固化乱码。
  $bytes = [System.IO.File]::ReadAllBytes($p)
  $out = New-Object byte[] ($bytes.Length + 3)
  $out[0] = 0xEF; $out[1] = 0xBB; $out[2] = 0xBF
  [Array]::Copy($bytes, 0, $out, 3, $bytes.Length)
  [System.IO.File]::WriteAllBytes($p, $out)
}

# --- 逐文件检查（先补 BOM 再解析，保证 Parser 读到的是修完的文件）---
$script:issues = New-Object System.Collections.ArrayList
$fixedCount = 0
foreach ($f in $targets) {
  $disp = Get-Disp $f.FullName
  if (-not (Test-HasBom $f.FullName)) {
    if ($FixBom) {
      Add-BomBytes $f.FullName
      $fixedCount++
      Write-Host "[FIX] 已补 BOM：$disp" -ForegroundColor Yellow
    } else {
      [void]$script:issues.Add([pscustomobject]@{ 文件 = $disp; 问题 = '缺 UTF-8 BOM'; 建议 = '跑 devbom.ps1 -Path <文件> -FixBom（字节级补，勿手改）' })
    }
  }
  $errs = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
  if ($errs -and $errs.Count -gt 0) {
    $e = $errs[0]
    $first = '行{0}：{1}' -f $e.Extent.StartLineNumber, $e.Message
    [void]$script:issues.Add([pscustomobject]@{ 文件 = $disp; 问题 = ("语法错误（共{0}处）" -f $errs.Count); 建议 = $first })
  }
}

# --- 汇总 ---
Write-Host ''
Write-Host '=== devbom .ps1 双校验（BOM + Parser）==='
Write-Host "扫描范围：$scopeLabel"
Write-Host ('扫描 ps1：{0} 份' -f $targets.Count)
if ($fixedCount -gt 0) { Write-Host ('已补 BOM：{0} 份' -f $fixedCount) -ForegroundColor Yellow }
if ($script:issues.Count -gt 0) {
  Write-Host ''
  $script:issues | Format-Table -AutoSize -Wrap
  Write-Host ('[FAIL] {0} 条违规' -f $script:issues.Count) -ForegroundColor Red
  exit 1
}
Write-Host '[PASS] 零违规' -ForegroundColor Green
exit 0
