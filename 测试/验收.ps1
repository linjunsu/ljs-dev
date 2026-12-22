#requires -Version 7.3
param([string]$EslintCli, [string]$PlaywrightRoot)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
# git 钩子按 UTF-8 输出中文，不设的话能否读对要看前面的程序有没有碰巧改过终端编码。
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
if ($EslintCli) { $EslintCli = (Resolve-Path -LiteralPath $EslintCli).Path }
if ($PlaywrightRoot) { $PlaywrightRoot = (Resolve-Path -LiteralPath $PlaywrightRoot).Path }
$repo = Split-Path -Parent $PSScriptRoot
$lab = [IO.Directory]::CreateTempSubdirectory('ljs-dev-').FullName

function Test-GitCase([string]$Name, [string[]]$Options, [string]$ExpectedError = '') {
    $output = git -c user.name=Example -c user.email=dev@example.invalid -c core.hooksPath=.git/hooks @Options 2>&1
    $code = $LASTEXITCODE
    if ($ExpectedError) {
        if ($code -eq 0 -or ($output -join ' ') -notmatch $ExpectedError) { throw "$Name  $output" }
    } elseif ($code -ne 0) { throw "$Name  $output" }
    Write-Host "通过  $Name"
}

try {
    if ($EslintCli) {
        Copy-Item -LiteralPath "$repo/工程约束/示例/eslint.config.mjs" -Destination $lab
        Push-Location -LiteralPath $lab
        try {
            foreach ($case in @(
                @('src/ui/orders.js', '@app/db', 1),
                @('src/ui/orders.js', '@app/db/customers', 1),
                @('src/ui/orders.js', '@app/api', 0),
                @('src/server/orders.js', '@app/db', 0),
                @('src/ui/orders.js', '@app/db', 1, $true),
                @('src/ui/orders.js', '@app/api', 1, $true)
            )) {
                $file, $module, $expected, $disable = $case
                $source = "import { customers } from '$module';"
                if ($disable) { $source = "// eslint-disable-next-line no-restricted-imports`n$source" }
                $report = $source | node $EslintCli --max-warnings 0 --stdin --stdin-filename $file --format json
                $code = $LASTEXITCODE
                if ($code -ne $expected) { throw "$file 引入 $module 的结果异常 $report" }
                $result = $report | ConvertFrom-Json
                if ($expected -and $module -ne '@app/api' -and $result.messages.ruleId -notcontains 'no-restricted-imports') {
                    throw "未命中模块边界规则 $report"
                }
                if ($disable -and !$result.warningCount) { throw "未识别内联禁用指令 $report" }
                Write-Host "通过  $file 引入 $module，错误 $($result.errorCount)，告警 $($result.warningCount)"
            }
        } finally { Pop-Location }
    }

    $zip = Join-Path $lab '换机.zip'
    $page = Join-Path $lab '说明页.html'
    [IO.File]::WriteAllText($page, "<script>`nconst files={};`n</script>")
    & "$repo/打包.ps1" -ZipPath $zip -PagePath $page
    & "$repo/打包.ps1" -ZipPath $zip -PagePath $page
    $line = [IO.File]::ReadAllLines($page)[1]
    if ($line.Contains('</script>')) { throw '内嵌的样页会提前结束脚本' }
    $embedded = $line.Substring('const files='.Length).TrimEnd(';') | ConvertFrom-Json -AsHashtable
    $unpacked = Join-Path $lab '解包'
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpacked)
    $bundle = "$unpacked/ljs-dev"
    $install = "$bundle/install.ps1"
    foreach ($name in $embedded.Keys) {
        $original = [IO.File]::ReadAllText("$repo/$name")
        if ($embedded[$name] -cne $original -or [IO.File]::ReadAllText("$bundle/$name") -cne $original) {
            throw "打包内容和原文不一致 $name"
        }
    }
    if (!(Test-Path -LiteralPath "$bundle/打包.ps1") -or $embedded.Count -ne @(Get-ChildItem -LiteralPath $unpacked -Recurse -File -Force).Count) {
        throw '包内清单与说明页不一致'
    }
    Write-Host '通过  重复打包、解压和离线说明页内容一致'

    & "$bundle/测试/开发入口.ps1" -Lab $lab -Bundle $bundle

    $profileDir = Join-Path $lab '新电脑'
    $entries = '.claude/CLAUDE.md','.codex/AGENTS.md','.gemini/AGENTS.md','.dsh/AGENTS.md'
    $plan = & $install -Destination $profileDir -Check
    if (!$plan -or (Test-Path -LiteralPath $profileDir)) { throw '只读检查不应创建目录' }
    & $install -Destination $profileDir
    $workflow = [IO.File]::ReadAllText("$repo/工程约束/开发规范.md").Trim()
    $prefs = [IO.File]::ReadAllText("$repo/个人偏好.md").Trim()
    foreach ($entry in $entries) {
        $actual = [IO.File]::ReadAllText("$profileDir/$entry")
        if (!$actual.Contains($workflow) -or !$actual.Contains($prefs)) { throw "全局正文不完整 $entry" }
    }
    $listed = [regex]::Matches($workflow, '`(ljs-[a-z-]+|team-prototype-review)`') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    $skills = @(Get-ChildItem -LiteralPath "$repo/skills" -Directory | Where-Object { Test-Path -LiteralPath "$($_.FullName)/SKILL.md" })
    if (!$listed -or (Compare-Object $skills.Name $listed)) { throw '全局规则引用的技能和安装清单不一致' }
    foreach ($folder in '.claude/skills','.agents/skills','.gemini/config/skills') {
        foreach ($skill in $skills) {
            foreach ($sf in Get-ChildItem -LiteralPath $skill.FullName -Recurse -File) {
                $relSub = [IO.Path]::GetRelativePath($skill.FullName, $sf.FullName).Replace('\', '/')
                if ($relSub -match '(^|/)(?:\.team-review|node_modules)(/|$)') { continue }
                $copy = "$profileDir/$folder/$($skill.Name)/$relSub"
                if (!(Test-Path -LiteralPath $copy) -or [IO.File]::ReadAllText($copy) -cne [IO.File]::ReadAllText($sf.FullName)) {
                    throw "技能内容不一致 $copy"
                }
            }
        }
    }
    Write-Host '通过  四个入口引用的技能（含 team-prototype-review 完整目录）均可从安装目录读取'
    node --test "$profileDir/.agents/skills/team-prototype-review/tests/collection.test.mjs"
    if ($LASTEXITCODE) { throw '安装后的 team-prototype-review 单元测试未通过' }
    Write-Host '通过  安装后的 team-prototype-review 依赖、版本与批注测试'
    $checks = 'ljs-design/scripts/page-checks.mjs'
    $transitions = 'ljs-verify/scripts/check-transitions.mjs'
    foreach ($tool in $checks,$transitions) {
        foreach ($folder in '.claude/skills','.agents/skills','.gemini/config/skills') {
            if ([IO.File]::ReadAllText("$profileDir/$folder/$tool") -cne [IO.File]::ReadAllText("$repo/skills/$tool")) {
                throw "技能工具与源码不同 $folder/$tool"
            }
        }
        node --check "$profileDir/.agents/skills/$tool"
        if ($LASTEXITCODE) { throw "技能工具语法错误 $tool" }
    }
    $installedChecks = "$profileDir/.agents/skills/$checks"
    $installedTransitions = "$profileDir/.agents/skills/$transitions"
    Write-Host '通过  三个技能目录中的界面和遍历工具与源码一致'
    node "$bundle/测试/状态遍历.mjs" $installedTransitions
    if ($LASTEXITCODE) { throw '状态遍历与失败路径验证未通过' }
    if ($EslintCli) {
        Push-Location -LiteralPath $lab
        try {
            node $EslintCli --max-warnings 0 --rule 'no-unused-vars:error' --rule 'no-undef:error' --global process "$bundle/工程约束/任务提醒.cjs" $installedChecks "$bundle/测试/界面验收.mjs" $installedTransitions "$bundle/测试/状态遍历.mjs"
            if ($LASTEXITCODE) { throw '技能工具未通过 Lint' }
            Write-Host '通过  界面与遍历工具及用例的静态检查'
        } finally { Pop-Location }
    }
    if ($PlaywrightRoot) {
        node "$bundle/测试/界面验收.mjs" $installedChecks $PlaywrightRoot $installedTransitions "$profileDir/.ljs-dev/手册/并行计算图解.html"
        if ($LASTEXITCODE) { throw '浏览器中的产品界面正反例未通过' }
    } else {
        Write-Host '未运行  传入 -PlaywrightRoot 指向装有 playwright 的目录，执行浏览器正反例'
    }
    foreach ($guide in Get-ChildItem -LiteralPath "$repo/手册" -Filter '*.md') {
        if ([IO.File]::ReadAllText("$profileDir/.ljs-dev/手册/$($guide.Name)") -cne [IO.File]::ReadAllText($guide.FullName)) {
            throw "手册不一致 $guide"
        }
    }
    if (& $install -Destination $profileDir -Check) { throw '重复接入发生变动' }
    Write-Host '通过  四个入口、三个技能目录、手册和重复安装'

    $runner = "$profileDir/.ljs-dev/协作.ps1"
    foreach ($name in '协作公共.ps1','协作.ps1','讨论.ps1','旁听.ps1') {
        if ([IO.File]::ReadAllText("$profileDir/.ljs-dev/$name") -cne [IO.File]::ReadAllText("$repo/$name")) { throw "协作程序未完整安装 $name" }
    }
    & "$bundle/测试/协作.ps1" -Lab $lab -Runner $runner
    & "$bundle/测试/讨论.ps1" -Lab $lab -Runner "$profileDir/.ljs-dev/讨论.ps1"
    & "$bundle/测试/旁听.ps1" -Lab $lab -Runner "$profileDir/.ljs-dev/旁听.ps1"

    $manuals = "$profileDir/.ljs-dev/手册"
    $visual = [IO.File]::ReadAllText("$manuals/HTML页面视觉规范.md")
    if (!$prefs.Contains('~/.ljs-dev/手册/HTML页面视觉规范.md') -or !$visual.Contains('](并行计算图解.html)')) {
        throw '全局入口到视觉规范或图解的链接缺失'
    }
    if ([IO.File]::ReadAllText("$manuals/并行计算图解.html") -cne [IO.File]::ReadAllText("$repo/手册/并行计算图解.html")) {
        throw '图解内容不一致'
    }
    Write-Host '通过  新电脑能从全局入口找到视觉规范和配套图解'

    $existing = Join-Path $lab '已有配置'
    $original = "原有指令`r`n保留这行"
    foreach ($entry in $entries) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$existing/$entry"))
        [IO.File]::WriteAllText("$existing/$entry", $original, [Text.Encoding]::UTF8)
    }
    & $install -Destination $existing
    $file = "$existing/.claude/CLAUDE.md"
    [IO.File]::AppendAllText($file, "`r`n后来补充的内容")
    if (& $install -Destination $existing -Check) { throw '原文变化不应引起重复追加' }
    # 编辑器把整份换成 Windows 换行，不算冲突，也不该再改动。撤回后只剩用户自己的内容。
    $windows = Join-Path $lab '换行'
    & $install -Destination $windows
    $codex = "$windows/.codex/AGENTS.md"
    [IO.File]::WriteAllText($codex, "我的规则`r`n" + ([IO.File]::ReadAllText($codex) -replace '\r?\n', "`r`n"))
    & $install -Destination $windows
    if (& $install -Destination $windows -Check) { throw '换成 Windows 换行后反复改动' }
    if ([IO.File]::ReadAllText($codex) -match '(?<!\r)\n') { throw '写回时混进了另一种换行' }
    & $install -Destination $windows -Remove
    if ([IO.File]::ReadAllText($codex) -cne "我的规则`r`n") { throw '换行变过之后撤回不干净' }
    Write-Host '通过  全局说明被换成 Windows 换行后照常更新和撤回'

    $edited = "$existing/.agents/skills/ljs-perf/SKILL.md"
    $before = [IO.File]::ReadAllText($edited)
    [IO.File]::AppendAllText($edited, '手动改过')
    try {
        & $install -Destination $existing -Remove
        throw '应保护手动改过的技能'
    } catch {
        if ($_.Exception.Message -notlike '以下文件有独立改动*') { throw }
    }
    if (![IO.File]::ReadAllText($file).Contains($workflow)) { throw '碰到冲突时发生部分撤回' }
    [IO.File]::WriteAllText($edited, $before)
    & $install -Destination $existing -Remove
    foreach ($entry in $entries) {
        $wanted = $original
        if ($entry -eq '.claude/CLAUDE.md') { $wanted += "`r`n后来补充的内容" }
        $restored = [IO.File]::ReadAllText("$existing/$entry")
        if ($restored -cne $wanted -or [IO.File]::ReadAllBytes("$existing/$entry")[0] -ne 239) {
            throw "原有内容或编码发生变化 $entry"
        }
    }
    if (Test-Path -LiteralPath $edited) { throw '撤回后有技能残留' }
    foreach ($folder in '.claude/skills','.agents/skills','.gemini/config/skills') {
        foreach ($tool in $checks,$transitions,'team-prototype-review/SKILL.md','team-prototype-review/scripts/review.mjs','team-prototype-review/assets/vendor/html-to-image.LICENSE','team-prototype-review/agents/openai.yaml') {
            if (Test-Path -LiteralPath "$existing/$folder/$tool") { throw "撤回后有技能工具残留 $folder/$tool" }
        }
    }
    foreach ($name in '协作公共.ps1','协作.ps1','讨论.ps1','旁听.ps1') {
        if (Test-Path -LiteralPath "$existing/.ljs-dev/$name") { throw "撤回后有协作程序残留 $name" }
    }
    if (Test-Path -LiteralPath "$existing/.ljs-dev/手册/并行计算图解.html") { throw '撤回后有图解残留' }
    Write-Host '通过  冲突不覆盖，撤回保留个人改动和编码'

    $collision = Join-Path $lab '同名文件'
    [void][IO.Directory]::CreateDirectory("$collision/.agents/skills/ljs-perf")
    [IO.File]::WriteAllText("$collision/.agents/skills/ljs-perf/SKILL.md", 'private')
    try {
        & $install -Destination $collision
        throw '未识别同名个人技能'
    } catch {
        if ($_.Exception.Message -notlike '以下文件有独立改动*') { throw }
    }
    if (Test-Path -LiteralPath "$collision/.claude") { throw '冲突后不应写入' }
    Write-Host '通过  安装前识别同名文件'

    $project = Join-Path $lab 'demo'
    git init -q --initial-branch=feature/demo $project
    if ($LASTEXITCODE) { throw '临时仓库初始化失败' }
    Push-Location -LiteralPath $project
    try {
        Copy-Item -LiteralPath "$repo/工程约束/commit-msg","$repo/工程约束/pre-push" -Destination '.git/hooks'
        if (!$IsWindows) { chmod +x .git/hooks/commit-msg .git/hooks/pre-push }
        $msg = 'message.txt'
        Set-Content -LiteralPath $msg -Value '修正合计时漏掉最后一行的问题'
        $commit = @('hook','run','commit-msg','--',$msg)
        Test-GitCase '正常提交说明放行' $commit
        Test-GitCase '错误身份被拦截' (@('-c','author.email=wrong@example.invalid') + $commit) '请核对'
        Add-Content -LiteralPath $msg -Value ('Co-Authored-By: ' + 'Claude <test@example.invalid>')
        Test-GitCase '附加 AI 署名被拦截' $commit 'AI 署名'

        # 实际运行项目的 verify 命令，先复现漏行，再验证修好。
        Set-Content -LiteralPath 'package.json' -Value '{"private":true,"scripts":{"verify":"node --test total.test.cjs"}}'
        Set-Content -LiteralPath 'total.test.cjs' -Value "require('node:assert/strict').equal(require('./total.cjs')([2,3]),5,'missing_last_row')"
        Set-Content -LiteralPath 'total.cjs' -Value 'module.exports = rows => rows.slice(0,-1).reduce((a,b) => a+b,0)'
        $push = @('hook','run','pre-push')
        Test-GitCase '项目验收失败时拦截' $push 'missing_last_row'
        Set-Content -LiteralPath 'total.cjs' -Value 'module.exports = rows => rows.reduce((a,b) => a+b,0)'
        Test-GitCase '同一用例修复后放行' $push
    } finally { Pop-Location }
} finally {
    $path = [IO.Path]::GetFullPath($lab)
    $tmp = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath()))
    if ([IO.Path]::GetDirectoryName($path) -eq $tmp -and [IO.Path]::GetFileName($path) -like 'ljs-dev-*') {
        Remove-Item -LiteralPath $path -Recurse -Force
    }
}
