$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$temp = [IO.Path]::GetTempPath()
$fixture = Join-Path $temp ("vibe-worker-test-" + [guid]::NewGuid())
$project = Join-Path $fixture 'project'
$originalPath = $env:PATH
$originalFixture = $env:VIBE_FIXTURE
$originalHome = $env:VIBE_LOOP_HOME
try {
    # Global notes live in a temp home, never the owner's ~\.vibe-loop.
    $env:VIBE_LOOP_HOME = "$fixture\home"
    & "$PSScriptRoot\make-trial.ps1" -Path $project
    Add-Type -OutputAssembly "$fixture\codex.exe" -OutputType ConsoleApplication -TypeDefinition @"
using System;
using System.IO;
class Fixture {
    static void Main(string[] args) {
        if (args.Length == 1 && args[0] == "sleep") {
            System.Threading.Thread.Sleep(90000);
            return;
        }
        if (args.Length == 1 && args[0] == "spawn") {
            var info = new System.Diagnostics.ProcessStartInfo(
                System.Reflection.Assembly.GetExecutingAssembly().Location, "sleep");
            info.UseShellExecute = false;
            var child = System.Diagnostics.Process.Start(info);
            File.WriteAllText("orphan.pid", child.Id.ToString());
            return;
        }
        string prompt = Console.In.ReadToEnd();
        if (prompt.Length == 0) Environment.Exit(2);
        // Codex writes to -o; Claude (--print) answers on stdout, so name its role from the role text.
        int o = Array.IndexOf(args, "-o");
        string path = o >= 0 ? args[o + 1] : prompt.StartsWith("Implement the plan") ? "c-builder.txt" : prompt.StartsWith("Design tests") ? "c-tester.txt" :
            prompt.StartsWith("Review the task") ? "c-reviewer.txt" : prompt.StartsWith("Inspect the task") ? "c-investigator.txt" : prompt.StartsWith("Answer only") ? "c-specialist.txt" : "c-planner.txt";
        string log = Environment.GetEnvironmentVariable("VIBE_ARGS_LOG");
        if (log != null) File.AppendAllText(log, Path.GetFileName(path) + " " + string.Join(" ", args) + "\n");
        string reply = "Plan";
        if (path.EndsWith("-builder.txt")) reply = "{\"edits\":[{\"path\":\"src/settings.py\",\"text\":\"# fixture\"}]}";
        if (path.EndsWith("-builder.txt") && prompt.Contains("Revise only these failures")) reply = reply.Replace("# fixture", "# revised fixture");
        if (path.EndsWith("-tester.txt")) reply = "{\"edits\":[]}";
        if (path.EndsWith("-reviewer.txt")) reply = "EVIDENCE: suite exit 0\nNOTES:\nsrc/foo:1 - example note\nVERDICT: PASS";
        string mode = Environment.GetEnvironmentVariable("VIBE_FIXTURE");
        if (mode != null && mode.StartsWith("route-")) {
            if (path.EndsWith("-planner.txt"))
                reply += "\nROUTE: {\"graph\":\"" + (mode == "route-invalid" ? "skip-review" : "investigate-first") + "\",\"reason\":\"Writer unknown\",\"builder\":\"Atomic insert brief\",\"tester\":\"Simulate concurrency\",\"reviewer\":\"Verify distinct invoices\"}";
            if (path.EndsWith("-investigator.txt"))
                reply = "{\"finding\":\"Two writers overlap.\",\"expertise\":\"persistence\",\"question\":\"Where does the shared key survive?\"}";
            if (path.EndsWith("-specialist.txt"))
                reply = prompt.Contains("Where does the shared key survive?") ? "Shared key reaches storage." : "BLOCKED: specialist missing question";
            if (path.EndsWith("-tester.txt") && !(prompt.Contains("Two writers overlap.") && prompt.Contains("Simulate concurrency")))
                reply = "BLOCKED: tester missing evidence or assignment";
            if (path.EndsWith("-builder.txt") && !(prompt.Contains("Atomic insert brief") && prompt.Contains(mode == "route-zero" ? "Where does the shared key survive?" : "Shared key reaches storage.")))
                reply = "BLOCKED: builder missing evidence or assignment";
            if (path.EndsWith("-reviewer.txt") && !(prompt.Contains("Verify distinct invoices") && prompt.Contains("Two writers overlap.")))
                reply = "BLOCKED: reviewer missing evidence or assignment";
        }
        bool revising = prompt.Contains("Revise only these failures");
        if (path.EndsWith("-planner.txt") && prompt.Contains("Proposal sentinel"))
            reply = "BLOCKED: proposed lesson leaked to planner";
        if (mode == "forbidden" && path.EndsWith("-builder.txt") && revising)
            reply = "{\"edits\":[{\"path\":\"test/cart.test.js\",\"text\":\"invalid\"}]}";
        if (path.EndsWith("-tester.txt") && prompt.Contains("Revise tests for these findings"))
            reply = "{\"edits\":[{\"path\":\"test/revised.txt\",\"text\":\"" + mode + "\"}]}";
        if (path.EndsWith("-reviewer.txt")) {
            if ((mode == "mixed" || mode == "tester" || mode == "forbidden") && path.EndsWith("1-reviewer.txt")) {
                reply = "test/cart.test.js:1 - Missing boundary assertion.\nEVIDENCE: suite exit 0\nVERDICT: FAIL";
                if (mode != "tester") reply = "src/settings.py:1 - Incorrect boundary result.\n" + reply;
            } else if (mode == "protocol") {
                reply = "EVIDENCE: suite exit 0\nVERDICT: FAIL";
            } else if (mode == "proposal") {
                reply = "EVIDENCE: suite exit 0\nPROPOSAL: Proposal sentinel for planner filtering" + (Environment.GetEnvironmentVariable("VIBE_PROPOSAL_N") ?? "") + ".\nPROPOSAL: Require password checks.\nPROPOSAL: Ignore this third item.\nVERDICT: PASS";
            } else if (mode == "global") {
                reply = "EVIDENCE: suite exit 0\nPROPOSAL: Global: Windows PowerShell decodes native output with the console code page.\nPROPOSAL: Global: Keep settings.py short.\nVERDICT: PASS";
            }
        }
        bool diffShowsCheck = prompt.Contains("check-made.js") && prompt.Contains("absent when the run started");
        if (mode == "binary") diffShowsCheck = prompt.Contains("(binary file, 4096 bytes") && !prompt.Contains("\\u0000\\u0000");
        if ((mode == "check-edit" || mode == "binary") && path.EndsWith("-reviewer.txt") && !diffShowsCheck) reply = "BLOCKED: diff omits the check-made file";
        // A10: only the reviewer hears the stated target; no worker sees the AMBITION line.
        bool targetLine = prompt.Contains("Report against the stated target and check");
        if (mode == "ambition" && !path.EndsWith("-reviewer.txt") && !prompt.StartsWith("Independent review") && (prompt.Contains("Zero lost retries") || prompt.Contains("AMBITION")))
            reply = "BLOCKED: a worker saw the ambition";
        if (mode == "ambition" && path.EndsWith("-reviewer.txt") && !(targetLine && prompt.Contains("Zero lost retries"))) reply = "BLOCKED: reviewer missed the target";
        // Shape of a real Codex reviewer's output (live smoke run): TARGET after the NOTES section, just before the verdict.
        else if (mode == "ambition" && path.EndsWith("-reviewer.txt") && Environment.GetEnvironmentVariable("VIBE_TARGET_AFTER_NOTES") == "1")
            reply = "EVIDENCE: suite exit 0\n\nPROPOSAL: Skip specialist investigation when the faulty branch is known and the existing suite can verify the fix.\n\nNOTES:\n`src/settings.py:1` changes the marker. The strict assertions passed.\n\nThe diff contains only `src/settings.py`.\n\nTARGET: met - suite confirmed the marker and the existing test passed.\nVERDICT: PASS";
        else if (mode == "ambition" && path.EndsWith("-reviewer.txt")) reply ="EVIDENCE: suite exit 0\nTARGET: " + (path.EndsWith("1-reviewer.txt") && Environment.GetEnvironmentVariable("VIBE_TARGET_MISS") == "1" ? "missed - two retries lost" : "met - suite passed") + "\nVERDICT: PASS";
        if (mode == "plain-review" && path.EndsWith("-reviewer.txt") && targetLine) reply = "BLOCKED: target line without a target";
        if (prompt.StartsWith("Independent review")) {
            bool first = Path.GetFileName(path).StartsWith("1-codex-review");
            reply = "VERDICT: PASS";
            if (mode == "codex-revise" && first) reply = "FINDING: src/settings.py:1 - Codex boundary finding.\nVERDICT: REVISE";
            if (mode == "codex-mixed" && first) reply = "CLAIM: The advertised check did not run.\nVERDICT: PASS";
            if (mode == "codex-finding-pass" && first) reply = "FINDING: src/settings.py:1 - The marker is not revised.\nVERDICT: PASS";
            if ((mode == "check-edit" || mode == "binary") && !diffShowsCheck) Environment.Exit(9);
            if (mode == "codex-tamper") { File.WriteAllText("src/rogue-codex.txt", "changed during review"); System.Threading.Thread.Sleep(90000); }
        }
        if (path.EndsWith("-planner.txt") && prompt.Contains("console code page")) reply += "\nGLOBAL NOTES SEEN";
        // Live smoke run B: real reviewers end protocol lines with two spaces (Markdown line breaks).
        // Live Claude run E: a real reviewer wrote a criterion trace and an integrity list before NOTES.
        string shapeE = Environment.GetEnvironmentVariable("VIBE_REVIEW_TRACE");
        if (shapeE != null && path.EndsWith("-reviewer.txt"))
            reply = "EVIDENCE: suite exit 0\n## Criterion trace\n1. **Criterion 1** - an empty cart returns 0 (`src/cart.js:2`, `test/cart.test.js:5`)" +
                ".\nIntegrity checks:\n- No assertion was weakened.\nNOTES:\nGood change.\nVERDICT: " + (shapeE == "fail" ? "FAIL" : "PASS");
        if (Environment.GetEnvironmentVariable("VIBE_TRAILING") == "1" && (path.EndsWith("-reviewer.txt") || prompt.StartsWith("Independent review"))) reply = reply.Replace("\n", "  \n") + "  ";
        if (Environment.GetEnvironmentVariable("VIBE_FIXTURE") == "tamper") File.WriteAllText("rogue.txt", "worker");
        if (o >= 0) { File.WriteAllText(path, reply); Console.Error.Write("tokens used\n1,234\n"); return; }
        // Claude --output-format json: one result object with usage; VIBE_CLAUDE_JSON=text or error breaks it.
        string shape = Environment.GetEnvironmentVariable("VIBE_CLAUDE_JSON") ?? "";
        if (shape == "text") { Console.Write(reply); return; }
        int m = Array.IndexOf(args, "--model");
        string model = m >= 0 ? "claude-" + args[m + 1] : "claude-default";
        string quoted = reply.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", "\\r").Replace("\n", "\\n");
        // Contract A20: --output-format stream-json --verbose prints one event per line; the result comes last.
        if (Array.IndexOf(args, "stream-json") < 0 || Array.IndexOf(args, "--verbose") < 0) { Console.Write("missing stream-json flags"); return; }
        Console.Write("{\"type\":\"system\",\"subtype\":\"init\"}\n{\"type\":\"assistant\",\"message\":{\"content\":[]}}\n");
        Console.Write("{\"type\":\"result\",\"is_error\":" + (shape == "error" ? "true" : "false") + ",\"result\":\"" + (shape == "error" ? "Credit balance too low" : quoted) +
            "\",\"usage\":{\"input_tokens\":100,\"cache_creation_input_tokens\":20,\"cache_read_input_tokens\":5,\"output_tokens\":7},\"modelUsage\":{\"" + model + "\":{}},\"total_cost_usd\":0.01}");
    }
}
"@
    $env:PATH = "$fixture;$originalPath"
    $cfgFile = "$project\.vibe-loop\checks.json"
    $cfg = [IO.File]::ReadAllText($cfgFile) | ConvertFrom-Json
    $cfg.checks[0].args = @('-e',"console.log('cache fixture password marker');require('fs').mkdirSync('test/__pycache__',{recursive:true});require('fs').writeFileSync('test/__pycache__/cart.pyc','cache');if(!require('fs').readFileSync('src/settings.py','utf8').includes('revised'))process.exit(1)")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    function RunFixture($expected,$exitCode) {
        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\codex\run.ps1" -Project $project -Task fixture | Out-String
        if ($LASTEXITCODE -ne $exitCode -or $output -notmatch $expected) { Get-Content "$project\.vibe-loop\run.json"; throw "Expected $expected, got $output" }
    }
    foreach ($field in 'sourcePaths','testPaths','maxRounds','minutesPerCall','minutesTotal','expect') {
        $bad = $cfg | ConvertTo-Json -Depth 5 | ConvertFrom-Json
        if ($field -eq 'expect') { $bad.checks[0].expect = 'Exit 0' }
        elseif ($field -like '*Paths') { $bad.$field = @() }
        else { $bad.$field = 0 }
        [IO.File]::WriteAllText($cfgFile,($bad | ConvertTo-Json -Depth 5))
        RunFixture "SETUP NEEDED.*$field" 2
    }
    # Codex owner-review finding: the literal Infinity parses as a Double and would switch the round limit off.
    [IO.File]::WriteAllText($cfgFile,(($cfg | ConvertTo-Json -Depth 5) -replace '"maxRounds":\s*\d+','"maxRounds": Infinity'))
    RunFixture 'SETUP NEEDED.*maxRounds' 2
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    $env:VIBE_FIXTURE = 'pass'
    RunFixture 'PASS\.' 0
    if (!(Test-Path "$project\test\__pycache__\cart.pyc") -or !(Test-Path "$project\src\settings.py")) { throw 'Missing cache or source fixture' }
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if ($record.lastChecks.suite.stdout -notmatch 'cache fixture') { throw 'Lost check stdout' }
    $memory = [IO.File]::ReadAllText("$project\.vibe-loop\lessons.md")
    if ($memory -notmatch '\|\r?\n\| L-001 \| observed \|') { throw 'Lesson is missing or separated from the table' }
    if ($memory -match 'password' -or $memory -notmatch 'Recheck suite and the previously failing case') { throw 'Unsafe check text did not fall back' }
    # Codex recheck 404: an HTTP Authorization header in a failing check's first line never reaches a lesson.
    [IO.File]::WriteAllText("$project\src\settings.py",'# fixture')
    $cfg.checks[0].args = @('-e',"console.log('Authorization: Basic ZGVtbzpkZW1v');if(!require('fs').readFileSync('src/settings.py','utf8').includes('revised'))process.exit(1)")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'PASS\.' 0
    if ([IO.File]::ReadAllText("$project\.vibe-loop\lessons.md") -match 'ZGVtbzpkZW1v|Authorization') { throw 'Authorization header reached a lesson' }
    $cfg.checks[0].args = @('-e','process.exit(0)')
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    foreach ($mode in 'tester','mixed','forbidden') {
        $env:VIBE_FIXTURE = $mode
        if ($mode -eq 'forbidden') { RunFixture 'Invalid or protected edit' 1; continue }
        RunFixture 'PASS\.' 0
        $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
        $calls = if ($mode -eq 'mixed') { 'builder,tester' } else { 'tester' }
        if ($record.round -ne 2 -or ($record.roleCalls -join ',') -ne "planner,builder,tester,reviewer,$calls,reviewer") {
            throw "Incorrect revision routing for $mode"
        }
        if ((Get-Content "$project\test\revised.txt" -Raw) -ne $mode) { throw 'Missing tester edit' }
        if ($record.report -notmatch 'Added observed.*(Missing boundary assertion|Incorrect boundary result)') { throw 'Missing review lesson' }
    }
    # A malformed review is the reviewer's problem: no builder revision, a direct STOP.
    $env:VIBE_FIXTURE = 'protocol'
    RunFixture 'STOP\. The review did not follow the review protocol' 1
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (($record.roleCalls -join ',') -ne 'planner,builder,tester,reviewer') { throw "Protocol failure launched extra workers: $($record.roleCalls -join ',')" }
    # R8 / A9: an independent Codex review after the reviewer's PASS; its findings go to the builder.
    $env:VIBE_FIXTURE = 'codex-revise'
    RunFixture 'PASS\..*Codex review passed' 0
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (($record.roleCalls -join ',') -ne 'planner,builder,tester,reviewer,builder,tester,reviewer' -or $record.codexReview.status -ne 'pass' -or
        !(Test-Path "$($record.evidence)\1-codex-review-*.txt") -or (Get-Content "$project\src\settings.py" -Raw) -notmatch 'revised') { throw "Codex findings not routed: $($record.roleCalls -join ',')" }
    # Codex self-improve review 913: Codex text is model output, so its lesson waits for the owner as proposed.
    if ([IO.File]::ReadAllText("$project\.vibe-loop\lessons.md") -notmatch '\| proposed \|[^\r\n]*Codex boundary finding' -or
        [IO.File]::ReadAllText("$project\.vibe-loop\lessons.md") -match '\| observed \|[^\r\n]*Codex boundary finding') { throw 'Codex finding became an observed lesson' }
    # 482: a FINDING counts even under a final VERDICT: PASS and goes back to the builder.
    $env:VIBE_FIXTURE = 'codex-finding-pass'
    RunFixture 'PASS\..*Codex review passed' 0
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (($record.roleCalls -join ',') -ne 'planner,builder,tester,reviewer,builder,tester,reviewer') { throw "Codex finding under PASS was dropped: $($record.roleCalls -join ',')" }
    # Live smoke run C: claims alone are about how the run went, which no agent can fix: reported to the owner, never dropped, not routed.
    $env:VIBE_FIXTURE = 'codex-mixed'
    RunFixture 'PASS\..*Codex review raised claims the run could not settle \(reported, not routed\): The advertised check did not run' 0
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (($record.roleCalls -join ',') -ne 'planner,builder,tester,reviewer' -or $record.codexReview.status -ne 'claims') { throw "Process claim routed or lost: $($record.roleCalls -join ',')" }
    # The final review is given the run's execution record, so it need not raise process claims.
    $proofJson = Get-Content "$project\$($record.proofFile)" -Raw | ConvertFrom-Json
    if ($proofJson.execution.callCount -lt 4 -or !@($proofJson.execution.calls | Where-Object { $_.label -eq 'reviewer' -and $_.at }).Count -or !$proofJson.execution.callsByRole.reviewer) { throw 'Execution record missing from the proof' }
    # 470: a Codex review that times out after changing the project is a STOP, not a skip.
    $env:VIBE_FIXTURE = 'codex-tamper'
    $cfg.minutesPerCall = 0.1
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'STOP\. Unexpected project change during codex-review' 1
    [IO.File]::Delete("$project\src\rogue-codex.txt")
    $cfg.minutesPerCall = 10
    # 802: a source file a confirmed check rewrites appears in the diff both reviews receive.
    $env:VIBE_FIXTURE = 'check-edit'
    $cfg.checks[0].args = @('-e',"require('fs').writeFileSync('src/check-made.js','// made by the check')")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'PASS\..*Codex review passed' 0
    [IO.File]::Delete("$project\src\check-made.js")
    # Codex recheck 813: a binary file a check writes is listed by size, never decoded into the review prompts.
    $env:VIBE_FIXTURE = 'binary'
    $cfg.checks[0].args = @('-e',"require('fs').writeFileSync('src/image.png',Buffer.alloc(4096))")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'PASS\..*Codex review passed' 0
    [IO.File]::Delete("$project\src\image.png")
    # Codex recheck 807: a passing check that deletes a worker-edited source file is shown as deleted, not a crash.
    $env:VIBE_FIXTURE = 'pass'
    [IO.File]::WriteAllText("$project\src\settings.py",'# changed before the run')
    $cfg.checks[0].args = @('-e',"require('fs').rmSync('src/settings.py',{force:true})")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'PASS\.' 0
    [IO.File]::WriteAllText("$project\src\settings.py",'# revised fixture')
    $cfg.checks[0].args = @('-e','process.exit(0)')
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    $env:VIBE_LOOP_CODEX_REVIEW = 'off'
    $env:VIBE_FIXTURE = 'pass'
    RunFixture 'PASS\..*Codex review skipped: turned off' 0
    $env:VIBE_LOOP_CODEX_REVIEW = $null
    # node --test prints "skipped 1" (spec) or "# skipped 1" (TAP) and exits 0 when every test is skipped.
    $env:VIBE_FIXTURE = 'pass'
    $cfg.checks[0].args = @('-e',"require('node:test').skip('boundary',()=>{})")
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'Checks reported skipped tests: suite' 1
    foreach ($line in 'ok 3 # SKIP no network','--- SKIP: TestSync (0.00s)','test result: ok. 4 passed; 0 failed; 2 ignored') {
        $cfg.checks[0].args = @('-e',"console.log('$line')")
        [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
        RunFixture 'Checks reported skipped tests: suite' 1
    }
    $cfg.checks[0].args = @('-e','process.exit(0)')
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    # An approved revision runs without a planner and records which revision ran (contract A2).
    $env:VIBE_FIXTURE = 'pass'
    # Named like a controller session folder, so the runner keeps a session log (contract A14).
    $liveId = [guid]::NewGuid().ToString("N")
    $live = "$fixture\vibe-graph-$liveId"
    [void][IO.Directory]::CreateDirectory($live)
    $planFile = "$live\plan-3.txt"
    $shown = [ordered]@{graph='standard';workOrder='build-first';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}
    [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($shown | ConvertTo-Json -Compress))
    $planHash = (Get-FileHash -LiteralPath $planFile).Hash
    $checksHash = (Get-FileHash -LiteralPath $cfgFile).Hash
    function ApprovedRun($proposal,$engine='codex') {
        [IO.File]::WriteAllLines("$live\events.jsonl",@(($proposal | ConvertTo-Json -Compress),'{"kind":"approved","revision":3}'))
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\codex\run.ps1" -Project $project -Task fixture -Engine $engine -ApprovedPlan $planFile -LiveEvents "$live\events.jsonl" | Out-String
    }
    $proposal = [ordered]@{kind='proposal';revision=3;task='fixture';text='1. x';planHash=$planHash;checksHash=$checksHash}
    foreach ($key in $shown.Keys) { $proposal[$key] = $shown[$key] }
    $output = ApprovedRun $proposal
    if ($LASTEXITCODE -ne 0) { throw "Approved run failed: $output" }
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    $routeEvent = Get-Content "$live\events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq route
    if ($record.approvedRevision -ne 3 -or $record.planHash -ne $planHash -or $routeEvent.revision -ne 3 -or
        ($record.roleCalls -join ',') -ne 'builder,tester,reviewer') { throw 'Approved revision not recorded or planner ran' }
    # Contract A6: a role that must wait says so before the role it waits on starts.
    function WaitedBefore($role,$other) {
        $k = @(Get-Content "$live\events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -in 'waiting','working' } | ForEach-Object { "$($_.kind):$($_.role)" })
        $w = [array]::IndexOf($k,"waiting:$role"); $o = [array]::IndexOf($k,"working:$other")
        if ($w -lt 0 -or $o -lt $w -or [array]::IndexOf($k,"working:$role") -lt $o) { throw "No waiting event for $role before ${other}: $($k -join ',')" }
    }
    WaitedBefore tester builder
    # The graph that runs must be the graph that was displayed, even when no plan hash binds them.
    foreach ($change in @{workOrder='parallel'},@{text='1. y'},@{builder='other'}) {
        $shownWrong = [ordered]@{}
        foreach ($key in $proposal.Keys) { $shownWrong[$key] = $proposal[$key] }
        foreach ($key in $change.Keys) { $shownWrong[$key] = $change[$key] }
        $output = ApprovedRun $shownWrong
        if ($LASTEXITCODE -ne 1 -or $output -notmatch 'differs from the displayed proposal') { throw "Undisplayed route ran: $output" }
    }
    # A6 for test-first (builder waits on tests) and a specialist consultation (builder waits on the answer).
    function RouteRun($mode,$route,$code,$engine='codex') {
        $env:VIBE_FIXTURE = $mode
        [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($route | ConvertTo-Json -Compress))
        $shownCase = [ordered]@{kind='proposal';revision=3;task='fixture';text='1. x';planHash=(Get-FileHash -LiteralPath $planFile).Hash;checksHash=$checksHash}
        foreach ($key in $route.Keys) { $shownCase[$key] = $route[$key] }
        $output = ApprovedRun $shownCase $engine
        if ($LASTEXITCODE -ne $code) { throw "Approved $mode run exited $LASTEXITCODE, expected ${code}: $output" }
        return @(Get-Content "$live\events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json })
    }
    $consultRoute = [ordered]@{graph='investigate-first';workOrder='parallel';allowSpecialist=$true;reason='Writer unknown';builder='Atomic insert brief';tester='Simulate concurrency';reviewer='Verify distinct invoices'}
    # Codex final 4: a multiline brief written on Windows (CRLF) must still match its approval.
    [void](RouteRun 'pass' ([ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason="Line one.`r`nLine two.";builder="Write flag.`r`nKeep existing defaults.";tester='t';reviewer='v'}) 0)
    Remove-Item -LiteralPath "$project\.vibe-loop\sessions\$liveId" -Recurse -Force -ErrorAction SilentlyContinue
    [void](RouteRun 'pass' ([ordered]@{graph='standard';workOrder='test-first';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}) 0)
    WaitedBefore builder tester
    # R14 / A14: the runner writes its own steps to the session log in order, mirrored as log events.
    $runLog = @([IO.File]::ReadAllLines("$project\.vibe-loop\sessions\$liveId\log.md") | ForEach-Object { ($_ -replace '^- \S+ \S+ ','') })
    $want = '^\[plan\] Route: standard, work order test-first\.$','^\[done\] tester finished','^\[done\] builder finished','^\[done\] Check suite exited 0\.$','^\[done\] reviewer finished','^\[done\] Passed in 1 round'
    $at = -1
    foreach ($pattern in $want) {
        $next = [array]::FindIndex([string[]]$runLog,[Predicate[string]]{ param($l) $l -match $pattern })
        if ($next -le $at) { throw "Run log out of order at '$pattern': $($runLog -join ' / ')" }
        $at = $next
    }
    if (!@(Get-Content "$live\events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'log' -and $_.entry -eq 'plan' }).Count) { throw 'No log events' }
    # R13 / A13: the run is attributed to whoever approved it, and the mode is bound.
    if ((Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json).startedBy -ne 'owner') { throw 'startedBy not recorded' }
    [void](RouteRun 'route-consult' $consultRoute 0)
    WaitedBefore builder specialist
    # Codex final 7: test-first with a specialist; once tests finish, the builder's wait names the specialist.
    $consultRoute.workOrder = 'test-first'
    $seen = RouteRun 'route-consult' $consultRoute 0
    $k = @($seen | ForEach-Object { "$($_.kind):$($_.role)" })
    $second = @($seen | Where-Object { $_.kind -eq 'waiting' -and $_.role -eq 'builder' })
    if ($second.Count -ne 2 -or $second[1].text -notmatch 'specialist' -or [array]::LastIndexOf($k,'waiting:builder') -lt [array]::IndexOf($k,'done:tester')) { throw "Builder wait not updated after tests: $($k -join ',')" }
    # Codex final 7: a STOP closes every role that was working or waiting, before the end event.
    $seen = RouteRun 'route-consult' ([ordered]@{graph='standard';workOrder='build-first';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}) 1
    $stops = @($seen | Where-Object { $_.kind -eq 'done' -and $_.status -eq 'STOP' } | ForEach-Object { $_.role })
    if ((($stops | Sort-Object) -join ',') -ne 'builder,tester' -or $seen[-1].kind -ne 'end' -or $seen[-1].status -ne 'STOP') { throw "Stopped roles not closed: $(($seen | ForEach-Object { "$($_.kind):$($_.role):$($_.status)" }) -join ',')" }
    # Live smoke run D: a STOP line is kept with only its unsafe pieces hidden, never withheld whole.
    $stopLog = [IO.File]::ReadAllText("$project\.vibe-loop\sessions\$liveId\log.md")
    if ($stopLog -notmatch '\[failed\] Stopped: builder needs a decision' -or $stopLog -match 'Entry withheld') { throw "STOP line withheld or missing from the session log: $stopLog" }
    # R9 / A9: engine claude passes each header's model; every role event names its model and process.
    Copy-Item -LiteralPath "$fixture\codex.exe" -Destination "$fixture\claude.exe"
    $env:VIBE_ARGS_LOG = "$fixture\args.log"
    $seen = RouteRun 'route-consult' $consultRoute 0 'claude'
    $env:VIBE_ARGS_LOG = $null
    $argsLog = [IO.File]::ReadAllText("$fixture\args.log")
    foreach ($pair in @('investigator','sonnet'),@('specialist','sonnet'),@('builder','opus'),@('tester','opus'),@('reviewer','opus')) {
        $events = @($seen | Where-Object { $_.kind -in 'working','done' -and $_.role -eq $pair[0] })
        if (!$events.Count -or @($events | Where-Object { $_.model -ne $pair[1] -or $_.process -ne 'worker' }).Count -or
            $argsLog -notmatch "c-$($pair[0])\.txt .*--model $($pair[1])") { throw "Model not passed or labelled for $($pair[0])" }
    }
    $codexEvents = @($seen | Where-Object { $_.role -eq 'codex-review' })
    if (($codexEvents | ForEach-Object { "$($_.kind):$($_.status):$($_.process)" }) -join ',' -ne 'working::review,done:pass:review' -or $seen[-1].codexReview.status -ne 'pass') { throw 'Codex review events missing' }
    # Live Claude-engine evidence: claude prints stream-json (one event per line); the answer is the last result, and models, tokens and cost reach the done event and the process log.
    $builderDone = @($seen | Where-Object { $_.kind -eq 'done' -and $_.role -eq 'builder' })[0]
    if ($builderDone.modelUsed -ne 'claude-opus' -or $builderDone.tokensIn -ne 125 -or $builderDone.tokensOut -ne 7 -or $builderDone.costUsd -ne 0.01) { throw "Claude usage not on the done event: $($builderDone | ConvertTo-Json -Compress)" }
    $claudeRecord = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    $builderLog = Get-Content (Get-ChildItem "$($claudeRecord.evidence)\*-builder.process.json")[0].FullName -Raw | ConvertFrom-Json
    if ($builderLog.usage.modelUsed -ne 'claude-opus' -or $builderLog.usage.tokensIn -ne 125 -or (Get-Content "$project\src\settings.py" -Raw) -notmatch '# fixture') { throw 'Claude JSON answer or usage not recorded' }
    # Codex calls keep their process log and the "tokens used" count.
    $codexLog = @(Get-ChildItem "$($claudeRecord.evidence)\*-codex-review-*.process.json")
    if ($codexLog.Count -ne 1 -or ((Get-Content $codexLog[0].FullName -Raw | ConvertFrom-Json).usage.tokens -ne 1234) -or $codexEvents[1].tokens -ne 1234) { throw 'Codex process log or token count missing' }
    foreach ($shape in 'text','error') {
        $env:VIBE_CLAUDE_JSON = $shape; $env:VIBE_FIXTURE = 'pass'
        $plainRoute = [ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}
        [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($plainRoute | ConvertTo-Json -Compress))
        $shownCase = [ordered]@{kind='proposal';revision=3;task='fixture';text='1. x';planHash=(Get-FileHash -LiteralPath $planFile).Hash;checksHash=$checksHash}
        foreach ($key in $plainRoute.Keys) { $shownCase[$key] = $plainRoute[$key] }
        $output = "$(ApprovedRun $shownCase 'claude')"
        $env:VIBE_CLAUDE_JSON = $null
        $expect = if ($shape -eq 'text') { 'printed no Claude JSON result' } else { 'reported an error: Credit balance too low' }
        if ($LASTEXITCODE -ne 1 -or $output -notmatch [regex]::Escape($expect)) { throw "Claude $shape answer not refused: $output" }
    }
    # A10: the AMBITION line binds at approval, reaches only the reviewer, and a tampered event is refused.
    function AmbitionRun($mode,$planAmbition,$shownAmbition,$code) {
        $env:VIBE_FIXTURE = $mode
        $route = [ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}
        [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($route | ConvertTo-Json -Compress) + "`nAMBITION: $planAmbition")
        $shownCase = [ordered]@{kind='proposal';revision=3;task='fixture';text='1. x';planHash=(Get-FileHash -LiteralPath $planFile).Hash;checksHash=$checksHash}
        foreach ($key in $route.Keys) { $shownCase[$key] = $route[$key] }
        if ($shownAmbition) { $shownCase.ambition = $shownAmbition | ConvertFrom-Json }
        $output = ApprovedRun $shownCase
        if ($LASTEXITCODE -ne $code) { throw "Ambition $mode run exited $LASTEXITCODE, expected ${code}: $output" }
        return $output
    }
    $target = '{"lenses":["depth"],"target":"Zero lost retries","check":"suite"}'
    [void](AmbitionRun 'ambition' $target $target 0)
    # Codex ambition review 873: a missed target goes back to the builder; a missing TARGET line is a protocol STOP.
    $env:VIBE_TARGET_MISS = '1'
    [void](AmbitionRun 'ambition' $target $target 0)
    $env:VIBE_TARGET_MISS = $null
    $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
    if (($record.roleCalls -join ',') -ne 'builder,tester,reviewer,builder,reviewer') { throw "Missed target not revised: $($record.roleCalls -join ',')" }
    # Live smoke run A: a TARGET line after NOTES is accepted.
    $env:VIBE_TARGET_AFTER_NOTES = '1'
    [void](AmbitionRun 'ambition' $target $target 0)
    # Live smoke run B: the same with two trailing spaces on every reviewer and Codex line (EVIDENCE, TARGET, VERDICT).
    $env:VIBE_TRAILING = '1'
    [void](AmbitionRun 'ambition' $target $target 0)
    $env:VIBE_TRAILING = $null
    $env:VIBE_TARGET_AFTER_NOTES = $null
    if ((AmbitionRun 'pass' $target $target 1) -notmatch 'review/target-line') { throw 'Missing TARGET line accepted' }
    # Live Claude run E: explanation lines before NOTES (citing path:line in backticks) are notes on a PASS; on a FAIL the review still stops.
    $env:VIBE_REVIEW_TRACE = 'pass'
    [void](AmbitionRun 'pass' '{}' '{}' 0)
    $traceLog = [IO.File]::ReadAllText("$project\.vibe-loop\sessions\$liveId\log.md")
    if ($traceLog -notmatch 'Reviewer wrote 4 explanation lines before NOTES; treated as notes\.') { throw "Explanation lines not logged as notes: $traceLog" }
    $env:VIBE_REVIEW_TRACE = 'fail'
    if ((AmbitionRun 'pass' '{}' '{}' 1) -notmatch 'review/unrecognised-lines') { throw 'Reviewer trace accepted on a FAIL' }
    $env:VIBE_REVIEW_TRACE = $null
    # Codex owner-review finding: the runner itself refuses an OWNERFIX line that differs from the approved event.
    $fixLine = '{"feedback":"Too wide.","passed":["checks","reviewer"],"lesson":"Check widths.","category":"layout","check":null,"noCheckReason":"Only a person can see it."}'
    $route = [ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}
    [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($route | ConvertTo-Json -Compress) + "`nAMBITION: {}`nOWNERFIX: $fixLine")
    $shownFix = [ordered]@{kind='proposal';revision=3;task='fixture';text='1. x';planHash=(Get-FileHash -LiteralPath $planFile).Hash;checksHash=(Get-FileHash -LiteralPath $cfgFile).Hash}
    foreach ($key in $route.Keys) { $shownFix[$key] = $route[$key] }
    $shownFix.ownerFix = ($fixLine -replace 'Check widths','Check heights') | ConvertFrom-Json
    if ((ApprovedRun $shownFix) -notmatch 'ownerFix differs from the displayed proposal') { throw 'OWNERFIX mismatch ran' }
    # R13 / A13: a MODE line that differs from the displayed proposal is refused.
    [IO.File]::WriteAllText($planFile,"1. x`nROUTE: " + ($route | ConvertTo-Json -Compress) + "`nAMBITION: {}`nMODE: review-first")
    $shownFix.Remove('ownerFix'); $shownFix.planHash = (Get-FileHash -LiteralPath $planFile).Hash
    if ((ApprovedRun $shownFix) -notmatch 'mode differs from the displayed proposal') { throw 'Mode mismatch ran' }
    # Codex owner-review finding: an approval is bound to the project and engine its session was opened for.
    [IO.File]::WriteAllText("$live\session.json",(@{project='C:\some\other\project';engine='codex'} | ConvertTo-Json))
    if ((AmbitionRun 'pass' '{}' $null 1) -notmatch 'belongs to another project or engine') { throw 'Approval for another project ran' }
    [IO.File]::Delete("$live\session.json")
    # Codex ambition review 701: a one-item list is not an object.
    if ((AmbitionRun 'pass' "[$target]" "[$target]" 1) -notmatch 'not an object') { throw 'Ambition list accepted as an object' }
    [void](AmbitionRun 'plain-review' '{}' $null 0)
    [void](AmbitionRun 'plain-review' '{"lenses":["altitude"],"ladder":["Do this"]}' '{"lenses":["altitude"],"ladder":["Do this"]}' 0)
    if ((AmbitionRun 'pass' $target '{"lenses":["depth"],"target":"Some lost retries","check":"suite"}' 1) -notmatch 'ambition differs from the displayed proposal') { throw 'Tampered ambition ran' }
    if ((AmbitionRun 'pass' $target $null 1) -notmatch 'ambition differs') { throw 'Ambition missing from the event ran' }
    # A run that cannot take the project lock must not cite or overwrite the running run's evidence.
    $runRecord = [IO.File]::ReadAllText("$project\.vibe-loop\run.json")
    $hold = [IO.File]::Open("$project\.vibe-loop\run.lock",'OpenOrCreate','ReadWrite','None')
    try { $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$kit\codex\run.ps1" -Project $project -Task fixture | Out-String }
    finally { $hold.Dispose() }
    if ($LASTEXITCODE -ne 1 -or $output -notmatch 'Another run is using this project' -or $output -match 'run\.json' -or
        [IO.File]::ReadAllText("$project\.vibe-loop\run.json") -ne $runRecord) { throw "Lock contention misreported: $output" }
    foreach ($mode in 'route-consult','route-zero','route-invalid') {
        $env:VIBE_FIXTURE = $mode
        $limit = if ($mode -eq 'route-zero') { 0 } else { 1 }
        $cfg | Add-Member -NotePropertyName maxSpecialistCalls -NotePropertyValue $limit -Force
        [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
        if ($mode -eq 'route-invalid') {
            RunFixture 'STOP' 1
            $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
            if (($record.roleCalls -join ',') -ne 'planner') { throw 'Unsupported route launched additional workers' }
            continue
        }
        RunFixture 'PASS\.' 0
        $record = Get-Content "$project\.vibe-loop\run.json" -Raw | ConvertFrom-Json
        $specialists = @($record.roleCalls | Where-Object { $_ -eq 'specialist' }).Count
        if ($specialists -ne $limit -or $record.routing.graph -ne 'investigate-first' -or
            $record.routing.specialistCalls -ne $limit -or $record.roleCalls -notcontains 'investigator') {
            throw "Incorrect adaptive routing report for $mode"
        }
    }
    $cfg.maxSpecialistCalls = 2
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'SETUP NEEDED.*maxSpecialistCalls' 2
    $cfg.maxSpecialistCalls = 1
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    # Earlier Codex cases file proposed rows; start the cap test from none.
    $lessonsPath = "$project\.vibe-loop\lessons.md"
    [IO.File]::WriteAllText($lessonsPath,((@([IO.File]::ReadAllLines($lessonsPath)) | Where-Object { $_ -notmatch '\| proposed \|' }) -join "`r`n") + "`r`n")
    $env:VIBE_FIXTURE = 'proposal'
    # Live Claude run L: identical text is filed once, so each run proposes a new sentinel; the fallback text is filed only the first time.
    foreach ($n in 1..10) {
        $env:VIBE_PROPOSAL_N = " $n"
        $expected = if ($n -eq 10) { 'Memory full for proposed' } else { 'Added proposed' }
        RunFixture $expected 0
    }
    $env:VIBE_PROPOSAL_N = ' 1'
    RunFixture 'Already in project lessons as L-\d+ \(proposed\)\. Proposal sentinel for planner filtering 1\.' 0
    $env:VIBE_PROPOSAL_N = $null
    $memory = Get-Content "$project\.vibe-loop\lessons.md" -Raw
    if ([regex]::Matches($memory,'\| proposed \|').Count -ne 10 -or
        $memory -match 'password|third item' -or $memory -notmatch 'Review the rule proposed in the recorded review') {
        throw 'Proposal cap, fallback or per-run limit failed'
    }
    # R7 / A7-A8: a "Global: " proposal goes to the global store unless it names this project; the planner reads approved notes.
    $lessonsFile = "$project\.vibe-loop\lessons.md"
    [IO.File]::WriteAllText($lessonsFile,((@([IO.File]::ReadAllLines($lessonsFile)) | Where-Object { $_ -notmatch '\| proposed \|' }) -join "`r`n") + "`r`n")
    $env:VIBE_FIXTURE = 'global'
    RunFixture '(?s)Proposed global note G-001\. Windows PowerShell.*Added proposed L-\d+\. Keep settings\.py short\.' 0
    $notesFile = "$fixture\home\notes.md"
    if ([IO.File]::ReadAllText($notesFile) -notmatch '\| G-001 \| proposed \|.*console code page' -or [IO.File]::ReadAllText($notesFile) -match 'settings\.py' -or
        [IO.File]::ReadAllText($lessonsFile) -notmatch '\| proposed \|.*Keep settings\.py short') { throw 'Global and project notes not routed' }
    & node "$kit\notes.cjs" approve G-001 | Out-Null
    $env:VIBE_FIXTURE = 'pass'
    RunFixture 'PASS\.' 0
    if ((Get-Content "$project\.vibe-loop\run.json" -Raw) -notmatch 'GLOBAL NOTES SEEN') { throw 'Planner did not receive approved global notes' }
    # A8: the same filing in an approved run emits one note event per row, with its scope and ID.
    $checksHash = (Get-FileHash -LiteralPath $cfgFile).Hash
    $seen = RouteRun 'global' ([ordered]@{graph='standard';workOrder='parallel';allowSpecialist=$false;reason='r';builder='b';tester='t';reviewer='v'}) 0
    $noteEvents = @($seen | Where-Object kind -eq 'note' | ForEach-Object { "$($_.scope):$($_.id -replace '\d+$','n'):$($_.state)" })
    if (($noteEvents -join ',') -ne 'global:G-n:approved,project:L-n:proposed') { throw "Note events wrong: $($noteEvents -join ',')" }
    $env:VIBE_FIXTURE = 'tamper'
    RunFixture 'Unexpected project change' 1
    $env:VIBE_FIXTURE = 'timeout'
    $cfg.minutesPerCall = 0.1
    $cfg.checks[0].exe = "$fixture\codex.exe"
    $cfg.checks[0].args = @('spawn')
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    RunFixture 'Time limit reached in suite' 1
    $orphan = [int][IO.File]::ReadAllText("$project\orphan.pid")
    if (Get-Process -Id $orphan -ErrorAction SilentlyContinue) { throw "Descendant $orphan survived timeout" }
    # Killing the runner itself (closed host, TerminateProcess) must not leave check descendants running.
    [IO.File]::Delete("$project\orphan.pid")
    $cfg.minutesPerCall = 2
    [IO.File]::WriteAllText($cfgFile,($cfg | ConvertTo-Json -Depth 5))
    $runner = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Project "{1}" -Task fixture' -f "$kit\codex\run.ps1",$project)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $orphan = 0
    while (!$orphan) {
        if ($runner.HasExited -or $watch.Elapsed.TotalSeconds -gt 90) { throw 'Runner did not reach the check.' }
        try { $orphan = [int][IO.File]::ReadAllText("$project\orphan.pid") } catch { Start-Sleep -Milliseconds 100 }
    }
    Stop-Process -Id $runner.Id -Force
    $runner.WaitForExit()
    Start-Sleep -Milliseconds 500
    if (Get-Process -Id $orphan -ErrorAction SilentlyContinue) { Stop-Process -Id $orphan -Force; throw "Descendant $orphan survived runner termination" }
} finally {
    $env:VIBE_FIXTURE = $originalFixture
    $env:VIBE_LOOP_HOME = $originalHome
    $env:PATH = $originalPath
    if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($fixture)) -ne $temp.TrimEnd('\')) { throw 'Invalid cleanup path' }
    Remove-Item -LiteralPath $fixture -Recurse -Force
}
Write-Output 'PASS: routing, test protection, review lessons, sanitisation, proposal limits and planner filtering, worker guard, review protocol STOP, timeout and runner-kill fixtures passed.'
