# Session mode (specs/session-agents/contract.md): a whole run driven only through loop.ps1 actions, as an orchestrator
# chat and its agent sessions would. Fakes: codex.exe (answers from a queue), the agent sessions (their kit commands are
# run here with CLAUDE_CODE_* set as a real session would have them) and their transcripts. The checks (node --test)
# and the learned-test proof are real.
$ErrorActionPreference = 'Stop'
$kit = Split-Path $PSScriptRoot
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture = Join-Path $temp ('vibe-session-' + [guid]::NewGuid().ToString('N'))
$names = 'PATH','VIBE_LOOP_HOME','VIBE_LOOP_VIEWER','VIBE_LOOP_NOTIFY_LOG','VIBE_FAKE_CODEX','VIBE_LOOP_CLAUDE_PROJECTS','CLAUDE_CODE_SESSION_ID','CLAUDE_CODE_HOST_SESSION_ID','CODEX_COMPANION_TRANSCRIPT_PATH','VIBE_LOOP_CODEX_REVIEW','VIBE_LOOP_USER_HOME'
$saved = @{}; foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$sessions = @()
$failures = @()
function Check([bool]$ok,[string]$what) { if ($ok) { Write-Output "ok   $what" } else { Write-Output "FAIL $what"; if ($r) { Write-Output ('     last output: ' + ($r.out -replace '\s+',' ').Trim()) }; $script:failures += $what } }
try {
    [void][IO.Directory]::CreateDirectory("$fixture/fake/queue")
    $env:VIBE_LOOP_HOME = "$fixture/home"; $env:VIBE_LOOP_VIEWER = 'none'; $env:VIBE_LOOP_NOTIFY_LOG = "$fixture/notify.log"
    $env:VIBE_FAKE_CODEX = "$fixture/fake"; $env:VIBE_LOOP_CLAUDE_PROJECTS = "$fixture/claude-projects"
    $env:CODEX_COMPANION_TRANSCRIPT_PATH = ''
    # Skills the kit finds installed (backlog 14): only ponytail, as a user skill, and pstack, as an enabled plugin.
    $env:VIBE_LOOP_USER_HOME = "$fixture/userhome"
    [void][IO.Directory]::CreateDirectory("$fixture/userhome/.claude/skills/ponytail"); [IO.File]::WriteAllText("$fixture/userhome/.claude/skills/ponytail/SKILL.md",'---')
    [IO.File]::WriteAllText("$fixture/userhome/.claude/settings.json",'{"enabledPlugins":{"pstack@cursor-plugins":true,"ecc@ecc":false}}')
    # The fake reviewer: codex writes its answer to the -o file; claude (no -o) prints it. Windows gets an .exe, other
    # systems a shell script with the same behaviour.
    $isWin = [Environment]::OSVersion.Platform -eq 'Win32NT'
    $shell = (Get-Process -Id $PID).Path
    [void][IO.Directory]::CreateDirectory("$fixture/claude-only")
    function FakeExe([string]$file,[string]$csharp,[string]$sh) {
        # PowerShell 7 cannot build a console program with Add-Type; Windows PowerShell can.
        if ($isWin -and $PSVersionTable.PSEdition -eq 'Desktop') { Add-Type -OutputAssembly "$file.exe" -OutputType ConsoleApplication -TypeDefinition $csharp }
        elseif ($isWin) { & powershell.exe -NoProfile -Command { param($f,$c) Add-Type -OutputAssembly "$f.exe" -OutputType ConsoleApplication -TypeDefinition $c } -args $file,$csharp | Out-Null }
        else { [IO.File]::WriteAllText($file,$sh.Replace("`r`n","`n")); & chmod +x $file }
    }
    $fakeCs = @'
using System;
using System.IO;
class FakeCodex {
    static void Main(string[] args) {
        string prompt = Console.In.ReadToEnd();
        int o = Array.IndexOf(args, "-o");
        string dir = Environment.GetEnvironmentVariable("VIBE_FAKE_CODEX");
        Directory.CreateDirectory(Path.Combine(dir, "prompts"));
        int n = Directory.GetFiles(Path.Combine(dir, "prompts")).Length;
        File.WriteAllText(Path.Combine(dir, "prompts", (n + 1).ToString("D3") + ".txt"), prompt);
        string[] queue = Directory.GetFiles(Path.Combine(dir, "queue"));
        Array.Sort(queue);
        string reply = "VERDICT: PASS";
        if (queue.Length > 0) { reply = File.ReadAllText(queue[0]); File.Delete(queue[0]); }
        if (o >= 0) { File.WriteAllText(args[o + 1], reply); } else { Console.Out.Write(reply); }
    }
}
'@
    $fakeSh = @'
#!/bin/sh
out=''
while [ $# -gt 0 ]; do if [ "$1" = "-o" ]; then out="$2"; fi; shift; done
dir="$VIBE_FAKE_CODEX"; mkdir -p "$dir/prompts"
n=$(ls "$dir/prompts" | wc -l)
cat > "$dir/prompts/$(printf '%03d' $((n + 1))).txt"
first=$(ls "$dir/queue" | sort | head -n 1)
if [ -n "$first" ]; then reply="$dir/queue/$first"; else reply="$dir/pass.txt"; printf 'VERDICT: PASS' > "$reply"; fi
if [ -n "$out" ]; then cat "$reply" > "$out"; else cat "$reply"; fi
if [ -n "$first" ]; then rm "$reply"; fi
'@
    FakeExe "$fixture/codex" $fakeCs $fakeSh
    FakeExe "$fixture/claude-only/claude" $fakeCs $fakeSh
    $env:PATH = "$fixture$([IO.Path]::PathSeparator)$($saved.PATH)"
    function Queue([string]$reply) { $n = @([IO.Directory]::GetFiles("$fixture/fake/queue")).Count; [IO.File]::WriteAllText("$fixture/fake/queue/$('{0:D3}' -f ($n + 1)).txt",$reply) }
    function Loop([string]$project,[string[]]$argv) {
        $ErrorActionPreference = 'Continue'
        $out = & $shell -NoProfile -ExecutionPolicy Bypass -File "$kit/loop.ps1" -Project $project -Engine $script:engine -NoBrowser @argv 2>&1 | Out-String
        # PowerShell 7 wraps an error message over "     | " lines at the console width; join them back.
        $out = $out -replace '\r?\n\s{4,}\| ?',' '
        return @{out=$out;code=$LASTEXITCODE}
    }
    # A fake transcript for an agent session: its own model on every turn and N Sonnet subagent calls.
    function Transcript([string]$id,[int]$sonnet,[string]$model='claude-opus-5-5',[int]$failed=0) {
        $dirT = "$fixture/claude-projects/C--fake-project"; [void][IO.Directory]::CreateDirectory($dirT)
        $lines = @("{`"type`":`"assistant`",`"sessionId`":`"$id`",`"message`":{`"model`":`"$model`",`"content`":[{`"type`":`"text`",`"text`":`"Reading the brief.`"}]}}")
        for ($i = 1; $i -le $sonnet; $i++) {
            $lines += "{`"type`":`"assistant`",`"message`":{`"model`":`"$model`",`"content`":[{`"type`":`"tool_use`",`"name`":`"Agent`",`"id`":`"$id-t$i`",`"input`":{`"model`":`"sonnet`",`"description`":`"map`"}}]}}"
            $lines += "{`"type`":`"user`",`"message`":{`"content`":[{`"type`":`"tool_result`",`"tool_use_id`":`"$id-t$i`"}]},`"toolUseResult`":{`"resolvedModel`":`"claude-sonnet-5-5`"}}"
        }
        for ($i = 1; $i -le $failed; $i++) {
            $lines += "{`"type`":`"assistant`",`"message`":{`"model`":`"$model`",`"content`":[{`"type`":`"tool_use`",`"name`":`"Agent`",`"id`":`"$id-f$i`",`"input`":{`"model`":`"sonnet`",`"description`":`"map`"}}]}}"
            $lines += "{`"type`":`"user`",`"message`":{`"content`":[{`"type`":`"tool_result`",`"tool_use_id`":`"$id-f$i`",`"is_error`":true,`"content`":`"Could not start agent`"}]}}"
        }
        [IO.File]::WriteAllLines("$dirT/$id.jsonl",$lines)
    }
    # An agent session runs its kit commands with its own ids in the environment.
    function Agent([string]$project,[string]$session,[string]$claudeId,[string]$hostId,[string[]]$argv) {
        $env:CLAUDE_CODE_SESSION_ID = $claudeId; $env:CLAUDE_CODE_HOST_SESSION_ID = $hostId
        try { return (Loop $project (@('-Session',$session) + $argv)) } finally { $env:CLAUDE_CODE_SESSION_ID = ''; $env:CLAUDE_CODE_HOST_SESSION_ID = '' }
    }
    function Json([string]$text) { $start = $text.IndexOf('{'); return ($text.Substring($start) | ConvertFrom-Json) }
    function Next([string]$project,[string]$session) { $r = Loop $project @('-Action','Next','-Session',$session); return Json $r.out }
    function Report([string]$project,[string]$session,[string]$node,[string]$text,[switch]$NoCheckLine) { if (!$NoCheckLine) { $text += "`nCHECK: node --test -> exit 0" }; if ($text -notmatch 'SKILLS:') { $text += "`nSKILLS: ponytail; skipped: graphify: not installed" }; $f = "$project/.vibe-loop/sessions/$session/r$script:rev/reports/$node.md"; [void][IO.Directory]::CreateDirectory((Split-Path $f)); [IO.File]::WriteAllText($f,$text) }

    # ---------------- Run 1: a custom graph with an extra agent kind -----------------------------------------------
    $p1 = "$fixture/run1"
    $script:engine = 'claude'   # the desktop host; every command line in the brief must carry it
    $script:rev = 2             # run 1 is approved as revision 2 (revision 1 is refused for a changed graph)
    & "$PSScriptRoot/make-trial.ps1" -Path $p1 | Out-Null
    $cfg1 = Get-Content -Raw "$p1/.vibe-loop/checks.json" | ConvertFrom-Json; $cfg1.maxRounds = 5; $cfg1 | Add-Member -NotePropertyName repairPasses -NotePropertyValue 5 -Force
    [IO.File]::WriteAllText("$p1/.vibe-loop/checks.json",($cfg1 | ConvertTo-Json -Depth 6))
    [void][IO.Directory]::CreateDirectory("$p1/assets")
    [IO.File]::WriteAllText("$p1/assets/theme.css",'body { color: black; }')
    $graph = [ordered]@{id='cart-with-theme';label='Cart with a theme designer';reason='No default has a visual design step; the request needs a theme file.';nodes=@(
        [ordered]@{id='designer';kind='visual-design';label='Visual designer';job='Make the theme colour tokens in assets/theme.css.';paths=@('assets');helpers=1;review=$true;risk='test fixture';after=@()},
        [ordered]@{id='builder';kind='builder';label='Builder';job='Fix total() and add applyDiscount in src/cart.js.';paths=@('src','test/discount.test.js');helpers=0;review=$true;risk='test fixture';after=@('designer')},
        [ordered]@{id='tester';kind='tester';label='Tester';job='Write the cart tests.';paths=@('test/cart.test.js');helpers=0;review=$true;risk='test fixture';after=@()});reviewer=[ordered]@{job='Judge the whole change.'}}
    $overlap = $graph | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $overlap.nodes[1].paths = @('src','assets/icons')
    [IO.File]::WriteAllText("$fixture/overlap.json",($overlap | ConvertTo-Json -Depth 6))
    $r = Loop $p1 @('-Action','SaveGraph','-GraphFile',"$fixture/overlap.json")
    Check ($r.out -match 'both own') 'SaveGraph refuses two nodes owning the same path'
    foreach ($taken in 'standard','bug-repro-regression') {
        $named = $graph | ConvertTo-Json -Depth 6 | ConvertFrom-Json; $named.id = $taken
        [IO.File]::WriteAllText("$fixture/named.json",($named | ConvertTo-Json -Depth 6))
        $r = Loop $p1 @('-Action','SaveGraph','-GraphFile',"$fixture/named.json")
        Check ($r.out -match 'Give the custom graph its own id') "SaveGraph refuses the taken name $taken (F14)"
    }
    [IO.File]::WriteAllText("$fixture/graph.json",($graph | ConvertTo-Json -Depth 6))
    $r = Loop $p1 @('-Action','SaveGraph','-GraphFile',"$fixture/graph.json")
    Check ($r.out -match 'Saved: .*[\\/]\.vibe-loop[\\/]graphs[\\/]cart-with-theme\.json' -and (Test-Path "$p1/.vibe-loop/graphs/cart-with-theme.json")) 'SaveGraph writes the custom graph into the project'

    $proposal = "$fixture/p1.json"
    [IO.File]::WriteAllText($proposal,([ordered]@{run='session';skills=[ordered]@{ponytail='use';specKit='skip: a three-file fix needs no spec';graphify='skip: not installed';others=@('caveman: use')};task='Fix the cart and add a theme';criteria='1. total() of an empty cart is 0. 2. applyDiscount works. Prove with the suite.';reason='Custom graph: needs a designer';graph='cart-with-theme';size='small'} | ConvertTo-Json))
    $r = Loop $p1 @('-Action','Propose','-ProposalFile',$proposal)
    $s1 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s1
    Check ($r.out -match 'session mode, graph cart-with-theme: Visual designer, Builder, Tester') 'Propose in session mode names the custom graph and its agents'
    $plan = [IO.File]::ReadAllText("$temp/vibe-graph-$s1/plan-1.txt")
    Check ($plan -match '(?m)^RUN: session' -and $plan -match '"kind":"visual-design"') 'The graph is bound into the approved plan file'
    # Editing the saved graph after Propose is caught at Approve.
    [IO.File]::AppendAllText("$p1/.vibe-loop/graphs/cart-with-theme.json"," ")
    $r = Loop $p1 @('-Action','Approve','-Session',$s1,'-Revision','1')
    Check ($r.out -match 'Graph changed') 'Approve refuses a graph that changed after Propose'
    # D8 (a): a lesson chosen for one kind reaches only that kind's brief.
    [IO.File]::WriteAllText("$p1/.vibe-loop/lessons.md","| ID | State | Applies when | Observation and next check | Evidence | Revisit when |`n|---|---|---|---|---|---|`n| L-001 | approved | Cart work | Run the cart suite before NodeDone. | Run 1 | sign: rounds; kind: builder |`n")
    $withLesson = (Get-Content -Raw $proposal | ConvertFrom-Json); $withLesson | Add-Member lessonsUsed @('L-001:builder'); [IO.File]::WriteAllText($proposal,($withLesson | ConvertTo-Json -Depth 4))
    $r = Loop $p1 @('-Action','Propose','-Session',$s1,'-Revision','1','-ProposalFile',$proposal)
    $r = Agent $p1 $s1 'claude-orch' 'local_orch' @('-Action','Approve','-Revision','2')
    $first = Json $r.out
    $opened = @($first.actions | Where-Object { $_.do -eq 'open' })
    Check ($r.out -match 'session mode' -and $opened.Count -eq 4 -and @($opened | Where-Object { $_.node -eq 'reviewer' }).Count -eq 1) 'Approve opens every agent and the reviewer in one batch'
    Check (@($opened | Where-Object { $_.go }).node -join ',' -eq 'designer,tester') 'Only the nodes with nothing to wait for get go at once'
    $brief = [IO.File]::ReadAllText("$p1/.vibe-loop/sessions/$s1/r2/briefs/designer.md")
    Check ($brief -match "-Action Register -Project '.+run1' -Engine claude -Session $s1 -Node designer" -and $brief -match '-Action Review' -and $brief -match 'Sonnet helper' -and $brief -match 'builder \(src') 'The kit writes a complete brief with ready-to-run commands'
    $customFirst = @(Get-Content "$kit/roles/custom.md" | Where-Object { $_.Trim() })[0]
    Check ($brief -match '## How you work' -and $brief.Contains($customFirst)) 'A custom kind''s brief carries the lead and custom role text'
    $bbrief = [IO.File]::ReadAllText("$p1/.vibe-loop/sessions/$s1/r2/briefs/builder.md")
    Check ($bbrief -match "wait for the kit's go message \(when designer is done\)") 'A node that must wait is told so in its brief'
    Check ($bbrief -match '- L-001: Run the cart suite before NodeDone\.' -and $brief -notmatch 'L-001') 'A lesson chosen for the builder reaches only the builder brief (D8 a)'
    # Lean loop D5: a brief stays near 4,000 characters beside the owner's task and criteria.
    # Machine paths (the kit and the project folder) are not counted: 3,830 here is 4,500 on the original Windows paths.
    $plain = $bbrief.Replace($kit,'KIT').Replace([IO.Path]::GetFullPath($p1),'PROJECT')
    $fixedPart = $plain.Length - '## Lessons from earlier runs - L-001: Run the cart suite before NodeDone.'.Length - 'Fix the cart and add a theme'.Length - '1. total() of an empty cart is 0. 2. applyDiscount works. Prove with the suite.'.Length
    Write-Output "     builder brief: $($bbrief.Length) characters, $fixedPart without the task and criteria"
    Check ($fixedPart -le 3830) 'A brief is short (lean D5)'
    $n = Next $p1 $s1
    Check (!@($n.actions | Where-Object { $_.do -eq 'open' }).Count) 'Later steps never open a session'

    Transcript 'claude-designer' 1; Transcript 'claude-builder' 1; Transcript 'claude-tester' 0; Transcript 'claude-reviewer' 0
    $r = Agent $p1 $s1 'claude-orch' 'local_orch' @('-Action','Register','-Node','designer','-Name','VL designer')
    Check ($r.out -match "orchestrator's own session") 'The orchestrator cannot register itself as an agent (F2)'
    $r = Agent $p1 $s1 '' '' @('-Action','Register','-Node','designer','-Name','VL designer')
    Check ($r.out -match 'no Claude Code session id') 'Register needs a session id (F2)'
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Register','-Node','designer','-Name','VL designer')
    Check ($r.out -match 'Registered designer') 'An agent session registers itself'
    $r = Agent $p1 $s1 'claude-other' 'local_other' @('-Action','Register','-Node','designer','-Name','VL designer 2')
    Check ($r.out -match 'same session') 'A second session cannot take over a node (fix rounds go to the same session)'
    foreach ($a in @(@('builder','claude-builder','local_builder'),@('tester','claude-tester','local_tester'),@('reviewer','claude-reviewer','local_reviewer'))) {
        $r = Agent $p1 $s1 $a[1] $a[2] @('-Action','Register','-Node',$a[0],'-Name',"VL $($a[0])")
    }
    $r = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','Helper','-Node','builder','-Helper','h0','-State','started','-Text','Too early')
    Check ($r.out -match "Wait for the kit's go message") 'A waiting node cannot start before its go message'
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Register','-Node','tester','-Name','VL tester')
    Check ($r.out -match 'already registered as designer') 'One session cannot register two nodes'
    $r = Agent $p1 $s1 'claude-other' 'local_other' @('-Action','Helper','-Node','designer','-Helper','x','-State','none','-Text','Not mine')
    Check ($r.out -match 'Only the session registered for designer') 'Another session cannot record work for a node'
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Helper','-Node','designer','-Helper','h1','-State','started','-Text','Map the colours used in src')
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Helper','-Node','designer','-Helper','h1','-State','finished','-Text','Found two colours')
    Report $p1 $s1 'designer' "Theme made.`nNOCHECK: a CSS file has no test runner here`nSKILLS: ponytail; skipped: graphify: not installed"
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','NodeDone','-Node','designer')
    Check ($r.out -match 'No Codex review record') 'NodeDone is refused without the kit-run review'
    [IO.File]::WriteAllText("$p1/assets/theme.css","body { color: black; } /* TODO later */")
    Queue "FINDING: assets/theme.css:1 - criterion 1: leaves a TODO in shipped CSS`nBAN: TODO later :: Do not ship TODO notes.`nVERDICT: REVISE"
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Review','-Node','designer')
    Check ($r.out -match 'revise' -and $r.out -match 'FINDING: assets/theme.css:1') 'Review runs Codex and returns its findings to the agent'
    $rec = Get-Content -Raw "$p1/.vibe-loop/sessions/$s1/r2/reviews/designer-r1-1.json" | ConvertFrom-Json
    Check ($rec.process.pid -gt 0 -and $rec.process.exe -like '*codex*' -and $rec.reviewer -eq 'codex' -and $rec.process.outSha256) 'The review record holds process evidence'
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','NodeDone','-Node','designer')
    Check ($r.out -match 'Fix them and run Review again') 'NodeDone is refused while findings are open'
    [IO.File]::WriteAllText("$p1/assets/theme.css",'body { color: black; }')
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Review','-Node','designer')
    [IO.File]::WriteAllText("$p1/assets/theme.css",'body { color: black; } /* changed after review */')
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','NodeDone','-Node','designer','-Text','Theme ready')
    Check ($r.out -match 'changed after your last review') 'A passing review counts only for the files it read'
    [IO.File]::WriteAllText("$p1/assets/theme.css",'body { color: black; }')
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Review','-Node','designer')
    $r = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','NodeDone','-Node','designer','-Text','Theme ready')
    Check ($r.out -match 'Done: designer') 'NodeDone passes after a passing review'
    $bans = Get-Content -Raw "$p1/.vibe-loop/bans.json" | ConvertFrom-Json
    Check (@($bans.bans | Where-Object { $_.pattern -eq 'TODO later' -and $_.state -eq 'on' }).Count -eq 1) 'A BAN from a review that matched before the fix and not after is adopted'
    Check ((Get-Content -Raw "$p1/.vibe-loop/review-gaps.md") -match 'designer-review') 'The review finding was filed as a review gap'

    $before = @(Get-Content "$temp/vibe-graph-$s1/events.jsonl").Count
    $r = Loop $p1 @('-Action','Wait','-Session',$s1,'-Seconds','20')
    Check ($r.out -match 'Something is ready' -and @(Get-Content "$temp/vibe-graph-$s1/events.jsonl").Count -eq $before) 'Wait returns when Next has work and records nothing (F9)'
    $n = Next $p1 $s1
    $go = @($n.actions | Where-Object { $_.node -eq 'builder' })
    Check ($go.Count -eq 1 -and $go[0].do -eq 'send' -and $go[0].go -and $go[0].session -eq 'VL builder') 'The follower gets a go message in its open session once its predecessor is done'
    $null = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','Helper','-Node','builder','-Helper','h1','-State','started','-Text','Find callers of total')
    $null = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','Helper','-Node','builder','-Helper','h1','-State','finished','-Text','One caller')
    $r = Agent $p1 $s1 'claude-tester' 'local_tester' @('-Action','Helper','-Node','tester','-State','none','-Text','One small test file; nothing to map')
    [IO.File]::WriteAllText("$p1/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
    foreach ($node in 'builder','tester') {
        Report $p1 $s1 $node "$node work done."
        if ($node -eq 'tester') {
            # REVISE with only notes: the kit asks once more; a second REVISE without a FINDING passes with the notes.
            Queue "NOTE: the empty-cart case could also be named`nVERDICT: REVISE"; Queue "NOTE: still only naming`nVERDICT: REVISE"
            $r = Agent $p1 $s1 'claude-tester' 'local_tester' @('-Action','Review','-Node','tester')
            $rr = Get-Content -Raw "$p1/.vibe-loop/sessions/$s1/r2/reviews/tester-r1-1.json" | ConvertFrom-Json
            Check ($r.out -match 'Review 1 of round 1: pass' -and @($rr.processes).Count -eq 2 -and @($rr.notes).Count -eq 2) 'REVISE without a FINDING is asked once more, then passes with its notes (repair)'
        } else {
            # The brief runs kit commands in-process (& loop.ps1 ...): a passing Review must leave exit code 0.
            $env:CLAUDE_CODE_SESSION_ID = 'claude-builder'; $env:CLAUDE_CODE_HOST_SESSION_ID = 'local_builder'
            $null = & $shell -NoProfile -ExecutionPolicy Bypass -Command "& '$kit/loop.ps1' -Action Review -Project '$p1' -Engine claude -Session $s1 -Node builder | Out-Null; exit `$LASTEXITCODE"
            $code = $LASTEXITCODE; $env:CLAUDE_CODE_SESSION_ID = ''; $env:CLAUDE_CODE_HOST_SESSION_ID = ''
            Check ($code -eq 0) "A passing Review run in-process (as the brief runs it) exits 0 (exit $code)"
        }
        $r = Agent $p1 $s1 "claude-$node" "local_$node" @('-Action','NodeDone','-Node',$node)
    }
    $n = Next $p1 $s1
    Check ($n.actions[0].do -eq 'checks') 'Next asks for the checks when every agent is done'
    [IO.File]::AppendAllText("$p1/test/cart.test.js","`n// edited after NodeDone")
    $r = Loop $p1 @('-Action','Checks','-Session',$s1)
    $n = Next $p1 $s1
    Check ($r.out -match 'Files changed after their review: tester' -and $n.actions[0].do -eq 'send' -and $n.actions[0].node -eq 'tester') 'An edit after NodeDone sends that node back to review before the checks (F4)'
    $null = Agent $p1 $s1 'claude-tester' 'local_tester' @('-Action','Review','-Node','tester')
    $null = Agent $p1 $s1 'claude-tester' 'local_tester' @('-Action','NodeDone','-Node','tester')
    $r = Loop $p1 @('-Action','Checks','-Session',$s1)
    Check ($r.out -match 'PASS') 'The kit runs the checks itself'
    $n = Next $p1 $s1
    Check ($n.actions[0].do -eq 'send' -and $n.actions[0].node -eq 'reviewer' -and $n.actions[0].go) 'The reviewer gets its go message after the checks pass'
    $null = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','Helper','-Node','reviewer','-State','none','-Text','Small change; read it whole')
    [IO.File]::WriteAllText("$fixture/verdict1.md","FINDING: src/cart.js:5 - applyDiscount is missing`nFINDING: assets/theme.css:1 - the colours have no names`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','fail','-TextFile',"$fixture/verdict1.md")
    Check ($r.out -match 'sent back to (builder, designer|designer, builder) for round 2') 'A reviewer fail loops back to the node that owns the path'
    $n = Next $p1 $s1
    Check (@($n.actions | Where-Object { $_.do -eq 'send' -and $_.node -eq 'designer' }).Count -eq 1 -and !@($n.actions | Where-Object { $_.do -eq 'checks' }).Count) 'Both nodes are reopened in one routing; the first gets its findings and no checks are offered (#10)'
    $null = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','Review','-Node','designer')
    $null = Agent $p1 $s1 'claude-designer' 'local_designer' @('-Action','NodeDone','-Node','designer')
    $n = Next $p1 $s1
    $send = @($n.actions | Where-Object { $_.node -eq 'builder' })[0]
    Check ($send.do -eq 'send' -and $send.session -eq 'VL builder' -and $send.hostId -eq 'local_builder' -and $send.file -match 'builder-r2\.md') 'The fix round goes to the same builder session with a findings file'
    # The builder adds a test that catches the finding, then fixes the code; the kit proves the test.
    [IO.File]::WriteAllText("$p1/test/discount.test.js","const test = require('node:test');`nconst assert = require('node:assert/strict');`nconst cart = require('../src/cart');`ntest('SAVE10 takes 10 percent off', () => { assert.equal(cart.applyDiscount(100, 'SAVE10'), 90); });`n")
    [IO.File]::AppendAllText("$p1/src/cart.js","function applyDiscount(t, code) { if (code === 'SAVE10') return t * 0.9; if (code === 'FREESHIP') return t; throw new Error('bad code'); }`nmodule.exports.applyDiscount = applyDiscount;`n")
    $r = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','NodeDone','-Node','builder','-Test','test/discount.test.js')
    Check ($r.out -match 'No Codex review record for builder in round 2') 'After a gate finding the node must pass a fresh review'
    $null = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','Review','-Node','builder')
    $r = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','NodeDone','-Node','builder','-Test','test/discount.test.js')
    Check ($r.out -match 'Learned test T-001 adopted') 'A test that fails before the fix and passes after it is adopted as a learned test'
    $null = Loop $p1 @('-Action','Checks','-Session',$s1)
    $n = Next $p1 $s1
    Check ($n.actions[0].do -eq 'send' -and $n.actions[0].session -eq 'VL reviewer') 'Round 2 goes back to the same reviewer session'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`nEVIDENCE: suite exit 0`nFINDING: src/cart.js:1 - a leftover`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    Check ($r.out -match 'cannot hold FINDING') 'A pass verdict with findings is refused'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`nSKIPPED: the discount test`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    Check ($r.out -match 'A pass cannot skip') 'A pass verdict with SKIPPED lines is refused (F6)'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    Check ($r.out -match 'A pass needs at least one line .EVIDENCE') 'A pass verdict without EVIDENCE is refused (F6)'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`nEVIDENCE: fabricated-check exit 7`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    Check ($r.out -match "Each EVIDENCE line must name the command, say 'exit 0'") 'A pass verdict with failing evidence is refused (N5)'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`nEVIDENCE: suite exit 7 (expected exit 0)`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    Check ($r.out -match "say 'exit 0' and name no other exit code") 'Evidence with another non-zero exit is refused (N5)'
    [IO.File]::WriteAllText("$fixture/verdict2.md","Looks right.`nEVIDENCE: suite exit 0 (13 tests, 0 failed)`n")
    $r = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict2.md")
    $n = Next $p1 $s1
    Check ($n.actions[0].do -eq 'final-review' -and $r.out -match 'Recorded: pass') 'Evidence with detail after exit 0 is accepted, and the final review is next (N5)'
    # N3: a change after the checks passed sends the owning node back through review and checks.
    [IO.File]::AppendAllText("$p1/src/cart.js","`n// leftover-marker")
    $r = Loop $p1 @('-Action','FinalReview','-Session',$s1)
    $n = Next $p1 $s1
    Check ($r.out -match 'Files changed after the checks passed in: builder' -and $n.actions[0].do -eq 'send' -and $n.actions[0].node -eq 'builder') 'A change after the checks sends that node back, not a repeated final review (N3)'
    function RoundTrip([string]$verdict) {
        $null = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','Review','-Node','builder')
        $null = Agent $p1 $s1 'claude-builder' 'local_builder' @('-Action','NodeDone','-Node','builder')
        $null = Loop $p1 @('-Action','Checks','-Session',$s1)
        $null = Next $p1 $s1
        [IO.File]::WriteAllText("$fixture/verdict-rt.md","EVIDENCE: suite exit 0`n")
        $null = Agent $p1 $s1 'claude-reviewer' 'local_reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict-rt.md")
    }
    RoundTrip
    # N7: a ban from a failing final review is proposed while it still matches, and adopted once the fix removes the match.
    Queue "FINDING: src/cart.js:6 - criterion 1: a leftover marker`nBAN: leftover-marker :: Do not leave markers in code.`nVERDICT: REVISE"
    $r = Loop $p1 @('-Action','FinalReview','-Session',$s1)
    $null = Next $p1 $s1
    $text = [IO.File]::ReadAllText("$p1/src/cart.js"); [IO.File]::WriteAllText("$p1/src/cart.js",$text.Replace("`n// leftover-marker",''))
    RoundTrip
    Queue "NOTE: inputs above 1e308 are not covered`nTEST: an empty cart totals 0`nBAN: zz-never-written :: Do not write zz markers.`nVERDICT: PASS"
    $r = Loop $p1 @('-Action','FinalReview','-Session',$s1)
    Check ($r.out -match 'PASS') 'The kit runs the final Codex review itself'
    $learnedNow = Get-Content -Raw "$p1/.vibe-loop/learned.json" | ConvertFrom-Json
    Check (@($learnedNow.items | Where-Object { $_.pattern -eq 'zz-never-written' -and $_.state -eq 'proposed' }).Count -eq 1) 'A BAN from the passing final review is filed (F15)'
    Check (@($learnedNow.items | Where-Object { $_.type -eq 'test' -and $_.text -match 'an empty cart totals 0' }).Count -eq 1) 'A TEST line from the final review reaches learning (#15)'
    Check (@($learnedNow.items | Where-Object { $_.pattern -eq 'leftover-marker' -and $_.state -eq 'adopted' }).Count -eq 1) 'A ban proposed by a failing final review is adopted once proven (N7)'
    $prompts = @(Get-ChildItem "$fixture/fake/prompts" | Sort-Object Name)
    Check ((Get-Content -Raw $prompts[-1].FullName) -match 'Final review of a whole change' -and (Get-Content -Raw $prompts[-1].FullName) -match 'applyDiscount') 'The final review sees the whole change'
    $r = Loop $p1 @('-Action','Intent','-Session',$s1,'-Revision','2','-Verdict','met')
    Check ($r.out -match 'No run is waiting for the intent check') 'Session mode has no separate intent step: a passing final review goes straight to the owner (lean D1)'
    $r = Loop $p1 @('-Action','Accept','-Session',$s1,'-Revision','2','-By','owner')
    $ownerEv = @(Get-Content "$temp/vibe-graph-$s1/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'owner' -and $_.state -eq 'waiting' })[-1]
    $lastPrompt = Get-Content -Raw (@(Get-ChildItem "$fixture/fake/prompts" | Sort-Object Name)[-1].FullName)
    Check (@($ownerEv.proof.notes) -contains 'inputs above 1e308 are not covered' -and $lastPrompt -match 'Judge the product only' -and $lastPrompt -match 'Never ask to remove or weaken a test') 'Reviews raise findings only against the criteria; other edge cases are notes that reach the owner (defect K)'
    $r = Loop $p1 @('-Action','Log','-Session',$s1,'-Kind','decision','-Text',"Kept the theme in assets\theme.css and the plan in $([IO.Path]::GetFullPath("$p1/.vibe-loop/sessions/$s1/plan.md"))")
    Check ($r.out -match 'Logged \[decision\].*assets\\theme\.css') 'The log accepts file paths (I4)'
    $r = Loop $p1 @('-Action','Log','-Session',$s1,'-Kind','decision','-Text','Use password=hunter2 for the test account')
    Check ($r.out -match 'secret or credential') 'The log still refuses a credential'
    $r = Loop $p1 @('-Action','Log','-Session',$s1,'-Kind','decision','-Text','Call it with Bearer abc and https://bob:pw1@example.org/x')
    Check ($r.out -match 'secret or credential') 'The log refuses a short Bearer value and a link with a password'
    $r = Loop $p1 @('-Action','Audit','-Session',$s1)
    Check ($r.code -eq 0 -and $r.out -match 'Every gate the audit checks is met' -and $r.out -match 'MET\s+R10 ' -and $r.out -match 'NOTE\s+inputs above 1e308' -and $r.out -match 'RUN\s+This run: [\d.]+ min elapsed, [\d.]+ agent min, 5 session\(s\)') "Audit reports the gates, the notes and the run's numbers (lean L2, D7; exit $($r.code))"
    Check ($r.out -notmatch 'R19|R23|R3 ') 'Audit no longer grades process (lean L2)'
    # F12: the audit opens the evidence; a missing final answer is NOT MET.
    $finalRec = Get-Content -Raw (@(Get-ChildItem "$p1/.vibe-loop/sessions/$s1/r2/reviews/final-review-r*.json" | Sort-Object LastWriteTime)[-1].FullName) | ConvertFrom-Json
    $answer = [IO.File]::ReadAllText($finalRec.process.outFile); [IO.File]::Delete($finalRec.process.outFile)
    $r = Loop $p1 @('-Action','Audit','-Session',$s1)
    Check ($r.out -match 'NOT MET R10 .*final review evidence missing') 'Audit fails R10 when the final review answer is missing (F12)'
    [IO.File]::WriteAllText($finalRec.process.outFile,$answer)
    # A real session-mode event stream for the viewer's own fixtures, when asked for.
    if ($env:VIBE_SESSION_EVENTS_OUT) { [IO.File]::Copy("$temp/vibe-graph-$s1/events.jsonl",$env:VIBE_SESSION_EVENTS_OUT,$true) }

    # ---------------- Run 2: a default graph; team cut; stall; a helper record the transcript does not back --------
    $p2 = "$fixture/run2"
    $script:engine = 'codex'
    $script:rev = 1
    & "$PSScriptRoot/make-trial.ps1" -Path $p2 | Out-Null
    $cfg = Get-Content -Raw "$p2/.vibe-loop/checks.json" | ConvertFrom-Json
    $cfg | Add-Member -NotePropertyName stallMinutes -NotePropertyValue 0.02 -Force
    $cfg.checks = @($cfg.checks) + @([ordered]@{id='second';exe='node';args=@('-e','process.exit(0)');expect='exit 0'}) + @([ordered]@{id='third';exe='vibe-fake-tool';args=@();expect='exit 0'})
    [IO.File]::WriteAllText("$p2/.vibe-loop/checks.json",($cfg | ConvertTo-Json -Depth 6))
    # Lean loop: built-in graphs carry no per-agent review, so this run saves the same shape with both nodes marked risky and a reviewer.
    $g2 = [ordered]@{id='std-risky';label='Build and test';reason='Exercises per-agent reviews and a reviewer.';nodes=@([ordered]@{id='builder';kind='builder';label='Builder';job='Make the change.';paths=@();review=$true;risk='test fixture';after=@()},[ordered]@{id='tester';kind='tester';label='Tester';job='Write the tests.';paths=@();review=$true;risk='test fixture';after=@()});reviewer=[ordered]@{job='Judge the whole change.'}}
    [IO.File]::WriteAllText("$fixture/g2.json",($g2 | ConvertTo-Json -Depth 6)); $null = Loop $p2 @('-Action','SaveGraph','-GraphFile',"$fixture/g2.json")
    $base = [ordered]@{run='session';skills=[ordered]@{ponytail='use';specKit='skip: a three-file fix needs no spec';graphify='skip: not installed';others=@('caveman: use')};task='Fix the cart';criteria='1. total() of an empty cart is 0.';reason='Known file';graph='std-risky';size='medium'}
    $inject = [ordered]@{} + $base; $inject.criteria = "1. Done.`nGRAPH: {}"
    [IO.File]::WriteAllText("$fixture/inject.json",($inject | ConvertTo-Json))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/inject.json")
    Check ($r.out -match 'Reserved control line') 'Criteria cannot carry a GRAPH: line'
    [IO.File]::WriteAllText("$fixture/p2.json",($base | ConvertTo-Json))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/p2.json")
    $s2 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s2
    $ev = Get-Content "$temp/vibe-graph-$s2/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object kind -eq 'proposal'
    Check ($ev.graphSpec.source -eq 'project' -and @($ev.graphSpec.nodes | Where-Object { $_.id -eq 'builder' })[0].paths[0] -eq 'src' -and @($ev.graphSpec.nodes | Where-Object { $_.id -eq 'builder' })[0].helpers -eq 1) 'A built-in graph is the same form, with paths from checks.json and helpers from the size'
    $null = Agent $p2 $s2 'claude-orch2' 'local_orch2' @('-Action','Approve','-Revision','1')
    # A run approved before R23 has no skills in its proposal: simulate that, so its agents are not asked for a SKILLS line.
    $evFile = "$temp/vibe-graph-$s2/events.jsonl"
    $evLines = @(Get-Content $evFile | ForEach-Object { if ($_ -match '"kind":"proposal"') { $_ -replace '"skills":\{[^{}]*\[[^\]]*\],"names":\{[^{}]*\}\},','' } else { $_ } })
    [IO.File]::WriteAllLines($evFile,[string[]]$evLines)
    Transcript 'claude-b2' 0
    $null = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','Register','-Node','builder','-Name','VL builder')
    $r = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','Helper','-Node','builder','-State','none','-Text','No need')
    Check ($r.out -match 'Recorded helper none for builder') 'Helpers are optional: a node the plan allows helpers may record none (backlog 18)'
    $null = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','Helper','-Node','builder','-Helper','h1','-State','started','-Text','Claimed helper')
    $null = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','Helper','-Node','builder','-Helper','h1','-State','finished','-Text','Claimed result')
    $null = Agent $p2 $s2 '' 'local_t2' @('-Action','Register','-Node','tester','-Name','VL tester')
    Start-Sleep -Seconds 2
    $n = Next $p2 $s2
    Check (@($n.actions | Where-Object { $_.do -eq 'nudge' }).Count -ge 1) 'A quiet agent session is detected and nudged'
    Start-Sleep -Seconds 3
    $n = Next $p2 $s2
    Check (@($n.actions | Where-Object { $_.do -eq 'report-stall' }).Count -ge 1 -and (Get-Content -Raw "$p2/.vibe-loop/sessions/$s2/log.md") -match '\[blocker\]') 'A session still quiet after the nudge is reported and logged as a blocker'
    $r = Agent $p2 $s2 '' 'local_t2b' @('-Action','Register','-Node','tester','-Name','VL tester 2')
    Check ($r.out -match 'Registered tester') 'A new session may take over a node only after the old one stalled'
    [IO.File]::WriteAllText("$p2/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
    foreach ($node in 'builder','tester') {
        $cid = if ($node -eq 'builder') { 'claude-b2' } else { '' }; $hid = if ($node -eq 'builder') { 'local_b2' } else { 'local_t2b' }
        if ($node -eq 'tester') { $null = Agent $p2 $s2 $cid $hid @('-Action','Helper','-Node','tester','-Helper','h1','-State','started','-Text','Read the tests'); $null = Agent $p2 $s2 $cid $hid @('-Action','Helper','-Node','tester','-Helper','h1','-State','finished','-Text','Fine') }
        Report $p2 $s2 $node 'Done.'
        if ($node -eq 'builder') { [IO.File]::WriteAllText("$p2/src/big.js",('// generated table' + "`n" + ('x' * 99) + "`n") * 22000) }
        if ($node -eq 'tester') { [IO.File]::WriteAllText("$p2/.vibe-loop/sessions/$s2/r1/reports/tester.md","Done.`nCHECK: node --test -> exit 0") }
        if ($node -eq 'tester') {
            # Two REVISE answers in one round: the second is held for the owner.
            Queue "FINDING: test/cart.test.js:1 - criterion 1: no empty-cart test`nVERDICT: REVISE"; Queue "FINDING: test/cart.test.js:1 - criterion 1: still no empty-cart test`nVERDICT: REVISE"
            $null = Agent $p2 $s2 $cid $hid @('-Action','Review','-Node',$node)
        }
        $null = Agent $p2 $s2 $cid $hid @('-Action','Review','-Node',$node)
        if ($node -eq 'tester') {
            $before = @(Get-ChildItem "$fixture/fake/prompts").Count
            $r = Agent $p2 $s2 $cid $hid @('-Action','Review','-Node','tester')
            Check ($r.out -match 'Do not review again' -and @(Get-ChildItem "$fixture/fake/prompts").Count -eq $before -and !(Test-Path "$p2/.vibe-loop/sessions/$s2/r1/reviews/tester-r1-3.json")) 'A review past the cap is refused without running Codex (review cap)'
            # A fix made after the held review gets one more review, so NodeDone is not deadlocked.
            [IO.File]::AppendAllText("$p2/test/cart.test.js","`n// fixed after the held review`n")
            Queue "FINDING: test/cart.test.js:1 - criterion 1: still no empty-cart test`nVERDICT: REVISE"
            $r = Agent $p2 $s2 $cid $hid @('-Action','Review','-Node','tester')
            Check ($r.out -match 'Review 3 of round 1: held') 'Files fixed after a held review can be reviewed again (held-review deadlock)'
            $cart = Join-Path $p2 "test/cart.test.js"; $cartBefore = [IO.File]::ReadAllText($cart)
            [IO.File]::AppendAllText($cart,"`n// a second fix after the closing review`n")
            $before = @(Get-ChildItem "$fixture/fake/prompts").Count
            $r = Agent $p2 $s2 $cid $hid @('-Action','Review','-Node','tester')
            Check ($r.out -match 'Do not review again' -and @(Get-ChildItem "$fixture/fake/prompts").Count -eq $before) 'Only one closing review after a held review (review loop bound)'
            [IO.File]::WriteAllText($cart,$cartBefore)
        }
        $r = Agent $p2 $s2 $cid $hid @('-Action','NodeDone','-Node',$node)
        if ($node -eq 'tester') { Check ($r.out -match 'Done: tester') 'A run approved before R23 is not asked for a SKILLS line (R23 rollout)' }
        if ($node -eq 'builder') {
            Transcript 'claude-b2' 1
            $r = Agent $p2 $s2 $cid $hid @('-Action','NodeDone','-Node',$node)
        }
    }
    $bigRec = Get-Content -Raw "$p2/.vibe-loop/sessions/$s2/r1/reviews/builder-r1-1.json" | ConvertFrom-Json
    Check (@($bigRec.processes).Count -ge 2 -and $bigRec.state -eq 'pass' -and !((Get-ChildItem "$fixture/fake/prompts" | ForEach-Object { Get-Content -Raw $_.FullName }) -match 'big.js \((new|changed), (large|binary)')) 'A large text file (over 2 MB) is reviewed in several Codex calls, none cut or skipped (N8)'
    # The audit reads the transcript again at the end: a transcript without the helper calls is flagged.
    Transcript 'claude-b2' 0
    # A Checks run killed after it recorded 'running' (a host tool timeout) must not leave Next waiting forever.
    [IO.File]::AppendAllText("$temp/vibe-graph-$s2/events.jsonl",'{"kind":"gate","gate":"checks","state":"running","pid":999999,"round":1,"findings":[],"text":"killed"}' + "`n")
    $n = Next $p2 $s2
    Check ($n.actions[0].do -eq 'checks') 'A gate left running by a dead process counts as not started'
    $r = Loop $p2 @('-Action','Checks','-Session',$s2)
    $n = Next $p2 $s2
    Check ($r.out -match 'check third could not start' -and $n.actions[0].do -eq 'report-stall' -and (Get-Content -Raw "$p2/.vibe-loop/sessions/$s2/log.md") -match 'blocker.*third') 'A missing check tool blocks the gate with a blocker, not a silent retry (N6)'
    FakeExe "$fixture/vibe-fake-tool" 'class FakeTool { static void Main() { } }' "#!/bin/sh`nexit 0`n"
    # An edit to checks.json after Approve does not change what the kit runs.
    $cfg2 = Get-Content -Raw "$p2/.vibe-loop/checks.json" | ConvertFrom-Json
    $cfg2.checks[0].args = @('-e','process.exit(7)')
    [IO.File]::WriteAllText("$p2/.vibe-loop/checks.json",($cfg2 | ConvertTo-Json -Depth 6))
    $r = Loop $p2 @('-Action','Checks','-Session',$s2)
    Check ($r.out -match 'suite: exit 0' -and $r.out -match 'second: exit 0' -and $r.out -match 'PASS') 'Checks run every check bound at Approve, not an edited checks.json'
    $r = Loop $p2 @('-Action','Audit','-Session',$s2)
    Transcript 'claude-b2' 1
    # F10: a reviewer failure recorded without its routing (the process stopped in between) is routed by Next.
    $null = Agent $p2 $s2 'claude-r2' 'local_r2' @('-Action','Register','-Node','reviewer','-Name','VL reviewer')
    [IO.File]::AppendAllText("$temp/vibe-graph-$s2/events.jsonl",'{"kind":"gate","gate":"reviewer","state":"fail","round":1,"findings":["src/cart.js:1 - recovered finding"],"text":"interrupted"}' + "`n")
    $n = Next $p2 $s2
    Check ($n.actions[0].say -match 'Recovered a reviewer failure' -and (Test-Path "$p2/.vibe-loop/sessions/$s2/r1/findings/builder-r2.md")) 'A gate failure that was never routed is routed by Next (F10)'
    $null = Next $p2 $s2
    $env:VIBE_LOOP_CODEX_REVIEW = 'off'
    $null = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','Review','-Node','builder')
    $env:VIBE_LOOP_CODEX_REVIEW = ''
    $null = Agent $p2 $s2 'claude-b2' 'local_b2' @('-Action','NodeDone','-Node','builder')
    $null = Loop $p2 @('-Action','Checks','-Session',$s2)
    $null = Next $p2 $s2
    $null = Agent $p2 $s2 'claude-r2' 'local_r2' @('-Action','Helper','-Node','reviewer','-State','none','-Text','Small change')
    [IO.File]::WriteAllText("$fixture/verdict3.md","EVIDENCE: suite exit 0`n")
    $null = Agent $p2 $s2 'claude-r2' 'local_r2' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict3.md")
    # F1, F3: no final Codex review and a held finding: the run is held for the owner, never a plain pass.
    $env:VIBE_LOOP_CODEX_REVIEW = 'off'
    $r = Loop $p2 @('-Action','FinalReview','-Session',$s2)
    Check ($r.out -match 'the Codex review of Builder did not run') 'An unavailable node review holds the run for the owner (N1)'
    $env:VIBE_LOOP_CODEX_REVIEW = ''
    Check ($r.out -match '^HELD\. Held for the owner: the final Codex review did not run .*; a risky agent''s review left findings \(Tester') 'A run with no final Codex review or a held finding is held for the owner (F1, F3)'
    $owner = @(Get-Content "$temp/vibe-graph-$s2/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'owner' })[-1]
    Check ($owner.state -eq 'waiting' -and $owner.text -match '^Held for the owner' -and $owner.text -notmatch 'Passed') 'The owner sees why it is held, never "passed" (F1, F3)'
    $m = @(Get-Content "$p2/.vibe-loop/measurements.jsonl" | ForEach-Object { $_ | ConvertFrom-Json })[-1]
    Check ($m.outcome -eq 'UNREVIEWED') 'The measurement records the run as unreviewed (F1)'
    $bg3 = [ordered]@{task='Fix the cart';criteria='1. Done.';reason='r';graph='standard';workOrder='parallel';allowSpecialist=$false;builder='Fix';tester='Test';reviewer='Review'}
    [IO.File]::WriteAllText("$fixture/p6.json",($bg3 | ConvertTo-Json))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/p6.json")
    $s6 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s6
    [IO.File]::AppendAllText("$temp/vibe-graph-$s6/events.jsonl",'{"kind":"approved","revision":1,"by":"orchestrator","utc":"2026-01-01T00:00:00Z"}' + "`n" + '{"kind":"intent","state":"waiting","revision":1,"ownerReview":true,"held":"Held for the owner: the final Codex review did not run."}' + "`n")
    $cfgLimit = Get-Content -Raw "$p2/.vibe-loop/checks.json"; $c0 = $cfgLimit | ConvertFrom-Json; $c0.maxRounds = 0
    [IO.File]::WriteAllText("$p2/.vibe-loop/checks.json",($c0 | ConvertTo-Json -Depth 6))
    $null = Loop $p2 @('-Action','Intent','-Session',$s6,'-Revision','1','-Verdict','not-met','-Text','The discount is missing','-By','owner')
    [IO.File]::WriteAllText("$p2/.vibe-loop/checks.json",$cfgLimit)
    $o6 = @(Get-Content "$temp/vibe-graph-$s6/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'owner' })[-1]
    Check ($o6.held -match 'could not close' -and $o6.held -match 'final Codex review did not run' -and $o6.text -notmatch 'Passed') 'When intent fixes run out the owner event keeps held and never says passed (#3)'
    # #13: with the viewer set to print a link, start.ps1 records 'link-printed', never 'window-opened'.
    if ($isWin) { $null = & "$kit/start.ps1" -Project $p2 -Task 'link only' -LiveDirectory "$temp/vibe-graph-$s2" -PreviewOnly 6>&1 2>&1 }
    if ($isWin) { Check ((Test-Path "$temp/vibe-graph-$s2/link-printed") -and !(Test-Path "$temp/vibe-graph-$s2/window-opened")) 'A link-only launch is recorded as a printed link (#13)' }
    if ($env:VIBE_SESSION_EVENTS_OUT2) { [IO.File]::Copy("$temp/vibe-graph-$s2/events.jsonl",$env:VIBE_SESSION_EVENTS_OUT2,$true) }
    $r = Loop $p2 @('-Action','Audit','-Session',$s2)
    Check ($r.out -match 'NOT MET R10') 'Audit reports a final review that did not run'

    $reduced = [ordered]@{} + $base; $reduced.team = [ordered]@{fixRounds=0}; $reduced.teamCut = [ordered]@{ownerWords='Keep it to one fix round, I am in a hurry.'}
    [IO.File]::WriteAllText("$fixture/reduced.json",($reduced | ConvertTo-Json -Depth 4))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/reduced.json")
    $s5 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s5
    $r = Loop $p2 @('-Action','Approve','-Session',$s5,'-Revision','1')
    Check ($r.out -match 'from the orchestrator chat itself') 'Session-mode Approve needs the orchestrator''s own session id (F2)'
    $r = Agent $p2 $s5 'claude-orch5' 'local_orch5' @('-Action','Approve','-Revision','1')

    # ---------------- Catalog draft as a graph; background mode labelled -------------------------------------------
    $catalog = [ordered]@{run='session';skills=[ordered]@{ponytail='use';specKit='skip: a three-file fix needs no spec';graphify='skip: not installed';others=@('caveman: use')};task='Fix a bug';criteria='1. The bug is fixed.';reason='Catalog';graph='catalog:bug-repro-regression'}
    [IO.File]::WriteAllText("$fixture/p3.json",($catalog | ConvertTo-Json))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/p3.json")
    Check ($r.out -match 'session mode, graph bug-repro-regression: Investigator, Builder, Tester') 'A catalog draft becomes a graph in the same form'
    $bg = [ordered]@{task='Fix the cart';criteria='1. total() of an empty cart is 0.';reason='Known file';graph='standard';workOrder='parallel';allowSpecialist=$false;builder='Fix';tester='Test';reviewer='Review'}
    [IO.File]::WriteAllText("$fixture/p4.json",($bg | ConvertTo-Json))
    $r = Loop $p2 @('-Action','Propose','-ProposalFile',"$fixture/p4.json")
    $s4 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s4
    $r = Loop $p2 @('-Action','Status','-Session',$s4,'-NoViewer')
    Check ($r.out -match '"run":\s*"background"' -and $r.out -match 'they are not sessions')'A plan without run:session is plainly background mode'

    # ---------------- Run 3: the 1 Dec 2026 backlog (a content agent the builder follows, and a tester) -------------
    $p3 = "$fixture/run3"
    $script:engine = 'claude'
    $script:rev = 1
    & "$PSScriptRoot/make-trial.ps1" -Path $p3 | Out-Null
    $cfg3 = Get-Content -Raw "$p3/.vibe-loop/checks.json" | ConvertFrom-Json
    $cfg3 | Add-Member -NotePropertyName stallMinutes -NotePropertyValue 0.02 -Force
    $cfg3.maxRounds = 5
    $cfg3 | Add-Member -NotePropertyName repairPasses -NotePropertyValue 5 -Force
    # Backlog 8: a check about file names in the builder's folder; its output names only a bare file name.
    $cfg3.checks = @($cfg3.checks) + @([ordered]@{id='names';exe='node';args=@('src/check-names.js');expect='exit 0'})
    # Backlog 6: built output declared with its source; it goes stale when the content agent edits the script.
    $cfg3 | Add-Member -NotePropertyName artifacts -NotePropertyValue @([ordered]@{output='docs/build';source='docs/script.md'}) -Force
    [IO.File]::WriteAllText("$p3/.vibe-loop/checks.json",($cfg3 | ConvertTo-Json -Depth 6))
    [void][IO.Directory]::CreateDirectory("$p3/docs"); [IO.File]::WriteAllText("$p3/docs/script.md","Line one.`n")
    [void][IO.Directory]::CreateDirectory("$p3/docs/build"); [IO.File]::WriteAllText("$p3/docs/build/script.html","<p>Line one.</p>")
    [IO.File]::WriteAllText("$p3/test/helpers.js","module.exports = { helper: () => 1 };`n")
    [IO.File]::SetLastWriteTimeUtc("$p3/docs/script.md",[DateTime]::UtcNow.AddMinutes(-10)); [IO.File]::SetLastWriteTimeUtc("$p3/docs/build/script.html",[DateTime]::UtcNow.AddMinutes(-5))
    [IO.File]::WriteAllText("$p3/src/check-names.js","const fs = require('fs'); for (const f of fs.existsSync('src/audio') ? fs.readdirSync('src/audio') : []) { if (f !== f.toLowerCase()) { console.log('bad audio name: ' + f); process.exitCode = 1; } }`n")
    $g3 = [ordered]@{id='script-and-cart';label='Script and cart';reason='The builder works from the script the content agent writes.';nodes=@(
        [ordered]@{id='content';kind='content-architect';label='Content architect';job='Write docs/script.md.';paths=@('docs');helpers=0;review=$true;risk='test fixture';after=@()},
        [ordered]@{id='builder';kind='builder';label='Builder';job='Fix src/cart.js from the script.';paths=@('src');helpers=0;review=$true;risk='test fixture';after=@('content')},
        [ordered]@{id='tester';kind='tester';label='Tester';job='Write the cart tests.';paths=@('test');helpers=0;review=$true;risk='test fixture';after=@()});reviewer=[ordered]@{job='Judge the whole change.'}}
    [IO.File]::WriteAllText("$fixture/g3.json",($g3 | ConvertTo-Json -Depth 6))
    # Backlog 14: a standard skill list of the owner's own (it replaces the kit's default list).
    $std = [ordered]@{skills=@([ordered]@{key='ponytail';name='ponytail';find=@('ponytail','plugin:ponytail')},[ordered]@{key='specKit';name='Spec Kit';find=@('speckit-specify')},[ordered]@{key='graphify';name='graphify';find=@('graphify')},[ordered]@{key='buildContinuously';name='build-continuously';find=@('build-continuously')},[ordered]@{key='pstack';name='pstack';find=@('plugin:pstack')})}
    [void][IO.Directory]::CreateDirectory($env:VIBE_LOOP_HOME); [IO.File]::WriteAllText("$env:VIBE_LOOP_HOME/standard-skills.json",($std | ConvertTo-Json -Depth 5))
    $r = Loop $p3 @('-Action','Skills')
    Check ($r.out -match '"key":\s*"pstack"[^}]*"installed":\s*true' -and $r.out -match '"key":\s*"buildContinuously"[^}]*"installed":\s*false' -and $r.out -match '"key":\s*"ponytail"[^}]*"installed":\s*true') 'Skills lists the standard skills and which are installed, found by the kit (backlog 14)'
    $null = Loop $p3 @('-Action','SaveGraph','-GraphFile',"$fixture/g3.json")
    function Propose14($skills,[string]$criteria='1. docs/script.md has 3 lines.') { $p = [ordered]@{run='session';skills=$skills;task='t';criteria=$criteria;reason='r';graph='script-and-cart';size='small'}; [IO.File]::WriteAllText("$fixture/p14.json",($p | ConvertTo-Json -Depth 4)); (Loop $p3 @('-Action','Propose','-ProposalFile',"$fixture/p14.json")).out }
    $ok14 = [ordered]@{ponytail='use';specKit='skip: no spec here';graphify='skip: not installed';buildContinuously='skip: not installed';pstack='use';others=@()}
    $miss = [ordered]@{} + $ok14; $miss.Remove('pstack')
    $out = Propose14 $miss
    Check ($out -match 'skills.pstack must be' -and $out -match '"pstack": "use"' -and $out -match '"buildContinuously": "skip: not installed"') 'Propose requires every standard skill and shows the keys with what is installed (backlog 14)'
    $bad = [ordered]@{} + $ok14; $bad.buildContinuously = 'use'
    $out = Propose14 $bad
    Check ($out -match 'build-continuously is not installed') 'Propose refuses "use" for a standard skill that is not installed (backlog 14)'
    $bad = [ordered]@{} + $ok14; $bad.ponytail = 'skip: not installed'
    $out = Propose14 $bad
    Check ($out -match 'ponytail is installed') 'Propose refuses "skip: not installed" for a skill the kit finds installed (backlog 14)'
    $out = Propose14 $ok14
    Check ($out -match 'awaiting approval') 'An empty others list is accepted (backlog 14)'
    $plug = [ordered]@{} + $ok14; $plug.others = @('design:accessibility-review: use','design:ux-copy: skip: no copy changes')
    $out = Propose14 $plug
    Check ($out -match 'awaiting approval') 'A plugin skill name with a colon is accepted in others (backlog 14)'
    Check ($out -notmatch 'vague') 'Exact criteria raise no wording warning (backlog 10)'
    # Backlog 10: loose words in the criteria get a warning; the proposal is still recorded.
    $out = Propose14 $ok14 '1. Record the full narration and its id, etc.'
    Check ($out -match 'awaiting approval' -and $out -match 'vague' -and $out -match 'full narration' -and $out -match 'its id' -and $out -match 'exact file names and counts') 'Propose warns about vague criteria and names the words (backlog 10)'
    foreach ($s in @([regex]::Matches(((Get-ChildItem $temp -Directory -Filter 'vibe-graph-*' | Where-Object { (Get-Content -Raw "$($_.FullName)/session.json" -ErrorAction SilentlyContinue) -match 'run3' }).Name -join ' '),'[a-f0-9]{32}') | ForEach-Object Value)) { $sessions += $s }
    $null = Loop $p3 @('-Action','SaveGraph','-GraphFile',"$fixture/g3.json")
    $prop3 = [ordered]@{run='session';skills=[ordered]@{ponytail='use';specKit='skip: a three-file fix needs no spec';graphify='skip: not installed';buildContinuously='skip: not installed';pstack='use';others=@('caveman: use')};task='Fix the cart from the script';criteria='1. total() of an empty cart is 0.';reason='Custom graph';graph='script-and-cart';size='small'}
    [IO.File]::WriteAllText("$fixture/p7.json",($prop3 | ConvertTo-Json -Depth 4))
    $r = Loop $p3 @('-Action','Propose','-ProposalFile',"$fixture/p7.json")
    $s7 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s7
    $null = Agent $p3 $s7 'claude-orch7' 'local_orch7' @('-Action','Approve','-Revision','1')
    $brief7 = [IO.File]::ReadAllText("$p3/.vibe-loop/sessions/$s7/r1/briefs/content.md")
    Check ([IO.File]::ReadAllText("$p3/.vibe-loop/sessions/$s7/plan.md") -notmatch 'Later') 'A plan without a later list shows no Later section (backlog 17 review)'
    Check ($brief7 -match 'build-continuously skip: not installed' -and $brief7 -match 'pstack use') 'Every brief lists the choice for each standard skill (backlog 14)'
    foreach ($a in 'content','builder','tester','reviewer') { Transcript "claude-$a-7" 0; $null = Agent $p3 $s7 "claude-$a-7" "local_$($a)7" @('-Action','Register','-Node',$a,'-Name',"VL $a") }
    function Agent7([string]$node,[string[]]$argv) { Agent $p3 $s7 "claude-$node-7" "local_$($node)7" $argv }
    # Backlog 5: an agent waiting on its own long job says when it will next have news; it is not nudged before then.
    $r = Agent7 'content' @('-Action','Working','-Node','content','-Minutes','0','-Text','Rendering the audio')
    Check ($r.out -match 'Minutes must be a whole number from 1 to 60') 'Working refuses 0 minutes (backlog 5)'
    $r = Agent7 'content' @('-Action','Working','-Node','content','-Minutes','61','-Text','Rendering the audio')
    Check ($r.out -match 'Minutes must be a whole number from 1 to 60') 'Working caps the minutes at 60 (backlog 5)'
    $r = Agent7 'content' @('-Action','Working','-Node','content','-Minutes','5','-Text','Rendering the audio')
    Check ($r.out -match 'next news within 5 minute' -and [IO.File]::ReadAllText("$p3/.vibe-loop/sessions/$s7/r1/briefs/content.md") -match '-Action Working .*-Node content -Minutes') 'An agent can report working with its next news in N minutes, and its brief says how (backlog 5)'
    Start-Sleep -Seconds 2
    $n = Next $p3 $s7
    Check (@($n.actions | Where-Object { $_.node -eq 'content' -and $_.do -eq 'wait' }).Count -eq 1 -and @($n.actions | Where-Object { $_.node -eq 'tester' -and $_.do -eq 'nudge' }).Count -eq 1) 'A long job reported with Working is not nudged as quiet; a quiet agent still is (backlog 5)'
    # One agent's whole round: helper none, report, kit review, done.
    function Finish7([string]$node) {
        $null = Agent7 $node @('-Action','Helper','-Node',$node,'-State','none','-Text','Small job')
        Report $p3 $s7 $node "$node done."
        $null = Agent7 $node @('-Action','Review','-Node',$node)
        return (Agent7 $node @('-Action','NodeDone','-Node',$node))
    }
    # Backlog 19: the content agent publishes its script as ready before its review ends; the builder starts at once.
    $r = Agent7 'content' @('-Action','Ready','-Node','content','-Text','docs/script.md is final')
    Check ($r.out -match 'Write your report first') 'Ready needs the report the agents that follow will read (backlog 19 review)'
    Report $p3 $s7 'content' 'Script ready; review to follow.'
    $r = Agent7 'content' @('-Action','Ready','-Node','content','-Text','docs/script.md is final')
    $n = Next $p3 $s7
    Check ($r.out -match 'ready for the agents that follow' -and @($n.actions | Where-Object { $_.node -eq 'builder' -and $_.go }).Count -eq 1) 'An agent may publish its output as ready, and the agents that follow it get their go before its review ends (backlog 19)'
    # Backlog 16: a finding that names no acceptance criterion is a note and does not block.
    Queue "FINDING: docs/script.md:1 - the wording could be friendlier`nVERDICT: REVISE"
    [IO.File]::WriteAllText("$p3/docs/script.md","Line one.`nLine two.`n"); [IO.File]::SetLastWriteTimeUtc("$p3/docs/build/script.html",[IO.File]::GetLastWriteTimeUtc("$p3/docs/script.md"))
    $r = Finish7 'content'
    $n = Next $p3 $s7
    Check (@($n.actions | Where-Object { $_.node -eq 'builder' -and $_.do -eq 'send' -and $_.file -match 'after-content' }).Count -eq 1) 'A change after Ready sends the agents that already started back to check against it (backlog 19)'
    $rc = Get-Content -Raw "$p3/.vibe-loop/sessions/$s7/r1/reviews/content-r1-1.json" | ConvertFrom-Json
    Check ($rc.state -eq 'pass' -and @($rc.notes) -match 'friendlier') 'A review finding that names no acceptance criterion is recorded as a note and does not block (backlog 16)'
    $null = Next $p3 $s7
    [IO.File]::WriteAllText("$p3/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
    $null = Finish7 'builder'
    # Backlog 16: after the first review, a review checks the earlier findings and the lines changed since; a new
    # finding on a file that did not change is a note.
    $null = Agent7 'tester' @('-Action','Helper','-Node','tester','-State','none','-Text','Small job')
    Report $p3 $s7 'tester' 'tester done.'
    Queue "FINDING: test/cart.test.js:1 - criterion 1: no empty-cart test`nVERDICT: REVISE"
    $r = Agent7 'tester' @('-Action','Review','-Node','tester')
    [IO.File]::AppendAllText("$p3/test/cart.test.js","test('empty cart', () => { assert.equal(total([]), 0); });`n")
    Queue "FINDING: test/helpers.js:1 - criterion 1: a helper is unused`nVERDICT: REVISE"
    $r = Agent7 'tester' @('-Action','Review','-Node','tester')
    $prompt16 = Get-Content -Raw (@(Get-ChildItem "$fixture/fake/prompts" | Sort-Object Name)[-1].FullName)
    Check ($r.out -match 'Review 2 of round 1: pass' -and $prompt16 -match 'Verify these earlier findings' -and $prompt16 -match 'empty cart' -and $prompt16 -notmatch 'module.exports = \{ helper') 'A later review checks earlier findings and changed lines only; a new finding on an unchanged file does not block (backlog 16)'
    $null = Agent7 'tester' @('-Action','NodeDone','-Node','tester')
    $r = Loop $p3 @('-Action','Checks','-Session',$s7)
    $null = Next $p3 $s7
    $null = Agent7 'reviewer' @('-Action','Helper','-Node','reviewer','-State','none','-Text','Small change')
    [IO.File]::WriteAllText("$fixture/verdict7.md","FINDING: docs/script.md:1 - the script names no discount`n")
    $r = Agent7 'reviewer' @('-Action','ReviewerVerdict','-Verdict','fail','-TextFile',"$fixture/verdict7.md")
    $null = Next $p3 $s7
    # Backlog 3: a finding the reviewer adds after its failure was routed is accepted and routed in the same round.
    [IO.File]::WriteAllText("$fixture/verdict7b.md","EVIDENCE: suite exit 0`n")
    $r = Agent7 'reviewer' @('-Action','ReviewerVerdict','-Verdict','pass','-TextFile',"$fixture/verdict7b.md")
    Check ($r.out -match "Wait for the kit's go message for round 2") 'A late pass is still refused (backlog 3)'
    [IO.File]::WriteAllText("$fixture/verdict7b.md","FINDING: test/cart.test.js:1 - no empty-cart test`n")
    $r = Agent7 'reviewer' @('-Action','ReviewerVerdict','-Verdict','fail','-TextFile',"$fixture/verdict7b.md")
    $n = Next $p3 $s7
    $late = @($n.actions | Where-Object { $_.node -eq 'tester' -and $_.do -eq 'send' })
    Check ($r.out -match 'Late finding' -and $r.out -match 'round 2' -and $late.Count -eq 1 -and [IO.File]::ReadAllText($late[0].file) -match 'no empty-cart test' -and $n.round -eq 2) 'A reviewer finding that arrives after the next round was routed is accepted and routed in that round (backlog 3)'
    $null = Agent7 'tester' @('-Action','Review','-Node','tester'); $null = Agent7 'tester' @('-Action','NodeDone','-Node','tester')
    # Backlog 2: the content agent changes its output in the fix round; the builder (after: content) is sent back too.
    # A Ready after the fix sends them back at once (a later NodeDone then has nothing new to send).
    [IO.File]::WriteAllText("$p3/docs/script.md","Line one. SAVE10 takes 10 percent off.`n")
    $r = Agent7 'content' @('-Action','Ready','-Node','content','-Text','script fixed')
    $n = Next $p3 $s7
    $null = Agent7 'content' @('-Action','Review','-Node','content')
    $null = Agent7 'content' @('-Action','NodeDone','-Node','content')
    $back = @($n.actions | Where-Object { $_.node -eq 'builder' -and $_.do -eq 'send' })
    Check ($r.out -match 'builder' -and $back.Count -eq 1 -and $back[0].file -and [IO.File]::ReadAllText($back[0].file) -match 'Content architect changed' -and !@($n.actions | Where-Object { $_.node -eq 'tester' -and $_.do -eq 'send' }).Count) 'A fix that changes an agent''s output sends the agents that follow it back in the same round, and no others (backlog 2)'
    # Backlog 8: the builder's fix adds a badly named file; the failed check goes to the builder, not the first agent.
    [void][IO.Directory]::CreateDirectory("$p3/src/audio"); [IO.File]::WriteAllText("$p3/src/audio/clip-01.MP3",'x')
    $null = Agent7 'builder' @('-Action','Review','-Node','builder')
    $null = Agent7 'builder' @('-Action','NodeDone','-Node','builder')
    $r = Loop $p3 @('-Action','Checks','-Session',$s7)
    $f3 = "$p3/.vibe-loop/sessions/$s7/r1/findings"
    Check ($r.out -match 'sent back to (builder, content|content, builder) for round 3' -and [IO.File]::ReadAllText("$f3/builder-r3.md") -match 'clip-01' -and [IO.File]::ReadAllText("$f3/content-r3.md") -notmatch 'clip-01') 'A failed check is sent to the agent that owns the file it names (backlog 8)'
    Check ([IO.File]::ReadAllText("$f3/content-r3.md") -match 'stale output: docs/build/script.html .*older than its source docs/script.md') 'Built output older than its declared source fails the checks and goes to its owner (backlog 6)'
    # Backlog 14: the audit flags an agent whose SKILLS line names none of the skills the plan said to use.
    [IO.File]::WriteAllText("$p3/.vibe-loop/sessions/$s7/r1/reports/content.md","content done.`nCHECK: node --test -> exit 0`nSKILLS: impeccable; skipped: graphify: not installed")
    $r = Loop $p3 @('-Action','Audit','-Session',$s7)
    # Backlog 9: the same session registering under a new title (a revision on a smaller graph) is not a takeover.
    [IO.File]::AppendAllText("$temp/vibe-graph-$s7/events.jsonl",'{"kind":"node","node":"content","state":"working","session":"VL Script fix: Content architect","hostId":"local_content7","claudeSessionId":"claude-content-7","registered":true,"round":3,"utc":"' + [DateTime]::UtcNow.ToString('o') + '"}' + "`n")
    $r = Loop $p3 @('-Action','Audit','-Session',$s7)
    # Backlog 7: the round limit stops the run on findings for one agent; the kit's next step is a fix revision on a
    # smaller saved graph with only that agent, under its node id, so its session is kept.
    $cfg3 = Get-Content -Raw "$p3/.vibe-loop/checks.json" | ConvertFrom-Json; $cfg3.maxRounds = 3; $cfg3.repairPasses = 2
    [IO.File]::WriteAllText("$p3/.vibe-loop/checks.json",($cfg3 | ConvertTo-Json -Depth 6))
    [IO.File]::WriteAllText("$p3/docs/build/script.html","<p>Line one. SAVE10 takes 10 percent off.</p>")
    Report $p3 $s7 'content' 'content done.'
    $null = Agent7 'content' @('-Action','Review','-Node','content'); $null = Agent7 'content' @('-Action','NodeDone','-Node','content')
    Remove-Item -LiteralPath "$p3/src/audio" -Recurse -Force
    $null = Agent7 'builder' @('-Action','Review','-Node','builder'); $null = Agent7 'builder' @('-Action','NodeDone','-Node','builder')
    $null = Next $p3 $s7
    $r = Loop $p3 @('-Action','Checks','-Session',$s7)
    $null = Next $p3 $s7
    [IO.File]::WriteAllText("$fixture/verdict7c.md","FINDING: src/cart.js:2 - applyDiscount is still missing`n")
    $r = Agent7 'reviewer' @('-Action','ReviewerVerdict','-Verdict','fail','-TextFile',"$fixture/verdict7c.md")
    $n = Next $p3 $s7
    $fixGraph = "$p3/.vibe-loop/graphs/script-and-cart-fix.json"
    $fg = if (Test-Path $fixGraph) { Get-Content -Raw $fixGraph | ConvertFrom-Json } else { $null }
    Check ($r.out -match 'STOP' -and $n.actions[0].do -eq 'stopped' -and $n.actions[0].say -match 'Round 1 is not finished' -and $n.actions[0].say -match 'never present it as done' -and $n.actions[0].say -match 'script-and-cart-fix' -and $fg -and @($fg.nodes).Count -eq 1 -and $fg.nodes[0].id -eq 'builder' -and !@($fg.nodes[0].after).Count -and [IO.File]::ReadAllText("$p3/.vibe-loop/sessions/$s7/r1/findings/fix-revision-r3.md") -match 'applyDiscount is still missing') 'Round 1 not finished after two repair passes stops and says so plainly; the fix revision on a smaller graph is ready for the owner (owner 2026-12-03, backlog 7)'
    $fixProp = [ordered]@{} + $prop3; $fixProp.graph = 'script-and-cart-fix'; $fixProp.criteria = '1. src/cart.js exports applyDiscount.'
    [IO.File]::WriteAllText("$fixture/p7fix.json",($fixProp | ConvertTo-Json -Depth 4))
    $null = Loop $p3 @('-Action','Propose','-Session',$s7,'-Revision','1','-ProposalFile',"$fixture/p7fix.json")
    $r = Agent $p3 $s7 'claude-orch7' 'local_orch7' @('-Action','Approve','-Revision','2')
    $first = Json $r.out
    $b = @($first.actions | Where-Object { $_.node -eq 'builder' })
    Check ($b.Count -eq 1 -and $b[0].do -eq 'send' -and $b[0].hostId -eq 'local_builder7' -and !@($first.actions | Where-Object { $_.node -eq 'content' }).Count) 'The fix revision goes to the same builder session; the other agents are not in it (backlog 7)'

    # ---------------- Run 4: an agent in its own git worktree (backlog 12) --------------------------------------------
    $wtGraph = [ordered]@{id='builder-in-worktree';label='Builder in a worktree';reason='The builder works on its own branch.';nodes=@(
        [ordered]@{id='builder';kind='builder';label='Builder';job='Fix src/cart.js.';paths=@('src');helpers=0;review=$true;risk='test fixture';after=@();worktree=$true},
        [ordered]@{id='tester';kind='tester';label='Tester';job='Write the cart tests.';paths=@('test');helpers=0;review=$true;risk='test fixture';after=@('builder')})}
    [IO.File]::WriteAllText("$fixture/g4.json",($wtGraph | ConvertTo-Json -Depth 6))
    $r = Loop $p3 @('-Action','SaveGraph','-GraphFile',"$fixture/g4.json")
    Check ($r.out -match 'not the root of a git repository') 'worktree: true is refused when the project is not a git repository (backlog 12)'
    $p4 = "$fixture/run4"
    $script:rev = 1
    & "$PSScriptRoot/make-trial.ps1" -Path $p4 | Out-Null
    function Git4([string]$where,[string[]]$argv) { $ErrorActionPreference = 'Continue'; $o = & git -C $where -c user.name=VibeTest -c user.email=vibe@example.invalid -c core.autocrlf=false @argv 2>&1 | Out-String; return $o }
    $null = Git4 $p4 @('init','-q'); $null = Git4 $p4 @('add','-A'); $null = Git4 $p4 @('commit','-q','-m','start')
    $r = Loop $p4 @('-Action','SaveGraph','-GraphFile',"$fixture/g4.json")
    Check ($r.out -match 'Saved:') 'A project that is a git repository may give a node its own worktree (backlog 12)'
    $prop4 = [ordered]@{} + $prop3; $prop4.graph = 'builder-in-worktree'; $prop4.criteria = '1. total() of an empty cart is 0 (src/cart.js).'
    $prop4.skills = [ordered]@{ponytail='use';specKit='skip: no spec here';graphify='skip: not installed';buildContinuously='skip: not installed';pstack='use';others=@()}
    [IO.File]::WriteAllText("$fixture/p8.json",($prop4 | ConvertTo-Json -Depth 4))
    $r = Loop $p4 @('-Action','Propose','-ProposalFile',"$fixture/p8.json")
    $s8 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s8
    $r = Agent $p4 $s8 'claude-orch8' 'local_orch8' @('-Action','Approve','-Revision','1')
    $first = Json $r.out
    $ob = @($first.actions | Where-Object { $_.node -eq 'builder' })[0]; $ot = @($first.actions | Where-Object { $_.node -eq 'tester' })[0]
    $brief8 = [IO.File]::ReadAllText("$p4/.vibe-loop/sessions/$s8/r1/briefs/builder.md")
    Check ($ob.do -eq 'open' -and $ob.worktree -eq $true -and $ob.say -match 'own worktree' -and !$ot.worktree -and $brief8 -match 'your own git worktree' -and $brief8 -match 'git commit') 'The open action asks for a worktree for that node only, and its brief says how to work there (backlog 12)'
    $wt = "$fixture/wt-builder"
    $null = Git4 $p4 @('worktree','add','-q','-b','vl-builder',$wt)
    Transcript 'claude-b8' 0; Transcript 'claude-t8' 0
    Push-Location $p4
    try { $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Register','-Node','builder','-Name','VL builder') } finally { Pop-Location }
    Check ($r.out -match 'runs in its own worktree') 'A worktree node cannot register from the project folder (backlog 12)'
    $null = Agent $p4 $s8 'claude-t8' 'local_t8' @('-Action','Register','-Node','tester','-Name','VL tester')
    Push-Location $wt
    try {
        $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Register','-Node','builder','-Name','VL builder')
        Check ($r.out -match 'Registered builder' -and $r.out -match 'vl-builder') 'A worktree node registers from its worktree, and the kit records its branch (backlog 12)'
        $null = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Helper','-Node','builder','-State','none','-Text','Small job')
        [IO.File]::WriteAllText("$wt/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
        Report $p4 $s8 'builder' 'Fixed total.'
        $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Review','-Node','builder')
        Check ($r.out -match 'Commit your work') 'Review refuses uncommitted work in the worktree (backlog 12)'
        $null = Git4 $wt @('commit','-q','-am','fix total')
        $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Review','-Node','builder')
        Check ($r.out -match 'Review 1 of round 1: pass' -and [IO.File]::ReadAllText("$p4/src/cart.js") -match 'return 0;') 'Review merges the committed branch into the project folder before Codex reads it (backlog 12)'
        # Someone else changes the builder's file in the project folder; the builder's next commit conflicts with it.
        [IO.File]::AppendAllText("$p4/src/cart.js","// edited in the project folder`n")
        [IO.File]::AppendAllText("$wt/src/cart.js","module.exports.applyDiscount = (t) => t;`n")
        $null = Git4 $wt @('commit','-q','-am','add discount')
        $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Review','-Node','builder')
        Check ($r.out -match 'FINDING: .*merge conflict.*src/cart.js' -and [IO.File]::ReadAllText("$p4/src/cart.js") -notmatch 'applyDiscount' -and (Get-Content "$temp/vibe-graph-$s8/events.jsonl" | Where-Object { $_ -match '"kind":"merge"' -and $_ -match '"state":"conflict"' })) 'A merge conflict goes back to the node as a finding and changes nothing (backlog 12)'
        # The builder decides the file's content in its worktree and commits; the kit takes it.
        [IO.File]::AppendAllText("$wt/src/cart.js","// edited in the project folder`n")
        $null = Git4 $wt @('commit','-q','-am','resolve')
        $r = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','Review','-Node','builder')
        $r2 = Agent $p4 $s8 'claude-b8' 'local_b8' @('-Action','NodeDone','-Node','builder')
        Check ($r.out -match 'pass' -and [IO.File]::ReadAllText("$p4/src/cart.js") -match 'applyDiscount' -and $r2.out -match 'Done: builder') 'After the node resolves the conflict on its branch, the kit merges it and the node closes (backlog 12)'
    } finally { Pop-Location }
    $n = Next $p4 $s8
    Check (@($n.actions | Where-Object { $_.node -eq 'tester' -and $_.go }).Count -eq 1 -and [IO.File]::ReadAllText("$p4/src/cart.js") -match 'applyDiscount') 'The dependent agent gets its go only after the branch is merged into the project folder (backlog 12)'
    $null = Git4 $p4 @('worktree','remove','--force',$wt)

    # ---------------- Run 5: a small plan for a specific change: one agent, the checks, one final review (backlog 17) -------
    $p5 = "$fixture/run5"
    $script:rev = 1
    & "$PSScriptRoot/make-trial.ps1" -Path $p5 | Out-Null
    $g5 = [ordered]@{id='one-builder';label='One builder';reason='A specific change to existing work.';nodes=@([ordered]@{id='builder';kind='builder';label='Builder';job='Fix total() in src/cart.js.';paths=@('src');helpers=1;review=$true;risk='test fixture';after=@()});reviewer=$false}
    [IO.File]::WriteAllText("$fixture/g5.json",($g5 | ConvertTo-Json -Depth 6))
    $r = Loop $p5 @('-Action','SaveGraph','-GraphFile',"$fixture/g5.json")
    Check ($r.out -match 'Saved:') 'A graph may leave out the reviewer session (backlog 17)'
    $prop5 = [ordered]@{} + $prop4; $prop5.graph = 'one-builder'; $prop5.size = 'medium'; $prop5.later = @('Rename the cart module'); $prop5.minutesBudget = 0.2
    [IO.File]::WriteAllText("$fixture/p9.json",($prop5 | ConvertTo-Json -Depth 4))
    $r = Loop $p5 @('-Action','Propose','-ProposalFile',"$fixture/p9.json")
    Check ($r.out -match 'awaiting approval') 'reviewer: false is accepted at any size; no reviewer is the default (lean D1)'
    $prop5.size = 'small'
    [IO.File]::WriteAllText("$fixture/p9.json",($prop5 | ConvertTo-Json -Depth 4))
    $r = Loop $p5 @('-Action','Propose','-ProposalFile',"$fixture/p9.json")
    $s9 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s9
    $r = Agent $p5 $s9 'claude-orch9' 'local_orch9' @('-Action','Approve','-Revision','1')
    $first = Json $r.out
    $plan9 = [IO.File]::ReadAllText("$p5/.vibe-loop/sessions/$s9/plan.md")
    Check (@($first.actions | Where-Object { $_.do -eq 'open' }).Count -eq 1 -and !@($first.actions | Where-Object { $_.node -eq 'reviewer' }).Count -and $plan9 -match 'Later' -and $plan9 -match 'Rename the cart module') 'A small plan opens one agent and no reviewer, and the plan shows the Later list (backlog 17)'
    Transcript 'claude-b9' 0
    # Backlog 20: the proposal's time budget; Next warns once it has passed.
    Start-Sleep -Seconds 7
    $n = Next $p5 $s9
    Check ($n.warning -match 'Half of the time budget' -and $n.warning -notmatch 'passed its time budget') 'Next reports when half of the time budget is used (backlog 21)'
    Start-Sleep -Seconds 6
    $n = Next $p5 $s9
    Check ($n.warning -match 'passed its time budget of 0.2 minute' -and (Get-Content -Raw "$p5/.vibe-loop/sessions/$s9/log.md") -match 'time budget') 'Next warns when the run passes its time budget, and logs it (backlog 20)'
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','Register','-Node','builder','-Name','VL builder')
    [IO.File]::WriteAllText("$p5/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
    Report $p5 $s9 'builder' 'Fixed total.'
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','Review','-Node','builder')
    $r = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','NodeDone','-Node','builder')
    Check ($r.out -match 'Done: builder') 'Helpers are optional: NodeDone accepts a node that used none of the helpers its plan allows (backlog 18)'
    $null = Loop $p5 @('-Action','Checks','-Session',$s9)
    $n = Next $p5 $s9
    # Review fix 2: a REVISE whose findings ignore the format is a failed review, never a pass with notes.
    Queue "FINDING: the total is wrong for an empty cart`nVERDICT: REVISE"
    $r = Loop $p5 @('-Action','FinalReview','-Session',$s9)
    $fr9 = Get-Content -Raw "$p5/.vibe-loop/sessions/$s9/r1/reviews/final-review-r1.json" | ConvertFrom-Json
    Check ($r.out -match 'FINDING: the total is wrong' -and $fr9.state -eq 'revise' -and $fr9.reason -match 'format not followed') 'A REVISE whose findings ignore the format still blocks (review fix 2)'
    $null = Next $p5 $s9
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','Review','-Node','builder')
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','NodeDone','-Node','builder')
    $null = Loop $p5 @('-Action','Checks','-Session',$s9)
    $n = Next $p5 $s9
    # Rounds follow gain: a passing review with a high-gain item starts one more round on that area only.
    Queue "IMPROVE: high: src/cart.js - total() ignores a missing qty`nIMPROVE: low: test/cart.test.js - a longer test name`nFINE: test`nVERDICT: PASS"
    $r = Loop $p5 @('-Action','FinalReview','-Session',$s9)
    Check ($r.out -match 'sent back to builder for round 3' -and $r.out -match 'Round 1, repair pass 1: built to plan: yes\. improved: closed: .*blocking findings 1 -> 0' -and $r.out -match 'Could still be improved: \[high\] src/cart.js - total\(\) ignores a missing qty; \[low\] test/cart.test.js') 'A high-gain item starts another round on that area, and the round ends with both lists (rounds follow gain)'
    $null = Next $p5 $s9
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','Review','-Node','builder')
    $null = Agent $p5 $s9 'claude-b9' 'local_b9' @('-Action','NodeDone','-Node','builder')
    $null = Loop $p5 @('-Action','Checks','-Session',$s9)
    $n = Next $p5 $s9
    Queue "IMPROVE: medium: src/cart.js - a clearer name for total()`nIMPROVE: high: test/cart.test.js - more cases`nVERDICT: PASS"
    $r = Loop $p5 @('-Action','FinalReview','-Session',$s9)
    Check ($n.actions[0].do -eq 'final-review' -and $r.out -match '^PASS') 'Without a reviewer session the final review follows the checks directly (backlog 17)'
    $own9 = @(Get-Content "$temp/vibe-graph-$s9/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'owner' })[-1]
    $fr93 = Get-Content -Raw "$p5/.vibe-loop/sessions/$s9/r1/reviews/final-review-r3.json" | ConvertFrom-Json
    $m9r = @(Get-Content "$p5/.vibe-loop/measurements.jsonl" | ForEach-Object { $_ | ConvertFrom-Json })[-1]
    Check ($m9r.rounds -eq 2 -and $m9r.passes -eq 3 -and $m9r.firstPassMisses -eq 1 -and $m9r.round1Done) 'A repair pass is a first-pass miss in the measurements, and rounds count only round 1 and the improvement rounds (owner 2026-12-03)'
    Check ($r.out -match 'Round 2: improved: closed: src/cart.js' -and $r.out -match '\[medium\] src/cart.js - a clearer name' -and @($fr93.notes) -match 'Not reworked' -and @($own9.stillImprove) -match 'medium' -and @($own9.rounds).Count -eq 3) 'At the round limit the rest is listed for the owner with every round''s summary; a fine area that did not change is frozen (rounds follow gain)'
    # Backlog 20: where the time went, per agent, in the audit, the measurements and the Measurements summary.
    $m9 = @(Get-Content "$p5/.vibe-loop/measurements.jsonl" | ForEach-Object { $_ | ConvertFrom-Json })[-1]
    $a9 = Loop $p5 @('-Action','Audit','-Session',$s9)
    $ms = Loop $p5 @('-Action','Measurements')
    Check ($null -ne $m9.minutes.builder.working -and $null -ne $m9.minutes.builder.review -and $null -ne $m9.minutes.builder.waiting -and $a9.out -match 'TIME\s+Builder: working [\d.]+ min, in review [\d.]+ min, waiting [\d.]+ min' -and $a9.out -match 'BUDGET\s+Total: [\d.]+ min of a 0\.2 min budget, over by' -and $ms.out -match 'budget 0\.2 min, took [\d.]+ min, over' -and $ms.out -match 'time in minutes: builder [\d.]+ working, [\d.]+ in review, [\d.]+ waiting') 'Each agent''s minutes working, in review and waiting are recorded and shown (backlog 20)'

    # ---------------- Run 6: a time budget from the last comparable run (backlog 21) ---------------------------------
    Check ($null -ne $m9.elapsedMinutes) 'A measurement records the run''s elapsed minutes (backlog 21)'
    $past = [ordered]@{kind='run';at='2026-12-01T10:00:00Z';session='past';revision=1;graph='standard';size='medium';outcome='PASS';run='session';rounds=1;calls=4;elapsedMinutes=60;minutes=[ordered]@{builder=[ordered]@{working=40;review=10;waiting=0};tester=[ordered]@{working=30;review=5;waiting=0};reviewer=[ordered]@{working=5;review=0;waiting=50}}}
    [IO.File]::AppendAllText("$p5/.vibe-loop/measurements.jsonl",($past | ConvertTo-Json -Compress -Depth 6) + "`n")
    [IO.File]::WriteAllText("$env:VIBE_LOOP_HOME/settings.json",'{"budgetFraction":0.25}')
    $p10 = [ordered]@{run='session';skills=$prop4.skills;task='Fix the cart';criteria='1. total() of an empty cart is 0 (src/cart.js).';reason='Known files';graph='standard';size='medium'}
    function Propose21($prop) { [IO.File]::WriteAllText("$fixture/p10.json",($prop | ConvertTo-Json -Depth 5)); $o = (Loop $p5 @('-Action','Propose','-ProposalFile',"$fixture/p10.json")).out; if ($o -match 'Session ([a-f0-9]{32})') { $script:sessions += $Matches[1]; $script:s10 = $Matches[1] }; $o }
    $out = Propose21 $p10
    $ev10 = @(Get-Content "$temp/vibe-graph-$s10/events.jsonl" | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.kind -eq 'proposal' })[-1]
    Check ($out -match 'Time budget: 15 minutes \(0\.25 of the last comparable run, 60 minutes' -and $ev10.budget.minutes -eq 15 -and $ev10.budget.source -eq 'computed') 'Propose computes the budget from the last comparable run and the user-level fraction (backlog 21)'
    $cfg5 = Get-Content -Raw "$p5/.vibe-loop/checks.json" | ConvertFrom-Json; $cfg5 | Add-Member -NotePropertyName budgetFraction -NotePropertyValue 0.5 -Force
    [IO.File]::WriteAllText("$p5/.vibe-loop/checks.json",($cfg5 | ConvertTo-Json -Depth 6))
    $out = Propose21 $p10
    Check ($out -match 'Time budget: 30 minutes \(0\.5 of the last comparable run') 'The project''s fraction in checks.json comes before the user-level one (backlog 21)'
    Check ($out -match 'past timings this plan takes about 55 minutes, over its time budget of 30' -and $out -match 'one agent, the checks and one final review') 'Propose says when the team cannot fit the budget on past timings and names a smaller plan (backlog 21)'
    $over = [ordered]@{} + $p10; $over.minutesBudget = 45
    $out = Propose21 $over
    Check ($out -match 'budgetReason') 'A budget above the computed one is refused without a reason (backlog 21)'
    $over.budgetReason = 'The owner added a fifth feedback point.'
    $out = Propose21 $over
    Check ($out -match 'awaiting approval' -and $out -match 'Time budget: 45 minutes \(set by the plan') 'A budget above the computed one is accepted with a one-line reason (backlog 21)'
    $none = [ordered]@{} + $p10; $none.graph = 'investigate-first'; $none.size = 'large'
    $out = Propose21 $none
    Check ($out -match 'Time budget: none') 'With no comparable run there is no budget (backlog 21)'
    # ---------------- Run 6: no Codex CLI: the review runs as a blind Claude review ---------------------------------
    $p6 = "$fixture/run6"
    $script:rev = 1
    & "$PSScriptRoot/make-trial.ps1" -Path $p6 | Out-Null
    $null = Loop $p6 @('-Action','SaveGraph','-GraphFile',"$fixture/g5.json")
    $prop6 = [ordered]@{} + $prop4; $prop6.graph = 'one-builder'; $prop6.size = 'small'
    [IO.File]::WriteAllText("$fixture/p11.json",($prop6 | ConvertTo-Json -Depth 4))
    $r = Loop $p6 @('-Action','Propose','-ProposalFile',"$fixture/p11.json")
    $s11 = if ($r.out -match 'Session ([a-f0-9]{32})') { $Matches[1] } else { throw "No session: $($r.out)" }
    $sessions += $s11
    $null = Agent $p6 $s11 'claude-orch11' 'local_orch11' @('-Action','Approve','-Revision','1')
    Transcript 'claude-b11' 0
    $null = Agent $p6 $s11 'claude-b11' 'local_b11' @('-Action','Register','-Node','builder','-Name','VL builder')
    [IO.File]::WriteAllText("$p6/src/cart.js","function total(items) {`n  if (!items || !items.length) return 0;`n  return items.reduce((sum, item) => sum + item.price * item.qty, 0);`n}`nmodule.exports = { total };`n")
    Report $p6 $s11 'builder' 'Fixed total.'
    # PATH without any codex, with the fake claude first.
    $noCodex = @(foreach ($d in ($saved.PATH -split [IO.Path]::PathSeparator)) { if ($d -and !@('codex','codex.exe','codex.cmd' | Where-Object { [IO.File]::Exists((Join-Path $d $_)) }).Count) { $d } })
    $env:PATH = (@("$fixture/claude-only") + $noCodex) -join [IO.Path]::PathSeparator
    try {
        Queue "FINDING: src/cart.js:2 - criterion 1: the empty cart check is missing a test`nVERDICT: REVISE"
        $r = Agent $p6 $s11 'claude-b11' 'local_b11' @('-Action','Review','-Node','builder')
        $rec6 = Get-Content -Raw "$p6/.vibe-loop/sessions/$s11/r1/reviews/builder-r1-1.json" | ConvertFrom-Json
        Check ($r.out -match 'Review 1 of round 1: revise' -and $r.out -match 'FINDING: src/cart.js:2' -and $r.out -match 'blind Claude review' -and $rec6.reviewer -eq 'claude' -and $rec6.process.exe -like '*claude*' -and (@($rec6.process.args) -join ' ') -ceq '-p --no-session-persistence --tools Read,Grep,Glob --safe-mode') 'No Codex CLI: a fake claude answers, its FINDING comes back as a finding and the record names the reviewer'
        $r = Agent $p6 $s11 'claude-b11' 'local_b11' @('-Action','Review','-Node','builder')
        $rec6 = Get-Content -Raw "$p6/.vibe-loop/sessions/$s11/r1/reviews/builder-r1-2.json" | ConvertFrom-Json
        Check ($r.out -match 'Review 2 of round 1: pass' -and $rec6.reviewer -eq 'claude' -and $rec6.state -eq 'pass') 'No Codex CLI: a PASS from the blind Claude review passes'
    } finally { $env:PATH = "$fixture$([IO.Path]::PathSeparator)$($saved.PATH)" }
    # Every file and folder the kit made is named with / separators only: no backslash ends up inside a name.
    $made = @(Get-ChildItem -LiteralPath $fixture -Recurse -Force) + @(foreach ($s in $sessions) { if (Test-Path -LiteralPath "$temp/vibe-graph-$s") { Get-Item -LiteralPath "$temp/vibe-graph-$s"; Get-ChildItem -LiteralPath "$temp/vibe-graph-$s" -Recurse -Force } })
    Check ($made.Count -gt 100 -and !@($made | Where-Object { $_.Name.Contains('\') }).Count) "No file or folder name holds a backslash ($($made.Count) checked)"
} finally {
    foreach ($n in $names) { [Environment]::SetEnvironmentVariable($n,$saved[$n]) }
    foreach ($s in $sessions) { Remove-Item -LiteralPath "$temp/vibe-graph-$s" -Recurse -Force -ErrorAction SilentlyContinue }
    if (!$failures.Count) { Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Output "Fixture kept: $fixture; sessions: $($sessions -join ', ')" }
}
if ($failures.Count) { Write-Output "$($failures.Count) check(s) failed."; exit 1 }
Write-Output 'PASS: session mode driven end to end through loop.ps1 (fake codex, fake agent sessions, real checks).'
