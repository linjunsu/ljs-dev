#requires -Version 7.3
# 每个动作都起一次真实进程，三家命令行用替身。用例互不相干，并行跑。
param([string]$Lab, [string]$Runner = (Join-Path $PSScriptRoot '../讨论.ps1'))

$ErrorActionPreference = 'Stop'
$ownLab = !$Lab
if ($ownLab) { $Lab = [IO.Directory]::CreateTempSubdirectory('ljs-talk-test-').FullName }
$base = Join-Path $Lab '讨论 群'
[void][IO.Directory]::CreateDirectory($base)

$kit = @'
$ErrorActionPreference = 'Stop'

# 替身按「谁、第几次、提示里有什么」取台词，并记下收到的提示、参数和工作目录。
$fake = @"
`$ErrorActionPreference = 'Stop'
`$cli = [IO.Path]::GetFileNameWithoutExtension(`$PSCommandPath)
`$prompt = `$input -join [Environment]::NewLine
if (`$cli -eq 'agy') { `$prompt = (`$prompt | ConvertFrom-Json).message.content }
if (`$env:LJS_COLLAB_WORKER -ne `$cli) { exit 12 }
`$box = Join-Path (Split-Path -Parent `$PSScriptRoot) '调用'
`$n = @(Get-ChildItem -LiteralPath `$box -Filter "`$cli-*.json").Count + 1
`$session = ''
foreach (`$flag in 'resume','--resume','--conversation') {
    `$at = [array]::IndexOf(`$args, `$flag)
    if (`$at -ge 0) { `$session = `$args[`$at + 1] }
}
@{prompt=`$prompt; args=`$args; dir=`$PWD.Path; session=`$session; process=`$PID} | ConvertTo-Json | Set-Content -LiteralPath "`$box/`$cli-`$n.tmp" -Encoding utf8NoBOM
[IO.File]::Move("`$box/`$cli-`$n.tmp", "`$box/`$cli-`$n.json")
`$plain = if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { @{DateKind='String'} } else { @{} }
`$rules = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent `$PSScriptRoot) '台词.json')) | ConvertFrom-Json @plain
`$rule = `$rules.`$cli | Where-Object { (!`$_.n -or `$_.n -eq `$n) -and (!`$_.has -or `$prompt.Contains(`$_.has)) } | Select-Object -First 1
if (`$rule.gate) {
    for (`$i = 0; !(Test-Path -LiteralPath "`$box/`$(`$rule.gate)"); `$i++) { if (`$i -ge 400) { exit 13 }; Start-Sleep -Milliseconds 100 }
}
if (`$rule.helper) {
    # 新开窗口的和父进程没有输出上的关系。直接启动的会继承输出管道，父进程退出了管道也关不掉。
    `$one = if (`$rule.helper -eq '脱离') { Start-Process -FilePath (Join-Path `$PSHOME 'pwsh') -ArgumentList '-NoProfile','-Command','Start-Sleep 90' -WindowStyle Hidden -PassThru }
        else { `$start = [Diagnostics.ProcessStartInfo]::new((Join-Path `$PSHOME 'pwsh'), '-NoProfile -Command "Start-Sleep 90"'); `$start.UseShellExecute = `$false; [Diagnostics.Process]::Start(`$start) }
    [IO.File]::WriteAllText("`$box/`$cli.helper", `$one.Id)
}
if (`$rule.sleep) { Start-Sleep -Seconds `$rule.sleep }
if (`$rule.exit) { exit `$rule.exit }
`$say = `$rule.say ?? "`$cli 第 `$n 次发言"
`$id = if (`$session) { `$session } else { "`$cli-s`$n" }
switch (`$cli) {
    'codex' {
        @{type='thread.started'; thread_id=`$id} | ConvertTo-Json -Compress
        [IO.File]::WriteAllText(`$args[[array]::IndexOf(`$args, '-o') + 1], `$say)
        '{"type":"turn.completed","usage":{}}'
    }
    'claude' { @{type='result'; is_error=`$false; session_id=`$id; result=`$say} | ConvertTo-Json -Compress }
    'agy' {
        '{"event":"init"}'
        # 真的 agy 会先说一句要去看什么，再给答复，最后把两段拼在 response 里。
        @{event='step_update'; step_update=@{step_index=1; step_type='agent_response'; state='DONE'; text_delta="先看一下代码。`n"}} | ConvertTo-Json -Compress
        '{"event":"step_update","step_update":{"step_index":2,"step_type":"tool","state":"DONE","tool_name":"view_file"}}'
        @{event='step_update'; step_update=@{step_index=3; step_type='agent_response'; state='DONE'; text_delta=`$say}} | ConvertTo-Json -Compress
        @{event='result'; result=@{status='SUCCESS'; conversation_id=`$id; response="先看一下代码。`n`$say"}} | ConvertTo-Json -Depth 4 -Compress
    }
}
"@

$paneStub = @"
param([string]`$Room, [switch]`$Open)
Write-Host '这句不该混进结果'
Write-Warning '这句也不该混进结果'
`$box = Join-Path (Split-Path -Parent `$PSScriptRoot) '调用'
[IO.File]::WriteAllText("`$box/旁听.txt", "`$Open|`$(Test-Path -LiteralPath "`$Room/状态.json")|`$(@(Get-ChildItem -LiteralPath `$box -Filter *.json).Count)")
'已在右边打开'
"@

function Check($Ok, [string]$What) { if (!$Ok) { throw $What } }

function New-Lab([hashtable]$Rules, [string]$Pane = $paneStub) {
    $dir = Join-Path $base ([guid]::NewGuid().ToString('N').Substring(0, 8))
    foreach ($sub in '程序','工具','调用','项目 甲','记录','临时') { [void][IO.Directory]::CreateDirectory("$dir/$sub") }
    Copy-Item -LiteralPath $runner, (Join-Path (Split-Path -Parent $runner) '协作公共.ps1') -Destination "$dir/程序"
    [IO.File]::WriteAllText("$dir/程序/插话.ps1", 'param($Room, $Text) . "$PSScriptRoot/协作公共.ps1"; $null = Add-ChatLine $Room ([ordered]@{kind="插话"; who="你"; gist=$Text; text=$Text})')
    if ($Pane) { [IO.File]::WriteAllText("$dir/程序/旁听.ps1", $Pane) }
    foreach ($name in 'claude','codex','agy') { [IO.File]::WriteAllText("$dir/工具/$name.ps1", $fake) }
    [IO.File]::WriteAllText("$dir/台词.json", ($Rules | ConvertTo-Json -Depth 5))
    @{dir=$dir; project=[IO.Path]::GetFullPath("$dir/项目 甲"); root="$dir/记录"; room=''}
}

function Start-Talk([hashtable]$Case, [hashtable]$Plan, [string]$Worker, [switch]$Pipe) {
    if (!$Plan.action.Equals('open') -and !$Plan.room) { $Plan.room = $Case.room }
    $info = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh'))
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $info.RedirectStandardOutput = $info.RedirectStandardError = $true
    $info.StandardInputEncoding = $info.StandardOutputEncoding = $info.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    # 只暴露替身，不能误用已登录的命令行。
    $info.Environment['PATH'] = "$($Case.dir)/工具"
    $info.Environment['LJS_COLLAB_WORKER'] = $Worker
    # 被强杀的用例来不及清临时文件，圈在测试目录里一起删。
    $info.Environment['TEMP'] = $info.Environment['TMP'] = "$($Case.dir)/临时"
    $body = $Plan | ConvertTo-Json -Depth 5
    foreach ($a in '-NoProfile','-File',"$($Case.dir)/程序/讨论.ps1",'-Root',$Case.root) { $info.ArgumentList.Add($a) }
    if (!$Pipe) {
        $file = "$($Case.dir)/$([guid]::NewGuid().ToString('N')).json"
        [IO.File]::WriteAllText($file, $body)
        $info.ArgumentList.Add('-Plan')
        $info.ArgumentList.Add($file)
    }
    $p = [Diagnostics.Process]::Start($info)
    if ($Pipe) { $p.StandardInput.Write($body) }
    $p.StandardInput.Close()
    @{process=$p; out=$p.StandardOutput.ReadToEndAsync(); err=$p.StandardError.ReadToEndAsync(); case=$Case; action=$Plan.action}
}

function Stop-Talk([hashtable]$Run) {
    $Run.process.WaitForExit()
    $out = $Run.out.Result
    if ($Run.process.ExitCode) { throw "$($Run.action) 意外报错 $($Run.err.Result)" }
    $lines = @($out.Trim() -split "`n")
    Check ($lines.Count -eq 1) "标准输出不止一个 JSON 对象 $out"
    $r = $out | ConvertFrom-Json
    if ($Run.action -eq 'open') { $Run.case.room = $r.room }
    foreach ($key in 'ok','room','project','round','limit','new','absent','canClose','outcome','next') { Check ($key -in $r.PSObject.Properties.Name) "返回缺少 $key" }
    $r
}

function Talk([hashtable]$Case, [hashtable]$Plan) { Stop-Talk (Start-Talk $Case $Plan) }

# 应该被拒的动作。标准输出必须为空，报错要说到点子上，记录不能多出东西。
function Refuse([hashtable]$Case, [hashtable]$Plan, [string]$Why, [string]$Worker) {
    $before = if ($Case.room) { @(Lines $Case).Count }
    $run = Start-Talk $Case $Plan $Worker
    $run.process.WaitForExit()
    $err = $run.err.Result
    Check ($run.process.ExitCode -and !$run.out.Result.Trim()) "$($Plan.action) 应该被拒，却返回 $($run.out.Result)"
    Check ($err -match $Why) "$($Plan.action) 被拒的理由不对，要有「$Why」，实际 $err"
    if ($Case.room) { Check (@(Lines $Case).Count -eq $before) "$($Plan.action) 被拒后记录变了" }
}

function Opening([hashtable]$Case, [hashtable]$More = @{}) {
    $plan = @{action='open'; lead='claude'; project=$Case.project; topic='登录要不要换成短信验证码？你们三个讨论一下'; say="前台首条-红枫`n理由「甲」"; pane=$false}
    foreach ($key in $More.Keys) { $plan[$key] = $More[$key] }
    $plan
}

function Lines([hashtable]$Case) {
    $file = "$($Case.room)/记录.jsonl"
    if (!(Test-Path -LiteralPath $file)) { return }
    $in = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
    try { [IO.StreamReader]::new($in).ReadToEnd().Split("`n", [StringSplitOptions]::RemoveEmptyEntries) | ConvertFrom-Json } finally { $in.Dispose() }
}
function State([hashtable]$Case) {
    for ($i = 0; ; $i++) {
        try { return [IO.File]::ReadAllText("$($Case.room)/状态.json") | ConvertFrom-Json }
        catch { if ($i -ge 50) { throw }; Start-Sleep -Milliseconds 30 }
    }
}
function Call([hashtable]$Case, [string]$Name) { [IO.File]::ReadAllText("$($Case.dir)/调用/$Name.json") | ConvertFrom-Json }
function Calls([hashtable]$Case, [string]$Name) { @(Get-ChildItem -LiteralPath "$($Case.dir)/调用" -Filter "$Name-*.json").Count }
function Release([hashtable]$Case, [string]$Gate) { [IO.File]::WriteAllText("$($Case.dir)/调用/$Gate", '') }
function Await([scriptblock]$Ready, [string]$What) {
    for ($i = 0; !(& $Ready); $i++) { if ($i -ge 300) { throw "等不到 $What" }; Start-Sleep -Milliseconds 100 }
}

# 模拟旁听窗格，用另一个进程写插话。
function Aside([hashtable]$Case, [string]$Text) {
    & (Join-Path $PSHOME 'pwsh') -NoProfile -File "$($Case.dir)/程序/插话.ps1" $Case.room $Text
    Check (!$LASTEXITCODE) '写插话的进程失败'
}

function Has($Prompt, [string[]]$Texts, [string]$Where) { foreach ($t in $Texts) { Check $Prompt.Contains($t) "$Where 里缺少「$t」" } }
function Lacks($Prompt, [string[]]$Texts, [string]$Where) { foreach ($t in $Texts) { Check (!$Prompt.Contains($t)) "$Where 里不该有「$t」" } }

# 每一次调用都得在项目目录里、只读、保留会话。
function Check-Calls([hashtable]$Case) {
    $files = @(Get-ChildItem -LiteralPath "$($Case.dir)/调用" -Filter '*-*.json')
    Check $files.Count '没有任何调用记录'
    foreach ($file in $files) {
        $call = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
        $all = $call.args -join ' '
        $readonly = switch -Wildcard ($file.Name) { 'codex*' { 'read-only' }; 'claude*' { 'dontAsk' }; 'agy*' { 'write_file' } }
        Check $all.Contains($readonly) "$($file.Name) 没带只读参数 $all"
        Check ($all -notmatch '--ephemeral|--no-session-persistence') "$($file.Name) 没有保留会话 $all"
        Check ($call.dir -eq $Case.project) "$($file.Name) 工作目录是 $($call.dir)"
    }
}
$yes = "没问题`n`n投票：同意"
'@

$cases = [ordered]@{}

$cases['第一轮互相看不见，三条齐了才进记录；之后收到的是别人的原文，不重复，不含自己的话'] = @'
$a = "Codex 首条：**先别换**`r`n`r`n他说「""慢""」，我不同意……`n    缩进保留；\n 不是换行"
$b = "# agy 首条`n`n- 反例：换号的人收不到「验证码」！"
# codex 要等 agy 也启动了才答，两家若是先后启动就会卡住。
$t = New-Lab @{
    codex=@(@{n=1; gate='agy-1.json'; say=$a}, @{n=2; say='Codex 二轮-青松'})
    agy=@(@{n=1; gate='放行'; say=$b}, @{n=2; say='agy 二轮-白桦'})
}
$first = "前台首条-红枫`n理由「甲」"
$open = Opening $t @{facts=@('日活 3 万','短信一条 4 分钱'); decided=@('不做微信登录')}
$open.Remove('pane')
$run = Start-Talk $t $open
Await { $t.room = (Get-ChildItem -LiteralPath $t.root -Directory | Select-Object -First 1).FullName; $t.room -and (Test-Path -LiteralPath "$($t.room)/状态.json") -and (Calls $t 'codex') -and (@((State $t).running.PSObject.Properties.Name) -join ',') -eq 'agy' } 'codex 先说完'
Check (!@(Lines $t).Count) 'agy 还没说完，记录里就有内容了'
Release $t '放行'
$r = Stop-Talk $run
foreach ($name in 'codex-1','agy-1') {
    $p = (Call $t $name).prompt
    Has $p @($open.topic, '日活 3 万', '短信一条 4 分钱', '不做微信登录', $t.project, 'Claude、Codex、agy', '第一轮') "$name 开场"
    Lacks $p @('红枫', 'Codex 首条', 'agy 首条') "互相看不见：$name 开场"
}
Check ($r.ok -and $r.round -eq 1 -and $r.limit -eq 3 -and !$r.canClose -and !$r.absent.Count) "第一轮结果不对 $r"
Check (($r.new.n -join ',') -eq '1,2,3' -and ($r.new.who -join ',') -eq 'Claude,Codex,agy') '第一轮的记录顺序不对'
Check ($r.new[0].text -ceq $first -and $r.new[1].text -ceq $a -and $r.new[2].text -ceq $b) '第一轮原文有改动'
Check ($r.new[1].gist -ceq 'Codex 首条：先别换' -and $r.new[2].gist -ceq 'agy 首条') "一句话结论不对 $($r.new.gist)"
Check ($r.pane -eq '已在右边打开' -and [IO.File]::ReadAllText("$($t.dir)/调用/旁听.txt") -eq 'True|True|0') '旁听要在建群之后、别家启动之前打开'

$r = Talk $t @{action='round'; say='前台二轮-银杏'; facts=@("查到：上月`n丢了 12 单")}
$p = (Call $t 'codex-2').prompt
Has $p @("#1 Claude：$first", "#3 agy：$b", "#4 资料：查到：上月`n丢了 12 单") 'codex 第二轮'
Lacks $p @('Codex 首条', '银杏', '白桦', $open.topic) 'codex 第二轮'
$p = (Call $t 'agy-2').prompt
Has $p @("#1 Claude：$first", "#2 Codex：$a", '#4 资料：') 'agy 第二轮'
Lacks $p @('agy 首条', '银杏', '青松') 'agy 第二轮'
Check (($r.new.kind -join ',') -eq '资料,正文,正文,正文' -and $r.new[1].who -eq 'Claude') '前台这条要在别家说完之前进记录'

$r = Talk $t @{action='round'}
$p = (Call $t 'codex-3').prompt
Has $p @('#5 Claude：前台二轮-银杏', 'agy：agy 二轮-白桦') 'codex 第三轮'
Lacks $p @('红枫', 'agy 首条', 'Codex 首条', '青松', '丢了 12 单') 'codex 第三轮'
foreach ($name in 'codex','agy') {
    Check ((Call $t "$name-1").session -eq '') "$name 第一轮不该有会话号"
    foreach ($i in 2, 3) { Check ((Call $t "$name-$i").session -eq "$name-s1") "$name 第 $i 轮没有接着原来的会话" }
}
Check-Calls $t

Refuse $t @{action='round'} '聊满 3 轮'
Refuse $t @{action='vote'; board='1. 不换'} '聊满 3 轮'
Refuse $t @{action='close'} '拍板理由'
$r = Talk $t @{action='close'; decision='成本先定'}
Check ($r.ok -and $r.outcome -eq '没谈拢，前台拍板' -and $r.rounds -eq 3 -and $r.messages -eq @(Lines $t).Count -and !$r.dissent.Count) "拍板收场不对 $r"
Check ((State $t).closed -and (State $t).outcome -eq '没谈拢，前台拍板') '收场没有写进状态'
Refuse $t @{action='say'; text='再说一句'} '已经收场'
'@

$cases['全票同意可以收；投票后插话就作废，先回应再重新投，两次动作之间的插话前台也看得到'] = @'
$t = New-Lab @{codex=@(@{has='现在投票'; say=$yes}); agy=@(@{has='现在投票'; say='投票：同意'})}
$null = Talk $t (Opening $t)
Refuse $t @{action='close'} '还没投过票'
$board = "1. 先不换「短信」`n2. 下月再看"
$r = Talk $t @{action='vote'; board=$board}
Has (Call $t 'codex-2').prompt @($board, '第 1 版', '#4 Claude') '投票轮'
Check ($r.canClose -and $r.outcome -eq '全票同意' -and $r.round -eq 2 -and $r.limit -eq 3) "三票同意应该能收 $r"
$votes = @(Lines $t | Where-Object kind -eq '票')
Check ($votes.Count -eq 3 -and $votes[0].who -eq 'Claude' -and ($votes.vote | Select-Object -Unique) -eq '同意') '票数或前台自动票不对'
Check (($votes | Where-Object who -eq 'agy').gist -eq '同意' -and ($votes | Where-Object who -eq 'Codex').gist -eq '没问题') '票的一句话结论不对'

$note = "等等，海外用户呢？`n他们没有「手机号」"
Aside $t $note
Aside $t '还有老人机'
Refuse $t @{action='close'} '用户刚插了话'
$r = Talk $t @{action='round'; say='海外走邮箱'}
Has (Call $t 'codex-3').prompt @("用户：$note", '用户：还有老人机', '用户刚插了话（#8、#9），先回应') '插话后的下一轮'
Lacks (Call $t 'codex-3').prompt @('你：等等', '海外走邮箱') '插话后的下一轮'
Check ($r.limit -eq 4) "两轮之间插几句只加一轮，实际上限 $($r.limit)"
Check ($r.new[0].text -ceq $note -and $r.new[0].who -eq '你') '两次动作之间的插话没有交给前台'
Check (!$r.canClose) '旧票作废：插话回应过了，也要重新投票才能收'
Refuse $t @{action='close'} '旧票作废'
$r = Talk $t @{action='vote'; board="$board`n3. 海外走邮箱"}
Has (Call $t 'agy-4').prompt @('第 2 版', '海外走邮箱') '第二次投票'
Check ($r.canClose -and $r.round -eq 4) "重新投过应该能收 $r"
$r = Talk $t @{action='close'}
Check ($r.outcome -eq '全票同意' -and !$r.dissent.Count) "收场结果不对 $r"
'@

$cases['动作跑到一半的插话出现在这次返回里，下一轮先回应；say 原样写入；用户叫停随时能收'] = @'
$t = New-Lab @{codex=@(@{has='现在投票'; say=$yes}); agy=@(@{n=2; gate='放行'}, @{has='现在投票'; say=$yes})}
$null = Talk $t (Opening $t)
$run = Start-Talk $t @{action='round'; say='前台二轮'}
Await { (Calls $t 'agy') -eq 2 -and @(Lines $t).who -contains 'Codex' -and @(Lines $t).Count -ge 5 } 'agy 正在写'
Aside $t '中途插话-芦苇'
Release $t '放行'
$r = Stop-Talk $run
Check (@($r.new | Where-Object kind -eq '插话').text -eq '中途插话-芦苇') "中途的插话没有返回 $($r.new.text)"
Check ($r.limit -eq 4 -and $r.round -eq 2 -and !$r.canClose -and $r.next -match '插了话') "中途插话后的上限或提示不对 $r"
Lacks (Call $t 'agy-2').prompt @('芦苇') '已经发出去的这一轮'
$r = Talk $t @{action='vote'; board='1. 不换'}
Has (Call $t 'codex-3').prompt @('用户：中途插话-芦苇', '先回应') '下一轮'
Check ($r.canClose -and $r.limit -eq 4) "投票轮也算回应过插话 $r"
$text = "主窗口说的-麦田`n第二行"
$r = Talk $t @{action='say'; text=$text}
Check ($r.new.Count -eq 1 -and $r.new[0].kind -eq '插话' -and $r.new[0].who -eq '你' -and $r.new[0].text -ceq $text) "say 没有原样写入 $($r.new)"
Check ((Calls $t 'codex') -eq 3) 'say 不应启动别家'
Refuse $t @{action='close'; decision='我定了'} '用户刚插了话'
$r = Talk $t @{action='close'; stopped=$true}
Check ($r.outcome -eq '用户叫停' -and $r.limit -eq 5 -and (State $t).closed) "叫停应该能收，插话应让上限加 1 $r"
'@

$cases['二比一第一次不能收，重投后可收，反对原话一字不改，加轮只有一次'] = @'
$no = "会失败：「换号」的人登不上`r`n改法：留密码`n`n投票：不同意"
$t = New-Lab @{codex=@(@{n=2; say=$no}, @{n=3; say="还是会失败`n投票：不同意"}); agy=@(@{has='现在投票'; say=$yes})}
$null = Talk $t (Opening $t)
$r = Talk $t @{action='vote'; board='1. 换'}
Check (!$r.canClose -and $r.limit -eq 4 -and $r.next -match '过半') "第一次二比一不能收 $r"
Refuse $t @{action='close'; decision='我定了'} '还不能收'
$r = Talk $t @{action='vote'; board='1. 换，留密码'}
Has (Call $t 'agy-3').prompt @("Codex：$no", '第 2 版') '重投'
Check ($r.canClose -and $r.outcome -eq '多数同意' -and $r.limit -eq 4 -and $r.round -eq 3) "重投后二比一应该能收 $r"
$r = Talk $t @{action='close'}
Check ($r.outcome -eq '多数同意' -and $r.dissent.Count -eq 1 -and $r.dissent[0].who -eq 'Codex' -and $r.dissent[0].text -ceq "还是会失败`n投票：不同意") "反对者原文不对 $($r.dissent)"
Check ($r.rounds -eq 3 -and $r.messages -eq @(Lines $t).Count) '轮数或条数不对'
'@

$cases['一比二不能收，到上限带拍板理由才能收'] = @'
$t = New-Lab @{codex=@(@{has='现在投票'; say="反对一`n投票：不同意"}); agy=@(@{has='现在投票'; say="反对二`n投票：不同意"})}
$null = Talk $t (Opening $t)
$r = Talk $t @{action='vote'; board='1. 换'}
Check (!$r.canClose -and $r.limit -eq 4) "一比二 $r"
$r = Talk $t @{action='vote'; board='2. 换'}
Refuse $t @{action='close'; decision='我定了'} '没过半'
$r = Talk $t @{action='vote'; board='3. 换'}
Check (!$r.canClose -and $r.round -eq 4 -and $r.limit -eq 4 -and $r.next -match '拍板理由') "到上限 $r"
Refuse $t @{action='vote'; board='4. 换'} '聊满 4 轮'
Refuse $t @{action='close'} '拍板理由'
$r = Talk $t @{action='close'; decision='客服已经扛不住'}
Check ($r.outcome -eq '没谈拢，前台拍板' -and $r.dissent.Count -eq 2 -and $r.dissent.text -ccontains "反对一`n投票：不同意" -and $r.dissent.text -ccontains "反对二`n投票：不同意") "只收最近一次的反对原话 $($r.dissent)"
'@

$cases['没写投票行会在同一会话里追问一次，仍没有算缺席；有多行时认最后一行'] = @'
$t = New-Lab @{
    codex=@(@{n=2; say='我倾向反对，因为会丢单'}, @{n=3; say='**投票: 不同意**'}, @{n=4; say="投票：同意`n等下，我改主意`n投票：不同意"})
    agy=@(@{n=2; say='再想想'}, @{n=3; say='投票：同意，但要先补测试'}, @{has='现在投票'; say=$yes})
}
$null = Talk $t (Opening $t)
$r = Talk $t @{action='vote'; board='1. 换'}
$ask = Call $t 'codex-3'
Check ((Calls $t 'codex') -eq 3 -and (Calls $t 'agy') -eq 3 -and $ask.session -eq 'codex-s1') '应该在同一会话里各追问一次'
Has $ask.prompt @('没写投票行') '追问'
Lacks $ask.prompt @('1. 换') '追问'
$vote = $r.new | Where-Object { $_.kind -eq '票' -and $_.who -eq 'Codex' }
Check ($vote.vote -eq '不同意' -and $vote.text.StartsWith('我倾向反对，因为会丢单')) "追问来的票不对 $vote"
Check ($r.ok -and $r.absent.Count -eq 1 -and $r.absent[0].worker -eq 'agy' -and !($r.new | Where-Object { $_.kind -eq '票' -and $_.who -eq 'agy' })) "带条件的同意不能算票，应算缺席 $($r.absent)"
Check (($r.new | Where-Object kind -eq '资料').text.Contains('再想想')) '缺席者说过的话丢了'
Check (!$r.canClose -and $r.limit -eq 4) "一票同意 $r"
$r = Talk $t @{action='vote'; board='2. 换'}
Check (($r.new | Where-Object { $_.kind -eq '票' -and $_.who -eq 'Codex' }).vote -eq '不同意') '应该认最后一行'
Check ($r.canClose -and $r.outcome -eq '多数同意') "重投后二比一 $r"
Check-Calls $t
'@

$cases['第一轮就失败的，下一轮补发开场和全部记录；投票时有人缺席不会让票作废'] = @'
$t = New-Lab @{codex=@(@{n=1; exit=7}, @{has='现在投票'; say=$yes}); agy=@(@{n=1; say="agy 首条-白桦`n第二行"}, @{n=2; say='agy 二轮'}, @{n=3; exit=9})}
$open = Opening $t @{facts=@('日活 3 万')}
$r = Talk $t $open
Check ($r.ok -and $r.absent[0].worker -eq 'codex' -and $r.absent[0].reason -match '7') "缺席没有报告 $($r.absent)"
$line = $r.new | Where-Object kind -eq '资料'
Check ($line.who -eq '资料' -and $line.gist -match '^Codex 这轮没说话：') "缺席没有写进记录 $line"
$r = Talk $t @{action='round'; say='前台二轮-银杏'}
$call = Call $t 'codex-2'
Has $call.prompt @($open.topic, '日活 3 万', '群规', '#1 Claude：前台首条-红枫', "agy：agy 首条-白桦`n第二行") '补发'
Lacks $call.prompt @('银杏', '暂时看不到') '补发'
Check ($call.session -eq '' -and !$r.absent.Count) '没有会话号时应该新开'
$r = Talk $t @{action='vote'; board='1. 换'}
Check ((Call $t 'codex-3').session -eq 'codex-s2') '补上之后应接着新会话'
Lacks (Call $t 'codex-3').prompt @('群规', '白桦') '补上之后'
Check ($r.absent[0].worker -eq 'agy' -and $r.round -eq 3 -and $r.limit -eq 3) "投票轮缺席 $r"
Check ($r.canClose -and $r.outcome -eq '多数同意') "到上限时两票同意、一家缺席应该能收 $r"
'@

$cases['没投上票不等于反对：没人反对且过半就能收，两家都没投上也不加轮'] = @'
$t = New-Lab @{codex=@(@{n=2; say=$yes}, @{has='现在投票'; exit=7}); agy=@(@{has='现在投票'; exit=7})}
$null = Talk $t (Opening $t)
$r = Talk $t @{action='vote'; board='1. 换'}
Check ($r.canClose -and $r.limit -eq 3 -and $r.outcome -eq '多数同意' -and $r.next -match '没投上票') "两票同意、没人反对应该能收 $r"
$r = Talk $t @{action='vote'; board='1. 换'}
Check (!$r.canClose -and $r.limit -eq 3) "两家都没投上票，不能收也不加轮 $r"
Refuse $t @{action='close'} '还不能收'
$r = Talk $t @{action='close'; decision='两家都掉线，先按现状走'}
Check ($r.outcome -eq '没谈拢，前台拍板' -and $r.conclusion -eq '两家都掉线，先按现状走') "聊满后应能拍板 $r"
'@

$cases['每个反对的人都要得到回应：原样重投被拒，第一次反对的不管在第几轮都不能马上收'] = @'
$no = "会丢单`n`n投票：不同意"
$t = New-Lab @{codex=@(@{has='现在投票'; say=$yes}); agy=@(@{n=2; exit=7}, @{n=3; say=$no}, @{n=4; say=$no})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='vote'; board='1. 换'}
$r = Talk $t @{action='vote'; board='1. 换'}
Check (!$r.canClose -and $r.limit -eq 4 -and $r.next -match '先回应') "第一次反对就被放过去了 $r"
Refuse $t @{action='vote'; board='1. 换'} 'agy 反对过'
$r = Talk $t @{action='vote'; board='1. 换'; say='不会丢单，旧号保留三个月-芦苇'}
Has (Call $t 'agy-4').prompt @('芦苇') '重投'
Check ($r.canClose -and $r.outcome -eq '多数同意') "回应过仍反对，过半应该能收 $r"
# 别家掉线的说明不是前台的回应。
$t = New-Lab @{codex=@(@{n=2; say=$no}); agy=@(@{n=2; say=$yes}, @{n=3; exit=7})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='vote'; board='1. 换'}
$null = Talk $t @{action='round'}
Refuse $t @{action='vote'; board='1. 换'} 'Codex 反对过'
# 最后一轮才换人反对，也要给他一轮。之后谁再反对都不再加轮，总会散会。
$t = New-Lab @{codex=@(@{n=3; say=$no}, @{n=4; say=$yes}, @{n=5; say=$no}); agy=@(@{n=3; say=$yes}, @{n=4; say=$no}, @{n=5; say=$yes})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='round'}
$null = Talk $t @{action='vote'; board='1. 换'}
$r = Talk $t @{action='vote'; board='1. 换，留旧号'}
Check (!$r.canClose -and $r.round -eq 4 -and $r.limit -eq 5) "最后一轮首次反对被放过去了 $r"
$r = Talk $t @{action='vote'; board='1. 换，留旧号三个月'}
Check ($r.canClose -and $r.round -eq 5 -and $r.limit -eq 5 -and $r.outcome -eq '多数同意') "两人都回应过了应该能收 $r"
'@

$cases['只认自己写在最后一行的票：引用别人的同意不算；两次没写投票行的原话都留着'] = @'
$t = New-Lab @{codex=@(@{n=2; say="> 投票：同意`n`n我反对，这样会丢单-胡杨"}, @{n=3; say='不同意，请保留密码-银杏'}, @{n=4; say="投票：同意`n`n上面是引用，我反对"}, @{n=5; say='投票：不同意'}); agy=@(@{has='现在投票'; say=$yes})}
$null = Talk $t (Opening $t)
$r = Talk $t @{action='vote'; board='1. 换'}
Check ($r.absent[0].worker -eq 'codex' -and @($r.new | Where-Object kind -eq '票').Count -eq 2) "引用的票被当真了 $($r.new.vote)"
Has ($r.new | Where-Object kind -eq '资料').text @('会丢单-胡杨', '保留密码-银杏') '没投上票的原话'
$r = Talk $t @{action='vote'; board='1. 换'}
Check (($r.new | Where-Object { $_.kind -eq '票' -and $_.who -eq 'Codex' }).vote -eq '不同意') '追问后的票没有认'
Has (Call $t 'agy-3').prompt @('保留密码-银杏') '下一轮'
'@

$cases['收场的结论就是投票那一版；收场和插话同时来，只有一个能成'] = @'
$t = New-Lab @{codex=@(@{has='现在投票'; say=$yes}); agy=@(@{has='现在投票'; say=$yes})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='vote'; board="1. 保留密码登录`n2. 加验证码"}
Refuse $t @{action='close'; conclusion='取消密码登录'} '不用填 conclusion'
# 占住状态文件，让收场卡在落盘那一步，这时用户从主窗口插话。
$hold = [IO.File]::Open("$($t.room)/状态.json", 'Open', 'Read', 'Read')
$close = Start-Talk $t @{action='close'}
Await { Test-Path -LiteralPath "$($t.room)/状态.tmp" } '收场开始落盘'
$say = Start-Talk $t @{action='say'; text='等一下'}
Start-Sleep -Milliseconds 1200
$hold.Dispose()
$r = Stop-Talk $close
$say.process.WaitForExit()
Check ($r.outcome -eq '全票同意' -and $r.conclusion -ceq "1. 保留密码登录`n2. 加验证码" -and (State $t).conclusion -ceq $r.conclusion) "结论不是投票那一版 $r"
Check ($say.process.ExitCode -and $say.err.Result -match '已经收场' -and !(Lines $t | Where-Object kind -eq '插话')) "收场后还收下了插话 $($say.out.Result)"
'@

$cases['收场后存一份好读的记录：原话全在、格式不串，作废的反对不挂在开头，写不成也不影响收场'] = @'
$no = "不同意 #4 Claude：会丢单`n`n``````js`n没写完的代码块`n# 不是标题`n`n投票：不同意"
$t = New-Lab @{codex=@(@{n=1; say="Codex 首条`r`n第二行"}, @{n=2; say=$no}, @{n=3; say=$no}); agy=@(@{n=2; say=$yes}, @{n=3; exit=7})}
$null = Talk $t (Opening $t @{facts=@('日活 3 万'); decided=@('不做微信登录')})
$null = Talk $t @{action='vote'; board='1. 换'}
$null = Talk $t @{action='vote'; board='1. 换，留旧号'}
$null = Talk $t @{action='say'; text='预算五百'}
Refuse $t @{action='close'} '用户刚插了话'
Check (!(Test-Path -LiteralPath "$($t.room)/讨论记录.md")) '没收成场不该有记录文件'
$r = Talk $t @{action='close'; stopped=$true}
Check ($r.markdown -ceq [IO.Path]::GetFullPath("$($t.room)/讨论记录.md") -and !(Test-Path -LiteralPath "$($r.markdown).tmp")) "没给出完整路径 $($r.markdown)"
$text = [IO.File]::ReadAllText($r.markdown)
Has $text @('已叫停，未形成结论', '> 日活 3 万', '> 不做微信登录', "> Codex 首条`n> 第二行", '> # 不是标题', '提出结论第 2 版', '用户 · ', '> 预算五百') '记录'
Check ($text -match '### #[23] Codex · \d\d:\d\d:\d\d\n') '每条要有编号、发言人和时间'
Check ($text -match '票已作废。当时的反对见 #1[01]。') '作废的反对没有指路'
Lacks $text @('## 没同意的', '## 没投上票的') '作废的票'
foreach ($line in Lines $t) { foreach ($row in ([string]($line.text ? $line.text : $line.gist)).Trim() -split '\r?\n') { Check $text.Contains("> $row".TrimEnd()) "漏了 #$($line.n) 的「$row」" } }
Check (@($text -split "`n" | Where-Object { $_ -match '^(```|# )' }).Count -eq 1) '原话里的代码块或标题漏到了外面'
# 票有效时，反对和没投上票的放在开头。
$t = New-Lab @{codex=@(@{n=2; say=$no}, @{n=3; say=$no}); agy=@(@{n=2; say=$yes}, @{n=3; say=$yes})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='vote'; board='1. 换'}
$null = Talk $t @{action='vote'; board='1. 换，留旧号'}
$r = Talk $t @{action='close'}
$text = [IO.File]::ReadAllText($r.markdown)
Has $text @('多数同意。聊了 3 轮', "## 结论`n`n> 1. 换，留旧号") '结论'
Check ($text -match '## 没同意的\n\n#1[01] Codex\n\n> 不同意 #4 Claude') '有效的反对没放在开头'
# 占住文件名，写不成也照样收场。
$t = New-Lab @{codex=@(@{has='现在投票'; say=$yes}); agy=@(@{has='现在投票'; exit=7})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='vote'; board='1. 换'}
[void][IO.Directory]::CreateDirectory("$($t.room)/讨论记录.md/占位")
$r = Talk $t @{action='close'}
Check ($r.ok -and $r.outcome -eq '多数同意' -and (State $t).closed -and !$r.markdown -and $r.warning -match '没写成') "写不成时影响了收场 $r"
'@

$cases['助手自己起的辅助进程：超时一起收掉，正常答完不去动它'] = @'
# 辅助进程脱离了父进程，光杀进程树找不到它。
$t = New-Lab @{claude=@(@{n=1; exit=7; helper='占着输出'}); codex=@(@{n=1; sleep=60; helper='脱离'}); agy=@(@{n=1; helper='脱离'})}
$r = Talk $t (Opening $t @{lead='dsh'; timeoutSeconds=8})
Check (($r.absent.worker | Sort-Object) -join ',' -eq 'claude,codex') "应该超时 $($r.absent)"
$ids = @{}
foreach ($who in 'claude','codex','agy') { $ids[$who] = [int][IO.File]::ReadAllText("$($t.dir)/调用/$who.helper") }
try {
    foreach ($who in 'claude','codex') { Await { !(Get-Process -Id $ids[$who] -ErrorAction SilentlyContinue) } "$who 超时后辅助进程退出" }
    Check (Get-Process -Id $ids.agy -ErrorAction SilentlyContinue) '正常答完的，辅助进程不该被动'
} finally { Stop-Process -Id $ids.agy -Force -ErrorAction SilentlyContinue }
'@

$cases['用户插话后别家一直掉线，聊满后前台能拍板收场'] = @'
$t = New-Lab @{codex=@(@{n=1; say='首条'}, @{exit=7}); agy=@(@{n=1; say='首条'}, @{exit=7})}
$null = Talk $t (Opening $t)
$null = Talk $t @{action='say'; text='预算只有五百'}
foreach ($i in 2..4) { $r = Talk $t @{action='round'; say="前台第 $i 轮"} }
Check (!$r.ok -and $r.round -eq 4 -and $r.limit -eq 4) "轮数不对 $r"
Refuse $t @{action='close'} '拍板'
$r = Talk $t @{action='close'; decision='按五百预算先做最小版'}
Check ($r.outcome -eq '没谈拢，前台拍板') "掉线后收不了场 $r"
'@

$cases['原话像时间也不变；记录末行写坏了能接着写；相对路径按当前目录算'] = @'
$t = New-Lab @{}
$plan = Opening $t
$plan.project = '项目 甲'
$file = "$($t.dir)/开.json"
[IO.File]::WriteAllText($file, ($plan | ConvertTo-Json))
$info = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh'))
$info.UseShellExecute = $false
$info.CreateNoWindow = $info.RedirectStandardOutput = $info.RedirectStandardInput = $true
$info.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
$info.Environment['PATH'] = "$($t.dir)/工具"
$info.Environment['LJS_COLLAB_WORKER'] = ''
# 在同一个 PowerShell 里换过目录，进程自己的当前目录不会跟着变。
foreach ($a in '-NoProfile','-Command',"Set-Location -LiteralPath '$($t.dir)'; & './程序/讨论.ps1' -Root './记录' -Plan '$file'") { $info.ArgumentList.Add($a) }
$p = [Diagnostics.Process]::Start($info)
$p.StandardInput.Close()
$t.room = ($p.StandardOutput.ReadToEnd() | ConvertFrom-Json).room
Check ($t.room -and $t.room.StartsWith([IO.Path]::GetFullPath($t.root))) "相对的记录目录不对 $($t.room)"
Check-Calls $t
# 别的程序短暂占住记录时，等它放开再写，不能丢。
$hold = [IO.File]::Open("$($t.room)/记录.jsonl", 'Open', 'Read', 'Read')
$say = Start-Talk $t @{action='say'; text='占用时说的'}
Start-Sleep -Milliseconds 1500
$hold.Dispose()
Check ((Stop-Talk $say).new[0].n -eq 4) '记录被占住时丢了话'
$time = '2026-12-22T02:14:26.000Z'
[IO.File]::AppendAllText("$($t.room)/记录.jsonl", '{"n":5,"kind":"正文","te')
$null = Talk $t @{action='say'; text=$time}
Aside $t $time
$rows = [IO.File]::ReadAllLines("$($t.room)/记录.jsonl")
Check ($rows.Count -eq 6 -and $rows[4].Contains($time) -and $rows[5].Contains('"n":6')) "末行写坏后没接好 $($rows[4..9])"
$null = Talk $t @{action='round'}
Has (Call $t 'codex-2').prompt @("#5 用户：$time", "#6 用户：$time") '像时间的原话'
$t = New-Lab @{claude=@(@{n=1; say=$time}); agy=@(@{n=1; say=$time})}
$r = Talk $t (Opening $t @{lead='codex'})
Check (@(Lines $t | Select-Object -Skip 1).Count -eq 2 -and [regex]::Matches([IO.File]::ReadAllText("$($t.room)/记录.jsonl"), [regex]::Escape($time)).Count -eq 4) '三家答复里像时间的话变了'
'@

$cases['一家超时不影响另一家，漏看的下一轮补上，会话接着用'] = @'
$t = New-Lab @{codex=@(@{n=1; say='Codex 首条-青松'}, @{n=2; say='Codex 二轮-胡杨'}); agy=@(@{n=2; sleep=60})}
$null = Talk $t (Opening $t @{timeoutSeconds=9})
$r = Talk $t @{action='round'; say='前台二轮-银杏'}
Check ($r.ok -and $r.absent[0].worker -eq 'agy' -and $r.absent[0].reason -match '超时') "超时没有报告 $($r.absent)"
Check ($r.new.text -ccontains 'Codex 二轮-胡杨') '另一家的话丢了'
Check (!(State $t).running.PSObject.Properties.Name) '结束后还显示有人在写'
$r = Talk $t @{action='round'}
$call = Call $t 'agy-3'
Has $call.prompt @('红枫', '青松', '银杏', '胡杨') '超时后补发'
Lacks $call.prompt @('群规') '超时后补发'
Check ($call.session -eq 'agy-s1' -and !$r.absent.Count) '超时后应该接着原来的会话'
Lacks (Call $t 'codex-3').prompt @('红枫', '青松', '胡杨') '没缺席的那家'
'@

$cases['续接失败后新开会话并补发全部，之后用新会话号'] = @'
$t = New-Lab @{codex=@(@{n=1; say='Codex 首条-青松'}, @{n=2; exit=9}); agy=@(@{n=1; say='agy 首条-白桦'})}
$open = Opening $t
$null = Talk $t $open
$r = Talk $t @{action='round'; say='前台二轮-银杏'}
Check ((Call $t 'codex-2').session -eq 'codex-s1' -and $r.absent[0].worker -eq 'codex') "续接失败没有报告 $($r.absent)"
$null = Talk $t @{action='round'}
$call = Call $t 'codex-3'
Check ($call.session -eq '') '续接失败后还在用坏掉的会话'
Has $call.prompt @($open.topic, '群规', '红枫', 'Codex：Codex 首条-青松', '白桦', '银杏') '重新开场'
$null = Talk $t @{action='say'; text='再聊聊'}
$null = Talk $t @{action='round'}
$call = Call $t 'codex-4'
Check ($call.session -eq 'codex-s3') "新会话号没有存下来 $($call.session)"
Lacks $call.prompt @('群规', '青松') '新会话的下一轮'
Check-Calls $t
'@

$cases['别家全部缺席时返回 ok:false，之后还能接着聊'] = @'
$t = New-Lab @{codex=@(@{n=1; exit=7}); agy=@(@{n=1; exit=7})}
$r = Talk $t (Opening $t)
Check (!$r.ok -and $r.absent.Count -eq 2 -and $r.new[0].text -match '红枫' -and $r.next -match '都没说话') "全部缺席 $r"
$r = Talk $t @{action='round'}
Has (Call $t 'agy-2').prompt @('群规', '红枫') '全部缺席后的下一轮'
Check ($r.ok -and $r.round -eq 2) "全部缺席后没能继续 $r"
'@

$cases['第二家启动不了就算缺席；启动后出错会明确报错，已启动的都收掉，之后还能接着聊'] = @'
$t = New-Lab @{codex=@(@{n=1; say='Codex 首条-青松'}, @{n=3; gate='放行'}); agy=@(@{n=2; gate='放行'})}
$tool = "$($t.dir)/工具/agy.ps1"
[IO.File]::Move($tool, "$tool.bak")
$r = Talk $t (Opening $t)
Check ($r.ok -and $r.absent.Count -eq 1 -and $r.absent[0].worker -eq 'agy' -and $r.absent[0].reason -match '启动不了' -and $r.new.text -ccontains 'Codex 首条-青松') "第二家启动失败 $($r.absent)"
Check (!(Get-Process -Id (Call $t 'codex-1').process -ErrorAction Ignore)) '第二家启动失败后，第一家还留着进程'
[IO.File]::Move("$tool.bak", $tool)
$r = Talk $t @{action='round'}
Check (!$r.absent.Count) "命令行恢复后应该照常 $($r.absent)"
# 一直占住状态文件，让程序在两家都启动之后、开始收回之前出错。
$hold = [IO.File]::Open("$($t.room)/状态.json", 'Open', 'Read', 'Read')
try {
    $run = Start-Talk $t @{action='round'; say='没发出去'}
    Await { $script:left = @(Get-Process pwsh | Where-Object { $_.Parent.Id -eq $run.process.Id }).Id; $script:left.Count -eq 2 } '两家启动'
    $run.process.WaitForExit()
    # 留下的进程会攥着主程序的输出，先读报错就会等到它们自己退出，所以先查进程。
    Check (!(Get-Process -Id $script:left -ErrorAction Ignore)) '出错后还留着已启动的进程'
    Check ($run.process.ExitCode -and $run.err.Result -match '状态文件一直被占用') "应该明确报错 $($run.err.Result)"
} finally { $hold.Dispose() }
Release $t '放行'
$r = Talk $t @{action='round'}
Check ($r.ok -and $r.round -eq 3 -and !$r.absent.Count) "出错后没能继续 $r"
'@

$cases['同一个群同时只许一个动作；程序被杀后锁自动释放，状态和前台的话都不丢'] = @'
$t = New-Lab @{codex=@(@{n=1; gate='放行'}, @{n=3; gate='放行'}); agy=@(@{n=1; gate='放行'}, @{n=3; gate='放行'})}
# 第一轮跑到一半被杀。只杀主进程，替身要跟着退出，否则会和下一轮抢同一个会话。
$run = Start-Talk $t (Opening $t)
Await { (Calls $t 'codex') -and (Calls $t 'agy') } '第一轮启动'
$t.room = (Get-ChildItem -LiteralPath $t.root -Directory).FullName
$run.process.Kill()
$run.process.WaitForExit()
foreach ($who in 'codex-1','agy-1') { $id = (Call $t $who).process; Await { !(Get-Process -Id $id -ErrorAction SilentlyContinue) } "$who 跟着退出" }
$r = Talk $t @{action='round'; say='前台二轮-银杏'}
Has (Call $t 'codex-2').prompt @('#1 Claude：前台首条-红枫', '群规') '第一轮被杀后'
Check ($r.ok -and $r.round -eq 1 -and @(Lines $t | Where-Object text -match '红枫').Count -eq 1) "第一轮被杀后没能继续 $r"
$run = Start-Talk $t @{action='round'; say='前台三轮-胡杨'}
Await { (Calls $t 'codex') -eq 3 -and (Calls $t 'agy') -eq 3 -and @(Lines $t).text -contains '前台三轮-胡杨' } '第二轮启动'
foreach ($plan in @{action='round'}, @{action='close'; stopped=$true}) { Refuse $t $plan '还有一个动作在跑' }
# 用户在主窗口说的话不用等这一轮跑完。
$r = Talk $t @{action='say'; text='抢着说-木棉'}
Check ($r.ok -and $r.new[0].text -ceq '抢着说-木棉') "一轮在跑时插不了话 $r"
Check ((State $t).running.codex -and (State $t).running.agy) '正在写的人没有写进状态'
$run.process.Kill()
$run.process.WaitForExit()
$r = Talk $t @{action='round'}
Check ($r.ok -and $r.round -eq 2 -and $r.new.text -ccontains '前台三轮-胡杨') "被杀后没能继续 $r"
Check ((Call $t 'codex-4').session -eq 'codex-s2') '被杀后会话号丢了'
Has (Call $t 'codex-4').prompt @('胡杨', '用户：抢着说-木棉', '先回应') '被杀后的下一轮'
Release $t '放行'
'@

$cases['后台助手不许开群；旁听不存在或抛错时讨论照常；不合规的说明直接拒绝'] = @'
$t = New-Lab @{} ''
Refuse $t (Opening $t) '后台助手不能' 'codex'
Check (!(Get-ChildItem -LiteralPath $t.root)) '被拒后不该留下讨论文件夹'
$open = Opening $t
$open.Remove('pane')
$r = Talk $t $open
Check ($r.ok -and $r.pane -match '^没打开' -and $r.new.Count -eq 3) "没有旁听程序时 $r"
$bad = New-Lab @{} "throw '窗格坏了'"
$open = Opening $bad
$open.Remove('pane')
$r = Talk $bad $open
Check ($r.ok -and $r.pane -match '窗格坏了' -and $r.new.Count -eq 3) "旁听抛错时 $r"
$good = New-Lab @{}
$r = Talk $good (Opening $good)
Check ('pane' -notin $r.PSObject.Properties.Name -and !(Test-Path -LiteralPath "$($good.dir)/调用/旁听.txt")) 'pane 为 false 时不该打开旁听'
$r = Talk $good @{action='pane'}
Check ($r.pane -eq '已在右边打开' -and !$r.new.Count -and (Calls $good 'codex') -eq 1) "重新打开旁听 $r"
Refuse $good @{action='vote'} '缺少 board'
Refuse $good @{action='say'; text='  '} '缺少 text'
Refuse $good @{action='round'; room="$($good.root)/没有"} '找不到这个讨论'
Refuse $good @{action='chat'} 'action 只能是'
$n = @(Get-ChildItem -LiteralPath $good.root).Count
$good.room = ''
foreach ($case in @(
    @(@{lead='gemini'}, '未知的主助手'), @(@{project="$($good.dir)/没有"}, '找不到项目文件夹'), @(@{say=''}, '缺少 say'),
    @(@{workers=@('claude','codex')}, '不应调用自身'), @(@{timeoutSeconds=0}, '超时秒数'), @(@{efforts=@{codex='很高'}}, '推理等级')
)) { Refuse $good (Opening $good $case[0]) $case[1] }
Check (@(Get-ChildItem -LiteralPath $good.root).Count -eq $n) '说明不合规时不该建讨论文件夹'
'@

$cases['Codex 或 agy 当前台时成员对，三人要两票'] = @'
foreach ($pair in @('codex', 'claude,agy', 'Codex'), @('agy', 'claude,codex', 'agy')) {
    $lead, $rest, $label = $pair
    $w1, $w2 = $rest -split ','
    $t = New-Lab @{$w1=@(@{has='现在投票'; say=$yes}); $w2=@(@{has='现在投票'; say=$yes})}
    $r = Talk $t (Opening $t @{lead=$lead})
    Check (((State $t).members -join ',') -eq "$lead,$rest" -and $r.new[0].who -eq $label) "$lead 当前台时成员不对"
    Check (!(Calls $t $lead) -and (Calls $t $w1) -eq 1 -and (Calls $t $w2) -eq 1) "$lead 当前台时叫错了人"
    $r = Talk $t @{action='vote'; board='1. 换'}
    Check ($r.outcome -eq '全票同意' -and @($r.new | Where-Object kind -eq '票').Count -eq 3) "$lead 当前台时 $r"
    Check-Calls $t
}
'@

$cases['DSH 当前台时共四人，两票不够，要三票'] = @'
$against = "会失败`n投票：不同意"
$t = New-Lab @{claude=@(@{has='现在投票'; say=$yes}); codex=@(@{n=2; say=$against}, @{has='现在投票'; say=$yes}); agy=@(@{has='现在投票'; say=$against})}
$r = Talk $t (Opening $t @{lead='dsh'})
Check (((State $t).members -join ',') -eq 'dsh,claude,codex,agy' -and $r.new[0].who -eq 'DSH' -and $r.new.Count -eq 4) "四人成员不对 $r"
Has (Call $t 'claude-1').prompt @('4 人群聊', 'DSH、Claude、Codex、agy') '四人开场'
$r = Talk $t @{action='vote'; board='1. 换'}
Check (!$r.canClose -and $r.next -match '没过半') "四人里两票不算过半 $r"
$r = Talk $t @{action='vote'; board='2. 换'}
Check ($r.canClose -and $r.outcome -eq '多数同意') "四人里三票应该过半 $r"
Check-Calls $t
'@

$cases['旁听一直在读状态时也写得进去，读到的都是完整内容；说明也能从标准输入给'] = @'
$t = New-Lab @{}
$plan = Opening $t
$plan.workers = @('codex')
$run = Start-Talk $t $plan '' -Pipe
Await { $t.room = (Get-ChildItem -LiteralPath $t.root -Directory | Select-Object -First 1).FullName; $t.room -and (Test-Path -LiteralPath "$($t.room)/状态.json") } '建群'
$reads = 0
while (!$run.process.HasExited) {
    try { $text = [IO.File]::ReadAllText("$($t.room)/状态.json") } catch [IO.IOException], [UnauthorizedAccessException] { continue }
    Check ((ConvertFrom-Json $text).topic -eq $plan.topic) "读到半截状态 $text"
    $reads++
}
$r = Stop-Talk $run
Check ($reads -gt 20 -and $r.ok -and $r.round -eq 1) "边读边写 $reads 次 $r"
Check ((State $t).members.Count -eq 2 -and !(Calls $t 'agy')) '只点一家时不该叫别人'
# 同一秒开的两个群不能落进同一个文件夹。
$u = New-Lab @{}
$v = New-Lab @{}
$u.root = $v.root
$runs = @((Start-Talk $u (Opening $u)), (Start-Talk $v (Opening $v)))
$rooms = @($runs | ForEach-Object { (Stop-Talk $_).room })
Check ($rooms[0] -ne $rooms[1] -and @(Lines $u).Count -eq 3 -and @(Lines $v).Count -eq 3) "两个群混在一起 $rooms"
'@

$runnerPath = (Resolve-Path -LiteralPath $Runner).Path
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
    $done = @($cases.GetEnumerator() | ForEach-Object -ThrottleLimit 6 -Parallel {
        $base = $using:base
        $runner = $using:runnerPath
        $one = @{name=$_.Key; error=''}
        try { . ([scriptblock]::Create($using:kit)); . ([scriptblock]::Create($_.Value)) }
        catch { $one.error = $_.Exception.Message }
        $one
    })
    foreach ($name in $cases.Keys) {
        $one = $done | Where-Object { $_.name -ceq $name }
        if ($one -and !$one.error) { Write-Host "通过  $name" } else { Write-Host "失败  $name`n      $($one ? $one.error : '没有执行')" }
    }
    $bad = @($done | Where-Object { $_.error }).Count + $cases.Count - $done.Count
    if ($bad) { throw "讨论程序有 $bad 组用例没通过，共 $($cases.Count) 组。" }
    Write-Host "通过  讨论程序 $($cases.Count) 组用例，用时 $([int]$clock.Elapsed.TotalSeconds) 秒"
} finally {
    if ($ownLab) {
        for ($i = 0; (Test-Path -LiteralPath $Lab) -and $i -lt 20; $i++) {
            Remove-Item -LiteralPath $Lab -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $Lab) { Start-Sleep -Milliseconds 250 }
        }
    }
}
