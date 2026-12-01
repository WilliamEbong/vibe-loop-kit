[CmdletBinding(DefaultParameterSetName='Run')]
param([Parameter(Mandatory,ParameterSetName='Run')][string]$Project,[Parameter(Mandatory,ParameterSetName='Run')][string]$Task,
      [Parameter(ParameterSetName='Run')][ValidateSet('codex','claude')][string]$Engine='codex',
      [Parameter(ParameterSetName='Run')][string]$LiveEvents,
      [Parameter(ParameterSetName='Run')][string]$ApprovedPlan,
      [Parameter(Mandatory,ParameterSetName='Child')][switch]$LaunchChild)
$ErrorActionPreference = 'Stop'
if ($LaunchChild) {
    # .NET Framework may write an encoding preamble when it opens redirected stdin.
    # Only the parent sends byte 1, after assigning this process to its job.
    $gate = [Console]::OpenStandardInput(1)
    do {
        $byte = $gate.ReadByte()
        if ($byte -lt 0) { throw 'Launcher input closed before the job gate opened.' }
    } until ($byte -eq 1)
    $child = New-Object Diagnostics.ProcessStartInfo
    $child.FileName = $env:VIBE_CHILD_EXE
    $child.Arguments = $env:VIBE_CHILD_ARGS
    $child.UseShellExecute = $false
    $p = [Diagnostics.Process]::Start($child)
    $p.WaitForExit()
    exit $p.ExitCode
}
$utf8 = New-Object Text.UTF8Encoding($false,$true)
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Project).TrimEnd('\')
$kit = Split-Path $PSScriptRoot
$started = [DateTime]::UtcNow
$workers = New-Object Collections.ArrayList
$original = @{}
$proposals = New-Object 'Collections.Generic.List[string]'
$state = [ordered]@{ task=$Task; engine=$Engine; round=0; node=''; history=@(); report='' }

$openRoles = [ordered]@{}
function Live($kind,$role,$message,$from='',$to='',$graph='',$status='',$extra=@{}) {
    # Remember who is still working or waiting, so a STOP can close each one truthfully.
    if ($kind -in 'working','waiting') { $openRoles[$role] = @{kind=$kind;tags=$extra} } elseif ($kind -eq 'done') { $openRoles.Remove($role) }
    if (!$eventWriter) { return }
    $event = [ordered]@{kind=$kind;role=$role;text=$message;from=$from;to=$to;graph=$graph;status=$status;round=$state.round;utc=[DateTime]::UtcNow.ToString('o')}
    if ($kind -eq 'route') {
        foreach ($field in 'workOrder','allowSpecialist','builder','tester','reviewer') {
            $event[$field] = $state.routing[$field]
        }
        $event.revision = [int]$state.approvedRevision
    }
    foreach ($key in $extra.Keys) { $event[$key] = $extra[$key] }
    $eventWriter.WriteLine(($event | ConvertTo-Json -Compress -Depth 8))
}
function ReadApprovedText($path,$expectedHash,$label) {
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($expectedHash) {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $digest = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
        if ($digest -ne $expectedHash) { throw "Approved $label changed before execution. Publish a fresh proposal." }
    }
    return $utf8.GetString($bytes).TrimStart([char]0xfeff)
}

function Plain($path) {
    while ($path) {
        $item = Get-Item -Force -LiteralPath $path -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Linked path: $path" }
        $path = [IO.Path]::GetDirectoryName($path)
    }
}
function LocalPath([string]$relative) {
    if (!$relative -or $relative -match '(^|[\\/])(\.{1,2}|[^\\/]*[ .]|(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.[^\\/]*)?)([\\/]|$)|[:*?"<>|\x00-\x1f]|^[\\/]|[\\/]$') {
        throw "Invalid project path: $relative"
    }
    $path = [IO.Path]::GetFullPath((Join-Path $root $relative))
    if (!$path.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase)) { throw "Path outside project: $relative" }
    Plain $path
    return $path
}
function AtomicText($path,$value) {
    $tmp = "$path.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::WriteAllText($tmp,$value,$utf8)
        if ([IO.File]::Exists($path)) {
            for ($attempt = 0; ; $attempt++) {
                try { [IO.File]::Replace($tmp,$path,[NullString]::Value); break }
                catch [IO.IOException] {
                    if ($attempt -ge 4 -or ![IO.File]::Exists($tmp)) { throw }
                    Start-Sleep -Milliseconds 100
                }
            }
        }
        else { [IO.File]::Move($tmp,$path) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    # The runner wrote this file itself (evidence, gaps, learning) while a worker may be running: not that worker's change.
    # Expect the bytes the runner wrote, not a re-read, so a worker's concurrent change still shows.
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $written = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($value))).Replace('-','') } finally { $sha.Dispose() }
    foreach ($active in @($workers)) { if ($active.before) { $active.before[$path] = $written } }
}
function Node($name,$detail) {
    $state.elapsedSeconds = [Math]::Round(([DateTime]::UtcNow - $started).TotalSeconds,2)
    $state.node = $name
    $state.history += [ordered]@{node=$name;round=$state.round;utc=[DateTime]::UtcNow.ToString('o');detail=$detail}
    AtomicText $checkpoint ($state | ConvertTo-Json -Depth 12)
    if ($evidence -and $name -in 'STOP','LESSON') {
        AtomicText (Join-Path $evidence 'report.json') ([IO.File]::ReadAllText($checkpoint))
    }
}
function TimeLeft {
    if ([DateTime]::UtcNow -ge $deadline) { throw 'Total time limit reached.' }
}
# Windows CreateProcess receives one command line. Encode each literal argv element
# using the native Windows quote/backslash convention. No command interpreter.
function QuoteArg([string]$s) {
    '"' + (($s -replace '(\\*)"','$1$1\"') -replace '(\\+)$','$1$1') + '"'
}
# Gate the launcher on one byte of stdin until Windows assigns it to its job.
# Its descendants inherit membership even after the launcher or check exits.
function InitializeJobApi {
    if ('VibeJob' -as [type]) { return }
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class VibeJob {
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [StructLayout(LayoutKind.Sequential)]
    struct Limits {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool SetInformationJobObject(IntPtr job, int kind, ref Limits info, int size);
    // Kill on close: if the runner dies without its finally block, Windows ends every descendant.
    public static IntPtr Create() {
        IntPtr job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) return job;
        Limits limits = new Limits();
        limits.LimitFlags = 0x2000;
        if (!SetInformationJobObject(job, 9, ref limits, Marshal.SizeOf(typeof(Limits)))) { CloseHandle(job); return IntPtr.Zero; }
        return job;
    }
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [StructLayout(LayoutKind.Sequential)]
    struct Accounting {
        public long UserTime, KernelTime, PeriodUserTime, PeriodKernelTime;
        public uint PageFaults, TotalProcesses, ActiveProcesses, TerminatedProcesses;
    }
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool QueryInformationJobObject(IntPtr job, int kind, out Accounting info, int size, IntPtr returned);
    public static bool IsEmpty(IntPtr job) {
        Accounting info;
        if (!QueryInformationJobObject(job, 1, out info, Marshal.SizeOf(typeof(Accounting)), IntPtr.Zero))
            throw new System.ComponentModel.Win32Exception();
        return info.ActiveProcesses == 0;
    }
    // Total CPU time of every process the job has held: a change means the agent's process tree is doing something.
    public static long CpuTime(IntPtr job) {
        Accounting info;
        if (!QueryInformationJobObject(job, 1, out info, Marshal.SizeOf(typeof(Accounting)), IntPtr.Zero)) return -1;
        return info.UserTime + info.KernelTime;
    }
    [DllImport("kernel32.dll")]
    public static extern bool TerminateJobObject(IntPtr job, uint code);
    [DllImport("kernel32.dll")]
    public static extern bool CloseHandle(IntPtr handle);
}
// Reads a child's output on its own thread, like ReadToEndAsync, and records when bytes last arrived.
public class VibePump {
    readonly System.IO.Stream stream;
    readonly System.Text.Decoder decoder;
    readonly System.Text.StringBuilder text = new System.Text.StringBuilder();
    readonly System.Threading.Thread thread;
    volatile bool done;
    public long LastTicks;
    public VibePump(System.IO.Stream s, System.Text.Encoding e) {
        stream = s; decoder = e.GetDecoder();
        thread = new System.Threading.Thread(Run); thread.IsBackground = true; thread.Start();
    }
    void Run() {
        byte[] bytes = new byte[8192]; char[] chars = new char[16384];
        try {
            int n;
            while ((n = stream.Read(bytes, 0, bytes.Length)) > 0) {
                int c = decoder.GetChars(bytes, 0, n, chars, 0);
                lock (text) text.Append(chars, 0, c);
                System.Threading.Interlocked.Exchange(ref LastTicks, DateTime.UtcNow.Ticks);
            }
        } catch { } finally { done = true; }
    }
    public bool IsCompleted { get { return done; } }
    public string Result { get { thread.Join(); lock (text) return text.ToString(); } }
}
"@
}
function CloseWorker($w) {
    try {
        if ($w.job -ne [IntPtr]::Zero) {
            [void][VibeJob]::TerminateJobObject($w.job,1)
            [void][VibeJob]::CloseHandle($w.job)
        }
    } finally { $w.p.Dispose() }
}
function Launch($exe,$argv,$inputText,$label) {
    TimeLeft
    $info = New-Object Diagnostics.ProcessStartInfo
    InitializeJobApi
    $info.FileName = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $info.EnvironmentVariables['VIBE_CHILD_EXE'] = $exe
    $info.EnvironmentVariables['VIBE_CHILD_ARGS'] = ($argv | ForEach-Object { QuoteArg $_ }) -join ' '
    $info.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File ' + (QuoteArg $PSCommandPath) + ' -LaunchChild'
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardErrorEncoding = $utf8
    $info.StandardOutputEncoding = $utf8
    $proc = New-Object Diagnostics.Process
    $proc.StartInfo = $info
    $job = [VibeJob]::Create()
    if ($job -eq [IntPtr]::Zero) { throw 'Could not create Windows process job.' }
    try {
        $procStarted = $proc.Start()
        if (![VibeJob]::AssignProcessToJobObject($job,$proc.Handle)) { throw 'Could not contain child process.' }
        $proc.StandardInput.BaseStream.WriteByte(1)
        $proc.StandardInput.BaseStream.Flush()
    } catch {
        if ($procStarted) { $proc.StandardInput.Close() }
        $proc.Dispose()
        [void][VibeJob]::TerminateJobObject($job,1)
        [void][VibeJob]::CloseHandle($job)
        throw
    }
    $w = @{job=$job;p=$proc;label=$label;until=[DateTime]::UtcNow.AddMinutes($cfg.minutesPerCall);exe=$exe;argv=$argv;input=$inputText;activity=[DateTime]::UtcNow;cpu=[long]-1;stalls=0}
    [void]$workers.Add($w)
    $w.out = New-Object VibePump($proc.StandardOutput.BaseStream,(New-Object Text.UTF8Encoding($false)))
    $w.err = New-Object VibePump($proc.StandardError.BaseStream,(New-Object Text.UTF8Encoding($false)))
    $data = $utf8.GetBytes([string]$inputText)
    $w.pipe = $proc.StandardInput.BaseStream.WriteAsync($data,0,$data.Length)
    return $w
}
# Contract A20: the heartbeat in the live directory, written through a temporary file and a rename.
function Heartbeat([switch]$Force) {
    if (!$eventsPath) { return }
    $now = [DateTime]::UtcNow
    if (!$Force -and $script:heartbeatAt -and ($now - $script:heartbeatAt).TotalSeconds -lt $heartbeatSeconds) { return }
    $script:heartbeatAt = $now
    $busy = @($workers | Where-Object { $_.stallable })
    # Measure-Object cannot take the maximum of DateTime values in Windows PowerShell 5.1; compare them directly.
    $last = $now
    if ($busy.Count) { $last = [DateTime]::MinValue; foreach ($b in $busy) { if ([DateTime]$b.activity -gt $last) { $last = [DateTime]$b.activity } } }
    $file = Join-Path (Split-Path $eventsPath) 'heartbeat.json'
    $tmp = "$file.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        if ([IO.File]::Exists($file) -and ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint)) { return }
        [IO.File]::WriteAllText($tmp,([ordered]@{utc=$now.ToString('o');pid=$PID;round=[int]$state.round;agent=(@($busy | ForEach-Object { $_.label }) -join ', ');lastActivityUtc=([DateTime]$last).ToString('o')} | ConvertTo-Json -Compress),$utf8)
        if ([IO.File]::Exists($file)) { [IO.File]::Replace($tmp,$file,[NullString]::Value) } else { [IO.File]::Move($tmp,$file) }
    } catch { }
}
function AgentName($label) {
    $name = $label -replace '-[0-9a-f]{6}$',''
    if ($name -eq 'codex-review') { return 'Codex review' }
    $name = $name -replace '-',' '
    return $name.Substring(0,1).ToUpper() + $name.Substring(1)
}
# A model call with no output and no CPU time for stallMinutes is ended and started once more; a second stall stops the run.
function Restall($active) {
    $name = AgentName $active.label
    $review = $active.tags -and $active.tags.process -eq 'review'
    if ($active.stalls -ge 1) {
        $said = if ($review) { "The $name went quiet again, so it is skipped." } else { "The $name went quiet again, so the run stopped." }
        Live stalled $active.label $said -extra @{attempt=2}
        throw $(if ($review) { "the $name went quiet twice" } else { "The $name went quiet twice, so the run stopped." })
    }
    CountCall $active.label $active.model $active.input.Length
    Live stalled $active.label "The $name has gone quiet. Trying once more." -extra @{attempt=1}
    RunLog tried "$($active.label) went quiet for $stallMinutes minutes; started it once more."
    [void][VibeJob]::TerminateJobObject($active.job,1)
    $active.p.WaitForExit()
    $o = [array]::IndexOf(@($active.argv),'-o')
    if ($o -ge 0 -and [IO.File]::Exists($active.argv[$o + 1])) { [IO.File]::Delete($active.argv[$o + 1]) }
    $old = @{job=$active.job;p=$active.p}
    $fresh = Launch $active.exe $active.argv $active.input $active.label
    [void]$workers.Remove($fresh)
    foreach ($key in 'job','p','until','out','err','pipe','activity','cpu') { $active[$key] = $fresh[$key] }
    [void][VibeJob]::CloseHandle($old.job); $old.p.Dispose()
    $active.stalls = 1
    $active.pipeError = $null
    Live working $active.label "Started once more after going quiet." -extra $(if ($active.tags) { $active.tags } else { @{} })
}
function Collect($w) {
    while ($true) {
        TimeLeft
        foreach ($active in @($workers)) {
            if (!$active.stallable) { continue }
            $cpu = [VibeJob]::CpuTime($active.job)
            if ($cpu -ne $active.cpu) { $active.cpu = $cpu; $active.activity = [DateTime]::UtcNow }
            $bytes = [Math]::Max([long]$active.out.LastTicks,[long]$active.err.LastTicks)
            if ($bytes -gt $active.activity.Ticks) { $active.activity = New-Object DateTime($bytes,[DateTimeKind]::Utc) }
            if (![VibeJob]::IsEmpty($active.job) -and ([DateTime]::UtcNow - $active.activity).TotalMinutes -ge $stallMinutes) { Restall $active }
        }
        Heartbeat
        foreach ($active in $workers) {
            if ($active.pipe -and $active.pipe.IsCompleted) {
                # A worker that exits before reading its whole prompt ends the pipe; say so after its exit code, not as a raw error.
                try { [void]$active.pipe.GetAwaiter().GetResult() } catch { $active.pipeError = $_.Exception.InnerException.Message; if (!$active.pipeError) { $active.pipeError = $_.Exception.Message } }
                try { $active.p.StandardInput.Close() } catch { }
                $active.pipe = $null
            }
            if ([DateTime]::UtcNow -ge $active.until -and
                (!$active.p.HasExited -or $active.p.ExitTime.ToUniversalTime() -gt $active.until -or !$active.out.IsCompleted -or !$active.err.IsCompleted -or ![VibeJob]::IsEmpty($active.job))) {
                throw "Time limit reached in $($active.label)."
            }
        }
        if ($w.p.HasExited -and $w.out.IsCompleted -and $w.err.IsCompleted -and [VibeJob]::IsEmpty($w.job)) { break }
        Start-Sleep -Milliseconds 80
    }
    $result = @{exit=$w.p.ExitCode;stdout=$w.out.Result;stderr=$w.err.Result}
    [void]$workers.Remove($w)
    CloseWorker $w
    return $result
}
function SaveRoleLog($w,$result) {
    # Name the log by the call's file label (builder-plan, builder-fix1-1), so calls sharing a role never overwrite each other.
    $path = Join-Path $evidence ("{0}-{1}.process.json" -f $w.round,$(if ($w.logName) { $w.logName } else { $w.label }))
    $record = [ordered]@{exit=$result.exit; stdout=$result.stdout; stderr=$result.stderr}
    if ($result.usage) { $record.usage = $result.usage }
    AtomicText $path ($record | ConvertTo-Json)
    foreach ($active in $workers) {
        if ($active.before) { $active.before[$path] = (Get-FileHash -LiteralPath $path).Hash }
    }
}
# label names the call in events and files (builder-scout-1, builder-fix1-1); extra adds lead, process or phase.
function Role($role,$packet,$brief='',$label=$role,$extra=@{},$file=$label) {
    $out = Join-Path $workerTemp "$($state.round)-$file.txt"
    $model = ''
    if ($Engine -eq 'claude') {
        $argv = @('--print','--output-format','stream-json','--verbose','--restricted','--tools','','--strict-mcp-config','--disable-slash-commands','--no-session-persistence')
        # Contract A9: the role header names its model (opus lead roles, sonnet for bounded read-only roles).
        # Scouts are bounded read-only calls and share the investigator's model.
        $header = [IO.File]::ReadAllText("$kit\claude\headers\$(if ($role -eq 'scout') { 'investigator' } else { $role }).yml")
        if ($header -match '(?m)^model:\s*([A-Za-z0-9._-]+)\s*$') { $model = $Matches[1]; $argv += @('--model',$model) }
    } else {
        $argv = @($workerPrefix) + @('exec','--ephemeral','--disable','shell_tool','--disable','unified_exec','--ignore-user-config','--skip-git-repo-check','-s','read-only','-C',$root,'-o',$out,'-')
    }
    $prompt = [IO.File]::ReadAllText("$kit\roles\$role.md") + [Environment]::NewLine +
        "Use supplied text only. No external tools, delegation, checks, rule edits, publication or messages. Task: $Task" +
        [Environment]::NewLine + $packet
    $before = SnapshotFiles @($root) -EntireProject
    # Provide scoped text inputs even when Windows read-only policy denies shell reads.
    $inputs = [ordered]@{}
    $files = SnapshotFiles ($sources + $tests)
    $package = LocalPath 'package.json'
    $paths = @($memory, (LocalPath 'AGENTS.md'), (LocalPath 'CLAUDE.md')) + @(if ([IO.File]::Exists($package) -and (Get-Item -LiteralPath $package).Length -le 16KB) { $package }) + @($files.Keys | Sort-Object)
    $budget = 192KB
    foreach ($path in $paths) {
        if (![IO.File]::Exists($path) -or (Get-Item -LiteralPath $path).Length -gt $budget) { continue }
        try { $content = [IO.File]::ReadAllText($path,$utf8) }
        catch [Text.DecoderFallbackException] { continue }
        if ($content.Contains([char]0)) { continue }
        if ($path -eq $memory) {
            $content = (@($content -split '\r?\n' | Where-Object {
                $_ -match '^\|\s*L-\d+\s*\|\s*(observed|approved)\s*\|'
            }) -join [Environment]::NewLine)
        }
        $inputs[$path.Substring($root.Length+1)] = $content
        $budget -= $utf8.GetByteCount($content)
    }
    $prompt += [Environment]::NewLine + "Use these current project files supplied by the runner. " + ($inputs | ConvertTo-Json -Compress)
    $state.roleCalls = @($state.roleCalls | Where-Object { $_ }) + $label
    $log = @{label=$file; round=$state.round}
    $tags = @{model=$model;process='worker'}
    foreach ($key in $extra.Keys) { $tags[$key] = $extra[$key] }
    CountCall $label $model $prompt.Length
    Live working $label $brief -extra $tags
    try { $w = Launch $workerExe $argv $prompt $label }
    catch {
        SaveRoleLog $log @{exit=$null;stdout='';stderr=$_.Exception.Message}
        throw
    }
    $w.round = $state.round
    $w.stallable = $true
    $w.started = [DateTime]::UtcNow
    $w.before = $before
    $w.file = $out
    $w.logName = $file
    $w.model = $model
    $w.tags = $tags
    return $w
}
# The claude engine prints one JSON result: the answer is .result; models, tokens and cost are recorded with it.
function ClaudeResult($stdout) {
    # stream-json prints one event per line; a single JSON object or array is accepted too.
    $j = $null
    try { $j = $stdout | ConvertFrom-Json } catch {
        $j = @(foreach ($line in ("$stdout" -split '\r?\n')) { if ($line.Trim()) { try { $line | ConvertFrom-Json } catch { } } })
    }
    if ($j -is [array]) { $j = @($j | Where-Object { $_ -and $_.type -eq 'result' }) | Select-Object -Last 1 }
    if (!$j) { return @{error='printed no Claude JSON result'} }
    if (!$j -or !$j.PSObject.Properties['result']) { return @{error='printed no Claude JSON result'} }
    if ($j.is_error) { return @{error="reported an error: $(@(([string]$j.result).Trim() -split '\r?\n')[0])"} }
    $u = $j.usage
    $in = 0; foreach ($k in 'input_tokens','cache_creation_input_tokens','cache_read_input_tokens') { if ($u -and $u.PSObject.Properties[$k]) { $in += [long]$u.$k } }
    $models = if ($j.PSObject.Properties['modelUsage'] -and $j.modelUsage) { @($j.modelUsage.PSObject.Properties.Name) -join ',' } else { '' }
    $out = if ($u -and $u.PSObject.Properties['output_tokens']) { [long]$u.output_tokens } else { 0 }
    $cost = if ($j.PSObject.Properties['total_cost_usd']) { [double]$j.total_cost_usd } else { 0 }
    return @{text=[string]$j.result;usage=[ordered]@{modelUsed=$models;tokensIn=$in;tokensOut=$out;costUsd=$cost}}
}
function Answer($w) {
    $result = Collect $w
    if ($Engine -eq 'claude') { $claude = ClaudeResult $result.stdout; if ($claude.usage) { $result.usage = $claude.usage } }
    try {
    $now = SnapshotFiles @($root) -EntireProject
    foreach ($path in @($now.Keys) + @($w.before.Keys)) {
        if ($now[$path] -ne $w.before[$path]) { throw "Unexpected project change during $($w.label): $path" }
    }
    } finally { SaveRoleLog $w $result }
    if ($result.exit -ne 0) {
        $line = @(($result.stdout + [Environment]::NewLine + $result.stderr) -split '\r?\n' | Where-Object { $_.Trim() }) | Select-Object -Last 1
        if (!$line) { $line = 'The process returned no diagnostic output.' }
        throw "Worker $($w.label) exited $($result.exit). $line"
    }
    if ($w.pipeError) { throw "Worker $($w.label) stopped reading its prompt before the end ($($w.pipeError)); its answer was not used." }
    if ($Engine -ne 'claude' -and "$($result.stderr)" -match '(?i)tokens used\W*([\d,]+)') { $state.codexTokens = [long]$state.codexTokens + [long]($Matches[1] -replace ',','') }
    if ($Engine -eq 'claude') {
        if ($claude.error) { throw "Worker $($w.label) $($claude.error); its answer was not used." }
        [IO.File]::WriteAllText($w.file,$claude.text,$utf8)
        foreach ($k in $claude.usage.Keys) { $w.tags[$k] = $claude.usage[$k] }
        $state.tokensIn = [long]$state.tokensIn + $claude.usage.tokensIn; $state.tokensOut = [long]$state.tokensOut + $claude.usage.tokensOut
    }
    $archive = Join-Path $evidence ([IO.Path]::GetFileName($w.file))
    [IO.File]::Copy($w.file,$archive)
    foreach ($active in $workers) { $active.before[$archive] = (Get-FileHash -LiteralPath $archive).Hash }
    $value = [IO.File]::ReadAllText($w.file).Trim()
    # Contract A22: working agents may end with OBSTACLE lines (a tool or environment problem they hit). The reviewer and
    # planner may not; nobody's lesson-like lines are filed from a working agent's output.
    if ($w.label -match '^(builder|tester|investigator|specialist)' -or $w.label -match '-scout-\d+$') {
        $all = @($value -split '\r?\n')
        $end = $all.Count
        while ($end -gt 0 -and ($all[$end - 1] -cmatch '^\s*OBSTACLE:\s*\S' -or !$all[$end - 1].Trim())) { $end-- }
        foreach ($line in @($all | Select-Object -Skip $end)) {
            if ($line -cmatch '^\s*OBSTACLE:\s*(.+)$') {
                $fact = LessonText $Matches[1].Trim() '' 200
                if ($fact -and $fact -notin @($script:obstacles | ForEach-Object { $_.text })) { $script:obstacles += [ordered]@{text=$fact;role=($w.label -replace '-(fix|scout)\S*$','')} }
            }
        }
        $value = (@($all | Select-Object -First $end) -join "`n").Trim()
    }
    if (!$value -or $value -match '(?m)^BLOCKED:') { throw "$($w.label) needs a decision. $value" }
    $seconds = [math]::Round(([DateTime]::UtcNow - $w.started).TotalSeconds,1)
    # I3: a lead's planning call is not the lead finishing its work.
    if ($w.logName -match '-plan$') { Live done $w.label "Planned in ${seconds}s." -extra $w.tags; RunLog done "$($w.label -replace '-plan$','') planned in ${seconds}s." }
    else { Live done $w.label "Completed in ${seconds}s." -extra $w.tags; RunLog done "$($w.label) finished in ${seconds}s." }
    return $value
}
function ReadRoute([string]$plan) {
    $lines = @($plan -split '\r?\n' | Where-Object { $_ -match '^\s*ROUTE\s*:' })
    if (!$lines.Count) {
        if ($ApprovedPlan) { throw 'Approved plan must include a ROUTE line.' }
        return [ordered]@{graph='standard';reason='Plan supplied no route; using the standard graph.';builder='';tester='';reviewer='';workOrder='parallel';allowSpecialist=$true}
    }
    if ($lines.Count -ne 1) { throw 'Planner returned more than one ROUTE line.' }
    $route = ($lines[0] -replace '^\s*ROUTE\s*:\s*','') | ConvertFrom-Json
    if ($route.graph -isnot [string] -or $route.graph -cnotin 'standard','investigate-first') { throw 'Unknown planner graph.' }
    $fields = [ordered]@{graph=$route.graph;workOrder='parallel';allowSpecialist=$true}
    if ($route.PSObject.Properties['workOrder']) {
        if ($route.workOrder -isnot [string] -or $route.workOrder -cnotin 'parallel','test-first','build-first') { throw 'Invalid route workOrder.' }
        $fields.workOrder = $route.workOrder
    }
    if ($route.PSObject.Properties['allowSpecialist']) {
        if ($route.allowSpecialist -isnot [bool]) { throw 'Invalid route allowSpecialist.' }
        $fields.allowSpecialist = $route.allowSpecialist
    }
    foreach ($field in 'reason','builder','tester','reviewer') {
        if ($route.$field -isnot [string]) { throw "Missing routing text for $field." }
        $fields[$field] = $route.$field.Trim()
    }
    if (!$fields.reason) { throw 'The planner must explain its route.' }
    return $fields
}
function InScope($path,$paths) {
    foreach ($base in $paths) {
        if ($base -eq $path -or $path.StartsWith("$base\",[StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}
function SnapshotFiles($bases,[switch]$EntireProject) {
    $map = @{}
    $queue = New-Object Collections.Queue
    foreach ($base in $bases) { Plain $base; $queue.Enqueue($base) }
    while ($queue.Count) {
        TimeLeft
        Heartbeat
        $path = $queue.Dequeue()
        if ($EntireProject) {
            if ($path -eq $lockPath -or $path -eq $sessionsRoot) { continue }
        } elseif ([IO.Path]::GetFileName($path) -match '^(?:__pycache__|\.pytest_cache|node_modules|\.git|\.mypy_cache|\.ruff_cache|__snapshots__|coverage)$|\.(?:py[co]|class|snap)$') { continue }
        if (([IO.File]::Exists($path) -or [IO.Directory]::Exists($path)) -and
            ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) { throw "Linked path: $path" }
        if ([IO.File]::Exists($path)) { $map[$path] = (Get-FileHash -LiteralPath $path -ErrorAction Stop).Hash }
        elseif ([IO.Directory]::Exists($path)) {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($path)) { $queue.Enqueue($child) }
        }
    }
    return $map
}
# Current text of a changed file for the review prompts: deleted and binary files are named, never decoded.
function DiffText($path) {
    if (![IO.File]::Exists($path)) { return '(deleted)' }
    $bytes = [IO.File]::ReadAllBytes($path)
    $label = "(binary file, $($bytes.Length) bytes; content not shown)"
    if ([Array]::IndexOf($bytes,[byte]0) -ge 0) { return $label }
    try { return $utf8.GetString($bytes).TrimStart([char]0xfeff) } catch [Text.DecoderFallbackException] { return $label }
}
# A worker's JSON answer, tolerant of one surrounding code fence and of prose before the first { or after the last }.
function JsonAnswer($text) {
    $t = "$text".Trim()
    if ($t -match '(?s)^```[A-Za-z]*[ \t]*\r?\n(.*?)\r?\n```$') { $t = $Matches[1].Trim() }
    $a = $t.IndexOf('{'); $z = $t.LastIndexOf('}')
    if ($a -ge 0 -and $z -gt $a) { $t = $t.Substring($a, $z - $a + 1) }
    return $t | ConvertFrom-Json
}
function Changes($json,$allowed,$forbidden,$baseline) {
    $reply = JsonAnswer $json
    if ($reply.edits -isnot [array]) { throw 'Worker must return an edits array.' }
    $writes = @{}
    foreach ($edit in $reply.edits) {
        $path = LocalPath $edit.path
        if (!(InScope $path $allowed) -or (InScope $path $forbidden) -or
            $path.Substring($root.Length) -match '^[\\/](?:\.git|\.claude|\.codex|\.agents|\.vibe-loop|\.specify|AGENTS\.md|CLAUDE\.md)(?:[\\/]|$)' -or
            $edit.text -isnot [string] -or $writes.ContainsKey($path)) { throw "Invalid or protected edit: $path" }
        $old = $null
        if ([IO.File]::Exists($path)) {
            if ((Get-FileHash -LiteralPath $path).Hash -ne $baseline[$path]) { throw "Concurrent edit: $path" }
            $bytes = [IO.File]::ReadAllBytes($path)
            $old = $utf8.GetString($bytes)
            if ($old.Contains([char]0)) { throw "Binary edit requires owner: $path" }
            if ($old.StartsWith([string][char]0xfeff) -and !$edit.text.StartsWith([string][char]0xfeff)) { $edit.text = [char]0xfeff + $edit.text }
        } elseif ($baseline.ContainsKey($path)) { throw "File disappeared: $path" }
        if (![string]::Equals($old,$edit.text,[StringComparison]::Ordinal)) {
            if (!$original.ContainsKey($path)) { $original[$path] = $old }
            $writes[$path] = $edit.text
        }
    }
    return $writes
}
function Apply($writes) {
    foreach ($path in $writes.Keys) {
        TimeLeft
        Plain $path
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        AtomicText $path $writes[$path]
    }
}
function GuardTests {
    if ((Get-FileHash -LiteralPath $configFile).Hash -ne $settingsHash) { throw 'Check configuration changed during this run.' }
    $now = SnapshotFiles $tests
    foreach ($path in $sealed.Keys) { if ($now[$path] -ne $sealed[$path]) { throw "Test changed or disappeared: $path" } }
    if ($now.Count -ne $sealed.Count) { throw 'Test files appeared after TEST.' }
}
# LessonText and HideSensitive (shared with loop.ps1).
. (Join-Path (Split-Path $PSScriptRoot) 'sanitize.ps1')
function AppendLesson($kind,$applies,$observation,$proof,$revisit,$source='reviewer') {
    Plain $memory
    $body = [IO.File]::ReadAllText($memory)
    $rows = [regex]::Matches($body,'(?im)^\|\s*L-(\d+)\s*\|\s*(\w+)\s*\|')
    $highest = 0
    $count = 0
    foreach ($row in $rows) {
        $highest = [Math]::Max($highest,[int]$row.Groups[1].Value)
        $existing = $row.Groups[2].Value
        if (($kind -eq 'proposed' -and $existing -eq 'proposed') -or
            ($kind -in 'observed','approved' -and $existing -in 'observed','approved')) { $count++ }
    }
    foreach ($line in ($body -split '\r?\n')) {
        $cells = @($line -split '\|' | ForEach-Object { $_.Trim() })
        if ($cells.Count -ge 5 -and $cells[1] -cmatch '^L-\d+$' -and $cells[4] -ceq $observation) {
            Live note '' $observation -extra @{scope='project';id=$cells[1];state=$cells[2];source=$source;needsOwner=($cells[2] -eq 'proposed')}
            return "Already in project lessons as $($cells[1]) ($($cells[2])). $observation"
        }
    }
    $cap = if ($kind -eq 'proposed') { 10 } else { 20 }
    $id = 'L-{0:D3}' -f ($highest + 1)
    $append = "| $id | $kind | $applies | $observation | $proof | $revisit |" + [Environment]::NewLine
    if ($body -and $body -notmatch '[\r\n]\z') { $append = [Environment]::NewLine + $append }
    if ($count -ge $cap -or $utf8.GetByteCount($body+$append) -gt 8192) {
        Live note '' "Memory full for $kind." -extra @{scope='project';id='';state='refused';source=$source;needsOwner=$false}
        return "Memory full for $kind. Review existing rows for retirement."
    }
    AtomicText $memory ($body+$append)
    Live note '' $observation -extra @{scope='project';id=$id;state=$kind;source=$source;needsOwner=($kind -eq 'proposed')}
    return "Added $kind $id. $observation"
}
function FindCodex {
    $native = Get-Command codex.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($native) { return @{exe=$native.Source;prefix=@()} }
    $shim = Get-Command codex.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$shim) { return $null }
    $entry = Join-Path (Split-Path $shim.Source) 'node_modules\@openai\codex\bin\codex.js'
    if (![IO.File]::Exists($entry)) { return $null }
    return @{exe=(Get-Command node.exe -CommandType Application | Select-Object -First 1).Source;prefix=@($entry)}
}
# Contract A9: one independent Codex pass after the reviewer's PASS. Returns @{status;reason;items}; never throws
# for an unavailable or unusable review, only for the total time limit or a project change.
function CodexReview($plan,$diff,$checkResults,$review) {
    $prompt = "Independent review of a change that passed its checks and a first review. You did not write it; assume it is broken. Read only." +
        [Environment]::NewLine + "Task: $Task" + [Environment]::NewLine + "Plan: $plan" + $proofText +
        [Environment]::NewLine + "Baseline-to-current file changes: $diff" + [Environment]::NewLine + "Check results: $checkResults" +
        [Environment]::NewLine + "First reviewer's text: $review$gapNote" + [Environment]::NewLine +
        'Judge the proof against the criteria first and the diff second. Report each code problem as "FINDING: <project-relative path>:<line> - <problem and proof>". Report each claim by the reviewer or the plan that neither the proof, its execution record, the check results nor the files back as "CLAIM: <claim>". The execution record shows how the run went (every call in order with its time, calls per role, each check round); raise no CLAIM it answers. Report a pattern agents must never write as "BAN: <regular expression> :: <message>". End with exactly one last line: "VERDICT: PASS" or "VERDICT: REVISE".'
    Live handoff '' 'Independent review of the passing change.' reviewer codex-review
    return CodexCall 'codex-review' $prompt @{final=$true}
}
# One independent Codex call (contract A9, A15). Returns @{status;reason;items;bans}; never throws for an unavailable
# or unusable review, only for the total time limit, the call budget or a project change.
function CodexCall($label,$prompt,$extra=@{}) {
    $tags = @{model='';process='review'}
    foreach ($key in $extra.Keys) { $tags[$key] = $extra[$key] }
    $skip = { param($why) $done = @{}; foreach ($k in $tags.Keys) { $done[$k] = $tags[$k] }; Live done $label $why '' '' '' 'skipped' -extra $done; RunLog done "${label} skipped: $why"; return @{status='skipped';reason=$why;items=@();bans=@()} }
    if ($env:VIBE_LOOP_CODEX_REVIEW -eq 'off') { return (& $skip 'turned off by VIBE_LOOP_CODEX_REVIEW=off') }
    $cli = FindCodex
    if (!$cli) { return (& $skip 'codex CLI not found') }
    $out = Join-Path $workerTemp "$($state.round)-$label-$([guid]::NewGuid().ToString('N').Substring(0,6)).txt"
    $argv = @($cli.prefix) + @('exec','--ephemeral','--disable','shell_tool','--disable','unified_exec','--ignore-user-config','--skip-git-repo-check','-s','read-only','-C',$root,'-o',$out,'-')
    CountCall $label '' $prompt.Length
    $before = SnapshotFiles @($root) -EntireProject
    Live working $label $(if ($label -eq 'codex-review') { 'Independent review of the passing change.' } else { "Independent review of the $($tags.lead)'s output." }) -extra $tags
    $reason = ''; $result = $null
    $log = @{round=$state.round;label=([IO.Path]::GetFileNameWithoutExtension($out) -replace '^\d+-','')}
    try { $cw = Launch $cli.exe $argv $prompt $label; $cw.stallable = $true; $cw.tags = $tags; $result = Collect $cw }
    catch {
        $why = $_.Exception.Message
        foreach ($w in @($workers | Where-Object { $_.label -eq $label })) { [void]$workers.Remove($w); CloseWorker $w }
        if ($why -match '^(Call budget reached|Total time limit reached)' -or $why -match 'went quiet twice, so the run stopped' -or
            ($why -match '^Time limit reached in (.+)\.$' -and $Matches[1] -ne $label)) { throw }
        $reason = "codex review could not finish: $why"
    }
    if ($result) {
        # codex prints "tokens used" and the count; keep it with the process log and on the done event.
        if ("$($result.stdout)`n$($result.stderr)" -match '(?i)tokens used\W*([\d,]+)') { $tags.tokens = [long]($Matches[1] -replace ',','') ; $result.usage = [ordered]@{tokens=$tags.tokens}; $state.codexTokens = [long]$state.codexTokens + $tags.tokens }
    }
    # Check integrity on every path, a timeout included, after the process tree has ended; then keep the process log.
    $now = SnapshotFiles @($root) -EntireProject
    try {
        foreach ($path in @($now.Keys) + @($before.Keys)) {
            if ($now[$path] -ne $before[$path]) { throw "Unexpected project change during ${label}: $path" }
        }
    } finally { if ($result) { SaveRoleLog $log $result } else { SaveRoleLog $log @{exit=$null;stdout='';stderr=$reason} } }
    if ($reason) { TimeLeft; return (& $skip $reason) }
    if ($result.exit -ne 0) { return (& $skip "codex exited $($result.exit)") }
    $text = if ([IO.File]::Exists($out)) { [IO.File]::ReadAllText($out,$utf8).Trim() } else { '' }
    AtomicText (Join-Path $evidence ([IO.Path]::GetFileName($out))) $text
    # Trim trailing spaces (Markdown line breaks) on every line before matching the protocol.
    $lines = @($text -split '\r?\n' | ForEach-Object { $_.TrimEnd() } | Where-Object { $_.Trim() })
    $verdicts = @($lines | Where-Object { $_ -cmatch '^VERDICT: ' })
    if ($verdicts.Count -ne 1 -or $lines[-1] -cnotmatch '^VERDICT: (PASS|REVISE)$') { return (& $skip 'codex returned no single VERDICT line') }
    $verdict = $Matches[1]
    $bans = @($lines | Where-Object { $_ -cmatch '^BAN: (.+?) :: (.+)$' } | ForEach-Object { $null = $_ -cmatch '^BAN: (.+?) :: (.+)$'; [ordered]@{pattern=$Matches[1].Trim();message=$Matches[2].Trim()} })
    # A FINDING or CLAIM line is a finding whatever the verdict says.
    $items = @($lines | Where-Object { $_ -cmatch '^(FINDING|CLAIM): \S' } | ForEach-Object { $_ -creplace '^FINDING: ','' })
    # A per-agent review runs before the checks, so it cannot settle a claim about check results:
    # its CLAIM lines are reported on the record and the event, never routed back to the lead.
    $claims = @(); $notes = @()
    if (!$tags.final) {
        $notes = @($lines | Where-Object { $_ -cmatch '^NOTE: \S' } | ForEach-Object { HideSensitive ($_ -creplace '^NOTE:\s*','') 300 })
        $claims = @($items | Where-Object { $_ -cmatch '^CLAIM: ' } | ForEach-Object { HideSensitive ($_ -creplace '^CLAIM:\s*','') 300 })
        $items = @($items | Where-Object { $_ -cnotmatch '^CLAIM: ' })
    }
    $status = if ($items.Count) { 'findings' } elseif ($verdict -eq 'PASS') { 'pass' } elseif ($claims.Count) { 'claims' } elseif ($notes.Count) { 'notes' } else { '' }
    if (!$status) { return (& $skip 'codex said REVISE without a FINDING or CLAIM line') }
    $said = if ($status -eq 'findings' -and !@($items | Where-Object { $_ -cnotmatch '^CLAIM: ' }).Count) { "$($items.Count) claim(s), reported." } elseif ($status -eq 'findings') { "$($items.Count) finding(s)." } elseif ($claims.Count) { "No findings; $($claims.Count) claim(s) the checks will settle (reported, not routed)." } else { 'No findings.' }
    $done = @{}; foreach ($k in $tags.Keys) { $done[$k] = $tags[$k] }
    if ($claims.Count) { $done.claims = $claims }
    if ($notes.Count) { $done.notes = $notes }
    Live done $label $said '' '' '' $status -extra $done
    RunLog $(if ($status -eq 'findings' -and @($items | Where-Object { $_ -cnotmatch '^CLAIM: ' }).Count) { 'failed' } else { 'done' }) "${label}: $said"
    return @{status=$status;reason='';items=$items;bans=$bans;claims=$claims;notes=$notes}
}
# Contract A11: learning from an owner send-back. The owner approved this fix revision, which showed the
# lesson wording, so the lesson is filed approved; the check stays proposed until the owner confirms it.
function FileOwnerLearning($fix) {
    $state.learned = @()
    $lesson = "$($fix.lesson)"
    $filed = $false
    if ($lesson -cmatch '^Global: (.+)$') {
        $lesson = $Matches[1]
        # Evidence names no engine or project, so the classifier judges the lesson text alone.
        $r = Notes @('propose','--text',$lesson,'--applies','Owner review','--evidence',"Owner review $([DateTime]::UtcNow.ToString('yyyy-MM-dd'))",'--project',$root)
        if ($r.exit -eq 0 -and $r.stdout -match '^G-\d+$') {
            # The owner confirmed the wording only by approving the fix revision themselves; an orchestrator start holds it for them.
            if ($state.startedBy -eq 'owner' -and (Notes @('approve',$r.stdout)).exit -eq 0) {
                Live note '' $lesson -extra @{scope='global';id=$r.stdout;state='approved';source='owner';needsOwner=$false}
                $state.learned += "Saved to your global notes: $lesson"
            } else {
                # Approval failed (for example the approved cap): the row stays proposed and is not filed twice.
                Live note '' $lesson -extra @{scope='global';id=$r.stdout;state='proposed';source='owner';needsOwner=$true}
                $state.learned += "Held for you in global notes: to keep it, say approve $($r.stdout): $lesson"
            }
            $filed = $true
        } elseif ($r.exit -eq 3) {
            Live note '' $r.stderr -extra @{scope='global';id='';state='refused';source='owner';needsOwner=$false}
                $state.learned += "Not saved to global notes: $($r.stderr)"
            $filed = $true
        }
        # Exit 2 (names this project) or no notes store: it is a project lesson.
    }
    if (!$filed) {
        $filedText = AppendLesson $(if ($state.startedBy -eq 'owner') { 'approved' } else { 'proposed' }) 'Owner review' (LessonText $lesson 'The owner found a defect that every gate passed.') "Owner sent back a passing revision (run $runId)." 'The owner changes it' 'owner'
        $state.learned += $(if ($filedText -like 'Added approved *') { "Filed in your project lessons: $(LessonText $lesson 'your lesson')" }
            elseif ($filedText -match '^Added proposed (L-\d+)') { "Held for you in project lessons; to keep it, say approve $($Matches[1]): $(LessonText $lesson 'your lesson')" } else { $filedText })
    }
    if ($fix.check) { ProposeCheck $fix.check "Proposed after an owner review: $(LessonText $fix.category 'a miss every gate passed')." }
    else {
        Live proposed-check '' $fix.noCheckReason -extra @{id='';state='not-possible'}
        $state.learned += "No check possible: $($fix.noCheckReason)"
    }
    AddGap $fix.category $fix.feedback @($fix.passed) 'owner'
}
# Add a check to checks.json proposedChecks for the owner to confirm; never to the confirmed checks.
function ProposeCheck($c,$reason) {
    $command = (@($c.exe) + @($c.args)) -join ' '
    # Refuse to write over a configuration that changed since this run read it.
    if ((Get-FileHash -LiteralPath $configFile).Hash -ne $settingsHash) { throw 'Check configuration changed during this run.' }
    $raw = [IO.File]::ReadAllText($configFile) | ConvertFrom-Json
    $same = @(@($raw.checks) + @($raw.proposedChecks) | Where-Object { $_ -and $_.id -ceq $c.id })
    if ($same.Count) {
        $listed = (@($same[0].exe) + @($same[0].args)) -join ' '
        if ($listed -cne $command) {
            Live proposed-check '' "The id $($c.id) already names another check; this one was not filed." -extra @{id=$c.id;state='not-possible'}
            $state.learned += "The proposed check was not filed: its id already names another check."
            return
        }
    } else {
        $entry = [ordered]@{id=$c.id;exe=$c.exe;args=@($c.args);expect='exit 0';reason=$reason}
        $raw | Add-Member -NotePropertyName proposedChecks -NotePropertyValue (@($raw.proposedChecks | Where-Object { $_ }) + $entry) -Force
        AtomicText $configFile ($raw | ConvertTo-Json -Depth 8)
        # Only proposedChecks changed; confirmed checks are untouched, and the guard follows the new file.
        $script:settingsHash = (Get-FileHash -LiteralPath $configFile).Hash
    }
    Live proposed-check '' $command -extra @{id=$c.id;state='proposed'}
    $state.learned += "Proposed check: $command. It runs only after you confirm it in checks.json."
}
# Record which gates let a problem through and which gate caught it (contract A12, A15).
function AddGap($category,$finding,$passed,$caughtBy) {
    $gapFile = LocalPath '.vibe-loop/review-gaps.md'
    $body = if ([IO.File]::Exists($gapFile)) { [IO.File]::ReadAllText($gapFile,$utf8) } else { "| ID | Missed | Passed by | Finding | When | Caught by |`r`n|---|---|---|---|---|---|`r`n" }
    $rows = @($body -split '\r?\n' | Where-Object { $_ -match '^\|\s*R-\d+\s*\|' })
    $next = [int](1 + (@($rows | ForEach-Object { [int]([regex]::Match($_,'R-(\d+)').Groups[1].Value) }) + 0 | Measure-Object -Maximum).Maximum)
    $category = LessonText $category 'uncategorised' 60
    $state.caught = @($state.caught | Where-Object { $_ }) + "$caughtBy"
    $said = LessonText $finding 'A problem the earlier gates passed.'
    $gates = (@($passed) | ForEach-Object { LessonText $_ '' 40 }) -join ', '
    $id = 'R-{0:D3}' -f $next
    # ponytail: keep the newest 20 rows; a dedicated store is worth it only if gaps need editing by hand.
    $rows = @($rows | Select-Object -Last 19) + "| $id | $category | $gates | $said | $([DateTime]::UtcNow.ToString('yyyy-MM-dd')) | $caughtBy |"
    $header = @($body -split '\r?\n' | Where-Object { $_ -and $_ -notmatch '^\|\s*R-\d+\s*\|' })
    AtomicText $gapFile (((@($header) + $rows) -join "`r`n") + "`r`n")
    Live gap '' $said -extra @{id=$id;category=$category;passed=@($passed);caughtBy=$caughtBy}
    $state.learned += "Caught by $caughtBy; missed by $gates ($category). Later reviews are told to look for it."
}
# The latest gaps for the reviewer and the Codex review: screened again on read, capped, naming the gates that missed them.
function GapNote {
    $gapFile = LocalPath '.vibe-loop/review-gaps.md'
    if (![IO.File]::Exists($gapFile)) { return '' }
    $rows = @([IO.File]::ReadAllLines($gapFile,$utf8) | Where-Object { $_ -match '^\|\s*R-\d+\s*\|' } | Select-Object -Last 5)
    if (!$rows.Count) { return '' }
    $items = foreach ($row in $rows) {
        $cells = $row -split '\|'
        "$(LessonText $cells[2].Trim() 'a miss' 60) (passed by $(LessonText $cells[3].Trim() 'earlier gates' 80)): $(LessonText $cells[4].Trim() 'text withheld')"
    }
    $note = " Earlier gates in this project let these problems through; look for misses like them: $($items -join '; ')."
    if ($note.Length -gt 1500) { $note = $note.Substring(0,1500) }
    return $note
}
# ---- Contract A15: lead agents, scouts, per-agent review, bans, learned enforcement, proof ----
# Every model call counts against the plan's approved cap.
function CountCall($label,$model,$chars) {
    # Refuse before recording: a call the budget blocks never ran and is not charged.
    if ($team.maxCalls -and [int]$state.callCount + 1 -gt $team.maxCalls) { throw "Call budget reached: this plan allows $($team.maxCalls) model calls." }
    $state.callCount = [int]$state.callCount + 1
    $state.promptChars = [long]$state.promptChars + $chars
    $state.calls = @($state.calls | Where-Object { $_ }) + [ordered]@{label=$label;model=$model;chars=$chars;at=[DateTime]::UtcNow.ToString("o")}
}
# A lead with scouts first writes its plan and up to n briefs; each scout is one read-only call whose findings are saved
# to the evidence folder and handed to the lead. The runner never starts more scouts than the approved number.
function Scouts($lead,$packet,$brief) {
    # The approved count is for the whole run: a lead plans and sends scouts once, not again on a later review round.
    $n = [int]$team.$lead.scouts
    if ($n -lt 1 -or $state.scoutsUsed.ContainsKey($lead)) { return '' }
    $state.scoutsUsed[$lead] = $n
    $planW = Role $lead "$packet Lead plan step. Before any work write your plan, then exactly $n briefs for read-only scouts; the owner approved $n. Each brief is one distinct, bounded question answered from the supplied files, with no overlap between briefs. Return fewer only if fewer distinct questions exist, and say why in reason. Return only JSON: {""plan"": text, ""scouts"": [{""objective"": text, ""output"": text, ""tools"": text, ""doNotCover"": text}], ""reason"": text}." $brief $lead @{phase='plan'} "$lead-plan"
    $reply = Answer $planW
    try { $spec = JsonAnswer $reply } catch { throw "The $lead returned no usable plan and scout briefs." }
    if ($spec.plan -isnot [string] -or !$spec.plan.Trim()) { throw "The $lead's plan is empty." }
    AtomicText (Join-Path $evidence "$($state.round)-$lead-plan.md") $spec.plan
    $briefs = @($spec.scouts | Where-Object { $_ })
    if ($briefs.Count -gt $n) {
        RunLog decision "The $lead asked for $($briefs.Count) scouts; the approved plan allows $n, so the rest were not run."
        $briefs = @($briefs | Select-Object -First $n)
    }
    $why = ''
    if ($briefs.Count -lt $n) {
        $rawWhy = "$($spec.reason)".Trim(); $why = LessonText $rawWhy 'no reason given' 200
        if (!$why) { $why = 'no reason given' }
        RunLog decision "The $lead sent $($briefs.Count) of $n approved scouts: $why"
    }
    $running = @()
    for ($i = 0; $i -lt $briefs.Count; $i++) {
        $b = $briefs[$i]
        $text = "Objective: $($b.objective). Output format: $($b.output). Tools: $($b.tools). Do not cover: $($b.doNotCover)."
        $running += Role scout "Lead plan: $($spec.plan) Brief: $text" "$($b.objective)" "$lead-scout-$($i + 1)" @{lead=$lead;process='subagent'}
    }
    $state.scouts = @($state.scouts | Where-Object { $_ }) + [ordered]@{lead=$lead;approved=$n;asked=@($spec.scouts | Where-Object { $_ }).Count;ran=$running.Count;reason=$why}
    $found = foreach ($w in $running) { $answer = Answer $w; "[.vibe-loop/evidence/$runId/$($state.round)-$($w.label).txt] $answer" }
    if (!$found) { return " Lead plan: $($spec.plan)" }
    return " Lead plan: $($spec.plan) Scout findings, each saved at the path shown; check every claim against the supplied files before relying on it: $($found -join ' ')"
}
# A lead's answer, reviewed by an independent Codex call before it is handed on, with up to fixRounds fixes.
function LeadAnswer($lead,$w,$packetForFix,$brief) {
    $answer = Answer $w
    if ($lead -notin 'builder','tester' -or !$team.$lead.review) { return $answer }
    # Every review sees the lead's paths as they are before this output: existing code and tests (from earlier rounds,
    # an earlier revision or the project itself) are not the agent's proposal. A fix round or a send-back also says what it asked.
    $current = [ordered]@{}; $budget = 40000
    foreach ($path in @((SnapshotFiles $(if ($lead -eq 'tester') { $tests } else { $sources })).Keys | Sort-Object)) {
        $text = DiffText $path
        if ($text.Length -gt $budget) { $text = '(not shown: over the review budget)' }
        $budget -= $text.Length
        $current[$path.Substring($root.Length+1).Replace([char]92,'/')] = $text
    }
    $roundContext = [Environment]::NewLine + "Current files in its paths, before this output: $($current | ConvertTo-Json -Compress)" +
        [Environment]::NewLine + "Code and tests already in these files are not this agent's proposal. Never ask it to remove or weaken an existing test; a test it may not change is out of scope for your findings."
    $asked = ''
    if ($state.round -gt 1) {
        $asked = if ($packet -and $packetForFix.StartsWith($packet)) { $packetForFix.Substring($packet.Length).Trim() } else { "$packetForFix" }
        $roundContext += [Environment]::NewLine + "This is round $($state.round). Earlier rounds' work is already in these files; judge only whether this output does what this round asked without breaking the plan."
    } elseif ($ownerWords) {
        $asked = $ownerWords.Trim()
        $roundContext += [Environment]::NewLine + "This revision fixes what the owner sent back. The earlier revision's work is already in these files; judge only whether this output does what was asked without breaking the plan."
    }
    if ($asked) {
        if ($asked.Length -gt 8000) { $asked = $asked.Substring(0,8000) }
        $roundContext += [Environment]::NewLine + "What this round asked: $asked"
    }
    for ($attempt = 0; ; $attempt++) {
        $prompt = "Per-agent review of one agent's output before it is handed on. You did not write it; read only." +
            [Environment]::NewLine + "Agent: $lead. Its brief: $brief" + [Environment]::NewLine + "Plan and criteria: $plan" +
            [Environment]::NewLine + "Its paths: $(if ($lead -eq 'tester') { $cfg.testPaths -join ', ' } else { $cfg.sourcePaths -join ', ' }). The tester owns tests; the builder never edits them.$roundContext" +
            [Environment]::NewLine + "Its proposed output (edits as JSON): $(if ($answer.Length -gt 60000) { $answer.Substring(0,60000) } else { $answer })" + [Environment]::NewLine +
            'Judge whether the output meets its brief and the criteria and stays within its paths. The checks run after this review; do not raise claims about test or check results. Raise FINDING only for something that breaks a numbered criterion, the round''s request, or the agent''s paths. Report any other behaviour change or edge case as "NOTE: <text>"; notes go to the final review and are not sent back. Report each problem as "FINDING: <project-relative path>:<line> - <problem>", an unsupported claim as "CLAIM: <claim>", a pattern agents must never write as "BAN: <regular expression> :: <message>". End with exactly one last line: "VERDICT: PASS" or "VERDICT: REVISE".'
        # A review must see all of what it passes: an output too large for one prompt is skipped, labelled, never half-read.
        $r = if ($answer.Length -gt 60000) {
            Live done "$lead-review" 'Output too large to review in one pass; the checks and the final review still run.' '' '' '' 'skipped' -extra @{lead=$lead;process='review';model=''}
            @{status='skipped';reason='output too large to review in one pass';items=@();bans=@()}
        } else { CodexCall "$lead-review" $prompt @{lead=$lead} }
        $state.agentReviews = @($state.agentReviews | Where-Object { $_ }) + [ordered]@{lead=$lead;round=$state.round;attempt=$attempt;status=$r.status;reason=$r.reason;claims=@($r.claims | Where-Object { $_ });notes=@($r.notes | Where-Object { $_ })}
        foreach ($ban in $r.bans) { $script:banIdeas += [ordered]@{pattern=$ban.pattern;message=$ban.message;caughtBy="$lead-review"} }
        if ($r.status -ne 'findings') { return $answer }
        AddGap "$lead self-check" ($r.items[0] -replace '^(.+?:\d+\s+-\s*|CLAIM:\s*)','') @($lead) "$lead-review"
        # Fix rounds are per lead per round (A15/A17); maxRounds and maxCalls bound the whole run.
        $fixKey = "$lead/$($state.round)"
        if ([int]$state.fixUsed[$fixKey] -ge $team.fixRounds) { throw "The $lead's own review still finds problems after $($team.fixRounds) fix round(s) in round $($state.round): $($r.items -join '; ')" }
        $state.fixUsed[$fixKey] = [int]$state.fixUsed[$fixKey] + 1
        Live handoff '' ($r.items -join '; ') "$lead-review" $lead
        $answer = Answer (Role $lead "$packetForFix An independent review of your proposed output found these problems. Return the complete corrected output in the same format. Problems: $($r.items -join [Environment]::NewLine) Your previous output: $answer" 'Fix what the review found.' $lead @{phase='fix'} "$lead-fix$($state.round)-$($attempt + 1)")
    }
}
# The per-agent reviews whose latest result passed (a later skip does not count as a pass).
function PassedAgentReviews { @($state.agentReviews | Where-Object { $_ } | Group-Object { $_.lead } | ForEach-Object { $_.Group[-1] } | Where-Object { $_.status -eq 'pass' } | ForEach-Object { "$($_.lead)-review" }) }
# Bans: deterministic text rules, no model call. Project rules from .vibe-loop/bans.json and approved global ones.
function BanFile { LocalPath '.vibe-loop/bans.json' }
function LoadBans {
    $file = BanFile
    if (![IO.File]::Exists($file)) {
        # The built-in rule from the video is offered once, off until the owner turns it on.
        $builtin = [ordered]@{bans=@([ordered]@{id='no-workaround-comments';pattern='(?i)(//|#|/\*|<!--).*\b(workaround|hack|for now|temporary fix|quick fix)\b';paths=@();message="Don't justify the workaround. Fix the real problem instead.";fix='Remove the comment and fix the cause it explains away.';state='proposed';source='builtin';proof=$null})}
        AtomicText $file ($builtin | ConvertTo-Json -Depth 6)
        Live learned '' "Optional rule: Don't justify the workaround. Fix the real problem instead. It is off until you set it to on in .vibe-loop/bans.json." -extra @{id='no-workaround-comments';type='ban';state='proposed'}
    }
    $project = @(([IO.File]::ReadAllText($file) | ConvertFrom-Json).bans | Where-Object { $_ -and $_.state -eq 'on' })
    $global = @()
    $vibeHome = if ($env:VIBE_LOOP_HOME) { $env:VIBE_LOOP_HOME } else { Join-Path $HOME '.vibe-loop' }
    $globalFile = Join-Path $vibeHome 'bans.json'
    if ([IO.File]::Exists($globalFile)) { try { $global = @(([IO.File]::ReadAllText($globalFile) | ConvertFrom-Json).bans | Where-Object { $_ -and $_.state -eq 'on' }) } catch { RunLog failed 'The global bans file could not be read; global bans were skipped.' } }
    return @($project) + @($global)
}
function BanRegex($pattern) { New-Object Text.RegularExpressions.Regex($pattern,[Text.RegularExpressions.RegexOptions]::Multiline,[TimeSpan]::FromSeconds(1)) }
# Every hit, cited as path:line, so it routes like a finding (tester for test paths, builder otherwise).
function RunBans($bans) {
    $hits = @()
    foreach ($ban in $bans) {
        # A rule that cannot be evaluated must not read as a clean scan.
        try { $rx = BanRegex $ban.pattern } catch { throw "Ban $($ban.id) has an invalid pattern. Fix it or set it off in .vibe-loop/bans.json." }
        $scope = if (@($ban.paths | Where-Object { $_ }).Count) { @($ban.paths | ForEach-Object { LocalPath $_ }) } else { $sources }
        foreach ($path in @((SnapshotFiles $scope).Keys | Sort-Object)) {
            $text = DiffText $path
            if ($text -like '(binary file*' -or $text -eq '(deleted)') { continue }
            $n = 0
            foreach ($line in ($text -split '\r?\n')) {
                $n++
                try { $hit = $rx.IsMatch($line) } catch { throw "Ban $($ban.id) timed out on $($path.Substring($root.Length + 1)):$n. Simplify its pattern or set it off." }
                if ($hit) { $hits += "$($path.Substring($root.Length + 1)):$n - ban $($ban.id): $($ban.message) Fix: $($ban.fix)" }
            }
        }
    }
    return $hits
}
# Learned enforcement: proven project tests and bans are adopted; anything else is proposed or noted with a reason.
function LearnedFile { LocalPath '.vibe-loop/learned.json' }
function LoadLearned { $file = LearnedFile; if ([IO.File]::Exists($file)) { @(([IO.File]::ReadAllText($file) | ConvertFrom-Json).items | Where-Object { $_ }) } else { @() } }
function SaveLearned($items) { AtomicText (LearnedFile) ([ordered]@{items=@($items)} | ConvertTo-Json -Depth 8) }
function NextLearnedId($items,$prefix) {
    $high = (@($items | ForEach-Object { if ($_.id -match "^$prefix-(\d+)$") { [int]$Matches[1] } }) + 0 | Measure-Object -Maximum).Maximum
    return '{0}-{1:D3}' -f $prefix,([int]$high + 1)
}
function RecordLearned($item) {
    $items = @(LoadLearned) + $item
    SaveLearned $items
    Live learned '' $item.text -extra @{id=$item.id;type=$item.type;state=$item.state;proof=$item.proof;finding=$item.finding;caughtBy=$item.caughtBy}
    $state.learnedItems = @($state.learnedItems | Where-Object { $_ }) + $item
    $state.learned = @($state.learned | Where-Object { $_ }) + $(switch ($item.state) {
        'adopted' { "Adopted $($item.type) $($item.id): $($item.text) Undo with Undo -Item $($item.id)." }
        'proposed' { "Proposed $($item.type) $($item.id) for you to confirm: $($item.text)" }
        default { "Note only: $($item.text)" }
    })
}
# Run the confirmed checks with the given files put back to their text before the fix, then restore the fix.
function ChecksBefore($preFix) {
    # Restore byte for byte afterwards (a BOM survives), and try every file even when one fails.
    $now = @{}
    foreach ($path in $preFix.Keys) { $now[$path] = if ([IO.File]::Exists($path)) { [IO.File]::ReadAllBytes($path) } else { $null } }
    $watch = SnapshotFiles ($sources + $tests)
    $exits = [ordered]@{}
    try {
        foreach ($path in $preFix.Keys) { if ($null -eq $preFix[$path]) { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } } else { AtomicText $path $preFix[$path] } }
        foreach ($check in $cfg.checks) { $exits[$check.id] = (RunCheck $check).exit }
    } finally {
        $failedRestore = @()
        foreach ($path in $now.Keys) {
            try { if ($null -eq $now[$path]) { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } } else { [IO.File]::WriteAllBytes($path,$now[$path]) } }
            catch { $failedRestore += $path.Substring($root.Length + 1) }
        }
        if ($failedRestore.Count) { throw "Could not put the fix back after the proof run: $($failedRestore -join ', ')." }
    }
    # The proof ran the checks on the live project: anything else they changed would survive unseen.
    $after = SnapshotFiles ($sources + $tests)
    $stray = @(@($after.Keys) + @($watch.Keys) | Sort-Object -Unique | Where-Object { $after[$_] -ne $watch[$_] })
    if ($stray.Count) { throw "The proof run changed files it could not put back: $(($stray | ForEach-Object { $_.Substring($root.Length + 1) }) -join ', ')." }
    return $exits
}
# New test files from a fix round become candidates; preFix maps each file the builder changed to its text before the fix.
function AddLearnCandidates($testWrites,$preFix,$finding,$caughtBy,$baseline) {
    foreach ($path in @($testWrites.Keys)) {
        if (!$baseline.ContainsKey($path)) { $script:learnTests += [ordered]@{path=$path;preFix=$preFix;finding="$finding";caughtBy=$caughtBy} }
    }
    $script:lastPreFix = $preFix
}
# Called after the checks pass again: prove each candidate learned test and ban against the state before its fix.
function ProveLearning {
    $items = @(LoadLearned)
    foreach ($c in @($script:learnTests)) {
        if ($state.learnedCount -ge 3) { break }
        $state.learnedCount++
        $rel = $c.path.Substring($root.Length + 1)
        # The new test must be the cause: a check fails on the pre-fix code with the test and passes on it without the test.
        $with = ChecksBefore $c.preFix
        $withoutState = @{}; foreach ($k in $c.preFix.Keys) { $withoutState[$k] = $c.preFix[$k] }
        $withoutState[$c.path] = $null
        $without = ChecksBefore $withoutState
        $caught = @($with.Keys | Where-Object { $with[$_] -ne 0 -and $without[$_] -eq 0 })
        if ($caught.Count) {
            RecordLearned ([ordered]@{id=(NextLearnedId $items 'T');type='test';state='adopted';path=$rel;checks=@($caught);text="Test $rel, run by check $($caught -join ', '), enforces: $(LessonText $c.finding 'the reviewed fix')";proof=[ordered]@{before="check $($caught -join ', ') failed before the fix because of this test, and passed before the fix without it";after='all confirmed checks pass with the fix'};finding=(LessonText $c.finding '');caughtBy=$c.caughtBy;run=$runId})
        } else {
            RecordLearned ([ordered]@{id=(NextLearnedId $items 'T');type='test';state='note-only';path=$rel;text="The new test $rel did not make any check fail on the code before the fix, so it does not enforce the finding; it stays as an ordinary test.";proof=$null;finding=(LessonText $c.finding '');caughtBy=$c.caughtBy;run=$runId})
        }
        $items = @(LoadLearned)
    }
    $script:learnTests = @()
    foreach ($b in @($script:banIdeas)) {
        if ($state.learnedCount -ge 3) { break }
        $state.learnedCount++
        $id = NextLearnedId $items 'B'
        $note = { param($why) RecordLearned ([ordered]@{id=$id;type='ban';state='note-only';text=$why;proof=$null;finding='';caughtBy=$b.caughtBy;run=$runId}) }
        # The pattern itself is stored and shown to reviewers, so it is screened like a command.
        if (!(SafeCommandText $b.pattern)) { & $note 'A suggested ban held a credential or link and was not kept.'; $items = @(LoadLearned); continue }
        try { $rx = BanRegex $b.pattern } catch { & $note "The suggested ban is not a valid pattern: $(LessonText $b.message 'no message')"; $items = @(LoadLearned); continue }
        # Line by line, as RunBans checks: it matched a line before the fix, and matches no line in scope after it.
        $matchedBefore = $false
        try {
            foreach ($text in @($script:lastPreFix.Values | Where-Object { $_ })) { foreach ($line in ($text -split '\r?\n')) { if ($rx.IsMatch($line)) { $matchedBefore = $true } } }
            $hitsNow = @(RunBans @([pscustomobject]@{id=$id;pattern=$b.pattern;paths=@();message='';fix=''})).Count
        } catch { & $note 'The suggested ban could not be evaluated in time.'; $items = @(LoadLearned); continue }
        $entry = [ordered]@{id=$id;pattern=$b.pattern;paths=@();message=(LessonText $b.message 'A banned pattern.' 200);fix='Write it the way the fix did.';state='proposed';source='learned';proof=$null}
        if ($matchedBefore -and !$hitsNow) {
            $entry.state = 'on'
            $entry.proof = [ordered]@{before='matched a line before the fix';after='matches no line in scope after the fix'}
        }
        $raw = [IO.File]::ReadAllText((BanFile)) | ConvertFrom-Json
        if (@($raw.bans).Count -ge 50) { & $note 'The project ban list is full (50 rules), so this ban was not kept. Remove some first.'; $items = @(LoadLearned); continue }
        $raw.bans = @($raw.bans | Where-Object { $_ }) + $entry
        AtomicText (BanFile) ($raw | ConvertTo-Json -Depth 6)
        RecordLearned ([ordered]@{id=$id;type='ban';state=$(if ($entry.state -eq 'on') { 'adopted' } else { 'proposed' });pattern=$b.pattern;text="Ban: $($entry.message)";proof=$entry.proof;finding='';caughtBy=$b.caughtBy;run=$runId})
        $items = @(LoadLearned)
    }
    $script:banIdeas = @()
}
# The proof bundle: what was run and what it showed, judged against the criteria (diff secondary).
function WriteProof($results) {
    $criteria = (@($plan -split '\r?\n' | Where-Object { $_ -notmatch '^\s*ROUTE\s*:' }) -join "`n").Trim()
    $checks = foreach ($id in $results.Keys) {
        $r = $results[$id]
        $file = ".vibe-loop/evidence/$runId/$($state.round)-check-$id.txt"
        AtomicText (LocalPath $file) ("$($r.stdout)`r`n$($r.stderr)")
        # Check output can print credentials; screen each line before it reaches a review prompt.
        $tail = (@(("$($r.stdout)`n$($r.stderr)") -split '\r?\n' | Where-Object { $_.Trim() }) | Select-Object -Last 15 | ForEach-Object { HideSensitive $_ 400 }) -join "`n"
        [ordered]@{id=$id;command=((@($r.exe) + @($r.args)) -join ' ');exit=$r.exit;tail=$tail;file=$file}
    }
    $proof = [ordered]@{criteria=$criteria;checks=@($checks);bans=@($activeBans | ForEach-Object { [ordered]@{id=$_.id;message=$_.message} });rounds=@($state.proofRounds | Where-Object { $_ });execution=[ordered]@{note='How this run went, recorded by the runner: every model call in order with its start time, calls per role, and each check round.';callCount=[int]$state.callCount;calls=@($state.calls | Where-Object { $_ } | ForEach-Object { [ordered]@{label=$_.label;model=$_.model;at=$_.at} });callsByRole=[ordered]@{};steps=@($state.history | ForEach-Object { [ordered]@{step=$_.node;round=$_.round;at=$_.utc} })};learned=@($state.learnedItems | Where-Object { $_ });agentReviews=@($state.agentReviews | Where-Object { $_ });proposedChecks=[ordered]@{note='Proposed in checks.json, not run: each waits for the owner to confirm it.';items=@(@(([IO.File]::ReadAllText($configFile) | ConvertFrom-Json).proposedChecks) | Where-Object { $_ } | ForEach-Object { [ordered]@{id=$_.id;command=HideSensitive ((@($_.exe) + @($_.args)) -join ' ') 300} })}}
    foreach ($c in @($state.calls | Where-Object { $_ })) { $role = $c.label -replace '-(scout|fix)\S*$',''; $proof.execution.callsByRole[$role] = 1 + [int]$proof.execution.callsByRole[$role] }
    $state.proofFile = ".vibe-loop/evidence/$runId/proof.json"
    AtomicText (LocalPath $state.proofFile) ($proof | ConvertTo-Json -Depth 8)
    $state.proof = [ordered]@{criteria=$criteria;checks=@($checks | ForEach-Object { [ordered]@{id=$_.id;command=$_.command;exit=$_.exit;file=$_.file} });file=$state.proofFile}
    $text = $proof | ConvertTo-Json -Depth 8 -Compress
    if ($text.Length -gt 20000) { $text = $text.Substring(0,20000) }
    return " Proof bundle (judge this proof against the numbered criteria; the diff is secondary): $text"
}
# notes.cjs (contract A7) owns the global notes store under VIBE_LOOP_HOME.
# Contract A14: the runner's own steps in the session log, mirrored as log events.
function RunLog($kind,$text) {
    if (!$sessionLogDir) { return }
    try {
        # The runner's own labels (review/target-line, check/suite) are not paths; say them as words before screening.
        $text = $text -replace '\b(review|missing-evidence|check|target|ban|codex|bans)/','$1 '
        # Hide only the unsafe words (a path, a credential) and keep the rest; a runner line is never withheld whole.
        $clean = AddLogLine $sessionLogDir $kind (HideSensitive $text 300)
        if (!$clean) { $clean = AddLogLine $sessionLogDir $kind 'Entry withheld: its text looked sensitive.' }
        Live log '' $clean -extra @{entry=$kind}
    } catch { }
}
function Notes([string[]]$argv) {
    $script = Join-Path $kit 'notes.cjs'
    if (![IO.File]::Exists($script)) { return @{exit=-1;stdout='';stderr='notes.cjs not found'} }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
    $info.Arguments = (@($script) + $argv | ForEach-Object { QuoteArg $_ }) -join ' '
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = $utf8
    $info.StandardErrorEncoding = $utf8
    $p = [Diagnostics.Process]::Start($info)
    try {
        $err = $p.StandardError.ReadToEndAsync()
        $out = $p.StandardOutput.ReadToEndAsync()
        # A stalled notes process must not hold the run past its time limit.
        if (!$p.WaitForExit(30000)) { try { $p.Kill() } catch { }; return @{exit=-2;stdout='';stderr='notes.cjs did not finish in 30 seconds'} }
        return @{exit=$p.ExitCode;stdout=$out.Result.Trim();stderr=$err.Result.Trim()}
    } finally { $p.Dispose() }
}
# Contract A22: obstacle reports are proposed notes for the owner, at most 3 a run, never adopted, never filed twice.
function FileObstacles {
    $existingNotes = "$(if ([IO.File]::Exists($memory)) { [IO.File]::ReadAllText($memory) })`n$((Notes @('read')).stdout)"
    foreach ($o in @($script:obstacles | Where-Object { $_ } | Select-Object -First 3)) {
        if ($existingNotes.Contains("| $($o.text) |")) { $state.report += [Environment]::NewLine + "Obstacle reported by the $($o.role) is already a note: $($o.text)"; continue }
        $c = Notes @('classify','--text',$o.text,'--project',$root)
        if ($c.exit -eq 0) {
            $filed = Notes @('propose','--text',$o.text,'--applies','Tool or environment','--evidence',"Reported by the $($o.role), run $([DateTime]::UtcNow.ToString('yyyy-MM-dd'))",'--project',$root)
            if ($filed.exit -eq 0 -and $filed.stdout -match '^G-\d+$') {
                $known = (Notes @('read')).stdout -match "(?m)^\|\s*$($filed.stdout)\s*\|\s*approved\s*\|"
                Live note '' $o.text -extra @{scope='global';id=$filed.stdout;state=$(if ($known) { 'approved' } else { 'proposed' });source='agent';needsOwner=!$known}
                $state.report += [Environment]::NewLine + $(if ($known) { "Obstacle reported by the $($o.role), already a global note ($($filed.stdout)). $($o.text)" } else { "Obstacle reported by the $($o.role), held for you as global note $($filed.stdout). $($o.text)" })
                continue
            }
            if ($filed.exit -eq 3) { $state.report += [Environment]::NewLine + "Obstacle reported by the $($o.role) was not saved: $($filed.stderr)"; continue }
        }
        $state.report += [Environment]::NewLine + "Obstacle reported by the $($o.role): " + (AppendLesson proposed 'Tool or environment' $o.text "Reported by the $($o.role) (run $runId)." 'Environment changes' 'agent')
    }
    $script:obstacles = @()
}
function ReportProposals {
    FileObstacles
    if (!$proposals.Count) { return }
    while ($proposals.Count) {
        $idea = $proposals[0]
        $proposals.RemoveAt(0)
        if ($idea -cmatch '^Global: (.+)$') {
            $idea = $Matches[1]
            $filed = Notes @('propose','--text',$idea,'--applies','Reviewing similar work','--evidence',"Reviewer run $([DateTime]::UtcNow.ToString('yyyy-MM-dd'))",'--project',$root)
            if ($filed.exit -eq 0 -and $filed.stdout -match '^G-\d+$') {
                # notes.cjs returns the existing ID for repeated text; it may already be approved.
                $known = (Notes @('read')).stdout -match "(?m)^\|\s*$($filed.stdout)\s*\|\s*approved\s*\|"
                $noteState = if ($known) { 'approved' } else { 'proposed' }
                Live note '' $idea -extra @{scope='global';id=$filed.stdout;state=$noteState;source='reviewer';needsOwner=!$known}
                $state.report += [Environment]::NewLine + $(if ($known) { "Global note $($filed.stdout) already approved. $idea" } else { "Proposed global note $($filed.stdout). $idea" })
                continue
            }
            if ($filed.exit -eq 3) {
                Live note '' $filed.stderr -extra @{scope='global';id='';state='refused';source='reviewer';needsOwner=$false}
                $state.report += [Environment]::NewLine + "Global note not saved. $($filed.stderr)"
                continue
            }
            # Exit 2 (names this project) or no notes store: it is a project lesson.
        }
        $state.report += [Environment]::NewLine + (AppendLesson proposed 'Reviewing similar work' $idea "Reviewer (run $runId)." 'Project rules change')
    }
    $state.report += ' To approve a proposal, ask either assistant to approve its ID, for example: approve L-007.'
}
function RunCheck($check) {
    $name = [string]$check.exe
    $params = @($check.args)
    # npm on Windows is a cmd shim. Use its real JavaScript entry point.
    if ($name -eq 'npm') {
        $shim = (Get-Command npm.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $entry = Join-Path (Split-Path $shim) 'node_modules\npm\bin\npm-cli.js'
        if (![IO.File]::Exists($entry)) { throw "Missing npm entry point: $entry" }
        $name = 'node.exe'
        $params = @($entry) + $params
    }
    $exe = (Get-Command $name -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ([IO.Path]::GetExtension($exe) -ne '.exe') { throw "Check needs a native executable: $name" }
    return (Collect (Launch $exe $params '' $check.id))
}

try {
    if ($ApprovedPlan -and !$LiveEvents) { throw 'An approved plan runs only from its live session. Approve it in chat.' }
    if ($LiveEvents) {
        $eventsPath = [IO.Path]::GetFullPath($LiveEvents)
        $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
        if (![IO.Path]::IsPathRooted($LiveEvents) -or !$eventsPath.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or
            $eventsPath.StartsWith("$root\",[StringComparison]::OrdinalIgnoreCase) -or $eventsPath -notmatch '\.jsonl$' -or $eventsPath.Substring(2).Contains(':')) {
            throw 'LiveEvents must be a new .jsonl file in the temporary directory outside the project.'
        }
        Plain $eventsPath
        if ((Get-Item -LiteralPath $eventsPath -Force -ErrorAction SilentlyContinue).LinkType -eq 'HardLink') { throw 'LiveEvents must be an ordinary file.' }
        $openMode = if ($ApprovedPlan) { [IO.FileMode]::Open } else { [IO.FileMode]::CreateNew }
        # Hold the only write handle while reading the approval, so two runners cannot both claim it.
        $stream = [IO.File]::Open($eventsPath,$openMode,'ReadWrite','Read')
        if ($ApprovedPlan) {
            $reader = New-Object IO.StreamReader($stream,$utf8,$true,4096,$true)
            $latestProposal = $null
            while ($null -ne ($line = $reader.ReadLine())) {
                if (!$line.Trim()) { continue }
                $entry = $line | ConvertFrom-Json
                # Only a start after the latest approval uses it up; a send-back session holds several approvals.
                if ($entry.kind -eq 'proposal') { $latestProposal = $entry; $approvedProposal = $null; $used = $false }
                elseif ($entry.kind -eq 'approved') {
                    if (!$latestProposal -or $entry.revision -ne $latestProposal.revision) { throw 'Approval does not match the displayed proposal.' }
                    # A repeated approval of a revision that already ran does not make it runnable again.
                    if (!($approvedProposal -eq $latestProposal -and $used)) { $approvedProposal = $latestProposal; $approvedEntry = $entry; $used = $false }
                }
                elseif ($entry.kind -eq 'start' -and $approvedProposal) { $used = $true }
            }
            $reader.Dispose()
            # The session manifest that loop.ps1 writes names the project and engine the approval belongs to.
            $manifestPath = Join-Path ([IO.Path]::GetDirectoryName($eventsPath)) 'session.json'
            if ([IO.File]::Exists($manifestPath)) {
                $owner = [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
                if (![string]::Equals(([string]$owner.project).TrimEnd('\'),$root,[StringComparison]::OrdinalIgnoreCase) -or $owner.engine -ne $Engine) { throw 'This approval belongs to another project or engine.' }
            }
            if ($used) { throw 'This approval was already used by a run. Publish and approve a fresh proposal.' }
            if (!$approvedProposal) { throw 'The displayed revision has not been approved. Approve it in chat first.' }
            # Without these the runner cannot attest to the approved task, plan or checks.
            foreach ($field in 'task','planHash','checksHash') {
                if ($approvedProposal.$field -isnot [string] -or !$approvedProposal.$field) { throw "The approved proposal lacks $field. Publish a fresh proposal." }
            }
            if ($approvedProposal.task -cne $Task) { throw 'The task differs from the approved task.' }
            [void]$stream.Seek(0,[IO.SeekOrigin]::End)
        }
        $eventWriter = New-Object IO.StreamWriter($stream,$utf8)
        $eventWriter.AutoFlush = $true
        Live start '' $Task
        # The approval is claimed. From here the controller's Log and Undo append too (A14), so reopen for
        # OS-level atomic appends shared with other writers; one large buffer keeps each line one write.
        $eventWriter.Dispose()
        $stream = New-Object IO.FileStream($eventsPath,[IO.FileMode]::Append,[Security.AccessControl.FileSystemRights]::AppendData,[IO.FileShare]'ReadWrite',65536,[IO.FileOptions]::None)
        $eventWriter = New-Object IO.StreamWriter($stream,$utf8,65536)
        $eventWriter.AutoFlush = $true
    }
    if (!(Test-Path -LiteralPath $root -PathType Container)) { throw 'Choose an existing project directory.' }
    if (!$root -or $root -eq $HOME -or $root -eq [IO.Path]::GetPathRoot("$root\").TrimEnd('\')) { throw 'Choose a project folder.' }
    Plain $root
    $checkpoint = LocalPath '.vibe-loop/run.json'
    $configFile = LocalPath '.vibe-loop/checks.json'
    $memory = LocalPath '.vibe-loop/lessons.md'
    $lockPath = LocalPath '.vibe-loop/run.lock'
    # Contract A14: the orchestrator writes the session log while workers run; the change guard skips it.
    $sessionsRoot = LocalPath '.vibe-loop/sessions'
    if ($eventsPath -and [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($eventsPath)) -match '^vibe-graph-([a-f0-9]{32})$') { $sessionLogDir = LocalPath ".vibe-loop/sessions/$($Matches[1])" }
    try { $lock = [IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None') }
    catch [IO.IOException] { throw 'Another run is using this project. Wait for it to finish, then publish a fresh proposal.' }
    $setup = $true
    $settingsHash = (Get-FileHash -LiteralPath $configFile).Hash
    $configText = if ($approvedProposal.checksHash) { ReadApprovedText $configFile $approvedProposal.checksHash 'checks' }
                  else { [IO.File]::ReadAllText($configFile) }
    $cfg = $configText | ConvertFrom-Json
    foreach ($field in 'sourcePaths','testPaths') {
        if ($cfg.$field -isnot [array] -or !$cfg.$field.Count -or
            @($cfg.$field | Where-Object { $_ -isnot [string] -or !$_.Trim() }).Count) { throw "Confirm at least one project path in $field in checks.json." }
    }
    if (!$cfg.checks.Count) {
        $state.report = 'Confirm a command in .vibe-loop/checks.json. Move a suitable proposed check into checks.'
        Node 'SETUP NEEDED' $state.report
        Write-Output "SETUP NEEDED. $($state.report)"
        exit 2
    }
    foreach ($field in 'maxRounds','minutesPerCall','minutesTotal') {
        $value = $cfg.$field
        $numeric = $value -is [int] -or $value -is [long] -or $value -is [double] -or $value -is [decimal]
        # Infinity and NaN pass the other tests and would switch the round and send-back limits off.
        if ($value -is [double] -and ([double]::IsInfinity($value) -or [double]::IsNaN($value))) { $numeric = $false }
        if ($numeric -and $field -eq 'minutesPerCall' -and $value * 60 -lt 0.5) { throw 'Raise minutesPerCall in checks.json to allow at least one rounded second.' }
        if (!$numeric -or ($field -eq 'maxRounds' -and [math]::Truncate($value) -ne $value) -or $value -le 0) {
            throw "Set $field to a positive number in checks.json. maxRounds must be a whole number."
        }
    }
    $stallMinutes = 6
    if ($cfg.PSObject.Properties['stallMinutes']) {
        $stallMinutes = $cfg.stallMinutes
        if (($stallMinutes -isnot [int] -and $stallMinutes -isnot [long] -and $stallMinutes -isnot [double] -and $stallMinutes -isnot [decimal]) -or $stallMinutes -le 0 -or
            ($stallMinutes -is [double] -and ([double]::IsInfinity($stallMinutes) -or [double]::IsNaN($stallMinutes)))) { throw 'Set stallMinutes to a positive number in checks.json.' }
    }
    $heartbeatSeconds = if ($env:VIBE_HEARTBEAT_SECONDS) { [double]$env:VIBE_HEARTBEAT_SECONDS } else { 30 }
    try {
        [void]$started.AddMinutes($cfg.minutesPerCall)
        $deadline = $started.AddMinutes($cfg.minutesTotal)
    } catch { throw 'Choose smaller positive minute limits in checks.json.' }
    $specialistLimit = 1
    if ($cfg.PSObject.Properties['maxSpecialistCalls']) {
        $specialistLimit = $cfg.maxSpecialistCalls
        if (($specialistLimit -isnot [int] -and $specialistLimit -isnot [long]) -or $specialistLimit -notin 0,1) {
            throw 'Set maxSpecialistCalls to the integer 0 or 1 in checks.json.'
        }
    }
    $ids = @{}
    foreach ($c in $cfg.checks) {
        if ($c.id -notmatch '^[a-zA-Z0-9_.-]+$' -or $ids.ContainsKey($c.id) -or !$c.exe -or
            $c.expect -isnot [string] -or $c.expect -cne 'exit 0' -or $c.args -isnot [array]) { throw 'Invalid check. Confirm unique IDs, executable, args array and expect exit 0.' }
        foreach ($arg in $c.args) { if ($arg -isnot [string]) { throw "Non-string argument in $($c.id)" } }
        $ids[$c.id] = $true
    }
    $sources = @($cfg.sourcePaths | ForEach-Object { LocalPath $_ })
    $tests = @($cfg.testPaths | ForEach-Object { LocalPath $_ })
    $setup = $false
    $runId = [guid]::NewGuid().ToString('N')
    $evidence = LocalPath ".vibe-loop/evidence/$runId"
    [void][IO.Directory]::CreateDirectory($evidence)
    $state.evidence = $evidence
    $workerTemp = Join-Path ([IO.Path]::GetTempPath()) "vibe-workers-$runId"
    [void][IO.Directory]::CreateDirectory($workerTemp)
    $workerPrefix = @()
    $native = Get-Command "$Engine.exe" -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($native) { $workerExe = $native.Source }
    elseif ($Engine -eq 'claude') {
        $shim = (Get-Command claude.cmd -CommandType Application | Select-Object -First 1).Source
        $workerExe = Join-Path (Split-Path $shim) 'node_modules\@anthropic-ai\claude-code\bin\claude.exe'
        if (![IO.File]::Exists($workerExe)) { throw 'Cannot find the native Claude Code CLI executable.' }
    }
    else {
        $codexCli = FindCodex
        if (!$codexCli) { throw 'Cannot find Codex CLI entry point.' }
        $workerExe = $codexCli.exe
        $workerPrefix = $codexCli.prefix
    }
    $settings = $cfg | ConvertTo-Json -Depth 6
    if ($ApprovedPlan) {
        $approvedPath = (Get-Item -Force -LiteralPath $ApprovedPlan).FullName
        Plain $approvedPath
        $plan = ReadApprovedText $approvedPath $approvedProposal.planHash 'plan'
        if (!$plan.Trim()) { throw 'Approved plan is empty.' }
        $state.planSource = 'approved'
        $state.approvedRevision = [int]$approvedProposal.revision
        $state.planHash = $approvedProposal.planHash
    } else {
        $global = Notes @('read')
        $globalNotes = if ($global.exit -eq 0 -and $global.stdout) { "Global notes (true in any project): $($global.stdout)" } else { 'Global notes: none.' }
        $recentRuns = @(MeasurementSummary $root '' '' 5)
        $sizing = if ($recentRuns.Count) { " Recent runs in this project (data for sizing, not rules): $($recentRuns -join ' | ')." } else { '' }
        $plan = Answer (Role planner "Read the eligible lessons first. $globalNotes$sizing After the numbered plan append one ROUTE: line containing compact JSON with graph (standard or investigate-first), reason (the evidence or uncertainty behind your choice), and builder, tester, reviewer (text briefs). Prefer standard when the evidence already identifies the relevant boundary. Confirmed scope and checks: $settings" 'Choose a route and assign briefs against the confirmed checks.')
    }
    # Contract A10: the AMBITION line serves the approval binding and the reviewer only; workers never see it.
    # Contract A11: so does the OWNERFIX line (what to learn from a send-back).
    $control = @{}
    foreach ($name in 'AMBITION','OWNERFIX','INTENTFIX','MODE','TEAM') {
        $found = @($plan -split '\r?\n' | Where-Object { $_ -match "^\s*$name\s*:" })
        if ($found.Count -gt 1) { throw "The plan has more than one $name line." }
        $value = if ($found.Count) { ($found[0] -replace "^\s*$name\s*:\s*",'').Trim() } else { $null }
        # MODE is a plain word (contract A13); the others are compact JSON.
        $control[$name] = if ($null -eq $value -or $name -eq 'MODE') { $value } else { $value | ConvertFrom-Json }
    }
    $ambition = $control.AMBITION
    $ownerFix = $control.OWNERFIX
    $intentFix = $control.INTENTFIX
    $plan = @($plan -split '\r?\n' | Where-Object { $_ -notmatch '^\s*(AMBITION|OWNERFIX|INTENTFIX|MODE|TEAM)\s*:' }) -join [Environment]::NewLine
    # Contract A15/A17: the approved team sizes (loop.ps1 fills them from the size table); a direct run has no scouts, per-agent reviews, fix rounds or call cap.
    # Only an approved plan can size the team; a direct run's planner cannot authorise its own scouts or reviews.
    $team = if ($ApprovedPlan) { $control.TEAM } else { $null }
    if ($ApprovedPlan) {
        $plannedTeam = if ($team) { $team | ConvertTo-Json -Compress -Depth 4 } else { '' }
        $shownTeam = if ($approvedProposal.PSObject.Properties['team']) { $approvedProposal.team | ConvertTo-Json -Compress -Depth 4 } else { '' }
        if ($plannedTeam -cne $shownTeam) { throw "The approved plan's team differs from the displayed proposal. Publish a fresh proposal." }
    }
    if (!$team) { $team = '{"builder":{"scouts":0,"review":false},"tester":{"scouts":0,"review":false},"reviewer":{"scouts":0},"fixRounds":0,"maxCalls":0,"ownerReview":true}' | ConvertFrom-Json }
    $state.team = $team
    $script:learnTests = @(); $script:banIdeas = @(); $script:lastPreFix = @{}; $script:obstacles = @()
    $state.learnedCount = 0
    $state.scoutsUsed = @{}; $state.fixUsed = @{}
    if ($ApprovedPlan) {
        $plannedMode = if ($control.MODE) { $control.MODE } else { 'autonomous' }
        $shownMode = if ($approvedProposal.mode) { $approvedProposal.mode } else { 'autonomous' }
        if ($plannedMode -cne $shownMode) { throw "The approved plan's mode differs from the displayed proposal. Publish a fresh proposal." }
        $state.mode = $plannedMode
        $state.startedBy = if ($approvedEntry.by) { $approvedEntry.by } else { 'owner' }
        if ($plannedMode -eq 'review-first' -and $state.startedBy -ne 'owner') { throw 'This revision is review-first: only the owner can start it.' }
    }
    $reviewAmbition = ''
    if ($ambition -and ("$($ambition.target)".Trim() -or "$($ambition.check)".Trim())) {
        $reviewAmbition = " Stated target: $($ambition.target). Stated check: $($ambition.check). Report against the stated target and check; say plainly if the target was missed. Before the verdict write exactly one line TARGET: met - <evidence> or TARGET: missed - <evidence>."
    }
    $routing = ReadRoute $plan
    if ($ApprovedPlan) {
        # PowerShell 5.1 serialises an object and a one-item list holding it alike; require an object on both sides.
        if ($ambition -and $ambition -isnot [Management.Automation.PSCustomObject]) { throw "The approved plan's ambition is not an object. Publish a fresh proposal." }
        if ($approvedProposal.PSObject.Properties['ambition'] -and $approvedProposal.ambition -isnot [Management.Automation.PSCustomObject]) { throw "The approved proposal's ambition is not an object. Publish a fresh proposal." }
        $plannedAmbition = if ($ambition) { $ambition | ConvertTo-Json -Compress -Depth 4 } else { '{}' }
        $shownAmbition = if ($approvedProposal.PSObject.Properties['ambition']) { $approvedProposal.ambition | ConvertTo-Json -Compress -Depth 4 } else { '{}' }
        if ($plannedAmbition -cne $shownAmbition) { throw "The approved plan's ambition differs from the displayed proposal. Publish a fresh proposal." }
        $plannedFix = if ($ownerFix) { $ownerFix | ConvertTo-Json -Compress -Depth 5 } else { '' }
        $shownFix = if ($approvedProposal.PSObject.Properties['ownerFix']) { $approvedProposal.ownerFix | ConvertTo-Json -Compress -Depth 5 } else { '' }
        if ($plannedFix -cne $shownFix) { throw "The approved plan's ownerFix differs from the displayed proposal. Publish a fresh proposal." }
        $plannedIntent = if ($intentFix) { $intentFix | ConvertTo-Json -Compress } else { '' }
        $shownIntent = if ($approvedProposal.PSObject.Properties['intentFix']) { $approvedProposal.intentFix | ConvertTo-Json -Compress } else { '' }
        if ($plannedIntent -cne $shownIntent) { throw "The approved plan's intentFix differs from the displayed proposal. Publish a fresh proposal." }
        # Execute only the graph the owner saw: every displayed route field and the criteria must match the plan.
        $criteria = (@($plan -split '\r?\n' | Where-Object { $_ -notmatch '^\s*ROUTE\s*:' }) -join "`n").Trim()
        foreach ($field in 'graph','workOrder','allowSpecialist','reason','builder','tester','reviewer','text') {
            # Normalise CRLF on both sides: a brief typed on Windows keeps its line breaks in both copies.
            $planned = if ($field -eq 'text') { $criteria } else { "$($routing[$field])".Trim() -replace '\r\n',"`n" }
            if (!$approvedProposal.PSObject.Properties[$field] -or ("$($approvedProposal.$field)".Trim() -replace '\r\n',"`n") -cne $planned) {
                throw "The approved plan's $field differs from the displayed proposal. Publish a fresh proposal."
            }
        }
    }
    $routing.maxSpecialistCalls = $specialistLimit
    $routing.specialistCalls = 0
    $routing.investigation = $null
    $routing.specialistFinding = ''
    $state.routing = $routing
    Live route planner $routing.reason '' '' $routing.graph
    RunLog plan "Route: $($routing.graph), work order $($routing.workOrder)."
    Node PLAN $plan
    # Contract A11: a fix after a send-back files what to learn before any worker starts, so a STOP keeps it.
    $ownerWords = ''
    if ($ApprovedPlan -and $ownerFix) {
        FileOwnerLearning $ownerFix
        $ownerWords = " The owner rejected the previous revision, which passed $(@($ownerFix.passed) -join ', '). The owner said: $($ownerFix.feedback) Fix what the owner describes."
    }
    # Contract A21: a fix after a not-met intent check names the gap; the orchestrator's catch is a review gap for later reviews.
    if ($ApprovedPlan -and $intentFix) {
        AddGap 'intent' $intentFix.gap $(if ($intentFix.passed) { @($intentFix.passed) } else { @('checks','reviewer') }) 'orchestrator'
        $ownerWords += " Revision $($intentFix.revision) passed its checks and reviews, but the orchestrator found it does not do what the owner asked: $($intentFix.gap) Fix that gap."
    }
    $gapNote = GapNote
    # Contract A15, checks first: a correction should end as an enforceable test, written by the tester (never the builder).
    $testerAsk = ''
    if ($ApprovedPlan -and $ownerFix) { $testerAsk = ' Also write one regression test under the test paths that fails on the code as it is now and passes once what the owner described is fixed. It must run through an existing confirmed check; do not add a new command.' }
    $packet = "Plan: $plan.$ownerWords Scope and checks: $settings. Return only JSON with an edits array. Each element has path (project-relative) and text (complete new UTF-8 file contents, preserving line endings). Use an empty array for no edits. For a blocker use BLOCKED: and the decision."
    $state.round = 1
    $base = SnapshotFiles ($sources+$tests)
    $startFiles = $base
    $consult = $false
    if ($routing.graph -ceq 'investigate-first') {
        Live handoff '' $routing.reason planner investigator
        $answer = Answer (Role investigator "Plan: $plan.$ownerWords Trace the relevant evidence in the supplied files. Return only a JSON object with finding, expertise and question strings. Give a concrete finding and its evidence. When a separate specialist would change implementation, name persistence, concurrency, compatibility or accessibility and one unresolved question. Otherwise leave expertise and question empty." 'Trace the uncertain boundary and identify any unresolved question.')
        $investigation = JsonAnswer $answer
        foreach ($field in 'finding','expertise','question') {
            if ($investigation.$field -isnot [string]) { throw "Invalid investigation response for $field." }
        }
        if (!$investigation.finding.Trim()) { throw 'Investigator returned no finding.' }
        $expertise = $investigation.expertise.Trim()
        $question = $investigation.question.Trim()
        if (($expertise -and $expertise -cnotin 'persistence','concurrency','compatibility','accessibility') -or ([bool]$question -ne [bool]$expertise)) {
            throw 'Investigator must pair a supported expertise with one specialist question, or leave both empty.'
        }
        $routing.investigation = [ordered]@{finding=$investigation.finding.Trim();expertise=$expertise;question=$question}
        $packet += " Investigation evidence: $($routing.investigation | ConvertTo-Json -Compress)."
        Node INVESTIGATE $routing.investigation
        $consult = $question -and $routing.allowSpecialist -and $specialistLimit -gt 0
    }
    $sourceRole = if ($routing.investigation) { 'investigator' } else { 'planner' }
    $test = $null
    # Contract A6: say who is waiting on whom; the role's own working event ends the wait.
    if ($routing.workOrder -eq 'test-first') { Live waiting builder 'Waits for the independent tests.' }
    if ($routing.workOrder -eq 'build-first') { Live waiting tester 'Waits for the production changes.' }
    if ($routing.workOrder -eq 'test-first' -or ($routing.workOrder -eq 'parallel' -and $consult)) {
        Live handoff '' $routing.tester $sourceRole tester
        $test = Role tester "$packet$(Scouts 'tester' $packet $routing.tester)$testerAsk Tester brief: $($routing.tester)" $routing.tester
    }
    if ($routing.workOrder -eq 'test-first') {
        $testWrites = Changes (LeadAnswer 'tester' $test "$packet Tester brief: $($routing.tester)" $routing.tester) $tests @() $base
        Apply $testWrites
        $sealed = SnapshotFiles $tests
        Node TEST @($testWrites.Keys)
    }
    if ($consult) {
        Live waiting builder "Waits for the specialist: $question"
        Live handoff '' $question $sourceRole specialist
        $routing.specialistCalls++
        $routing.specialistFinding = Answer (Role specialist "Plan: $plan.$ownerWords Investigation: $($routing.investigation.finding). Expertise: $expertise. Question: $question. Return a concise plain-text finding citing project evidence, or BLOCKED: and the missing evidence." "$expertise - $question")
        $packet += " Specialist finding: $($routing.specialistFinding)"
    }
    if ($consult) { Live handoff '' $routing.specialistFinding specialist builder }
    else { Live handoff '' $routing.builder $sourceRole builder }
    if ($routing.workOrder -eq 'test-first') { Live handoff '' 'Independent tests are ready.' tester builder }
    $build = Role builder "$packet$(Scouts 'builder' $packet $routing.builder) Builder brief: $($routing.builder)" $routing.builder
    if ($routing.workOrder -eq 'build-first') {
        $writes = Changes (LeadAnswer 'builder' $build "$packet Builder brief: $($routing.builder)" $routing.builder) $sources $tests $base
        Apply $writes
        Node BUILD @($writes.Keys)
        Live handoff '' 'Production changes ready for independent tests.' builder tester
    }
    if (!$test) {
        Live handoff '' $routing.tester $sourceRole tester
        $test = Role tester "$packet$(Scouts 'tester' $packet $routing.tester)$testerAsk Tester brief: $($routing.tester)" $routing.tester
    }
    if ($routing.workOrder -ne 'test-first') { $testWrites = Changes (LeadAnswer 'tester' $test "$packet Tester brief: $($routing.tester)" $routing.tester) $tests @() $base }
    # All workers sharing a snapshot must finish before applying edits.
    if ($routing.workOrder -ne 'build-first') { $writes = Changes (LeadAnswer 'builder' $build "$packet Builder brief: $($routing.builder)" $routing.builder) $sources $tests $base }
    if ($routing.workOrder -ne 'test-first') {
        Apply $testWrites
        $sealed = SnapshotFiles $tests
        Node TEST @($testWrites.Keys)
    }
    if ($routing.workOrder -ne 'build-first') {
        Apply $writes
        Node BUILD @($writes.Keys)
    }
    # A new test the tester wrote for the owner's complaint is proven against the state before the builder's fix.
    if ($testerAsk) {
        $preFix = @{}
        foreach ($path in @($writes.Keys)) { $preFix[$path] = $original[$path] }
        AddLearnCandidates $testWrites $preFix $ownerFix.feedback 'owner' $base
    }
    Live handoff '' 'Inspect production changes.' builder checks
    Live handoff '' 'Run independent tests.' tester checks
    $activeBans = @(LoadBans)
    $previous = @()
    $firstFailure = $null
    while ($true) {
        GuardTests
        $results = [ordered]@{}
        $skipped = @()
        $failures = @()
        $testFindings = @()
        foreach ($check in $cfg.checks) {
            Live working checks "Running $($check.id)."
            $result = RunCheck $check
            # A learned test whose check fails and then passes on an immediate rerun, with nothing changed, is flaky: quarantine and report it.
            if ($result.exit -ne 0) {
                # Only a learned test that the failing output names is suspect; a suite failure elsewhere is not its fault.
                $failedText = "$($result.stdout)`n$($result.stderr)"
                $learnedHere = @(LoadLearned | Where-Object { $_.type -eq 'test' -and $_.state -eq 'adopted' -and @($_.checks) -contains $check.id -and $failedText.Contains([IO.Path]::GetFileName($_.path)) })
                if ($learnedHere.Count) {
                    $again = RunCheck $check
                    if ($again.exit -eq 0) {
                        $items = @(LoadLearned | ForEach-Object { if ($_.id -in @($learnedHere | ForEach-Object { $_.id })) { $_.state = 'quarantined' }; $_ })
                        SaveLearned $items
                        foreach ($q in $learnedHere) {
                            Live learned '' "Learned test $($q.path) looks flaky: check $($check.id) failed, then passed on a rerun with no change. It still runs; undo it with Undo -Item $($q.id)." -extra @{id=$q.id;type='test';state='quarantined'}
                            $state.learned = @($state.learned | Where-Object { $_ }) + "Quarantined learned test $($q.id) ($($q.path)): flaky in check $($check.id)."
                        }
                        RunLog failed "Check $($check.id) failed once and passed on a rerun; its learned tests are quarantined."
                        $result = $again
                    }
                }
            }
            Live done checks "$($check.id) exited $($result.exit)."
            RunLog $(if ($result.exit -eq 0) { 'done' } else { 'failed' }) "Check $($check.id) exited $($result.exit)."
            $result.exe = $check.exe
            $result.args = $check.args
            $results[$check.id] = $result
            $transcript = $result.stdout + [Environment]::NewLine + $result.stderr
            # Also "skipped 1" and "# skipped 1": node --test exits 0 when it skips every test.
            # Also TAP "# SKIP", Go "--- SKIP:" and Cargo "2 ignored".
            if ($transcript -match '(?im)\b[1-9]\d*\s+(?:skipped|pending|ignored)\b|\b(?:skipped|pending)\s*:?\s*[1-9]\d*\b|^\s*SKIP\s+\S|#\s*SKIP\b|^\s*--- SKIP:') {
                $skipped += $check.id
            }
            # Persist each finished command even if a later command cannot start.
            $state.lastChecks = $results
            if ($result.exit -ne 0) {
                $failures += "check/$($check.id)"
                if (!$firstFailure) {
                    $line = (($result.stderr + [Environment]::NewLine + $result.stdout) -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -First 1)
                    $firstFailure = @{id=$check.id;exit=$result.exit;text=$line}
                }
            }
        }
        Node CHECK $results
        if ($skipped.Count) { throw "Checks reported skipped tests: $($skipped -join ', ')" }
        # Contract A15: bans are text rules the runner checks itself at the Checks step, with no model call.
        $banHits = @()
        if ($activeBans.Count) {
            Live working checks 'Running bans.'
            $banHits = @(RunBans $activeBans)
            Live done checks "Bans: $($banHits.Count) hit(s)."
            RunLog $(if ($banHits.Count) { 'failed' } else { 'done' }) "Bans: $($banHits.Count) hit(s)."
            if ($banHits.Count) { $null = $banHits[0] -match '^(.+?):\d+'; AddGap 'banned pattern' ($banHits[0] -replace '^.+?:\d+\s+-\s*','') @($(if (InScope (LocalPath $Matches[1]) $tests) { 'tester' } else { 'builder' })) 'bans' }
            foreach ($hit in $banHits) {
                $failures += $hit
                $null = $hit -match '^(.+?):\d+'
                if (InScope (LocalPath $Matches[1]) $tests) { $testFindings += $hit }
            }
        }
        GuardTests
        # Every round goes into the proof, failed ones included (contract A15).
        $state.proofRounds = @($state.proofRounds | Where-Object { $_ }) + [ordered]@{round=$state.round;checks=@($results.Keys | ForEach-Object { [ordered]@{id=$_;exit=$results[$_].exit} });banHits=$banHits.Count;failures=@($failures | Select-Object -First 10)}
        $feedback = $results | ConvertTo-Json -Depth 5
        if (!$failures.Count) {
            $diff = foreach ($path in $original.Keys) {
                @{path=$path.Substring($root.Length+1);before=$original[$path];after=(DiffText $path)}
            }
            # Also files a confirmed check (or anything besides the workers) changed since the run started.
            $nowFiles = SnapshotFiles ($sources+$tests)
            $diff = @($diff) + @(foreach ($path in @($nowFiles.Keys) + @($startFiles.Keys) | Sort-Object -Unique) {
                if ($nowFiles[$path] -eq $startFiles[$path] -or $original.ContainsKey($path)) { continue }
                $after = DiffText $path
                $prior =if ($startFiles.ContainsKey($path)) { '(changed outside the workers; earlier text not recorded)' } else { '(absent when the run started)' }
                @{path=$path.Substring($root.Length+1);before=$prior;after=$after}
            })
            $history = if ($firstFailure) { "Earlier failure: $(ConvertTo-Json -InputObject $firstFailure -Compress)." }
            # Learned tests and bans are proven now that the fix passes, then everything run goes into the proof bundle.
            if ($script:learnTests.Count -or $script:banIdeas.Count) { ProveLearning; $activeBans = @(LoadBans) }
            $proofText = WriteProof $results
            Live handoff '' 'Review changes and passing check evidence.' checks reviewer
            $review = Answer (Role reviewer "Plan: $plan.$proofText Reviewer brief: $($routing.reviewer)$(Scouts 'reviewer' "Plan: $plan." $routing.reviewer).$reviewAmbition$gapNote When a finding is a pattern agents should never write, also add a line BAN: <regular expression> :: <message>. Routing evidence: $($routing | ConvertTo-Json -Depth 4 -Compress). When supported by this run, suggest a conditional routing lesson via PROPOSAL, including when a call could be skipped. $history Baseline-to-current file changes: $(ConvertTo-Json -InputObject @($diff) -Depth 4). Commands: $settings. Actual results: $feedback" $routing.reviewer)
            # Real reviewers end lines with Markdown line-break spaces; trim every line before any protocol parsing.
            $review = (@($review -split '\r?\n' | ForEach-Object { $_.TrimEnd() }) -join "`n").Trim()
            foreach ($line in ($review -split '\r?\n')) {
                if ($line -cmatch '^PROPOSAL: (.+)$' -and $proposals.Count -lt 2) {
                    $idea = LessonText $Matches[1] 'Review the rule proposed in the recorded review.'
                    if ($idea -notin $proposals) { $proposals.Add($idea) }
                }
            }
            Node REVIEW $review
            if ($review -match '(?im)^SKIPPED:') { throw 'Reviewer identified a skipped test. Inspect the review.' }
            $feedback = $review
            $primary = ($review -csplit '(?m)^NOTES:\s*$',2)[0]
            $findings = @($primary -split '\r?\n' | Where-Object { $_ -match '^.+?:\d+\s+-' })
            $unknown = @($primary -split '\r?\n' | Where-Object {
                $_.Trim() -and $_ -cnotmatch '^(.+?:\d+\s+-|EVIDENCE: |PROPOSAL: |TARGET: (met|missed) - |BAN: .+ :: |VERDICT: (PASS|FAIL)$)'
            })
            foreach ($line in ($primary -split '\r?\n')) {
                if ($line -cmatch '^BAN: (.+?) :: (.+)$') { $script:banIdeas += [ordered]@{pattern=$Matches[1].Trim();message=$Matches[2].Trim();caughtBy='reviewer'} }
            }
            # A passing review may explain itself (a criterion trace citing path:line, an integrity list) before NOTES;
            # those lines are notes, and the independent Codex review still runs after it. A FAIL stays strict.
            if ($unknown.Count -and !$findings.Count -and ($review -split '\r?\n')[-1] -ceq 'VERDICT: PASS') {
                RunLog decision "Reviewer wrote $($unknown.Count) explanation lines before NOTES; treated as notes."
                $unknown = @()
            }
            if ($unknown.Count) { $failures += 'review/unrecognised-lines' }
            # Contract A10: with a stated target the reviewer must say whether it was met; a missed target goes back to the builder.
            if ($reviewAmbition) {
                # Accepted anywhere in the review, before or after NOTES, as VERDICT is (a real reviewer put it after NOTES).
                $targetLines = @($review -split '\r?\n' | Where-Object { $_ -cmatch '^TARGET: (met|missed) - \S' })
                if ($targetLines.Count -ne 1) { $failures += 'review/target-line' }
                elseif ($targetLines[0] -cmatch '^TARGET: missed - (.+)$') { $failures += "target/missed - $($Matches[1])" }
            }
            if (@($review -split '\r?\n' | Where-Object { $_ -cmatch '^VERDICT:' }).Count -ne 1) { $failures += 'review/verdict-count' }
            $evidenceLines = @($review -split '\r?\n' | Where-Object { $_ -cmatch '^EVIDENCE:' })
            if ($evidenceLines.Count -ne $ids.Count) { $failures += 'review/evidence-count' }
            if ($findings.Count -or ($review -split '\r?\n')[-1] -cne 'VERDICT: PASS') {
                if (!$findings.Count) { $failures += 'review/no-supported-verdict' }
                foreach ($finding in $findings) {
                    $null = $finding -match '^(.+?):\d+'
                    if (InScope (LocalPath $Matches[1]) $tests) { $testFindings += $finding }
                    $failures += $finding
                }
                if ($findings.Count -and !$firstFailure) {
                    $firstFailure = @{id=($cfg.checks[0].id);reviewRound=$state.round;text=($findings[0] -replace '^.+?:\d+\s+-\s*','')}
                }
                if ($findings.Count) { AddGap 'missed before review' ($findings[0] -replace '^.+?:\d+\s+-\s*','') (@('checks') + @(PassedAgentReviews)) 'reviewer' }
            }
            foreach ($id in $ids.Keys) {
                if (@($primary -split '\r?\n' | Where-Object { $_ -ceq "EVIDENCE: $id exit 0" }).Count -ne 1) { $failures += "missing-evidence/$id" }
            }
        }
        $fromCodex = $false
        if (!$failures.Count) {
            # Refresh the proof so the final review sees every call so far, the reviewer included.
            $proofText = WriteProof $results
            $codex = CodexReview $plan (ConvertTo-Json -InputObject @($diff) -Depth 4 -Compress) ($results | ConvertTo-Json -Depth 5 -Compress) $review
            $state.codexReview = [ordered]@{status=$codex.status;reason=$codex.reason}
            foreach ($ban in $codex.bans) { $script:banIdeas += [ordered]@{pattern=$ban.pattern;message=$ban.message;caughtBy='final-review'} }
            if ($codex.items.Count) { AddGap 'missed before the final review' ($codex.items[0] -replace '^(.+?:\d+\s+-\s*|CLAIM:\s*)','') (@('checks','reviewer') + @(PassedAgentReviews)) 'final-review' }
            # Codex findings route like reviewer findings and count against maxRounds. Claims alone (no code finding)
            # are about how the run went, which no agent can fix: they are reported to the owner, not routed.
            $routed = if (@($codex.items | Where-Object { $_ -notlike 'CLAIM:*' }).Count) { @($codex.items) } else { @() }
            if ($codex.items.Count -and !$routed.Count) {
                $state.codexReview.status = 'claims'
                $state.codexReview.claims = @($codex.items | ForEach-Object { HideSensitive ($_ -replace '^CLAIM:\s*','') 300 })
                $state.claimsNote = "Codex review raised claims the run could not settle (reported, not routed): $($state.codexReview.claims -join '; ')"
            }
            foreach ($item in $routed) {
                if ($item -match '^(.+?):\d+\s+-') { try { if (InScope (LocalPath $Matches[1]) $tests) { $testFindings += $item } } catch { } }
                $failures += $item
            }
            if ($routed.Count) {
                $fromCodex = $true
                if (!$firstFailure) { $firstFailure = @{id=($cfg.checks[0].id);reviewRound=$state.round;codex=$true;text=($codex.items[0] -replace '^(.+?:\d+\s+-\s*|CLAIM:\s*)','')} }
            }
        }
        if (!$failures.Count) { GuardTests; TimeLeft; break }
        # Format problems in the review cite nothing to fix. Never send them to the builder.
        $protocol = @($failures | Where-Object { $_ -like 'review/*' -or $_ -like 'missing-evidence/*' })
        if ($protocol.Count -eq $failures.Count) { throw "The review did not follow the review protocol: $($protocol -join ', '). Read the review and request another run for a fresh review." }
        $signatures = @($failures -replace ':\d+(\s+-)', '$1')
        if (@($signatures | Where-Object { $previous -contains $_ }).Count) { throw "Repeated failure: $($failures -join ', ')" }
        if ($state.round -ge $cfg.maxRounds) { throw "Round limit reached: $($failures -join ', ')" }
        $previous = $signatures
        $state.round++
        RunLog tried "Round $($state.round): revising after $($failures.Count) failure(s)."
        $base = SnapshotFiles ($sources+$tests)
        $builderIssues = @($failures | Where-Object { $_ -notin $testFindings -and $_ -notin $protocol })
        $writes = @{}
        $testWrites = @{}
        $preFixRound = @{}
        # Checks first: a problem a review found (not a failed check or a ban, which already enforce themselves)
        # asks the tester for a regression test that fails before the fix and passes after it.
        $learnFinding = @($builderIssues | Where-Object { $_ -notlike 'check/*' -and $_ -notmatch ' - ban \S+: ' -and $_ -notlike 'target/*' }) | Select-Object -First 1
        $learnBy = if ($fromCodex) { 'final-review' } else { 'reviewer' }
        $askTester = $learnFinding -and $state.learnedCount -lt 3
        $order = if ($routing.workOrder -eq 'test-first') { 'tester','builder' } else { 'builder','tester' }
        $pending = [ordered]@{}
        foreach ($roleName in $order) {
            if ($roleName -eq 'builder' -and $builderIssues.Count) {
                $checkFailed = @($builderIssues | Where-Object { $_ -like 'check/*' }).Count
                $details = (@($(if ($checkFailed) { $feedback })) + @($builderIssues | Where-Object { $_ -notlike 'check/*' })) -join [Environment]::NewLine
                $sourceRole = if ($checkFailed -or $banHits.Count) { 'checks' } elseif ($fromCodex) { 'codex-review' } else { 'reviewer' }
                Live handoff '' ($builderIssues -join ', ') $sourceRole builder
                $fixPacket = "$packet Revise only these failures: $details"
                $worker = Role builder $fixPacket 'Revise the cited production failures.'
            } elseif ($roleName -eq 'tester' -and ($testFindings.Count -or $askTester)) {
                Live handoff '' $(if ($testFindings.Count) { $testFindings -join ', ' } else { 'Write a regression test for what the review found.' }) $(if (@($testFindings | Where-Object { $_ -match ' - ban \S+: ' }).Count) { 'checks' } elseif ($fromCodex) { 'codex-review' } else { 'reviewer' }) tester
                $ask = if ($askTester) { " Also write one new regression test under the test paths that fails on the code as it is now and passes once this is fixed: $learnFinding. It must run through an existing confirmed check." } else { '' }
                $fixPacket = "$packet Revise tests for these findings: $($testFindings -join [Environment]::NewLine)$ask"
                $worker = Role tester $fixPacket 'Revise the cited test findings.'
            } else { continue }
            if ($routing.workOrder -eq 'parallel') { $pending[$roleName] = @{w=$worker;packet=$fixPacket}; continue }
            $answer = LeadAnswer $roleName $worker $fixPacket 'Revise the cited failures.'
            GuardTests
            if ($roleName -eq 'builder') {
                $writes = Changes $answer $sources $tests $base
                foreach ($path in @($writes.Keys)) { $preFixRound[$path] = if ([IO.File]::Exists($path)) { [IO.File]::ReadAllText($path,$utf8) } else { $null } }
                Apply $writes
            } else {
                $testWrites = Changes $answer $tests @() $base
                Apply $testWrites
                $sealed = SnapshotFiles $tests
            }
        }
        if ($pending.Count) {
            if ($pending.builder) { $writes = Changes (LeadAnswer 'builder' $pending.builder.w $pending.builder.packet 'Revise the cited failures.') $sources $tests $base }
            if ($pending.tester) { $testWrites = Changes (LeadAnswer 'tester' $pending.tester.w $pending.tester.packet 'Revise the cited test findings.') $tests @() $base }
            GuardTests
            foreach ($path in @($writes.Keys)) { $preFixRound[$path] = if ([IO.File]::Exists($path)) { [IO.File]::ReadAllText($path,$utf8) } else { $null } }
            Apply $writes
            Apply $testWrites
            if ($testWrites.Count) { $sealed = SnapshotFiles $tests }
        }
        if ($askTester) { AddLearnCandidates $testWrites $preFixRound $learnFinding $learnBy $base }
        elseif ($script:banIdeas.Count) { $script:lastPreFix = $preFixRound }
        Node REVISE (@($writes.Keys) + @($testWrites.Keys))
        if (!$writes.Count -and !$testWrites.Count) { throw 'Revision changed nothing.' }
        if ($builderIssues.Count) { Live handoff '' 'Check production revisions.' builder checks }
        if ($testFindings.Count) { Live handoff '' 'Check revised tests.' tester checks }
    }
    Node PASS 'All confirmed checks passed, tests match and review cited each command.'
    # Ban ideas from passing reviews have no fix to prove against: file them as proposed for the owner.
    if ($script:banIdeas.Count) { $script:lastPreFix = @{}; ProveLearning }
    RunLog done "Passed in $($state.round) round(s)."
    $lesson = 'No new lesson.'
    if ($firstFailure) {
        $checkId = LessonText $firstFailure.id 'confirmed check'
        $proof = "$checkId exited $($firstFailure.exit) before revision and then passed"
        if ($firstFailure.reviewRound) { $proof = "Review found a defect despite a passing $checkId. See round $($firstFailure.reviewRound) review" }
        # Checks first, notes second: the row says what enforces the lesson, or why nothing can.
        $adopted = @($state.learnedItems | Where-Object { $_ -and $_.state -eq 'adopted' } | Select-Object -First 1)
        $noteOnly = @($state.learnedItems | Where-Object { $_ -and $_.state -eq 'note-only' } | Select-Object -First 1)
        $proof += if ($adopted.Count) { "; enforced by $($adopted[0].type) $($adopted[0].id)" }
                  elseif (!$firstFailure.reviewRound) { "; enforced by check $checkId" }
                  elseif ($noteOnly.Count) { '; note only, because the new test passed before the fix too' }
                  else { '; note only, because no test or ban was produced for it' }
        # Codex text is model output no check confirmed, so the owner approves it before planners use it.
        $kind = if ($firstFailure.codex) { 'proposed' } else { 'observed' }
        if ($firstFailure.codex) { $proof = "Codex review found it despite a passing $checkId and review. See round $($firstFailure.reviewRound)" }
        $lesson = AppendLesson $kind "Running $checkId" (LessonText $firstFailure.text "Recheck $checkId and the previously failing case.") "$proof (run $runId)." 'Check coverage changes' $(if ($firstFailure.codex) { 'codex' } elseif ($firstFailure.reviewRound) { 'reviewer' } else { 'check' })
    }
    $codexNote = if ($state.codexReview.status -eq 'pass') { 'Codex review passed.' } elseif ($state.codexReview.status -eq 'claims') { $state.claimsNote } else { "Codex review skipped: $(if ("$($state.codexReview.reason)".Trim()) { $state.codexReview.reason } else { 'no reason was recorded' })." }
    $state.report = "PASS. All checks and the review passed in $($state.round) round(s). $codexNote Reviewer notes do not block a PASS." + [Environment]::NewLine + "$lesson Evidence: $evidence"
    ReportProposals
    if ($state.learned) { $state.report += [Environment]::NewLine + "Learned in this run: " + (@($state.learned) -join " ") }
    # Contract A12/A15: owner review is optional per plan. On, the run waits; off, PASS is final and a send-back still works.
    if ($ApprovedPlan) {
        $state.ownerReview = if ($team.ownerReview) { 'waiting' } else { 'off' }
        $state.report += [Environment]::NewLine + "Passed. The orchestrator now checks the result against the request" + $(if ($team.ownerReview) { '; then it waits for your review: accept it, or say what is wrong.' } else { '. Owner review is off for this run; you can still send it back.' })
    }
    Node LESSON $lesson
    Write-Output $state.report
} catch {
    $problem = $_.Exception.Message
    if ($setup) {
        $state.report = $problem
        Node 'SETUP NEEDED' $problem
        Write-Output "SETUP NEEDED. $problem"
        exit 2
    }
    $headline = ($problem -split '\r?\n',2)[0]
    RunLog failed "Stopped: $headline"
    # Without the project lock this run wrote no record; the checkpoint belongs to another run.
    $pointer = if ($lock) { "Evidence: $checkpoint. " } else { '' }
    $state.report = "STOP. $headline" + [Environment]::NewLine + "${pointer}Fix the problem above or say what to change, then ask for another run."
    # The proof survives a STOP: what ran, round by round, up to the stop.
    if ($evidence -and $state.lastChecks) { try { [void](WriteProof $state.lastChecks) } catch { } }
    if ($state.learned) { $state.report += [Environment]::NewLine + "Learned in this run: " + (@($state.learned) -join " ") }
    if ($lock) {
        try { ReportProposals } catch { $state.report += " Proposal recording failed. $($_.Exception.Message)" }
        Node STOP $problem
    }
    Write-Output $state.report
    exit 1
} finally {
    # End the processes first, so no event claims the run finished while a worker still runs.
    foreach ($w in $workers) {
        if ($null -ne $w.round) {
            [void][VibeJob]::TerminateJobObject($w.job,1)
            $w.p.WaitForExit()
            SaveRoleLog $w @{exit=$w.p.ExitCode;stdout=$w.out.Result;stderr=$w.err.Result}
        }
        CloseWorker $w
    }
    if ($eventWriter) {
        $terminal = if ($state.node -eq 'LESSON') { 'PASS' } elseif ($state.node -eq 'SETUP NEEDED') { 'SETUP NEEDED' } else { 'STOP' }
        foreach ($role in @($openRoles.Keys)) {
            $text = if ($openRoles[$role].kind -eq 'waiting') { 'Did not start because the run stopped.' } else { 'Stopped before finishing.' }
            Live done $role $text '' '' '' $terminal -extra $openRoles[$role].tags
        }
        $summary = $state.report
        if (!$summary.StartsWith($terminal)) { $summary = "$terminal. $summary" }
        $endExtra = if ($state.codexReview) { @{codexReview=$state.codexReview} } else { @{} }
        $endExtra.calls = [int]$state.callCount
        $endExtra.promptChars = [long]$state.promptChars
        if ($terminal -eq "PASS" -and $state.ownerReview) {
            # Contract A21: the orchestrator checks the result against the request before the owner sees it.
            Live intent "" "Passed. Checking the result against the request." -extra @{state="waiting";revision=[int]$state.approvedRevision;proof=$state.proof;ownerReview=($state.ownerReview -eq 'waiting')}
            $endExtra.ownerReview = $state.ownerReview
            $endExtra.intent = "waiting"
        }
        Live end '' $summary '' '' '' $terminal $endExtra
        $eventWriter.Dispose()
        if ($terminal -eq 'PASS' -and !$ApprovedPlan) { VibeNotify $kit (Split-Path $eventsPath) "finished/0" 'Vibe Loop: finished' 'The run passed.' }
        if ($terminal -ne 'PASS') {
            $title = if ($terminal -eq 'SETUP NEEDED') { 'Vibe Loop: setup needed' } else { 'Vibe Loop: the run stopped' }
            VibeNotify $kit (Split-Path $eventsPath) "$terminal/$([int]$state.approvedRevision)$(if ($terminal -eq 'SETUP NEEDED') { '/' + [guid]::NewGuid().ToString('N') })" $title (($summary -split '\r?\n')[0])
        }
    }
    if ($workerTemp) {
        foreach ($file in [IO.Directory]::GetFiles($workerTemp)) { [IO.File]::Delete($file) }
        [IO.Directory]::Delete($workerTemp)
    }
    # Contract A23: what this run measured, for sizing later runs (data, not a lesson; never blocks the run's result).
    if ($lock -and $runId) {
        try {
            $sid = if ($eventsPath -and [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($eventsPath)) -match '^vibe-graph-([a-f0-9]{32})$') { $Matches[1] } else { '' }
            $fixes = [ordered]@{}; foreach ($k in @(if ($state.fixUsed) { $state.fixUsed.Keys })) { $lead = ($k -split '/')[0]; $fixes[$lead] = [int]$fixes[$lead] + [int]$state.fixUsed[$k] }
            $caught = [ordered]@{}; foreach ($g in @($state.caught | Where-Object { $_ })) { $caught[$g] = [int]$caught[$g] + 1 }
            foreach ($f in @($state.proofRounds | Where-Object { $_ } | ForEach-Object { $_.failures })) { if ("$f" -match '^(check|ban)/') { $gate = if ($Matches[1] -eq 'ban') { 'bans' } else { 'checks' }; $caught[$gate] = [int]$caught[$gate] + 1 } }
            AddMeasurement $root ([ordered]@{kind='run';at=[DateTime]::UtcNow.ToString('o');session=$sid;revision=[int]$state.approvedRevision;runId=$runId;
                graph="$($state.routing.graph)";size="$($team.size)";teamReason="$($team.teamReason)";teamSource="$($team.source)";
                helpers=@($state.scouts | Where-Object { $_ } | ForEach-Object { [ordered]@{lead=$_.lead;approved=$_.approved;asked=$_.asked;ran=$_.ran} });
                fixRounds=$fixes;caught=$caught;rounds=[int]$state.round;calls=[int]$state.callCount;promptChars=[long]$state.promptChars;
                tokensIn=[long]$state.tokensIn;tokensOut=[long]$state.tokensOut;codexTokens=[long]$state.codexTokens;
                outcome=$(if ($state.node -eq 'LESSON') { 'PASS' } elseif ($state.node -eq 'SETUP NEEDED') { 'SETUP NEEDED' } else { 'STOP' })})
        } catch { }
    }
    if ($lock) { $lock.Dispose() }
}
