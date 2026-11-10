# deploy.ps1 — 发布脚本（源码仓 → WorkBuddy 运行目录）
# 写三处（2026-11-07 起「发布即生效」）：
#   ① packages/<包名> → ~\.workbuddy\plugins\marketplaces\my-experts\plugins\<包名>\   （货架）
#   ② 同一份货架内容 → installed_plugins.json 记录的 installPath                      （运行副本，新会话读这份）
#   ③ skills/<技能名> → ~\.workbuddy\skills\<技能名>\                                   （默认 AI 技能）
# 模式：源码目录是唯一真相，运行目录只是发布产物，只写不改。默认只对比；加 -Apply 才真正复制。
#
# 版本号规则（2026-11-07 定版）：marketplace.json 与 installed_plugins.json 的版本都不对齐、不冻结。
#   真实版本看 plugin.json 与 .deployed.json；台账里的 1.1.4 只是当年那个 cache 格子名，不参与比较。
#   客户端只在主动 updatePlugins 时比版本，日常不会因为版本变化重装，发布脚本负责把副本内容换新。
# 红线：运行时数据（任务清单、截图、日志）一律写包外，每次发布会被 /MIR 清掉。
#
# 用法（从项目根目录执行）：
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1 -Apply
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1 -Package wx-minigame-operator -Apply   # 名字对专家包和技能都生效
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1 -Apply -Force
#   powershell -NoProfile -ExecutionPolicy Bypass -File skills\wx-dev\scripts\deploy.ps1 -Apply -Refresh   # 内容已一致，只补 .deployed.json 溯源
#
# 退出码：0=一致/发布成功；1=有差异（仅对比模式）；2=被安全检查拦住；3=运行副本同步失败。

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

if (-not $Root) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..')) }
if (-not $Target) { $Target = Join-Path $env:USERPROFILE '.workbuddy\plugins\marketplaces\my-experts\plugins' }
if (-not $SkillTarget) { $SkillTarget = Join-Path $env:USERPROFILE '.workbuddy\skills' }
$pkgRoot = Join-Path $Root 'packages'
$skillRoot = Join-Path $Root 'skills'

$script:blocked = $false
$script:skippedNames = @()
$script:copyFailed = $false
$script:copyDriftCount = 0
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

# --- 已安装副本同步（2026-11-07「发布即生效」）---
# 会话按 installed_plugins.json 的 installPath 加载组件。台账由客户端维护，本脚本一个字不改，
# 只把货架内容镜像进那个目录：路径不变、版本不变，内容换成最新。
function Get-CopyDrift($srcManifest, $dstManifest) {
  $d = 0
  foreach ($k in $srcManifest.Keys) {
    if (-not $dstManifest.ContainsKey($k) -or $dstManifest[$k] -ne $srcManifest[$k]) { $d++ }
  }
  foreach ($k in $dstManifest.Keys) {
    # .in_use 是客户端写的进程标记，不属于包内容
    if ($k -match '^\.in_use\\' -or $k -match '^\.(deployed\.json|pending-preview-session|created-by-session)$') { continue }
    if (-not $srcManifest.ContainsKey($k)) { $d++ }
  }
  return $d
}

function Get-InstalledCopyRecord([string]$name, [string]$marketName, [string]$ipFile) {
  if (-not (Test-Path -LiteralPath $ipFile)) { return @{ State='跳过'; Msg="未找到 $ipFile"; Record=$null } }
  try { $ip = Get-Content -LiteralPath $ipFile -Raw -Encoding UTF8 | ConvertFrom-Json }
  catch { return @{ State='失败'; Msg='installed_plugins.json 解析失败'; Record=$null } }
  $rec = @($ip.plugins.("$name@$marketName"))[0]
  if (-not $rec -or -not $rec.installPath) { return @{ State='跳过'; Msg='这个包还没装过，请先在专家中心装一次'; Record=$null } }
  if (-not (Test-Path -LiteralPath $rec.installPath)) { return @{ State='失败'; Msg="安装副本目录不存在：$($rec.installPath)"; Record=$null } }
  return @{ State='可用'; Msg=$rec.installPath; Record=$rec }
}

