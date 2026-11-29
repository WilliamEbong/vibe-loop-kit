# Lead agents, scouts, per-agent review, bans, learned enforcement, proof (contract A15). Fixture workers; no model calls.
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $temp ('vibe-team-test-' + [guid]::NewGuid().ToString('N'))
$evidenceDir = Join-Path $kit 'tests\out'; [void][IO.Directory]::CreateDirectory($evidenceDir)
$oldPath = $env:PATH; $oldHome = $env:VIBE_LOOP_HOME
$sessionDirs = @()
try {
    [void][IO.Directory]::CreateDirectory($fixture)
    $env:VIBE_LOOP_HOME = "$fixture\home"
    Add-Type -OutputAssembly "$fixture\codex.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
class Worker {
    static void Main(string[] args) {
        string prompt = Console.In.ReadToEnd();
        string path = args[Array.IndexOf(args, "-o") + 1];
        string name = Path.GetFileNameWithoutExtension(path);
        string mode = Environment.GetEnvironmentVariable("VIBE_TEAM_MODE") ?? "";
        bool fixing = prompt.Contains("Revise only these failures") || prompt.Contains("An independent review of your proposed output found");
        string reply = "{\"edits\":[]}";
        if (name.EndsWith("-plan")) {
            reply = "{\"plan\":\"Change the marker in src/settings.py.\",\"scouts\":[" +
                "{\"objective\":\"Find the marker\",\"output\":\"file:line\",\"tools\":\"supplied files\",\"doNotCover\":\"tests\"}," +
                "{\"objective\":\"Find callers\",\"output\":\"list\",\"tools\":\"supplied files\",\"doNotCover\":\"tests\"}," +
                "{\"objective\":\"Find docs\",\"output\":\"list\",\"tools\":\"supplied files\",\"doNotCover\":\"tests\"}," +
                "{\"objective\":\"Find configs\",\"output\":\"list\",\"tools\":\"supplied files\",\"doNotCover\":\"tests\"}]}";
            // Live Claude run: a lead may send fewer briefs than approved, saying why.
            if (mode == "few-scouts") reply = "{\"plan\":\"Change the marker.\",\"scouts\":[],\"reason\":\"All files are supplied.\"}";
        } else if (name.Contains("-scout-")) {
            reply = "src/settings.py:1 holds the marker.";
        } else if (prompt.StartsWith("Per-agent review")) {
            bool revised = prompt.Contains("# revised fixture");
            if (mode == "agent-stuck" || (mode == "agent-revise" && !revised)) reply = "FINDING: src/settings.py:1 - The marker is not revised.\nVERDICT: REVISE";
            // Live Claude run D: a review before the checks can only claim about check results; that is reported, not routed.
            // Live Claude run F: a round-2 fix review must see the round's request and the current files, else it judges the fix as the whole job.
            else if (mode == "round2-review" && name.StartsWith("2-") && !(prompt.Contains("Earlier rounds' work is already in these files") && prompt.Contains("What this round asked:") && prompt.Contains("still the fixture value") && prompt.Contains("\"src/settings.py\":\"# fixture")))
                reply = "FINDING: src/settings.py:1 - The proposal contains no edit implementing the required marker.\nVERDICT: REVISE";
            // Live Claude run G: one fix in each round; round 2 may use its own fix after round 1 used one.
            // Live Claude run H: in round 1 the tester's review must see the tests already in its paths and the rule not to remove them.
            else if (mode == "existing-test" && name.Contains("-tester-review-") && !(prompt.Contains("Current files in its paths, before this output:") && prompt.Contains("\"test/cart.test.js\":") &&
                prompt.Contains("sums the prices and quantities of two items") && prompt.Contains("Never ask it to remove or weaken an existing test")))
                reply = "FINDING: test/cart.test.js:1 - This existing test is outside the stated contract; remove it.\nVERDICT: REVISE";
            // Live Claude run K: an edge case no criterion asks about is a NOTE, not a FINDING.
            else if (mode == "agent-note") reply = prompt.Contains("Raise FINDING only for something that breaks a numbered criterion") ? "NOTE: applyDiscount(-0.001) now returns +0 instead of -0.\nVERDICT: PASS" : "FINDING: src/settings.py:1 - Prompt lacks the FINDING-only rule.\nVERDICT: REVISE";
            else if (mode == "round2-fix" && name.Contains("-builder-review-")) {
                string seen = Path.Combine(Environment.GetEnvironmentVariable("VIBE_TEAM_LOG"), "seen-" + name.Substring(0, name.IndexOf('-')) + ".txt");
                if (File.Exists(seen)) reply = "VERDICT: PASS";
                else { File.WriteAllText(seen, ""); reply = "FINDING: src/settings.py:1 - First look in this round finds a problem.\nVERDICT: REVISE"; }
            }
            else if (mode.StartsWith("agent-claim") && !prompt.Contains("The checks run after this review; do not raise claims about test or check results.")) reply = "FINDING: src/settings.py:1 - Prompt lacks the checks-come-later rule.\nVERDICT: REVISE";
            else if (mode == "agent-claim") reply ="CLAIM: The suite passes; no suite results were supplied.\nVERDICT: PASS";
            else if (mode == "agent-claim-revise") reply = "CLAIM: The suite passes; no suite results were supplied.\nVERDICT: REVISE";
            else reply = "VERDICT: PASS";
        } else if (prompt.StartsWith("Independent review")) {
            reply = "VERDICT: PASS";
            if (mode == "agent-note" && prompt.Contains("now returns +0 instead of -0") && prompt.Contains("\"proposedChecks\"")) File.WriteAllText(Path.Combine(Environment.GetEnvironmentVariable("VIBE_TEAM_LOG"), "note-reached-final.txt"), "");
        } else if (prompt.StartsWith("Implement the plan")) {
            string text = (fixing || mode == "revised") ? "# revised fixture" : (mode == "ban-hit" ? "# hack for now" : "# fixture");
            reply = "{\"edits\":[{\"path\":\"src/settings.py\",\"text\":\"" + text + "\"}]}";
            // Contract A22: obstacle facts are filed for the owner; a working agent's lesson-like lines never are.
            // Only trailing OBSTACLE lines count (contract A22): the one before PROPOSAL is ignored.
            if (mode == "obstacle") reply += "\nOBSTACLE: The tar tool is missing.\nPROPOSAL: Always validate the cart before totals.\nLESSON: Prefer small functions in this project.\nOBSTACLE: The python command is not available on this machine.\nOBSTACLE: The python command is not available on this machine.\nOBSTACLE: Could not read the spreadsheet file type.\nOBSTACLE: The make tool is missing.\nOBSTACLE: The zip tool is missing.";
        } else if (prompt.StartsWith("Design tests")) {
            if (prompt.Contains("Also write one new regression test"))
                reply = "{\"edits\":[{\"path\":\"test/learned.check.js\",\"text\":\"if(!require('fs').readFileSync('src/settings.py','utf8').includes('revised'))process.exit(1)\"}]}";
        } else if (prompt.StartsWith("Review the task")) {
            File.WriteAllText(Path.Combine(Environment.GetEnvironmentVariable("VIBE_TEAM_LOG"), Guid.NewGuid().ToString("N") + ".txt"),
                "reviewer proof=" + prompt.Contains("Proof bundle (judge this proof against the numbered criteria") + "\n");
            bool first = name == "1-reviewer";
            if ((mode == "learn-test" || mode == "learn-ban" || mode.StartsWith("round2-")) && first)
                reply = "src/settings.py:1 - The marker is still the fixture value." + (mode == "learn-ban" ? "\nBAN: ^# fixture$ :: Do not ship the fixture marker" : "") + "\nEVIDENCE: suite exit 0\nVERDICT: FAIL";
            else reply = "EVIDENCE: suite exit 0\nVERDICT: PASS";
        }
        // Live Claude run: real Opus wraps JSON answers in a code fence with prose around it.
        if (mode == "fenced" && reply.StartsWith("{")) reply = "Here is the answer.\n```json\n" + reply + "\n```";
        File.WriteAllText(path, reply);
    }
}
'@
    $env:PATH = "$fixture;$oldPath"
    $env:VIBE_TEAM_LOG = "$fixture\log"
    [void][IO.Directory]::CreateDirectory($env:VIBE_TEAM_LOG)
    function NewProject($name,$files) {
        $p = Join-Path $fixture $name
        & "$PSScriptRoot\make-trial.ps1" -Path $p | Out-Null
        for ($i = 1; $i -le $files; $i++) { [IO.File]::WriteAllText("$p\src\part$i.js","// part $i`n" + ('module.exports.v' + $i + ' = ' + $i + ";`n") * 40) }
        $cfgFile = "$p\.vibe-loop\checks.json"
        $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
        $check = "const fs=require('fs');if(process.env.VIBE_FLAKY==='1'&&fs.existsSync('test/learned.check.js')&&!fs.existsSync('flaky.flag')){fs.writeFileSync('flaky.flag','');console.error('test/learned.check.js failed on this attempt');process.exit(1)}for(const f of fs.readdirSync('test'))if(f.endsWith('.check.js'))require('./test/'+f)"
        $cfg.checks[0].args = @('-e',$check)
        [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 6))
        return $p
    }
    function TeamRun($project,$mode,$team,$code,$shownTeam=$team,$planMode='autonomous',$by='orchestrator') {
        $env:VIBE_TEAM_MODE = $mode
        $id = [guid]::NewGuid().ToString('N')
        $live = Join-Path $temp "vibe-graph-$id"
        $script:sessionDirs += $live
        [void][IO.Directory]::CreateDirectory($live)
        [IO.File]::WriteAllText("$live\session.json",(@{project=$project;engine='codex'} | ConvertTo-Json))
        $route = [ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason='r';builder='Change the marker';tester='Keep tests';reviewer='Check the marker'}
        $teamLine = if ($team) { "`nTEAM: " + ($team | ConvertTo-Json -Compress -Depth 4) } else { '' }
        $planFile = "$live\plan-1.txt"
        [IO.File]::WriteAllText($planFile,"1. The marker is revised. Prove with suite.`nROUTE: " + ($route | ConvertTo-Json -Compress) + "`nAMBITION: {}`nMODE: $planMode$teamLine")
        $shown = [ordered]@{kind='proposal';revision=1;task='fixture';text='1. The marker is revised. Prove with suite.';planHash=(Get-FileHash -LiteralPath $planFile).Hash;checksHash=(Get-FileHash -LiteralPath "$project\.vibe-loop\checks.json").Hash;mode=$planMode}
        foreach ($key in $route.Keys) { $shown[$key] = $route[$key] }
        if ($shownTeam) { $shown.team = ($shownTeam | ConvertTo-Json -Depth 4) | ConvertFrom-Json }
        [IO.File]::WriteAllLines("$live\events.jsonl",@(($shown | ConvertTo-Json -Compress -Depth 6),('{"kind":"approved","revision":1,"by":"' + $by + '"}')))
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\codex\run.ps1" -Project $project -Task fixture -ApprovedPlan $planFile -LiveEvents "$live\events.jsonl" | Out-String
        if ($LASTEXITCODE -ne $code) { throw "Team $mode run exited $LASTEXITCODE, expected ${code}: $out" }
        return @{out=$out;id=$id;events=@([IO.File]::ReadAllLines("$live\events.jsonl") | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json });record=(Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json)}
    }
    function Team($bs,$br,$ts,$tr,$rs,$fix,$max=0,$owner=$true) {
        [ordered]@{builder=[ordered]@{scouts=$bs;review=$br};tester=[ordered]@{scouts=$ts;review=$tr};reviewer=[ordered]@{scouts=$rs};fixRounds=$fix;maxCalls=$max;ownerReview=$owner}
    }
    $confirmedOf = { param($p) (([IO.File]::ReadAllText("$p\.vibe-loop\checks.json") | ConvertFrom-Json).checks | ConvertTo-Json -Depth 5) }

    # 1. Scale: calls and prompt characters for small, medium and large fixture tasks, before (no team) and after (scaled team).
    $rows = @('| Task | Files | Plan | Model calls | Prompt characters |','|---|---|---|---|---|')
    foreach ($size in @(@{name='small';files=1;team=(Team 0 $false 0 $false 0 0)},@{name='medium';files=5;team=(Team 1 $true 0 $false 0 1)},@{name='large';files=20;team=(Team 3 $true 2 $true 1 2)})) {
        $before = TeamRun (NewProject "$($size.name)-before" $size.files) 'pass' $null 0
        $after = TeamRun (NewProject "$($size.name)-after" $size.files) 'pass' $size.team 0
        $rows += "| $($size.name) | $($size.files) | before: no team | $($before.record.callCount) | $($before.record.promptChars) |"
        $rows += "| $($size.name) | $($size.files) | after: $(($size.team | ConvertTo-Json -Compress -Depth 4) -replace '\|','/') | $($after.record.callCount) | $($after.record.promptChars) |"
        if ($size.name -eq 'large') {
            # Leads asked for four scouts each; the runner ran only the approved number, as real subagent calls.
            $scouts = @($after.events | Where-Object { $_.kind -eq 'working' -and $_.process -eq 'subagent' })
            if (@($scouts | Where-Object lead -eq 'builder').Count -ne 3 -or @($scouts | Where-Object lead -eq 'tester').Count -ne 2 -or @($scouts | Where-Object lead -eq 'reviewer').Count -ne 1) { throw "Scout counts exceed or miss the approved numbers: $(($scouts | ForEach-Object { $_.role }) -join ',')" }
            if (@($after.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder-review' -and $_.status -eq 'pass' -and $_.lead -eq 'builder' }).Count -ne 1) { throw 'Per-agent builder review not shown' }
            if (@($after.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'codex-review' -and $_.final }).Count -ne 1) { throw 'Final review not labelled final' }
            if ($after.events[-1].calls -ne $after.record.callCount) { throw 'end.calls does not match run.json' }
            [IO.File]::WriteAllLines("$evidenceDir\team-large.jsonl",[string[]]@($after.events | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 8 }))
        }
    }
    [IO.File]::WriteAllText("$evidenceDir\measurements.md","# Calls and prompt characters by task size (fixture workers, no model)`n`n" + ($rows -join "`n") + "`n")

    # Live Claude run A and C: fenced JSON from leads and the builder is parsed; the plan step's process log is not overwritten.
    $p = NewProject 'fenced' 1
    $r = TeamRun $p 'fenced' (Team 2 $true 0 $false 0 1) 0
    if (@($r.events | Where-Object { $_.kind -eq 'working' -and $_.process -eq 'subagent' -and $_.lead -eq 'builder' }).Count -ne 2 -or (Get-Content "$p\src\settings.py" -Raw) -notmatch '# fixture') { throw 'Fenced JSON answers not parsed' }
    foreach ($log in '1-builder-plan.process.json','1-builder.process.json','1-builder-scout-1.process.json') { if (!(Test-Path "$($r.record.evidence)\$log")) { throw "Process log missing: $log" } }
    # Before the fix the plan step wrote 1-builder.process.json, which the builder's own call then overwrote.
    # Live Claude run B: fewer briefs than approved are logged with the lead's reason and recorded as asked/ran.
    $p = NewProject 'few-scouts' 1
    $r = TeamRun $p 'few-scouts' (Team 1 $false 0 $false 0 0) 0
    $sc = @($r.record.scouts | Where-Object lead -eq 'builder')[0]
    $sessionLog = [IO.File]::ReadAllText("$p\.vibe-loop\sessions\$($r.id)\log.md")
    if ($sc.approved -ne 1 -or $sc.asked -ne 0 -or $sc.ran -ne 0 -or $sc.reason -ne 'All files are supplied.' -or $sessionLog -notmatch 'The builder sent 0 of 1 approved scouts: All files are supplied\.') { throw "Scout shortfall not recorded: $($sc | ConvertTo-Json -Compress)" }

    # 2. Per-agent review finds a problem, the lead fixes it, the review passes.
    $p = NewProject 'agent-revise' 1
    $r = TeamRun $p 'agent-revise' (Team 0 $true 0 $false 0 1) 0
    $reviews = @($r.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder-review' } | ForEach-Object { $_.status })
    if (($reviews -join ',') -ne 'findings,pass' -or !@($r.events | Where-Object { $_.kind -eq 'handoff' -and $_.from -eq 'builder-review' -and $_.to -eq 'builder' }).Count) { throw "Per-agent fix loop not shown: $($reviews -join ',')" }
    if ((Get-Content "$p\src\settings.py" -Raw) -notmatch 'revised') { throw 'Per-agent fix not applied' }
    if (!@($r.events | Where-Object { $_.kind -eq 'gap' -and $_.caughtBy -eq 'builder-review' }).Count) { throw 'Per-agent catch not recorded as a gap' }

    # Live Claude run D: CLAIM lines from a per-agent review are reported on the record and the event, never sent back to the lead.
    foreach ($case in @(@{mode='agent-claim';status='pass'},@{mode='agent-claim-revise';status='claims'})) {
        $r = TeamRun (NewProject $case.mode 1) $case.mode (Team 0 $true 0 $false 0 0) 0
        $done = @($r.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder-review' })
        $rec = @($r.record.agentReviews | Where-Object lead -eq 'builder')
        if ($done.Count -ne 1 -or $done[0].status -ne $case.status -or @($done[0].claims).Count -ne 1 -or $rec.Count -ne 1 -or @($rec[0].claims)[0] -notmatch 'The suite passes' -or
            @($r.events | Where-Object { $_.kind -eq 'handoff' -and $_.from -eq 'builder-review' }).Count -or @($r.events | Where-Object { $_.kind -eq 'gap' -and $_.caughtBy -eq 'builder-review' }).Count) { throw "Per-agent claim routed or not reported ($($case.mode)): $($done | ConvertTo-Json -Compress)" }
    }

    # Live Claude run F: in round 2 the builder's own review sees what the round asked and the current files (fixRounds 0: a miss would STOP).
    $r = TeamRun (NewProject 'round2-review' 1) 'round2-review' (Team 0 $true 0 $false 0 0) 0
    if (@($r.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder-review' -and $_.status -eq 'pass' }).Count -ne 2) { throw 'Round-2 builder review did not pass on the current files' }
    # Live Claude run K: a NOTE with VERDICT PASS passes, is recorded, is not routed, and reaches the final review with the proposed checks.
    $r = TeamRun (NewProject 'agent-note' 1) 'agent-note' (Team 0 $true 0 $false 0 0) 0
    $done = @($r.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder-review' })
    $rec = @($r.record.agentReviews | Where-Object lead -eq 'builder')
    if ($done.Count -ne 1 -or $done[0].status -ne 'pass' -or @($done[0].notes)[0] -notmatch 'now returns \+0' -or @($rec[0].notes)[0] -notmatch 'now returns \+0' -or
        !(Test-Path "$env:VIBE_TEAM_LOG\note-reached-final.txt")) { throw "Per-agent NOTE not recorded or not passed to the final review: $($done | ConvertTo-Json -Compress)" }
    # Live Claude run H: round 1 with a test already in the project; the tester's review sees it (fixRounds 0: a miss would STOP).
    $r = TeamRun (NewProject 'existing-test' 1) 'existing-test' (Team 0 $false 0 $true 0 0) 0
    if (@($r.events | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'tester-review' -and $_.status -eq 'pass' }).Count -ne 1) { throw 'Round-1 tester review did not see the existing tests' }
    # Live Claude run G: fix rounds count per lead per round, so round 2 can answer its own review after round 1 used its fix.
    Get-ChildItem -LiteralPath $env:VIBE_TEAM_LOG -Filter 'seen-*' | Remove-Item
    $r = TeamRun (NewProject 'round2-fix' 1) 'round2-fix' (Team 0 $true 0 $false 0 1) 0
    if (($r.record.agentReviews | Where-Object lead -eq 'builder' | ForEach-Object { "$($_.round):$($_.status)" }) -join ',' -ne '1:findings,1:pass,2:findings,2:pass') { throw "Per-round fix budget wrong: $(($r.record.agentReviews | ForEach-Object { "$($_.round):$($_.status)" }) -join ',')" }

    # Contract A22: up to 3 obstacle facts from a working agent are proposed notes, deduplicated; its PROPOSAL and LESSON lines are not filed.
    $p = NewProject 'obstacle' 1
    $r = TeamRun $p 'obstacle' $null 0
    $notesBody = if ([IO.File]::Exists("$fixture\home\notes.md")) { [IO.File]::ReadAllText("$fixture\home\notes.md") } else { '' }
    $lessonsBody = [IO.File]::ReadAllText("$p\.vibe-loop\lessons.md")
    $all = $notesBody + $lessonsBody
    $obstacleNotes = @($r.events | Where-Object { $_.kind -eq 'note' -and $_.source -eq 'agent' })
    if ($obstacleNotes.Count -ne 3 -or @($obstacleNotes | Where-Object { $_.state -ne 'proposed' -or !$_.needsOwner }).Count -or
        ([regex]::Matches($all,'python command is not available')).Count -ne 1 -or $all -notmatch 'spreadsheet file type' -or $all -notmatch 'make tool is missing' -or $all -match 'zip tool|tar tool') { throw "Obstacles not filed as 3 proposed notes: $($obstacleNotes | ConvertTo-Json -Compress)" }
    if ($all -match 'validate the cart|Prefer small functions') { throw 'A working agent filed a lesson about code' }
    if ((Get-Content "$p\src\settings.py" -Raw) -notmatch '# fixture') { throw 'Obstacle lines broke the builder answer' }
    # Contract A23: every run leaves one measurement; the summary action reads them back for sizing.
    $p = NewProject 'measured' 1
    [void](TeamRun $p 'agent-revise' (Team 0 $true 0 $false 0 1) 0)
    [void](TeamRun $p 'agent-stuck' (Team 0 $true 0 $false 0 1) 1)
    $m = @([IO.File]::ReadAllLines("$p\.vibe-loop\measurements.jsonl") | ForEach-Object { $_ | ConvertFrom-Json })
    if ($m.Count -ne 2 -or $m[0].kind -ne 'run' -or $m[0].outcome -ne 'PASS' -or $m[0].fixRounds.builder -ne 1 -or $m[0].caught.'builder-review' -ne 1 -or $m[0].calls -lt 4 -or $m[1].outcome -ne 'STOP') { throw "Measurements wrong: $($m | ConvertTo-Json -Compress -Depth 5)" }
    $summary = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Action Measurements -Project $p | Out-String
    if ($summary -notmatch 'newest first' -or $summary -notmatch '(?s)unsized standard: STOP in 1 round\(s\).*unsized standard: PASS in 1 round\(s\), \d+ calls; fix rounds builder 1; caught by builder-review 1') { throw "Measurement summary wrong: $summary" }
    # The summary keeps helper counts (no slash, which the screen would read as a path).
    [IO.File]::AppendAllText("$p\.vibe-loop\measurements.jsonl",'{"kind":"run","at":"2026-01-02T00:00:00","size":"medium","graph":"standard","outcome":"PASS","rounds":1,"calls":9,"helpers":[{"lead":"builder","approved":2,"asked":1,"ran":1}]}' + "`n")
    if ((& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Action Measurements -Project $p -Size medium | Out-String) -notmatch 'medium standard: PASS in 1 round\(s\), 9 calls; helpers builder ran 1 of 2') { throw 'Measurement summary lost the helper counts' }
    foreach ($i in 1..201) { [IO.File]::AppendAllText("$p\.vibe-loop\measurements.jsonl",'{"kind":"run","at":"2026-01-01T00:00:00","size":"small","graph":"standard","outcome":"PASS","rounds":1,"calls":4}' + "`n") }
    [void](TeamRun $p 'pass' $null 0)
    if (!(Test-Path "$p\.vibe-loop\measurements-1.jsonl") -or @([IO.File]::ReadAllLines("$p\.vibe-loop\measurements.jsonl")).Count -ne 1) { throw 'Measurements did not rotate at 200 lines' }

    # 3. Still failing after the approved fix rounds is a STOP.
    $r = TeamRun (NewProject 'agent-stuck' 1) 'agent-stuck' (Team 0 $true 0 $false 0 1) 1
    if ($r.out -notmatch "own review still finds problems after 1 fix round") { throw 'Per-agent cap not enforced' }

    # 4. The call budget is a STOP.
    $r = TeamRun (NewProject 'budget' 1) 'agent-revise' (Team 0 $true 0 $false 0 1 5) 1
    if ($r.out -notmatch 'Call budget reached: this plan allows 5 model calls') { throw 'Call budget not enforced' }
    # The blocked sixth call never ran and is not charged.
    if ($r.record.callCount -ne 5 -or @($r.record.calls).Count -ne 5) { throw "Call ledger wrong at the cap: $($r.record.callCount)" }
    # Codex A15 review: the runner refuses a TEAM line that differs from the displayed team, and review-first started by the orchestrator.
    $r = TeamRun (NewProject 'team-mismatch' 1) 'pass' (Team 3 $true 0 $false 0 1) 1 (Team 0 $false 0 $false 0 0)
    if ($r.out -notmatch "team differs from the displayed proposal") { throw 'TEAM mismatch ran' }
    $r = TeamRun (NewProject 'review-first' 1) 'pass' $null 1 $null 'review-first' 'orchestrator'
    if ($r.out -notmatch 'only the owner can start it') { throw 'Orchestrator started a review-first revision' }

    # 5. A skipped Codex review is labelled skipped with its reason, never shown as done.
    $env:VIBE_LOOP_CODEX_REVIEW = 'off'
    $r = TeamRun (NewProject 'skipped' 1) 'pass' (Team 0 $true 0 $false 0 1) 0
    $env:VIBE_LOOP_CODEX_REVIEW = $null
    $skips = @($r.events | Where-Object { $_.kind -eq 'done' -and $_.status -eq 'skipped' -and $_.text -match 'turned off' } | ForEach-Object { $_.role })
    if (($skips -join ',') -ne 'builder-review,codex-review' -or @($r.events | Where-Object { $_.kind -eq 'working' -and $_.role -like '*review' }).Count) { throw "Skips not labelled: $($skips -join ',')" }

    # 6. Bans: the built-in rule is offered off; an owner ban that matches loops back to the builder.
    $p = NewProject 'bans' 1
    $r = TeamRun $p 'pass' $null 0
    $bans = [IO.File]::ReadAllText("$p\.vibe-loop\bans.json") | ConvertFrom-Json
    if ($bans.bans[0].id -ne 'no-workaround-comments' -or $bans.bans[0].state -ne 'proposed') { throw 'Built-in ban not offered as proposed' }
    $bans.bans = @($bans.bans) + [pscustomobject]@{id='no-hack';pattern='(?i)\bhack\b';paths=@();message='No hacks.';fix='Fix the cause.';state='on';source='owner';proof=$null}
    [IO.File]::WriteAllText("$p\.vibe-loop\bans.json",($bans | ConvertTo-Json -Depth 6))
    $r = TeamRun $p 'ban-hit' $null 0
    if (($r.record.roleCalls -join ',') -ne 'builder,tester,builder,reviewer' -or !@($r.events | Where-Object { $_.kind -eq 'handoff' -and $_.from -eq 'checks' -and $_.to -eq 'builder' -and $_.text -match 'ban no-hack' }).Count) { throw "Ban hit not looped back: $($r.record.roleCalls -join ',')" }

    # 7. A review finding becomes a test the tester writes; proven failing before the fix, it is adopted. Undo removes it.
    $p = NewProject 'learn-test' 1
    $confirmed = & $confirmedOf $p
    # Only this run's prompts count towards the proof assertion below.
    Get-ChildItem -LiteralPath $env:VIBE_TEAM_LOG | Remove-Item
    $r = TeamRun $p 'learn-test' $null 0
    $learned = @(([IO.File]::ReadAllText("$p\.vibe-loop\learned.json") | ConvertFrom-Json).items)
    [IO.File]::WriteAllLines("$evidenceDir\team-learn-test.jsonl",[string[]]@($r.events | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 8 }))
    if ($learned[0].type -ne 'test' -or $learned[0].state -ne 'adopted' -or $learned[0].path -ne 'test\learned.check.js' -or @($learned[0].checks) -notcontains 'suite') { throw "Learned test not adopted: $($learned | ConvertTo-Json -Compress)" }
    if ((& $confirmedOf $p) -ne $confirmed) { throw 'Learning changed the confirmed checks' }
    if ([IO.File]::ReadAllText("$p\.vibe-loop\lessons.md") -notmatch 'enforced by test T-001') { throw 'Lesson does not name what enforces it' }
    if (!@(Get-ChildItem $env:VIBE_TEAM_LOG | Where-Object { [IO.File]::ReadAllText($_.FullName) -match 'proof=True' }).Count -or ![IO.File]::Exists("$p\$($r.record.proofFile)")) { throw 'Proof bundle missing from the review' }
    $waiting = $r.events | Where-Object { $_.kind -eq 'intent' -and $_.state -eq 'waiting' }
    if (!$waiting.proof -or $waiting.proof.checks[0].id -ne 'suite') { throw 'The intent check does not lead with the proof' }
    # Quarantine: the learned test's check fails, then passes on an immediate rerun.
    $env:VIBE_FLAKY = '1'
    $r = TeamRun $p 'revised' $null 0
    $env:VIBE_FLAKY = $null
    if (!@($r.events | Where-Object { $_.kind -eq 'learned' -and $_.state -eq 'quarantined' -and $_.id -eq 'T-001' }).Count) { throw 'Flaky learned test not quarantined' }
    $undo = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Action Undo -Project $p -Session $r.id -Item T-001 | Out-String
    if ($LASTEXITCODE -ne 0 -or [IO.File]::Exists("$p\test\learned.check.js") -or (([IO.File]::ReadAllText("$p\.vibe-loop\learned.json") | ConvertFrom-Json).items[0].state -ne 'removed')) { throw "Undo did not remove the learned test: $undo" }

    # 8. A ban the reviewer suggests is adopted once it matched before the fix and nothing after; the next run enforces it.
    $p = NewProject 'learn-ban' 1
    $r = TeamRun $p 'learn-ban' $null 0
    $ban = @(([IO.File]::ReadAllText("$p\.vibe-loop\bans.json") | ConvertFrom-Json).bans | Where-Object { $_.source -eq 'learned' })
    if ($ban.Count -ne 1 -or $ban[0].state -ne 'on' -or !$ban[0].proof) { throw "Learned ban not adopted: $($ban | ConvertTo-Json -Compress)" }
    $r = TeamRun $p 'pass' $null 0
    if (!@($r.events | Where-Object { $_.kind -eq 'handoff' -and $_.from -eq 'checks' -and $_.text -match 'Do not ship the fixture marker' }).Count) { throw 'Adopted ban not enforced on the next run' }

    # 9. Owner review off: PASS is final.
    $r = TeamRun (NewProject 'owner-off' 1) 'pass' (Team 0 $false 0 $false 0 0 0 $false) 0
    if ($r.events[-1].ownerReview -ne 'off' -or @($r.events | Where-Object { $_.kind -eq 'owner' }).Count) { throw 'Owner review off not honoured' }
    'PASS: approved scout counts never exceeded; per-agent review finds, fixes and passes; fix-round and call caps stop; skipped reviews labelled; bans enforced with no model call; review findings become proven tests and bans, undoable and quarantined when flaky; confirmed checks never change; proof leads the review; owner review optional.'
} finally {
    $env:PATH = $oldPath; $env:VIBE_LOOP_HOME = $oldHome
    $env:VIBE_TEAM_MODE = $null; $env:VIBE_FLAKY = $null; $env:VIBE_LOOP_CODEX_REVIEW = $null
    foreach ($dir in $sessionDirs) { if ([IO.Path]::GetFileName($dir) -match '^vibe-graph-[a-f0-9]{32}$') { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue } }
    if ([IO.Path]::GetDirectoryName($fixture) -eq $temp.TrimEnd('\')) { Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue }
}
