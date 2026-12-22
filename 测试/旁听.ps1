#requires -Version 7.3
# 排版和按键直接调函数，最后在一个看不见的终端里走完整流程。不碰用户的终端窗格。
param([string]$Lab, [string]$Runner = (Join-Path $PSScriptRoot '../旁听.ps1'))

$ErrorActionPreference = 'Stop'
$ownLab = !$Lab
if ($ownLab) { $Lab = [IO.Directory]::CreateTempSubdirectory('ljs-pane-test-').FullName }
# 路径里同时有中文、空格和单引号，分屏命令和写文件都得经得起。
$box = Join-Path $Lab "旁听 群'聊"
$room = Join-Path $box '讨论 甲'
[void][IO.Directory]::CreateDirectory($room)
foreach ($name in '旁听.ps1','协作公共.ps1') { Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $Runner) $name) -Destination $box }
$program = Join-Path $box '旁听.ps1'
. $program -Room $room

function Check($Ok, [string]$What) { if (!$Ok) { throw "旁听没通过：$What" } }
function Await([scriptblock]$Test, [string]$What) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (!(& $Test)) { if ($clock.Elapsed.TotalSeconds -gt 20) { throw "旁听没通过：等不到$What" }; Start-Sleep -Milliseconds 30 }
}
function Get-Plain([string]$Text) { $Text -replace '\e\[[0-?]*[ -/]*[@-~]', '' }
function Save-State([hashtable]$State) { [IO.File]::WriteAllText("$room/状态.json", ($State | ConvertTo-Json -Depth 5)) }
function Get-Ago([int]$Seconds) { [DateTimeOffset]::Now.AddSeconds(-$Seconds).ToString('o') }

# 只认旁听会用到的几个控制码的小终端。Wide 决定「…」「›」这类字占一格还是两格，两种终端都有。
function New-Screen([int]$Width, [int]$Height, [bool]$Wide) { @{w=$Width; h=$Height; wide=$Wide; rows=[Collections.Generic.List[string]]@(''); row=0; col=0; top=0} }
function Write-Screen([hashtable]$S, [string]$Text) {
    foreach ($one in [regex]::Matches($Text, '\e\[([0-?]*)([@-~])|[^\e]+') | ForEach-Object { if ($_.Groups[2].Success) { $_ } else { [Globalization.StringInfo]::GetTextElementEnumerator($_.Value) } }) {
        $code = $one.Groups ? $one.Groups[2].Value : ''
        if ($code -ceq 'A') { $S.row = [Math]::Max($S.top, $S.row - [int]$one.Groups[1].Value) }
        elseif ($code -ceq 'H') { $S.row = $S.top; $S.col = 0 }
        elseif ($code -ceq 'J') {
            switch ($one.Groups[1].Value) {
                '' { Check ($S.col -eq 0) '擦除时光标不在行首'; $S.rows.RemoveRange($S.row, $S.rows.Count - $S.row); $S.rows.Add('') }
                '2' { $at = $S.row; $S.rows.RemoveRange($S.top, $S.rows.Count - $S.top); while ($S.rows.Count -le $at) { $S.rows.Add('') } }
                '3' { $S.rows.RemoveRange(0, $S.top); $S.row -= $S.top; $S.top = 0 }
            }
        }
        elseif ($code) { continue }
        elseif ($one[0] -eq "`r" -or $one[0] -eq "`n") {
            if ($one.Contains([char]13)) { $S.col = 0 }
            if ($one.Contains([char]10)) { $S.row++ }
        } else {
            $c = [int]$one[0]
            $size = $one.Length -gt 1 -or $c -ge 0x2E80 -or $c -eq 0x2705 -or ($S.wide -and $c -ge 0x2000) ? 2 : 1
            if ($S.col + $size -gt $S.w) { $S.row++; $S.col = 0 }
            while ($S.rows.Count -le $S.row) { $S.rows.Add('') }
            $S.rows[$S.row] += $one
            $S.col += $size
        }
        while ($S.rows.Count -le $S.row) { $S.rows.Add('') }
        $S.top = [Math]::Max($S.top, $S.row - $S.h + 1)
    }
}

