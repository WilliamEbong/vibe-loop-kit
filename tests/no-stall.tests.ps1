# No stall (contract A20): heartbeat, stall detection with one retry, truthful Status, Detach and Wait, one
# notification per state. Real loop.ps1, start.ps1 and run.ps1 with fixture workers; no model, no window.
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $temp ('vibe-no-stall-' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $fixture 'project'
$saved = @{}; foreach ($n in 'PATH','VIBE_LOOP_HOME','VIBE_LOOP_NOTIFY_LOG','VIBE_HEARTBEAT_SECONDS','VIBE_NS_MODE','VIBE_NS_DIR','VIBE_LOOP_VIEWER') { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$sessions = @()
try {
    [void][IO.Directory]::CreateDirectory($fixture)
    $env:VIBE_LOOP_HOME = "$fixture\home"
    $env:VIBE_LOOP_NOTIFY_LOG = "$fixture\notify.log"
    $env:VIBE_HEARTBEAT_SECONDS = '1'
    $env:VIBE_NS_DIR = "$fixture\marks"
    $env:VIBE_LOOP_VIEWER = 'none'
    [void][IO.Directory]::CreateDirectory($env:VIBE_NS_DIR)
    Add-Type -OutputAssembly "$fixture\codex.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
class Worker {
    static void Main(string[] args) {
        string prompt = Console.In.ReadToEnd();
        string path = args[Array.IndexOf(args, "-o") + 1];
        string role = Path.GetFileNameWithoutExtension(path);
        role = role.Substring(role.IndexOf('-') + 1);
        string mode = Environment.GetEnvironmentVariable("VIBE_NS_MODE") ?? "";
        string marks = Environment.GetEnvironmentVariable("VIBE_NS_DIR");
        // A builder that goes quiet: no output and no CPU time until the runner ends it.
        if (role == "builder" && (mode == "silent" || mode == "slow" || (mode == "silent-once" && !File.Exists(Path.Combine(marks, "once"))))) {
            if (mode == "silent-once") File.WriteAllText(Path.Combine(marks, "once"), "");
            System.Threading.Thread.Sleep(90000);
        }
        string reply = "{\"edits\":[]}";
        if (role == "builder") reply = "{\"edits\":[{\"path\":\"src/settings.py\",\"text\":\"# fixture\"}]}";
        if (role == "reviewer") reply = "EVIDENCE: suite exit 0\nVERDICT: PASS";
        if (role.StartsWith("codex-review") || role.Contains("-review-")) reply = "VERDICT: PASS";
        File.WriteAllText(path, reply);
    }
}
'@
    $env:PATH = "$fixture;$($saved.PATH)"
    & "$PSScriptRoot\make-trial.ps1" -Path $project | Out-Null
    $cfgFile = "$project\.vibe-loop\checks.json"
    $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    $cfg.checks[0].args = @('-e','process.exit(0)')
    $cfg | Add-Member -NotePropertyName stallMinutes -NotePropertyValue 0.05 -Force
    $cfg.minutesTotal = 4
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 6))

    function Loop([string[]]$argv) {
        $ErrorActionPreference = 'Continue'
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Project $project -NoBrowser @argv 2>&1 | Out-String
        return @{out=$out;code=$LASTEXITCODE}
    }
    function NewSession {
        $file = "$fixture\proposal-$([guid]::NewGuid().ToString('N')).json"
        [IO.File]::WriteAllText($file,([ordered]@{task='Change the marker';criteria='1. The marker is set. Prove with suite.';graph='standard';workOrder='parallel';allowSpecialist=$false;reason='Known file';builder='Set the marker';tester='Keep tests';reviewer='Check the marker'} | ConvertTo-Json))
        $r = Loop @('-Action','Propose','-ProposalFile',$file)
        if ($r.out -notmatch 'Session ([a-f0-9]{32})') { throw "No session: $($r.out)" }
        $script:sessions += $Matches[1]
        return $Matches[1]
    }
    function Events($id) { @([IO.File]::ReadAllLines("$temp\vibe-graph-$id\events.jsonl") | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json }) }
    function StateOf($id) { $s = (Loop @('-Action','Status','-Session',$id,'-NoViewer')).out; if ($s -notmatch '"state":\s*"(\w+)"') { throw "No state: $s" }; return $Matches[1] }
    function Notices { if ([IO.File]::Exists($env:VIBE_LOOP_NOTIFY_LOG)) { @([IO.File]::ReadAllLines($env:VIBE_LOOP_NOTIFY_LOG)) } else { @() } }

    # 1. A builder that goes quiet once is ended and tried once more; the run passes and waits for the intent check.
    $env:VIBE_NS_MODE = 'silent-once'
    $s1 = NewSession
    $r = Loop @('-Action','Approve','-Session',$s1,'-Revision','1')
    if ($r.code -ne 0 -or $r.out -notmatch 'checks the result against the request') { throw "Retried run did not pass: $($r.out)" }
    $stalls = @(Events $s1 | Where-Object kind -eq 'stalled')
    if ($stalls.Count -ne 1 -or $stalls[0].role -ne 'builder' -or $stalls[0].attempt -ne 1 -or $stalls[0].text -ne 'The Builder has gone quiet. Trying once more.') { throw "Stall not shown once: $($stalls | ConvertTo-Json -Compress)" }
    $beat = [IO.File]::ReadAllText("$temp\vibe-graph-$s1\heartbeat.json") | ConvertFrom-Json
    if (!$beat.pid -or !$beat.utc -or !$beat.lastActivityUtc -or $null -eq $beat.round) { throw 'Heartbeat incomplete' }
    if ((StateOf $s1) -ne 'intent') { throw 'Status is not intent after a PASS' }
    $run = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (@($run.calls | Where-Object label -eq 'builder').Count -ne 2) { throw 'The retry was not counted as a call' }

    # 2. A builder that goes quiet twice stops the run with a plain reason; one notification, however often Status is read.
    $env:VIBE_NS_MODE = 'silent'
    $s2 = NewSession
    $r = Loop @('-Action','Approve','-Session',$s2,'-Revision','1')
    if ($r.code -eq 0 -or $r.out -notmatch 'The Builder went quiet twice, so the run stopped\.') { throw "Second stall did not stop the run: $($r.out)" }
    if ((@(Events $s2 | Where-Object kind -eq 'stalled') | ForEach-Object { $_.attempt }) -join ',' -ne '1,2') { throw 'Stall attempts not shown' }
    if ((StateOf $s2) -ne 'stopped') { throw 'Status is not stopped' }
    [void](StateOf $s2)
    if (@(Notices | Where-Object { $_ -match "`tVibe Loop: the run stopped`t.*went quiet twice" }).Count -ne 1) { throw "Stop not notified once: $(Notices)" }

    # 3. Detach returns at once; Wait returns when the run leaves running; Intent met notifies the owner once.
    $env:VIBE_NS_MODE = ''
    $s3 = NewSession
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $r = Loop @('-Action','Approve','-Session',$s3,'-Revision','1','-Detach')
    if ($r.code -ne 0 -or $r.out -notmatch 'started in the background' -or $clock.Elapsed.TotalSeconds -gt 20) { throw "Detach did not return at once ($($clock.Elapsed.TotalSeconds) s): $($r.out)" }
    $w = Loop @('-Action','Wait','-Session',$s3,'-Seconds','180')
    if ($w.out -notmatch '"state":\s*"intent"' -or $w.out -match 'Still running') { throw "Wait did not return at the intent check: $($w.out)" }
    $r = Loop @('-Action','Intent','-Session',$s3,'-Revision','1','-Verdict','met')
    if ($r.code -ne 0 -or (StateOf $s3) -ne 'waiting') { throw "Intent met did not reach owner review: $($r.out)" }
    if (@(Notices | Where-Object { $_ -match "`tVibe Loop: waiting for your review`t" }).Count -ne 1) { throw "Owner waiting not notified once: $(Notices)" }

    # 4. A runner that disappears mid-run is dead, not running.
    $cfg.stallMinutes = 5
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 6))
    $env:VIBE_NS_MODE = 'slow'
    $s4 = NewSession
    $r = Loop @('-Action','Approve','-Session',$s4,'-Revision','1','-Detach')
    $beatFile = "$temp\vibe-graph-$s4\heartbeat.json"
    $clock.Restart()
    while (![IO.File]::Exists($beatFile) -and $clock.Elapsed.TotalSeconds -lt 60) { Start-Sleep -Milliseconds 500 }
    if (![IO.File]::Exists($beatFile)) { throw 'No heartbeat from the detached run' }
    if ((StateOf $s4) -ne 'running') { throw "A live run is not running: $((Loop @('-Action','Status','-Session',$s4,'-NoViewer')).out) BEAT: $([IO.File]::ReadAllText($beatFile))" }
    # Codex review: the heartbeat must keep refreshing, not only appear once (PowerShell 5.1 File.Replace with $null failed after the first write).
    $first = ([IO.File]::ReadAllText($beatFile) | ConvertFrom-Json).utc
    Start-Sleep -Seconds 4
    if (([IO.File]::ReadAllText($beatFile) | ConvertFrom-Json).utc -eq $first) { throw 'The heartbeat did not refresh' }
    $runner = [int](([IO.File]::ReadAllText($beatFile) | ConvertFrom-Json).pid)
    Stop-Process -Id $runner -Force
    Start-Sleep -Seconds 2
    if ((StateOf $s4) -ne 'dead') { throw 'A killed runner is not dead' }
    if ((Loop @('-Action','Status','-Session',$s4,'-NoViewer')).out -notmatch '"next":\s*"The runner is gone without finishing') { throw 'Dead run gives no next step' }
    # Codex review: the advertised next step works: a dead run's session takes the next revision.
    $file = "$fixture\proposal-next.json"
    [IO.File]::WriteAllText($file,([ordered]@{task='Change the marker';criteria='1. The marker is set. Prove with suite.';graph='standard';workOrder='parallel';allowSpecialist=$false;reason='Known file';builder='Set the marker';tester='Keep tests';reviewer='Check the marker'} | ConvertTo-Json))
    if ((Loop @('-Action','Propose','-Session',$s4,'-Revision','1','-ProposalFile',$file)).out -notmatch 'revision 2 \| awaiting approval') { throw 'A dead run did not free the session for the next revision' }
    # Codex review: Wait on an unknown session is an error, not a finished run.
    if ((Loop @('-Action','Wait','-Session',('0' * 32),'-Seconds','5')).code -eq 0) { throw 'Wait accepted an unknown session' }

    'PASS: a quiet agent is retried once and a second stall stops the run plainly; heartbeat and Status are truthful (intent, stopped, running, dead); Detach returns at once and Wait finds the end; one notification per state.'
} finally {
    foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n,$saved[$n]) }
    foreach ($id in $sessions) { $dir = "$temp\vibe-graph-$id"; if (Test-Path -LiteralPath $dir) { [IO.File]::WriteAllText("$dir\cancel",'test complete') } }
    Start-Sleep -Seconds 2
    if (!$env:VIBE_KEEP_FIXTURE) {
        foreach ($id in $sessions) { Remove-Item -LiteralPath "$temp\vibe-graph-$id" -Recurse -Force -ErrorAction SilentlyContinue }
        if ([IO.Path]::GetDirectoryName($fixture) -eq $temp.TrimEnd('\')) { Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue }
    } else { "Kept: $fixture and sessions $($sessions -join ', ')" }
}
