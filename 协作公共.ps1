#requires -Version 7.3
# 协作.ps1 和 讨论.ps1 共用：启动三家命令行、收回答复、读写聊天记录。只定义函数，不执行任何动作。

$LjsClients = 'claude','codex','agy'
$LjsUtf8 = [Text.UTF8Encoding]::new($false)

# 聊天里单独一句时间会被 ConvertFrom-Json 换成日期对象，原话就变了。
$LjsJson = if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { @{AsHashtable=$true; DateKind='String'} } else { @{AsHashtable=$true} }

# 每个后台助手单独装进一个 Windows 作业。主程序被强行结束，或这家超时，它和它启动的辅助进程一起退出，不会和下一轮抢同一个会话。
# 正常答完时先解除再关，不动它留给别人共用的后台服务。
if ($IsWindows -and !('LjsJob' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public sealed class LjsJob : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct Limits {
        public long a, b; public uint Flags; public UIntPtr c, d; public uint e; public UIntPtr f; public uint g, h;
        public ulong i1, i2, i3, i4, i5, i6; public UIntPtr j, k, l, m;
    }
    [DllImport("kernel32")] static extern IntPtr CreateJobObjectW(IntPtr security, IntPtr name);
    [DllImport("kernel32")] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Limits info, int size);
    [DllImport("kernel32")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32")] static extern bool CloseHandle(IntPtr handle);
    IntPtr job = CreateJobObjectW(IntPtr.Zero, IntPtr.Zero);
    void Set(uint flags) { var info = new Limits { Flags = flags }; SetInformationJobObject(job, 9, ref info, Marshal.SizeOf<Limits>()); }
    // 0x2000 句柄关闭时结束里面的进程，0x800 允许程序自己要求脱离。
    public LjsJob(IntPtr process) { Set(0x2800); AssignProcessToJobObject(job, process); }
    public void Release() { Set(0); Dispose(); }
    public void Dispose() { if (job != IntPtr.Zero) { CloseHandle(job); job = IntPtr.Zero; } }
}
'@
}

