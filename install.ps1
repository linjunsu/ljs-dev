#requires -Version 7.3
[CmdletBinding()]
param(
    [string]$Destination = $HOME,
    [ValidateSet('keep','on','off')][string]$ClaudeReminder = 'keep',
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

# 全局入口只做任务判断，完整开发规范按需加载。
$entries = '.claude/CLAUDE.md','.codex/AGENTS.md','.gemini/AGENTS.md','.dsh/AGENTS.md'
$skillRoots = '.claude/skills','.agents/skills','.gemini/config/skills'
$rules = [IO.File]::ReadAllText("$PSScriptRoot/工程约束/开发规范.md").Trim()
$prefs = [IO.File]::ReadAllText("$PSScriptRoot/个人偏好.md").Trim()
$block = "<!-- ljs-dev:begin -->`n$rules`n`n$prefs`n<!-- ljs-dev:end -->`n"
$files = [ordered]@{}
$files['.ljs-dev/任务提醒.cjs'] = [IO.File]::ReadAllText("$PSScriptRoot/工程约束/任务提醒.cjs")
foreach ($name in '协作公共.ps1','协作.ps1','讨论.ps1','旁听.ps1') { $files[".ljs-dev/$name"] = [IO.File]::ReadAllText("$PSScriptRoot/$name") }
$skillsRoot = Join-Path $PSScriptRoot 'skills'
foreach ($skill in Get-ChildItem -LiteralPath $skillsRoot -Directory | Sort-Object Name) {
    if (!(Test-Path -LiteralPath (Join-Path $skill.FullName 'SKILL.md'))) { continue }
    $skillFiles = Get-ChildItem -LiteralPath $skill.FullName -Recurse -File |
        Where-Object {
            $relSub = [IO.Path]::GetRelativePath($skill.FullName, $_.FullName).Replace('\', '/')
            $relSub -notmatch '(^|/)(?:\.team-review|node_modules)(/|$)'
        } | Sort-Object FullName
    foreach ($f in $skillFiles) {
        $relSub = [IO.Path]::GetRelativePath($skill.FullName, $f.FullName).Replace('\', '/')
        $content = [IO.File]::ReadAllText($f.FullName)
        foreach ($dir in $skillRoots) { $files["$dir/$($skill.Name)/$relSub"] = $content }
    }
}
foreach ($name in 'ljs-dev','ljs-verify','team-prototype-review') {
    $content = $files[".agents/skills/$name/SKILL.md"]
    if (!$content) { throw "开发技能缺失、为空或无法自动调用（$name），未写入任何文件。" }
    $parts = $content -split '(?m)^---\r?$', 3
    if ($parts.Count -ne 3 -or $parts[1] -cnotmatch "(?m)^name: $name\r?$" -or
        $parts[1] -notmatch '(?m)^description: \S' -or $parts[1] -match '(?m)^disable-model-invocation:[ \t]*true\b' -or !$parts[2].Trim()) {
        throw "开发技能缺失、为空或无法自动调用（$name），未写入任何文件。"
    }
}
foreach ($req in @(
    'LICENSE',
    'agents/openai.yaml',
    'assets/bridge.js',
    'assets/canvas.js',
    'assets/editor.js',
    'assets/shell.txt',
    'assets/style.css',
    'assets/vendor/html-to-image.js',
    'assets/vendor/html-to-image.LICENSE',
    'references/operations.md',
    'references/project.md',
    'scripts/demo.mjs',
    'scripts/frame.mjs',
    'scripts/project.mjs',
    'scripts/review-data.mjs',
    'scripts/review.mjs',
    'scripts/server.mjs',
    'scripts/store.mjs'
)) {
    if (!$files.Contains(".agents/skills/team-prototype-review/$req")) {
        throw "原型评审技能缺少必需文件（team-prototype-review/$req），未写入任何文件。"
    }
}
$files['.ljs-dev/开发规范.md'] = $files['.agents/skills/ljs-dev/SKILL.md']
foreach ($guide in Get-ChildItem -LiteralPath "$PSScriptRoot/手册" -File) {
    if ($guide.Extension -ne '.md' -and $guide.Name -ne '并行计算图解.html') { continue }
    $files[".ljs-dev/手册/$($guide.Name)"] = [IO.File]::ReadAllText($guide.FullName)
}

# 启用时先放好技能和备用文件，最后切换全局指引。
foreach ($entry in $entries) { $files[$entry] = $block }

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
    # 编辑器可能把整份说明换成 Windows 换行。内容没变就不算另行编辑，写回时沿用它的换行。
    if ($isProfile -and $managed -and !$old.Contains($managed) -and $old.Contains($managed.Replace("`n", "`r`n"))) { $managed = $managed.Replace("`n", "`r`n") }

    if ($isProfile) {
        if ($managed -and $exists) {
            $offset = $old.IndexOf($managed, [StringComparison]::Ordinal)
            if ($offset -lt 0 -or $offset -ne $old.LastIndexOf($managed, [StringComparison]::Ordinal)) {
                $conflicts += $rel
                continue
            }
            $wanted = $managed.Substring(0, $managed.IndexOf('<!-- ljs-dev:begin -->')) + $block
            if ($managed.Contains("`r`n")) { $wanted = $wanted -replace '(?<!\r)\n', "`r`n" }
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

# 只有明确开启过的用户才管理这一个提醒。安装记录不保存客户端的其他配置。
$settingsRel = '.claude/settings.json'
$priorHook = $previous[$settingsRel]
$enable = !$Remove -and ($ClaudeReminder -eq 'on' -or ($ClaudeReminder -eq 'keep' -and $priorHook))
if ($enable -or $priorHook) {
    $path = Join-Path $root $settingsRel
    $exists = Test-Path -LiteralPath $path
    $old = if ($exists) { $utf8.GetString([IO.File]::ReadAllBytes($path)) } else { '' }
    if ($exists) { $config = [Text.Json.Nodes.JsonNode]::Parse($old.TrimStart([char]0xfeff)) }
    else { $config = [Text.Json.Nodes.JsonObject]::new() }
    if ($config -isnot [Text.Json.Nodes.JsonObject]) { throw 'Claude 设置必须是 JSON 对象，未写入任何文件。' }
    $newFile = if ($priorHook) { $priorHook.createdFile } else { !$exists }
    $newHooks = if ($priorHook) { $priorHook.createdHooks } else { !$config.ContainsKey('hooks') }
    if (!$config.ContainsKey('hooks')) { $config['hooks'] = [Text.Json.Nodes.JsonObject]::new() }
    $hooks = $config['hooks']
    if ($hooks -isnot [Text.Json.Nodes.JsonObject]) { throw 'Claude 的 hooks 不是对象，未写入任何文件。' }
    $event = 'UserPromptSubmit'
    $newEvent = if ($priorHook) { $priorHook.createdEvent } else { !$hooks.ContainsKey($event) }
    if (!$hooks.ContainsKey($event)) { $hooks[$event] = [Text.Json.Nodes.JsonArray]::new() }
    $groups = $hooks[$event]
    if ($groups -isnot [Text.Json.Nodes.JsonArray]) { throw 'Claude 的消息钩子格式异常，未写入任何文件。' }

    $hookPath = Join-Path $root '.ljs-dev/任务提醒.cjs'
    $index = -1
    for ($i = 0; $i -lt $groups.Count; $i++) {
        $item = $groups[$i].ToJsonString()
        if ($priorHook -and $item -ceq $priorHook.item -and $index -eq -1) { $index = $i }
        elseif (($item | ConvertFrom-Json -AsHashtable).hooks.args -contains $hookPath) { $conflicts += $settingsRel }
    }
    if ($priorHook -and $index -lt 0 -and $exists) { $conflicts += $settingsRel }

    $changed = $false
    if ($enable) {
        $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $entry = [ordered]@{hooks=@([ordered]@{type='command';command=$node;args=@($hookPath);timeout=10})}
        $newGroup = [Text.Json.Nodes.JsonNode]::Parse(($entry | ConvertTo-Json -Depth 6 -Compress))
        $item = $newGroup.ToJsonString()
        if ($index -lt 0) { $groups.Add($newGroup); $changed = $true }
        elseif ($priorHook.item -cne $item) { $groups[$index] = $newGroup; $changed = $true }
        $next[$settingsRel] = @{item=$item;createdFile=$newFile;createdHooks=$newHooks;createdEvent=$newEvent}
    } elseif ($index -ge 0) {
        $groups.RemoveAt($index)
        if ($newEvent -and !$groups.Count) { [void]$hooks.Remove($event) }
        if ($newHooks -and !$hooks.Count) { [void]$config.Remove('hooks') }
        $changed = $true
    }
    if ($changed) {
        $jsonOptions = [Text.Json.JsonSerializerOptions]::new()
        $jsonOptions.WriteIndented = $true
        $jsonOptions.Encoder = [Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
        $new = if ($newFile -and !$config.Count) { '' } else { $config.ToJsonString($jsonOptions) + "`n" }
        $changes[$settingsRel] = @{ Original = $old; Exists = $exists; Text = $new }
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
    if ($Remove) {
        [IO.File]::Delete($stateFile)
        foreach ($rel in $changes.Keys) {
            if ($changes[$rel].Text.Length) { continue }
            $dir = [IO.Path]::GetDirectoryName((Join-Path $root $rel))
            while ($dir -and $dir.StartsWith($root, [StringComparison]::OrdinalIgnoreCase) -and $dir.Length -gt $root.Length) {
                if ((Test-Path -LiteralPath $dir) -and !(Get-ChildItem -LiteralPath $dir -Force | Select-Object -First 1)) {
                    [IO.Directory]::Delete($dir)
                    $dir = [IO.Path]::GetDirectoryName($dir)
                } else { break }
            }
        }
    }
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
