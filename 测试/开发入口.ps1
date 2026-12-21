#requires -Version 7.3
param([Parameter(Mandatory)][string]$Lab, [Parameter(Mandatory)][string]$Bundle)

$ErrorActionPreference = 'Stop'
$install = Join-Path $Bundle 'install.ps1'
$target = Join-Path $Lab '入口与提醒'
$profiles = '.claude/CLAUDE.md','.codex/AGENTS.md','.gemini/AGENTS.md','.dsh/AGENTS.md'
$dev = [IO.File]::ReadAllText("$Bundle/skills/ljs-dev/SKILL.md")
$backup = "$target/.ljs-dev/开发规范.md"
$settings = "$target/.claude/settings.json"
$helper = "$target/.ljs-dev/任务提醒.cjs"

& $install -Destination $target
if (Test-Path -LiteralPath $settings) { throw '常规安装不应启用新钩子' }
$badHome = Join-Path $Lab '不可加载'
foreach ($name in 'ljs-dev','ljs-verify','team-prototype-review') {
    $main = "$Bundle/skills/$name/SKILL.md"
    $original = [IO.File]::ReadAllText($main)
    $invalid = $original.Replace("name: $name", "name: $name`ndisable-model-invocation: true")
    try {
        [IO.File]::WriteAllText($main, $invalid)
        try {
            & $install -Destination $badHome
            throw "不应安装被禁用的 $name"
        } catch {
            if ($_.Exception.Message -notlike '开发技能缺失*') { throw }
        }
        if (Test-Path -LiteralPath $badHome) { throw '预检失败后不应写入用户目录' }
    } finally { [IO.File]::WriteAllText($main, $original) }
}
Write-Host '通过  开发或验证技能禁止自动调用时，在写入前停止'

foreach ($path in $profiles) {
    $entry = [IO.File]::ReadAllText("$target/$path")
    if (!$entry.Contains('`ljs-dev`') -or !$entry.Contains('~/.ljs-dev/开发规范.md') -or $entry.Contains($dev.Trim())) {
        throw "入口缺少开发指引或重复写入了整个开发技能 $path"
    }
}
if ([IO.File]::ReadAllText($backup) -cne $dev) { throw '本机备用文件和技能不一致' }
Write-Host '通过  四个入口只写触发指引，备用规范与开发技能同源'

$missing = '.claude/skills/ljs-dev/SKILL.md'
[IO.File]::Delete("$target/$missing")
if ([IO.File]::ReadAllText($backup) -cne $dev -or @(& $install -Destination $target -Check) -notcontains $missing) {
    throw '技能缺失时无法读备用文件或未报告修复计划'
}
& $install -Destination $target
if ([IO.File]::ReadAllText("$target/$missing") -cne $dev) { throw '重装未修复开发技能' }
[IO.File]::Delete($backup)
& $install -Destination $target
if ([IO.File]::ReadAllText($backup) -cne $dev) { throw '重装未修复备用规范' }
Write-Host '通过  主入口缺失时仍可读备用规范，重装能分别修复两条路径'

$before = '{"env":{"TEST_LABEL":"保留"},"hooks":{"UserPromptSubmit":[{"hooks":[{"type":"command","command":"existing"}]}],"Stop":[]},"permissions":{"deny":["Read(.env)"]}}'
[IO.File]::WriteAllText($settings, $before)
$plan = @(& $install -Destination $target -ClaudeReminder on -Check)
if ($plan -notcontains '.claude/settings.json' -or [IO.File]::ReadAllText($settings) -cne $before) { throw '提醒预览不符合预期' }
& $install -Destination $target -ClaudeReminder on
if (& $install -Destination $target -Check) { throw '重复安装产生多余变动' }
$cfg = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
$groups = $cfg.hooks.UserPromptSubmit
if ($groups.Count -ne 2 -or $groups[0].hooks[0].command -ne 'existing') { throw '原提醒被覆盖或新增提醒重复' }
$hook = $groups[1].hooks[0]
if ($hook.args.Count -ne 1 -or [IO.Path]::GetFullPath($hook.args[0]) -ne [IO.Path]::GetFullPath($helper)) { throw '提醒未指向安装副本' }
$node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
if ($hook.command -ne $node) { throw '提醒未使用安装时确认的 Node' }
if ($hook.timeout -ne 10) { throw '提醒未给进程启动留出时间' }
$prior = $env:LJS_COLLAB_WORKER
try {
    $env:LJS_COLLAB_WORKER = $null
    $msg = '{"prompt":"不要回显样本A"}' | & $node $helper
    if ($LASTEXITCODE -or !$msg -or $msg.Contains('样本A')) { throw '提醒缺失或包含用户原文' }
    $other = '{"prompt":"另一种消息"}' | & $node $helper
    if ($LASTEXITCODE -or $other -cne $msg) { throw '提醒不应按用户原文分支' }
    $env:LJS_COLLAB_WORKER = 'test'
    $output = '{}' | & $node $helper
    if ($LASTEXITCODE -or $output) { throw '后台协作任务不应重复提醒' }
} finally { $env:LJS_COLLAB_WORKER = $prior }
Write-Host '通过  提醒只返回固定内容，重复安装不叠加，后台不重复注入'