# 只拦改文件。codex 和 agy 查资料、跑命令、用 MCP 沿用用户自己的设置，claude 给读代码、联网和常用的只读命令。
# agy 的 --mode plan 与 --sandbox 拦不住写文件工具，要在本次会话里明确禁止。
# codex exec resume 不认 --sandbox，续接时只能用 -c 传。
function Get-CliArgs {
    param([string]$Who, [string]$ReplyFile, [string]$Session, [switch]$Keep, [string]$Model, [string]$Effort)
    if ($Model.StartsWith('-')) { throw '模型名称无效。' }
    if ($Effort -and $Effort -cnotin 'low','medium','high','xhigh','max') { throw '推理等级无效。' }
    $list = switch ($Who) {
        'claude' {
            '-p','--output-format','json','--permission-mode','dontAsk','--strict-mcp-config','--tools','Read,Glob,Grep,Bash,WebSearch,WebFetch','--allowedTools','WebSearch,WebFetch,Bash(git log:*),Bash(git show:*),Bash(git diff:*),Bash(git status:*),Bash(git blame:*),Bash(rg:*)'
            if ($Session) { '--resume',$Session } elseif (!$Keep) { '--no-session-persistence' }
        }
        'codex' {
            if ($Session) { 'exec','resume',$Session,'--json','--skip-git-repo-check','-c','sandbox_mode="read-only"','-o',$ReplyFile }
            else {
                'exec','--json','--skip-git-repo-check','--sandbox','read-only','-o',$ReplyFile
                if (!$Keep) { '--ephemeral' }
            }
        }
        'agy' {
            '--mode','plan','--sandbox','--settings','{"permissions":{"deny":["write_file(*)"]}}','--input-format','stream-json','--output-format','stream-json'
            if ($Session) { '--conversation',$Session }
        }
        default { throw "不支持的后台助手 $Who" }
    }
    if ($Model) { $list += '--model',$Model }
    if ($Effort) {
        if ($Who -eq 'codex') { $list += '-c',"model_reasoning_effort=`"$Effort`"" } else { $list += '--effort',$Effort }
    }
    if ($Who -eq 'codex') { $list += '-' }
    , [string[]]$list
}

function Start-Cli {
    param([string]$Who, [string]$Prompt, [string]$WorkDir, [string[]]$CliArgs)
    $cmd = Get-Command -Name $Who -CommandType Application,ExternalScript -ErrorAction SilentlyContinue |
        Where-Object { [IO.Path]::GetExtension($_.Source) -in '.ps1','.exe' -or !$IsWindows } | Select-Object -First 1
    if (!$cmd) { throw "未找到可用的 $Who CLI（.exe 或 .ps1）。" }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $cmd.Source
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.WorkingDirectory = $WorkDir
    # 后台助手不属于当前终端窗格。继承窗格身份会让它的 hook 冒充前台助手，结束时清掉主助手的图标和会话号。
    foreach ($name in @($info.Environment.Keys)) {
        if ($name -match '^(PEBREL|NEBULA)_') { [void]$info.Environment.Remove($name) }
    }
    $info.Environment['LJS_COLLAB_WORKER'] = $Who
    $info.RedirectStandardInput = $info.RedirectStandardError = $info.RedirectStandardOutput = $true
    $info.StandardInputEncoding = $info.StandardErrorEncoding = $info.StandardOutputEncoding = $LjsUtf8
    $argsList = $CliArgs
    if ($cmd.CommandType -eq 'ExternalScript') {
        # Windows npm 入口会先经 PowerShell 管道。固定两端为 UTF-8，模型参数按数组传递。
        $info.FileName = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
        $info.Environment['LJS_CLI_START'] = @{path=$cmd.Source; options=$CliArgs} | ConvertTo-Json -Compress
        $start = {
            $ErrorActionPreference = 'Stop'
            [Console]::InputEncoding = [Console]::OutputEncoding = $OutputEncoding = [Text.UTF8Encoding]::new($false)
            $call = $env:LJS_CLI_START | ConvertFrom-Json
            $env:LJS_CLI_START = $null
            $options = $call.options
            $reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)
            $reader.ReadToEnd() | & $call.path @options
            exit $LASTEXITCODE
        }
        $argsList = '-NoProfile','-NonInteractive','-Command',$start.ToString()
    }
    foreach ($a in $argsList) { $info.ArgumentList.Add($a) }
    if ($Who -eq 'agy') { $Prompt = @{event='user';message=@{content=$Prompt}} | ConvertTo-Json -Depth 4 -Compress }
    $p = [Diagnostics.Process]::Start($info)
    $job = if ($IsWindows) { [LjsJob]::new($p.Handle) }
    @{ process=$p; job=$job; stdout=$p.StandardOutput.ReadToEndAsync(); stderr=$p.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
       sending=$p.StandardInput.WriteLineAsync($Prompt); clock=[Diagnostics.Stopwatch]::StartNew() }
}

# 返回 @{ok; text; session; toolFailures; reason}。只有客户端报告完整结束才采信答复。
function Read-Cli {
    param([string]$Who, [hashtable]$Run, [string]$ReplyFile)
    $r = @{ok=$false; text=''; session=''; toolFailures=0; reason=''}
    if ($Run.process.ExitCode) { $r.reason = "客户端退出码 $($Run.process.ExitCode)"; return $r }
    $text = $Run.stdout.Result
    switch ($Who) {
        'codex' {
            # --json 将工具记录和终态分开。单个工具失败仍可补证，只有完整轮次才采信最终文件。
            $complete = $false
            foreach ($line in $text.Split([char]10, [StringSplitOptions]::RemoveEmptyEntries)) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                try { $event = $line | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
                catch { $r.reason = '无法解析 Codex 运行事件'; return $r }
                if ($event.type -ceq 'thread.started') { $r.session = [string]$event.thread_id }
                if ($event.type -ceq 'turn.failed') { $r.reason = 'Codex 报告本轮失败'; return $r }
                if ($event.type -ceq 'turn.completed') { $complete = $true }
                if ($event.type -ceq 'item.completed' -and $event.item.status -ceq 'failed') { $r.toolFailures++ }
            }
            if (!$complete) { $r.reason = '未收到 Codex 完成事件'; return $r }
            if (![IO.File]::Exists($ReplyFile)) { $r.reason = '没有最终答复'; return $r }
            $r.text = [IO.File]::ReadAllText($ReplyFile)
        }
        'claude' {
            $reply = $text | ConvertFrom-Json @LjsJson
            $r.session = [string]$reply.session_id
            if ($reply.type -ne 'result' -or $reply.is_error) { $r.reason = 'Claude 未正常完成'; return $r }
            if ($reply.permission_denials) { $r.toolFailures = @($reply.permission_denials).Count }
            $r.text = $reply.result
        }
        'agy' {
            $last = ($text.TrimEnd() -split "`n")[-1] | ConvertFrom-Json @LjsJson
            $r.session = [string]$last.result.conversation_id
            if ($last.event -ne 'result' -or $last.result.status -ne 'SUCCESS') { $r.reason = 'agy 未正常完成'; return $r }
            # response 把「先读一下……」这类过程话也拼在前面。最终答复是最后一段发言，按步骤编号取。
            $said = [ordered]@{}
            foreach ($line in $text.Split([char]10)) {
                if (!$line.Contains('"agent_response"')) { continue }
                $step = ($line | ConvertFrom-Json @LjsJson).step_update
                if ($step.step_type -ceq 'agent_response') { $said["$($step.step_index)"] += [string]$step.text_delta }
            }
            $r.text = $said.Values | Where-Object { $_.Trim() } | Select-Object -Last 1
            if (!$r.text) { $r.text = $last.result.response }
        }
    }
    if ([string]::IsNullOrWhiteSpace($r.text)) { $r.reason = '空答复'; return $r }
    $r.ok = $true
    $r
}