$envBefore = @{}
foreach ($name in 'PEBREL_PANE_ID','PEBREL_CLI') { $envBefore[$name] = [Environment]::GetEnvironmentVariable($name) }
$pty = $null
try {
    Check ((Get-Width '中文ab') -eq 6 -and (Get-Width '😀') -eq 2) '中文和表情占两格'
    Check ((@(Split-Text '中文字abc' 5) -join '|') -ceq '中文|字abc' -and (@(Split-Text "一`n`n二" 9) -join '|') -ceq '一||二') '折行位置'
    $sample = '先做一小步✅，路径 C:/a b/旁听.ps1 → 看“原文”…👨‍👩‍👧好é完'
    foreach ($w in 4..50) {
        $rows = @(Split-Text $sample $w)
        Check (($rows -join '') -ceq $sample) "宽 $w 时折行丢字"
        Check (!($rows | Where-Object { (Get-Width $_) -gt $w -and [Globalization.StringInfo]::new($_).LengthInTextElements -gt 1 })) "宽 $w 时超出边界"
        Check (($rows -join '|').Contains('👨‍👩‍👧')) "宽 $w 时拆开了一个表情"
    }
    $long = '字' * 59 + '😀'
    Check ((Get-Gist $long) -ceq $long) '正好 60 字不截'
    $cut = Get-Gist ($long + '多')
    Check ([Globalization.StringInfo]::new($cut).LengthInTextElements -eq 60 -and $cut -ceq ('字' * 59 + '…')) '超过 60 字截断'
    Write-Host '通过  中文和表情按两格折行，不丢字，一句话最多 60 字'

    $item = @{n=3; who='Codex'; kind='正文'; gist="不同意`e[2J #1"; text="不同意 #1`r`n`r`n`t理由甲"}
    Check ((Get-Plain (@(Format-Message $item $false 40) -join '|')) -ceq '#3 Codex|  不同意[2J #1|') '默认只有一句结论，控制符不能进终端'
    Check ((Get-Plain (@(Format-Message $item $true 40) -join '|')) -ceq '#3 Codex|  不同意 #1|  |      理由甲|') '看原文时显示全文'
    $vote = @{n=9; who='agy'; kind='票'; gist='并发写会丢消息'; text='全文'; vote='不同意'}
    Check ((Get-Plain (@(Format-Message $vote $false 40) -join '|')) -ceq '#9 agy 投票：不同意|  并发写会丢消息|') '投票要看得出立场'

    $v = New-View $room
    Check ((@(Get-Status $v) -join ' · ') -ceq '还没开始 · Tab 看原文 · 点这里按 Esc 关闭') '还没有状态文件'
    Save-State @{round=2; running=@{codex=(Get-Ago 42); agy=(Get-Ago 5)}; closed=$false}
    Update-View $v
    Check ((@(Get-Status $v) -join ' · ') -match '^agy 正在写，已等 [5-7] 秒 · Codex 正在写，已等 4[2-4] 秒 · Tab 看原文 · 点这里按 Esc 关闭$') '正在写'
    [IO.File]::WriteAllText("$room/状态.json", '{"round":3,"runn')
    Update-View $v
    Check ($v.state.round -eq 2) '状态写到一半时保留上次的内容'
    Save-State @{round=2; running=@{}; closed=$false}
    Update-View $v
    $v.full = $true
    Check ((@(Get-Status $v) -join ' · ') -ceq '第 2 轮说完了 · Tab 只看结论 · 点这里按 Esc 关闭') '说完了'
    $v.state = @{closed=$true; outcome='多数同意'}
    Check ((@(Get-Status $v) -join ' · ') -ceq '多数同意 · Tab 只看结论 · 点这里按 Esc 关闭' -and @(Get-Footer $v 60 20).Count -eq 1) '收场后只剩结果，没有输入行'
    $v = New-View $room
    $v.state = @{round=2; running=@{codex=(Get-Ago 42); agy=(Get-Ago 5); claude=(Get-Ago 1)}}
    foreach ($typed in '', ('打了很长一段话abc' * 12 + '末尾')) {
        $v.typed = $typed
        foreach ($w in 10..90) { foreach ($h in 3, 5, 12) {
            $rows = @(Get-Footer $v $w $h | ForEach-Object { Get-Plain $_ })
            Check ($rows.Count -lt $h -and !($rows | Where-Object { (Get-Width $_) -gt $w + 1 })) "宽 $w 高 $h 时底部放不下"
            Check (($rows -join '|').Contains($w -lt 18 ? 'Esc 关闭' : '点这里按 Esc 关闭') -and $rows[-1].EndsWith($typed ? '尾' : '› ')) "宽 $w 高 $h 时看不到关闭办法或正在打的字"
        } }
    }
    Write-Host '通过  状态行如实说谁在写，窄窗矮窗里 Esc 关闭和正在打的字都看得见'

    $v = New-View $room
    foreach ($step in @(
        @('你好😀', '你好😀'), @("`u{7F}", '你好'), @("`b", '你'), @("`u{7F}`u{7F}", ''), @("e`u{301}`u{7F}", ''),
        @("甲`e[D`e[A`eOP`ea`e[?61c乙", '甲乙'), @("`e[200~一`r`n二`t三", '甲乙一 二 三'), @("`r四`e[201~", '甲乙一 二 三 四'), @('[200~', '甲乙一 二 三 四[200~')
    )) {
        Use-Keys $v $step[0]
        Check ([string]::Equals($v.typed, $step[1]) -and !$v.quit -and !$v.full) "按键后应为 $($step[1])，实际 $($v.typed)"
    }
    Check (!(Read-ChatLines $room)) '粘贴里的换行不能提前发送'
    Use-Keys $v "`t"
    Check ($v.full -and $v.typed) 'Tab 只切换显示'
    Use-Keys $v "`t`r"
    $sent = @(Read-ChatLines $room)
    Check ($sent.Count -eq 1 -and $sent[0].kind -ceq '插话' -and $sent[0].who -ceq '你' -and $sent[0].n -eq 1 -and $sent[0].text -ceq '甲乙一 二 三 四[200~' -and !$v.typed) '回车写成一条插话'
    Use-Keys $v "  `r`r"
    Check (@(Read-ChatLines $room).Count -eq 1) '空话不发'
    $long = '很长的话' * 20
    Use-Keys $v "$long`r"
    $sent = @(Read-ChatLines $room)[1]
    Check ($sent.text -ceq $long -and $sent.gist.Length -eq 60) '长话存全文，摘要 60 字'

    # 锁文件换成文件夹，写入马上失败。
    [IO.File]::Delete("$room/记录.jsonl.lock")
    [void][IO.Directory]::CreateDirectory("$room/记录.jsonl.lock")
    Use-Keys $v "别丢我`r"
    Check ($v.typed -ceq '别丢我' -and @(Get-Status $v) -contains '没发出去，按回车再试') '写不进去时留住输入并说明'
    [IO.Directory]::Delete("$room/记录.jsonl.lock")
    Use-Keys $v "`r"
    Check (!$v.typed -and @(Read-ChatLines $room)[2].text -ceq '别丢我' -and @(Get-Status $v) -notcontains '没发出去，按回车再试') '再按回车能补发'
    Use-Keys $v '没打完'
    $v.state = @{closed=$true; outcome='全票同意'}
    Use-Keys $v "再打`r`u{7F}`t"
    Check ($v.typed -ceq '没打完' -and $v.full -and @(Get-Status $v) -contains '你最后这句没发出去' -and @(Read-ChatLines $room).Count -eq 3) '收场后不收输入，Tab 仍可用'
    Use-Keys $v "`e[200~只收到半截粘贴`e"
    Check (!$v.quit) '粘贴内容里的 Esc 不算退出'
    foreach ($key in "`e", "`u{3}", "`e`e[A") { $v.quit = $false; $v.pasting = $key.Length -eq 1; Use-Keys $v $key; Check $v.quit '退出键' }
    # 终端把一次粘贴拆成几批送来，换行单独成一批，不能当成按了回车。
    $v = New-View $room
    $had = @(Read-ChatLines $room).Count
    foreach ($part in "`e[200~第一段", '停', "`r", '第二段', "`r", "`e[201~") { if ($part -eq '停') { Start-Sleep -Milliseconds 1100 } else { Use-Keys $v $part } }
    Check (@(Read-ChatLines $room).Count -eq $had -and $v.typed -ceq '第一段 第二段 ' -and !$v.pasting) "分批粘贴提前发出去了 $($v.typed)"
    Use-Keys $v "`r"
    Check (@(Read-ChatLines $room).Count -eq $had + 1 -and !$v.typed) '粘贴后按回车要能发出去'
    Write-Host '通过  中文退格、粘贴、发送、发送失败和退出键各归各的'

    # 随机打字、来消息、切换、改窗口大小，每一步都拿屏幕和应有内容逐行比。
    foreach ($case in @(@(18, 7, $false), @(33, 10, $true), @(60, 24, $false))) {
        $dice = [Random]::new(7)
        $v = New-View $room
        $w, $h, $wide = $case
        $screen = New-Screen $w $h $wide
        Write-Screen $screen "PS C:\> 旁听`r`n"
        foreach ($turn in 1..60) {
            switch ($dice.Next(9)) {
                0 { $v.items.Add(@{n=$turn; who='Codex'; kind='正文'; gist="结论 $turn，$($sample.Substring(0, $dice.Next(5, 40)))"; text="第一行`n$sample`n`n末行"}) }
                1 { Use-Keys $v "`t" }
                2 { Use-Keys $v ("`u{7F}" * $dice.Next(9)) }
                3 { $v.state = @{round=2; running=@{codex=(Get-Ago $dice.Next(2000))}} }
                4 { $v.state = @{round=$turn} }
                5 { if ($dice.Next(3) -eq 0) { $w = $dice.Next(14, 70); $h = $dice.Next(4, 20); $screen.w = $w; $screen.h = $h; $screen.top = [Math]::Max(0, $screen.rows.Count - $h) } }
                default { $v.typed += $sample.Substring($dice.Next(20), 6) }
            }
            Write-Screen $screen (Get-Paint $v $w $h)
            $width = [Math]::Max(4, $w - 1)
            $want = @(foreach ($one in $v.items) { Format-Message $one $v.full $width }; $v.foot -split "`r`n") | ForEach-Object { (Get-Plain $_).TrimEnd() }
            $got = @($screen.rows | ForEach-Object TrimEnd)
            Check ([string]::Equals(($got -join "`n").TrimEnd(), ($want -join "`n").TrimEnd())) "宽 $w 高 $h 第 $turn 步画乱了`n$($got -join "`n")`n应为`n$($want -join "`n")"
        }
    }
    Write-Host '通过  追加、切换、改窗口大小之后，屏幕和应有内容逐行一致'

    $manual = "想看就运行：pwsh -NoProfile -File `"$program`" -Room `"$room`""
    $env:PEBREL_PANE_ID = $env:PEBREL_CLI = $null
    Check ((& $program -Room $room -Open) -ceq "没自动打开。$manual") '不在 Pebrel 里要给手动命令'
    $fake = Join-Path $box '假 pebrel.ps1'
    [IO.File]::WriteAllText($fake, @'
[IO.File]::AppendAllText("$PSScriptRoot/调用.txt", "$($args -join ' ')`n")
$mode = [IO.File]::ReadAllText("$PSScriptRoot/模式.txt")
if ($mode -eq '乱码') { '不是 JSON'; return }
if ($args[0] -eq 'pane' -and $args[1] -eq 'list') {
    if ($mode -eq '拒绝') { '{"ok":false,"error":{"code":"x","message":"runtime busy"}}'; return }
    $away = $mode -eq '在看别的' ? 'true' : 'false'
    '{"ok":true,"result":{"panes":[{"window_id":1,"pane_id":2,"tab_active":true,"pane_active":true},{"window_id":7,"pane_id":5,"tab_active":' + $away + ',"pane_active":true},{"window_id":7,"pane_id":4294967301,"tab_active":true,"pane_active":true}]}}'; return
}
if ($args[0] -eq 'pane') { '{"ok":true,"result":{}}'; return }
Copy-Item -LiteralPath $args[3] -Destination "$PSScriptRoot/步骤.json" -Force
$bad = @{'跑不起来'='v'; '光标没回来'='b'; '分不了'='r'}[$mode]
$steps = foreach ($id in 'r','v','b') {
    if ($id -eq $bad) { @{id=$id; ok=$false; error=@{message='pane is busy'}}; break }
    @{id=$id; ok=$true; action=@{window_id=7; pane_id=99}}
}
@{ok=$true; result=@{ok=!$bad; steps=@($steps)}} | ConvertTo-Json -Depth 6 -Compress
'@)
    $env:PEBREL_CLI = $fake
    $env:PEBREL_PANE_ID = '4294967301'
    function Open-Sample([string]$Mode) {
        [IO.File]::WriteAllText("$box/模式.txt", $Mode)
        [IO.File]::Delete("$box/调用.txt")
        & $program -Room $room -Open
    }
    $said = @(Open-Sample '正常')
    $sent = [IO.File]::ReadAllText("$box/步骤.json") | ConvertFrom-Json
    $here = '{"window_id":7,"pane_id":4294967301}'
    Check ($said.Count -eq 1 -and $said[0] -ceq '已在右边打开') "正常打开时返回 $said"
    Check (($sent.steps.op -join ',') -ceq 'split,run,focus' -and $sent.on_error -ceq 'stop' -and $sent.steps[0].direction -ceq 'left_right' -and
        ($sent.steps[0].target | ConvertTo-Json -Compress) -ceq $here -and ($sent.steps[2].target | ConvertTo-Json -Compress) -ceq $here -and
        $sent.steps[1].target.step -ceq $sent.steps[0].id -and $sent.steps[1].target.field -ceq 'pane_id' -and $sent.steps[1].wait -eq $false) "编排内容 $($sent | ConvertTo-Json -Depth 5 -Compress)"
    $command = $sent.steps[1].command
    Check ($command.EndsWith('; exit')) '程序退出后窗格要自己关'
    $call = [IO.File]::ReadAllLines("$box/调用.txt")[1]
    Check ($call -cmatch '^ctl orchestrate --file (.+) --timeout-ms 20000$' -and !(Test-Path -LiteralPath $Matches[1])) '临时文件用完要删'
    foreach ($mode in '拒绝','乱码','分不了','跑不起来') {
        $said = @(Open-Sample $mode)
        Check ($said.Count -eq 1 -and $said[0].StartsWith('没打开：') -and $said[0].EndsWith("。$manual")) "$mode 时返回 $said"
    }
    Check ([IO.File]::ReadAllLines("$box/调用.txt")[-1] -ceq 'pane close 99') '没跑起来时要收走空窗格'

    # 收场时要不要自己走：每行是 窗格号、假 Pebrel 的模式、还没发的字、该不该走。
    foreach ($case in @(@('5', '正常', '', $true), @('5', '在看别的', '', $false), @('5', '正常', '没发完', $false),
        @('5', '拒绝', '', $false), @('5', '乱码', '', $false), @('999', '正常', '', $false), @('', '正常', '', $true), @('', '正常', '没发完', $false))) {
        $env:PEBREL_PANE_ID = $case[0]
        [IO.File]::WriteAllText("$box/模式.txt", $case[1])
        $v = New-View $room
        $v.typed = $case[2]
        Check ((Test-Leave $v) -eq $case[3]) "收场时该不该自己关 $($case -join '，')"
    }
    $v = New-View $room
    $v.full = $true
    Check (!(Test-Leave $v)) '别的终端里正在看原文，不能自己关'
    $env:PEBREL_PANE_ID = '4294967301'
    Write-Host '通过  收场后没人在看就自己关；正在看、话没发完或查不清时留着'
    Check ((Open-Sample '光标没回来') -ceq '已在右边打开') '窗格已经打开就不能说没打开'
    Check ((Open-Sample '在看别的') -ceq '已在右边打开') '用户在别的标签页时也要能打开'
    $sent = [IO.File]::ReadAllText("$box/步骤.json") | ConvertFrom-Json
    Check (($sent.steps.op -join ',') -ceq 'split,run,focus,focus' -and ($sent.steps[2..3].target.pane_id -join ',') -ceq '4294967301,5') '用户在别的标签页时，最后要切回去'
    $env:PEBREL_CLI = Join-Path $box '没有这个.exe'
    Check ((& $program -Room $room -Open).StartsWith('没打开：')) '找不到 Pebrel 时不抛错'
    $env:PEBREL_CLI = $fake
    Check ((& $program -Room "$room/没有" -Open).StartsWith('没打开：找不到讨论记录')) '没有这个讨论时不分屏'
    Write-Host '通过  分屏步骤和路径引用正确，打不开时说原因并给手动命令'

    if (!$IsWindows) { Write-Host '跳过  完整流程只在 Windows 上跑'; return }
    # 真的 pebrel.exe 是窗口程序，按 UTF-8 输出。这种程序 PowerShell 默认不等，也容易读成乱码。
    $window = Join-Path $box 'window.exe'
    $source = 'class P { static void Main() { var b = System.Text.Encoding.UTF8.GetBytes("{\"ok\":false,\"error\":{\"message\":\"窗口程序的回应\"}}"); System.Threading.Thread.Sleep(200); System.Console.OpenStandardOutput().Write(b, 0, b.Length); } }'
    $build = "`$ProgressPreference='SilentlyContinue'; Add-Type -TypeDefinition '$source' -OutputAssembly '$($window.Replace("'", "''"))' -OutputType WindowsApplication"
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($build)))
    Check (Test-Path -LiteralPath $window) '没有编译出窗口程序替身'
    $env:PEBREL_CLI = $window
    Check ((& $program -Room $room -Open).StartsWith('没打开：窗口程序的回应。')) '要等窗口程序输出完，并按 UTF-8 读'
    Write-Host '通过  能读到窗口程序的中文回应'

    # 用系统自带的伪终端跑刚才那条分屏命令，按键编码和 Pebrel 发的一样。
    Add-Type -TypeDefinition @'