$cfg.env.TEST_LABEL = '手动调整'
[IO.File]::WriteAllText($settings, ($cfg | ConvertTo-Json -Depth 20))
& $install -Destination $target -ClaudeReminder off
$after = [IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
if ($after.hooks.UserPromptSubmit.Count -ne 1 -or $after.hooks.UserPromptSubmit[0].hooks[0].command -ne 'existing' -or
    $after.env.TEST_LABEL -ne '手动调整' -or $after.permissions.deny[0] -ne 'Read(.env)' -or !$after.hooks.Contains('Stop')) {
    throw '关闭提醒影响了用户原有设置'
}
& $install -Destination $target -ClaudeReminder on
& $install -Destination $target -Remove
if ((Test-Path -LiteralPath $helper) -or (Test-Path -LiteralPath $backup) -or
    ([IO.File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable).hooks.UserPromptSubmit.Count -ne 1) { throw '撤回残留' }
Write-Host '通过  关闭和撤回只移除自己的提醒及文件，保留既有设置和后续改动'

$blank = Join-Path $Lab '未配置Claude'
& $install -Destination $blank -ClaudeReminder on
$auto = "$blank/.claude/settings.json"
if (!(Test-Path -LiteralPath $auto)) { throw '未创建可选提醒' }
$good = [IO.File]::ReadAllText($auto)
$manual = $good.Replace('"timeout": 10', '"timeout": 7')
if ($manual -ceq $good) { throw '没有找到待改的超时值' }
[IO.File]::WriteAllText($auto,$manual)
try {
    & $install -Destination $blank -Remove
    throw '未保留手改过的提醒'
} catch {
    if ($_.Exception.Message -notlike '以下文件有独立改动*') { throw }
}
if ([IO.File]::ReadAllText($auto) -cne $manual -or !(Test-Path -LiteralPath "$blank/.ljs-dev/开发规范.md")) {
    throw '检测到冲突后仍发生了部分撤回'
}
[IO.File]::WriteAllText($auto,$good)
& $install -Destination $blank -Remove
if (Test-Path -LiteralPath $auto) { throw '本包新建的空设置文件残留' }
Write-Host '通过  全新配置可撤回，手改过的提醒不会被覆盖'

$entryText = [IO.File]::ReadAllText("$Bundle/工程约束/开发规范.md")
$prefsText = [IO.File]::ReadAllText("$Bundle/个人偏好.md")
$designText = [IO.File]::ReadAllText("$Bundle/skills/ljs-design/SKILL.md")
$visualSpecText = [IO.File]::ReadAllText("$Bundle/手册/HTML页面视觉规范.md")
foreach ($doc in @(
    @('编程入口', $entryText),
    @('个人偏好', $prefsText),
    @('ljs-design', $designText),
    @('HTML页面视觉规范', $visualSpecText)
)) {
    $label, $body = $doc
    if (!$body.Contains('标题下默认不写导语')) {
        throw "$label 未覆盖独立讲解页的标题规则"
    }
    if (!$body.Contains('背景') -or !$body.Contains('本地复现') -or !$body.Contains('代码体积')) {
        throw "$label 缺少效果说明「背景」、来源区分（本地复现）或禁止将代码体积说成耗时的约束"
    }
    if (!$body.Contains('不强套统一版式') -and !$body.Contains('不强制统一版式') -and !$body.Contains('不强制所有页面')) {
        throw "$label 缺少不强制所有页面套用同一版式的边界约束"
    }
    if (!$body.Contains('1440×900') -or !$body.Contains('裁切')) {
        throw "$label 缺少局部裁切或 1440×900 成品目检约束"
    }
}
if ($visualSpecText.Contains('短标题、一句结论') -or $visualSpecText.Contains('左边标题和一句说明')) {
    throw '通用版式不能要求在标题下补解释'
}
if (!$visualSpecText.Contains('.callout, .note-bar { max-width: none; }') -or $visualSpecText.Contains('超过四节的长页可用 220px')) {
    throw 'HTML页面视觉规范 尚未修复 callout max-width 截断或 4 节即开 220px 左侧目录的源头模板坑'
}
$devText = [IO.File]::ReadAllText("$Bundle/skills/ljs-dev/SKILL.md")
$clarifyText = [IO.File]::ReadAllText("$Bundle/skills/ljs-clarify/SKILL.md")
$collabText = [IO.File]::ReadAllText("$Bundle/skills/ljs-collab/SKILL.md")
$toolsGuideText = [IO.File]::ReadAllText("$Bundle/手册/工具与页面.md")
$reminderText = [IO.File]::ReadAllText("$Bundle/工程约束/任务提醒.cjs")
foreach ($doc in @(
    @('编程入口', $entryText),
    @('ljs-dev', $devText),
    @('ljs-design', $designText),
    @('工具与页面', $toolsGuideText)
)) {
    $label, $body = $doc
    if (!$body.Contains('team-prototype-review') -or !$body.Contains('圈选批注') -or !$body.Contains('单方案多页面') -or !$body.Contains('不默认外发或公开原型')) {
        throw "$label 缺少 team-prototype-review 触发词、单/多方案区分或授权边界"
    }
}
if (!$entryText.Contains('泛团队协作') -or !$entryText.Contains('纯讨论') -or !$entryText.Contains('复用用户级一份')) {
    throw '编程入口缺少原型评审误触发护栏或同名不重复加载声明'
}
if (!$clarifyText.Contains('team-prototype-review') -or !$collabText.Contains('team-prototype-review') -or !$reminderText.Contains('team-prototype-review')) {
    throw 'ljs-clarify、ljs-collab 或任务提醒未接通 team-prototype-review 边界'
}
Write-Host '通过  界面效果说明工艺规范、模板修复与原型评审触发边界断言全部命中'