# 等一批后台助手，先完成的先交给 OnDone（参数：谁、Read-Cli 的结果、已用秒数）。Runs 的值须含 reply（答复文件路径）。
# 无论正常、出错还是被中断，都不留下还在跑的子进程。
function Wait-Cli {
    param([Collections.IDictionary]$Runs, [int]$Timeout, [scriptblock]$OnDone)
    try {
        while ($Runs.Count) {
            foreach ($who in @($Runs.Keys)) {
                $run = $Runs[$who]
                $p = $run.process
                $done = $false
                try {
                    if ($run.sending -and $run.sending.IsCompleted) {
                        [void]$run.sending.GetAwaiter().GetResult()
                        $p.StandardInput.Close()
                        $run.sending = $null
                    }
                    if ($p.HasExited -and $run.stdout.IsCompleted -and $run.stderr.IsCompleted) { $answer = Read-Cli $who $run $run.reply; $done = $true }
                    elseif ($run.clock.Elapsed.TotalSeconds -ge $Timeout) { $answer = @{ok=$false; text=''; session=''; toolFailures=0; reason="超时（$Timeout 秒）"} }
                    else { continue }
                } catch { $answer = @{ok=$false; text=''; session=''; toolFailures=0; reason='输入输出异常，未取得可核实的答复'} }
                if (!$p.HasExited) { $p.Kill($true); $p.WaitForExit() }
                # 助手自己退出了，它起的辅助进程还占着输出，也会走到超时。只有真的收完才放过辅助进程。
                if ($run.job) { if ($done) { $run.job.Release() } else { $run.job.Dispose() } }
                $p.Dispose()
                $Runs.Remove($who)
                & $OnDone $who $answer ([int]$run.clock.Elapsed.TotalSeconds)
            }
            if ($Runs.Count) { Start-Sleep -Milliseconds 100 }
        }
    } finally {
        foreach ($run in $Runs.Values) {
            if (!$run.process.HasExited) { $run.process.Kill($true); $run.process.WaitForExit() }
            if ($run.job) { $run.job.Dispose() }
            $run.process.Dispose()
        }
        $Runs.Clear()
    }
}

