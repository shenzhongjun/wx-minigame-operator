# docnew.ps1 — 生成合规的包外文档骨架（doc-governor v1.0）
# 用途：新建文档时自动算日期、拼合规文件名、落对应目录、填头注骨架，避免手敲日期出错。
# 铁律参考：命名规范见 skills/doc-governance/SKILL.md §6（活文档不带日期，事件记录才带日期）。
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File docnew.ps1 -Type 交接文档 -Topic "主题" -Source 开发体
#   powershell -NoProfile -ExecutionPolicy Bypass -File docnew.ps1 -Type 开发报告 -Topic "主题" -Source 开发体 -Create
# 退出码：0=成功（预览或已创建）；1=参数非法；2=目标已存在。

param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('交接文档', '开发报告', '代码审查', '方案', '接口契约')]
  [string]$Type,

  [Parameter(Mandatory = $true)]
  [string]$Topic,

  [string]$Source = '',
  # 留空则按脚本位置推导（scripts → doc-governance → skills → 项目根），换机器/换用户名都不用改
  [string]$Root = '',
  [switch]$Create
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) }

# --- 主题合法性 ---
if ($Topic -match '[\\/:*?"<>|]') {
  Write-Host ('[FAIL] 主题含非法字符（\ / : * ? " < > |）：' + $Topic) -ForegroundColor Red
  exit 1
}
if ($Topic.Trim().Length -eq 0) {
  Write-Host '[FAIL] 主题不能为空' -ForegroundColor Red
  exit 1
}

$date = Get-Date -Format 'yyyy-MM-dd'
$srcLabel = if ($Source) { $Source } else { '（填写：开发体 / 用户）' }

switch ($Type) {
  '交接文档' {
    $dir = '开发文档\交接与报告'
    $name = "交接文档-$Topic-$date.md"
    $body = @(
      "# 交接文档 · $Topic · $date",
      '',
      "> 会话：$srcLabel（活未干完，交下轮接手）",
      "> 上一份：",
      "> 活跃待办唯一入口：``开发文档/待办/待办清单.md``（本文件不另起待办表）",
      '',
      '## 一、当前状态',
      '',
      '## 二、已完成与关键事实',
      '',
      '## 三、下轮接手先做清单'
    )
  }
  '开发报告' {
    $dir = '开发文档\交接与报告'
    $name = "开发报告-$Topic-$date.md"
    $body = @(
      "# 开发报告 · $Topic · $date",
      '',
      "> 会话：$srcLabel（活已干完）",
      "> 相关版本/提交：",
      '',
      '## 一、完成结论与范围',
      '',
      '## 二、改动与验证结果',
      '',
      '## 三、遗留风险与指针'
    )
  }
  '代码审查' {
    $dir = '开发文档\代码审查'
    $name = "代码审查-$Topic-$date.md"
    $body = @(
      "# 代码审查 · $Topic · $date",
      '',
      "> 审查对象：",
      "> 审查范围：",
      "> 审查人：$srcLabel",
      "> 结论：",
      '',
      '## 一、发现的问题',
      '',
      '## 二、证据',
      '',
      '## 三、整改结论'
    )
  }
  '方案' {
    $dir = '开发文档\方案设计'
    $name = "方案-$Topic-未落地-$date.md"
    $body = @(
      "# 方案 · $Topic · $date",
      '',
      "> 背景：",
      "> 目标：",
      "> 提出：$srcLabel",
      '',
      '## 一、现状与问题',
      '',
      '## 二、候选方案与取舍',
      '',
      '## 三、采纳结论与实施步骤'
    )
  }
  '接口契约' {
    $dir = '开发文档\接口规范'
    $name = "接口契约-$Topic-$date.md"
    $body = @(
      "# 接口契约 · $Topic · $date",
      '',
      "> 模块：",
      "> 调用方：",
      "> 定义人：$srcLabel",
      '',
      '## 一、输入',
      '',
      '## 二、输出 / 退出码',
      '',
      '## 三、失败语义'
    )
  }
}

$targetDir = Join-Path $Root $dir
$target = Join-Path $targetDir $name
$rel = ($dir + '\' + $name).Replace('\', '/')

Write-Host "=== docnew ==="
Write-Host "类型：$Type"
Write-Host "目标：$rel"
Write-Host ''

if (-not (Test-Path $targetDir)) {
  Write-Host "[FAIL] 目录不存在：$targetDir" -ForegroundColor Red
  exit 1
}
if (Test-Path $target) {
  Write-Host "[FAIL] 文件已存在，不覆盖：$rel" -ForegroundColor Red
  Write-Host '       如需新建请换主题；如需修改请直接编辑原文件。' -ForegroundColor Yellow
  exit 2
}

if (-not $Create) {
  Write-Host '--- 头注预览（未落盘；确认后加 -Create）---'
  $body | ForEach-Object { Write-Host $_ }
  exit 0
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($target, ($body -join "`r`n") + "`r`n", $utf8)
Write-Host "[OK] 已创建：$rel" -ForegroundColor Green
Write-Host '    下一步：填内容 → 跑 doccheck.ps1 复验。'
exit 0
