#requires -Version 7.3
[CmdletBinding()]
param(
    [string]$Destination = $HOME,
    [switch]$Check,
    [switch]$Remove
)

$ErrorActionPreference = 'Stop'
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
$stateFile = Join-Path $root '.ljs-dev/公开安装记录.json'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$previous = if (Test-Path -LiteralPath $stateFile) {
    Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable
} else { @{} }

# 全局正文随每个会话进入上下文。技能仅注册到各工具的用户目录。
$entries = '.claude/CLAUDE.md','.codex/AGENTS.md','.gemini/AGENTS.md','.dsh/AGENTS.md'
$skillRoots = '.claude/skills','.agents/skills','.gemini/config/skills'
$rules = [IO.File]::ReadAllText("$PSScriptRoot/工程约束/开发规范.md").Trim()
$prefs = [IO.File]::ReadAllText("$PSScriptRoot/个人偏好.md").Trim()
$block = "<!-- ljs-dev:begin -->`n$rules`n`n$prefs`n<!-- ljs-dev:end -->`n"
$files = [ordered]@{}
foreach ($entry in $entries) { $files[$entry] = $block }
$files['.ljs-dev/协作.ps1'] = [IO.File]::ReadAllText("$PSScriptRoot/协作.ps1")
foreach ($skill in Get-ChildItem -LiteralPath "$PSScriptRoot/skills" -Directory -Filter 'ljs-*') {
    $content = [IO.File]::ReadAllText("$($skill.FullName)/SKILL.md")
    foreach ($dir in $skillRoots) { $files["$dir/$($skill.Name)/SKILL.md"] = $content }
}
$pageChecks = 'ljs-design/scripts/page-checks.mjs'
$checkSource = [IO.File]::ReadAllText("$PSScriptRoot/skills/$pageChecks")
foreach ($dir in $skillRoots) { $files["$dir/$pageChecks"] = $checkSource }
foreach ($guide in Get-ChildItem -LiteralPath "$PSScriptRoot/手册" -File) {
    if ($guide.Extension -ne '.md' -and $guide.Name -ne '并行计算图解.html') { continue }
    $files[".ljs-dev/手册/$($guide.Name)"] = [IO.File]::ReadAllText($guide.FullName)
}

# 状态文件只保存本包上次提供的内容，用户自行编辑的部分不在替换范围内。
$next = [ordered]@{}
$changes = [ordered]@{}
$conflicts = @()
foreach ($rel in $files.Keys) {
    $path = Join-Path $root $rel
    $managed = $previous[$rel]
    if ($Remove -and !$managed) { continue }
    $wanted = $files[$rel]
    $exists = Test-Path -LiteralPath $path
    $old = if ($exists) { $utf8.GetString([IO.File]::ReadAllBytes($path)) } else { '' }
    $isProfile = $entries -contains $rel

    if ($isProfile) {
        if ($managed -and $exists) {
            $offset = $old.IndexOf($managed, [StringComparison]::Ordinal)
            if ($offset -lt 0 -or $offset -ne $old.LastIndexOf($managed, [StringComparison]::Ordinal)) {
                $conflicts += $rel
                continue
            }
            $wanted = $managed.Substring(0, $managed.IndexOf('<!-- ljs-dev:begin -->')) + $block
            $new = $old.Replace($managed, $(if ($Remove) { '' } else { $wanted }))
        } else {
            if ($old.Contains('<!-- ljs-dev:begin -->') -or $old.Contains('# ljs-dev 开发规范')) {
                $conflicts += $rel
                continue
            }
            if ($old) { $wanted = $(if ($old.EndsWith("`n")) { "`n" } else { "`n`n" }) + $block }
            $new = if ($Remove) { '' } else { $old + $wanted }
        }
    } else {
        if ($exists -and (!$managed -or $old -cne $managed)) {
            $conflicts += $rel
            continue
        }
        $new = if ($Remove) { '' } else { $wanted }
    }

    if (!$Remove) { $next[$rel] = $wanted }
    if ($old -cne $new) {
        $changes[$rel] = @{ Original = $old; Exists = $exists; Text = $new }
    }
}

if ($conflicts.Count) { throw "以下文件有独立改动，整批未写入。请先核对 $($conflicts -join '、')" }
$mode = if ($Remove) { '撤回' } else { '接入' }
Write-Host "$mode · $root · $($changes.Count) 项变动"
if ($Check) {
    $changes.Keys
    return
}
if (!$changes.Count -and (!$Remove -or !$previous.Count)) { return }

function Write-LjsFile([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllBytes($Path, $utf8.GetBytes($Text))
}

$backup = Join-Path $root ('.ljs-dev/备份/' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
foreach ($rel in $changes.Keys) {
    if ($changes[$rel].Exists) { Write-LjsFile (Join-Path $backup $rel) $changes[$rel].Original }
}
if (Test-Path -LiteralPath $stateFile) {
    Write-LjsFile (Join-Path $backup '公开安装记录.json') ([IO.File]::ReadAllText($stateFile))
}

$written = @()
try {
    foreach ($rel in $changes.Keys) {
        $path = Join-Path $root $rel
        $written += $rel
        if ($changes[$rel].Text.Length) { Write-LjsFile $path $changes[$rel].Text }
        else { [IO.File]::Delete($path) }
    }
    if ($Remove) { [IO.File]::Delete($stateFile) }
    else { Write-LjsFile $stateFile ($next | ConvertTo-Json -Depth 3) }
} catch {
    foreach ($rel in $written) {
        $path = Join-Path $root $rel
        if ($changes[$rel].Exists) { Write-LjsFile $path $changes[$rel].Original }
        elseif ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
    }
    if (Test-Path -LiteralPath "$backup/公开安装记录.json") {
        [IO.File]::Copy("$backup/公开安装记录.json", $stateFile, $true)
    } elseif ([IO.File]::Exists($stateFile)) { [IO.File]::Delete($stateFile) }
    throw
}
if (Test-Path -LiteralPath $backup) { Write-Host "原文件保留在 $backup" }
