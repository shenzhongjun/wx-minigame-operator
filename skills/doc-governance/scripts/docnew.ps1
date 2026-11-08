# docnew.ps1 — 生成合规的包外文档骨架（doc-governor v1.0）
# 用途：新建文档时自动算日期、拼合规文件名、落对应目录、填头注骨架，避免手敲日期出错。
# 铁律参考：命名规范见 skills/doc-governance/SKILL.md §6（活文档不带日期，事件记录才带日期）。
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File docnew.ps1 -Type 留痕 -Topic "五角色刷本" -Source 操作员
#   powershell -NoProfile -ExecutionPolicy Bypass -File docnew.ps1 -Type 留痕 -Topic "五角色刷本" -Source 操作员 -Create
# 退出码：0=成功（预览或已创建）；1=参数非法；2=目标已存在。

param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('留痕', '交接', '代码审查', '方案', '接口契约')]
  [string]$Type,

  [Parameter(Mandatory = $true)]
  [string]$Topic,

  [string]$Source = '',
  [string]$Root = 'C:\Users\zhouyijie\WorkBuddy\游戏\wx-minigame-operator',
  [switch]$Create
)

$ErrorActionPreference = 'Stop'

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
$srcLabel = if ($Source) { $Source } else { '（填写：操作员 / 开发体 / 用户）' }

switch ($Type) {
  '留痕' {
    $dir = '开发文档\实机留痕'
    $name = "留痕-$Topic-$date.md"
    $body = @(
      "# 留痕 · $Topic（$date）",
      '',
      "> 触发：",
      "> 来源：$srcLabel",
      "> 配套待办：``开发文档/待办/待办清单.md``",
      '',
      '## 一、执行范围',
      '',
      '## 二、战绩 / 结果',
      '',
      '## 三、遇到的坑',
      '',
      '## 四、现场数据'
    )
  }
  '交接' {
    $dir = '开发文档\交接'
    $name = "工作交接文档-wx-minigame-operator-$Topic-$date.md"
    $body = @(
      "# 工作交接文档 · $Topic · $date",
      '',
      "> 会话：$srcLabel",
      "> 上一份：",
      "> 活跃待办唯一入口：``开发文档/待办/待办清单.md``（本文件不另起待办表）",
      '',
      '## 一、版本状态',
      '',
      '## 二、本次完成',
      '',
      '## 三、认知沉淀（给下一轮的人）',
      '',
      '## 四、游戏状态'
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
