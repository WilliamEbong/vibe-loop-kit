# Session mode actions run by agent sessions and the orchestrator (contract section 4). Dot-sourced after session.ps1.
function FindTranscript([string]$claudeId) {
    if (!$claudeId) { return '' }
    if ($env:CODEX_COMPANION_TRANSCRIPT_PATH -and [IO.File]::Exists($env:CODEX_COMPANION_TRANSCRIPT_PATH) -and [IO.Path]::GetFileNameWithoutExtension($env:CODEX_COMPANION_TRANSCRIPT_PATH) -eq $claudeId) { return $env:CODEX_COMPANION_TRANSCRIPT_PATH }
    $root = if ($env:VIBE_LOOP_CLAUDE_PROJECTS) { $env:VIBE_LOOP_CLAUDE_PROJECTS } else { Join-Path $HOME '.claude\projects' }
    if ($claudeId -notmatch '^[A-Za-z0-9-]+$' -or ![IO.Directory]::Exists($root)) { return '' }
    foreach ($d in [IO.Directory]::GetDirectories($root)) { $f = Join-Path $d "$claudeId.jsonl"; if ([IO.File]::Exists($f)) { return $f } }
    return ''
}
function RequireCaller($n) {
    $claudeId = "$env:CLAUDE_CODE_SESSION_ID"; $hostId = "$env:CLAUDE_CODE_HOST_SESSION_ID"
    if (($n.hostId -and $hostId -ne $n.hostId) -or (!$n.hostId -and $n.claudeId -and $claudeId -ne $n.claudeId)) { throw "Only the session registered for $($n.spec.id) ('$($n.session)') may record its work." }
}
# What the agents that follow a node read: its files, or its report when it owns no files (backlog 2, 19).
function OutputHash($n) { if (@($n.spec.paths).Count) { WorkHash $n -NoReport } else { WorkHash $n } }
# Backlog 2 and 19: when a node's output differs from the last one it handed over (done or Ready), the done or working
# agents that follow it are sent back in this round to check their work against it. Call before recording the new hash.
function SendDependentsBack($v,$n,[string]$hash) {
    # $history was read before this command recorded its own event, so the last match is the previous handover.
    $before = @(SinceApproval | Where-Object { $_.node -eq $n.spec.id -and $_.workHash -and (($_.kind -eq 'node' -and $_.state -eq 'done') -or $_.kind -eq 'ready') } | Select-Object -Last 1)
    if (!$before.Count -or $before[0].workHash -eq $hash) { return }
    $deps = @(WorkNodes $v | Where-Object { $_.state -in 'done','working' -and $_.go -and @($_.spec.after) -contains $n.spec.id })
    foreach ($d in $deps) {
        $file = Join-Path (RevFolder) "findings\$($d.spec.id)-r$($v.round)-after-$($n.spec.id).md"
        WriteText $file "# $($d.spec.label): check your work again`r`n`r`nThe $($n.spec.label) changed its output in round $($v.round) (its report: $(ReportFile $n.spec.id)). Your work follows it. Check your files against the new output, fix what no longer matches, then run NodeDone again.`r`n"
        NodeEvent $v $d 'fixing' "The $($n.spec.label) changed its output; sent back to check against it." @{sent=$false;file=$file;findings=@("[node:$($d.spec.id)] the $($n.spec.label) changed its output in round $($v.round)")}
    }
    if ($deps.Count) { "Sent back in this round, because they follow $($n.spec.id) and its output changed: $(@($deps | ForEach-Object { $_.spec.id }) -join ', ')." }
}
# One hash over a node's files and its report: a passing review counts only for the files it read.
function WorkHash($n,[switch]$NoReport) {
    $parts = @(foreach ($kv in ((FilesUnder $projectPath @($n.spec.paths)).GetEnumerator() | Sort-Object Key)) { "$($kv.Key)=$((Get-FileHash -LiteralPath $kv.Value).Hash)" })
    $report = ReportFile $n.spec.id
    if (!$NoReport -and [IO.File]::Exists($report)) { $parts += "report=$((Get-FileHash -LiteralPath $report).Hash)" }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return (($sha.ComputeHash($utf8.GetBytes($parts -join "`n")) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sha.Dispose() }
}
# The whole change the checks ran on: the final review may run only on those same files.
function AllWorkHash($v) { $h = foreach ($n in (WorkNodes $v)) { WorkHash $n }; ($h -join ',') }
function RequireGo($n) { if (!$n.go) { throw "Wait for the kit's go message before you start ($($n.spec.id))." } }
function NeedRunning($v) { if ($v.end) { throw "This run has ended ($($v.end.status)). Nothing more to record." } }

function RegisterAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    $name = OneLine $Name 'Name' 80
    $claudeId = "$env:CLAUDE_CODE_SESSION_ID"; $hostId = "$env:CLAUDE_CODE_HOST_SESSION_ID"
    if (!$claudeId -and !$hostId) { throw 'Register runs inside the agent session itself: no Claude Code session id was found in this shell.' }
    if (($hostId -and $hostId -eq "$($approved.orchestratorHostId)") -or ($claudeId -and $claudeId -eq "$($approved.orchestratorSessionId)")) { throw 'This is the orchestrator''s own session. Open the agent''s session and register from there.' }
    foreach ($o in $v.nodes.Values) {
        if ($o.spec.id -ne $Node -and (($hostId -and $o.hostId -eq $hostId) -or ($claudeId -and $o.claudeId -eq $claudeId))) { throw "This session is already registered as $($o.spec.id). Each node needs its own session." }
    }
    if ($n.session -and $n.state -eq 'done' -and (($hostId -and $hostId -eq $n.hostId) -or ($claudeId -and $claudeId -eq $n.claudeId))) { return "$Node is already registered as '$($n.session)' and done for round $($v.round)." }
    if ($n.session) {
        $same = if ($hostId -and $n.hostId) { $hostId -eq $n.hostId } elseif ($claudeId -and $n.claudeId) { $claudeId -eq $n.claudeId } else { $name -eq $n.session }
        $stalledOut = @($n.stalls | Where-Object { [int]$_.attempt -ge 2 -and (ParseUtc $_.utc) -gt $n.regUtc -and (ParseUtc $_.utc) -ge $n.lastUtc }).Count -and $n.state -ne 'done'
        if (!$same -and !$stalledOut) { throw "Node $Node already runs in session '$($n.session)'. Fix rounds go to that same session; a new session may take over only after the old one stalled." }
    }
    # Backlog 12: a worktree node registers from its own worktree of the project's repository; the kit records it.
    $wt = @{worktree='';branch=''}
    if ($n.spec.worktree) {
        $top = RepoTop (Get-Location).ProviderPath
        if (!$top -or (SamePath $top (RepoTop $projectPath))) { throw "$Node runs in its own worktree: open its session with use_worktree: true, then register from that worktree's folder." }
        $common = { param($d) (GitRun @('rev-parse','--path-format=absolute','--git-common-dir') $d).out }
        if (!(SamePath (& $common $top) (& $common $projectPath))) { throw "The folder $top is not a worktree of the project's repository." }
        $wt = @{worktree=$top;branch=(GitRun @('rev-parse','--abbrev-ref','HEAD') $top).out}
    }
    $n.session = $name; $n.hostId = $hostId
    $transcript = FindTranscript $claudeId
    $registeredState = if ($n.go) { 'working' } else { 'waiting' }
    NodeEvent $v $n $registeredState $(if ($n.go) { "Started in session '$name'." } else { "Registered as '$name'; waiting for the go message." }) @{registered=$true;claudeSessionId=$claudeId;transcript=$transcript;source=$(if ($transcript) { 'transcript' } else { 'self-reported' });worktree=$wt.worktree;branch=$wt.branch}
    "Registered $Node as '$name'$(if ($wt.worktree) { " (worktree $($wt.worktree), branch $($wt.branch))" })$(if (!$transcript) { ' (no transcript found: helper records will be self-reported)' }). $(if ($n.go) { "Now do your job from your brief: $(Brief $Node)" } else { "Do nothing else until the kit's go message arrives." })"
}
function HelperAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    RequireCaller $n
    RequireGo $n
    if (!$n.session) { throw "Register node $Node first." }
    if (!$State) { throw 'Helper needs -State started, finished or none.' }
    $id = if ($State -eq 'none') { '' } else { "$Helper" }
    if ($State -ne 'none' -and $id -cnotmatch '^[A-Za-z0-9_.-]{1,40}$') { throw 'Helper needs -Helper with an id of letters, digits, dot, dash or underscore.' }
    $said = OneLine $Text 'Text' 300
    $mine = @($n.helpers | Where-Object { $_.helper -eq $id })
    $open = @($mine | Where-Object { $_.state -eq 'started' }).Count - @($mine | Where-Object { $_.state -eq 'finished' }).Count
    if ($State -eq 'started' -and $open -gt 0) { throw "Helper $id is already started." }
    if ($State -eq 'finished' -and $open -le 0) { throw "Helper $id was not started." }
    Emit ([ordered]@{kind='helper';node=$Node;helper=$id;state=$State;job=$said;model='sonnet';source='self-reported';text=$said;utc=(NowUtc)})
    "Recorded helper $(if ($id) { "$id " })$State for $Node."
}
# Backlog 5: "working, next news in N minutes" while the agent waits on a long job of its own (speech, a build).
function WorkingAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    RequireCaller $n
    RequireGo $n
    if (!$n.session) { throw "Register node $Node first." }
    if ($Minutes -lt 1 -or $Minutes -gt 60) { throw 'Working needs -Minutes: Minutes must be a whole number from 1 to 60. Report again when that time is up.' }
    $said = OneLine $Text 'Text' 300
    Emit ([ordered]@{kind='busy';node=$Node;minutes=$Minutes;text=$said;utc=(NowUtc)})
    "Recorded: $Node is working ($said), next news within $Minutes minute(s). Report again with Working, or run Review or NodeDone, before then."
}
# Backlog 19: publish output as ready for the agents that follow, before this agent's review ends.
function ReadyAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    RequireCaller $n
    RequireGo $n
    if ($Node -eq 'reviewer') { throw 'The reviewer has no agents that follow it.' }
    if (!$n.session) { throw "Register node $Node first." }
    if ($n.state -eq 'done') { return "$Node is already done; the agents that follow it can start." }
    $report = ReportFile $Node
    if (![IO.File]::Exists($report) -or ![IO.File]::ReadAllText($report).Trim()) { throw "Write your report first: $report. The agents that follow you read it when they start." }
    MergeNode $v $n
    $said = OneLine $Text 'Text' 300
    $hash = OutputHash $n
    Emit ([ordered]@{kind='ready';node=$Node;round=$v.round;workHash=$hash;text=$said;utc=(NowUtc)})
    Log2 'done' "$Node published its output as ready for the agents that follow it: $said"
    SendDependentsBack $v $n $hash
    "Recorded: $Node's output is ready for the agents that follow it ($said). Finish your review and NodeDone as usual; if your output changes after this, the kit sends those agents back to check against it."
}
function ReviewAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    RequireCaller $n
    RequireGo $n
    if ($Node -eq 'reviewer') { throw 'The reviewer records a verdict with -Action ReviewerVerdict; the final Codex review covers the whole change.' }
    if (!$n.session) { throw "Register node $Node first." }
    if (!$n.spec.review) { throw "Review is off for $Node in this plan; run NodeDone." }
    if ($n.state -eq 'done') { throw "$Node is done for round $($v.round)." }
    MergeNode $v $n
    $r = $v.round
    $k = 1 + @($n.reviews | Where-Object { [int]$_.round -eq $r -and $_.state -ne 'running' }).Count
    $cap = 1 + [int]$v.team.fixRounds
    # The cap is enforced: once this round's reviews ended held, no more Codex reviews in this round.
    $lastDone = @($n.reviews | Where-Object { [int]$_.round -eq $r -and $_.state -ne 'running' } | Select-Object -Last 1)
    # Files fixed after a held review may be reviewed once more; otherwise NodeDone and Checks refuse the changed files while Review refuses the cap.
    $heldRec = if ($lastDone.Count -and $lastDone[0].state -eq 'held' -and $lastDone[0].file -and [IO.File]::Exists($lastDone[0].file)) { (FileText $lastDone[0].file) | ConvertFrom-Json } else { $null }
    # A node the kit itself sent back (state fixing) may always be reviewed.
    # Only one closing review: without this bound agents looped (seven reviews in one round) because Codex always finds something.
    $heldCount = @($n.reviews | Where-Object { [int]$_.round -eq $r -and $_.state -eq 'held' }).Count
    # Owner grant: the owner may allow one more review for the nodes named, one per line, in owner-extra-review.txt in the revision folder. Each line is used once.
    $grantFile = Join-Path (RevFolder) 'owner-extra-review.txt'; $granted = $false
    $wouldHold = $lastDone.Count -and $lastDone[0].state -eq 'held' -and $n.state -ne 'fixing' -and ($heldCount -ge 2 -or !$heldRec -or $heldRec.workHash -eq (WorkHash $n))
    # The grant is spent only when it lifts a hold, never on a review that was allowed anyway.
    if ($wouldHold -and [IO.File]::Exists($grantFile)) { $grantNames = @([IO.File]::ReadAllLines($grantFile) | ForEach-Object { $_.Trim() } | Where-Object { $_ }); if ($Node -in $grantNames) { $granted = $true; $grantRest = [System.Collections.Generic.List[string]]$grantNames; [void]$grantRest.Remove($Node); [IO.File]::WriteAllLines($grantFile, $grantRest) } }
    if ($wouldHold -and !$granted) { throw "You have used the $cap Codex review(s) this round allows, and the last finding is held for the owner. Do not review again and do not edit your files or report again: run NodeDone; the held finding goes to the owner." }
    $base = Join-Path (RevFolder) "reviews\$Node-r$r-$k"
    Emit ([ordered]@{kind='review';node=$Node;round=$r;n=$k;state='running';pid=$PID;findings=@();file="$base.json";text="The kit is running Codex on this agent's work.";utc=(NowUtc)})
    NodeEvent $v $n 'reviewing' "Codex review $k of round $r."
    $lock.Dispose()
    $workHash = WorkHash $n
    $report = ReportFile $Node
    # Backlog 16: after the first review in a round, a review verifies the earlier findings and reads only what changed since.
    $prior = @($n.reviews | Where-Object { [int]$_.round -eq $r -and $_.state -in 'revise','held','pass' } | Select-Object -Last 1)
    $priorDir = if ($prior.Count) { ReviewedDir $Node $r ([int]$prior[0].n) } else { '' }
    $since = $priorDir -and [IO.Directory]::Exists($priorDir)
    $earlier = @($n.reviews | Where-Object { [int]$_.round -eq $r -and $_.state -in 'revise','held' } | ForEach-Object { @($_.findings) } | Where-Object { $_ })
    $prompt = @("Independent review of one agent's work in a larger change. You did not write it; assume it is broken. Read only.",
        $(if ($since) { "This is review $k of round $r. Verify these earlier findings: $(if ($earlier.Count) { $earlier -join ' | ' } else { 'none' }). Judge only the lines changed since the last review, shown below; do not raise new findings on lines that did not change." } else { '' }),
        "Task: $($v.proposal.task)", "Acceptance criteria: $($v.proposal.text)",
        "This agent ($($n.spec.label)) owns $(if (@($n.spec.paths).Count) { @($n.spec.paths) -join ', ' } else { 'no project files' }). Its job: $($n.spec.job)",
        "Its report: $(if ([IO.File]::Exists($report)) { [IO.File]::ReadAllText($report) } else { '(not written yet)' })",
        $(if ($n.file -and [IO.File]::Exists($n.file)) { "This round reopened the agent with these findings; check each is fixed:`n$([IO.File]::ReadAllText($n.file))" } else { '' }),
        $(if ($since) { 'Changes in its paths since the last review:' } else { 'Changes in its paths since the run started:' })) -join "`n"
    $rec = KitCodexChunked $prompt @(DiffChunks @($n.spec.paths) 150000 $(if ($since) { $priorDir } else { BaselineDir })) "$(GapNoteText)`n$ReviewProtocol $NodeReviewRule" $base
    # A finding that names no criterion, or a new one on a file unchanged since the last review, is a note (backlog 16).
    $changedSince = if ($since) { @((DiffChunks @($n.spec.paths) 150000 $priorDir) -join "`n" | Select-String '(?m)^=== (\S+)' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value }) } else { @() }
    # A finding's file as Codex wrote it (backticks, bold, .\ or backslashes) compared in the diff's own form.
    $fileOf = { param($t) if ($t -match '^\s*([^\s:]+)') { (($Matches[1] -replace '[`*]','') -replace '\\','/') -replace '^(\./)+','' } else { '' } }
    $earlierFiles = @($earlier | ForEach-Object { & $fileOf $_ })
    # A finding on a file this round was reopened for keeps blocking, criterion or not.
    $reopenedFiles = @(if ($n.file -and [IO.File]::Exists($n.file)) { [regex]::Matches([IO.File]::ReadAllText($n.file),'[\w.\-]+(?:/[\w.\-]+)+') | ForEach-Object { $_.Value } })
    # The same finding test as the final review (review fix 5); no format fail-safe here: the final review still reads
    # the whole change, and a node review's unformatted findings stay notes so its rounds converge (backlog 16).
    $kept = @(); foreach ($f in @($rec.findings)) {
        $file = & $fileOf $f
        if (!(FinalFindingBlocks $f $v.proposal.task) -and $file -notin $reopenedFiles) { $rec.notes += "Not blocking (cites no criterion or owner's words, or no place): $f" }
        elseif ($since -and $file -notin $changedSince -and $file -notin $earlierFiles) { $rec.notes += "Not blocking (new finding on lines unchanged since the last review): $f" }
        else { $kept += $f }
    }
    $rec.findings = @($kept)
    if ($rec.state -eq 'revise' -and !$kept.Count) { $rec.state = 'pass' }
    $final = if ($rec.state -eq 'revise' -and $k -ge $cap) { 'held' } else { $rec.state }
    if ((WorkHash $n) -ne $workHash) { $final = 'stale'; $rec.reason = 'the files changed while Codex was reviewing them' }
    if ($final -in 'pass','revise','held') { CopySnapshot @($n.spec.paths) (ReviewedDir $Node $r $k) }
    # A BAN idea is worth proving only when it matches the reviewed text now (fail before).
    $ideas = @(foreach ($b in $rec.bans) { $hits = @(); try { $hits = @(BanHits $b.pattern @($n.spec.paths)) } catch { }; [ordered]@{pattern=$b.pattern;message=$b.message;matchedBefore=$(if ($hits.Count) { $hits[0] } else { '' })} })
    WriteText "$base.json" (JsonOut ([ordered]@{node=$Node;round=$r;n=$k;state=$final;reason=$rec.reason;reviewer=$rec.process.reviewer;findings=@($rec.findings);notes=@($rec.notes);bans=@($ideas);workHash=$workHash;process=$rec.process;processes=@($rec.processes)}))
    if ($final -in 'revise','held') {
        CopySnapshot @($n.spec.paths) (Join-Path $dir "prefix-r$($v.revision)\$Node-r$r-$k")
        AddGapRow "$($n.spec.kind) self-check" "$($rec.findings[0])" @() "$Node-review"
    }
    $said = switch ($final) { 'pass' { 'Codex passed it.' } 'revise' { "Codex found $($rec.findings.Count) problem(s)." } 'held' { "Codex still found $($rec.findings.Count) problem(s) after $cap review(s) this round; they are held for the owner." } 'stale' { 'Your files changed while Codex was reviewing them, so this review does not count. Run Review again.' } default { "Codex review unavailable: $($rec.reason)." } }
    if ($rec.process.reviewer -eq 'claude') { $said += ' (No Codex CLI: a blind Claude review ran instead.)' }
    Emit ([ordered]@{kind='review';node=$Node;round=$r;n=$k;state=$final;findings=@($rec.findings | Select-Object -First 20);notes=@($rec.notes);bans=@($ideas | Where-Object { SafeCommandText $_.pattern } | ForEach-Object { $_.pattern });file="$base.json";text=$said;utc=(NowUtc)})
    NodeEvent $v $n $(if ($final -eq 'revise') { 'fixing' } else { 'working' }) $said @{sent=$true}
    "Review $k of round ${r}: $final. $said"
    $rec.findings | ForEach-Object { "FINDING: $_" }
    if ($final -in 'revise','stale') { 'Confirm each finding against the code, fix what is real, then run Review again.' }
    else { "Next: $(KitLine 'NodeDone' "-Node $Node -Text '<one-line summary>'")" }
}
# Backlog 12: bring a worktree node's committed branch into the project folder (at Review and NodeDone, so before any
# agent that follows it gets its go, and again in fix rounds). Per file changed on the branch since the last merge:
# take the branch's file when the project's copy is unchanged since then (or already equal, or the node settled a
# conflict on it); otherwise it is a conflict, nothing is written, and the node gets it back as a finding. The kit
# writes working files only (git restore --worktree): no commit, no merge commit, no index change in the project.
function MergeNode($v,$n) {
    if (!$n.spec.worktree) { return }
    if (!$n.worktree -or ![IO.Directory]::Exists($n.worktree)) { throw "No worktree is recorded for $($n.spec.id). Register again from your worktree folder." }
    $paths = @($n.spec.paths)
    $dirty = GitRun (@('status','--porcelain','--') + $paths) $n.worktree
    if ($dirty.out) { throw "Commit your work in your worktree first (git add $($paths -join ' '); git commit -m '<what>'), then run this again. Not committed: $(@($dirty.out -split '\r?\n' | Select-Object -First 5) -join '; ')" }
    $head = (GitRun @('rev-parse','HEAD') $n.worktree).out
    $from = if ($n.merged) { $n.merged } else { (GitRun @('merge-base','HEAD',$head)).out }
    if (!$head -or !$from) { throw "The kit could not read the branch of $($n.spec.id) in $($n.worktree)." }
    if ($head -eq $from) { return }
    $changed = @(((GitRun (@('-c','core.quotePath=false','diff','--name-only','--no-renames',$from,$head,'--') + $paths)).out -split '\r?\n') | Where-Object { $_ })
    $take = @(); $conflicts = @()
    foreach ($rel in $changed) {
        $full = Join-Path $projectPath ($rel -replace '/','\')
        $base = (GitRun @('rev-parse','--verify','-q',"${from}:$rel")).out
        $theirs = (GitRun @('rev-parse','--verify','-q',"${head}:$rel")).out
        $ours = if ([IO.File]::Exists($full)) { (GitRun @('hash-object','--',$rel)).out } else { '' }
        if ($ours -eq $theirs) { continue }
        if ($ours -eq $base -or $rel -in @($n.conflicts)) { $take += [pscustomobject]@{rel=$rel;full=$full;gone=!$theirs} } else { $conflicts += $rel }
    }
    if ($conflicts.Count) {
        $text = "merge conflict: $($conflicts -join ', ') changed both on branch $($n.branch) and in the project folder since the last merge. Decide each file's content in your worktree (compare the project folder's copy), commit, and run Review again: the kit then takes your committed file."
        Emit ([ordered]@{kind='merge';node=$n.spec.id;state='conflict';branch=$n.branch;commit=$head;files=@($conflicts);text=$text;utc=(NowUtc)})
        NodeEvent $v $n 'fixing' 'Merge conflict; sent back to the agent.' @{sent=$true;findings=@("[node:$($n.spec.id)] $text")}
        Log2 'failed' "Merge of $($n.spec.id)'s branch $($n.branch) stopped on a conflict in $($conflicts -join ', ')."
        throw "FINDING: [node:$($n.spec.id)] $text"
    }
    foreach ($c in $take) {
        if ($c.gone) { if ([IO.File]::Exists($c.full)) { [IO.File]::Delete($c.full) }; continue }
        $res = GitRun @('restore',"--source=$head",'--worktree','--',$c.rel)
        if ($res.exit -ne 0) { throw "The kit could not merge $($c.rel) from branch $($n.branch): $($res.err)" }
    }
    Emit ([ordered]@{kind='merge';node=$n.spec.id;state='merged';branch=$n.branch;commit=$head;from=$from;files=@($take | ForEach-Object { $_.rel });text="Merged $($take.Count) file(s) from branch $($n.branch).";utc=(NowUtc)})
    Log2 'done' "Merged $($n.spec.id)'s branch $($n.branch) into the project folder ($($take.Count) file(s))."
}
function NodeDoneAction {
    $v = View; NeedRunning $v
    $n = NodeOf $v $Node
    RequireCaller $n
    RequireGo $n
    if ($Node -eq 'reviewer') { throw 'The reviewer finishes with -Action ReviewerVerdict.' }
    if (!$n.session) { throw "Register node $Node first." }
    if ($n.state -eq 'done') { return "$Node is already done for round $($v.round)." }
    MergeNode $v $n
    $report = ReportFile $Node
    if (![IO.File]::Exists($report) -or ![IO.File]::ReadAllText($report).Trim()) { throw "Write your report first: $report" }
    if ($n.spec.review) {
        $last = @($n.reviews | Where-Object { [int]$_.round -eq $v.round -and $_.state -ne 'running' } | Select-Object -Last 1)
        if (!$last.Count) { throw "No Codex review record for $Node in round $($v.round). Run: $(KitLine 'Review' "-Node $Node")" }
        if ($last[0].state -in 'revise','stale' -or $n.state -in 'fixing','reviewing') { throw 'Your last review found problems, is still running, or findings were sent to you after it. Fix them and run Review again.' }
        $record = if ($last[0].file -and [IO.File]::Exists($last[0].file)) { (FileText $last[0].file) | ConvertFrom-Json } else { $null }
        if (!$record -or $record.state -ne $last[0].state) { throw "The review record $($last[0].file) is missing or does not match. Run Review again." }
        if ($record.process -and $record.process.outSha256 -and (![IO.File]::Exists($record.process.outFile) -or (Get-FileHash -LiteralPath $record.process.outFile).Hash -ne $record.process.outSha256)) { throw 'The Codex answer behind your last review changed or is missing. Run Review again.' }
        if ($record.workHash -ne (WorkHash $n)) { throw 'Your files or report changed after your last review. Run Review again so Codex sees what you hand over.' }
    }
    $summary = OneLine $Text 'Text' 300 -Optional
    $lock.Dispose()
    if ($Test) { ProveTest $v $n $Test }
    $ideas = @(Get-ChildItem -LiteralPath (Join-Path (RevFolder) 'reviews') -Filter "$Node-r*.json" -ErrorAction SilentlyContinue | ForEach-Object { ((FileText $_.FullName) | ConvertFrom-Json).bans } | Where-Object { $_ })
    if ($ideas.Count) { ProveBans $ideas @($n.spec.paths) "$Node-review" }
    $hash = OutputHash $n
    NodeEvent $v $n 'done' $(if ($summary) { $summary } else { 'Done.' }) @{workHash=$hash}
    "Done: $Node, round $($v.round). Stay available: findings may come back to this session."
    SendDependentsBack $v $n $hash
}
function ChecksAction {
    $v = View; NeedRunning $v
    $r = $v.round
    $pending = @(WorkNodes $v | Where-Object { $_.state -ne 'done' })
    if ($pending.Count) { throw "Not every agent is done: $(@($pending | ForEach-Object { $_.spec.id }) -join ', ')." }
    if ($v.gates["checks/$r"] -eq 'running') { throw "The checks are already running for round $r." }
    $hashes = NodeHashes $v
    $stale = @(foreach ($n in (WorkNodes $v)) {
        if (!$n.spec.review) { continue }
        $last = @($n.reviews | Where-Object { $_.state -in 'pass','held','unavailable' } | Select-Object -Last 1)
        $rec = if ($last.Count -and $last[0].file -and [IO.File]::Exists($last[0].file)) { (FileText $last[0].file) | ConvertFrom-Json } else { $null }
        if (!$rec -or $rec.workHash -ne $hashes[$n.spec.id]) { $n }
    })
    if ($stale.Count) {
        foreach ($n in $stale) {
            $file = Join-Path (RevFolder) "findings\$($n.spec.id)-r$r-changed.md"
            WriteText $file "# $($n.spec.label): review again`r`n`r`nYour files or report changed after your last Codex review. Run Review and NodeDone again so the review covers what you hand over.`r`n"
            NodeEvent $v $n 'fixing' 'Files changed after its review; sent back to review again.' @{sent=$false;file=$file;findings=@('Files changed after the last review.')}
        }
        throw "Files changed after their review: $(@($stale | ForEach-Object { $_.spec.id }) -join ', '). They are sent back to review again; run Next."
    }
    if ($v.gates["checks/$r"] -eq 'pass') { return "The checks already passed in round $r." }
    $hashBefore = @($hashes.Values) -join ','
    $cfg = SessionCfg
    if (!@(BoundChecks).Count) { throw 'checks.json has no confirmed checks.' }
    Emit ([ordered]@{kind='gate';gate='checks';state='running';pid=$PID;round=$r;findings=@();text='The kit is running the checks.';utc=(NowUtc)})
    $lock.Dispose()
    $failed = @(); $lines = @()
    foreach ($c in @(BoundChecks)) {
        try { $res = RunOneCheck $c } catch {
            $why = "check $($c.id) could not start: $($_.Exception.Message)"
            Emit ([ordered]@{kind='gate';gate='checks';state='blocked';round=$r;findings=@($why);text=$why;utc=(NowUtc)})
            $lock = $null; Log2 'blocker' $why
            VibeNotify $kit $dir "blocked/$($v.revision)/checks-$r" 'Vibe Loop: blocked' $why
            throw "$why Tell the owner; run the checks again once it is installed."
        }
        $file = Join-Path (RevFolder) "checks\r$r-$($c.id -replace '[^A-Za-z0-9_.-]','_').txt"
        WriteText $file "command: $($c.exe) $(@($c.args) -join ' ')`r`nexit: $($res.exit)`r`n`r`n$($res.stdout)`r`n$($res.stderr)"
        $lines += "$($c.id): exit $($res.exit) ($file)"
        if ($res.exit -ne 0) {
            $tail = @("$($res.stdout)`n$($res.stderr)" -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 12) -join ' | '
            # The output's paths come first, so they decide the owner; the command's own paths (a check script) come next.
            $failed += "check $($c.id) exited $($res.exit): $(FindingText "$tail (command: $($c.exe) $(@($c.args) -join ' '))" 700)"
        }
    }
    # Backlog 6: built output older than its declared source (checks.json artifacts: [{output, source}]) fails.
    foreach ($a in @((SessionCfg).artifacts | Where-Object { $_ })) {
        $outRel = RelPath "$($a.output)" 'checks.json artifacts output'; $srcRel = RelPath "$($a.source)" 'checks.json artifacts source'
        $newest = { param($rels) (FilesUnder $projectPath $rels).GetEnumerator() | ForEach-Object { [pscustomobject]@{rel=$_.Key;utc=[IO.File]::GetLastWriteTimeUtc($_.Value)} } | Sort-Object utc | Select-Object -Last 1 }
        $src = & $newest @($srcRel); if (!$src) { continue }
        $built = & $newest @($outRel)
        if (!$built) { $failed += "stale output: $outRel is missing, but its source $($src.rel) exists; build it (artifacts check in checks.json)" }
        elseif ($built.utc -lt $src.utc) { $failed += "stale output: $($built.rel) (the newest file in $outRel) is older than its source $($src.rel); build it again (artifacts check in checks.json)" }
    }
    $hits = @()
    $bans = @(ActiveBans)
    foreach ($b in $bans) {
        $scope = if (@($b.paths | Where-Object { $_ }).Count) { @(foreach ($bp in @($b.paths | Where-Object { $_ })) { try { RelPath "$bp" "ban $($b.id)" } catch { } }) } else { @(AllPaths $v.graph) }
        try { foreach ($h in (BanHits $b.pattern $scope)) { $hits += (FindingText "$h - ban $($b.id): $($b.message) Fix: $($b.fix)" 400) } } catch { $hits += "ban $($b.id) could not be evaluated; fix its pattern or set it off" }
    }
    $summary = Join-Path (RevFolder) "checks\r$r.txt"
    WriteText $summary (($lines + $hits) -join "`r`n")
    Emit ([ordered]@{kind='gate';gate='bans';state=$(if ($hits.Count) { 'fail' } else { 'pass' });round=$r;findings=@($hits | Select-Object -First 20);file=$summary;text="$($bans.Count) active ban(s), $($hits.Count) hit(s).";utc=(NowUtc)})
    if ((AllWorkHash $v) -ne $hashBefore) { $failed += 'the checks changed project files the agents own; a check must not edit the work it checks' }
    $all = @($failed) + @($hits)
    Emit ([ordered]@{kind='gate';gate='checks';state=$(if ($all.Count) { 'fail' } else { 'pass' });round=$r;workHash=$hashBefore;nodeHashes=$hashes;findings=@($all);file=$summary;text=$(if ($all.Count) { "$($all.Count) failure(s)." } else { "All $(@(BoundChecks).Count) check(s) passed." });utc=(NowUtc)})
    $lines
    if (!$all.Count) { Log2 'done' "Checks passed in round $r."; 'PASS. Next: run -Action Next (the reviewer, or in a plan without one the final review, is next).'; return }
    $all
    RouteFindings $v $all $(if ($failed.Count) { 'checks' } else { 'bans' }) @(WorkNodes $v | Where-Object { $_.spec.review } | ForEach-Object { "$($_.spec.id)-review" })
}
function ReviewerVerdictAction {
    $v = View; NeedRunning $v
    $r = $v.round
    $n = $v.nodes['reviewer']
    if (!$n.session) { throw 'Register the reviewer first.' }
    RequireCaller $n
    # Backlog 3: a finding the reviewer adds after its failure was routed (the next round has started) is accepted and
    # routed in that round, not dropped.
    if ($Verdict -eq 'fail' -and $TextFile -and $r -gt 1 -and $v.gates["reviewer/$($r - 1)"] -eq 'fail' -and !($n.go -and $n.goRound -eq $r) -and !$v.gates["reviewer/$r"]) {
        $body = FileText (Resolve-Path -LiteralPath $TextFile).Path
        $late = @($body -split '\r?\n' | Where-Object { $_ -cmatch '^\s*FINDING:\s*\S' } | ForEach-Object { FindingText ($_ -creplace '^\s*FINDING:\s*','') 400 })
        if (!$late.Count) { throw 'A late fail verdict needs at least one line FINDING: <path>:<line> - <problem>.' }
        $file = Join-Path (RevFolder) "reviews\reviewer-r$($r - 1)-late-$([DateTime]::UtcNow.ToString('HHmmssfff')).md"
        WriteText $file $body
        Emit ([ordered]@{kind='gate';gate='reviewer';state='fail';round=$r - 1;late=$true;findings=@($late);file=$file;text="The reviewer added $($late.Count) finding(s) after round $r started.";utc=(NowUtc)})
        "Late finding(s) from the round $($r - 1) review accepted."
        RouteFindings $v $late 'reviewer' @(@(WorkNodes $v | Where-Object { $_.spec.review } | ForEach-Object { "$($_.spec.id)-review" }) + 'checks') -SameRound
        return
    }
    if (!($n.go -and $n.goRound -eq $r)) { throw "Wait for the kit's go message for round $r." }
    if ($v.gates["checks/$r"] -ne 'pass') { throw "The checks have not passed in round $r yet. Wait to be asked." }
    if ($v.gates["reviewer/$r"]) { throw "The reviewer verdict for round $r is already recorded." }
    if ($Verdict -notin 'pass','fail') { throw 'ReviewerVerdict needs -Verdict pass or fail.' }
    if (!$TextFile) { throw 'ReviewerVerdict needs -TextFile with your verdict.' }
    $body = FileText (Resolve-Path -LiteralPath $TextFile).Path
    $findings = @($body -split '\r?\n' | Where-Object { $_ -cmatch '^\s*FINDING:\s*\S' } | ForEach-Object { FindingText ($_ -creplace '^\s*FINDING:\s*','') 400 })
    if (!$body.Trim()) { throw 'The verdict file is empty. Say what you checked and how.' }
    if ($Verdict -eq 'pass' -and $body -match '(?im)^\s*(VERDICT:\s*(FAIL|REVISE)|BLOCKED:)') { throw 'Your verdict file says FAIL, REVISE or BLOCKED. Record fail, or fix the file.' }
    if ($Verdict -eq 'pass' -and $body -match '(?im)^\s*SKIPPED:') { throw 'Your verdict lists SKIPPED items. A pass cannot skip; record fail, or run them.' }
    if ($Verdict -eq 'pass' -and $body -notmatch '(?im)^[ \t]*EVIDENCE:[ \t]*\S') { throw "A pass needs at least one line 'EVIDENCE: <check or command> <result>' for what you confirmed." }
    $badEvidence = @($body -split '\r?\n' | Where-Object { $_ -match '^[ \t]*EVIDENCE:' -and ($_ -notmatch '(?i)\bexit:?[ \t]*0\b' -or $_ -match '(?i)\bexit:?[ \t]*(?!0\b)\d+') })
    if ($Verdict -eq 'pass' -and $badEvidence.Count) { throw "Each EVIDENCE line must name the command, say 'exit 0' and name no other exit code (put an expected failing check under NOTES). Not accepted: $($badEvidence[0].Trim())" }
    if ($Verdict -eq 'pass' -and $findings.Count) { throw 'A pass verdict cannot hold FINDING lines. Record fail, or remove them.' }
    if ($Verdict -eq 'fail' -and !$findings.Count) { throw 'A fail verdict needs at least one line FINDING: <path>:<line> - <problem>.' }
    $file = Join-Path (RevFolder) "reviews\reviewer-r$r.md"
    WriteText $file $body
    Emit ([ordered]@{kind='gate';gate='reviewer';state=$Verdict;round=$r;findings=@($findings);file=$file;text=$(if ($Verdict -eq 'pass') { 'The reviewer passed it.' } else { "The reviewer found $($findings.Count) problem(s)." });utc=(NowUtc)})
    NodeEvent $v $n 'done' "Verdict for round ${r}: $Verdict."
    if ($Verdict -eq 'pass') { Log2 'done' "Reviewer passed round $r."; return 'Recorded: pass. The orchestrator runs the final Codex review next.' }
    'Recorded: fail.'
    RouteFindings $v $findings 'reviewer' @(@(WorkNodes $v | Where-Object { $_.spec.review } | ForEach-Object { "$($_.spec.id)-review" }) + 'checks')
}
# Files changed after the checks (or during the final review): those nodes go back through review, then the checks.
function SendBackChanged($v,$nodes,[string]$when) {
    $findings = @(foreach ($n in $nodes) { "[node:$($n.spec.id)] the $($n.spec.label)'s files changed $when; review them again" })
    Emit ([ordered]@{kind='gate';gate='final-review';state='fail';round=$v.round;findings=@($findings);text="Files changed $when; sent back.";utc=(NowUtc)})
    "Files changed $when in: $(@($nodes | ForEach-Object { $_.spec.id }) -join ', ')."
    RouteFindings $v $findings 'final-review' @('checks')
}
function FinalReviewAction {
    $v = View; NeedRunning $v
    $r = $v.round
    $hasReviewer = [bool]$v.nodes['reviewer']
    if ($hasReviewer -and $v.gates["reviewer/$r"] -ne 'pass') { throw "The reviewer has not passed round $r yet." }
    if ($v.gates["final-review/$r"] -eq 'running') { throw "The final review is already running for round $r." }
    $checked = @(SinceApproval | Where-Object { $_.kind -eq 'gate' -and $_.gate -eq 'checks' -and [int]$_.round -eq $r -and $_.state -eq 'pass' } | Select-Object -Last 1)
    $changed = if ($checked.Count) { @(ChangedNodes $v $checked[0].nodeHashes (NodeHashes $v)) } else { @() }
    if (!$checked.Count) { throw "The checks have not passed in round $r." }
    if ($changed.Count) { return (SendBackChanged $v $changed 'after the checks passed') }
    $base = Join-Path (RevFolder) "reviews\final-review-r$r"
    Emit ([ordered]@{kind='gate';gate='final-review';state='running';pid=$PID;round=$r;findings=@();file="$base.json";text='The kit is running the final Codex review.';utc=(NowUtc)})
    $lock.Dispose()
    $limit = [int](SessionCfg).maxRounds; if ($limit -lt 1) { $limit = 3 }
    # Rounds follow gain: after a final review that sent work back, the next one covers those targets and the lines
    # changed since; areas it called fine are frozen.
    $lastFail = @(for ($k = $r - 1; $k -ge 1; $k--) { if ($v.gates["final-review/$k"] -eq 'fail' -and [IO.Directory]::Exists((ReviewedDir 'final-review' $k 1))) { $k; break } })
    $verify = [bool]$lastFail.Count
    $earlier = @(if ($verify) { $v.gateFindings["final-review/$($lastFail[0])"] | Where-Object { $_ } })
    $diffBase = if ($verify) { ReviewedDir 'final-review' $lastFail[0] 1 } else { BaselineDir }
    $prevRec = if ($verify -and [IO.File]::Exists((Join-Path (RevFolder) "reviews\final-review-r$($lastFail[0]).json"))) { (FileText (Join-Path (RevFolder) "reviews\final-review-r$($lastFail[0]).json")) | ConvertFrom-Json } else { $null }
    $prevFine = @(if ($prevRec) { @($prevRec.fine) | Where-Object { $_ } })
    $reports = @(foreach ($n in (WorkNodes $v)) { $f = ReportFile $n.spec.id; "--- $($n.spec.label):`n$(if ([IO.File]::Exists($f)) { [IO.File]::ReadAllText($f) })" }) -join "`n"
    $checksFile = $v.gateFiles["checks/$r"]
    $prompt = @('Final review of a whole change that passed its checks. You did not write it; read only.',
        "The owner's request, in their words: $($v.proposal.task)", "Acceptance criteria: $($v.proposal.text)",
        'Decide whether the product does what the owner asked: the criteria first, then the request as a whole.',
        "Check results:`n$(if ($checksFile -and [IO.File]::Exists($checksFile)) { [IO.File]::ReadAllText($checksFile) })",
        $(if ($hasReviewer) { "Reviewer's verdict:`n$(FileText (Join-Path (RevFolder) "reviews\reviewer-r$r.md"))" } else { '' }), "Agent reports:`n$reports",
        $(if ($verify) { "This round worked only on these targets: $($earlier -join ' | '). Check each, and judge the lines changed since the last final review, shown below. Raise a new finding only on a changed line or in a targeted area.$(if ($prevFine.Count) { " Already fine, not to be reworked: $($prevFine -join '; ')." })" } else { '' }),
        $(if ($verify) { 'Changes since the last final review:' } else { 'All changes since the run started:' })) -join "`n"
    $rec = KitCodexChunked $prompt @(DiffChunks @(AllPaths $v.graph) 150000 $diffBase) "$(GapNoteText)`n$FinalProtocol" $base
    $during = @(ChangedNodes $v $checked[0].nodeHashes (NodeHashes $v))
    if ($during.Count) { WriteText "$base.json" (JsonOut ([ordered]@{node='final-review';round=$r;n=1;state='stale';reason='files changed during the review';findings=@();bans=@();process=$rec.process;processes=@($rec.processes)})); return (SendBackChanged $v $during 'while the final review read them') }
    # D2: findings that cite no criterion or owner's words, or no place, become notes; in a verification round so does a
    # new finding on a file that did not change since the last final review.
    $fileOf = { param($t) if ($t -match '^\s*([^\s:]+)') { (($Matches[1] -replace '[`*]','') -replace '\\','/') -replace '^(\./)+','' } else { '' } }
    $changedFiles = if ($verify) { @((DiffChunks @(AllPaths $v.graph) 150000 $diffBase) -join "`n" | Select-String '(?m)^=== (\S+)' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value }) } else { @() }
    $earlierFiles = @($earlier | ForEach-Object { & $fileOf $_ })
    $formatOk = FindingsFormatOk $rec $v.proposal.task
    $kept = @(); foreach ($f in @($rec.findings)) {
        $file = & $fileOf $f
        if ($formatOk -and !(FinalFindingBlocks $f $v.proposal.task)) { $rec.notes += "Not blocking (cites no criterion or owner's words, or no place): $f" }
        elseif ($formatOk -and $verify -and $file -ne 'visible' -and $file -notin $changedFiles -and $file -notin $earlierFiles) { $rec.notes += "Not blocking (new finding on lines unchanged since the last final review): $f" }
        else { $kept += $f }
    }
    $rec.findings = @($kept)
    if ($rec.state -eq 'revise' -and !$kept.Count) { $rec.state = 'pass' }
    # Rounds follow gain: rank what is left; another round only for a blocking finding or a high-gain item, and only
    # on the top areas (at most three). Fine areas that did not change are frozen.
    $frozen = @($prevFine | ForEach-Object { AreaOf $_ } | Where-Object { $fa = $_; $fa -and !@($changedFiles | Where-Object { Under $_ $fa }).Count })
    # Round 1 is the build: "BUILT: no" is a blocking defect even when no finding names it.
    $k1 = Round1Pass
    if (!$k1 -and "$($rec.built)" -like 'no*' -and !$rec.findings.Count) { $rec.findings = @("visible: the plan - criterion 1: not built to plan: $($rec.built -replace '^no:?\s*','')"); $rec.state = 'revise' }
    $items = @(GainItems $rec $frozen)
    $built = ''
    if (!$k1) {
        # Still round 1: every blocking finding goes back (a repair pass), never only the top three; improvement waits.
        $built = if ($rec.findings.Count) { "no: $(@($rec.findings).Count) blocking defect(s)" } elseif ($rec.state -eq 'unavailable') { 'not checked: the final review did not run' } else { 'yes' }
        if (!$rec.findings.Count -and $rec.state -ne 'unavailable') { $e1 = [ordered]@{kind='round1';pass=$r;text='Round 1 is finished: built to plan, checks pass, no blocking defect.';utc=(NowUtc)}; Emit $e1; $script:history = @($script:history) + @([pscustomobject]$e1); $k1 = $r }
    }
    $loopRound = if ($k1) { 1 + $r - $k1 } else { 1 }
    $repairing = !$k1 -and $rec.findings.Count
    $targets = @(if ($repairing) { $rec.findings } elseif ($rec.state -ne 'unavailable') { TopTargets $items })
    $again = $targets.Count -and $(if ($repairing) { $r -lt 1 + (RepairLimit) } else { $loopRound -lt $limit })
    $unfinished = $repairing -and !$again
    $moved = @(if ($prevRec) { "blocking findings $(@($prevRec.findings).Count) -> $(@($rec.findings).Count)"; "high-gain items $(@(@($prevRec.items) | Where-Object { $_.gain -eq 'high' }).Count) -> $(@($items | Where-Object { $_.gain -eq 'high' }).Count)" })
    $moved += @(@(1..([Math]::Max(1,$r) - 1) | Where-Object { $v.gates["checks/$_"] -eq 'fail' }) | Select-Object -Last 1 | ForEach-Object { "the checks pass again (they failed in round $_)" })
    $summary = RoundSummary $v $r $items $earlier $moved $built
    if ($rec.state -in 'pass','revise') { CopySnapshot @(AllPaths $v.graph) (ReviewedDir 'final-review' $r 1) }
    $ideas = @(foreach ($b in $rec.bans) { $hits = @(); try { $hits = @(BanHits $b.pattern @(AllPaths $v.graph)) } catch { }; [ordered]@{pattern=$b.pattern;message=$b.message;matchedBefore=$(if ($hits.Count) { $hits[0] } else { '' })} })
    WriteText "$base.json" (JsonOut ([ordered]@{node='final-review';round=$r;n=1;state=$rec.state;reason=$rec.reason;reviewer=$rec.process.reviewer;findings=@($rec.findings);notes=@($rec.notes);items=@($items);fine=@($rec.fine);ratings=$rec.ratings;targets=@($targets);bans=@($ideas);tests=@($rec.tests);process=$rec.process;processes=@($rec.processes)}))
    foreach ($t in @($rec.tests)) { RecordLearnedItem ([ordered]@{id='';type='test';state='proposed';path='';text="Test idea from the final review: $t";proof=$null;finding=$t;caughtBy='final-review'}) }
    $open = @()
    if ($again) {
        # Below the round limit the owners of the top areas get only those targets.
        Emit ([ordered]@{kind='gate';gate='final-review';state='fail';round=$r;findings=@($targets);file="$base.json";text=$(if ($repairing) { "Round 1 is not finished: $($targets.Count) blocking defect(s) go back for a repair pass." } else { "The final Codex review left $($targets.Count) high-gain item(s) worth another round." });utc=(NowUtc)})
        if ($ideas.Count -and $rec.state -eq 'revise') { ProveBans $ideas @(AllPaths $v.graph) 'final-review' }
        $rec.findings | ForEach-Object { "FINDING: $_" }
        RouteFindings $v $targets 'final-review' @('checks' + @(if ($hasReviewer) { 'reviewer' }))
        $summary
        return
    }
    if ($rec.state -eq 'revise') {
        Emit ([ordered]@{kind='gate';gate='final-review';state='fail';round=$r;findings=@($rec.findings);file="$base.json";text="The final Codex review found $($rec.findings.Count) problem(s).";utc=(NowUtc)})
        if ($ideas.Count) { ProveBans $ideas @(AllPaths $v.graph) 'final-review' }
        $rec.findings | ForEach-Object { "FINDING: $_" }
        # At the round limit the run ends with the blocking findings listed for the owner.
        $open = @($rec.findings)
        foreach ($f in @($open | Select-Object -First 3)) { AddGapRow 'missed before final-review' $f @('checks') 'final-review' }
    } else {
        $said = if ($rec.state -eq 'pass') { 'The final Codex review passed it.' } else { "The final Codex review was unavailable: $($rec.reason)." }
        if ($rec.process.reviewer -eq 'claude') { $said += ' (No Codex CLI: a blind Claude review ran instead.)' }
        Emit ([ordered]@{kind='gate';gate='final-review';state=$rec.state;round=$r;findings=@();file="$base.json";text=$said;utc=(NowUtc)})
        $prior = @(Get-ChildItem -LiteralPath (Join-Path (RevFolder) 'reviews') -Filter 'final-review-r*.json' -ErrorAction SilentlyContinue | ForEach-Object { ((FileText $_.FullName) | ConvertFrom-Json).bans } | Where-Object { $_ })
        if ($prior.Count) { ProveBans $prior @(AllPaths $v.graph) 'final-review' }
    }
    FinishRun $v $rec $open $items $unfinished
    $summary
}
# The end of a run after its last final review (D1, D3): no separate intent step. The owner gets the result with any
# open findings, an unavailable review or held per-agent findings listed; a clean pass with owner review off finishes.
function FinishRun($v,$rec,$open,$items=@(),[bool]$unfinished=$false) {
    $r = $v.round
    $checks = @(foreach ($c in @(BoundChecks)) { [ordered]@{id=$c.id;command="$($c.exe) $(@($c.args) -join ' ')";exit=0;file=(Join-Path (RevFolder) "checks\r$r-$($c.id).txt")} })
    $held = @(foreach ($n in (WorkNodes $v)) { $done = @($n.reviews | Where-Object { $_.state -ne 'running' }); $lastHeld = -1; $lastPass = -1; for ($i = 0; $i -lt $done.Count; $i++) { if ($done[$i].state -eq 'held') { $lastHeld = $i }; if ($done[$i].state -eq 'pass') { $lastPass = $i } }; if ($lastHeld -gt $lastPass) { "$($n.spec.label): $(@($done[$lastHeld].findings) | Select-Object -First 1)" } })
    $heldAll = @(foreach ($n in (WorkNodes $v)) { $done = @($n.reviews | Where-Object { $_.state -ne 'running' }); $lastHeld = -1; $lastPass = -1; for ($i = 0; $i -lt $done.Count; $i++) { if ($done[$i].state -eq 'held') { $lastHeld = $i }; if ($done[$i].state -eq 'pass') { $lastPass = $i } }; if ($lastHeld -gt $lastPass) { foreach ($f in @($done[$lastHeld].findings)) { "$($n.spec.label) review: $f" } } })
    $reasons = @()
    $openFile = ''
    if ($open.Count -or $heldAll.Count) {
        $openFile = Join-Path (RevFolder) 'open-findings.md'
        WriteText $openFile ((@("# Open findings after round $r", '') + @(if ($open.Count) { '## Final review (the round limit)'; ''; $open | ForEach-Object { "- $_" }; '' }) + @(if ($heldAll.Count) { '## Held by a risky agent''s own review'; ''; $heldAll | ForEach-Object { "- $_" } })) -join "`r`n")
    }
    if ($unfinished) { $reasons += "Round 1 is not finished: after $($r - 1) repair pass(es) the product is still not built to plan; $($open.Count) blocking defect(s), listed in $openFile" }
    elseif ($open.Count) { $reasons += "$($open.Count) final-review finding(s) still open after round $(LoopRound $r), listed in $openFile" }
    elseif ($rec.state -ne 'pass') { $reasons += "the final Codex review did not run ($($rec.reason))" }
    if ($held.Count) { $reasons += "a risky agent's review left findings ($($held -join '; ')), listed in $openFile" }
    $unreviewed = @(foreach ($n in (WorkNodes $v)) { if (!$n.spec.review) { continue }; $done = @($n.reviews | Where-Object { $_.state -ne 'running' }); $lastNa = -1; $lastPass = -1; for ($i = 0; $i -lt $done.Count; $i++) { if ($done[$i].state -eq 'unavailable') { $lastNa = $i }; if ($done[$i].state -eq 'pass') { $lastPass = $i } }; if ($lastNa -gt $lastPass) { $n.spec.label } })
    if ($unreviewed.Count) { $reasons += "the Codex review of $($unreviewed -join ', ') did not run" }
    $ownerOn = if ($reasons.Count) { $true } elseif ($null -ne $v.team.ownerReview) { [bool]$v.team.ownerReview } else { $true }
    $holdText = if ($unfinished) { "$($reasons -join '; '). It is not done; nothing moved on to improvement." } elseif ($reasons.Count) { "Held for the owner: $($reasons -join '; ')." } else { '' }
    $said = if ($reasons.Count) { $holdText } else { 'The final Codex review passed it.' }
    $notes = @(@(SinceApproval | Where-Object { $_.kind -eq 'review' -and $_.notes } | ForEach-Object { @($_.notes) }) + @($rec.notes) | Where-Object { $_ } | Select-Object -Unique)
    $status = if ($reasons.Count) { 'HELD' } else { 'PASS' }
    if ($ownerOn) {
        Emit ([ordered]@{kind='owner';state='waiting';revision=$v.revision;text=$(if ($reasons.Count) { "$holdText Waiting for your review." } else { 'Passed, waiting for your review.' });held=$holdText;openFindings=@($open);stillImprove=@($items | Where-Object { !$_.blocking } | ForEach-Object { "[$($_.gain)] $($_.text)" });rounds=@(Get-ChildItem -LiteralPath (RevFolder) -Filter 'round-*-summary.md' -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.FullName });proof=[ordered]@{notes=$notes;criteria=$v.proposal.text;checks=$checks;reviews=(Join-Path (RevFolder) 'reviews');openFindings=$openFile}})
        VibeNotify $kit $dir "waiting/$($v.revision)" 'Vibe Loop: waiting for your review' $said
    } else { VibeNotify $kit $dir "finished/$($v.revision)" 'Vibe Loop: finished' $said }
    $end = [ordered]@{kind='end';status=$status;run='session';round=$r;ownerReview=$(if ($ownerOn) { 'on' } else { 'off' });codexReview=$rec.state;openFindings=@($open);text=$said;utc=(NowUtc)}
    if ($reasons.Count) { $end.held = $holdText }
    Emit $end
    Log2 $(if ($reasons.Count) { 'held' } else { 'done' }) "Round ${r}: $said"
    $perf = WriteMeasurement $v $(if ($unfinished) { 'UNFINISHED' } elseif ($open.Count) { 'OPEN' } elseif ($rec.state -ne 'pass') { 'UNREVIEWED' } elseif ($held.Count) { 'HELD' } else { 'PASS' })
    "$status. $said$(if ($ownerOn) { ' Waiting for the owner: tell them the result, the open items and the notes.' } else { ' Finished (owner review is off).' })$(if ($perf) { "`n$perf" })"
}