function Sync-InstalledCopy([string]$name, [string]$srcDir, [string]$marketName, [string]$ipFile) {
  $lookup = Get-InstalledCopyRecord $name $marketName $ipFile
  if ($lookup.State -ne '可用') { return @{ State=$lookup.State; Msg=$lookup.Msg; Files=0 } }
  $dest = $lookup.Record.installPath

  # 路径守卫：/MIR 是删除型操作，目标必须落在插件缓存根下、不能是链接、不能与源码/货架重合。
  # installPath 来自客户端台账（外部可写），不能只信 Test-Path。
  $cacheRoot = [System.IO.Path]::GetFullPath((Join-Path $env:USERPROFILE '.workbuddy\plugins\cache'))
  $destFull  = [System.IO.Path]::GetFullPath($dest)
  if (-not $destFull.StartsWith($cacheRoot, [StringComparison]::OrdinalIgnoreCase)) {
    return @{ State='失败'; Msg="installPath 不在插件缓存根下，拒绝镜像：$dest"; Files=0 }
  }
  if ((Get-Item -LiteralPath $dest -Force).LinkType) {
    return @{ State='失败'; Msg="installPath 是链接，拒绝镜像：$dest"; Files=0 }
  }
  if ($destFull -eq [System.IO.Path]::GetFullPath($srcDir) -or $destFull -eq [System.IO.Path]::GetFullPath($Root)) {
    return @{ State='失败'; Msg="installPath 与源码/货架重合，拒绝镜像：$dest"; Files=0 }
  }

  $mA = Get-Manifest $srcDir
  $mB = Get-Manifest $dest
  if ((Get-CopyDrift $mA $mB) -eq 0) {
    return @{ State='一致'; Msg="副本与发布目录一致，无需复制（$dest）"; Files=$mA.Count }
  }

  # 三次重试：客户端正在读文件时可能短暂占用
  $roboArgs = @($srcDir, $dest, '/MIR',
    '/XD', '.git', '.in_use',
    '/XF', '.deployed.json', '.created-by-session', '.pending-preview-session',
    '/NFL', '/NDL', '/NJH', '/NJS', '/NP')
  $rc = 0
  for ($i = 1; $i -le 3; $i++) {
    & robocopy.exe @roboArgs
    $rc = $LASTEXITCODE
    if ($rc -lt 8) { break }
    Start-Sleep -Seconds 1
  }
  if ($rc -ge 8) {
    return @{ State='失败'; Msg="robocopy 失败 exit=$rc，文件可能被客户端锁住（$dest）"; Files=0 }
  }

  # 自检：副本文件清单必须和发布目录一致
  $mA = Get-Manifest $srcDir
  $mB = Get-Manifest $dest
  $drift = Get-CopyDrift $mA $mB
  if ($drift -gt 0) { return @{ State='失败'; Msg="镜像后仍有 $drift 处差异（$dest）"; Files=0 } }
  return @{ State='成功'; Msg=$dest; Files=$mA.Count }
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
    if ($it.LinkType) { Block "$t $n：部署位置是 $($it.LinkType) 链接，官方校验不认，请改回实体目录"; $script:skippedNames += $n; continue }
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

# 版本号只作溯源（2026-11-07 定版）：不对齐、不冻结，不一致也不需要做任何动作。
# 真实版本看 plugin.json 与 .deployed.json；客户端只在主动 updatePlugins 时比版本，日常不重装。
foreach ($u in ($units | Where-Object { $_.Type -eq '专家包' })) {
  $v1 = Get-PkgVersion $u.Src
  $v2 = Get-MarketVersion $u.Name
  if ($v2 -and $v1 -ne $v2) {
    Write-Host "[INFO] $($u.Name)：plugin.json $v1 / marketplace.json $v2（版本号只作溯源，不需要对齐）" -ForegroundColor DarkGray
  }
}

# --- 已安装副本（cache）状态检查（不加 -Apply 时只读）---
# 会话按 installed_plugins.json 的 installPath 加载组件，台账由客户端维护，本脚本只读不写。
# 加 -Apply 时不在这里报差异，发布完成后由 Sync-InstalledCopy 直接修掉并自检。
$ipFile = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Target))) 'installed_plugins.json'
$marketName = Split-Path -Leaf (Split-Path -Parent $Target)
if (-not $Apply) {
  if (Test-Path -LiteralPath $ipFile) {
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
          $drift = Get-CopyDrift (Get-Manifest $u.Dst) (Get-Manifest $e.installPath)
          if ($drift -gt 0) {
            $script:copyDriftCount += $drift
            Write-Host "[WARN] $($u.Name)：已安装副本（$($e.version)，$($e.installPath)）与发布目录不一致（$drift 处）" -ForegroundColor Yellow
            Write-Host "       加 -Apply 发布时会自动同步，不需要去专家中心操作" -ForegroundColor Yellow
          } else {
            Write-Host "[OK] $($u.Name)：已安装副本与发布目录一致（$($e.version)）" -ForegroundColor Green
          }
        } catch { }
      }
    }
  } else {
    Write-Host "[INFO] 未找到 $ipFile，跳过已安装副本检查" -ForegroundColor DarkGray
  }
}

