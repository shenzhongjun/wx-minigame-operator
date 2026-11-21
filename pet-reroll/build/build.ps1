$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'src\PetReroll.cs'
$out = Join-Path $root 'build\PetReroll.exe'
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

# 脚本资源：运行时释放到 %LOCALAPPDATA%\PetReroll\runtime
$res = New-Object System.Collections.Generic.List[string]
$res.Add("/resource:$rt\petworker.ps1,petworker.ps1")
$res.Add("/resource:$rt\_wxcommon.ps1,_wxcommon.ps1")
$res.Add("/resource:$rt\_wxcore.ps1,_wxcore.ps1")
Get-ChildItem (Join-Path $rt 'assets') -Filter *.png | ForEach-Object {
    $res.Add("/resource:$($_.FullName),assets.$($_.Name)")
}

& $csc /nologo /target:winexe /optimize+ /out:$out `
    /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll `
    @res $src

if ($LASTEXITCODE -ne 0) { throw "编译失败（csc 退出码 $LASTEXITCODE）" }
$kb = [math]::Round((Get-Item $out).Length / 1KB, 1)
"OK $out ($kb KB)"
