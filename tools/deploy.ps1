# deploy.ps1 — 发布脚本（源码仓 → WorkBuddy 运行目录）
# 管两类东西（2026-11-06 起统一入口）：
#   packages/<包名>  → ~\.workbuddy\plugins\marketplaces\my-experts\plugins\<包名>\   （专家包）
#   skills/<技能名>  → ~\.workbuddy\skills\<技能名>\                                   （默认 AI 技能）
# 模式：源码目录是唯一真相，运行目录只是发布产物，只写不改。
# 默认只对比；加 -Apply 才真正复制。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -Apply
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -Package wx-minigame-operator -Apply   # 名字对专家包和技能都生效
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
  [string]$Target = '',
  [string]$SkillTarget = ''
)

$ErrorActionPreference = 'Stop'

if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
if (-not $Target) { $Target = Join-Path $env:USERPROFILE '.workbuddy\plugins\marketplaces\my-experts\plugins' }
if (-not $SkillTarget) { $SkillTarget = Join-Path $env:USERPROFILE '.workbuddy\skills' }
$pkgRoot = Join-Path $Root 'packages'
$skillRoot = Join-Path $Root 'skills'

$script:blocked = $false
function Block([string]$msg) {
  Write-Host "[BLOCK] $msg" -ForegroundColor Red
  $script:blocked = $true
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

# --- 收集发布单元：专家包（有 plugin.json）+ 技能（有 SKILL.md）---
$units = @()
foreach ($d in (Get-ChildItem -LiteralPath $pkgRoot -Directory -ErrorAction SilentlyContinue)) {
  if (Test-Path (Join-Path $d.FullName '.codebuddy-plugin\plugin.json')) {
    $units += @{ Type = '专家包'; Name = $d.Name; Src = $d.FullName; Dst = (Join-Path $Target $d.Name) }
  }
}
foreach ($d in (Get-ChildItem -LiteralPath $skillRoot -Directory -ErrorAction SilentlyContinue)) {
  if (Test-Path (Join-Path $d.FullName 'SKILL.md')) {
    $units += @{ Type = '技能'; Name = $d.Name; Src = $d.FullName; Dst = (Join-Path $SkillTarget $d.Name) }
  }
}
if ($Package.Count -gt 0) { $units = @($units | Where-Object { $Package -contains $_.Name }) }

Write-Host '=== deploy 发布检查（专家包 + 默认 AI 技能）==='
Write-Host "专家包源码：$pkgRoot"
Write-Host "  → $Target"
Write-Host "技能源码：$skillRoot"
Write-Host "  → $SkillTarget"
Write-Host ''

if ($units.Count -eq 0) {
  Write-Host '[FAIL] 没有找到任何发布单元（packages\ 缺 .codebuddy-plugin\plugin.json / skills\ 缺 SKILL.md）' -ForegroundColor Red
  exit 2
}

$rows = @()
$needApply = @()

foreach ($u in $units) {
  $src = $u.Src; $dst = $u.Dst; $n = $u.Name; $t = $u.Type

  # 目标若是链接，直接拒绝（WorkBuddy 官方工具 realpath 不认，2026-11-03 实测）
  if (Test-Path $dst) {
    $it = Get-Item -LiteralPath $dst -Force
    if ($it.LinkType) { Block "$t $n：部署位置是 $($it.LinkType) 链接，官方校验不认，请改回实体目录"; continue }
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

  $srcVersion = if ($t -eq '专家包') { Get-PkgVersion $src } else { '' }

  $rows += [pscustomobject]@{
    类型     = $t
    名称     = $n
    源码版本 = $(if ($srcVersion) { $srcVersion } else { '-' })
    已部署   = $(if ($deployedVersion) { "$deployedVersion @ $deployedCommit" } else { '未部署' })
    变更     = $changed
    新增     = $missing
    多余     = $extra
    状态     = $state
  }

  if ($diff -gt 0 -or $tampered) { $needApply += $u }
  # -Refresh：内容已一致但还没有 .deployed.json 时，补写溯源标记
  elseif ($Refresh -and -not (Test-Path $depFile)) { $needApply += $u }
}

$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host

# 版本一致性检查（仅专家包，技能无版本号）
foreach ($u in ($units | Where-Object { $_.Type -eq '专家包' })) {
  $v1 = Get-PkgVersion $u.Src
  $v2 = Get-MarketVersion $u.Name
  if ($v2 -and $v1 -ne $v2) {
    Write-Host "[WARN] $($u.Name)：plugin.json 版本 $v1 与 marketplace.json 版本 $v2 不一致" -ForegroundColor Yellow
    Write-Host "       发布后跑：python3 <expert-manager>\scripts\register_expert.py `"$(Join-Path $Target $u.Name)`""
  }
}

# --- 已安装副本（cache）漂移检测（只读，2026-11-07 增）---
# 技能注册按 installed_plugins.json 的 installPath 解析（cache 目录）；deploy 只写 marketplace 部署目录，
# 两处不一致 = 会话加载的仍是旧安装副本（2026-11-07 实锤过一轮）。这里只报不修：
# 刷新要靠专家中心的更新/重装动作，由客户端重新解包，不属于本脚本的写入范围。
$ipFile = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Target))) 'installed_plugins.json'
if (Test-Path $ipFile) {
  $marketName = Split-Path -Leaf (Split-Path -Parent $Target)
  try { $ip = Get-Content -LiteralPath $ipFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $ip = $null }
  if ($ip) {
    foreach ($u in ($units | Where-Object { $_.Type -eq '专家包' })) {
      try {
        $e = @($ip.plugins.("$($u.Name)@$marketName"))[0]
        if (-not $e -or -not $e.installPath) { continue }
        if (-not (Test-Path -LiteralPath $e.installPath)) {
          Write-Host "[WARN] $($u.Name)：已安装副本目录不存在（$($e.installPath)），可能已卸载或从未安装" -ForegroundColor Yellow
          continue
        }
        $mA = Get-Manifest $u.Dst
        $mB = Get-Manifest $e.installPath
        $drift = 0
        foreach ($k in $mA.Keys) { if (-not $mB.ContainsKey($k) -or $mB[$k] -ne $mA[$k]) { $drift++ } }
        foreach ($k in $mB.Keys) { if ($k -match '^\.in_use\\' -or $k -match '^\.(deployed\.json|pending-preview-session|created-by-session)$') { continue }; if (-not $mA.ContainsKey($k)) { $drift++ } }
        if ($drift -gt 0) {
          Write-Host "[WARN] $($u.Name)：已安装副本（$($e.version)，$($e.installPath)）与发布目录不一致（$drift 处）" -ForegroundColor Yellow
          Write-Host "       会话实际加载的是已安装副本；请到专家中心更新/重装该专家，让客户端重新解包后再发任务" -ForegroundColor Yellow
        } else {
          Write-Host "[OK] $($u.Name)：已安装副本与发布目录一致（$($e.version)）" -ForegroundColor Green
        }
      } catch { }
    }
  }
} else {
  Write-Host "[INFO] 未找到 $ipFile，跳过已安装副本检查" -ForegroundColor DarkGray
}

if ($script:blocked) { Write-Host '[BLOCK] 有阻塞项，未执行复制' -ForegroundColor Red; exit 2 }

if (-not $Apply) {
  if ($needApply.Count -eq 0) { Write-Host '[PASS] 全部一致，无需发布' -ForegroundColor Green; exit 0 }
  Write-Host "[INFO] 待发布：$((($needApply | ForEach-Object { $_.Name })) -join ', ')；确认后加 -Apply 执行" -ForegroundColor Yellow
  exit 1
}

# --- 执行发布 ---
foreach ($u in $needApply) {
  $src = $u.Src; $dst = $u.Dst; $n = $u.Name; $t = $u.Type

  if (Test-Path (Join-Path $dst '.deployed.json')) {
    $dep = Get-Content -LiteralPath (Join-Path $dst '.deployed.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($dep.contentHash) {
      $mt = Get-Manifest $dst
      $now = ($mt.Keys | Sort-Object | ForEach-Object { "$_=$($mt[$_])" }) -join ';'
      $sha = [System.Security.Cryptography.SHA256]::Create()
      $nowHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($now)) | ForEach-Object { $_.ToString('x2') })
      if ($nowHash -ne $dep.contentHash -and -not $Force) {
        Block "$t $n：部署目录里有上次发布后的手工改动，会被覆盖。确认放弃请加 -Force"
        continue
      }
      if ($nowHash -ne $dep.contentHash) { Write-Host "[WARN] $t $n：强制覆盖部署目录的手工改动" -ForegroundColor Yellow }
    }
  }

  $rc = Start-Process -FilePath 'robocopy.exe' -ArgumentList @($src, $dst, '/MIR', '/XD', '.git', '/NFL', '/NDL', '/NJH', '/NJS', '/NP') -Wait -PassThru -WindowStyle Hidden
  if ($rc.ExitCode -ge 8) { Block "$t $n：robocopy 失败（exit=$($rc.ExitCode)）"; continue }

  $commit = ''
  Push-Location $Root
  try { $commit = (git rev-parse --short HEAD 2>$null) } catch { }
  Pop-Location

  $ms = Get-Manifest $dst
  $now = ($ms.Keys | Sort-Object | ForEach-Object { "$_=$($ms[$_])" }) -join ';'
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $nowHash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($now)) | ForEach-Object { $_.ToString('x2') })

  $dep = [ordered]@{
    name        = $n
    type        = $t
    version     = $(if ($t -eq '专家包') { Get-PkgVersion $dst } else { '' })
    commit      = $commit
    deployedAt  = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    source      = $src
    fileCount   = $ms.Count
    contentHash = $nowHash
  }
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText((Join-Path $dst '.deployed.json'), ($dep | ConvertTo-Json), $enc)

  Write-Host "[OK] 已发布 $t $n（$commit，$($ms.Count) 文件）" -ForegroundColor Green
}

if ($script:blocked) { exit 2 }
exit 0
