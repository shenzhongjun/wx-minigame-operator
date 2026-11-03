# deploy.ps1 — 专家包发布脚本（源码仓 → WorkBuddy 专家目录）
# 模式：packages/<包名> 是唯一源码；marketplace\plugins\<包名> 只是发布产物，只写不改。
# 默认只对比（-Status 行为）；加 -Apply 才真正复制。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -Package doc-governor -Apply
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -Apply -Force
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -Apply -Refresh   # 内容已一致，只补 .deployed.json 溯源
#
# 退出码：0=一致/发布成功；1=有差异（仅对比模式）；2=被安全检查拦住。

param(
  [string[]]$Package = @(),
  [switch]$Apply,
  [switch]$Force,
  [switch]$Refresh,
  [string]$Root = '',
  [string]$Target = ''
)

$ErrorActionPreference = 'Stop'

if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
if (-not $Target) { $Target = Join-Path $env:USERPROFILE '.workbuddy\plugins\marketplaces\my-experts\plugins' }
$pkgRoot = Join-Path $Root 'packages'

$script:blocked = $false
function Block([string]$msg) {
  Write-Host "[BLOCK] $msg" -ForegroundColor Red
  $script:blocked = $true
}

function Get-PkgList {
  if ($Package.Count -gt 0) { return $Package }
  $list = @()
  foreach ($d in (Get-ChildItem -LiteralPath $pkgRoot -Directory -ErrorAction SilentlyContinue)) {
    if (Test-Path (Join-Path $d.FullName '.codebuddy-plugin\plugin.json')) { $list += $d.Name }
  }
  return $list
}

# 文件清单：相对路径 -> 内容 sha256（排除 .git 与 .deployed.json）
function Get-Manifest([string]$dir) {
  $m = @{}
  if (-not (Test-Path $dir)) { return $m }
  foreach ($f in (Get-ChildItem -LiteralPath $dir -Recurse -File -Force)) {
    $rel = $f.FullName.Substring($dir.Length).TrimStart('\')
    if ($rel -like '.git\*') { continue }
    # 部署侧运行时产物（WorkBuddy 自己写的），不算源码差异
    if ($rel -match '^\.(deployed\.json|pending-preview-session|created-by-session)$') { continue }
    $m[$rel] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
  }
  return $m
}

function Get-PkgVersion([string]$dir) {
  $p = Join-Path $dir '.codebuddy-plugin\plugin.json'
  if (-not (Test-Path $p)) { return '' }
  try { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json).version } catch { return '?' }
}

function Get-MarketVersion([string]$name) {
  $mp = Join-Path (Split-Path -Parent $Target) '.codebuddy-plugin\marketplace.json'
  if (-not (Test-Path $mp)) { return '' }
  try {
    $j = Get-Content -LiteralPath $mp -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $j.plugins) { if ($p.name -eq $name) { return $p.version } }
  } catch { return '' }
  return ''
}

Write-Host '=== deploy 专家包发布检查 ==='
Write-Host "源码：$pkgRoot"
Write-Host "目标：$Target"
Write-Host ''

$names = Get-PkgList
if ($names.Count -eq 0) {
  Write-Host '[FAIL] packages\ 下没有找到任何专家包（缺 .codebuddy-plugin\plugin.json）' -ForegroundColor Red
  exit 2
}

$rows = @()
$needApply = @()

foreach ($n in $names) {
  $src = Join-Path $pkgRoot $n
  $dst = Join-Path $Target $n

  if (-not (Test-Path (Join-Path $src '.codebuddy-plugin\plugin.json'))) {
    Block "$n：源码缺 .codebuddy-plugin\plugin.json"
    continue
  }

  # 目标若是链接，直接拒绝（WorkBuddy 官方工具 realpath 不认，2026-11-03 实测）
  if (Test-Path $dst) {
    $it = Get-Item -LiteralPath $dst -Force
    if ($it.LinkType) { Block "$n：部署位置是 $($it.LinkType) 链接，官方校验不认，请改回实体目录"; continue }
  }

  $ms = Get-Manifest $src
  $mt = Get-Manifest $dst
  $changed = 0; $missing = 0; $extra = 0
  foreach ($k in $ms.Keys) {
    if (-not $mt.ContainsKey($k)) { $missing++ }
    elseif ($mt[$k] -ne $ms[$k]) { $changed++ }
  }
  foreach ($k in $mt.Keys) { if (-not $ms.ContainsKey($k)) { $extra++ } }

  $diff = $changed + $missing + $extra
  $deployedVersion = ''; $deployedCommit = ''; $tampered = $false
  $depFile = Join-Path $dst '.deployed.json'
  if (Test-Path $depFile) {
    try {
      $dep = Get-Content -LiteralPath $depFile -Raw -Encoding UTF8 | ConvertFrom-Json
      $deployedVersion = $dep.version
      $deployedCommit = $dep.commit
      # 上次发布后目标又被手改过？
      if ($dep.contentHash) {
        $now = ($mt.Keys | Sort-Object | ForEach-Object { "$_=$($mt[$_])" }) -join ';'
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $nowHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($now)) | ForEach-Object { $_.ToString('x2') })
        if ($nowHash -ne $dep.contentHash) { $tampered = $true }
      }
    } catch { }
  }

  $state = if ($diff -eq 0 -and -not $tampered) { '一致' } else { '待发布' }
  if ($tampered) { $state = '目标被手改' }

  $rows += [pscustomobject]@{
    包       = $n
    源码版本 = (Get-PkgVersion $src)
    已部署   = $(if ($deployedVersion) { "$deployedVersion @ $deployedCommit" } else { '未部署' })
    变更     = $changed
    新增     = $missing
    多余     = $extra
    状态     = $state
  }

  if ($diff -gt 0 -or $tampered) { $needApply += $n }
  # -Refresh：内容已一致但还没有 .deployed.json 时，补写溯源标记
  elseif ($Refresh -and -not (Test-Path $depFile)) { $needApply += $n }
}

