#requires -Version 7.3
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ZipPath,
    [string]$PagePath
)

$ErrorActionPreference = 'Stop'
$zip = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ZipPath)
if ([IO.Path]::GetExtension($zip) -ne '.zip') { throw '输出路径须以 .zip 结尾' }

# 只收录本包的源文件。项目配置、备份和临时文件留在原处。
$reviewFiles = @(
    Get-ChildItem -LiteralPath "$PSScriptRoot/skills/team-prototype-review" -Recurse -File |
        ForEach-Object { [IO.Path]::GetRelativePath($PSScriptRoot, $_.FullName).Replace('\', '/') } |
        Where-Object { $_ -notmatch '(^|/)(?:\.team-review|node_modules)(/|$)' } |
        Sort-Object
)
$names = @(
    '.gitattributes', '.gitignore', 'README.md', 'install.ps1', '打包.ps1',
    '个人偏好.md', '接入与来源.md', '协作公共.ps1', '协作.ps1', '讨论.ps1', '旁听.ps1', '测试/验收.ps1', '测试/协作.ps1', '测试/讨论.ps1', '测试/旁听.ps1', '测试/界面验收.mjs', '测试/开发入口.ps1', '工程约束/任务提醒.cjs',
    'skills/ljs-design/scripts/page-checks.mjs', 'skills/ljs-verify/scripts/check-transitions.mjs', '测试/状态遍历.mjs',
    '工程约束/开发规范.md', '工程约束/commit-msg', '工程约束/pre-push', '工程约束/示例/eslint.config.mjs',
    '手册/Git操作.md', '手册/工具与页面.md', '手册/HTML页面视觉规范.md', '手册/并行计算图解.html'
    foreach ($skill in 'clarify','collab','design','dev','migrate','perf','retro','review','verify') { "skills/ljs-$skill/SKILL.md" }
    $reviewFiles
)
$files = [ordered]@{}
foreach ($name in $names) { $files[$name] = [IO.File]::ReadAllText("$PSScriptRoot/$name") }

if ($PagePath) {
    $page = (Resolve-Path -LiteralPath $PagePath).Path
    $html = [IO.File]::ReadAllText($page)
    $marker = 'const files='
    $start = $html.IndexOf($marker, [StringComparison]::Ordinal)
    $end = if ($start -ge 0) { $html.IndexOf("`n", $start) } else { -1 }
    if ($end -lt 0 -or !$html.Substring($start,$end-$start).TrimEnd().EndsWith(';')) {
        throw '指定的说明页缺少单行 const files=…; 数据区'
    }
    $json = $files | ConvertTo-Json -Compress -EscapeHandling EscapeHtml
    $html = $html.Substring(0, $start) + $marker + $json + ';' + $html.Substring($end)
}

$tmp = Join-Path ([IO.Path]::GetDirectoryName($zip)) ([IO.Path]::GetRandomFileName())
try {
    $archive = [IO.Compression.ZipFile]::Open($tmp, 'Create')
    try {
        foreach ($name in $names) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$PSScriptRoot/$name", "ljs-dev/$name")
        }
    } finally { $archive.Dispose() }
    [IO.File]::Move($tmp, $zip, $true)
} finally { [IO.File]::Delete($tmp) }
if ($PagePath) { [IO.File]::WriteAllText($page, $html) }
Write-Host "已打包 $($files.Count) 个文件到 $zip"