if ($script:blocked) { Write-Host '[BLOCK] 有阻塞项，未执行复制' -ForegroundColor Red; exit 2 }

if (-not $Apply) {
  if ($needApply.Count -eq 0 -and $script:copyDriftCount -eq 0) {
    Write-Host '[PASS] 全部一致，无需发布' -ForegroundColor Green; exit 0
  }
  if ($needApply.Count -eq 0 -and $script:copyDriftCount -gt 0) {
    Write-Host "[INFO] 货架已是最新，但已安装副本有 $($script:copyDriftCount) 处差异；加 -Apply 同步" -ForegroundColor Yellow
    exit 1
  }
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
        $script:skippedNames += $n
        continue
      }
      if ($nowHash -ne $dep.contentHash) { Write-Host "[WARN] $t $n：强制覆盖部署目录的手工改动" -ForegroundColor Yellow }
    }
  }

  & robocopy.exe $src $dst /MIR /XD .git /NFL /NDL /NJH /NJS /NP
  if ($LASTEXITCODE -ge 8) { Block "$t $n：robocopy 失败（exit=$LASTEXITCODE）"; $script:skippedNames += $n; continue }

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

# --- 发布即生效：把货架内容同步进当前安装副本 ---
# 放在发布循环之外，保证每次 -Apply 都会复验；上次同步失败、重跑也能补上。
# 源用发布目录（不是源码）：货架没发成功时，副本不会被换成更新内容。
# 货架状态汇总：每次 -Apply 都给一行 [OK]，与下面的副本 [OK] 配成两行验收
foreach ($u in ($units | Where-Object { $_.Type -eq '专家包' -and $script:skippedNames -notcontains $_.Name })) {
  Write-Host "[OK] 货架已就位：$($u.Name) $(Get-PkgVersion $u.Dst)（$($u.Dst)）" -ForegroundColor Green
}
if (Test-Path -LiteralPath $ipFile) {
  foreach ($u in ($units | Where-Object { $_.Type -eq '专家包' -and $script:skippedNames -notcontains $_.Name })) {
    $r = Sync-InstalledCopy $u.Name $u.Dst $marketName $ipFile
    switch ($r.State) {
      '成功' { Write-Host "[OK] 运行副本已同步到 $($r.Msg)（$($r.Files) 文件，哈希一致；新会话生效，当前会话不生效）" -ForegroundColor Green }
      '一致' { Write-Host "[OK] $($r.Msg)" -ForegroundColor Green }
      '跳过' { Write-Host "[INFO] $($u.Name)：$($r.Msg)" -ForegroundColor Yellow }
      '失败' { Write-Host "[BLOCK] $($u.Name)：$($r.Msg)" -ForegroundColor Red; $script:copyFailed = $true }
    }
  }
} else {
  Write-Host "[INFO] 未找到 $ipFile，跳过运行副本同步" -ForegroundColor DarkGray
}

if ($script:copyFailed) { Write-Host '[BLOCK] 运行副本同步失败，本次发布不算完成；修好后重跑 -Apply' -ForegroundColor Red; exit 3 }
if ($script:blocked) { exit 2 }
exit 0
