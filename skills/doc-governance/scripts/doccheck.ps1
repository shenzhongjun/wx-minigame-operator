# doccheck.ps1 — 包外文档全仓体检（doc-governor v1.0）
# 用途：只读体检，报命名/日期/目录/断链/头注违规，并给建议新名。不自动改名。另报空壳章节/双源句子两条省钱五条提示（只报警，不影响退出码）。
# 铁律参考：目录结构见包外仓 README §1、归属见 §0；命名规范见 skills/doc-governance/SKILL.md §6。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File doccheck.ps1 [-Root <项目根>]
# 退出码：0=零违规；1=有违规。

# -Root 留空则按脚本位置推导（scripts → doc-governance → skills → 项目根），换机器/换用户名都不用改
param(
  [string]$Root = '',
  [string]$NoteFrom = '2026-11-03'
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) }

if (-not (Test-Path $Root)) {
  Write-Host "[FAIL] 项目根不存在：$Root" -ForegroundColor Red
  exit 1
}

$script:issues = New-Object System.Collections.ArrayList
function Add-Issue([string]$file, [string]$problem, [string]$suggest) {
  [void]$script:issues.Add([pscustomobject]@{ 文件 = $file; 问题 = $problem; 建议 = $suggest })
}

function Fix-DateFormat([string]$n) {
  return [regex]::Replace($n, '(\d{4})(\d{2})(\d{2})', '$1-$2-$3')
}

$docRoot = Join-Path $Root '开发文档'

# --- 1. 根目录不许散落 md ---
foreach ($f in (Get-ChildItem -LiteralPath $Root -File -Filter *.md)) {
  if ($f.Name -ne 'README.md') {
    Add-Issue $f.Name '根目录只允许 README.md' '归位到 开发文档/ 对应子目录'
  }
}

# --- 2. 事件记录目录：前缀 + YYYY-MM-DD；新方案另带未落地/已落地状态 ---
# 方案状态命名规则（SKILL.md §6）生效前的 11 份存量方案只读豁免；新增旧式命名不在豁免内。
$legacySchemeNames = @(
  '优化方案-模块化拼接与wxlogin退役-2026-10-31.md',
  '方案-wxgrind模块化-2026-11-01.md',
  '方案-审核员专家包借鉴对照-2026-11-03.md',
  '方案-专家团队搭建-2026-11-03.md',
  '优化方案-商城领奖链路与假刷完加固-2026-11-06.md',
  '方案-操作员使用侧与开发侧分离整改-2026-11-06.md',
  '方案-发布即生效-安装副本自动同步-2026-11-07.md',
  '方案-专家包技能注册漂移排查与修复-2026-11-07.md',
  '方案-发布即生效修订-不做版本对齐-2026-11-07.md',
  '方案-开发岗形态-技能而非专家-2026-11-07.md',
  '方案-文档单一归属整改-BOM校验与开发侧内容迁移-2026-11-07.md'
)
# 交接与报告目录混放「交接文档-」「开发报告-」；2026-12-30 前命名的存量「工作交接文档-」不改名豁免
$legacyHandoffBefore = '2026-12-30'
function Test-LegacyHandoff([string]$Name) {
  if (-not $Name.StartsWith('工作交接文档-')) { return $false }
  $m = [regex]::Match($Name, '(\d{4}-\d{2}-\d{2})\.md$')
  return ($m.Success -and $m.Groups[1].Value -lt $legacyHandoffBefore)
}
$eventRules = @(
  [pscustomobject]@{ Dir = '开发文档\实机留痕'; Prefix = '留痕-'; Pattern = '^留痕-.+-\d{4}-\d{2}-\d{2}\.md$' },
  [pscustomobject]@{ Dir = '开发文档\交接与报告'; Prefix = '交接文档-'; Pattern = '^(交接文档|开发报告)-.+-\d{4}-\d{2}-\d{2}\.md$' },
  [pscustomobject]@{ Dir = '开发文档\代码审查'; Prefix = '代码审查-'; Pattern = '^代码审查-.+-\d{4}-\d{2}-\d{2}\.md$' },
  [pscustomobject]@{ Dir = '开发文档\方案设计'; Prefix = '方案-'; Pattern = '^方案-.+-(未落地|已落地)-\d{4}-\d{2}-\d{2}\.md$' },
  [pscustomobject]@{ Dir = '开发文档\接口规范'; Prefix = '接口契约-'; Pattern = '^接口契约-.+-\d{4}-\d{2}-\d{2}\.md$' }
)

