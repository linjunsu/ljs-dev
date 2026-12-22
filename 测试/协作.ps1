#requires -Version 7.3
param([Parameter(Mandatory)][string]$Lab, [Parameter(Mandatory)][string]$Runner)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$tools = Join-Path $Lab '模拟工具'
[void][IO.Directory]::CreateDirectory($tools)
# 只向测试进程暴露这三个替身，不能误用已登录的 CLI。
$fake = @'
$ErrorActionPreference = 'Stop'
$cli = [IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
$inputText = if ($MyInvocation.ExpectingInput) { $input -join [Environment]::NewLine } else { [Console]::In.ReadToEnd() }
if ($cli -eq 'agy') { $inputText = ($inputText | ConvertFrom-Json).message.content }
if (!$env:LJS_COLLAB_WORKER -or $env:LJS_COLLAB_WORKER -ne $cli) { exit 12 }
[IO.File]::WriteAllText("$PSScriptRoot/$cli.txt", $inputText)
[IO.File]::WriteAllText("$PSScriptRoot/$cli.dir", $PWD.Path)
[IO.File]::WriteAllText("$PSScriptRoot/$cli.args", (ConvertTo-Json -InputObject @($args) -Compress))
[IO.File]::WriteAllText("$PSScriptRoot/$cli.env", (@(Get-ChildItem Env: | Where-Object Name -match '^(PEBREL|NEBULA|LJS_TEST)_' | ForEach-Object Name | Sort-Object) -join ','))
if ($inputText.Contains('同步起跑')) {
    $other = if ($cli -eq 'codex') { 'agy' } else { 'codex' }
    for ($i=0; $i -lt 80 -and !(Test-Path "$PSScriptRoot/$other.txt"); $i++) { Start-Sleep -Milliseconds 75 }
    if (!(Test-Path "$PSScriptRoot/$other.txt")) { exit 13 }
}
if ($inputText.Contains('故意超时')) { Start-Sleep -Seconds 40; exit 0 }
if ($inputText.Contains('异常退出')) { exit 7 }
if ($inputText.Contains('空输出')) { exit 0 }
if ($inputText.Contains('未授权')) { [Console]::Error.WriteLine('Permission denied: refused to read file') }
$status = if ($inputText.Contains('发现差异')) { 'ISSUES' } else { 'PASS' }
$answer = @{status=$status; result="独立结论-$cli"; evidence='样例 3，实际 7'} | ConvertTo-Json -Compress
if ($inputText.Contains('证据只有时间')) { $answer = '{"status":"PASS","result":"查到了","evidence":"2026-12-22T02:14:26.000Z"}' }
if ($inputText.Contains('模拟无证据答复')) { $answer = '{"status":"PASS","result":"做完了"}' }
if ($inputText.Contains('说明文字')) {
    [Console]::Error.WriteLine('工具不可用、限额、超时或权限不足时，应核对缺口。')
    [Console]::Error.WriteLine('WARNING: optional helper unavailable: Access is denied.')
    [Console]::Error.WriteLine('样例中包含 Permission denied，另一个示例写着拒绝访问。')
}
if ($inputText.Contains('缺少必需材料')) {
    $answer = '{"status":"BLOCKED","result":"只能核实一条","evidence":"第二份材料不可读"}'
}
switch ($cli) {
    'codex' {
        if ($args -notcontains 'read-only') { exit 14 }
        if ($args -contains '--json') {
            '{"type":"turn.started"}'
            if ($inputText.Contains('已补证')) {
                '{"type":"item.completed","item":{"type":"command_execution","status":"failed","exit_code":1,"aggregated_output":"rg.exe 拒绝访问"}}'
                '{"type":"item.completed","item":{"type":"command_execution","status":"completed","exit_code":0,"aggregated_output":"已从原文核实"}}'
            }
            if ($inputText.Contains('未授权')) { '{"type":"turn.failed","error":{"message":"Permission denied"}}' }
            elseif (!$inputText.Contains('缺终态')) { '{"type":"turn.completed","usage":{}}' }
        }
        [IO.File]::WriteAllText($args[[array]::IndexOf($args,'-o')+1], $answer)
    }
    'claude' {
        if ($args -notcontains 'dontAsk') { exit 15 }
        $reply = @{type='result'; is_error=$inputText.Contains('客户端失败'); result=$answer}
        if ($inputText.Contains('已补证')) { $reply.permission_denials = @(@{tool_name='Grep'}) }
        $reply | ConvertTo-Json -Depth 4 -Compress
    }
    'agy' {
        if ($args -notcontains '--sandbox') { exit 16 }
        $state = if ($inputText.Contains('工具故障')) { 'ERROR' } else { 'SUCCESS' }
        '{"event":"init"}'
        @{event='result'; result=@{status=$state; response=$answer}} | ConvertTo-Json -Depth 4 -Compress
    }
}
'@
foreach ($name in 'claude','codex','agy') { [IO.File]::WriteAllText("$tools/$name.ps1", $fake) }

function Invoke-Sample([hashtable]$Plan, [int]$Exit = 0) {
    $file = Join-Path $tools '任务.json'
    [IO.File]::WriteAllText($file, ($Plan | ConvertTo-Json -Depth 4))
    $raw = & $Runner -Plan $file
    if ($LASTEXITCODE -ne $Exit) { throw "调度退出码 $LASTEXITCODE，预期 $Exit。$raw" }
    return ($raw | ConvertFrom-Json)
}

function Get-SentArgs([string]$Who) { , [string[]]([IO.File]::ReadAllText("$tools/$Who.args") | ConvertFrom-Json) }

$project = [IO.Directory]::CreateDirectory((Join-Path $Lab '示例 项目')).FullName
[IO.File]::WriteAllText("$project/订单.txt", '样例')

$pathBefore = $env:PATH
$workerBefore = $env:LJS_COLLAB_WORKER
try {
    $env:PATH = $tools
    $env:LJS_COLLAB_WORKER = $null
    foreach ($name in 'claude','codex','agy') { [IO.File]::Delete("$tools/$name.txt") }
    $previewFile = Join-Path $tools '预览.json'
    [IO.File]::WriteAllText($previewFile, '{"lead":"claude","mode":"interrogate","brief":"检查版式","focus":"visual"}')
    $preview = (& $Runner -Plan $previewFile -Preview) | ConvertFrom-Json
    if ($preview.workers[0] -ne 'agy' -or (Get-ChildItem -LiteralPath $tools -Filter '*.txt')) { throw '预览选人或无调用条件失败' }
    Write-Host '通过  视觉复核优先 agy，预览不启动任何助手'

    $r = Invoke-Sample @{lead='claude'; mode='swarm'; brief='同步起跑，批次 Q6-蓝-127，红枫'; slices=@{codex='核对订单'; agy='比较导航'}; project=$project}
    if ($r.results.Count -ne 2 -or $r.results.status -contains 'BLOCKED' -or
        ![IO.File]::ReadAllText("$tools/codex.txt").Contains('Q6-蓝-127，红枫') -or
        [IO.File]::ReadAllText("$tools/codex.txt").Contains('比较导航') -or
        ![IO.File]::ReadAllText("$tools/agy.txt").Contains('比较导航')) { throw "并行分工或隔离异常 $r" }
    Write-Host '通过  独立分工同时运行，任务说明分开'
    foreach ($who in 'codex','agy') {
        if ([IO.File]::ReadAllText("$tools/$who.dir") -ne $project) { throw "没有在项目目录启动 $who" }
    }
    $left = @(Get-ChildItem -LiteralPath $project -Recurse -Force).Name
    if ($r.project -ne $project -or ($left -join ',') -ne '订单.txt') { throw "结果没写明项目目录，或项目里多出了文件 $left" }
    Write-Host '通过  两家都在项目目录启动，结果写明目录，项目里没有多出文件'

    # 单靠 --mode plan 和 --sandbox，agy 仍能写文件。除了禁写文件，不许再加别的限制。
    $sent = Get-SentArgs agy
    $at = [array]::IndexOf($sent, '--settings')
    if ($at -lt 0 -or (($sent[$at+1] | ConvertFrom-Json).permissions.deny -join ',') -ne 'write_file(*)') { throw "agy 应只禁写文件，不禁 MCP 和命令。实际参数 $sent" }
    $sent = Get-SentArgs codex
    $at = [array]::IndexOf($sent, '--sandbox')
    if ($at -lt 0 -or $sent[$at+1] -ne 'read-only') { throw "codex 缺少只读沙箱。实际参数 $sent" }
    Write-Host '通过  agy 只禁写文件，不禁 MCP 和命令，codex 仍是只读沙箱'

    $here = [IO.Directory]::CreateDirectory((Join-Path $Lab '当前 目录')).FullName
    Push-Location -LiteralPath $here
    try {
        $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='没填项目目录'}
        [IO.File]::WriteAllText($previewFile, (@{lead='claude'; mode='interrogate'; brief='核对目录'; project='../示例 项目'} | ConvertTo-Json))
        $preview = (& $Runner -Plan $previewFile -Preview) | ConvertFrom-Json
    } finally { Pop-Location }
    if ($r.project -ne $here -or [IO.File]::ReadAllText("$tools/codex.dir") -ne $here) { throw '没填项目目录时应在当前目录启动' }
    if ($preview.project -ne $project) { throw "预览没写明实际项目目录 $($preview.project)" }
    Write-Host '通过  没填项目目录就用当前目录，预览写明实际目录'

    $paneEnv = 'PEBREL_PANE_ID','NEBULA_PANE_ID','PEBREL_NOTIFY_PIPE','NEBULA_REMOTE_HOOK_TOKEN','LJS_TEST_KEEP'
    foreach ($name in $paneEnv) { Set-Item "Env:$name" '42' }
    try { $r = Invoke-Sample @{lead='agy'; mode='interrogate'; brief='窗格身份'; workers=@('claude','codex')} }
    finally { foreach ($name in $paneEnv) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue } }
    foreach ($cli in 'claude','codex') {
        if ([IO.File]::ReadAllText("$tools/$cli.env") -cne 'LJS_TEST_KEEP') { throw "后台助手继承了终端窗格身份 $cli" }
    }
    Write-Host '通过  后台助手不继承终端窗格身份，其他环境变量照常传递'

    $r = Invoke-Sample @{lead='dsh'; mode='arena'; brief='同题比较'; workers=@('claude','codex'); judge='agy'; criteria='核对点击次数'}
    $judge = [IO.File]::ReadAllText("$tools/agy.txt")
    if ($r.results.Count -ne 3 -or [IO.File]::ReadAllText("$tools/claude.txt") -cne [IO.File]::ReadAllText("$tools/codex.txt") -or
        !$judge.Contains('核对点击次数') -or !$judge.Contains('独立结论-claude') -or !$judge.Contains('独立结论-codex')) { throw '同题或交叉比较失败' }
    Write-Host '通过  候选收到同一任务，独立评判只在交卷后进行'

    $r = Invoke-Sample @{lead='codex'; mode='interrogate'; brief='发现差异'} 1
    if ($r.results[0].worker -ne 'claude' -or $r.results[0].status -ne 'ISSUES') { throw '复核结果错误' }
    $r = Invoke-Sample @{lead='agy'; mode='interrogate'; brief='检查重试'}
    if ($r.results[0].worker -ne 'codex') { throw '未找独立复核者' }
    Write-Host '通过  不把任务交回自己，发现问题不能当作成功'

    $r = Invoke-Sample @{lead='claude'; mode='swarm'; brief='异常测试'; slices=@{codex='正常样例'; agy='工具故障'}} 2
    if ($r.results.Count -ne 2 -or $r.results.status -notcontains 'PASS' -or $r.results.status -notcontains 'BLOCKED') { throw '部分失败丢失' }
    foreach ($failure in '空输出','未授权','模拟无证据答复','异常退出') {
        $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief=$failure} 2
        if ($r.results[0].status -ne 'BLOCKED') { throw "误报完成 $failure" }
    }
    Write-Host '通过  空结果、拒绝访问、缺证据和异常退出均保留缺口'

    $r = Invoke-Sample @{lead='dsh'; mode='interrogate'; workers=@('codex','claude','agy'); brief='说明文字'}
    if ($r.results.Count -ne 3 -or @($r.results | Where-Object status -ne PASS).Count) { throw '材料内容或可选组件告警不应改变交付状态' }
    $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='已补证，发现差异'} 1
    if ($r.results[0].status -ne 'ISSUES' -or !$r.results[0].evidence -or $r.results[0].toolFailures -ne 1) { throw '补证后没有保留实际结果和工具失败记录' }
    $r = Invoke-Sample @{lead='codex'; mode='interrogate'; brief='已补证'}
    if ($r.results[0].status -ne 'PASS' -or $r.results[0].toolFailures -ne 1) { throw '未保留工具拒绝次数' }
    $r = Invoke-Sample @{lead='codex'; mode='interrogate'; brief='客户端失败'} 2
    if ($r.results[0].status -ne 'BLOCKED') { throw '客户端失败后不应使用答复' }
    $file = Join-Path $tools '时间.json'
    [IO.File]::WriteAllText($file, (@{lead='dsh'; mode='interrogate'; workers=@('codex','claude','agy'); brief='证据只有时间'} | ConvertTo-Json))
    $raw = & $Runner -Plan $file
    if ($LASTEXITCODE -or [regex]::Matches($raw, '2026-12-22T02:14:26\.000Z').Count -ne 3) { throw "像时间的证据被改掉或判成无效 $raw" }
    Write-Host '通过  三种客户端的说明文字、可选组件告警和已补证的工具错误不会误拦报告'

    $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='缺终态'} 2
    if ($r.results[0].status -ne 'BLOCKED') { throw '半途停止后不能采信剩余文件' }
    $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='缺少必需材料'} 2
    if ($r.results[0].status -ne 'BLOCKED' -or $r.results[0].evidence -ne '第二份材料不可读') { throw '丢失了未完成原因' }
    Write-Host '通过  缺少完成事件不放行，明确受阻时保留可复核的部分证据'

    $root = Split-Path -Parent $Runner
    $main = Join-Path (Split-Path -Parent $root) '.agents/skills/ljs-dev/SKILL.md'
    $copy = Join-Path $root '开发规范.md'
    $rules = [IO.File]::ReadAllText($main)
    $draft = @{lead='claude'; mode='swarm'; brief='比较订单处理方式'; slices=@{codex='提供函数草案'; agy='检查文字'}; codeWorkers=@('codex')}
    $r = Invoke-Sample $draft
    $job = [IO.File]::ReadAllText("$tools/codex.txt")
    if (!$job.Contains($rules.Trim()) -or $job.IndexOf($rules.Trim()) -ge $job.IndexOf('提供函数草案') -or
        [IO.File]::ReadAllText("$tools/agy.txt").Contains($rules.Trim()) -or
        ($r.results | Where-Object worker -eq codex).devRules -ne 'skill') { throw '开发规范须在任务前提供且仅给需要代码的助手' }
    Write-Host '通过  代码草案先收到开发规范，普通分工不带整套规则'
    $all = @('claude','codex','agy')
    $plan = @{lead='dsh'; mode='interrogate'; workers=$all; codeWorkers=$all; brief='三个独立的代码草案'}
    [IO.File]::WriteAllText($previewFile, ($plan | ConvertTo-Json))
    $preview = (& $Runner -Plan $previewFile -Preview) | ConvertFrom-Json
    if (($preview.codeWorkers -join ',') -ne ($all -join ',')) { throw '预览漏掉代码分工' }
    $r = Invoke-Sample $plan
    foreach ($who in $all) {
        $prompt = [IO.File]::ReadAllText("$tools/$who.txt")
        if (($r.results | Where-Object worker -eq $who).devRules -ne 'skill' -or !$prompt.Contains($rules.Trim()) -or
            $prompt.Contains('<!-- ljs-dev:begin -->')) { throw "开发规范或分工范围错误 $who" }
    }
    Write-Host '通过  三种命令行收到同源规范，未附带全局用户配置'

    try {
        [IO.File]::Delete($main)
        $r = Invoke-Sample $draft
        if (($r.results | Where-Object worker -eq codex).devRules -ne 'backup' -or
            ![IO.File]::ReadAllText("$tools/codex.txt").Contains($rules.Trim())) { throw '未使用经核对的备用规范' }
        [IO.File]::WriteAllText($main,'不同来源的同名技能')
        [IO.File]::Delete($copy)
        [IO.File]::Delete("$tools/codex.txt")
        $r = Invoke-Sample $draft 2
        if (($r.results | Where-Object worker -eq codex).status -ne 'BLOCKED' -or
            ($r.results | Where-Object worker -eq agy).status -ne 'PASS' -or
            (Test-Path -LiteralPath "$tools/codex.txt")) { throw '规范不可用时启动了代码任务或拦住了无关任务' }
    } finally {
        [IO.File]::WriteAllText($main,$rules)
        [IO.File]::WriteAllText($copy,$rules)
    }
    Write-Host '通过  备用文件可用时继续，两处都不可用只拦对应分工'

    $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='故意超时'; timeoutSeconds=2} 2
    if ($r.results[0].status -ne 'BLOCKED' -or $r.results[0].reason -notmatch '超时') { throw '超时未被识别' }
    Write-Host '通过  超时终止本次子进程并报告原因'

    foreach ($bad in @(
        @{lead='claude'; mode='swarm'; brief='自调用'; slices=@{claude='不应执行'}},
        @{lead='codex'; mode='arena'; brief='评委重复'; workers=@('agy','claude'); judge='agy'; criteria='测试'},
        @{lead='claude'; mode='interrogate'; brief='无关助手'; workers=@('agy'); codeWorkers=@('codex')},
        @{lead='claude'; mode='interrogate'; brief='分工格式'; workers=@('codex'); codeWorkers='codex'},
        @{lead='claude'; mode='interrogate'; brief='项目目录写错'; project=(Join-Path $Lab '没有这个目录')},
        @{lead='claude'; mode='interrogate'; brief='项目目录填成文件'; project="$project/订单.txt"},
        @{lead='claude'; mode='interrogate'; brief='循环派单'}
    )) {
        if ($bad.brief -eq '循环派单') { $env:LJS_COLLAB_WORKER = 'codex' }
        $rejected=$false
        try { $null=Invoke-Sample $bad } catch { $rejected=($_.Exception.Message -match '自身|评委|再次派单|codeWorkers|项目目录不存在') }
        if (!$rejected) { throw "没有拦住 $($bad.brief)" }
    }
    Write-Host '通过  拦截自调用、评委兼任选手、项目目录不存在与递归派单'
} finally {
    $env:PATH = $pathBefore
    $env:LJS_COLLAB_WORKER = $workerBefore
}
