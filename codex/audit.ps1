# Audit (D9, contract section 8): each required behaviour met or not met, from the run's records only.
# Dot-sourced by loop.ps1 after session.ps1.

# Real Sonnet subagent calls in a Claude Code transcript (Agent or Task tool_use, matched to its result's
# toolUseResult.resolvedModel, or input.model sonnet when the result has none). Also the session's own model.
function TranscriptFacts([string]$file) {
    $facts = @{models=@{};sonnet=0;calls=0}
    if (!$file -or ![IO.File]::Exists($file)) { return $null }
    $uses = @{}; $resolved = @{}; $failedIds = @{}
    $reader = New-Object IO.StreamReader((New-Object IO.FileStream($file,'Open','Read','ReadWrite')),$utf8)
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line -notmatch '"(Agent|Task)"|toolUseResult|"type":"assistant"') { continue }
            try { $e = $line | ConvertFrom-Json } catch { continue }
            if ($e.isSidechain) { continue }
            if ($e.type -eq 'assistant' -and $e.message) {
                if ($e.message.model) { $facts.models["$($e.message.model)"] = 1 + [int]$facts.models["$($e.message.model)"] }
                foreach ($c in @($e.message.content)) { if ($c.type -eq 'tool_use' -and $c.name -in 'Agent','Task') { $uses[$c.id] = "$($c.input.model)" } }
            }
            if ($e.type -eq 'user') {
                foreach ($c in @($e.message.content)) {
                    if (!$c.tool_use_id) { continue }
                    $text = "$($c.content)"
                    if ($c.is_error -or $text -match '(?i)could not start agent') { $failedIds[$c.tool_use_id] = $true; continue }
                    $resolved[$c.tool_use_id] = if ($e.toolUseResult -and $e.toolUseResult.resolvedModel) { "$($e.toolUseResult.resolvedModel)" } else { 'result' }
                }
            }
        }
    } finally { $reader.Dispose() }
    foreach ($id in $uses.Keys) {
        $facts.calls++
        if ($failedIds[$id] -or !$resolved[$id]) { continue }
        $model = if ($resolved[$id] -ne 'result') { $resolved[$id] } else { $uses[$id] }
        if ($model -match '(?i)sonnet') { $facts.sonnet++ }
    }
    return $facts
}