foreach ($rule in $eventRules) {
  $d = Join-Path $Root $rule.Dir
  if (-not (Test-Path $d)) { continue }
  $isScheme = $rule.Dir -eq '开发文档\方案设计'
  foreach ($f in (Get-ChildItem -LiteralPath $d -File -Filter *.md)) {
    if ($isScheme -and $legacySchemeNames -contains $f.Name) { continue }
    if (Test-LegacyHandoff $f.Name) { continue }
    if ($f.Name -match $rule.Pattern) { continue }
    $fixed = Fix-DateFormat $f.Name
    $keepsMixed = ($rule.Dir -eq '开发文档\交接与报告' -and ($fixed.StartsWith('交接文档-') -or $fixed.StartsWith('开发报告-')))
    if ($isScheme) {
      $fixed = $fixed -replace '^优化方案-', '方案-'
      if ($fixed -notlike '方案-*') { $fixed = '方案-' + $fixed }
      $fixed = [regex]::Replace($fixed, '-(未落地|已落地)(?=-\d{4}-\d{2}-\d{2}\.md$)', '')
      $fixed = [regex]::Replace($fixed, '-\d{4}-\d{2}-\d{2}\.md$', '-未落地$&')
    } elseif (-not $keepsMixed -and $fixed -notlike ($rule.Prefix + '*')) {
      $fixed = $rule.Prefix + $fixed
    }
    $rel = ($rule.Dir + '\' + $f.Name).Replace('\', '/')
    $problem = if ($isScheme) { '方案命名不符（须带未落地/已落地状态）' } else { '事件记录命名不符（前缀/日期格式）' }
    Add-Issue $rel $problem ("改名 → " + $fixed)
  }
}

# --- 3. 活文档目录：不带日期、固定名 ---
$liveRules = @(
  [pscustomobject]@{ Dir = '开发文档\待办'; Allow = @('待办清单.md') },
  [pscustomobject]@{ Dir = '开发文档\历史'; Allow = @('版本详录.md', '开发历史-wx-minigame-operator.md') },
  [pscustomobject]@{ Dir = '开发文档'; Allow = @('开发文档-wx-minigame-operator.md') }
)

foreach ($rule in $liveRules) {
  $d = Join-Path $Root $rule.Dir
  if (-not (Test-Path $d)) { continue }
  foreach ($f in (Get-ChildItem -LiteralPath $d -File -Filter *.md)) {
    $ok = $false
    foreach ($a in $rule.Allow) { if ($f.Name -eq $a) { $ok = $true } }
    if ($rule.Dir -eq '开发文档' -and $f.Name -like '对照表-*') { $ok = $true }
    if ($ok) { continue }
    $rel = ($rule.Dir + '\' + $f.Name).Replace('\', '/')
    Add-Issue $rel '活文档不许带日期或自造名' ('应为：' + ($rule.Allow -join ' / ') + '（就地更新，不建副本）')
  }
}

# --- 4. 相对路径断链（正斜杠、反斜杠两种写法都认）---
# 跳过 packages\：那是专家包源码（包内文档），归包外主档 §5 管，不归本脚本管。
$scanDirs = @($Root, $docRoot, (Join-Path $Root '开发与冒烟测试'))
$linkPat = '(开发文档|归档|开发与冒烟测试|测试图片集)[/\\][^\s`|()（）\[\]《》:：<>*]*\.(md|ps1|csv|png|jpg)'
$checked = @{}
foreach ($sd in $scanDirs) {
  if (-not (Test-Path $sd)) { continue }
  foreach ($f in (Get-ChildItem -LiteralPath $sd -Recurse -File -Filter *.md)) {
    if ($f.FullName -match '\\backup\\|\\\.git\\|\\归档\\|\\packages\\|\\\.trae\\') { continue }
    if ($checked.ContainsKey($f.FullName)) { continue }
    $checked[$f.FullName] = 1
    $t = [System.IO.File]::ReadAllText($f.FullName)
    foreach ($m in [regex]::Matches($t, $linkPat)) {
      $p = $m.Value
      if ($p -match '\.\.\.' -or $p -match '<' -or $p -match '>') { continue }
      if ($p -match '(^|[/\\])冒烟测试[/\\]') { continue }  # 存量豁免：2027-01-02 冒烟测试更名开发与冒烟测试，历史事件记录不改
      $full = Join-Path $Root ($p -replace '/', '\')
      if (-not (Test-Path $full)) {
        Add-Issue ($f.FullName.Replace($Root + '\', '')) ("断链：" + $p) '改路径或补文件'
      }
    }
  }
}

# --- 5. 事件记录必须有头注（首 12 行内有 > 引用行）---
# 头注规范自 -NoteFrom 起生效，之前的存量文档不追溯（存量不改名、不改正文铁律）。
foreach ($rule in $eventRules) {
  $d = Join-Path $Root $rule.Dir
  if (-not (Test-Path $d)) { continue }
  foreach ($f in (Get-ChildItem -LiteralPath $d -File -Filter *.md)) {
    if (Test-LegacyHandoff $f.Name) { continue }
    $dm = [regex]::Match($f.Name, '(\d{4}-\d{2}-\d{2})\.md$')
    if (-not $dm.Success) { continue }
    if ($dm.Groups[1].Value -lt $NoteFrom) { continue }
    $lines = Get-Content -LiteralPath $f.FullName -Encoding UTF8 -TotalCount 12
    $hasNote = $false
    foreach ($l in $lines) { if ($l.TrimStart().StartsWith('>')) { $hasNote = $true } }
    if (-not $hasNote) {
      $rel = ($rule.Dir + '\' + $f.Name).Replace('\', '/')
      Add-Issue $rel '缺头注（来源/触发）' '首 12 行内补 > 引用块，见 docnew.ps1 模板'
    }
  }
}

# --- 6. 运行截图超 15 天保留期（被引用的标定/回归素材跳过，与 wxshotclean -Days 默认同口径；2026-11-06 加，2026-12-26 由 5 天改 15 天）---
$runDir = Join-Path $Root '测试图片集\运行截图'
if (Test-Path $runDir) {
  $limit = (Get-Date).AddDays(-15)
  $oldShots = @(Get-ChildItem -LiteralPath $runDir -File | Where-Object { $_.LastWriteTime -lt $limit })
  if ($oldShots.Count -gt 0) {
    $refText = ''
    foreach ($rf in (Get-ChildItem -LiteralPath $Root -Recurse -File -Include *.md, *.ps1)) {
      if ($rf.FullName -match '\\backup\\|\\归档\\|\\.git\\|\\.trae\\') { continue }
      $refText += [System.IO.File]::ReadAllText($rf.FullName)
    }
    foreach ($f in $oldShots) {
      if ($refText.Contains($f.Name)) { continue }
      Add-Issue ('测试图片集/运行截图/' + $f.Name) ('超 15 天保留期（' + $f.LastWriteTime.ToString('yyyy-MM-dd') + '）') '跑 wxshotclean.ps1 -Apply 清理'
    }
  }
}

# --- 7. 测试图片集一律中文命名（测试图片集/回归清单.md 八、规范）---
$imgRoot = Join-Path $Root '测试图片集'
if (Test-Path $imgRoot) {
  foreach ($f in (Get-ChildItem -LiteralPath $imgRoot -Recurse -File -Include *.png, *.jpg, *.jpeg)) {
    if ($f.Name -notmatch '[\u4e00-\u9fff]') {
      Add-Issue ($f.FullName.Replace($Root + '\', '')) '文件名无中文（硬规则：一律中文命名）' '改名 → 场景-内容-日期.png，改前先跑 docrefs.ps1 扫引用'
    }
  }
}

# --- 8. 空壳章节检测（省钱五条自检：标题下 3 行内只有指针）---
# 只查包外活文档。冻结事件记录（交接/留痕/代码审查/方案）和 skills 里的薄壳 SKILL.md 豁免——薄壳靠指针是设计。
$liveScan = @()
$liveScan += Get-ChildItem -LiteralPath $Root -File -Filter README.md
foreach ($ld in @('开发文档', '开发文档\待办', '开发文档\历史', '开发文档\接口规范')) {
  $p = Join-Path $Root $ld
  if (Test-Path $p) { $liveScan += Get-ChildItem -LiteralPath $p -File -Filter *.md }
}
$script:softWarns = New-Object System.Collections.ArrayList
function Add-Warn([string]$file, [string]$problem, [string]$suggest) {
  [void]$script:softWarns.Add([pscustomobject]@{ 文件 = $file; 问题 = $problem; 建议 = $suggest })
}
foreach ($f in $liveScan) {
  $lines = [System.IO.File]::ReadAllLines($f.FullName)
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -notmatch '^#{1,6}\s') { continue }
    $body = @()
    for ($j = $i + 1; $j -lt $lines.Count -and $j -le $i + 4; $j++) {
      if ($lines[$j] -match '^#{1,6}\s') { break }
      $t = $lines[$j].Trim()
      if ($t -ne '') { $body += $t.TrimStart('>').Trim() }
    }
    if ($body.Count -eq 0) { continue }
    $joined = $body -join ' '
    if ($joined.Length -lt 80 -and $joined -match '^(见|详见|参见|已迁|迁移至|移至|转到)') {
      Add-Warn ($f.FullName.Replace($Root + '\', '')) ("空壳章节：" + $lines[$i].Trim()) '连标题一起删，或把内容写全'
    }
  }
}

# --- 9. 双源检测（同一句话两处写：≥20 字的正文行出现在 ≥2 份活文档）---
$lineHome = @{}
foreach ($f in $liveScan) {
  foreach ($l in [System.IO.File]::ReadAllLines($f.FullName)) {
    $t = $l.Trim()
    if ($t.Length -lt 20) { continue }
    if ($t -match '^#{1,6}\s' -or $t -match '^[\|>\-\s]' -or $t -match '^```') { continue }
    $rel = $f.FullName.Replace($Root + '\', '')
    if (-not $lineHome.ContainsKey($t)) { $lineHome[$t] = @() }
    if ($lineHome[$t] -notcontains $rel) { $lineHome[$t] += $rel }
  }
}
foreach ($k in $lineHome.Keys) {
  if ($lineHome[$k].Count -ge 2) {
    Add-Warn ($lineHome[$k] -join ' 与 ') ("同一句话两处写：" + $k.Substring(0, [Math]::Min(30, $k.Length)) + '…') '只留一处写全，另一处删'
  }
}

# --- 10. 冒烟脚本头注三字段（规则唯一真相：wx-dev/references/coding-rules.md「冒烟脚本头注」）---
$smokeDir = Join-Path $Root '开发与冒烟测试\脚本'
if (Test-Path $smokeDir) {
  foreach ($f in (Get-ChildItem -LiteralPath $smokeDir -File -Filter *.ps1)) {
    $head = @([System.IO.File]::ReadAllLines($f.FullName) | Select-Object -First 40)
    $hasUse = $false; $hasState = $false; $hasReuse = $false
    foreach ($l in $head) {
      if ($l -match '^#\s*用途[：:]\s*\S') { $hasUse = $true }
      if ($l -match '^#\s*状态[：:]\s*(进行中|已落地)') { $hasState = $true }
      if ($l -match '^#\s*复用[：:]\s*(一次性验证|反复使用)') { $hasReuse = $true }
    }
    $rel = '开发与冒烟测试\脚本\' + $f.Name
    if (-not $hasUse) { Add-Issue $rel '冒烟脚本缺头注字段：用途' '顶部补：# 用途：<干什么>' }
    if (-not $hasState) { Add-Issue $rel '冒烟脚本缺头注字段，或状态值非法（须为 进行中/已落地）' '补/改：# 状态：进行中|已落地（词后可加括号说明）' }
    if (-not $hasReuse) { Add-Issue $rel '冒烟脚本缺头注字段，或复用值非法（须为 一次性验证/反复使用）' '补/改：# 复用：一次性验证|反复使用' }
  }
}

# --- 输出 ---
Write-Host '=== doccheck 包外文档体检 ==='
Write-Host "项目根：$Root"
Write-Host "扫描 md：$($checked.Count) 份（不含 归档/.trae）"
Write-Host ''

if ($script:softWarns.Count -gt 0) {
  Write-Host "--- 省钱五条提示（$($script:softWarns.Count) 条，人工裁决，不计入违规）---" -ForegroundColor Yellow
  $script:softWarns | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
}

if ($script:issues.Count -eq 0) {
  Write-Host '[PASS] 0 违规' -ForegroundColor Green
  exit 0
}

$script:issues | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
Write-Host "[FAIL] $($script:issues.Count) 条违规" -ForegroundColor Red
exit 1
