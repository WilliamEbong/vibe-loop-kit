$ErrorActionPreference='Stop'
$kit=Split-Path $PSScriptRoot
$scratch=Join-Path ([IO.Path]::GetTempPath()) ('vibe-approval-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory("$scratch/.vibe-loop")
$sessionDir=$null
$sessionDir2=$null
$originDirs=@()
try {
    Copy-Item -LiteralPath "$kit/loop.ps1","$kit/plan-origin.cjs","$kit/sanitize.ps1","$kit/notes.cjs" -Destination $scratch
    $hasDefaults = Test-Path -LiteralPath "$kit/defaults/catalog.cjs"
    if ($hasDefaults) { Copy-Item -LiteralPath "$kit/defaults" -Destination $scratch -Recurse }
    [IO.File]::WriteAllText("$scratch/.vibe-loop/checks.json",'{"maxSpecialistCalls":1}')
    # Capture the exact approved input that would be handed to a host.
    [IO.File]::WriteAllText("$scratch/start.ps1",'param($Project,$Task,$Engine,$LiveDirectory,$ApprovedPlan,[switch]$PreviewOnly,[switch]$NoBrowser)
if ($PreviewOnly) { return }
[IO.File]::Copy($ApprovedPlan,"$Project/executed.txt")
exit 0')
    $p=@{task='Retry handling';criteria='1. Retrying preserves identity.';reason='Use the known trace';graph='standard';workOrder='parallel';allowSpecialist=$false;builder='Implement';tester='Exercise retries';reviewer='Check evidence'}
    # Proposal files live outside the project (loop.ps1 refuses one inside it).
    $file="$scratch-proposal.json"
    try { [IO.File]::WriteAllText("$scratch/inside.json",'{}'); & "$scratch/loop.ps1" -Action Propose -Project $scratch -ProposalFile "$scratch/inside.json" -NoBrowser; throw 'Proposal inside the project accepted' } catch { if ($_ -notmatch 'outside the project') {throw} }
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json))
    $cmd="$scratch/loop.ps1"
    $result=& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser
    if ("$result" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing session ID' }
    $id=$Matches[1]
    $sessionDir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$id"
    $p.workOrder='test-first'
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json))
    & $cmd -Action Propose -Project $scratch -Session $id -Revision 1 -ProposalFile $file -NoBrowser
    if (Test-Path "$scratch/executed.txt") {throw 'Execution before approval'}
    try { & $cmd -Action Approve -Project $scratch -Session $id -Revision 1; throw 'Stale approval accepted' } catch { if ($_ -notmatch 'Stale graph revision') {throw} }
    & $cmd -Action Approve -Project $scratch -Session $id -Revision 2 -NoBrowser
    if ((Get-Content "$scratch/executed.txt" -Raw) -notmatch '"workOrder":"test-first"') { throw 'Wrong revision launched' }
    try { & $cmd -Action Approve -Project $scratch -Session $id -Revision 2; throw 'Double approval accepted' } catch { if ($_ -notmatch 'already approved') {throw} }
    # R3: Status and a second Approve still work while a run holds events.jsonl open for writing.
    $hold=[IO.File]::Open("$sessionDir/events.jsonl",'Append','Write','Read')
    try {
        if ((& $cmd -Action Status -Project $scratch -Session $id | Out-String) -notmatch '"approved":\s+true') { throw 'Status failed during a run' }
        try { & $cmd -Action Approve -Project $scratch -Session $id -Revision 2; throw 'Double approval accepted during a run' } catch { if ($_ -notmatch 'already approved') {throw} }
    } finally { $hold.Dispose() }
    # Live Claude run I: a running session refuses a new revision; after a STOP the same session takes the next revision and its approval.
    try { & $cmd -Action Propose -Project $scratch -Session $id -Revision 2 -ProposalFile $file -NoBrowser; throw 'Proposal accepted during a run' } catch { if ($_ -notmatch 'already approved') {throw} }
    [IO.File]::AppendAllText("$sessionDir/events.jsonl",'{"kind":"end","status":"STOP","text":"STOP. Fixture."}' + [Environment]::NewLine)
    if ((& $cmd -Action Status -Project $scratch -Session $id | Out-String) -notmatch '"phase":\s+"stopped"') { throw 'STOP did not leave the session stopped' }
    try { & $cmd -Action Approve -Project $scratch -Session $id -Revision 2; throw 'Stopped revision approved again' } catch { if ($_ -notmatch 'The last run stopped') {throw} }
    $p.workOrder='build-first'
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json))
    & $cmd -Action Propose -Project $scratch -Session $id -Revision 2 -ProposalFile $file -NoBrowser | Out-Null
    Remove-Item -LiteralPath "$scratch/executed.txt"
    & $cmd -Action Approve -Project $scratch -Session $id -Revision 3 -NoBrowser
    if ((Get-Content "$scratch/executed.txt" -Raw) -notmatch '"workOrder":"build-first"') { throw 'Revision after a STOP did not launch' }
    $p.workOrder='test-first'
    # R4: Status restarts a stopped viewer on the same link (real start.ps1 and server).
    $p.workOrder='parallel'
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json))
    if ("$(& "$kit/loop.ps1" -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing viewer session' }
    $vid=$Matches[1]; $vdir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$vid"; $originDirs+=$vdir
    $url=[IO.File]::ReadAllText("$vdir/ready")
    Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$vid*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    $status=& "$kit/loop.ps1" -Action Status -Project $scratch -Session $vid | Out-String
    if ($status -notmatch ('Viewer: '+[regex]::Escape($url))) { throw "Status did not restore the viewer: $status" }
    if ((Invoke-WebRequest -UseBasicParsing -Uri ($url+'events')).StatusCode -ne 200) { throw 'Restored viewer not serving' }
    # Backlog 13: Next restarts a stopped viewer too (the orchestrator calls Next far more often than Status).
    Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$vid*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    $nextOut=& "$kit/loop.ps1" -Action Next -Project $scratch -Session $vid | Out-String
    if ($nextOut.Substring($nextOut.IndexOf('{')) -notmatch '"do":') { throw "Next output is no longer plain JSON: $nextOut" }
    try { $code=(Invoke-WebRequest -UseBasicParsing -Uri ($url+'events')).StatusCode } catch { $code=0 }
    if ($code -ne 200) { throw 'Next did not restart the stopped viewer on its link' }
    [IO.File]::WriteAllText("$vdir/cancel",'test complete')
    # Plan origin (contract A1): scratch, default as drafted, customised, unknown ID refused.
    if ((Get-Content -Encoding UTF8 "$sessionDir/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq proposal | Select-Object -First 1).origin -ne 'scratch') { throw 'Missing scratch origin' }
    function OriginEvents($sid) { @(Get-Content -Encoding UTF8 (Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$sid/events.jsonl") | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq proposal) }
    # The default catalog is optional (not every copy of the kit ships it); scratch origin is checked above.
    if ($hasDefaults) {
    $node=(Get-Command node.exe).Source
    $enc=[Console]::OutputEncoding; [Console]::OutputEncoding=[Text.Encoding]::UTF8
    $draft=(& $node "$kit/defaults/catalog.cjs" draft feed-change-triage 'Retry handling' | Out-String) | ConvertFrom-Json; [Console]::OutputEncoding=$enc
    $draft | Add-Member defaultId 'feed-change-triage' -Force
    [IO.File]::WriteAllText($file,($draft|ConvertTo-Json -Depth 5))
    if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing default session' }
    $sid=$Matches[1]; $originDirs+=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$sid"
    $draft.workOrder='test-first'
    [IO.File]::WriteAllText($file,($draft|ConvertTo-Json -Depth 5))
    & $cmd -Action Propose -Project $scratch -Session $sid -Revision 1 -ProposalFile $file -NoBrowser | Out-Null
    $seen=OriginEvents $sid
    if ($seen[0].origin -ne 'default' -or $seen[0].defaultId -ne 'feed-change-triage' -or @($seen[0].responsibilities).Count -lt 1 -or @($seen[0].proposedTools | Where-Object name -eq 'python-testing').Count -ne 1 -or $null -eq $seen[0].followUps) { throw 'Default origin not recorded' }
    if ($seen[1].origin -ne 'customised' -or @($seen[1].changes) -notcontains ("Work order: parallel $([char]0x2192) test-first")) { throw "Customised origin not recorded: $($seen[1].changes)" }
    $draft.defaultId='no-such-default'
    [IO.File]::WriteAllText($file,($draft|ConvertTo-Json -Depth 5))
    try { & $cmd -Action Propose -Project $scratch -Session $sid -Revision 2 -ProposalFile $file -NoBrowser; throw 'Unknown default accepted' } catch { if ($_ -notmatch 'Invalid plan origin') {throw} }
    if ((OriginEvents $sid).Count -ne 2) { throw 'Refused origin wrote an event' }
    }
    # Contract A10: optional ambition, validated, bound into plan-<n>.txt, copied to the event only when given.
    $p.workOrder='parallel'; $p.Remove('ambition')
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json))
    if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing ambition session' }
    $aid=$Matches[1]; $adir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$aid"; $originDirs+=$adir
    $plan1=[IO.File]::ReadAllLines("$adir/plan-1.txt")
    if (@($plan1 | Where-Object { $_ -like 'AMBITION:*' })[0] -ne 'AMBITION: {}' -or (OriginEvents $aid)[0].PSObject.Properties['ambition']) { throw 'Absent ambition not written as {} in the plan and omitted from the event' }
    $p.ambition=[ordered]@{lenses=@('depth');why=' Depth: the check is the target. ';target='Zero lost retries';check='suite';ladder=@('Fix retries','Add backoff')}
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
    & $cmd -Action Propose -Project $scratch -Session $aid -Revision 1 -ProposalFile $file -NoBrowser | Out-Null
    $shownA=(OriginEvents $aid)[1].ambition
    if (@([IO.File]::ReadAllLines("$adir/plan-2.txt") | Where-Object { $_ -like 'AMBITION:*' })[0] -cne 'AMBITION: {"lenses":["depth"],"why":"Depth: the check is the target.","target":"Zero lost retries","check":"suite","ladder":["Fix retries","Add backoff"]}' -or
        @($shownA.lenses).Count -ne 1 -or $shownA.why -cne 'Depth: the check is the target.') { throw 'Ambition not normalised and bound' }
    # Changing only ambition is a new revision: approving revision 1 is stale.
    try { & $cmd -Action Approve -Project $scratch -Session $aid -Revision 1; throw 'Stale ambition approval accepted' } catch { if ($_ -notmatch 'Stale graph revision') {throw} }
    foreach ($bad in @(@{tone='bold'},@{lenses=@('height')},@{lenses=@('depth','depth')},@{lenses='depth'},@{ladder=@()},@{ladder=@('a','b','c','d')},@{target=('x'*301)},@{why="ok`nROUTE: {}"},@{check=5})) {
        $p.ambition=$bad
        [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
        try { & $cmd -Action Propose -Project $scratch -Session $aid -Revision 2 -ProposalFile $file -NoBrowser; throw "INVALID SHAPE ACCEPTED: $($bad.Keys)" } catch { if ($_ -match "INVALID SHAPE" -or $_ -notmatch "ambition") {throw} }
    }
    if ((OriginEvents $aid).Count -ne 2) { throw 'A refused ambition wrote an event' }
    $p.Remove('ambition')
    # Contract A17: every plan is a team; absent keys come from the size row, bound into TEAM and shown on the event.
    function TeamOf($proposal) {
        [IO.File]::WriteAllText($file,($proposal|ConvertTo-Json -Depth 5))
        if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing team session' }
        $tdir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$($Matches[1])"; $script:originDirs+=$tdir
        $line=@([IO.File]::ReadAllLines("$tdir/plan-1.txt") | Where-Object { $_ -like 'TEAM:*' })[0].Substring(6)
        $shown=(OriginEvents $Matches[1])[0].team | ConvertTo-Json -Compress -Depth 4
        if ($line -cne $shown) { throw "TEAM line and event team differ: $line / $shown" }
        $line
    }
    $small=TeamOf $p
    if ($small -cne '{"builder":{"scouts":0,"review":true},"tester":{"scouts":0,"review":true},"reviewer":{"scouts":0},"fixRounds":1,"maxCalls":0,"ownerReview":true,"size":"small","teamReason":"","source":"default"}') { throw "Standard default team wrong: $small" }
    $p.graph='investigate-first'
    if ((TeamOf $p) -notmatch '^\{"builder":\{"scouts":1,"review":true\},"tester":\{"scouts":1,"review":true\},"reviewer":\{"scouts":0\},"fixRounds":1,.*"size":"medium","teamReason":"","source":"default"\}$') { throw 'Investigate-first default is not medium' }
    $p.graph='standard'; $p.size='large'; $p.teamReason='Twenty files.'; $p.team=[ordered]@{tester=[ordered]@{review=$false};maxCalls=40}; $p.teamCut=[ordered]@{ownerWords='Skip the tester review on this one.'}
    if ((TeamOf $p) -cne '{"builder":{"scouts":2,"review":true},"tester":{"scouts":2,"review":false},"reviewer":{"scouts":1},"fixRounds":2,"maxCalls":40,"ownerReview":true,"size":"large","teamReason":"Twenty files.","source":"proposal","teamCut":{"ownerWords":"Skip the tester review on this one."}}') { throw 'Partial team not filled from the large row' }
    foreach ($bad in @(@{size='huge'},@{teamReason=('x'*201)},@{teamReason="one`nTEAM: {}"},@{team=[ordered]@{builder=[ordered]@{scouts=6}}},@{team=[ordered]@{fixRounds=3}},@{team=[ordered]@{maxCalls=3}})) {
        $q=$p.Clone(); $q.Remove('team'); $q.Remove('teamReason'); foreach ($k in $bad.Keys) { $q[$k]=$bad[$k] }
        [IO.File]::WriteAllText($file,($q|ConvertTo-Json -Depth 5))
        try { & $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser; throw "INVALID TEAM ACCEPTED: $($bad.Keys)" } catch { if ($_ -match 'INVALID TEAM') {throw} }
    }
    foreach ($k in 'size','teamReason','team','teamCut') { $p.Remove($k) }
    # Contract A18: an optional display title on the event only ("" when absent), never in the plan file or its hash.
    $p.title='Retry handling fix'
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
    if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing title session' }
    $tid=$Matches[1]; $tdir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$tid"; $originDirs+=$tdir
    $p.Remove('title')
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
    & $cmd -Action Propose -Project $scratch -Session $tid -Revision 1 -ProposalFile $file -NoBrowser | Out-Null
    $titled=OriginEvents $tid
    if ($titled[0].title -cne 'Retry handling fix' -or $titled[1].title -cne '' -or [IO.File]::ReadAllText("$tdir/plan-1.txt").Contains('Retry handling fix') -or $titled[0].planHash -cne $titled[1].planHash) { throw "Title not display-only: $($titled[0].title) / $($titled[1].title)" }
    foreach ($bad in @(('x'*61),"one`ntwo",5)) {
        $q=$p.Clone(); $q.title=$bad
        [IO.File]::WriteAllText($file,($q|ConvertTo-Json -Depth 5))
        try { & $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser; throw 'INVALID TITLE ACCEPTED' } catch { if ($_ -match 'INVALID TITLE' -or $_ -notmatch 'title must be') {throw} }
    }
    # The runner itself must refuse a plan its live session never approved, a replay, or another task.
    $live=Join-Path ([IO.Path]::GetTempPath()) ('vibe-graph-'+[guid]::NewGuid().ToString('N'))
    $sessionDir2=$live
    [void][IO.Directory]::CreateDirectory($live)
    $plan="$live/plan-1.txt"
    [IO.File]::WriteAllText($plan,'1. x'+[Environment]::NewLine+'ROUTE: {"graph":"standard","reason":"r","builder":"b","tester":"t","reviewer":"v"}')
    $eventsFile="$live/events.jsonl"
    $bound=[ordered]@{kind='proposal';revision=1;task='Retry handling';planHash=(Get-FileHash -LiteralPath $plan).Hash;checksHash=(Get-FileHash -LiteralPath "$scratch/.vibe-loop/checks.json").Hash}
    $proposal=$bound | ConvertTo-Json -Compress
    function RunApproved($lines,$task,$expected,$code) {
        [IO.File]::WriteAllLines($eventsFile,[string[]]$lines)
        $out=& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit/codex/run.ps1" -Project $scratch -Task $task -ApprovedPlan $plan -LiveEvents $eventsFile | Out-String
        if ($LASTEXITCODE -ne $code -or $out -notmatch $expected) { throw "Expected $expected ($code), got $LASTEXITCODE $out" }
        if ($code -eq 1 -and [IO.File]::ReadAllLines($eventsFile).Count -ne @($lines).Count) { throw 'A refused run wrote events.' }
    }
    RunApproved @($proposal) 'Retry handling' 'not been approved' 1
    RunApproved @($proposal,'{"kind":"approved","revision":1}','{"kind":"start"}') 'Retry handling' 'already used' 1
    # A repeated approval of a revision that already ran does not make it runnable again.
    RunApproved @($proposal,'{"kind":"approved","revision":1}','{"kind":"start"}','{"kind":"approved","revision":1}') 'Retry handling' 'already used' 1
    RunApproved @($proposal,'{"kind":"approved","revision":1}') 'Other task' 'approved task' 1
    # Codex final 2: an approval record without its task, plan hash or checks hash cannot attest to what runs.
    foreach ($field in 'task','planHash','checksHash') {
        $partial=[ordered]@{}; foreach ($key in $bound.Keys) { if ($key -ne $field) { $partial[$key]=$bound[$key] } }
        RunApproved @(($partial | ConvertTo-Json -Compress),'{"kind":"approved","revision":1}') 'Retry handling' "lacks $field" 1
    }
    $out=& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit/codex/run.ps1" -Project $scratch -Task x -ApprovedPlan $plan | Out-String
    if ($LASTEXITCODE -ne 1 -or $out -notmatch 'live session') { throw "Run without session accepted: $out" }
    # A valid approval passes the gate and reaches project setup (this scratch project has no paths).
    RunApproved @($proposal,'{"kind":"approved","revision":1}') 'Retry handling' 'SETUP NEEDED' 2
    # R13 / A13: mode is bound; autonomous runs start as the orchestrator, review-first ones only as the owner.
    $p.Remove('ambition'); $p.mode='review-first'
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
    if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing mode session' }
    $mid=$Matches[1]; $mdir=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$mid"; $originDirs+=$mdir
    if (@([IO.File]::ReadAllLines("$mdir/plan-1.txt") | Where-Object { $_ -like 'MODE:*' })[0] -ne 'MODE: review-first' -or (OriginEvents $mid)[0].mode -ne 'review-first') { throw 'Mode not bound' }
    try { & $cmd -Action Approve -Project $scratch -Session $mid -Revision 1 -By orchestrator; throw 'Orchestrator approved a review-first revision' } catch { if ($_ -notmatch 'only the owner') {throw} }
    [IO.File]::Delete("$scratch/executed.txt")
    & $cmd -Action Approve -Project $scratch -Session $mid -Revision 1 -NoBrowser | Out-Null
    $approvedEvent = @(Get-Content -Encoding UTF8 "$mdir/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq approved)[0]
    if ($approvedEvent.by -ne 'owner' -or $approvedEvent.text -ne 'Approved by the owner') { throw 'Owner approval not attributed' }
    $p.Remove('mode')
    [IO.File]::WriteAllText($file,($p|ConvertTo-Json -Depth 5))
    if ("$(& $cmd -Action Propose -Project $scratch -ProposalFile $file -NoBrowser)" -notmatch 'Session ([a-f0-9]{32})') { throw 'Missing autonomous session' }
    $aid2=$Matches[1]; $originDirs+=Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$aid2"
    [IO.File]::Delete("$scratch/executed.txt")
    & $cmd -Action Approve -Project $scratch -Session $aid2 -Revision 1 -NoBrowser | Out-Null
    $approvedEvent = @(Get-Content -Encoding UTF8 (Join-Path ([IO.Path]::GetTempPath()) "vibe-graph-$aid2/events.jsonl") | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq approved)[0]
    if ($approvedEvent.by -ne 'orchestrator' -or $approvedEvent.text -ne "Started by the orchestrator under the owner's standing instruction") { throw 'Autonomous start not attributed to the orchestrator' }
    # R14 / A14: plan.md at Approve, the session log, rotation, refusal of unsafe text, the handoff and Status paths.
    $sf="$scratch/.vibe-loop/sessions/$aid2"
    if (![IO.File]::Exists("$sf/plan.md") -or [IO.File]::ReadAllText("$sf/plan.md") -notmatch '(?s)Goal: Retry handling.*Stop conditions.*irreversible') { throw 'plan.md not written at Approve' }
    & $cmd -Action Log -Project $scratch -Session $aid2 -Kind decision -Text 'Kept the retry count at three; undo by changing it back.' | Out-Null
    # D11: a credential is refused; a path is a normal part of a decision (checked in tests/session.tests.ps1).
    try { & $cmd -Action Log -Project $scratch -Session $aid2 -Kind done -Text 'Use password=hunter2 here'; throw 'Unsafe log text accepted' } catch { if ($_ -notmatch 'Reword it') {throw} }
    try { & $cmd -Action Log -Project $scratch -Session $aid2 -Kind gossip -Text 'x'; throw 'Unknown log kind accepted' } catch { if ($_ -notmatch 'Log kind must be one of') {throw} }
    $logLines=[IO.File]::ReadAllLines("$sf/log.md")
    if ($logLines.Count -ne 2 -or $logLines[0] -notmatch '^- \d{4}-\d\d-\d\d \d\d:\d\d \[plan\] Revision 1 approved' -or $logLines[1] -notmatch '\[decision\] Kept the retry count') { throw "Log lines wrong: $($logLines -join ' / ')" }
    [IO.File]::WriteAllLines("$sf/log.md",[string[]](1..400 | ForEach-Object { "- 2026-11-27 00:00 [done] line $_" }))
    & $cmd -Action Log -Project $scratch -Session $aid2 -Kind resume -Text 'Picked up after a restart.' | Out-Null
    if (![IO.File]::Exists("$sf/log-1.md") -or @([IO.File]::ReadAllLines("$sf/log.md")).Count -ne 1) { throw 'Log did not rotate at 400 lines' }
    [IO.File]::WriteAllText("$scratch-handoff.txt","Next: finish the retry test.`r`nToken note: password=hunter2")
    & $cmd -Action Handoff -Project $scratch -Session $aid2 -TextFile "$scratch-handoff.txt" | Out-Null
    $handoff=[IO.File]::ReadAllText("$sf/HANDOFF.md")
    if ($handoff -notmatch 'Next: finish the retry test' -or $handoff -match 'hunter2') { throw 'Handoff not written safely' }
    [IO.File]::WriteAllText("$scratch-handoff.txt",(((('word ' * 150) + [Environment]::NewLine)) * 80))
    try { & $cmd -Action Handoff -Project $scratch -Session $aid2 -TextFile "$scratch-handoff.txt"; throw 'Oversized handoff accepted' } catch { if ($_ -notmatch '8 KB') {throw} }
    [IO.File]::Delete("$scratch-handoff.txt")
    $statusOut = (& $cmd -Action Status -Project $scratch -Session $aid2) -join "`n"
    if ($statusOut -notmatch 'Plan: .*plan\.md' -or $statusOut -notmatch 'Log: .*log\.md' -or $statusOut -notmatch 'Handoff: .*HANDOFF\.md' -or $statusOut -notmatch '\[resume\] Picked up after a restart') { throw "Status lacks paths or tail: $statusOut" }
    'PASS: idle preview, same-session revision, stale and duplicate approval rejection, exact approved work order, runner refuses unapproved, replayed and retasked plans, run mode and attribution, session log, rotation, handoff and Status paths.'
} finally {
    if ([IO.File]::Exists("$scratch-proposal.json")) { [IO.File]::Delete("$scratch-proposal.json") }
    foreach ($path in @($scratch,$sessionDir,$sessionDir2)+$originDirs) {
        if ($path -and [IO.Path]::GetDirectoryName($path) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($path) -match '^vibe-(approval-test|graph)-[a-f0-9]{32}$') {
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}