$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host

# 版本一致性检查
foreach ($n in $names) {
  $v1 = Get-PkgVersion (Join-Path $pkgRoot $n)
  $v2 = Get-MarketVersion $n
  if ($v2 -and $v1 -ne $v2) {
    Write-Host "[WARN] $n：plugin.json 版本 $v1 与 marketplace.json 版本 $v2 不一致" -ForegroundColor Yellow
    Write-Host "       发布后跑：python3 <expert-manager>\scripts\register_expert.py `"$(Join-Path $Target $n)`""
  }
}

if ($script:blocked) { Write-Host '[BLOCK] 有阻塞项，未执行复制' -ForegroundColor Red; exit 2 }

if (-not $Apply) {
  if ($needApply.Count -eq 0) { Write-Host '[PASS] 全部一致，无需发布' -ForegroundColor Green; exit 0 }
  Write-Host "[INFO] 待发布：$($needApply -join ', ')；确认后加 -Apply 执行" -ForegroundColor Yellow
  exit 1
}

# --- 执行发布 ---
foreach ($n in $needApply) {
  $src = Join-Path $pkgRoot $n
  $dst = Join-Path $Target $n

  if (Test-Path (Join-Path $dst '.deployed.json')) {
    $dep = Get-Content -LiteralPath (Join-Path $dst '.deployed.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($dep.contentHash) {
      $mt = Get-Manifest $dst
      $now = ($mt.Keys | Sort-Object | ForEach-Object { "$_=$($mt[$_])" }) -join ';'
      $sha = [System.Security.Cryptography.SHA256]::Create()
      $nowHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($now)) | ForEach-Object { $_.ToString('x2') })
      if ($nowHash -ne $dep.contentHash -and -not $Force) {
        Block "$n：部署目录里有上次发布后的手工改动，会被覆盖。确认放弃请加 -Force"
        continue
      }
      if ($nowHash -ne $dep.contentHash) { Write-Host "[WARN] $n：强制覆盖部署目录的手工改动" -ForegroundColor Yellow }
    }
  }

  $rc = Start-Process -FilePath 'robocopy.exe' -ArgumentList @($src, $dst, '/MIR', '/XD', '.git', '/NFL', '/NDL', '/NJH', '/NJS', '/NP') -Wait -PassThru -WindowStyle Hidden
  if ($rc.ExitCode -ge 8) { Block "$n：robocopy 失败（exit=$($rc.ExitCode)）"; continue }

  $commit = ''
  Push-Location $Root
  try { $commit = (git rev-parse --short HEAD 2>$null) } catch { }
  Pop-Location

  $ms = Get-Manifest $dst
  $now = ($ms.Keys | Sort-Object | ForEach-Object { "$_=$($ms[$_])" }) -join ';'
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $nowHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($now)) | ForEach-Object { $_.ToString('x2') })

  $dep = [ordered]@{
    package     = $n
    version     = (Get-PkgVersion $dst)
    commit      = $commit
    deployedAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    source      = $src
    fileCount   = $ms.Count
    contentHash = $nowHash
  }
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText((Join-Path $dst '.deployed.json'), ($dep | ConvertTo-Json), $enc)

  Write-Host "[OK] 已发布 $n（$(Get-PkgVersion $dst) @ $commit，$($ms.Count) 文件）" -ForegroundColor Green
}

if ($script:blocked) { exit 2 }
exit 0
