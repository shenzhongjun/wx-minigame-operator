param([switch]$Unlimited)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'src\PetReroll.cs'
$ico = Join-Path $root 'src\PetReroll.ico'
# -Unlimited：编译内部无限版，跳过免费次数/许可校验，产物另起名，不覆盖对外发布的 PetReroll.exe
$exeName = if ($Unlimited) { 'PetReroll-unlimited.exe' } else { 'PetReroll.exe' }
$out = Join-Path $root ("build\" + $exeName)
$defs = @()
if ($Unlimited) { $defs += '/define:UNLIMITED' }
$rt = Join-Path $root 'runtime'

$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "找不到 C# 编译器：$csc" }

# 源文件必须是 UTF-8 BOM，否则编译器按本地代码页解析，中文会乱
$bytes = [IO.File]::ReadAllBytes($src)
$hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
if (-not $hasBom) {
    $text = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText($src, $text, (New-Object Text.UTF8Encoding $true))
    "已补 UTF-8 BOM"
}

New-Item -ItemType Directory -Path (Split-Path -Parent $out) -Force | Out-Null

# ---- 运行时脚本不落明文 ----
# 把 petworker.ps1 里 dot-source 两个库的两行，替换成两个库的正文，拼成一个资源 petbundle.txt。
# exe 运行时不释放 .ps1，而是从自身资源读出后经 Invoke-Expression 执行，普通用户无法翻目录改脚本。
# 源码仍保持分文件，方便直接调试；拼接只发生在打包时。
$utf8 = New-Object Text.UTF8Encoding $false
$workerPath = Join-Path $rt 'petworker.ps1'
$commonPath = Join-Path $rt '_wxcommon.ps1'
$corePath = Join-Path $rt '_wxcore.ps1'
$workerLines = [IO.File]::ReadAllLines($workerPath, $utf8)
$commonLines = [IO.File]::ReadAllLines($commonPath, $utf8)
$coreLines = [IO.File]::ReadAllLines($corePath, $utf8)

$dotIdx = -1
for ($i = 0; $i -lt $workerLines.Count; $i++) {
    if ($workerLines[$i] -match "Join-Path\s+\`$PSScriptRoot\s+'_wxcommon\.ps1'") { $dotIdx = $i; break }
}
if ($dotIdx -lt 1) { throw "petworker.ps1 里找不到 _wxcommon.ps1 的 dot-source 行，无法拼接" }
if ($workerLines[$dotIdx + 1] -notmatch "_wxcore\.ps1") {
    throw "petworker.ps1 的 dot-source 顺序变化：_wxcore.ps1 应紧跟 _wxcommon.ps1"
}

$bundleLines = @()
$bundleLines += $workerLines[0..($dotIdx - 1)]
$bundleLines += $commonLines
$bundleLines += $coreLines
$bundleLines += $workerLines[($dotIdx + 2)..($workerLines.Count - 1)]
$bundle = $bundleLines -join "`r`n"
# 脚本块里 $PSScriptRoot 为空，统一改成 exe 经环境变量传进来的运行时目录
$bundle = $bundle.Replace('$PSScriptRoot', '$env:PET_REROLL_RUNTIME')
$bundle = $bundle.TrimStart([char]0xFEFF)

$bundlePath = Join-Path $env:TEMP ('petbundle-' + [guid]::NewGuid().ToString('N') + '.txt')
[IO.File]::WriteAllText($bundlePath, $bundle, $utf8)

try {
    # 资源：图片运行时释放到 runtime；脚本只留拼接后的 petbundle.txt，不落盘
    $res = New-Object System.Collections.Generic.List[string]
    $res.Add("/resource:$bundlePath,petbundle.txt")
    $res.Add("/resource:$rt\assets\qr_author.jpg,assets.qr_author.jpg")
    Get-ChildItem (Join-Path $rt 'assets') -Filter *.png | ForEach-Object {
        $res.Add("/resource:$($_.FullName),assets.$($_.Name)")
    }
    if (-not (Test-Path $ico)) { throw "找不到图标：$ico" }

    & $csc /nologo /target:winexe /optimize+ /win32icon:$ico /out:$out `
        /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll `
        @defs @res $src

    if ($LASTEXITCODE -ne 0) { throw "编译失败（csc 退出码 $LASTEXITCODE）" }
}
finally {
    Remove-Item -LiteralPath $bundlePath -Force -ErrorAction SilentlyContinue
}
$kb = [math]::Round((Get-Item $out).Length / 1KB, 1)
"OK $out ($kb KB)"

# 发布成品另存一份到 dist/（dist 已被 .gitignore 忽略，只留本地）
$rel = Join-Path $root ("dist\" + $exeName)
New-Item -ItemType Directory -Path (Split-Path -Parent $rel) -Force | Out-Null
Copy-Item -LiteralPath $out -Destination $rel -Force
"发布成品：$rel"
