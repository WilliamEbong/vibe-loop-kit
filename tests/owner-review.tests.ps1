# Owner review end to end (contract A11): real loop.ps1, start.ps1, run.ps1 and viewer server; fixture workers; no window.
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $temp ('vibe-owner-review-' + [guid]::NewGuid().ToString('N'))
$project = Join-Path $fixture 'project'
$evidenceDir = Join-Path $kit 'tests\out'; [void][IO.Directory]::CreateDirectory($evidenceDir)
$oldPath = $env:PATH; $oldHome = $env:VIBE_LOOP_HOME; $oldLog = $env:VIBE_PROMPT_LOG
$sessions = @()
try {
    [void][IO.Directory]::CreateDirectory($fixture)
    $env:VIBE_LOOP_HOME = "$fixture\home"
    # One file per prompt: builder and tester run in parallel.
    $env:VIBE_PROMPT_LOG = "$fixture\prompts"
    [void][IO.Directory]::CreateDirectory($env:VIBE_PROMPT_LOG)
    function PromptLog { @(Get-ChildItem -LiteralPath $env:VIBE_PROMPT_LOG -Filter *.txt | ForEach-Object { [IO.File]::ReadAllText($_.FullName).Trim() }) }
    Add-Type -OutputAssembly "$fixture\codex.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
class Worker {
    static void Main(string[] args) {
        string prompt = Console.In.ReadToEnd();
        string path = args[Array.IndexOf(args, "-o") + 1];
        string role = Path.GetFileNameWithoutExtension(path);
        role = role.Substring(role.IndexOf('-') + 1);
        bool owner = prompt.Contains("The owner said:");
        // The words themselves, not just the heading, must reach the worker.
        bool words = prompt.Contains("The owner said: The settings title is cut off on a phone.");
        File.WriteAllText(Path.Combine(Environment.GetEnvironmentVariable("VIBE_PROMPT_LOG"), Guid.NewGuid().ToString("N") + ".txt"),
            role + " owner=" + owner + " words=" + words + " gap=" + prompt.Contains("visual layout (passed by checks, reviewer, codex-review)") +
            " intent=" + prompt.Contains("the orchestrator found it does not do what the owner asked: The title still wraps on a tablet.") + "\n");
        string reply = "{\"edits\":[]}";
        if (role == "builder") reply = "{\"edits\":[{\"path\":\"src/settings.py\",\"text\":\"" + (owner ? "# fixed after owner review" : "# first attempt") + "\"}]}";
        if (role == "reviewer") reply = "EVIDENCE: suite exit 0\nVERDICT: PASS";
        if (role.StartsWith("codex-review")) reply = "VERDICT: PASS";
        File.WriteAllText(path, reply);
    }
}
'@
    $env:PATH = "$fixture;$oldPath"
    & "$PSScriptRoot\make-trial.ps1" -Path $project | Out-Null
    $cfgFile = "$project\.vibe-loop\checks.json"
    $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    $cfg.checks[0].args = @('-e','process.exit(0)')
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 6))

    function Loop([string[]]$argv,[int]$code=0,[string]$expect='') {
        $ErrorActionPreference = 'Continue'
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Project $project -NoBrowser @argv 2>&1 | Out-String
        if ($LASTEXITCODE -ne $code -and !($code -eq 1 -and $out -match [regex]::Escape($expect))) { throw "loop $($argv -join ' ') exited $LASTEXITCODE, expected ${code}: $out" }
        if ($expect -and $out -notmatch [regex]::Escape($expect)) { throw "loop $($argv -join ' ') did not say '$expect': $out" }
        return $out
    }
    function Refused([string[]]$argv,[string]$expect) {
        $ErrorActionPreference = 'Continue'
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\loop.ps1" -Project $project -NoBrowser @argv 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) { throw "loop $($argv -join ' ') succeeded but should have been refused: $out" }
        if ($out -notmatch [regex]::Escape($expect)) { throw "loop $($argv -join ' ') was not refused with '$expect': $out" }
    }
    function Proposal($extra) {
        $p = [ordered]@{task='Fix the settings title';criteria='1. The settings title fits. Prove with suite.';graph='standard';workOrder='parallel';allowSpecialist=$false;reason='Known file';builder='Edit src/settings.py';tester='Keep tests';reviewer='Check the title'}
        foreach ($key in $extra.Keys) { $p[$key] = $extra[$key] }
        $file = "$fixture\proposal-$([guid]::NewGuid().ToString('N')).json"
        [IO.File]::WriteAllText($file,($p | ConvertTo-Json -Depth 6))
        return $file
    }
    function Events($id) { @([IO.File]::ReadAllLines("$temp\vibe-graph-$id\events.jsonl") | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json }) }
    function Feedback($text) { $f = "$fixture\feedback-$([guid]::NewGuid().ToString('N')).txt"; [IO.File]::WriteAllText($f,$text,(New-Object Text.UTF8Encoding($false))); return $f }

    # Shared screening (Codex owner-review findings): values go with their labels; paths, links and credentials never pass.
    . "$kit\sanitize.ps1"
    $hidden = HideSensitive 'password=blue then Bearer demoValue123 and C:\salary.txt; Authorization: Basic ZGVt; keep a | b'
    if ($hidden -match 'blue|demoValue123|salary|ZGVt' -or $hidden -notmatch 'keep a \| b') { throw "HideSensitive leaked or mangled: $hidden" }
    foreach ($bad in 'see src/forms/card.ts','uid=demo;pass=blue','visit www.example.test') { if (LessonText $bad '') { throw "LessonText accepted: $bad" } }
    # Session 1: pass, wait, send back, fix, wait, accept.
    $out = Loop @('-Action','Propose','-ProposalFile',(Proposal @{}))
    if ($out -notmatch 'Session ([a-f0-9]{32})') { throw 'No session' }
    $s1 = $Matches[1]; $sessions += $s1
    $out = Loop @('-Action','Approve','-Session',$s1,'-Revision','1') 0 'checks the result against the request'
    # Contract A21: a passing run waits for the orchestrator's intent check before the owner sees it.
    $seen = Events $s1
    $end1 = @($seen | Where-Object kind -eq 'end')[-1]
    if (@($seen | Where-Object { $_.kind -eq 'intent' -and $_.state -eq 'waiting' -and $_.revision -eq 1 -and $_.ownerReview -and $_.proof }).Count -ne 1 -or
        @($seen | Where-Object { $_.kind -eq 'owner' }).Count -or $end1.intent -ne 'waiting' -or $end1.ownerReview -ne 'waiting') { throw 'Run 1 did not wait for the intent check' }
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{})) 'waits for the intent check'
    Refused @('-Action','Intent','-Session',$s1,'-Revision','2','-Verdict','met') 'Stale graph revision'
    Refused @('-Action','Intent','-Session',$s1,'-Revision','1') 'needs -Verdict'
    Refused @('-Action','Intent','-Session',$s1,'-Revision','1','-Verdict','not-met','-Text','See C:\notes\gap.txt') 'one line of safe text'
    Loop @('-Action','Intent','-Session',$s1,'-Revision','1','-Verdict','met') 0 'Passed, waiting for your review' | Out-Null
    $seen = Events $s1
    if (@($seen | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'waiting' -and $_.revision -eq 1 -and $_.proof }).Count -ne 1 -or @($seen | Where-Object { $_.kind -eq 'intent' -and $_.state -eq 'met' -and $_.by -eq 'orchestrator' }).Count -ne 1) { throw 'Run 1 did not wait for the owner' }
    Refused @('-Action','Intent','-Session',$s1,'-Revision','1','-Verdict','met') 'No run is waiting for the intent check'
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{})) 'waiting for your review'
    Refused @('-Action','SendBack','-Session',$s1,'-Revision','2','-FeedbackFile',(Feedback 'x')) 'Stale graph revision'
    $words = 'The settings title is cut off on a phone. Compare with C:\secret\notes.txt'
    Loop @('-Action','SendBack','-Session',$s1,'-Revision','1','-FeedbackFile',(Feedback $words)) 0 'sent back' | Out-Null
    $sent = (Events $s1) | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'sent-back' }
    if ($sent.text -notmatch '^The settings title is cut off on a phone\.' -or $sent.text -match 'secret' -or ($sent.passed -join ',') -ne 'checks,reviewer,codex-review') { throw "Send-back not recorded safely: $($sent.text)" }
    Refused @('-Action','Approve','-Session',$s1,'-Revision','1') 'Propose the fix'
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{})) 'needs ownerFix'
    # A proposed check may not reuse a confirmed check's id, nor carry a credential.
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=[ordered]@{lesson='Check widths.';category='layout';check=[ordered]@{id='suite';exe='node';args=@('x.js')}}})) 'already used'
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=[ordered]@{lesson='Check widths.';category='layout';check=[ordered]@{id='w';exe='node';args=@('--token=abcdef123')}}})) 'credential or link'
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=[ordered]@{lesson='See src/forms/card.ts for it.';category='layout';noCheckReason='none'}})) 'Reword it'
    # A stray waiting event for another revision cannot reopen review.
    [IO.File]::AppendAllText("$temp\vibe-graph-$s1\events.jsonl",'{"kind":"owner","state":"waiting","revision":7}' + [Environment]::NewLine)
    Refused @('-Action','SendBack','-Session',$s1,'-Revision','1','-FeedbackFile',(Feedback 'x')) 'No run is waiting'
    $fix = [ordered]@{lesson='Check the settings title at phone width before calling it done.';category='visual layout';check=[ordered]@{id='narrow-title';exe='node';args=@('test/narrow-title.js')}}
    # Live Claude run J: a proposed check left by an earlier fix revision is reused when its command is identical, refused when it differs.
    $seeded = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    $seeded | Add-Member -NotePropertyName proposedChecks -NotePropertyValue @([ordered]@{id='narrow-title';exe='node';args=@('test/other.js');expect='exit 0';reason='earlier revision'}) -Force
    [IO.File]::WriteAllText($cfgFile,($seeded | ConvertTo-Json -Depth 8))
    Refused @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=$fix})) 'already used'
    $seeded.proposedChecks[0].args = @('test/narrow-title.js')
    [IO.File]::WriteAllText($cfgFile,($seeded | ConvertTo-Json -Depth 8))
    Loop @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=$fix})) | Out-Null
    $status =(Loop @('-Action','Status','-Session',$s1)) -replace '(?s)\r?\nViewer:.*$',''
    if (($status | ConvertFrom-Json).approved) { throw 'Status reports the unapproved fix revision as approved' }
    $shown = (Events $s1 | Where-Object kind -eq 'proposal')[-1]
    if ($shown.revision -ne 2 -or $shown.ownerFix.feedback -ne $sent.text -or $shown.ownerFix.check.id -ne 'narrow-title') { throw 'Fix proposal not bound to the send-back' }
    $confirmedBefore = ([IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json).checks | ConvertTo-Json -Depth 5
    Loop @('-Action','Approve','-Session',$s1,'-Revision','2','-By','owner') 0 'checks the result against the request' | Out-Null
    Loop @('-Action','Intent','-Session',$s1,'-Revision','2','-Verdict','met') 0 'Passed, waiting for your review' | Out-Null
    $after = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    if (($after.checks | ConvertTo-Json -Depth 5) -ne $confirmedBefore -or @($after.proposedChecks | Where-Object { $_.id -eq 'narrow-title' }).Count -ne 1) { throw 'Proposed check confirmed or missing' }
    $lessons = [IO.File]::ReadAllText("$project\.vibe-loop\lessons.md")
    if ($lessons -notmatch '\| (L-\d+) \| approved \| Owner review \| Check the settings title at phone width before calling it done\. \|') { throw 'Owner lesson not filed approved in the project' }
    $ownerLesson = $Matches[1]
    if ([IO.File]::ReadAllText("$project\.vibe-loop\review-gaps.md") -notmatch '\| R-001 \| visual layout \| checks, reviewer, codex-review \| The settings title is cut off on a phone\.') { throw 'Review gap not recorded' }
    $run2 = @(Events $s1 | Select-Object -Skip ([array]::IndexOf(@((Events $s1) | ForEach-Object { "$($_.kind)$($_.revision)" }),'approved2')))
    $learned = @($run2 | Where-Object { $_.kind -in 'note','proposed-check','gap' } | ForEach-Object { "$($_.kind):$($_.state):$($_.source)" })
    if (($learned -join ',') -ne 'note:approved:owner,proposed-check:proposed:,gap::') { throw "Learning events wrong: $($learned -join ',')" }
    $log = PromptLog
    if (@($log | Where-Object { $_ -match '^builder owner=True words=True' }).Count -ne 1 -or @($log | Where-Object { $_ -match '^(reviewer|codex-review\S*) .*gap=True' }).Count -ne 2) { throw "Owner words or gap missing from prompts: $($log -join ' / ')" }
    if ((Get-Content "$project\src\settings.py" -Raw) -notmatch 'fixed after owner review') { throw 'Fix not built' }
    # Codex A15 review: the final review is always the owner's.
    Refused @('-Action','Accept','-Session',$s1,'-Revision','2','-By','orchestrator') 'Only the owner can accept'
    Loop @('-Action','Accept','-Session',$s1,'-Revision','2') 0 'accepted' | Out-Null
    Refused @('-Action','SendBack','-Session',$s1,'-Revision','2','-FeedbackFile',(Feedback 'late')) 'No run is waiting for your review'
    Refused @('-Action','Propose','-Session',$s1,'-Revision','2','-ProposalFile',(Proposal @{})) 'already approved'
    Copy-Item -LiteralPath "$temp\vibe-graph-$s1\events.jsonl" -Destination "$evidenceDir\events.jsonl" -Force

    # Session 2: the gap reaches the next run's reviews; lessonsUsed shown; global lesson; no-check reason; send-back budget.
    $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    $cfg.maxRounds = 1
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 6))
    Get-ChildItem -LiteralPath $env:VIBE_PROMPT_LOG | Remove-Item
    $out = Loop @('-Action','Propose','-ProposalFile',(Proposal @{lessonsUsed=@($ownerLesson)}))
    if ($out -notmatch 'Session ([a-f0-9]{32})') { throw 'No session 2' }
    $s2 = $Matches[1]; $sessions += $s2
    $used = (Events $s2 | Where-Object kind -eq 'proposal')[0].lessonsUsed
    if ($used.id -ne $ownerLesson -or $used.store -ne 'project' -or $used.text -notmatch 'phone width') { throw 'lessonsUsed not resolved' }
    Refused @('-Action','Propose','-ProposalFile',(Proposal @{lessonsUsed=@('L-999')})) 'not an observed, approved or trial lesson'
    Loop @('-Action','Approve','-Session',$s2,'-Revision','1') 0 'checks the result against the request' | Out-Null
    Loop @('-Action','Intent','-Session',$s2,'-Revision','1','-Verdict','met') 0 'waiting for your review' | Out-Null
    if (@(PromptLog | Where-Object { $_ -match '^(reviewer|codex-review\S*) .*gap=True' }).Count -ne 2) { throw 'Earlier gap did not reach the next run' }
    Loop @('-Action','SendBack','-Session',$s2,'-Revision','1','-FeedbackFile',(Feedback 'The tone of the error text is too harsh.')) 0 'sent back' | Out-Null
    $fix2 = [ordered]@{lesson='Global: Windows PowerShell decodes native output with the console code page.';category='tone';noCheckReason='Only a person can judge the tone.'}
    Loop @('-Action','Propose','-Session',$s2,'-Revision','1','-ProposalFile',(Proposal @{ownerFix=$fix2})) | Out-Null
    Loop @('-Action','Approve','-Session',$s2,'-Revision','2','-By','owner') 0 'checks the result against the request' | Out-Null
    Loop @('-Action','Intent','-Session',$s2,'-Revision','2','-Verdict','met') 0 'waiting for your review' | Out-Null
    $notes = [IO.File]::ReadAllText("$fixture\home\notes.md")
    if ($notes -notmatch '\| G-\d+ \| approved \| Owner review \| Windows PowerShell decodes native output') { throw 'Global owner lesson not filed approved' }
    $kinds = @(Events $s2 | Where-Object { $_.kind -in 'note','proposed-check' } | ForEach-Object { "$($_.kind):$($_.scope):$($_.state)" })
    if (($kinds -join ',') -ne 'note:global:approved,proposed-check::not-possible') { throw "Session 2 learning wrong: $($kinds -join ',')" }
    $sentBefore = @(Events $s2 | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'sent-back' }).Count
    Refused @('-Action','SendBack','-Session',$s2,'-Revision','2','-FeedbackFile',(Feedback 'Still wrong.')) 'Send-back limit reached'
    if (@(Events $s2 | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'sent-back' }).Count -ne $sentBefore) { throw 'A refused send-back was recorded' }
    Copy-Item -LiteralPath "$temp\vibe-graph-$s2\events.jsonl" -Destination "$evidenceDir\events-session2.jsonl" -Force

    # Session 3 (contract A21): the intent check finds a gap; the next revision fixes it with no owner prompt; the cap holds a second gap for the owner.
    Get-ChildItem -LiteralPath $env:VIBE_PROMPT_LOG | Remove-Item
    $out = Loop @('-Action','Propose','-ProposalFile',(Proposal @{}))
    if ($out -notmatch 'Session ([a-f0-9]{32})') { throw 'No session 3' }
    $s3 = $Matches[1]; $sessions += $s3
    Loop @('-Action','Approve','-Session',$s3,'-Revision','1') 0 'checks the result against the request' | Out-Null
    Loop @('-Action','Intent','-Session',$s3,'-Revision','1','-Verdict','not-met','-Text','The title still wraps on a tablet.') 0 'does not meet the request' | Out-Null
    if ((Loop @('-Action','Status','-Session',$s3)) -notmatch '"phase":\s+"planning"') { throw 'A not-met intent check did not return to planning' }
    # Codex review: the revision the check rejected cannot be approved again.
    Refused @('-Action','Approve','-Session',$s3,'-Revision','1') 'The intent check found a gap'
    Loop @('-Action','Propose','-Session',$s3,'-Revision','1','-ProposalFile',(Proposal @{})) | Out-Null
    $fix3 = (Events $s3 | Where-Object kind -eq 'proposal')[-1]
    if ($fix3.intentFix.gap -ne 'The title still wraps on a tablet.' -or $fix3.intentFix.revision -ne 1 -or [IO.File]::ReadAllText("$temp\vibe-graph-$s3\plan-2.txt") -notmatch '(?m)^INTENTFIX: \{"gap":"The title still wraps on a tablet\.","revision":1,"passed":\["checks","reviewer","codex-review"\]\}\r?$') { throw "Intent gap not bound to the fix revision: $($fix3 | ConvertTo-Json -Compress -Depth 4)" }
    Loop @('-Action','Approve','-Session',$s3,'-Revision','2') 0 'checks the result against the request' | Out-Null
    if (@(PromptLog | Where-Object { $_ -match '^builder .*intent=True' }).Count -ne 1) { throw 'The intent gap did not reach the builder' }
    if ([IO.File]::ReadAllText("$project\.vibe-loop\review-gaps.md") -notmatch '\| intent \| checks, reviewer, codex-review \| The title still wraps on a tablet\.[^\r\n]*\| orchestrator \|') { throw 'Intent gap not recorded as caught by the orchestrator' }
    Loop @('-Action','Intent','-Session',$s3,'-Revision','2','-Verdict','not-met','-Text','The title still wraps on a tablet.') 0 'held for your review' | Out-Null
    $held = @(Events $s3 | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'waiting' -and $_.revision -eq 2 })
    if ($held.Count -ne 1 -or $held[0].text -notmatch 'could not close in 1 fix' -or @(Events $s3 | Where-Object { $_.kind -eq 'intent' -and $_.state -eq 'held' }).Count -ne 1) { throw 'Intent cap did not hold the gap for the owner' }
    Loop @('-Action','Accept','-Session',$s3,'-Revision','2') 0 'accepted' | Out-Null
    'PASS: intent check before owner review, met, not-met fix and cap; owner review waits after PASS; accept closes; send back, fix and accept; stale and early actions refused; owner lesson approved in the right store; proposed check not confirmed; review gap reaches later reviews; lessons used shown; send-back budget holds.'
} finally {
    $env:PATH = $oldPath; $env:VIBE_LOOP_HOME = $oldHome; $env:VIBE_PROMPT_LOG = $oldLog
    foreach ($id in $sessions) {
        $dir = "$temp\vibe-graph-$id"
        if (Test-Path -LiteralPath $dir) { [IO.File]::WriteAllText("$dir\cancel",'test complete') }
    }
    Start-Sleep -Seconds 4
    if (!$env:VIBE_KEEP_FIXTURE) { foreach ($id in $sessions) { Remove-Item -LiteralPath "$temp\vibe-graph-$id" -Recurse -Force -ErrorAction SilentlyContinue } }
    if (!$env:VIBE_KEEP_FIXTURE -and [IO.Path]::GetDirectoryName($fixture) -eq $temp.TrimEnd('\')) { Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue }
}
