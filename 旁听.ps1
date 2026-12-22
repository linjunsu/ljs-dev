#requires -Version 7.3
# 旁听讨论：跟着聊天记录往下显示，底部可以插话。加 -Open 就在当前终端右边分屏打开自己，只返回一行字。
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Room, [switch]$Open)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/协作公共.ps1"

$Names = @{claude='Claude'; codex='Codex'; agy='agy'; dsh='DSH'}
# 这几个颜色在黑底和白底上的对比度相近，正文一律用终端自己的前景色。
$Colors = @{Claude='38;5;32'; Codex='38;5;244'; agy='38;5;30'; '你'='38;5;166'; '资料'='38;5;244'}

# 占几格拿不准的字按两格算。多算只是早点换行，少算会让底部的行数对不上，重画就会乱。
function Get-Width([string]$Text) { $Text.Length + [regex]::Matches($Text, '[\u1100-\uD7FF\uE000-\uFFFF]').Count }

function Split-Text([string]$Text, [int]$Width) {
    foreach ($row in $Text.Split("`n")) {
        if ((Get-Width $row) -le $Width) { $row; continue }
        $line = [Text.StringBuilder]::new()
        $used = 0
        $chars = [Globalization.StringInfo]::GetTextElementEnumerator($row)
        while ($chars.MoveNext()) {
            $one = $chars.GetTextElement()
            $size = $one.Length -eq 1 -and $one[0] -lt 0x1100 ? 1 : (Get-Width $one)
            if ($used -and $used + $size -gt $Width) { $line.ToString(); [void]$line.Clear(); $used = 0 }
            [void]$line.Append($one)
            $used += $size
        }
        $line.ToString()
    }
}

# 原话里可能夹着控制符，直接打到终端会清屏或改颜色。
function Get-Clean([string]$Text) {
    ($Text -replace '\r\n?', "`n" -replace '\t', '    ' -replace '[\x00-\x09\x0B-\x1F\x7F-\x9F]', '').Trim("`n")
}

function Get-Gist([string]$Text) {
    $info = [Globalization.StringInfo]::new($Text)
    if ($info.LengthInTextElements -gt 60) { $info.SubstringByTextElements(0, 59) + '…' } else { $Text }
}

function Format-Message([Collections.IDictionary]$Item, [bool]$Full, [int]$Width) {
    $color = $Colors[[string]$Item.who] ?? '39'
    $note = switch ($Item.kind) { '票' { " 投票：$($Item.vote)" } '结论' { ' 提出结论' } }
    "`e[${color};1m#$($Item.n) $($Item.who)$note`e[0m"
    $body = Get-Clean $(if ($Full -and $Item.text) { $Item.text } else { $Item.gist })
    if ($body -and $body -cne $Item.vote) { foreach ($line in Split-Text $body ($Width - 2)) { "  $line" } }
    ''
}

function Get-Status([hashtable]$View) {
    $state = $View.state
    if ($state.closed) {
        $state.outcome ? [string]$state.outcome : '讨论结束了'
        if ($View.typed) { '你最后这句没发出去' }
    } else {
        if ($state.running.Count) {
            foreach ($who in $state.running.Keys | Sort-Object) {
                $wait = [DateTimeOffset]::Now - [DateTimeOffset]$state.running[$who]
                "$($Names[$who] ?? $who) 正在写，已等 $([Math]::Max(0, [int][Math]::Floor($wait.TotalSeconds))) 秒"
            }
        } elseif ($state.round) { "第 $($state.round) 轮说完了" } else { '还没开始' }
        if ($View.failed) { '没发出去，按回车再试' }
    }
    $View.full ? 'Tab 只看结论' : 'Tab 看原文'
    # 光标平时在主窗口，直接按 Esc 会按给那边的助手，所以要先点过来。终端不通知程序有没有被选中，这句就一直写全。
    '点这里按 Esc 关闭'
}