using System; using System.ComponentModel; using System.IO; using System.Runtime.InteropServices; using System.Text; using System.Threading.Tasks; using Microsoft.Win32.SafeHandles;
public sealed class LjsPty : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct Startup { public int size; public IntPtr a, b, c; public int d, e, f, g, h, i, j, flags; public short k, l; public IntPtr m, n, o, p, list; }
    [StructLayout(LayoutKind.Sequential)] struct Started { public IntPtr process, thread; public int pid, tid; }
    [DllImport("kernel32")] static extern bool CreatePipe(out SafeFileHandle read, out SafeFileHandle write, IntPtr security, int size);
    [DllImport("kernel32")] static extern int CreatePseudoConsole(int size, SafeFileHandle input, SafeFileHandle output, uint flags, out IntPtr console);
    [DllImport("kernel32")] static extern int ResizePseudoConsole(IntPtr console, int size);
    [DllImport("kernel32")] static extern void ClosePseudoConsole(IntPtr console);
    [DllImport("kernel32")] static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
    [DllImport("kernel32")] static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr key, IntPtr value, IntPtr size, IntPtr a, IntPtr b);
    [DllImport("kernel32", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool CreateProcessW(string app, StringBuilder line, IntPtr a, IntPtr b, bool inherit, uint flags, IntPtr env, string dir, ref Startup info, out Started started);
    [DllImport("kernel32")] static extern uint WaitForSingleObject(IntPtr handle, uint ms);
    [DllImport("kernel32")] static extern bool TerminateProcess(IntPtr handle, uint code);
    [DllImport("kernel32")] static extern bool CloseHandle(IntPtr handle);
    readonly IntPtr console, list; readonly Started child; readonly FileStream input; readonly StringBuilder text = new(); readonly Task reader;
    public LjsPty(string line, int width, int height) {
        CreatePipe(out var inRead, out var inWrite, IntPtr.Zero, 0); CreatePipe(out var outRead, out var outWrite, IntPtr.Zero, 0);
        Marshal.ThrowExceptionForHR(CreatePseudoConsole(height << 16 | width, inRead, outWrite, 4, out console));
        inRead.Dispose(); outWrite.Dispose();
        input = new FileStream(inWrite, FileAccess.Write, 1);
        reader = Task.Run(() => {
            using var from = new StreamReader(new FileStream(outRead, FileAccess.Read, 1), new UTF8Encoding(false)); var part = new char[8192];
            try { for (int n; (n = from.Read(part, 0, part.Length)) > 0;) lock (text) text.Append(part, 0, n); } catch (IOException) { }
        });
        IntPtr size = IntPtr.Zero; InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size); list = Marshal.AllocHGlobal(size);
        InitializeProcThreadAttributeList(list, 1, 0, ref size); UpdateProcThreadAttribute(list, 0, (IntPtr)0x20016, console, (IntPtr)IntPtr.Size, IntPtr.Zero, IntPtr.Zero);
        var info = new Startup { size = Marshal.SizeOf<Startup>(), flags = 0x100, list = list };
        if (!CreateProcessW(null, new StringBuilder(line), IntPtr.Zero, IntPtr.Zero, false, 0x80000, IntPtr.Zero, null, ref info, out child)) throw new Win32Exception();
    }
    public string Text { get { lock (text) return text.ToString(); } }
    public void Send(string keys) { input.Write(Encoding.UTF8.GetBytes(keys)); input.Flush(); }
    public void Resize(int width, int height) => ResizePseudoConsole(console, height << 16 | width);
    public bool Wait(int ms) => WaitForSingleObject(child.process, (uint)ms) == 0;
    public void Dispose() { if (!Wait(0)) TerminateProcess(child.process, 1); ClosePseudoConsole(console); reader.Wait(3000); input.Dispose(); CloseHandle(child.process); CloseHandle(child.thread); Marshal.FreeHGlobal(list); }
}
'@
    $enter = "`e[13;28;13;1;0;1_`e[13;28;13;0;0;1_"
    $escape = "`e[27;1;27;1;0;1_`e[27;1;27;0;0;1_"
    Save-State @{round=1; running=@{codex=(Get-Ago 3)}; closed=$false}
    $before = @(Read-ChatLines $room).Count
    $pty = [LjsPty]::new("pwsh -NoProfile -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command)))", 64, 18)
    Await { @([regex]::Matches((Get-Plain $pty.Text), 'Codex 正在写，已等 (\d+) 秒') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique).Count -ge 2 } '每秒更新的等待时间'
    [void](Add-ChatLine $room ([ordered]@{kind='正文'; who='agy'; gist='先看这一句'; text="先看这一句`n再看原文这一行"}))
    Await { (Get-Plain $pty.Text).Contains('先看这一句') } '新消息'
    Check (!$pty.Text.Contains('再看原文这一行')) '默认不显示原文'
    $pty.Send("`t")
    Await { $pty.Text.Contains('再看原文这一行') } '原文'
    # 文字和回车分两次到，就是 pebrel pane send 的发法。
    $pty.Send('我插一句')
    Await { $pty.Text.Contains('我插一句') } '正在打的字'
    $pty.Send($enter)
    Await { @(Read-ChatLines $room).Count -eq $before + 2 } '插话写入'
    $pty.Send("`e[200~粘贴一行`e[201~")
    $pty.Send($enter)
    Await { @(Read-ChatLines $room).Count -eq $before + 3 } '粘贴后回车发送'
    $pty.Send("`e[200~多行一`r多行二`r`e[201~")
    Await { $pty.Text.Contains('多行一 多行二') } '多行粘贴'
    $pty.Resize(40, 12)
    Start-Sleep -Milliseconds 300
    Check (@(Read-ChatLines $room).Count -eq $before + 3) '多行粘贴不能自己发出去'
    $pty.Send($enter)
    Await { @(Read-ChatLines $room).Count -eq $before + 4 } '多行粘贴后回车发送'
    Check ((@(Read-ChatLines $room | Select-Object -Last 3 | ForEach-Object text) -join '|') -ceq '我插一句|粘贴一行|多行一 多行二') '发出去的内容'
    $pty.Send('没发完')
    Await { $pty.Text.Contains('没发完') } '没发完的话'
    Save-State @{round=1; running=@{}; closed=$true; outcome='全票同意'}
    Await { (Get-Plain $pty.Text).Contains('全票同意') } '收场结果'
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $pty.Send($escape)
    Check ($pty.Wait(5000)) '按 Esc 后程序和外层命令都要退出'
    Write-Host "通过  真终端里看、切换、插话、粘贴、收场都正常，按 Esc 后 $($clock.ElapsedMilliseconds) 毫秒退出"
    $env:PEBREL_PANE_ID = $env:PEBREL_CLI = $null
    # 同一条命令再开两次。讨论中收场的自己退出，打开时已经收场的留着给人回看。
    foreach ($closed in $true, $false) {
        $pty.Dispose()
        Save-State @{round=1; running=@{}; closed=$closed; outcome='全票同意'}
        $pty = [LjsPty]::new("pwsh -NoProfile -EncodedCommand $([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command)))", 64, 18)
        Await { (Get-Plain $pty.Text).Contains('点这里按 Esc 关闭') } '再次打开'
        if ($closed) { Check (!$pty.Wait(1500)) '事后回看不能自己关掉' }
        else {
            Save-State @{round=1; running=@{}; closed=$true; outcome='全票同意'}
            Check ($pty.Wait(5000)) '收场后没有自己退出'
        }
    }
    Write-Host '通过  收场自动退出，事后回看留着'
} finally {
    if ($pty) { $pty.Dispose() }
    foreach ($name in $envBefore.Keys) { [Environment]::SetEnvironmentVariable($name, $envBefore[$name]) }
    if ($ownLab) { Remove-Item -LiteralPath $Lab -Recurse -Force }
}