# 文件正被别的程序碰着时稍等再开。编辑器、杀毒和同步软件都会短暂占住，不能因此丢一条发言。
function Open-Wait([string]$Path, [string]$Mode, [string]$Access, [string]$Share) {
    $until = [DateTime]::UtcNow.AddSeconds(15)
    while ($true) {
        try { return [IO.File]::Open($Path, $Mode, $Access, $Share) }
        catch [IO.IOException], [UnauthorizedAccessException] { if ([DateTime]::UtcNow -ge $until) { throw "文件一直被占用 $Path" }; Start-Sleep -Milliseconds 30 }
    }
}

# 状态文件是整份替换的，正好撞上时会报被占用。
function Read-State([string]$Room) {
    $in = Open-Wait (Join-Path $Room '状态.json') 'Open' 'Read' 'ReadWrite,Delete'
    try { [IO.StreamReader]::new($in, $LjsUtf8).ReadToEnd() | ConvertFrom-Json @LjsJson } finally { $in.Dispose() }
}

# 写记录和收场都要先拿到这把锁。用完调用 Dispose。
function Lock-Chat([string]$Room) { Open-Wait (Join-Path $Room '记录.jsonl.lock') 'OpenOrCreate' 'ReadWrite' 'None' }

# 聊天记录只有一个写入口。讨论程序和旁听窗格会同时写，编号在独占锁内按已有行数生成，不会撞号。
function Add-ChatLine {
    param([string]$Room, [Collections.IDictionary]$Line)
    $file = Join-Path $Room '记录.jsonl'
    $lock = Lock-Chat $Room
    try {
        # 收场和插话只能有一个先成功。收场后还收下，用户会以为大家看到了。
        if ($Line.kind -ceq '插话' -and [IO.File]::Exists("$Room/状态.json") -and
            (Read-State $Room).closed) { throw '这个讨论已经收场，没有写入。' }
        $entry = [ordered]@{ n = @(Read-ChatLines $Room).Count + 1; at = [DateTime]::Now.ToString('HH:mm:ss') }
        foreach ($key in $Line.Keys) { $entry[$key] = $Line[$key] }
        $bytes = $LjsUtf8.GetBytes(($entry | ConvertTo-Json -Compress -Depth 6) + "`n")
        $out = Open-Wait $file 'OpenOrCreate' 'ReadWrite' 'ReadWrite'
        try {
            # 上次写到一半被中断的末行没有换行，也没人收到过成功。先去掉，免得和这条粘在一起。
            for ($end = $out.Length; $end -gt 0; $end--) { $out.Position = $end - 1; if ($out.ReadByte() -eq 10) { break } }
            $out.SetLength($end)
            $out.Position = $end
            $out.Write($bytes, 0, $bytes.Length)
        } finally { $out.Dispose() }
        $entry
    } finally { $lock.Dispose() }
}

# 只读完整的行。写到一半的末行留到下次。
function Read-ChatLines {
    param([string]$Room, [int]$After = 0)
    $file = Join-Path $Room '记录.jsonl'
    if (![IO.File]::Exists($file)) { return }
    $in = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
    try { $text = [IO.StreamReader]::new($in, $LjsUtf8).ReadToEnd() } finally { $in.Dispose() }
    $end = $text.LastIndexOf("`n")
    if ($end -lt 0) { return }
    foreach ($row in $text.Substring(0, $end).Split("`n")) {
        $item = $row | ConvertFrom-Json @LjsJson
        if ($item.n -gt $After) { $item }
    }
}