# 底部的状态和输入。窗口太矮时各留最后几行，关闭的办法和正在打的字始终看得见。
function Get-Footer([hashtable]$View, [int]$Width, [int]$Height) {
    $line = ''
    $status = @(
        foreach ($part in Get-Status $View) {
            if ($Width -lt 18) { $part = $part.Replace('点这里按 ', '') }
            $next = $line ? "$line · $part" : $part
            if ($line -and (Get-Width $next) -gt $Width) { $line; $line = $part } else { $line = $next }
        }
        $line
    ) | ForEach-Object { Split-Text $_ $Width }
    $typed = @(if (!$View.state.closed -or $View.typed) {
        $mark = "`e[38;5;32m›`e[0m "
        foreach ($row in Split-Text $View.typed ($Width - 2)) { "$mark$row"; $mark = '  ' }
    })
    $typed = @($typed | Select-Object -Last ([Math]::Max(1, $Height - 1 - @($status).Count)))
    $status = @($status | Select-Object -Last ([Math]::Max(1, $Height - 1 - $typed.Count)))
    foreach ($row in $status) { "`e[38;5;244m$($row.Replace('点这里按 Esc 关闭', "`e[0;1m点这里按 Esc 关闭"))`e[0m" }
    $typed
}

# 终端把按键和粘贴都送成一串字符，粘贴的前后各有一个标记，据此分清粘贴里的换行和真正的回车。
function Use-Keys([hashtable]$View, [string]$Keys) {
    # 一次粘贴会分几批到，中间的换行可能单独到，不能当成发送。万一结束标记丢了，单独按 Esc 或 Ctrl+C 仍要能退出。
    if ($Keys.Length -eq 1 -and [int]$Keys[0] -in 27, 3) { $View.pasting = $false }
    foreach ($m in [regex]::Matches($Keys, '\e\[[0-?]*[ -/]*[@-~]|\eO.|\e(?=\e|\z)|\e.|[\r\n]+|[\x00-\x1F\x7F]|[^\x00-\x1F\x7F]+')) {
        # 控制符要按编码比较。PowerShell 的 -eq 比较文字时会忽略它们，退格和 Esc 会被当成同一个键。
        $key = $m.Value
        $code = [int]$key[0]
        if ($key.Equals("`e[200~")) { $View.pasting = $true }
        elseif ($key.Equals("`e[201~")) { $View.pasting = $false }
        elseif ($code -eq 27 -and $key.Length -gt 1) { continue }
        elseif (!$View.pasting -and $code -in 27, 3) { $View.quit = $true; return }
        elseif (!$View.pasting -and $code -eq 9) { $View.full = !$View.full }
        elseif ($View.state.closed) { continue }
        elseif ($View.pasting) { $View.typed += $key -replace '[\x00-\x1F\x7F]+', ' ' }
        elseif ($code -in 10, 13) { Send-Typed $View }
        elseif ($code -in 8, 127) {
            $info = [Globalization.StringInfo]::new($View.typed)
            $View.typed = $info.LengthInTextElements -gt 1 ? $info.SubstringByTextElements(0, $info.LengthInTextElements - 1) : ''
        }
        elseif ($code -ge 32) { $View.typed += $key }
    }
}

function Send-Typed([hashtable]$View) {
    $text = $View.typed.Trim()
    try {
        if ($text) { [void](Add-ChatLine $View.room ([ordered]@{kind='插话'; who='你'; gist=(Get-Gist $text); text=$text})) }
        $View.typed = ''
        $View.failed = $false
    } catch { $View.failed = $true }
}

# 文件没变就不打开，减少和讨论程序替换状态文件撞上的机会。撞上了保留旧内容，下次再读。
function Update-View([hashtable]$View) {
    try {
        $file = [IO.FileInfo]::new((Join-Path $View.room '状态.json'))
        if ($file.Exists -and $file.LastWriteTimeUtc -ne $View.stateTime) {
            $in = [IO.File]::Open($file.FullName, 'Open', 'Read', 'ReadWrite,Delete')
            try { $text = [IO.StreamReader]::new($in, $LjsUtf8).ReadToEnd() } finally { $in.Dispose() }
            $View.state = $text | ConvertFrom-Json -AsHashtable
            $View.stateTime = $file.LastWriteTimeUtc
        }
    } catch { }
    try {
        $file = [IO.FileInfo]::new((Join-Path $View.room '记录.jsonl'))
        if ($file.Exists -and $file.Length -ne $View.size) {
            foreach ($item in Read-ChatLines $View.room ($View.items.Count ? $View.items[-1].n : 0)) { $View.items.Add($item) }
            $View.size = $file.Length
        }
    } catch { }
}

# 收场后窗格就没用了，自动退出把屏幕还给用户。话没发完、正在看这个窗格、或查不清是不是在看，就留着等 Esc。
# 打开时已经收场的是事后回看，不走这里。
function Test-Leave([hashtable]$View) {
    if ($View.typed) { return $false }
    # 别的终端查不到有没有在看。切到了原文，多半正在读。
    if (!$env:PEBREL_PANE_ID -or !$env:PEBREL_CLI) { return !$View.full }
    try {
        $mine = (Invoke-Pebrel pane list).panes | Where-Object pane_id -eq ([long]$env:PEBREL_PANE_ID) | Select-Object -First 1
        return [bool]$mine -and !($mine.pane_active -and $mine.tab_active)
    } catch { return $false }
}

function New-View([string]$Room) {
    @{ room=$Room; items=[Collections.Generic.List[object]]::new(); state=@{}; stateTime=$null; size=-1
       typed=''; full=$false; pasting=$false; failed=$false; quit=$false; shown=0; look=''; foot=''; rows=0 }
}

# 返回这次要打到终端的内容。平时只往下追加并重画底部，切换显示或改了窗口大小才全部重画。
function Get-Paint([hashtable]$View, [int]$Columns, [int]$Height) {
    $width = [Math]::Max(4, $Columns - 1)
    $look = "$Columns $Height $($View.full)"
    $foot = (Get-Footer $View $width $Height) -join "`r`n"
    if ($look -eq $View.look -and [string]::Equals($foot, $View.foot) -and $View.shown -eq $View.items.Count) { return '' }
    $text = [Text.StringBuilder]::new()
    if ($look -ne $View.look) { [void]$text.Append("`e[H`e[2J`e[3J"); $View.shown = 0 }
    else { [void]$text.Append("`r$($View.rows -gt 1 ? "`e[$($View.rows - 1)A" : '')`e[J") }
    for (; $View.shown -lt $View.items.Count; $View.shown++) {
        foreach ($line in Format-Message $View.items[$View.shown] $View.full $width) { [void]$text.Append($line).Append("`r`n") }
    }
    $View.look = $look
    $View.foot = $foot
    $View.rows = $foot.Split("`n").Count
    $text.Append($foot).Append($View.state.closed ? "`e[?25l" : "`e[?25h").ToString()
}

function Show-Room([string]$Room) {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { throw '旁听要在终端窗口里运行。' }
    if (![IO.Directory]::Exists($Room)) { throw "找不到讨论记录 $Room" }
    $view = New-View $Room
    $encoding = [Console]::OutputEncoding
    [Console]::OutputEncoding = $LjsUtf8
    $out = [Console]::OpenStandardOutput()
    # 一次写完整块，免得终端把擦除和重画分成两帧。
    $write = { param([string]$Text) $bytes = $LjsUtf8.GetBytes($Text); $out.Write($bytes, 0, $bytes.Length) }
    $mode = 0
    try {
        Update-View $view
        & $write "`e[?2004h$(Get-Paint $view ([Console]::WindowWidth) ([Console]::WindowHeight))"
        if ($IsWindows) {
            # 系统默认会丢掉粘贴标记，多行粘贴就成了好几次回车。改成按原始字符读取才留得住，顺带让 Ctrl+C 也走正常退出。
            $con = Add-Type -Namespace Ljs -Name Con -PassThru -MemberDefinition @'
[DllImport("kernel32")] public static extern IntPtr GetStdHandle(int n);
[DllImport("kernel32")] public static extern bool GetConsoleMode(IntPtr h, out uint m);
[DllImport("kernel32")] public static extern bool SetConsoleMode(IntPtr h, uint m);
'@
            $handle = $con::GetStdHandle(-10)
            [void]$con::GetConsoleMode($handle, [ref]$mode)
            [void]$con::SetConsoleMode($handle, ($mode -band -bnot 7) -bor 0x200)
        }
        $size = ''
        $live = !$view.state.closed
        while (!$view.quit) {
            $keys = ''
            while ([Console]::KeyAvailable) {
                $keys += [Console]::ReadKey($true).KeyChar
                # 单独的 Esc 是退出，方向键之类也以 Esc 开头。稍等一下看后面还有没有字符。
                if (![Console]::KeyAvailable -and $keys -match '\e(\[[0-?]*)?\z') { Start-Sleep -Milliseconds 15 }
            }
            Update-View $view
            if ($keys) { Use-Keys $view $keys; Update-View $view }
            if ($live -and $view.state.closed) { $live = $false; if (Test-Leave $view) { break } }
            # 拖动窗口时宽度一直在变，停稳了再画。
            $now = "$([Console]::WindowWidth) $([Console]::WindowHeight)"
            if (!$view.quit -and $now -eq $size) {
                $text = Get-Paint $view ([Console]::WindowWidth) ([Console]::WindowHeight)
                if ($text) { & $write $text }
            }
            $size = $now
            if (!$view.quit) { Start-Sleep -Milliseconds 50 }
        }
    } finally {
        & $write "`r$($view.rows -gt 1 ? "`e[$($view.rows - 1)A" : '')`e[J`e[?2004l`e[?25h"
        if ($mode) { [void]$con::SetConsoleMode($handle, $mode) }
        [Console]::OutputEncoding = $encoding
    }
}

function Invoke-Pebrel {
    # pebrel.exe 是窗口程序，后面不接管道 PowerShell 就不等它，拿到的是空的。
    $reply = & $env:PEBREL_CLI @args | ConvertFrom-Json -AsHashtable
    if (!$reply.ok) { throw ($reply.error.message ?? 'Pebrel 没有回应') }
    $reply.result
}

function Open-Room([string]$Room) {
    $self = Join-Path $PSScriptRoot '旁听.ps1'
    $manual = "想看就运行：pwsh -NoProfile -File `"$self`" -Room `"$Room`""
    if (!$env:PEBREL_PANE_ID -or !$env:PEBREL_CLI) { return "没自动打开。$manual" }
    $file = ''
    $encoding = [Console]::OutputEncoding
    try {
        if (![IO.Directory]::Exists($Room)) { throw '找不到讨论记录' }
        # 窗格标题里有中文，按系统默认编码读会把 JSON 读坏。
        [Console]::OutputEncoding = $LjsUtf8
        $pane = [long]$env:PEBREL_PANE_ID
        $panes = (Invoke-Pebrel pane list).panes
        $mine = $panes | Where-Object pane_id -eq $pane | Select-Object -First 1
        if (!$mine) { throw '找不到当前窗格' }
        $here = [ordered]@{window_id=$mine.window_id; pane_id=$pane}
        $user = $panes | Where-Object { $_.window_id -eq $mine.window_id -and $_.tab_active -and $_.pane_active -and $_.pane_id -ne $pane } | Select-Object -First 1
        $path = $self, $Room | ForEach-Object { "'$([Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($_))'" }
        $steps = @(
            [ordered]@{id='r'; op='split'; target=$here; direction='left_right'}
            [ordered]@{id='v'; op='run'; target=[ordered]@{step='r'; field='pane_id'}; command="pwsh -NoProfile -File $($path[0]) -Room $($path[1]); exit"; wait=$false}
            [ordered]@{id='b'; op='focus'; target=$here}
            # 分屏会切到这个标签页。用户当时在看别的标签页，就再切回去，别打断打字。
            if ($user) { [ordered]@{id='u'; op='focus'; target=[ordered]@{window_id=$user.window_id; pane_id=$user.pane_id}} }
        )
        $file = [IO.Path]::GetTempFileName()
        [IO.File]::WriteAllText($file, ([ordered]@{steps=$steps; on_error='stop'} | ConvertTo-Json -Depth 5 -Compress))
        $done = Invoke-Pebrel ctl orchestrate --file $file --timeout-ms 20000
        if (!$done.ok) {
            $bad = $done.steps | Where-Object { !$_.ok } | Select-Object -First 1
            # 分出来了却没跑起来，会留下一个空窗格，光标也停在那里，要收走。
            if ($bad.id -eq 'v') { [void](Invoke-Pebrel pane close ($done.steps | Where-Object id -eq 'r').action.pane_id) }
            if ($bad.id -notin 'b', 'u') { throw ($bad.error.message ?? 'Pebrel 没有回应') }
        }
        '已在右边打开'
    } catch { "没打开：$($_.Exception.Message)。$manual" }
    finally {
        [Console]::OutputEncoding = $encoding
        if ($file) { [IO.File]::Delete($file) }
    }
}

# 点源时只加载函数，供测试使用。
if ($MyInvocation.InvocationName -eq '.') { return }
$Room = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Room, $PWD.ProviderPath))
if ($Open) { Open-Room $Room } else { Show-Room $Room }
