[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Begin','Propose','Approve','Status','Accept','SendBack','Log','Handoff','Undo','Intent','Measurements','Wait','SaveGraph','Next','Register','Helper','Review','NodeDone','Checks','ReviewerVerdict','FinalReview','Audit','Working','Skills','Ready')][string]$Action,
    [Parameter(Mandatory)][string]$Project,
    [ValidateSet('codex','claude')][string]$Engine='codex',
    [string]$Session,
    [int]$Revision=0,
    [string]$Task,
    [string]$ProposalFile,
    [string]$FeedbackFile,
    [ValidateSet('owner','orchestrator')][string]$By,
    [string]$Kind,
    [string]$Text,
    [string]$TextFile,
    [string]$Item,
    [ValidateSet('met','not-met','pass','fail')][string]$Verdict,
    [ValidateSet('small','medium','large','research')][string]$Size,
    [ValidateSet('standard','investigate-first')][string]$Graph,
    [ValidateRange(1,540)][int]$Seconds=540,
    [string]$GraphFile,
    [string]$Node,
    [string]$Name,
    [string]$Helper,
    [ValidateSet('started','finished','none')][string]$State,
    [string]$Test,
    [int]$Minutes,
    [switch]$Peek,
    [switch]$Detach,
    [ValidateSet('none','image','live')][string]$Display,
    [switch]$NoViewer,
    [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
$projectPath = (Get-Item -LiteralPath $Project).FullName
$utf8 = New-Object Text.UTF8Encoding($false)
$temp = [IO.Path]::GetTempPath()
$shell = @((Get-Process -Id $PID).Path, [Environment]::ProcessPath, 'pwsh') | Where-Object { $_ } | Select-Object -First 1
$kit = $PSScriptRoot
$SessionActions = 'Next','Register','Helper','Review','NodeDone','Checks','ReviewerVerdict','FinalReview','Audit','Working','Ready'
# Contract A23: recent runs of the same kind, for choosing a team size. Project data, no session needed.
if ($Action -eq 'Measurements') {
    . (Join-Path $PSScriptRoot 'sanitize.ps1')
    $recent = @(MeasurementSummary $projectPath $Size $Graph 10)
    if ($recent.Count) { "Recent runs$(if ($Size -or $Graph) { " ($(@($Size,$Graph | Where-Object { $_ }) -join ', '))" }), newest first:"; $recent } else { 'No measured runs of this kind yet.' }
    return
}
# Backlog 14: the standard skills a plan decides on, and which the kit finds installed. No session needed.
if ($Action -eq 'Skills') {
    . (Join-Path $PSScriptRoot 'sanitize.ps1'); . (Join-Path $PSScriptRoot 'codex\session.ps1')
    function FileText($file) { [IO.File]::ReadAllText($file,$utf8) }
    ConvertTo-Json -InputObject @(StandardSkillList) -Depth 4
    return
}
# Session mode (specs/session-agents/contract.md section 2): save a custom graph in the project. No session needed.
if ($Action -eq 'SaveGraph') {
    . (Join-Path $PSScriptRoot 'sanitize.ps1'); . (Join-Path $PSScriptRoot 'codex\session.ps1')
    function FileText($file) { [IO.File]::ReadAllText($file,$utf8) }
    if (!$GraphFile) { throw 'SaveGraph needs -GraphFile.' }
    "Saved: $(SaveGraphAction $GraphFile)"
    return
}
if (!$Session) {
    if ($Action -notin 'Begin','Propose' -or $Revision -ne 0) { throw 'Supply the session ID and displayed revision.' }
    $Session = [guid]::NewGuid().ToString('N')
    $newSession = $true
}
if ($Session -cnotmatch '^[a-f0-9]{32}$') { throw 'Invalid session ID.' }
# Contract A20: wait until the run leaves running or stalled, or N seconds pass, then print Status.
if ($Action -eq 'Wait') {
    $ErrorActionPreference = 'Continue'
    $until = [DateTime]::UtcNow.AddSeconds($Seconds)
    while ($true) {
        $out = & $shell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Action Status -Project $Project -Engine $Engine -Session $Session -NoViewer 2>&1 | Out-String
        # Session mode: return as soon as Next has something to do (contract section 4).
        if ($out -match '"run":\s*"session"') {
            $next = & $shell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Action Next -Peek -Project $Project -Engine $Engine -Session $Session 2>&1 | Out-String
            $parsed = $null; try { $parsed = $next.Substring($next.IndexOf('{')) | ConvertFrom-Json } catch { }
            if (!$parsed) { Write-Output "Next failed: $(($next.Trim() -split '\r?\n')[0])"; return }
            if (@($parsed.actions | Where-Object { $_.do -ne 'wait' }).Count) { Write-Output 'Something is ready. Run -Action Next now; it returns the actions and records them as sent.'; return }
            if ([DateTime]::UtcNow -ge $until) { Write-Output "Nothing new after $Seconds seconds. Run -Action Next to see the waits."; return }
            Start-Sleep -Seconds 5
            continue
        }
        if ($out -match 'Unknown graph session|belongs to another project') { throw ($out.Trim() -split '\r?\n')[0] }
        if ([DateTime]::UtcNow -ge $until) { break }
        if ($out -match '"state":\s*"(\w+)"' -and $Matches[1] -notin 'running','stalled') { break }
        Start-Sleep -Seconds 3
    }
    if ($out -match '"state":\s*"(running|stalled)"') { Write-Output "Still $($Matches[1]) after $Seconds seconds." }
    Write-Output $out.TrimEnd()
    return
}
$dir = Join-Path $temp "vibe-graph-$Session"
if ($newSession) { [void][IO.Directory]::CreateDirectory($dir) }
if (!(Test-Path -LiteralPath $dir -PathType Container)) { throw 'Unknown graph session.' }
if ((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid session directory.' }
$events = Join-Path $dir 'events.jsonl'
$manifest = Join-Path $dir 'session.json'
$sessionFolder = Join-Path $projectPath ".vibe-loop\sessions\$Session"
$NoEmit = [bool]$Peek
function Emit($event) {
    if ($NoEmit) { return }
    # OS-level atomic append, shared with a running run.ps1 (contract A14: the orchestrator logs during a run).
    $list = if ($event -is [array]) { $event } else { @($event) }
    $bytes = $utf8.GetBytes((@($list | ForEach-Object { ConvertTo-Json -InputObject $_ -Compress -Depth 8 }) -join [Environment]::NewLine) + [Environment]::NewLine)
    $stream = if ($PSVersionTable.PSEdition -eq 'Desktop') { New-Object IO.FileStream($events,[IO.FileMode]::Append,[Security.AccessControl.FileSystemRights]::AppendData,[IO.FileShare]'ReadWrite',4096,[IO.FileOptions]::None) } else { [IO.File]::Open($events,'Append','Write','ReadWrite') }
    try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
}
function FileText($file) { [IO.File]::ReadAllText($file,$utf8) }
. (Join-Path $PSScriptRoot 'sanitize.ps1')
# Run a node script and read its UTF-8 output (Windows PowerShell otherwise decodes with the console code page).
function NodeText($script,[string[]]$argv) {
    $node = (Get-Command (Exe 'node') -CommandType Application | Select-Object -First 1).Source
    $saved = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = $utf8 } catch { }
    try { $out = & $node $script @argv } finally { try { [Console]::OutputEncoding = $saved } catch { } }
    if ($LASTEXITCODE -ne 0) { throw "$([IO.Path]::GetFileName($script)) exited $LASTEXITCODE." }
    return (@($out) -join [Environment]::NewLine)
}
# Only one writer may publish a proposal or claim a revision for execution.
# Agent sessions call in at the same time: wait up to a minute for the lock instead of failing.
for ($try = 0; ; $try++) {
    try { $lock = [IO.File]::Open((Join-Path $dir 'control.lock'),'OpenOrCreate','ReadWrite','None'); break }
    catch [IO.IOException] { if ($try -ge 240) { throw 'Another Vibe Loop command has held this session for a minute. Try again.' }; Start-Sleep -Milliseconds 250 }
}
try {
    if ($newSession) {
        if (!$IsWin) { $Display = 'none' }   # the viewer and the graph picture are Windows only
        if ($Action -eq 'Begin' -and !$Display) { throw 'Begin needs -Display none, image or live: ask the owner once which they want, unless they already said.' }
        [IO.File]::WriteAllText($manifest,(@{project=$projectPath;engine=$Engine;display="$Display"} | ConvertTo-Json),$utf8)
    }
    $meta = (FileText $manifest) | ConvertFrom-Json
    if ($meta.project -ne $projectPath -or $meta.engine -ne $Engine) { throw 'This session belongs to another project or engine.' }
    # Lean loop (D6): the owner's display choice for this run, made at Begin. A session from before it shows the live window.
    $display = if (!$IsWin) { 'none' } elseif ($meta.display) { "$($meta.display)" } else { 'live' }
    $liveViewer = $display -eq 'live' -and $env:VIBE_LOOP_VIEWER -ne 'none'
    # A running run.ps1 holds events.jsonl open for writing; share it. Skip a partial line it is still writing.
    function ReadEvents { if ([IO.File]::Exists($events)) {
        $reader = New-Object IO.StreamReader((New-Object IO.FileStream($events,'Open','Read','ReadWrite')),$utf8)
        try {
            foreach ($line in ($reader.ReadToEnd() -split '\r?\n')) {
                if ($line.Trim()) { try { $line | ConvertFrom-Json } catch { } }
            }
        } finally { $reader.Dispose() }
    } }
    $history = @(ReadEvents)
    $latest = $history | Where-Object kind -eq 'proposal' | Select-Object -Last 1
    $approved = $history | Where-Object kind -eq 'approved' | Select-Object -Last 1
    # Contract A11 phases: planning -> approved (a run) -> review (owner) -> planning after a send-back, or closed.
    # A run that ended without a PASS is stopped: the next revision may be proposed in the same session (send-back context kept).
    # Contract A21: a passing run first waits for the orchestrator's intent check (phase intent), then for the owner.
    $phase = 'planning'; $sendBacks = 0; $sentBack = $null; $fixProposed = $false; $intentWait = $null; $intentGap = $null; $intentFixes = 0
    foreach ($e in $history) {
        if ($e.kind -eq 'proposal') { if ($phase -eq 'stopped') { $phase = 'planning' }; if ($sentBack) { $fixProposed = $true } }
        elseif ($e.kind -eq 'approved') { $phase = 'approved'; $approvedRevision = [int]$e.revision }
        elseif ($e.kind -eq 'end' -and $phase -eq 'approved') { $phase = if ($e.status -eq 'PASS' -and $e.ownerReview -eq 'off') { 'finished' } elseif ($e.status -ne 'PASS') { 'stopped' } else { 'closed' } }
        elseif ($e.kind -eq 'owner') {
            # Only the run of the approved revision can open review.
            if ($e.state -eq 'waiting') { if ($phase -in 'approved','intent' -and [int]$e.revision -eq $approvedRevision) { $phase = 'review'; $intentGap = $null } }
            elseif ($e.state -eq 'accepted') { $phase = 'closed' }
            elseif ($e.state -eq 'sent-back') { $phase = 'planning'; $sendBacks++; $sentBack = $e; $fixProposed = $false; $intentGap = $null }
        }
        elseif ($e.kind -eq 'intent') {
            if ($e.state -eq 'waiting') { if ($phase -eq 'approved' -and [int]$e.revision -eq $approvedRevision) { $phase = 'intent'; $intentWait = $e; $sentBack = $null } }
            elseif ($phase -eq 'intent' -and [int]$e.revision -eq [int]$intentWait.revision) {
                if ($e.state -eq 'met') { $intentGap = $null; if (!$intentWait.ownerReview) { $phase = 'finished' } }
                elseif ($e.state -eq 'not-met') { $phase = 'planning'; $intentGap = $e; $intentFixes++ }
            }
        }
    }
    # Contract A20: the heartbeat counts only when written after the latest approval.
    $beat = $null
    $beatFile = Join-Path $dir 'heartbeat.json'
    if ([IO.File]::Exists($beatFile)) { try { $beat = (FileText $beatFile) | ConvertFrom-Json } catch { } }
    if ($beat -and $approved.utc -and [DateTime]::Parse((UtcText $beat.utc)).ToUniversalTime() -lt [DateTime]::Parse((UtcText $approved.utc)).ToUniversalTime()) { $beat = $null }
    $deadRun = $false
    $sessionRun = $approved -and $approved.run -eq 'session'
    if ($phase -eq 'approved' -and !$sessionRun) {
        $beatAge = if ($beat) { ([DateTime]::UtcNow - [DateTime]::Parse((UtcText $beat.utc)).ToUniversalTime()).TotalSeconds } else { $null }
        $alive = $beat -and (Get-Process -Id ([int]$beat.pid) -ErrorAction SilentlyContinue)
        $approvedAge = if ($approved.utc) { ([DateTime]::UtcNow - [DateTime]::Parse((UtcText $approved.utc)).ToUniversalTime()).TotalSeconds } else { ([DateTime]::UtcNow - [IO.File]::GetLastWriteTimeUtc($events)).TotalSeconds }
        if (($beat -and (!$alive -or $beatAge -gt 120)) -or (!$beat -and $approvedAge -gt 120)) {
            $deadRun = $true
            $phase = if ([int]$latest.revision -gt [int]$approvedRevision) { 'planning' } else { 'stopped' }
        }
    }
    if ($Action -eq 'Status') {
        $lastActivity = if ($beat) { [int]([DateTime]::UtcNow - [DateTime]::Parse((UtcText $beat.lastActivityUtc)).ToUniversalTime()).TotalSeconds } else { $null }
        $runState = switch ($phase) {
            'approved' {
                $since = @($history | Select-Object -Skip ([array]::LastIndexOf(@($history), $approved) + 1))
                $open = @{}
                foreach ($e in $since) { if ($e.kind -eq 'stalled' -and [int]$e.attempt -ge $(if ($sessionRun) { 2 } else { 1 })) { $open["$($e.role)"] = $true } elseif ($e.kind -eq 'done') { $open.Remove("$($e.role)") } elseif ($e.kind -eq 'node' -and $e.state -ne 'stalled') { $open.Remove("$($e.node)") } }
                if ($open.Count) { 'stalled' } else { 'running' }
            }
            'intent' { 'intent' }
            'review' { 'waiting' }
            'finished' { 'finished' }
            'closed' { 'finished' }
            'stopped' { if ($deadRun) { 'dead' } else { 'stopped' } }
            default { 'planning' }
        }
        $next = switch ($runState) {
            'running' { if ($sessionRun) { 'The agent sessions are working. Run -Action Next for the exact next steps.' } else { 'The run is working. Wait for it to finish.' } }
            'stalled' { 'An agent went quiet and is being tried once more. Wait for it.' }
            'dead' { "The runner is gone without finishing. Read the session log$(if ([IO.File]::Exists((Join-Path $dir 'detached.log'))) { ' and detached.log in the live folder' }), then propose the next revision." }
            'intent' { if ($intentWait.held) { "$($intentWait.held) Check the result against the request, then record the verdict with -Action Intent." } else { 'The run passed. Check the result against the request, then record the verdict with -Action Intent.' } }
            'waiting' { 'Waiting for the owner to accept the run or say what is wrong.' }
            'finished' { 'Nothing to do: the run is finished.' }
            'stopped' { 'The run stopped. Read the reason, then propose the next revision in this session.' }
            default { 'Propose a revision, then approve it.' }
        }
        $runMode = if ($phase -in 'approved','intent','review','finished','closed' -and $approved) { if ($sessionRun) { 'session' } else { 'background' } } elseif ($latest -and $latest.run -eq 'session') { 'session' } else { 'background' }
        $runNote = if ($runMode -eq 'session') { 'Session mode: every agent is a real Claude Code session.' } else { "Background mode: the kit's script runs the agents as one-shot calls; they are not sessions." }
        $status = [ordered]@{session=$Session;run=$runMode;runNote=$runNote;phase=$phase;state=$runState;lastActivitySeconds=$lastActivity;next=$next;proposal=$latest;approved=[bool]($approved -and $latest -and [int]$approved.revision -eq [int]$latest.revision);last=($history | Select-Object -Last 1)}
        if ($sessionRun -and $runMode -eq 'session') {
            . (Join-Path $PSScriptRoot 'codex\session.ps1')
            $status.nodes = [ordered]@{}; foreach ($n in (View).nodes.Values) { $status.nodes[$n.spec.id] = [ordered]@{state=$n.state;session=$n.session;helpers=@($n.helpers | Where-Object { $_.state -eq 'finished' }).Count;reviews=@($n.reviews | Where-Object { $_.state -ne 'running' }).Count} }
        }
        $status | ConvertTo-Json -Depth 8
        if ($NoViewer) { return }
        # Preview mode never launches workers; it restarts a stopped viewer on its saved address.
        $viewTask = if ($latest) { $latest.task } else { ($history | Where-Object kind -eq 'working' | Select-Object -First 1).text }
        if ($viewTask -and $liveViewer) { "Viewer: $(& "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $viewTask -LiveDirectory $dir -PreviewOnly -NoBrowser)" }
        # Contract A14: where the plan, the log and the handoff live, and the latest log lines.
        "Plan: $(Join-Path $sessionFolder 'plan.md')"
        "Log: $(Join-Path $sessionFolder 'log.md')"
        "Handoff: $(Join-Path $sessionFolder 'HANDOFF.md')"
        $logFile = Join-Path $sessionFolder 'log.md'
        if ([IO.File]::Exists($logFile)) { [IO.File]::ReadAllLines($logFile,$utf8) | Select-Object -Last 5 }
        return
    }
    # Contract A15: undo an auto-adopted learned test or ban (owner action, any phase). The removal is recorded.
    if ($Action -eq 'Undo') {
        if ($Item -cnotmatch '^[TB]-\d{3,}$') { throw 'Undo needs -Item with a learned test or ban ID such as T-001 or B-002.' }
        # Never change enforcement under a running run: take the project's run lock for the whole undo.
        $runLockPath = Join-Path $projectPath '.vibe-loop\run.lock'
        try { $runLock = [IO.File]::Open($runLockPath,'OpenOrCreate','ReadWrite','None') }
        catch [IO.IOException] { throw 'A run is active in this project. Undo after it finishes.' }
        try {
        $learnedFile = Join-Path $projectPath '.vibe-loop\learned.json'
        $items = if ([IO.File]::Exists($learnedFile)) { @(((FileText $learnedFile) | ConvertFrom-Json).items | Where-Object { $_ }) } else { @() }
        $entry = $items | Where-Object { $_.id -ceq $Item } | Select-Object -First 1
        if (!$entry -or $entry.state -notin 'adopted','quarantined','proposed') { throw "$Item is not a learned item that can be undone." }
        if ($entry.type -eq 'test') {
            # Only a file inside the project's confirmed test paths may be removed.
            $cfgUndo = (FileText (Join-Path $projectPath '.vibe-loop\checks.json')) | ConvertFrom-Json
            $target = [IO.Path]::GetFullPath((Join-Path $projectPath $entry.path))
            $inTests = @($cfgUndo.testPaths | Where-Object { $base = [IO.Path]::GetFullPath((Join-Path $projectPath $_)).TrimEnd('\','/'); $target -eq $base -or $target.StartsWith("$base$([IO.Path]::DirectorySeparatorChar)",[StringComparison]::OrdinalIgnoreCase) }).Count
            if (!$inTests) { throw "$Item names a file outside the test paths; remove it by hand." }
            # Refuse a path through a link or junction, which could lead outside the test paths.
            for ($at = $target; $at -and $at.Length -gt $projectPath.Length; $at = [IO.Path]::GetDirectoryName($at)) {
                $node = Get-Item -LiteralPath $at -Force -ErrorAction SilentlyContinue
                if ($node -and ($node.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "$Item passes through a linked folder; remove it by hand." }
            }
            if ([IO.File]::Exists($target)) { [IO.File]::Delete($target) }
        } else {
            $bansFile = Join-Path $projectPath '.vibe-loop\bans.json'
            $raw = (FileText $bansFile) | ConvertFrom-Json
            foreach ($ban in @($raw.bans)) { if ($ban.id -ceq $Item) { $ban.state = 'off' } }
            [IO.File]::WriteAllText($bansFile,($raw | ConvertTo-Json -Depth 6),$utf8)
        }
        $entry.state = 'removed'
        [IO.File]::WriteAllText($learnedFile,([ordered]@{items=@($items)} | ConvertTo-Json -Depth 8),$utf8)
        Emit ([ordered]@{kind='learned';id=$Item;type=$entry.type;state='removed';text="Removed by the owner: $($entry.text)"})
        $logged = AddLogLine $sessionFolder 'decision' "Owner removed learned $($entry.type) $Item."
        if ($logged) { Emit ([ordered]@{kind='log';entry='decision';text=$logged}) }
        Write-Output "Removed learned $($entry.type) $Item."
        } finally { $runLock.Dispose() }
        return
    }
    # Contract A14: the orchestrator's log and handoff work in any phase.
    if ($Action -eq 'Log') {
        $clean = AddLogLine $sessionFolder $Kind $Text @($projectPath,$Session)
        if (!$clean) { throw 'Log text is empty or holds a secret or credential. Reword it.' }
        Emit ([ordered]@{kind='log';entry=$Kind;text=$clean})
        if ($Kind -eq 'blocker') { VibeNotify $PSScriptRoot $dir "blocked/$(if ($approved) { $approved.revision } else { 0 })" 'Vibe Loop: blocked' $clean }
        Write-Output "Logged [$Kind] $clean"
        return
    }
    if ($Action -eq 'Handoff') {
        if (!$TextFile) { throw 'Handoff requires -TextFile.' }
        $lines = @((FileText (Resolve-Path -LiteralPath $TextFile).Path) -split '\r?\n' | ForEach-Object { if ($_.Trim()) { HideSensitive $_ 8192 } else { '' } })
        $body = ($lines -join [Environment]::NewLine).Trim() + [Environment]::NewLine
        if ($utf8.GetByteCount($body) -gt 8192) { throw 'HANDOFF.md is limited to 8 KB. Shorten it.' }
        [void][IO.Directory]::CreateDirectory($sessionFolder)
        [IO.File]::WriteAllText((Join-Path $sessionFolder 'HANDOFF.md'),$body,$utf8)
        Write-Output "Handoff written: $(Join-Path $sessionFolder 'HANDOFF.md')"
        return
    }
    if ($Action -in $SessionActions) {
        . (Join-Path $PSScriptRoot 'codex\session.ps1'); . (Join-Path $PSScriptRoot 'codex\session-actions.ps1'); . (Join-Path $PSScriptRoot 'codex\audit.ps1')
        if ($Action -eq 'Audit') { $out = @(AuditAction); $lock.Dispose(); $out | Select-Object -SkipLast 1; exit [int]$out[-1] }
        if ($Action -eq 'Next') {
            # Like Status, restart a viewer that stopped mid-run, on its saved address. Wait's peeks never start one.
            if (!$Peek -and $liveViewer -and [IO.File]::Exists((Join-Path $dir 'ready')) -and $latest) { try { & "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $latest.task -LiveDirectory $dir -PreviewOnly -NoBrowser | Out-Null } catch { } }
            if (!$sessionRun -or $phase -ne 'approved') {
                $say = switch ($phase) { 'planning' { if ($latest -and [int]$latest.revision -ge 1 -and (!$approved -or [int]$latest.revision -gt [int]$approved.revision) -and !($sentBack -and !$fixProposed) -and !($intentGap -and [int]$latest.revision -le [int]$intentGap.revision)) { 'approve' } else { 'propose' } } 'intent' { 'intent' } 'review' { 'wait-owner' } 'stopped' { 'stopped' } default { 'finished' } }
                $text = @{propose='Propose a revision.';approve='A proposal waits for approval.';intent=$(if ($intentWait.held) { "$($intentWait.held) Check it against the request, then record -Action Intent." } else { 'The run passed. Check it against the request, then record -Action Intent.' });'wait-owner'='Waiting for the owner to accept or send back.';stopped='The run stopped. Read the reason in the log and propose the next revision.';finished='The run is finished. Run -Action Audit and report.'}[$say]
                $act = [ordered]@{do=$say;say=$text}
                if ($say -eq 'intent') { $act.command = "& '$((Join-Path $PSScriptRoot 'loop.ps1').Replace("'","''"))' -Action Intent -Project '$($projectPath.Replace("'","''"))' -Engine $Engine -Session $Session -Revision $($intentWait.revision) -Verdict met" }
                # Backlog 7: a run stopped at its round limit with a saved fix graph proposes that fix revision next.
                $lastEnd = @($history | Where-Object { $_.kind -eq 'end' } | Select-Object -Last 1)
                # Round 1 not finished within its repair passes: stop and tell the owner; never continue on its own.
                if ($say -eq 'stopped' -and $lastEnd.Count -and $lastEnd[0].round1Unfinished) { $act.say = "$($lastEnd[0].text) Tell the owner plainly that round 1 is not finished and what is missing; never present it as done.$(if ($lastEnd[0].fixGraph) { " A fix revision on graph '$($lastEnd[0].fixGraph)' is ready if the owner wants it." })" }
                elseif ($say -eq 'stopped' -and $lastEnd.Count -and $lastEnd[0].fixGraph -and [IO.File]::Exists((Join-Path $projectPath ".vibe-loop\graphs\$($lastEnd[0].fixGraph).json"))) {
                    $act = [ordered]@{do='propose';say="The round limit stopped the run with findings for $(@($lastEnd[0].fixNodes) -join ' and ') only. Propose the fix as the next revision (-Revision $($latest.revision)) with graph '$($lastEnd[0].fixGraph)' (saved: only those agents, under the same node ids, so their sessions take the fix), the same size and skills, and criteria that name each finding in the findings file as fixed. Then approve it.";graph=$lastEnd[0].fixGraph;nodes=@($lastEnd[0].fixNodes);findings=$lastEnd[0].fixFindings}
                }
                if ($say -eq 'approve') { $act.command = "& '$((Join-Path $PSScriptRoot 'loop.ps1').Replace("'","''"))' -Action Approve -Project '$($projectPath.Replace("'","''"))' -Engine $Engine -Session $Session -Revision $($latest.revision)" }
                JsonOut ([ordered]@{session=$Session;revision=$(if ($latest) { [int]$latest.revision } else { 0 });round=0;state=$phase;actions=@($act)})
                return
            }
            $nextOut = NextActions
            $warning = BudgetWarning
            if ($warning) { $nextOut.warning = $warning }
            JsonOut $nextOut
            return
        }
        if (!$sessionRun -or $phase -ne 'approved') { throw 'No session-mode run is active in this graph session.' }
        switch ($Action) {
            'Register' { RegisterAction } 'Helper' { HelperAction } 'Working' { WorkingAction } 'Ready' { ReadyAction } 'Review' { ReviewAction } 'NodeDone' { NodeDoneAction }
            'Checks' { ChecksAction } 'ReviewerVerdict' { ReviewerVerdictAction } 'FinalReview' { FinalReviewAction }
        }
        # A command that succeeded exits 0 also when run in-process (& loop.ps1): no native exit code leaks out.
        $global:LASTEXITCODE = 0
        return
    }
    if ($Action -eq 'Intent') {
        # Contract A21: the orchestrator checks the passing result against the owner's request; it does not review code.
        if ($phase -ne 'intent') { throw 'No run is waiting for the intent check in this session.' }
        if ($Revision -ne [int]$intentWait.revision) { throw "Stale graph revision. The run waiting for the intent check is revision $($intentWait.revision)." }
        if ($Verdict -notin 'met','not-met') { throw 'Intent needs -Verdict met or not-met.' }
        $who = if ($By) { $By } else { 'orchestrator' }
        if ($approved.run -eq 'session') {
            $callerIds = @("$env:CLAUDE_CODE_SESSION_ID","$env:CLAUDE_CODE_HOST_SESSION_ID" | Where-Object { $_ })
            $nodeIds = @($history | Where-Object { $_.kind -eq 'node' -and $_.registered } | ForEach-Object { "$($_.claudeSessionId)"; "$($_.hostId)" } | Where-Object { $_ })
            if (@($callerIds | Where-Object { $_ -in $nodeIds }).Count) { throw 'An agent session of this run cannot record its intent verdict.' }
        }
        if ($who -eq 'orchestrator' -and $approved.run -eq 'session' -and ($approved.orchestratorSessionId -or $approved.orchestratorHostId)) {
            $mine = ($approved.orchestratorHostId -and "$env:CLAUDE_CODE_HOST_SESSION_ID" -eq $approved.orchestratorHostId) -or ($approved.orchestratorSessionId -and "$env:CLAUDE_CODE_SESSION_ID" -eq $approved.orchestratorSessionId)
            if (!$mine) { throw 'Only the orchestrator session that approved this run can record its intent verdict.' }
        }
        $planned = @(Get-Content -LiteralPath (Join-Path $dir "plan-$Revision.txt") -Encoding UTF8 | Where-Object { $_ -match '^TEAM:\s*' } | Select-Object -First 1)
        $ownerOn = if ($planned.Count) { [bool](($planned[0] -replace '^TEAM:\s*','') | ConvertFrom-Json).ownerReview } else { $true }
        # A held run (no final Codex review, or findings held) always goes to the owner.
        if ($intentWait.held) { $ownerOn = $true }
        $intentWait | Add-Member -NotePropertyName ownerReview -NotePropertyValue $ownerOn -Force
        if ($Verdict -eq 'met') {
            Emit ([ordered]@{kind='intent';state='met';revision=$Revision;by=$who;text='Checked against the request: this is what was asked.'})
            $logged = AddLogLine $sessionFolder 'decision' "Intent check, revision ${Revision}: met."
            if ($logged) { Emit ([ordered]@{kind='log';entry='decision';text=$logged}) }
            if ($intentWait.ownerReview) {
                Emit ([ordered]@{kind='owner';state='waiting';revision=$Revision;text=$(if ($intentWait.held) { "$($intentWait.held) Waiting for your review." } else { 'Passed, waiting for your review.' });held="$($intentWait.held)";proof=$intentWait.proof})
                VibeNotify $PSScriptRoot $dir "waiting/$Revision" 'Vibe Loop: waiting for your review' $(if ($intentWait.held) { "Held for you: $($intentWait.held)" } else { 'The run passed and does what was asked. Accept it, or say what is wrong.' })
                Write-Output "Session $Session | revision $Revision met the request | $(if ($intentWait.held) { $intentWait.held } else { 'Passed' }), waiting for your review"
            } else {
                VibeNotify $PSScriptRoot $dir "finished/$Revision" 'Vibe Loop: finished' 'The run passed and does what was asked.'
                Write-Output "Session $Session | revision $Revision met the request | finished (owner review is off)"
            }
            return
        }
        $gap = "$Text".Trim()
        if (!$gap -or $gap -match '[\r\n]' -or $gap.Length -gt 300 -or !(LessonText $gap '' 300)) { throw 'A not-met verdict needs -Text: the specific gap, one line of safe text, at most 300 characters.' }
        $limit = [int]((FileText (Join-Path $projectPath '.vibe-loop/checks.json')) | ConvertFrom-Json).maxRounds
        if ($intentFixes -ge $limit) {
            # The cap is reached: the gap is held for the owner instead of starting another fix.
            Emit ([ordered]@{kind='intent';state='held';revision=$Revision;by=$who;text=$gap})
            $heldText = "Held for the owner: the orchestrator found a gap it could not close in $limit fix(es): $gap$(if ($intentWait.held) { " Also: $($intentWait.held)" })"
            Emit ([ordered]@{kind='owner';state='waiting';revision=$Revision;text=$heldText;held=$heldText;proof=$intentWait.proof})
            VibeNotify $PSScriptRoot $dir "waiting/$Revision" 'Vibe Loop: waiting for your review' "A gap is left for you: $gap"
            Write-Output "Session $Session | revision $Revision held for your review | intent fixes used: $intentFixes of $limit"
            return
        }
        $sinceApproval = @($history | Select-Object -Skip ([array]::LastIndexOf(@($history), $approved) + 1))
        $passed = @('checks','reviewer') + @($sinceApproval | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'codex-review' -and $_.status -eq 'pass' } | Select-Object -First 1 | ForEach-Object { 'codex-review' })
        Emit ([ordered]@{kind='intent';state='not-met';revision=$Revision;by=$who;text=$gap;passed=$passed})
        $logged = AddLogLine $sessionFolder 'decision' "Intent check, revision ${Revision}: not met. $gap"
        if ($logged) { Emit ([ordered]@{kind='log';entry='decision';text=$logged}) }
        Write-Output "Session $Session | revision $Revision does not meet the request | propose the fix as revision $($Revision + 1)"
        return
    }
    if ($Action -in 'Accept','SendBack') {
        # Contract A13: the final review is always the owner's.
        if ($By -eq 'orchestrator') { throw 'Only the owner can accept a run or send it back.' }
        # With owner review off a passing run is finished, and the owner can still send it back.
        if ($phase -notin 'review','intent' -and !($Action -eq 'SendBack' -and $phase -eq 'finished')) { throw 'No run is waiting for your review in this session.' }
        if ($Action -eq 'Accept' -and $phase -eq 'intent') { throw 'The orchestrator has not checked this run against the request yet. Accept after the intent check; you can send it back now.' }
    } elseif ($phase -eq 'review') { throw 'The run is waiting for your review. Accept it or send it back first.' }
    elseif ($phase -eq 'intent') { throw 'The run passed and waits for the intent check. Record it with -Action Intent first.' }
    elseif ($phase -eq 'stopped' -and $Action -ne 'Propose') { throw 'The last run stopped. Propose the next revision in this session, then approve it.' }
    elseif ($phase -notin 'planning','stopped') { throw 'This graph was already approved. Start a new proposal for another run.' }
    if ($Revision -ne [int]$latest.revision) { throw "Stale graph revision. The current revision is $($latest.revision)." }
    $checks = Join-Path $projectPath '.vibe-loop/checks.json'
    $checksHash = (Get-FileHash -LiteralPath $checks -Algorithm SHA256).Hash
    if ($Action -eq 'Accept') {
        Emit ([ordered]@{kind='owner';state='accepted';revision=$Revision;text="Accepted revision $Revision."})
        Write-Output "Session $Session | revision $Revision accepted | closed"
        return
    }
    if ($Action -eq 'SendBack') {
        $limit = ((FileText $checks) | ConvertFrom-Json).maxRounds
        if ($sendBacks -ge $limit) { throw "Send-back limit reached ($limit, the project's maxRounds). Start a new session for further changes." }
        if (!$FeedbackFile) { throw 'SendBack requires -FeedbackFile with the owner''s words.' }
        $words = HideSensitive (FileText (Resolve-Path -LiteralPath $FeedbackFile).Path) 2000
        if (!$words -or $words -eq '[removed]') { throw 'The feedback file has no usable words.' }
        # Gates that passed the revision the owner rejected (the run reached owner review, so checks and reviewer passed).
        $sinceApproval = @($history | Select-Object -Skip ([array]::LastIndexOf(@($history), $approved) + 1))
        $passed = @('checks','reviewer') + @($sinceApproval | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'codex-review' -and $_.status -eq 'pass' } | Select-Object -First 1 | ForEach-Object { 'codex-review' })
        Emit ([ordered]@{kind='owner';state='sent-back';revision=$Revision;text=$words;passed=$passed})
        try {
            [void][IO.Directory]::CreateDirectory((Join-Path $projectPath '.vibe-loop\sessions'))
            [IO.File]::AppendAllText((Join-Path $projectPath '.vibe-loop\sessions\sent-back.jsonl'),(([ordered]@{kind='sent-back';at=[DateTime]::UtcNow.ToString('o');session=$Session;revision=$Revision} | ConvertTo-Json -Compress) + [Environment]::NewLine),$utf8)
        } catch { }
        Write-Output "Session $Session | revision $Revision sent back | propose the fix as revision $($Revision + 1) with ownerFix"
        return
    }
    if ($Action -eq 'Begin') {
        if (!$newSession -or !$Task.Trim()) { throw 'Begin requires a new session and a task.' }
        Emit ([ordered]@{kind='working';role='planner';text=$Task})
        Write-Output "Session $Session | planning | revision 0 | display $display"
        if ($liveViewer) { & "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $Task -LiveDirectory $dir -PreviewOnly -NoBrowser:$NoBrowser }
        elseif ($display -eq 'image') { 'The graph picture is written when the plan is proposed.' }
        return
    }
    if ($Action -eq 'Propose') {
        # A proposal file inside the project would reach the workers as a project file; keep it in the system temp folder.
        $proposalPath = (Resolve-Path -LiteralPath $ProposalFile).Path
        if ($proposalPath.StartsWith($projectPath.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw 'Save the proposal file outside the project, for example in the system temp folder.' }
        $p = (FileText $proposalPath) | ConvertFrom-Json
        # Session mode (contract section 1): the graph names the agents; no builder/tester/reviewer briefs.
        $runSession = $false
        if ($p.PSObject.Properties['run']) {
            if ($p.run -cnotin 'session','background') { throw 'run must be session or background.' }
            $runSession = $p.run -eq 'session'
        }
        $required = if ($runSession) { 'task','criteria','reason','graph' } else { 'task','criteria','reason','builder','tester','reviewer' }
        foreach ($field in $required) {
            if ($p.$field -isnot [string] -or !$p.$field.Trim()) { throw "Proposal requires text for $field." }
        }
        if ($p.criteria -match '(?im)^\s*(ROUTE|BLOCKED|AMBITION|OWNERFIX|INTENTFIX|MODE|TEAM|RUN|GRAPH|SKILLS)\s*:') { throw 'Reserved control line in acceptance criteria.' }
        # Backlog 17: work outside the owner's request goes on a Later list shown to the owner, not into the run.
        $later = @()
        if ($p.PSObject.Properties['later']) {
            if ($p.later -isnot [array] -or @($p.later).Count -gt 10) { throw 'later must be a list of up to 10 lines.' }
            $later = @(foreach ($l in @($p.later)) { if ($l -isnot [string] -or !$l.Trim() -or $l -match '[\r\n]' -or $l.Length -gt 200 -or !(LessonText $l '' 200)) { throw 'Each later item must be one line of safe text, at most 200 characters.' }; $l.Trim() })
        }
        # Backlog 20: an optional time budget in minutes; Next warns once it has passed.
        $minutesBudget = 0
        if ($p.PSObject.Properties['minutesBudget']) {
            if (($p.minutesBudget -isnot [int] -and $p.minutesBudget -isnot [long] -and $p.minutesBudget -isnot [double] -and $p.minutesBudget -isnot [decimal]) -or $p.minutesBudget -le 0 -or $p.minutesBudget -gt 1440) { throw 'minutesBudget must be a number of minutes above 0 and at most 1440.' }
            $minutesBudget = [double]$p.minutesBudget
        }
        # Backlog 10: the final review reads criteria literally; loose words cost fix rounds. A warning, not a refusal.
        $vague = @([regex]::Matches($p.criteria,'(?i)\b(etc\b\.?|and so on|as needed|if needed|where needed|as appropriate|appropriately|appropriate|properly|relevant|various|several|some \w+|full \w+|complete \w+|its id)') | ForEach-Object { $_.Value } | Select-Object -Unique)
        if ($vague.Count) { Write-Output "Warning: the criteria use vague words ($($vague -join '; ')). The final review reads them literally: write exact file names and counts instead, and propose again if you change them." }
        # Contract A13: autonomous (default) or review-first, bound by a MODE plan line.
        # A later revision keeps its session's mode unless it says otherwise (a review-first session stays review-first).
        $mode = if ($p.PSObject.Properties['mode']) { $p.mode } elseif ($latest.mode) { $latest.mode } else { 'autonomous' }
        if ($mode -isnot [string] -or $mode -cnotin 'autonomous','review-first') { throw 'mode must be autonomous or review-first.' }
        # Contract A15: per-agent scouts and reviews, fix rounds, a call cap and owner review, bound by a TEAM plan line.
        $cfgTeam = (FileText $checks) | ConvertFrom-Json
        $ownerDefault = if ($cfgTeam.PSObject.Properties['ownerReview']) { [bool]$cfgTeam.ownerReview } else { $true }
        # Contract A17: every plan runs as a team; keys the proposal leaves out come from its size's row.
        $size = if ($p.PSObject.Properties['size']) { $p.size } elseif ($p.graph -eq 'investigate-first') { 'medium' } else { 'small' }
        if ($size -isnot [string] -or $size -cnotin 'small','medium','large','research') { throw 'size must be small, medium, large or research.' }
        $row = @{small=0,0,0,1;medium=1,1,0,1;large=2,2,1,2;research=2,1,2,2}[$size]
        $team = [ordered]@{builder=[ordered]@{scouts=$row[0];review=$true};tester=[ordered]@{scouts=$row[1];review=$true};reviewer=[ordered]@{scouts=$row[2]};fixRounds=$row[3];maxCalls=0;ownerReview=$ownerDefault}
        # Contract A18: an optional display title, never in the plan file or its hash.
        $title = ''
        if ($p.PSObject.Properties['title']) {
            $title = $p.title
            if ($title -isnot [string] -or $title.Length -gt 60 -or $title -match '[\r\n]' -or ($title -and !(LessonText $title ''))) { throw 'title must be one line of safe text, at most 60 characters.' }
        }
        $teamReason = ''
        if ($p.PSObject.Properties['teamReason']) {
            $teamReason = $p.teamReason
            if ($teamReason -isnot [string] -or $teamReason.Length -gt 200 -or $teamReason -match '[\r\n]' -or ($teamReason -and !(LessonText $teamReason ''))) { throw 'teamReason must be one line of safe text, at most 200 characters.' }
        }
        $whole ={ param($v,$lo,$hi) ($v -is [int] -or $v -is [long]) -and $v -ge $lo -and $v -le $hi }
        if ($p.PSObject.Properties['ownerReview']) {
            if ($p.ownerReview -isnot [bool]) { throw 'ownerReview must be true or false.' }
            $team.ownerReview = $p.ownerReview
        }
        if ($p.PSObject.Properties['team']) {
            $t = $p.team
            if ($t -isnot [Management.Automation.PSCustomObject]) { throw 'team must be an object.' }
            foreach ($prop in $t.PSObject.Properties) { if ($prop.Name -cnotin 'builder','tester','reviewer','fixRounds','maxCalls') { throw "Unsupported team key: $($prop.Name)." } }
            foreach ($lead in 'builder','tester','reviewer') {
                if (!$t.PSObject.Properties[$lead]) { continue }
                $l = $t.$lead
                if ($l -isnot [Management.Automation.PSCustomObject]) { throw "team.$lead must be an object." }
                foreach ($prop in $l.PSObject.Properties) {
                    if ($prop.Name -cnotin 'scouts','review' -or ($lead -eq 'reviewer' -and $prop.Name -eq 'review')) { throw "Unsupported team.$lead key: $($prop.Name). The reviewer's review is the final Codex review." }
                }
                if ($l.PSObject.Properties['scouts']) {
                    if (!(& $whole $l.scouts 0 5)) { throw "team.$lead.scouts must be a whole number from 0 to 5." }
                    $team[$lead].scouts = [int]$l.scouts
                }
                if ($l.PSObject.Properties['review']) {
                    if ($l.review -isnot [bool]) { throw "team.$lead.review must be true or false." }
                    $team[$lead].review = $l.review
                }
            }
            if ($t.PSObject.Properties['fixRounds']) {
                if (!(& $whole $t.fixRounds 0 2)) { throw 'team.fixRounds must be 0, 1 or 2.' }
                $team.fixRounds = [int]$t.fixRounds
            }
            if ($t.PSObject.Properties['maxCalls']) {
                if (!(& $whole $t.maxCalls 1 500)) { throw 'team.maxCalls must be a whole number from 1 to 500.' }
                $team.maxCalls = [int]$t.maxCalls
            }
        }
        $team.size = $size; $team.teamReason = $teamReason
        # D10: fewer helpers, a review turned off or fewer fix rounds than the size default needs the owner's own words.
        $teamCut = $null
        if ($p.PSObject.Properties['teamCut']) {
            $words = if ($p.teamCut -is [Management.Automation.PSCustomObject] -and $p.teamCut.ownerWords -is [string]) { $p.teamCut.ownerWords.Trim() } else { '' }
            if (!$words -or $words -match '[\r\n]' -or $words.Length -gt 300 -or !(LogText $words)) { throw "teamCut needs ownerWords: the owner's own words asking for a smaller team, one line of at most 300 characters." }
            $teamCut = [ordered]@{ownerWords=$words}
        }
        $cuts = @()
        if (!$runSession) {
            foreach ($i in 0,1) { $lead = @('builder','tester')[$i]; if ($team[$lead].scouts -lt $row[$i]) { $cuts += "$lead helpers $($team[$lead].scouts) of $($row[$i])" }; if (!$team[$lead].review) { $cuts += "$lead review off" } }
            if ($team.reviewer.scouts -lt $row[2]) { $cuts += "reviewer helpers $($team.reviewer.scouts) of $($row[2])" }
        }
        if (!$runSession -and $team.fixRounds -lt $row[3]) { $cuts += "fix rounds $($team.fixRounds) of $($row[3])" }
        if ($cuts.Count -and !$teamCut) { throw "This plan is smaller than the $size team ($($cuts -join '; ')). That needs the owner's own words: add teamCut.ownerWords, or keep the default team." }
        $team.source = if ($p.PSObject.Properties['team']) { 'proposal' } else { 'default' }
        # The fewest model calls this plan can make: each lead's call, its plan call and scouts, its review, and the final review.
        $minimum = 1
        foreach ($lead in 'builder','tester','reviewer') {
            $minimum += 1 + $(if ($team[$lead].scouts) { 1 + $team[$lead].scouts } else { 0 }) + $(if ($lead -ne 'reviewer' -and $team[$lead].review) { 1 } else { 0 })
        }
        if ($p.graph -eq 'investigate-first') { $minimum += 1 }
        if ($team.maxCalls -and $team.maxCalls -lt $minimum) { throw "team.maxCalls is below this plan's minimum of $minimum model calls." }
        # Contract A10: optional ambition object, normalised, bound into the plan file and its hash.
        $ambition = [ordered]@{}
        if ($p.PSObject.Properties['ambition']) {
            $a = $p.ambition
            if ($a -isnot [Management.Automation.PSCustomObject]) { throw 'ambition must be an object.' }
            $keys = 'lenses','why','expert','source','target','check','ladder'
            foreach ($prop in $a.PSObject.Properties) { if ($prop.Name -cnotin $keys) { throw "Unsupported ambition key: $($prop.Name)." } }
            foreach ($key in $keys) {
                if (!$a.PSObject.Properties[$key]) { continue }
                $value = $a.$key
                $list = $key -in 'lenses','ladder'
                if ($list -and $value -isnot [array]) { throw "ambition.$key must be a list of text." }
                if (!$list -and $value -isnot [string]) { throw "ambition.$key must be text." }
                $items = @(foreach ($item in @($value)) {
                    if ($item -isnot [string]) { throw "ambition.$key must contain only text." }
                    $text = $item.Trim()
                    if ($text.Length -gt 300) { throw "ambition.$key is longer than 300 characters." }
                    if ($text -match '(?im)^\s*(ROUTE|BLOCKED|AMBITION)\s*:') { throw "Reserved control line in ambition.$key." }
                    $text
                })
                if ($key -eq 'lenses' -and ($items.Count -gt 3 -or @($items | Where-Object { $_ -cnotin 'altitude','depth','range' }).Count -or @($items | Sort-Object -Unique).Count -ne $items.Count)) {
                    throw 'ambition.lenses takes up to three of altitude, depth and range, without repeats.'
                }
                if ($key -eq 'ladder' -and ($items.Count -lt 1 -or $items.Count -gt 3 -or @($items | Where-Object { !$_ }).Count)) { throw 'ambition.ladder takes one to three non-empty steps.' }
                if ($list) { $ambition[$key] = $items } else { $ambition[$key] = $items[0] }
            }
        }
        # Contract A11: after a send-back the fix proposal carries what the run should learn; bound by an OWNERFIX plan line.
        $ownerFix = $null
        if ($p.PSObject.Properties['ownerFix'] -and !$sentBack) { throw 'ownerFix belongs only to a fix proposed after a send-back.' }
        if ($sentBack) {
            $f = $p.ownerFix
            if ($f -isnot [Management.Automation.PSCustomObject]) { throw 'After a send-back the proposal needs ownerFix with lesson, category, and check or noCheckReason.' }
            foreach ($prop in $f.PSObject.Properties) { if ($prop.Name -cnotin 'lesson','category','check','noCheckReason') { throw "Unsupported ownerFix key: $($prop.Name)." } }
            foreach ($field in @{lesson=200;category=60}.GetEnumerator()) {
                $value = $f.($field.Key)
                if ($value -isnot [string] -or !$value.Trim() -or $value.Trim().Length -gt $field.Value) { throw "ownerFix.$($field.Key) needs text of at most $($field.Value) characters." }
                if (!(LessonText $value '' $field.Value)) { throw "ownerFix.$($field.Key) contains a secret, link, path or control character. Reword it." }
            }
            $hasCheck = [bool]$f.PSObject.Properties['check']; $hasReason = [bool]$f.PSObject.Properties['noCheckReason']
            if ($hasCheck -eq $hasReason) { throw 'ownerFix needs either check or noCheckReason.' }
            $check = $null; $reason = ''
            if ($hasCheck) {
                $c = $f.check
                if ($c -isnot [Management.Automation.PSCustomObject] -or $c.id -isnot [string] -or $c.id -cnotmatch '^[a-zA-Z0-9_.-]+$' -or $c.exe -isnot [string] -or !$c.exe.Trim() -or
                    $c.args -isnot [array] -or @($c.args | Where-Object { $_ -isnot [string] }).Count) { throw 'ownerFix.check needs id (letters, digits, . _ -), exe and an args list of text.' }
                if (!(SafeCommandText ((@($c.exe) + @($c.args)) -join " "))) { throw "ownerFix.check contains a credential or link. Name the command without it." }
                $cfg0 = (FileText $checks) | ConvertFrom-Json
                # A proposed check with the same id and the same command (filed by an earlier revision's run) is reused, not refused.
                $command0 = (@($c.exe.Trim()) + @($c.args)) -join ' '
                if (@($cfg0.checks | Where-Object { $_ -and $_.id -ceq $c.id }).Count -or
                    @($cfg0.proposedChecks | Where-Object { $_ -and $_.id -ceq $c.id -and ((@($_.exe) + @($_.args)) -join ' ') -cne $command0 }).Count) { throw "ownerFix.check id $($c.id) is already used in checks.json. Choose another id." }
                $check = [ordered]@{id=$c.id;exe=$c.exe.Trim();args=@($c.args)}
            } else {
                $reason = "$($f.noCheckReason)".Trim()
                if (!$reason -or $reason.Length -gt 200 -or !(LessonText $reason '')) { throw 'ownerFix.noCheckReason needs safe text of at most 200 characters.' }
            }
            $ownerFix = [ordered]@{feedback=$sentBack.text;passed=@($sentBack.passed);lesson=$f.lesson.Trim();category=$f.category.Trim();check=$check;noCheckReason=$reason}
        }
        # Optional: lessons and notes the planner applied, resolved to their text for the viewer.
        $lessonsUsed = @()
        if ($p.PSObject.Properties['lessonsUsed']) {
            if ($p.lessonsUsed -isnot [array]) { throw 'lessonsUsed must be a list of lesson and note IDs.' }
            $lessonRows = @(); $lessonsFile = Join-Path $projectPath '.vibe-loop/lessons.md'
            if ([IO.File]::Exists($lessonsFile)) { $lessonRows = @([IO.File]::ReadAllLines($lessonsFile,$utf8)) }
            $globalRows = @()
            if (@($p.lessonsUsed | Where-Object { "$_" -like 'G-*' }).Count) { $globalRows = @((NodeText (Join-Path $PSScriptRoot 'notes.cjs') @('read')) -split '\r?\n') }
            # D8: "L-003" reaches every agent (or the row's own kind:), "L-003:builder,tester" only those kinds.
            foreach ($item in @($p.lessonsUsed | Select-Object -Unique)) {
                if ($item -isnot [string] -or $item -cnotmatch '^([LG]-\d{3,})(?::([a-z][\w-]*(?:,[a-z][\w-]*)*))?$') { throw "lessonsUsed has an invalid ID: $item" }
                $id = $Matches[1]; $kinds = @(if ($Matches[2]) { $Matches[2] -split ',' })
                $rows = if ($id -like 'L-*') { $lessonRows } else { $globalRows }
                $row = $rows | Where-Object { $_ -match "^\|\s*$id\s*\|\s*(observed|approved|trial)\s*\|" } | Select-Object -First 1
                if (!$row) { throw "lessonsUsed names $id, which is not an observed, approved or trial lesson or note." }
                $cells = $row -split '\|'
                if (!$kinds.Count -and $cells.Count -gt 6 -and $cells[6] -match '\bkind:\s*([a-z][\w-]*)' -and $Matches[1] -ne 'all') { $kinds = @($Matches[1]) }
                $lessonsUsed += [ordered]@{id=$id;store=$(if ($id -like 'L-*') { 'project' } else { 'global' });text=(LessonText $cells[4].Trim() '(not shown: the stored text looks sensitive)' 300);kinds=$kinds}
            }
            # A hard cap on what any one agent's brief receives.
            foreach ($kind in @(@($lessonsUsed | ForEach-Object { $_.kinds }) + '(all)' | Select-Object -Unique)) {
                $chars = (@($lessonsUsed | Where-Object { !$_.kinds.Count -or $_.kinds -contains $kind } | ForEach-Object { $_.text.Length + 10 }) + 0 | Measure-Object -Sum).Sum
                if ($chars -gt 1500) { throw "lessonsUsed gives $kind agents $chars characters of lessons; the cap is 1500. Choose fewer." }
            }
        }
        if ($runSession) {
            . (Join-Path $PSScriptRoot 'codex\session.ps1')
            $skills = SkillChoices $p
            $resolved = ResolveGraph $p.graph
            $graphSpec = NormalizeGraph $resolved.graph ((FileText $checks) | ConvertFrom-Json) $size $(if ($resolved.file) { 'project' } else { '' })
            # Lean loop (D4): criteria come only from the owner's sentences. A warning, not a refusal.
            $ownerSentences = @([regex]::Split($p.task.Trim(),'(?<=[.!?])\s+|\r?\n') | Where-Object { $_.Trim() }).Count
            $criteriaLines = @($p.criteria -split '\r?\n' | Where-Object { $_ -match '^\s*\d+[.)]' }).Count
            if ($criteriaLines -gt $ownerSentences + 2) { Write-Output "Warning: $criteriaLines numbered criteria for $ownerSentences sentence(s) of the owner's request. Keep only criteria an owner sentence asks for; put the rest in later." }
            # Backlog 21: a time budget from the last comparable run unless the plan sets one; a plan's budget above it needs a reason.
            $fraction = BudgetFraction ((FileText $checks) | ConvertFrom-Json)
            $last = LastComparableRun $projectPath $graphSpec.id $size
            $computed = if ($last) { [Math]::Round($fraction * [double]$last.elapsedMinutes,1) } else { 0 }
            $budget = $null; $budgetLine = 'Time budget: none (no comparable run in Measurements for this graph or size).'
            if ($minutesBudget) {
                $why = if ($p.PSObject.Properties['budgetReason']) { "$($p.budgetReason)".Trim() } else { '' }
                if ($why -and ($why -match '[\r\n]' -or $why.Length -gt 200 -or !(LessonText $why '' 200))) { throw 'budgetReason must be one line of safe text, at most 200 characters.' }
                if ($computed -and $minutesBudget -gt $computed -and !$why) { throw "minutesBudget $minutesBudget is above the computed budget of $computed minutes ($fraction of the last comparable run, $($last.elapsedMinutes) minutes). Lower it, or add budgetReason: one line saying why this run needs more." }
                $budget = [ordered]@{minutes=$minutesBudget;source='plan';fraction=$fraction;reason=$why}
                $budgetLine = "Time budget: $minutesBudget minutes (set by the plan$(if ($why) { ": $why" })$(if ($last) { "; the last comparable run took $($last.elapsedMinutes) minutes" }))."
            } elseif ($computed) {
                $budget = [ordered]@{minutes=$computed;source='computed';fraction=$fraction}
                $budgetLine = "Time budget: $computed minutes ($fraction of the last comparable run, $($last.elapsedMinutes) minutes, graph $($last.graph) on $((UtcText $last.at).Substring(0,10)))."
            }
            if ($budget -and $last) {
                $budget.lastRun = [ordered]@{minutes=[double]$last.elapsedMinutes;graph="$($last.graph)";size="$($last.size)";at=(UtcText $last.at)}
                $budget.agents = [ordered]@{}; foreach ($a in @($last.minutes.PSObject.Properties | Where-Object { $_ })) { $budget.agents[$a.Name] = [Math]::Round($fraction * ([double]$a.Value.working + [double]$a.Value.review),1) }
            }
            # Backlog 21: on this project's past timings per agent, can this team fit the budget? A suggestion, not a refusal.
            $fitLine = ''
            if ($budget) {
                $past = @{}; foreach ($run in @(MeasurementRuns $projectPath)) { foreach ($a in @($run.minutes.PSObject.Properties | Where-Object { $_ })) { if (!$past.ContainsKey($a.Name)) { $past[$a.Name] = @() }; $past[$a.Name] += [double]$a.Value.working + [double]$a.Value.review } }
                $median = { param($xs) $s = @($xs | Sort-Object); if (!$s.Count) { 0 } elseif ($s.Count % 2) { $s[[int][Math]::Floor($s.Count / 2)] } else { ($s[$s.Count / 2 - 1] + $s[$s.Count / 2]) / 2 } }
                $all = & $median @($past.Values | ForEach-Object { $_ })
                if ($all -gt 0) {
                    $est = @{}; foreach ($n in @($graphSpec.nodes)) { $mine = if ($last -and $last.minutes) { $last.minutes.($n.id) } else { $null }; $est[$n.id] = if ($mine) { [double]$mine.working + [double]$mine.review } elseif ($past.ContainsKey($n.id)) { & $median $past[$n.id] } else { $all } }
                    $memo = @{}
                    $longest = $null; $longest = { param($id) if (!$memo.ContainsKey($id)) { $node = @($graphSpec.nodes | Where-Object { $_.id -eq $id })[0]; $memo[$id] = $est[$id] + [double](@(@($node.after) | ForEach-Object { & $longest $_ }) + 0 | Measure-Object -Maximum).Maximum }; $memo[$id] }
                    # The budget is wall-clock time: add what the last comparable run spent after its agents finished (checks, final review).
                    $overhead = 0.0
                    if ($last -and $last.minutes) { $finish = [double](@(@($last.minutes.PSObject.Properties | Where-Object { $_ }) | ForEach-Object { [double]$_.Value.working + [double]$_.Value.review + [double]$_.Value.waiting }) + 0 | Measure-Object -Maximum).Maximum; $overhead = [Math]::Max(0,[double]$last.elapsedMinutes - $finish) }
                    $total = [Math]::Round([double](@(@($graphSpec.nodes) | ForEach-Object { & $longest $_.id }) | Measure-Object -Maximum).Maximum + $overhead,1)
                    if ($total -gt $budget.minutes) {
                        $fitLine = "Warning: on this project's past timings this plan takes about $total minutes, over its time budget of $($budget.minutes) minutes. $(if (@($graphSpec.nodes).Count -gt 1 -or $size -ne 'small') { "A smaller plan would fit better: one agent, the checks and one final review." } else { 'Cut the criteria to what the owner asked for, or set minutesBudget with budgetReason.' }) The choice is yours."
                    }
                }
            }
            if ($teamCut) { $team.teamCut = $teamCut }
            $next = $Revision + 1
            $intentFix = if ($intentGap) { [ordered]@{gap=$intentGap.text;revision=[int]$intentGap.revision;passed=@($intentGap.passed)} } else { $null }
            $planPath = Join-Path $dir "plan-$next.txt"
            [IO.File]::WriteAllText($planPath, $p.criteria.Trim() + [Environment]::NewLine + 'RUN: session' + [Environment]::NewLine + 'SKILLS: ' + ($skills | ConvertTo-Json -Compress -Depth 4) + [Environment]::NewLine + 'GRAPH: ' + ($graphSpec | ConvertTo-Json -Compress -Depth 8) +
                [Environment]::NewLine + 'AMBITION: ' + ($ambition | ConvertTo-Json -Compress -Depth 4) +
                $(if ($ownerFix) { [Environment]::NewLine + 'OWNERFIX: ' + ($ownerFix | ConvertTo-Json -Compress -Depth 5) } else { '' }) +
                $(if ($intentFix) { [Environment]::NewLine + 'INTENTFIX: ' + ($intentFix | ConvertTo-Json -Compress) } else { '' }) +
                [Environment]::NewLine + "MODE: $mode" + [Environment]::NewLine + 'TEAM: ' + ($team | ConvertTo-Json -Compress -Depth 4),$utf8)
            $event = [ordered]@{kind='proposal';revision=$next;task=$p.task;text=$p.criteria;checksHash=$checksHash;planHash=(Get-FileHash -LiteralPath $planPath).Hash;run='session';graph=$p.graph;reason=$p.reason;graphSpec=$graphSpec}
            if ($resolved.file) { $event.graphFile = $resolved.file; $event.graphHash = $resolved.hash }
            $event.origin = switch ($graphSpec.source) { 'catalog' { 'default' } 'project' { 'custom' } default { 'built-in' } }
            $event.defaultId = $graphSpec.defaultId
            if ($ambition.Count) { $event.ambition = $ambition }
            if ($ownerFix) { $event.ownerFix = $ownerFix }
            if ($intentFix) { $event.intentFix = $intentFix }
            if ($lessonsUsed.Count) { $event.lessonsUsed = $lessonsUsed }
            if ($teamCut) { $event.teamCut = $teamCut }
            $event.skills = $skills
            if ($later.Count) { $event.later = $later }
            if ($budget) { $event.budget = $budget; $event.minutesBudget = $budget.minutes }
            $event.mode = $mode; $event.team = $team; $event.title = $title
            if ($Revision -eq 0 -and ($history | Where-Object { $_.kind -eq 'working' -and $_.role -eq 'planner' })) { Emit ([ordered]@{kind='done';role='planner';text='Proposal ready for review.'}) }
            Emit $event
            Write-Output "Session $Session | revision $next | awaiting approval | session mode, graph $($graphSpec.id): $(@($graphSpec.nodes | ForEach-Object { $_.label }) -join ', ')"
            Write-Output $budgetLine
            if ($fitLine) { Write-Output $fitLine }
            if ($liveViewer) { & "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $p.task -LiveDirectory $dir -PreviewOnly -NoBrowser:($NoBrowser -or $next -gt 1) }
            elseif ($display -eq 'image') { "Graph picture: $(GraphSvg $graphSpec (Join-Path $sessionFolder 'graph.svg'))" }
            return
        }
        if ($p.graph -cnotin 'standard','investigate-first' -or $p.workOrder -cnotin 'parallel','test-first','build-first' -or $p.allowSpecialist -isnot [bool]) { throw 'Unsupported graph, order or specialist setting.' }
        if ($teamCut) { $team.teamCut = $teamCut }
        # Plan origin describes the proposal for the viewer only; it never enters plan-<n>.txt or planHash.
        $node = (Get-Command (Exe 'node') -CommandType Application | Select-Object -First 1).Source
        # Windows PowerShell decodes native output with the console code page; node writes UTF-8.
        $consoleEncoding = [Console]::OutputEncoding
        try { [Console]::OutputEncoding = $utf8 } catch { }
        try { $originJson = & $node (Join-Path $PSScriptRoot 'plan-origin.cjs') (Resolve-Path -LiteralPath $ProposalFile).Path }
        finally { try { [Console]::OutputEncoding = $consoleEncoding } catch { } }
        if ($LASTEXITCODE -ne 0) { throw 'Invalid plan origin. Use a catalog ID from node defaults/catalog.cjs find, or scratch.' }
        $origin = $originJson | ConvertFrom-Json
        $cfg = (FileText $checks) | ConvertFrom-Json
        if ($cfg.PSObject.Properties['maxSpecialistCalls'] -and $cfg.maxSpecialistCalls -eq 0) { $p.allowSpecialist = $false }
        if ($p.graph -eq 'standard') { $p.allowSpecialist = $false }
        $next = $Revision + 1
        # Contract A21: after a not-met intent check the next revision carries the gap, bound by an INTENTFIX plan line.
        $intentFix = if ($intentGap) { [ordered]@{gap=$intentGap.text;revision=[int]$intentGap.revision;passed=@($intentGap.passed)} } else { $null }
        $route = [ordered]@{graph=$p.graph;workOrder=$p.workOrder;allowSpecialist=$p.allowSpecialist;reason=$p.reason;builder=$p.builder;tester=$p.tester;reviewer=$p.reviewer}
        $planPath = Join-Path $dir "plan-$next.txt"
        [IO.File]::WriteAllText($planPath, $p.criteria.Trim() + [Environment]::NewLine + 'ROUTE: ' + ($route | ConvertTo-Json -Compress) +
            [Environment]::NewLine + 'AMBITION: ' + ($ambition | ConvertTo-Json -Compress -Depth 4) +
            $(if ($ownerFix) { [Environment]::NewLine + 'OWNERFIX: ' + ($ownerFix | ConvertTo-Json -Compress -Depth 5) } else { '' }) +
            $(if ($intentFix) { [Environment]::NewLine + 'INTENTFIX: ' + ($intentFix | ConvertTo-Json -Compress) } else { '' }) +
            [Environment]::NewLine + "MODE: $mode" + [Environment]::NewLine + 'TEAM: ' + ($team | ConvertTo-Json -Compress -Depth 4),$utf8)
        $event = [ordered]@{kind='proposal';revision=$next;task=$p.task;text=$p.criteria;checksHash=$checksHash;planHash=(Get-FileHash -LiteralPath $planPath).Hash}
        foreach ($key in $route.Keys) { $event[$key] = $route[$key] }
        $event.origin = $origin.origin
        $event.defaultId = $origin.defaultId
        $event.changes = @($origin.changes)
        $event.responsibilities = @($origin.responsibilities)
        $event.proposedTools = @($origin.proposedTools)
        $event.followUps = @($origin.followUps)
        if ($ambition.Count) { $event.ambition = $ambition }
        if ($ownerFix) { $event.ownerFix = $ownerFix }
        if ($intentFix) { $event.intentFix = $intentFix }
        if ($lessonsUsed.Count) { $event.lessonsUsed = $lessonsUsed }
        $event.mode = $mode
        $event.team = $team
        $event.title = $title
        if ($teamCut) { $event.teamCut = $teamCut }
        if ($Revision -eq 0 -and ($history | Where-Object { $_.kind -eq 'working' -and $_.role -eq 'planner' })) {
            Emit ([ordered]@{kind='done';role='planner';text='Proposal ready for review.'})
        }
        Emit $event
        Write-Output "Session $Session | revision $next | awaiting approval"
        if ($display -eq 'live') { & "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $p.task -LiveDirectory $dir -PreviewOnly -NoBrowser:($NoBrowser -or $next -gt 1) }
        return
    }
    if (!$latest -or $Revision -lt 1) { throw 'A displayed proposal is required.' }
    if ($sentBack -and !$fixProposed) { throw 'The owner sent this revision back. Propose the fix as a new revision first.' }
    if ($intentGap -and [int]$latest.revision -le [int]$intentGap.revision) { throw 'The intent check found a gap. Propose the fix as a new revision first.' }
    $planPath = Join-Path $dir "plan-$Revision.txt"
    if ((Get-FileHash -LiteralPath $planPath).Hash -ne $latest.planHash -or $latest.checksHash -ne $checksHash) { throw 'Plan or checks changed. Publish a fresh proposal.' }
    # Contract A13: who starts the run. Autonomous runs are started by the orchestrator; review-first ones only by the owner.
    $mode = if ($latest.mode) { $latest.mode } else { 'autonomous' }
    if (!$By) { $By = if ($mode -eq 'autonomous') { 'orchestrator' } else { 'owner' } }
    if ($By -eq 'orchestrator' -and $mode -ne 'autonomous') { throw 'This revision is review-first: only the owner can approve it.' }
    $startedText = if ($By -eq 'orchestrator') { "Started by the orchestrator under the owner's standing instruction" } else { 'Approved by the owner' }
    # Contract A14: a readable plan.md beside the session log; the bound plan stays plan-<n>.txt.
    $cfgNow = (FileText $checks) | ConvertFrom-Json
    $sessionPlan = $latest.run -eq 'session'
    if (!$sessionPlan -and !$IsWin) { throw 'Background mode needs Windows. On this computer run Vibe Loop in session mode from Claude Code.' }
    $models = if ($sessionPlan) {
        foreach ($n in @($latest.graphSpec.nodes)) { "- $($n.label) ($($n.kind), Opus session, $($n.helpers) Sonnet helper(s), $(if ($n.review) { "own Codex review, risky: $($n.risk)" } else { 'no own review' })): owns $(if (@($n.paths).Count) { @($n.paths) -join ', ' } else { 'no project files' }). $($n.job)" }
        if ($latest.graphSpec.reviewer) { "- Reviewer (Opus session, $($latest.graphSpec.reviewer.helpers) Sonnet helper(s)): $($latest.graphSpec.reviewer.job)" } else { '- No reviewer session: one final Codex review follows the checks.' }
    } else { foreach ($role in 'builder','tester','reviewer','investigator','specialist') {
        $model = if ($Engine -eq 'claude' -and ((FileText (Join-Path $PSScriptRoot "claude\headers\$role.yml")) -match '(?m)^model:\s*(\S+)')) { $Matches[1] } else { 'the Codex CLI default' }
        "- $role ($model): $(if ($latest.$role) { $latest.$role } else { 'consulted only when the graph calls for it' })"
    } }
    $planText = @(
        "# Plan, session $Session, revision $Revision", '',
        "Goal: $($latest.task)", '', '## Acceptance criteria', $latest.text, '',
        "Mode: $mode. $startedText.",
        $(if ($sessionPlan) { "Run: session mode. Every agent is a real Claude Code session opened by the orchestrator. Graph: $($latest.graphSpec.label) ($($latest.graphSpec.source)$(if ($latest.graphSpec.reason) { ": $($latest.graphSpec.reason)" }))." } else { "Run: background mode. The kit's script runs the agents as one-shot calls; they are not sessions. Route: $($latest.graph), work order $($latest.workOrder), specialist $(if ($latest.allowSpecialist) { 'allowed' } else { 'not allowed' })." }), '',
        '## Roles', ($models -join [Environment]::NewLine), '',
        $(if (@($latest.later | Where-Object { $_ }).Count) { "## Later (not in this run; for the owner)$([Environment]::NewLine)$((@($latest.later | Where-Object { $_ }) | ForEach-Object { "- $_" }) -join [Environment]::NewLine)$([Environment]::NewLine)" } else { '' }),
        $(if ($latest.budget) { "Time budget: $($latest.budget.minutes) minutes$(if ($latest.budget.lastRun) { "; the last comparable run took $($latest.budget.lastRun.minutes) minutes (graph $($latest.budget.lastRun.graph))" })$(if ($latest.budget.reason) { ". Why more: $($latest.budget.reason)" }).$([Environment]::NewLine)" } elseif ($sessionPlan) { "Time budget: none (no comparable run).$([Environment]::NewLine)" } else { '' }),
        "Limits: maxRounds $($cfgNow.maxRounds), $($cfgNow.minutesPerCall) minutes per call, $($cfgNow.minutesTotal) minutes in total.", '',
        '## Stop conditions (the only reasons an autonomous run returns early)',
        '- A secret, credential, account, payment or paid service that was not provided.',
        '- An irreversible or outward-facing action.',
        '- Ambiguity where a wrong guess wastes most of the work and no reversible default exists.',
        '- Stuck after three materially different approaches following root-cause debugging.',
        "- The kit's time, attempt or budget limits."
    ) -join [Environment]::NewLine
    [void][IO.Directory]::CreateDirectory($sessionFolder)
    [IO.File]::WriteAllText((Join-Path $sessionFolder 'plan.md'),$planText + [Environment]::NewLine,$utf8)
    if ($sessionPlan -and $latest.graphFile -and (![IO.File]::Exists($latest.graphFile) -or (Get-FileHash -LiteralPath $latest.graphFile).Hash -ne $latest.graphHash)) { throw 'Graph changed. Propose again.' }
    $approvedEvent = [ordered]@{kind='approved';revision=$Revision;by=$By;text=$startedText;utc=[DateTime]::UtcNow.ToString('o')}
    if ($sessionPlan -and !$env:CLAUDE_CODE_SESSION_ID -and !$env:CLAUDE_CODE_HOST_SESSION_ID) { throw 'Approve a session-mode run from the orchestrator chat itself: no Claude Code session id was found in this shell.' }
    if ($sessionPlan) { $approvedEvent.run = 'session'; $approvedEvent.orchestratorSessionId = "$env:CLAUDE_CODE_SESSION_ID"; $approvedEvent.orchestratorHostId = "$env:CLAUDE_CODE_HOST_SESSION_ID" }
    Emit $approvedEvent
    $logged = AddLogLine $sessionFolder 'plan' "Revision $Revision approved: $startedText."
    if ($logged) { Emit ([ordered]@{kind='log';entry='plan';text=$logged}) }
    if ($latest.team.teamCut) { $logged = AddLogLine $sessionFolder 'decision' "Team smaller than the size default, by the owner's words: $($latest.team.teamCut.ownerWords)" @($projectPath,$Session); if ($logged) { Emit ([ordered]@{kind='log';entry='decision';text=$logged}) } }
    if ($sessionPlan) {
        # Session mode starts nothing: the orchestrator opens the sessions the Next actions name.
        . (Join-Path $PSScriptRoot 'codex\session.ps1')
        $history = @(ReadEvents); $approved = $history | Where-Object kind -eq 'approved' | Select-Object -Last 1
        SessionApprove
        $history = @(ReadEvents)
        $approved = $history | Where-Object kind -eq 'approved' | Select-Object -Last 1
        Write-Output "Session $Session | revision $Revision approved | session mode | plan: $(Join-Path $sessionFolder 'plan.md')"
        JsonOut (NextActions)
        if ($liveViewer) { & "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $latest.task -LiveDirectory $dir -PreviewOnly -NoBrowser:$NoBrowser | Out-Null }
        return
    }
} finally { $lock.Dispose() }
if ($Detach) {
    # Contract A20: the host tracks the run through Status and Wait, never through a long foreground command.
    # Start through the shell (no handle inheritance, so the caller's output pipe closes at once). The arguments travel
    # in a JSON file beside the run, so no task text is ever quoted on a command line; the start's output goes to detached.log.
    $launch = [ordered]@{start="$PSScriptRoot\start.ps1";project=$projectPath;engine=$Engine;task=$latest.task;live=$dir;plan=$planPath;noBrowser=[bool]$NoBrowser}
    [IO.File]::WriteAllText((Join-Path $dir 'detached.json'),($launch | ConvertTo-Json),$utf8)
    [IO.File]::WriteAllText((Join-Path $dir 'detached.ps1'),@'
$a = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'detached.json')) | ConvertFrom-Json
$log = Join-Path $PSScriptRoot 'detached.log'
& $a.start -Project $a.project -Engine $a.engine -Task $a.task -LiveDirectory $a.live -ApprovedPlan $a.plan -NoBrowser:$a.noBrowser *> $log
'@,$utf8)
    [void](Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $dir 'detached.ps1') + '"') -WindowStyle Hidden)
    Write-Output "Session $Session | revision $Revision started in the background | check it with: & '$PSScriptRoot\loop.ps1' -Action Wait -Project '$projectPath' -Engine $Engine -Session $Session"
    Write-Output "Start output: $(Join-Path $dir 'detached.log')"
    exit 0
}
& "$PSScriptRoot/start.ps1" -Project $projectPath -Engine $Engine -Task $latest.task -LiveDirectory $dir -ApprovedPlan $planPath -NoBrowser:$NoBrowser
exit $LASTEXITCODE