function AuditAction {
    if ($Revision -gt 0) {
        $script:approved = $history | Where-Object { $_.kind -eq 'approved' -and [int]$_.revision -eq $Revision } | Select-Object -Last 1
    }
    if (!$approved -or $approved.run -ne 'session') { Write-Output 'NOT MET R2 Session mode: no session-mode run was approved in this graph session, so the agents were not sessions.'; return 1 }
    $v = View
    $since = @(SinceApproval)
    # Records of this revision only: stop at the next approval.
    $nextApproval = [array]::IndexOf($since,@($since | Where-Object { $_.kind -eq 'approved' } | Select-Object -First 1)[0])
    if ($nextApproval -ge 0) { $since = @($since | Select-Object -First $nextApproval) }
    $lines = New-Object Collections.Generic.List[string]
    $fails = 0
    function Line([bool]$ok,[string]$id,[string]$what,[string]$evidence) { if (!$ok) { $script:auditFails++ }; $lines.Add(("{0,-8}{1,-4} {2}: {3}" -f $(if ($ok) { 'MET' } else { 'NOT MET' }),$id,$what,$evidence)) }
    $script:auditFails = 0
    $work = @(WorkNodes $v)
    $reached = @($since | Where-Object { $_.kind -eq 'gate' -and $_.gate -eq 'reviewer' }).Count -or $v.nodes['reviewer'].session
    $agents = @($work) + $(if ($reached) { @($v.nodes['reviewer']) } else { @() })

    # R2: a real session per node, on Opus by its transcript.
    foreach ($n in $agents) {
        $facts = TranscriptFacts $(if ($n.transcript) { $n.transcript } else { FindTranscript $n.claudeId })
        $n.facts = $facts
        if (!$n.session) { Line $false 'R2' "$($n.spec.label) is a real session" 'no session registered'; continue }
        if (!$facts) { Line $false 'R2' "$($n.spec.label) is a real session on Opus" "session '$($n.session)' registered, but its transcript was not found, so the model is not confirmed (self-reported)"; continue }
        $models = @($facts.models.Keys)
        Line ([bool]@($models | Where-Object { $_ -match '(?i)opus' }).Count) 'R2' "$($n.spec.label) is a real session on Opus" "session '$($n.session)'$(if ($n.hostId) { " ($($n.hostId))" }), transcript models: $(if ($models.Count) { $models -join ', ' } else { 'none recorded' })"
    }
    # R3: helpers used of approved, from the transcript where it exists (used = records the transcript backs).
    foreach ($n in $agents) {
        if (!$n.session) { continue }
        $approvedCount = [int]$n.spec.helpers
        $records = @($n.helpers | Where-Object { $_.state -eq 'finished' } | ForEach-Object { $_.helper } | Sort-Object -Unique).Count
        $none = @($n.helpers | Where-Object { $_.state -eq 'none' } | Select-Object -Last 1)
        $used = if ($n.facts) { [Math]::Min($records,$n.facts.sonnet) } else { $records }
        $source = if ($n.facts) { "$($n.facts.sonnet) Sonnet subagent call(s) in its transcript, $records recorded" } else { "$records helper record(s), self-reported (no transcript to check)" }
        # Backlog 18: helpers are optional; a record the transcript does not back is still NOT MET.
        $ok = !($n.facts -and $records -gt $n.facts.sonnet)
        $why = if ($n.facts -and $records -gt $n.facts.sonnet) { "; $($records - $n.facts.sonnet) record(s) are not backed by the transcript" } elseif ($used -lt 1 -and $none.Count) { "; none used, reason: $($none[0].text)" } else { '' }
        Line $ok 'R3' "$($n.spec.label) used Sonnet helpers" "used $used of $approvedCount approved ($source)$why"
    }
    # R4: a kit-run Codex review with process evidence per node with review on.
    $looped = @()
    foreach ($n in $work) {
        if (!$n.spec.review) { if ($v.proposal.teamCut) { $script:auditFails++; $lines.Add(("{0,-8}{1,-4} {2}: {3}" -f 'REDUCED','R4',"$($n.spec.label) had its own Codex review","review off, owner's words: $($v.proposal.teamCut.ownerWords)")); continue }; Line $false 'R4' "$($n.spec.label) had its own Codex review" "review off$(if ($v.proposal.teamCut) { " by the owner's words: $($v.proposal.teamCut.ownerWords)" } else { ' without the owner''s words' })"; continue }
        $done = @($n.reviews | Where-Object { $_.state -ne 'running' })
        $withProcess = @($done | Where-Object { $_.file -and [IO.File]::Exists($_.file) -and (((FileText $_.file) | ConvertFrom-Json).process.pid) })
        $last = @($done | Select-Object -Last 1)
        $lastRec = if ($last.Count -and $last[0].file -and [IO.File]::Exists($last[0].file)) { (FileText $last[0].file) | ConvertFrom-Json } else { $null }
        $lastOk = $lastRec -and $lastRec.process.pid -and $lastRec.process.outFile -and [IO.File]::Exists($lastRec.process.outFile) -and (Get-FileHash -LiteralPath $lastRec.process.outFile).Hash -eq $lastRec.process.outSha256
        $ok = $lastOk -and $last[0].state -in 'pass','held'
        Line $ok 'R4' "$($n.spec.label) had its own Codex review, run by the kit" "$($done.Count) review(s), $($withProcess.Count) with process evidence; last: $(if ($last.Count) { $last[0].state } else { 'none' })$(if ($last.Count -and $last[0].state -eq 'held') { ' (findings held for the owner)' })"
        $fixed = @(for ($i = 0; $i -lt $done.Count - 1; $i++) { if ($done[$i].state -eq 'revise' -and @($done | Select-Object -Skip ($i + 1) | Where-Object { $_.state -eq 'pass' }).Count) { 1 } })
        $sentBack = @($since | Where-Object { $_.kind -eq 'node' -and $_.node -eq $n.spec.id -and $_.state -eq 'fixing' -and $_.file })
        if ($fixed.Count -or ($sentBack.Count -and $last.Count -and $last[0].state -eq 'pass')) { $looped += $n.spec.label }
    }
    # R9: a finding went back and was fixed in the same session (one registration per node means the same session).
    $anyFinding = @($since | Where-Object { ($_.kind -eq 'review' -and $_.state -in 'revise','held') -or ($_.kind -eq 'gate' -and $_.state -eq 'fail') }).Count
    $reregistered = @(foreach ($n in $agents) { $regs = @($history | Where-Object { $_.kind -eq 'node' -and $_.node -eq $n.spec.id -and $_.registered } | ForEach-Object { if ($_.hostId -or $_.claudeSessionId) { "$($_.hostId)|$($_.claudeSessionId)" } else { "|name|$($_.session)" } } | Sort-Object -Unique); if ($regs.Count -gt 1) { $n.spec.label } })
    if (!$anyFinding) { Line $true 'R9' 'Findings looped back to the same session' 'no review or gate found anything in this run, so nothing had to loop back' }
    else { Line ([bool]$looped.Count -and !$reregistered.Count) 'R9' 'Findings looped back to the same session and were fixed there' "fixed after a finding: $(if ($looped.Count) { $looped -join ', ' } else { 'none' })$(if ($reregistered.Count) { "; a different session took over: $($reregistered -join ', ')" })" }
    # R5: full team unless the owner's words say otherwise.
    $cuts = @(TeamCuts $v.graph)
    $sizeRow = $SessionSizeRow["$($v.team.size)"]
    if ($sizeRow -and [int]$v.team.fixRounds -lt $sizeRow[3]) { $cuts += "fix rounds $($v.team.fixRounds) of $($sizeRow[3])" }
    if (!$cuts.Count) { Line $true 'R5' 'Full team by default' 'no helper or review was cut' }
    elseif ($v.proposal.teamCut) { $script:auditFails++; $lines.Add(("{0,-8}{1,-4} {2}: {3}" -f 'REDUCED','R5','Full team by default',"cut ($($cuts -join '; ')), owner's words: $($v.proposal.teamCut.ownerWords)")) }
    else { Line $false 'R5' 'Full team by default' "cut without the owner's words: $($cuts -join '; ')" }
    # R7, R8: the graph used.
    $gfile = Join-Path (GraphFolder) "$($v.graph.id).json"
    if ($v.graph.source -eq 'project') { Line ([IO.File]::Exists($gfile)) 'R7' 'Custom graph saved in the project' "$gfile; reason: $($v.graph.reason)" }
    else { Line $true 'R8' 'A default graph was used' "$($v.graph.source) graph $($v.graph.id)$(if ($v.graph.defaultId) { " (catalog $($v.graph.defaultId))" })" }
    # R10: checks, reviewer, final review in order in the last round; failed gates looped back.
    $r = $v.round
    $order = @(foreach ($g in @('checks') + @(if ($v.nodes['reviewer']) { 'reviewer' }) + 'final-review') { $at = -1; for ($i = 0; $i -lt $since.Count; $i++) { $e = $since[$i]; if ($e.kind -eq 'gate' -and $e.gate -eq $g -and [int]$e.round -eq $r -and $e.state -in 'pass','unavailable') { $at = $i } }; [pscustomobject]@{gate=$g;at=$at;state=$v.gates["$g/$r"]} })
    $inOrder = @($order | Where-Object { $_.at -lt 0 }).Count -eq 0 -and !@(for ($i = 1; $i -lt $order.Count; $i++) { if ($order[$i - 1].at -ge $order[$i].at) { 1 } }).Count
    $finalOk = $v.gates["final-review/$r"] -eq 'pass'
    $missing = @()
    $bound = @(); try { $bound = @(BoundChecks) } catch { }
    if (!$bound.Count) { $missing += 'the checks bound at Approve' }
    foreach ($c in $bound) { $f = Join-Path (RevFolder) "checks\r$r-$($c.id -replace '[^A-Za-z0-9_.-]','_').txt"; if (![IO.File]::Exists($f) -or [IO.File]::ReadAllText($f) -notmatch '(?m)^exit: 0\s*$') { $missing += "check output $f" } }
    $finalRec = Join-Path (RevFolder) "reviews\final-review-r$r.json"
    $fr = if ([IO.File]::Exists($finalRec)) { (FileText $finalRec) | ConvertFrom-Json } else { $null }
    if (!$fr -or $fr.node -ne 'final-review' -or [int]$fr.round -ne $r -or $fr.state -ne 'pass' -or !$fr.process.pid -or !$fr.process.outFile -or ![IO.File]::Exists($fr.process.outFile) -or (Get-FileHash -LiteralPath $fr.process.outFile).Hash -ne $fr.process.outSha256) { $missing += "final review record or answer $finalRec" }
    if ($missing.Count) { $finalOk = $false }
    $failedGates = @($since | Where-Object { $_.kind -eq 'gate' -and $_.state -eq 'fail' } | ForEach-Object { "$($_.gate) in round $($_.round)" })
    Line ($inOrder -and $finalOk) 'R10' 'Checks, reviewer and final Codex review passed in order' "round ${r}: $(@($order | ForEach-Object { "$($_.gate) $(if ($_.state) { $_.state } else { 'not run' })" }) -join ', ')$(if ($failedGates.Count) { "; failed and looped back: $($failedGates -join ', ')" })$(if ($missing.Count) { "; evidence missing or changed: $($missing -join '; ')" })"
    # R11, R12: intent and owner.
    $intent = @($since | Where-Object { $_.kind -eq 'intent' -and $_.state -in 'met','not-met','held' } | Select-Object -Last 1)
    Line ([bool]$intent.Count) 'R11' 'The orchestrator checked the result against the request' $(if ($intent.Count) { "$($intent[0].state)$(if ($intent[0].state -ne 'met') { ": $($intent[0].text)" })" } else { 'no intent verdict recorded' })
    $owner = @($since | Where-Object { $_.kind -eq 'owner' } | Select-Object -Last 1)
    $ownerOff = $v.team.ownerReview -eq $false
    Line ($owner.Count -or ($ownerOff -and $intent.Count)) 'R12' 'Owner review' $(if ($owner.Count) { $owner[0].state } elseif ($ownerOff) { 'off for this plan' } else { 'no owner state recorded' })
    # R13: learning filed when anything was found.
    $gaps = @($since | Where-Object { $_.kind -eq 'gap' }).Count
    $learned = @($since | Where-Object { $_.kind -eq 'learned' } | ForEach-Object { "$($_.id) $($_.state)" })
    $adopted = @($since | Where-Object { $_.kind -eq 'learned' -and $_.state -eq 'adopted' } | ForEach-Object { $_.id })
    $forOwner = @($since | Where-Object { $_.kind -eq 'proposed-check' } | ForEach-Object { "check $($_.id)" })
    $enforced = $adopted.Count + $forOwner.Count
    Line (!$anyFinding -or ($gaps -gt 0 -and $enforced -gt 0)) 'R13' 'Reviews fed learning: a correction became a check or a ban' "$gaps review gap(s) filed; adopted: $(if ($adopted.Count) { $adopted -join ', ' } else { 'none' }); held for the owner: $(if ($forOwner.Count) { $forOwner -join ', ' } else { 'none' }); proposed only (not counted): $(@($since | Where-Object { $_.kind -eq 'learned' -and $_.state -eq 'proposed' }).Count)"
    # R15: plan and log.
    $logFile = Join-Path $sessionFolder 'log.md'
    Line ([IO.File]::Exists((Join-Path $sessionFolder 'plan.md')) -and [IO.File]::Exists($logFile)) 'R15' 'Plan written and session log kept' "$(Join-Path $sessionFolder 'plan.md'), $logFile ($(if ([IO.File]::Exists($logFile)) { @([IO.File]::ReadAllLines($logFile)).Count } else { 0 }) line(s))"
    # R17: every stall nudged, and reported when it repeated.
    $stalls = @($since | Where-Object { $_.kind -eq 'stalled' -and $_.node })
    $second = @($stalls | Where-Object { [int]$_.attempt -ge 2 })
    $blockers = @($since | Where-Object { $_.kind -eq 'log' -and $_.entry -eq 'blocker' }).Count
    Line ($second.Count -le $blockers) 'R17' 'Stalls detected and reported' $(if (!$stalls.Count) { 'no agent went quiet' } else { "$(@($stalls | Where-Object { [int]$_.attempt -eq 1 }).Count) nudge(s), $($second.Count) reported to the owner, $blockers blocker log line(s)" })
    # R1: the orchestrator's own session is recorded at Approve and is none of the agents' sessions.
    $orch = "$($approved.orchestratorHostId)$($approved.orchestratorSessionId)"
    $clash = @($agents | Where-Object { ($approved.orchestratorHostId -and $_.hostId -eq $approved.orchestratorHostId) -or ($approved.orchestratorSessionId -and $_.claudeId -eq $approved.orchestratorSessionId) } | ForEach-Object { $_.spec.label })
    $registered = @($agents | Where-Object { $_.session }).Count
    Line ([bool]$orch -and $registered -gt 0 -and !$clash.Count) 'R1' 'The starting chat orchestrated the run' $(if (!$orch) { 'no orchestrator session id was recorded at Approve' } elseif ($clash.Count) { "the orchestrator's session also ran: $($clash -join ', ')" } else { "orchestrator $($approved.orchestratorHostId) $($approved.orchestratorSessionId); every agent ran in another session" })
    # R23: the plan's skill choices and each agent's SKILLS line.
    $planSkills = $v.proposal.skills
    $noSkills = @(foreach ($n in $work) { $f = ReportFile $n.spec.id; if (![IO.File]::Exists($f) -or [IO.File]::ReadAllText($f) -notmatch '(?m)^[ \t]*SKILLS:[ \t]*\S') { $n.spec.label } })
    $agentSkills = @(foreach ($n in $work) { $f = ReportFile $n.spec.id; if ([IO.File]::Exists($f)) { $m = [regex]::Match([IO.File]::ReadAllText($f),'(?m)^[ \t]*SKILLS:[ \t]*(.+)$'); if ($m.Success) { "$($n.spec.label): $($m.Groups[1].Value.Trim())" } } })
    # Backlog 14: an agent whose SKILLS line names none of the skills the plan said to use.
    $norm = { param($t) ("$t".ToLowerInvariant() -replace '[^a-z0-9]','') }
    $useNames = @(if ($planSkills) { $names = SkillNames $planSkills; foreach ($k in $names.PSObject.Properties.Name) { if ($planSkills.$k -eq 'use') { & $norm $names.$k; & $norm $k } }; foreach ($o in @($planSkills.others)) { if ("$o" -match '^(.*?): use$') { & $norm $Matches[1]; & $norm ($Matches[1] -split ':')[-1] } } }) | Where-Object { $_ }
    $silent = @(if ($useNames.Count) { foreach ($n in $work) { $f = ReportFile $n.spec.id; if ([IO.File]::Exists($f)) { $m = [regex]::Match([IO.File]::ReadAllText($f),'(?m)^[ \t]*SKILLS:[ \t]*([^;\r\n]*)'); if ($m.Success) { $used = & $norm ($m.Groups[1].Value -replace '(?i)\bskipped\b.*$',''); if (!@($useNames | Where-Object { $used.Contains($_) }).Count) { $n.spec.label } } } } })
    Line ([bool]$planSkills -and !$noSkills.Count -and !$silent.Count) 'R23' 'Standing skills used or skipped with a reason' $(if (!$planSkills) { 'no skill choices recorded in the plan' } else { "plan: $(SkillsText $planSkills). Agents: $($agentSkills -join ' | ')$(if ($noSkills.Count) { "; no SKILLS line from: $($noSkills -join ', ')" })$(if ($silent.Count) { "; named none of the skills the plan said to use: $($silent -join ', ')" })" })
    # R18: judgement calls logged.
    $decisions = @($since | Where-Object { $_.kind -eq 'log' -and $_.entry -eq 'decision' }).Count
    Line ($decisions -gt 0) 'R18' 'The orchestrator logged its judgement calls' "$decisions decision(s) logged in this revision"
    # R6, R19: the window was opened (start.ps1 writes 'opened' when it opens the window).
    $win = [IO.File]::Exists((Join-Path $dir 'window-opened'))
    Line $win 'R19' 'The window opened by itself' $(if ($win) { 'a window or browser tab was launched' } elseif ([IO.File]::Exists((Join-Path $dir 'link-printed'))) { 'link printed, no window launched' } elseif ([IO.File]::Exists((Join-Path $dir 'opened'))) { 'window launch requested, not confirmed' } else { 'no window was requested' })
    # Backlog 20: where the time went (information, never MET or NOT MET).
    $times = TimeBreakdown $v
    $plan = $v.proposal.budget
    foreach ($n in @($v.nodes.Values)) { $t = $times[$n.spec.id]; $own = if ($plan -and $plan.agents) { $plan.agents.($n.spec.id) } else { $null }; $lines.Add(("{0,-8}{1}" -f 'TIME',"$($n.spec.label): working $($t.working) min, in review $($t.review) min, waiting $($t.waiting) min$(if ($null -ne $own) { "; budget $own min for working and review$(if ($t.working + $t.review -gt [double]$own) { ', over' })" })")) }
    # Backlog 21: the whole run against its time budget, said plainly when it went over.
    $endAt = @($since | Where-Object { $_.kind -eq 'end' } | Select-Object -Last 1)
    $endUtc = if ($endAt.Count -and $endAt[0].utc) { ParseUtc $endAt[0].utc } else { [DateTime]::UtcNow }
    $took = [Math]::Round(($endUtc - (ParseUtc $approved.utc)).TotalMinutes,1)
    $budget = BudgetMinutes
    $lines.Add(("{0,-8}{1}" -f 'BUDGET',$(if ($budget -gt 0) { "Total: $took min of a $budget min budget, $(if ($took -gt $budget) { "over by $([Math]::Round($took - $budget,1)) min" } else { 'within it' })." } else { "Total: $took min; this plan had no time budget." })))
    $lines
    'Not checked by the audit (no record shows them): R14 project and global learning kept apart, R16 the owner spoke only twice, R20 plain language, R21 Codex only for review, R22 send and buy only drafted, R6 what the window drew.'
    if ($script:auditFails) { "$($script:auditFails) behaviour(s) not met or reduced."; return 1 }
    'Every behaviour the audit can check is met.'
    return 0
}
