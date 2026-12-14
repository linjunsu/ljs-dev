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
if ($inputText.Contains('模拟无证据答复')) { $answer = '{"status":"PASS","result":"做完了"}' }
switch ($cli) {
    'codex' {
        if ($args -notcontains 'read-only') { exit 14 }
        [IO.File]::WriteAllText($args[[array]::IndexOf($args,'-o')+1], $answer)
    }
    'claude' {
        if ($args -notcontains 'dontAsk') { exit 15 }
        @{type='result'; is_error=$false; result=$answer} | ConvertTo-Json -Compress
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

    $r = Invoke-Sample @{lead='claude'; mode='swarm'; brief='同步起跑，批次 Q6-蓝-127，红枫'; slices=@{codex='核对订单'; agy='比较导航'}}
    if ($r.results.Count -ne 2 -or $r.results.status -contains 'BLOCKED' -or
        ![IO.File]::ReadAllText("$tools/codex.txt").Contains('Q6-蓝-127，红枫') -or
        [IO.File]::ReadAllText("$tools/codex.dir") -eq [IO.File]::ReadAllText("$tools/agy.dir") -or
        [IO.File]::ReadAllText("$tools/codex.txt").Contains('比较导航') -or
        ![IO.File]::ReadAllText("$tools/agy.txt").Contains('比较导航')) { throw "并行分工或隔离异常 $r" }
    Write-Host '通过  独立分工同时运行，工作目录和任务说明分开'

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

    $r = Invoke-Sample @{lead='claude'; mode='interrogate'; brief='故意超时'; timeoutSeconds=2} 2
    if ($r.results[0].status -ne 'BLOCKED' -or $r.results[0].reason -notmatch '超时') { throw '超时未被识别' }
    Write-Host '通过  超时终止本次子进程并报告原因'

    foreach ($bad in @(
        @{lead='claude'; mode='swarm'; brief='自调用'; slices=@{claude='不应执行'}},
        @{lead='codex'; mode='arena'; brief='评委重复'; workers=@('agy','claude'); judge='agy'; criteria='测试'},
        @{lead='claude'; mode='interrogate'; brief='循环派单'}
    )) {
        if ($bad.brief -eq '循环派单') { $env:LJS_COLLAB_WORKER = 'codex' }
        $rejected=$false
        try { $null=Invoke-Sample $bad } catch { $rejected=($_.Exception.Message -match '自身|评委|再次派单') }
        if (!$rejected) { throw "没有拦住 $($bad.brief)" }
    }
    Write-Host '通过  拦截自调用、评委兼任选手与递归派单'
} finally {
    $env:PATH = $pathBefore
    $env:LJS_COLLAB_WORKER = $workerBefore
}
