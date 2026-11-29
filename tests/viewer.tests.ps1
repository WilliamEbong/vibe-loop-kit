# Run under Windows PowerShell 5.1. The worker executables are synthetic and offline.
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $tempRoot ('vibe-viewer-fixture-' + [guid]::NewGuid().ToString('N'))
$oldPath = $env:PATH
# The suite decides the viewer mode itself; an inherited VIBE_LOOP_VIEWER would change the launcher's choice.
$env:VIBE_LOOP_VIEWER = $null
$liveDirs = @()
$demoLinks = @()
$suiteStart = Get-Date
try {
    & node "$PSScriptRoot\origin.test.cjs"
    if ($LASTEXITCODE -ne 0) { throw 'Plan origin test failed.' }
    & node "$PSScriptRoot\notes.test.cjs"
    if ($LASTEXITCODE -ne 0) { throw 'Global notes test failed.' }
    [void][IO.Directory]::CreateDirectory($fixture)
    Add-Type -OutputAssembly "$fixture\codex.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
class Worker {
    static int Main(string[] args) {
        string prompt = Console.In.ReadToEnd();
        string answer;
        if (prompt.StartsWith("Implement the plan")) answer = "{\"edits\":[{\"path\":\"src/flag.js\",\"text\":\"module.exports = true;\"}]}";
        else if (prompt.StartsWith("Design tests independently")) answer = "{\"edits\":[]}";
        else if (prompt.StartsWith("Review the task")) answer = "EVIDENCE: suite exit 0\nVERDICT: PASS";
        else if (prompt.StartsWith("Independent review")) answer = "VERDICT: PASS";
        else return 3;
        int output = Array.IndexOf(args, "-o");
        if (output >= 0) File.WriteAllText(args[output + 1], answer);
        else if (Array.IndexOf(args, "--print") >= 0) Console.WriteLine("{\"type\":\"result\",\"is_error\":false,\"result\":\"" + answer.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\n", "\\n") + "\"}");
        else return 4;
        return 0;
    }
}
'@
    Copy-Item -LiteralPath "$fixture\codex.exe" -Destination "$fixture\claude.exe"
    $env:PATH = "$fixture;$oldPath"
    foreach ($engine in 'codex','claude') {
        $project = Join-Path $fixture "project $engine"
        & "$PSScriptRoot\make-trial.ps1" -Path $project
        $cfgPath = "$project\.vibe-loop\checks.json"
        $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
        $cfg.checks[0].args = @('-e','if(require("./src/flag.js")!==true)process.exit(1)')
        [IO.File]::WriteAllText($cfgPath,($cfg | ConvertTo-Json -Depth 6))
        $live = Join-Path $fixture "live $engine"
        $liveDirs += $live
        [void][IO.Directory]::CreateDirectory($live)
        $route = [ordered]@{graph='standard';reason='The flag is fully specified.';builder='Create the flag';tester='Check the flag';reviewer='Check the output';workOrder='test-first';allowSpecialist=$false}
        $plan = Join-Path $live 'approved.txt'
        [IO.File]::WriteAllLines($plan,@('1. The flag is true. Prove with suite.', ('ROUTE: ' + ($route | ConvertTo-Json -Compress))))
        $eventPath = Join-Path $live 'events.jsonl'
        # A complete approval record: task, plan hash and checks hash, as loop.ps1 writes them.
        $proposal = [ordered]@{kind='proposal';revision=1;task='Enable the flag';text='1. The flag is true. Prove with suite.';checksHash=(Get-FileHash -LiteralPath $cfgPath -Algorithm SHA256).Hash;planHash=(Get-FileHash -LiteralPath $plan).Hash} + $route
        $proposalLine = $proposal | ConvertTo-Json -Compress
        [IO.File]::WriteAllLines($eventPath,@($proposalLine))
        $argsForRun = @{Project=$project;Task='Enable the flag';Engine=$engine;LiveDirectory=$live;NoBrowser=$true}
        $url = & "$kit\start.ps1" @argsForRun -PreviewOnly
        $uri = [uri]$url
        if ($uri.Host -ne '127.0.0.1' -or $uri.AbsolutePath -notmatch '^/[a-f0-9]{48}/$') { throw "Invalid live address: $url" }
        if ((& "$kit\start.ps1" @argsForRun -PreviewOnly) -ne $url) { throw 'Preview unexpectedly opened another server.' }
        if (Test-Path -LiteralPath "$project\src\flag.js") { throw 'A preview launched the builder.' }
        # A restarted server keeps the address, so a tab that is already open reconnects.
        Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$live*" } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        if ((& "$kit\start.ps1" @argsForRun -PreviewOnly) -ne $url) { throw 'A restarted viewer changed its address.' }
        # The browser opens once per session: not again on a reused server, nor after a restart.
        $opens = Join-Path $fixture "opens-$engine.log"
        $env:VIBE_LOOP_OPEN_LOG = $opens
        try {
            $live2 = Join-Path $fixture "live2 $engine"
            $liveDirs += $live2
            [void][IO.Directory]::CreateDirectory($live2)
            Copy-Item -LiteralPath $eventPath -Destination (Join-Path $live2 'events.jsonl')
            $openArgs = @{Project=$project;Task='Enable the flag';Engine=$engine;LiveDirectory=$live2}
            $url2 = & "$kit\start.ps1" @openArgs -PreviewOnly
            [void](& "$kit\start.ps1" @openArgs -PreviewOnly)
            Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$live2*" } |
                ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
            if ((& "$kit\start.ps1" @openArgs -PreviewOnly) -ne $url2) { throw 'Restart changed the address.' }
            if (@(Get-Content -LiteralPath $opens).Count -ne 1) { throw "The browser was opened $(@(Get-Content -LiteralPath $opens).Count) times for one session." }
            # A headless start first (as Begin with -NoBrowser) must not stop the first window-enabled call from opening one.
            $live3 = Join-Path $fixture "live3 $engine"
            $liveDirs += $live3
            [void][IO.Directory]::CreateDirectory($live3)
            Copy-Item -LiteralPath $eventPath -Destination (Join-Path $live3 'events.jsonl')
            $before3 = @(Get-Content -LiteralPath $opens).Count
            $args3 = @{Project=$project;Task='Enable the flag';Engine=$engine;LiveDirectory=$live3}
            [void](& "$kit\start.ps1" @args3 -PreviewOnly -NoBrowser)
            [void](& "$kit\start.ps1" @args3 -PreviewOnly)
            [void](& "$kit\start.ps1" @args3 -PreviewOnly)
            if (@(Get-Content -LiteralPath $opens).Count -ne $before3 + 1) { throw 'A headless start blocked or duplicated the window.' }
            # A stale address now answered by another local service (HTML, not the viewer's JSON) is not mistaken for the viewer.
            $live4 = Join-Path $fixture "live4 $engine"
            $liveDirs += $live4
            [void][IO.Directory]::CreateDirectory($live4)
            Copy-Item -LiteralPath $eventPath -Destination (Join-Path $live4 'events.jsonl')
            $other = Start-Process node -PassThru -WindowStyle Hidden -ArgumentList @('-e', '"require(\"http\").createServer((q,r)=>r.writeHead(200,{\"Content-Type\":\"text/html\"}).end(\"x\")).listen(0,\"127.0.0.1\",function(){require(\"fs\").writeFileSync(process.argv[1],String(this.address().port))})"', "`"$live4\other.port`"")
            $w4 = [Diagnostics.Stopwatch]::StartNew(); while (!(Test-Path "$live4\other.port") -and $w4.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 100 }
            $fakeUrl = 'http://127.0.0.1:' + (Get-Content "$live4\other.port") + '/' + ('a' * 48) + '/'
            [IO.File]::WriteAllText("$live4\ready", $fakeUrl)
            try { $real4 = & "$kit\start.ps1" -Project $project -Task 'Enable the flag' -Engine $engine -LiveDirectory $live4 -PreviewOnly -NoBrowser }
            finally { Stop-Process -Id $other.Id -Force -ErrorAction SilentlyContinue }
            if ($real4 -eq $fakeUrl) { throw 'Another local service was taken for the viewer.' }
            # Window choice: Edge app window, else Chrome, else a browser tab; "none" prints the link.
            $fakeEdge = Join-Path $fixture 'msedge.exe'; $fakeChrome = Join-Path $fixture 'chrome.exe'
            foreach ($f in $fakeEdge,$fakeChrome) { [IO.File]::WriteAllText($f,'') }
            $missing = Join-Path $fixture 'absent.exe'
            $cases = @(
                @{args=@{Edge=@($missing,$fakeEdge);Chrome=@($fakeChrome)}; want="app|$fakeEdge|--app=$url2 --user-data-dir=`"$env:LOCALAPPDATA\vibe-loop\window-profile`" --no-first-run --no-default-browser-check --disable-extensions --window-size=1440,940"},
                @{args=@{Edge=@($missing);Chrome=@($fakeChrome)}; want="app|$fakeChrome|--app=$url2 --user-data-dir=`"$env:LOCALAPPDATA\vibe-loop\window-profile`" --no-first-run --no-default-browser-check --disable-extensions --window-size=1440,940"},
                @{args=@{Edge=@($missing);Chrome=@()}; want="browser||$url2"},
                @{args=@{Edge=@($fakeEdge);Chrome=@();Mode='browser'}; want="browser||$url2"},
                @{args=@{Edge=@($fakeEdge);Chrome=@();Mode='none'}; want='link||'}
            )
            foreach ($case in $cases) {
                Remove-Item -LiteralPath $opens -ErrorAction SilentlyContinue
                $caseArgs = $case.args
                & "$kit\open-viewer.ps1" -Url $url2 @caseArgs
                $got = (Get-Content -LiteralPath $opens -Raw).Trim()
                if ($got -cne $case.want) { throw "Viewer launcher chose '$got', expected '$($case.want)'." }
            }
            try { & "$kit\open-viewer.ps1" -Url 'http://example.com/'; throw 'Launcher opened a non-viewer address.' } catch { if ("$_" -notmatch 'non-viewer') { throw } }
            # The window title names the project from the session manifest.
            [IO.File]::WriteAllText((Join-Path $live2 'session.json'), (@{project=$project;engine=$engine} | ConvertTo-Json))
            $page = (Invoke-WebRequest -UseBasicParsing -Uri $url2).Content
            if ($page -notmatch ('<title>Vibe Loop ' + [char]0xB7 + ' ' + [regex]::Escape((Split-Path $project -Leaf)) + '</title>')) { throw 'Viewer title does not name the project.' }
        } finally { $env:VIBE_LOOP_OPEN_LOG = $null }
        $events = Invoke-RestMethod -Uri ($url+'events')
        if ($events[0].kind -ne 'proposal') { throw 'Proposal not served.' }
        foreach ($asset in '','app.js','style.css','icon.svg','icon.ico') {
            if ((Invoke-WebRequest -UseBasicParsing -Uri ($url+$asset)).StatusCode -ne 200) { throw "Missing asset $asset" }
        }
        foreach ($denied in ($uri.GetLeftPart([UriPartial]::Authority)+'/events'),($url+'approved.txt'),($url+'server.cjs'),($url+'viewer.json'),($url+'events.jsonl'),($url+'index.html'),($url+'%2e%2e/viewer/server.cjs'),($url+'events?x=1')) {
            try { Invoke-WebRequest -UseBasicParsing -Uri $denied -ErrorAction Stop; throw 'Unexpectedly readable resource.' }
            catch [Net.WebException] { if ($_.Exception.Response.StatusCode -ne 404) { throw } }
        }
        # One damaged line must not hide the rest of the history.
        [IO.File]::AppendAllText($eventPath, '{kind:broken' + [Environment]::NewLine + 'null' + [Environment]::NewLine)
        if (@(Invoke-RestMethod -Uri ($url+'events')).Count -ne 1) { throw 'A damaged event line hid the history.' }
        [IO.File]::WriteAllLines($eventPath,@($proposalLine))
        # A linked event log could expose another file, so the server refuses it.
        $linked = Join-Path $fixture "linked-$engine.jsonl"
        Move-Item -LiteralPath $eventPath -Destination $linked
        New-Item -ItemType HardLink -Path $eventPath -Target $linked | Out-Null
        try { Invoke-WebRequest -UseBasicParsing -Uri ($url+'events') -ErrorAction Stop | Out-Null; throw 'A linked event log was served.' }
        catch [Net.WebException] { if ($_.Exception.Response.StatusCode -ne 503) { throw } }
        # A 503 still means the server is alive, so the launcher must not start a second one.
        if ((& "$kit\start.ps1" @argsForRun -PreviewOnly) -ne $url) { throw 'A 503 made the launcher start another viewer.' }
        Remove-Item -LiteralPath $eventPath; Move-Item -LiteralPath $linked -Destination $eventPath
        [IO.File]::AppendAllText($eventPath, '{"kind":"approved","revision":1}' + [Environment]::NewLine)
        & "$kit\start.ps1" @argsForRun -ApprovedPlan $plan
        if ($LASTEXITCODE -ne 0) { throw "Approved $engine run failed." }
        if (([IO.File]::ReadAllText("$live\ready")) -ne $url) { throw 'Approval opened another server.' }
        $final = @(Invoke-RestMethod -Uri ($url+'events') | ForEach-Object { $_ })
        if ($final[0].kind -ne 'proposal' -or $final[1].kind -ne 'approved' -or
            $final[-1].kind -ne 'end' -or $final[-1].status -ne 'PASS') { throw "Missing $engine run lifecycle." }
        $result = Get-Content -LiteralPath "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
        if ($result.planSource -ne 'approved' -or ($result.roleCalls -join ',') -ne 'tester,builder,reviewer') {
            throw "Unexpected worker execution for approved $engine run"
        }
        Write-Output "PASS $engine viewer preserved the URL, proposal, approved order, worker activity and final result."
    }
    # The demo runs the way its shortcut runs it (powershell -File), opens nothing here, and allows one copy at a time.
    $demoEvents = Join-Path $fixture 'demo-events.jsonl'
    [IO.File]::WriteAllLines($demoEvents, @('{"kind":"working","role":"planner","text":"Plan"}', '{"kind":"end","status":"PASS","text":"PASS."}'))
    $env:VIBE_LOOP_VIEWER = 'none'
    $env:VIBE_LOOP_DEMO_LOCK = [guid]::NewGuid().ToString('N')
    $env:VIBE_LOOP_VIEWER_IDLE_MS = '1500'   # demo viewers nobody opens exit within seconds
    try {
        $slow = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$kit\demo.ps1`"",'-Events',"`"$demoEvents`"",'-Speed','0.1','-Once')
        $w = [Diagnostics.Stopwatch]::StartNew()
        do { Start-Sleep -Milliseconds 300; $second = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\demo.ps1" -Events $demoEvents -Once 2>&1 | Out-String }
        until ($second -match 'already open' -or $w.Elapsed.TotalSeconds -gt 20)
        if ($second -notmatch 'already open') { throw "A second demo did not defer to the first: $second" }
        # Stop the first demo only once its viewer process is fully created: a parent killed inside process creation
        # leaves the child suspended for ever (it never runs, so it can never idle-exit). The started viewer exits by itself.
        $w.Restart()
        while (!@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($slow.Id) AND Name='node.exe'").Count -and $w.Elapsed.TotalSeconds -lt 15) { Start-Sleep -Milliseconds 200 }
        Start-Sleep -Milliseconds 800
        Stop-Process -Id $slow.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\demo.ps1" -Events $demoEvents -Speed 50 -Once 2>&1 | Out-String
        $demoLinks += [regex]::Matches($out, 'http://127\.0\.0\.1:\d+/[a-f0-9]{48}/') | ForEach-Object Value
        if ($LASTEXITCODE -ne 0 -or $out -notmatch 'Vibe Loop demo is open\. Link: http://127\.0\.0\.1:') { throw "Demo failed under powershell -File: $out" }
        $default = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '$kit\demo.ps1' -Speed 200 -Once" 2>&1 | Out-String
        $demoLinks += [regex]::Matches($default + $second, 'http://127\.0\.0\.1:\d+/[a-f0-9]{48}/') | ForEach-Object Value
        if ($LASTEXITCODE -ne 0 -or $default -notmatch 'Vibe Loop demo is open') { throw "Demo with its default recording failed: $default" }
    } finally { $env:VIBE_LOOP_VIEWER = $null; $env:VIBE_LOOP_DEMO_LOCK = $null; $env:VIBE_LOOP_VIEWER_IDLE_MS = $null }
    Write-Output 'PASS demo replays under powershell -File, opens no window in tests, and runs one copy at a time.'
    # Any viewer, however started and whatever folder it serves, exits once no page has asked for anything for the idle window.
    $node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
    $idleDir = Join-Path $fixture 'idle viewer'
    [void][IO.Directory]::CreateDirectory($idleDir)
    $env:VIBE_LOOP_VIEWER_IDLE_MS = '2000'
    try { $idle = Start-Process $node -PassThru -WindowStyle Hidden -ArgumentList ('"{0}" "{1}"' -f "$kit\viewer\server.cjs", $idleDir) }
    finally { $env:VIBE_LOOP_VIEWER_IDLE_MS = $null }
    $w = [Diagnostics.Stopwatch]::StartNew(); while (!(Test-Path "$idleDir\ready") -and $w.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 100 }
    [void](Invoke-RestMethod -Uri ((Get-Content "$idleDir\ready") + 'events'))
    if (!$idle.WaitForExit(12000)) { Stop-Process -Id $idle.Id -Force; throw 'An idle viewer did not stop by itself.' }
    # Contract A20: while no end is recorded the server adds the runner's heartbeat as one synthetic event; after the end it does not.
    $beatDir = Join-Path $fixture 'heartbeat viewer'
    [void][IO.Directory]::CreateDirectory($beatDir)
    [IO.File]::WriteAllLines("$beatDir\events.jsonl", @('{"kind":"working","role":"builder","text":"Build"}'))
    $activity = [DateTime]::UtcNow.AddSeconds(-125).ToString('o')
    [IO.File]::WriteAllText("$beatDir\heartbeat.json", (@{utc=[DateTime]::UtcNow.ToString('o');pid=1;round=1;agent='builder';lastActivityUtc=$activity} | ConvertTo-Json))
    $env:VIBE_LOOP_VIEWER_IDLE_MS = '3000'
    try { $beatServer = Start-Process $node -PassThru -WindowStyle Hidden -ArgumentList ('"{0}" "{1}"' -f "$kit\viewer\server.cjs", $beatDir) }
    finally { $env:VIBE_LOOP_VIEWER_IDLE_MS = $null }
    try {
        $w.Restart(); while (!(Test-Path "$beatDir\ready") -and $w.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 100 }
        $served = @(Invoke-RestMethod -Uri ((Get-Content "$beatDir\ready") + 'events') | ForEach-Object { $_ })
        $beat = $served[-1]
        if ($beat.kind -ne 'heartbeat' -or $beat.agent -ne 'builder' -or $beat.ageSeconds -lt 120 -or $beat.ageSeconds -gt 140) { throw "Heartbeat event missing or wrong: $($served | ConvertTo-Json -Compress)" }
        if ((Get-Content "$beatDir\events.jsonl") -match 'heartbeat') { throw 'The heartbeat was written into the event log.' }
        [IO.File]::AppendAllText("$beatDir\events.jsonl", '{"kind":"end","status":"PASS","text":"PASS."}' + [Environment]::NewLine)
        $after = @(Invoke-RestMethod -Uri ((Get-Content "$beatDir\ready") + 'events') | ForEach-Object { $_ })
        if ($after | Where-Object { $_.kind -eq 'heartbeat' }) { throw 'A heartbeat was served after the end.' }
        # A later revision in the same session: the earlier end no longer hides the new run's heartbeat or a runner exit.
        [IO.File]::AppendAllText("$beatDir\events.jsonl", '{"kind":"approved","revision":2}' + [Environment]::NewLine)
        $next = @(Invoke-RestMethod -Uri ((Get-Content "$beatDir\ready") + 'events') | ForEach-Object { $_ })
        if ($next[-1].kind -ne 'heartbeat') { throw 'An earlier revision''s end hid the current run''s heartbeat.' }
        [IO.File]::WriteAllText("$beatDir\done", '1')
        $exited = @(Invoke-RestMethod -Uri ((Get-Content "$beatDir\ready") + 'events') | ForEach-Object { $_ })
        if (!($exited | Where-Object { $_.kind -eq 'end' -and $_.text -like 'Runner exited*' })) { throw 'A runner exit in a later revision was not shown.' }
    } finally { if (!$beatServer.WaitForExit(10000)) { Stop-Process -Id $beatServer.Id -Force } }
    # notify.ps1: off does nothing; the log stub gets one clean line per call; titles and texts are one bounded line.
    $notifyLog = Join-Path $fixture 'notify.log'
    $env:VIBE_LOOP_NOTIFY = 'off'; $env:VIBE_LOOP_NOTIFY_LOG = $notifyLog
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\notify.ps1" -Title 'Vibe Loop' -Text 'off'
        if (Test-Path $notifyLog) { throw 'VIBE_LOOP_NOTIFY=off still notified.' }
        $env:VIBE_LOOP_NOTIFY = $null
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\notify.ps1" -Title "Vibe Loop`nproject" -Text ('Passed, waiting for your review. ' + ('x' * 400))
        $lines = @([IO.File]::ReadAllLines($notifyLog))
        $parts = $lines[0] -split "`t"
        if ($lines.Count -ne 1 -or $parts.Count -ne 3 -or $parts[1] -ne 'Vibe Loop project' -or $parts[2].Length -gt 200 -or !$parts[2].StartsWith('Passed, waiting')) { throw "Notify stub line wrong: $($lines -join ' | ')" }
    } finally { $env:VIBE_LOOP_NOTIFY = $null; $env:VIBE_LOOP_NOTIFY_LOG = $null }
    Write-Output 'PASS heartbeat is served only while a run is live, never logged; notify is one clean line and can be turned off.'
    # cleanup.ps1 finds every kit viewer by its command line, not only registered sessions, and stops those no page uses.
    $orphanDir = Join-Path $fixture 'capture folder'
    [void][IO.Directory]::CreateDirectory($orphanDir)
    $orphan = Start-Process $node -PassThru -WindowStyle Hidden -ArgumentList ('"{0}" "{1}"' -f "$kit\viewer\server.cjs", $orphanDir)
    $w.Restart(); while (!(Test-Path "$orphanDir\ready") -and $w.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 100 }
    $report = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\cleanup.ps1" -Folder $fixture 2>&1 | Out-String
    if (!$orphan.WaitForExit(5000)) { Stop-Process -Id $orphan.Id -Force; throw "cleanup.ps1 left an unused viewer running: $report" }
    if ($report -notmatch "Stopped viewer $($orphan.Id) \(capture folder\)") { throw "cleanup.ps1 did not report the viewer it stopped: $report" }
    Write-Output 'PASS idle viewers stop themselves, and cleanup finds and stops every unused kit viewer.'
} finally {
    $env:PATH = $oldPath
    foreach ($live in $liveDirs) {
        if (Test-Path -LiteralPath $live) { [IO.File]::WriteAllText("$live\cancel",'test complete') }
    }
    if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($fixture)) -ne $tempRoot.TrimEnd('\')) { throw 'Invalid fixture cleanup path.' }
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
    # No viewer server this suite started may outlive it: those on the fixture's folders and the demo sessions it ran.
    $mine = @($fixture)
    foreach ($d in @(Get-ChildItem -LiteralPath $tempRoot -Directory -Filter 'vibe-graph-*' -ErrorAction SilentlyContinue)) {
        $saved = Join-Path $d.FullName 'viewer.json'
        if ([IO.File]::Exists($saved)) { $prefix = ([IO.File]::ReadAllText($saved) | ConvertFrom-Json).prefix; if ($demoLinks | Where-Object { $_ -like "*$prefix" }) { $mine += $d.FullName } }
    }
    # A viewer started by this suite and left suspended can never exit by itself: fail rather than leave it behind.
    $stuck = @(Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*viewer*server.cjs*' -and $_.CreationDate -gt $suiteStart } |
        Where-Object { $proc = Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue; $proc -and !@($proc.Threads | Where-Object { $_.WaitReason -ne 'Suspended' }).Count })
    if ($stuck.Count) { $stuck | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; throw "The viewer suite left $($stuck.Count) suspended viewer process(es)." }    $deadline = (Get-Date).AddSeconds(8)
    do {
        Start-Sleep -Milliseconds 500
        $left = @(Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $cmd = $_.CommandLine; $cmd -like '*viewer*server.cjs*' -and ($mine | Where-Object { $cmd -like "*$_*" }) })
    } until (!$left.Count -or (Get-Date) -gt $deadline)
    if ($left.Count) {
        $left | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        throw ("The viewer suite left $($left.Count) viewer server(s) running: " + (($left | ForEach-Object { $_.CommandLine.Substring($_.CommandLine.IndexOf('server.cjs')) }) -join '; '))
    }
}
