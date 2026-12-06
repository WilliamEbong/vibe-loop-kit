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
    $nextApproval = [array]::IndexOf($since,@($since | Where-Object { $_.kind -eq 'approved' } | Select-Object -First 1)[0])
    if ($nextApproval -ge 0) { $since = @($since | Select-Object -First $nextApproval) }
    $lines = New-Object Collections.Generic.List[string]
    function Line([bool]$ok,[string]$id,[string]$what,[string]$evidence) { if (!$ok) { $script:auditFails++ }; $lines.Add(("{0,-8}{1,-4} {2}: {3}" -f $(if ($ok) { 'MET' } else { 'NOT MET' }),$id,$what,$evidence)) }
    $script:auditFails = 0
    $work = @(WorkNodes $v)
    $agents = @($work) + @(if ($v.nodes['reviewer'] -and $v.nodes['reviewer'].session) { $v.nodes['reviewer'] })
    # Lean loop (L2): the audit reports the product's gates and the run's numbers, not process compliance.
    foreach ($n in $agents) {
        $facts = TranscriptFacts $(if ($n.transcript) { $n.transcript } else { FindTranscript $n.claudeId })
        if (!$n.session) { Line $false 'R2' "$($n.spec.label) is a real session" 'no session registered'; continue }
        $models = if ($facts) { @($facts.models.Keys) } else { @() }
        if (!$facts) { $lines.Add(("{0,-8}{1,-4} {2}: {3}" -f 'UNCHECKED','R2',"$($n.spec.label) is a real session on Opus","session '$($n.session)', transcript not found, so the model is not checked")); continue }
        Line ([bool]@($models | Where-Object { $_ -match '(?i)opus' }).Count) 'R2' "$($n.spec.label) is a real session on Opus" "session '$($n.session)', $(if ($facts) { "transcript models: $(if ($models.Count) { $models -join ', ' } else { 'none recorded' })" } else { 'transcript not found (model not confirmed)' })"
    }
    # Per-agent reviews only on nodes the plan marked risky.
    foreach ($n in @($work | Where-Object { $_.spec.review })) {
        $last = @($n.reviews | Where-Object { $_.state -ne 'running' } | Select-Object -Last 1)
        Line ($last.Count -and $last[0].state -in 'pass','held') 'R4' "$($n.spec.label) (risky: $($n.spec.risk)) had its own Codex review" "last: $(if ($last.Count) { $last[0].state } else { 'none' })"
    }
    # R10: checks, any reviewer, final review in order in the last round.
    $r = $v.round
    $order = @(foreach ($g in @('checks') + @(if ($v.nodes['reviewer']) { 'reviewer' }) + 'final-review') { $at = -1; for ($i = 0; $i -lt $since.Count; $i++) { $e = $since[$i]; if ($e.kind -eq 'gate' -and $e.gate -eq $g -and [int]$e.round -eq $r -and $e.state -in 'pass','unavailable','fail') { $at = $i } }; [pscustomobject]@{gate=$g;at=$at;state=$v.gates["$g/$r"]} })
    $inOrder = @($order | Where-Object { $_.at -lt 0 }).Count -eq 0 -and !@(for ($i = 1; $i -lt $order.Count; $i++) { if ($order[$i - 1].at -ge $order[$i].at) { 1 } }).Count
    $fr = $null; $finalRec = Join-Path (RevFolder) "reviews\final-review-r$r.json"; if ([IO.File]::Exists($finalRec)) { $fr = (FileText $finalRec) | ConvertFrom-Json }
    $evidence = $fr -and $fr.process.pid -and $fr.process.outFile -and [IO.File]::Exists($fr.process.outFile) -and (Get-FileHash -LiteralPath $fr.process.outFile).Hash -eq $fr.process.outSha256
    $failedGates = @($since | Where-Object { $_.kind -eq 'gate' -and $_.state -eq 'fail' } | ForEach-Object { "$($_.gate) in round $($_.round)" })
    Line ($inOrder -and $evidence -and $v.gates["final-review/$r"] -eq 'pass') 'R10' 'Checks and the final Codex review passed' "round ${r}: $(@($order | ForEach-Object { "$($_.gate) $(if ($_.state) { $_.state } else { 'not run' })" }) -join ', ')$(if ($failedGates.Count) { "; failed earlier: $($failedGates -join ', ')" })$(if (!$evidence) { '; final review evidence missing' })"
    $end = @($since | Where-Object { $_.kind -eq 'end' } | Select-Object -Last 1)
    if ($end.Count -and @($end[0].openFindings).Count) { foreach ($f in @($end[0].openFindings)) { $lines.Add(("{0,-8}{1}" -f 'OPEN',$f)) } }
    $owner = @($since | Where-Object { $_.kind -eq 'owner' } | Select-Object -Last 1)
    Line ($owner.Count -or $v.team.ownerReview -eq $false) 'R12' 'Owner review' $(if ($owner.Count) { $owner[0].state } elseif ($v.team.ownerReview -eq $false) { 'off for this plan' } else { 'no owner state recorded' })
    $stalls = @($since | Where-Object { $_.kind -eq 'stalled' -and $_.node })
    $second = @($stalls | Where-Object { [int]$_.attempt -ge 2 })
    $blockers = @($since | Where-Object { $_.kind -eq 'log' -and $_.entry -eq 'blocker' }).Count
    Line ($second.Count -le $blockers) 'R17' 'Stalls detected and reported' $(if (!$stalls.Count) { 'no agent went quiet' } else { "$(@($stalls | Where-Object { [int]$_.attempt -eq 1 }).Count) nudge(s), $($second.Count) reported" })
    $notes = @($since | Where-Object { $_.kind -eq 'review' -and $_.notes } | ForEach-Object { @($_.notes) }) + @(if ($fr) { @($fr.notes) }) | Where-Object { $_ } | Select-Object -Unique
    foreach ($nt in @($notes | Select-Object -First 10)) { $lines.Add(("{0,-8}{1}" -f 'NOTE',$nt)) }
    # Each round's two lists, from the session log.
    $logFile = Join-Path $sessionFolder 'log.md'
    if ([IO.File]::Exists($logFile)) { foreach ($l in @([IO.File]::ReadAllLines($logFile) | Where-Object { $_ -match '\[done\] (Round \d+: improved: .*)$' })) { $null = $l -match '\[done\] (Round \d+: improved: .*)$'; $lines.Add(("{0,-8}{1}" -f 'ROUND',$Matches[1])) } }
    # Where the time went, the budget, and the run's numbers against the last comparable run (D7).
    $times = TimeBreakdown $v
    foreach ($n in @($v.nodes.Values)) { $t = $times[$n.spec.id]; $lines.Add(("{0,-8}{1}" -f 'TIME',"$($n.spec.label): working $($t.working) min, in review $($t.review) min, waiting $($t.waiting) min")) }
    $endUtc = if ($end.Count -and $end[0].utc) { ParseUtc $end[0].utc } else { [DateTime]::UtcNow }
    $took = [Math]::Round(($endUtc - (ParseUtc $approved.utc)).TotalMinutes,1)
    $budget = BudgetMinutes
    $lines.Add(("{0,-8}{1}" -f 'BUDGET',$(if ($budget -gt 0) { "Total: $took min of a $budget min budget, $(if ($took -gt $budget) { "over by $([Math]::Round($took - $budget,1)) min" } else { 'within it' })." } else { "Total: $took min; this plan had no time budget." })))
    $mine = @(MeasurementRuns $projectPath | Where-Object { $_.session -eq $Session -and [int]$_.revision -eq [int]$v.revision } | Select-Object -Last 1)
    $now = if ($mine.Count) { $mine[0] } else { RunNumbers $v }
    $lines.Add(("{0,-8}{1}" -f 'RUN',"This run: $(NumbersText $now)."))
    $earlierRuns = @(MeasurementRuns $projectPath | Where-Object { $_.session -ne $Session -and [double]"$($_.elapsedMinutes)" -gt 0 })
    $prev = @($earlierRuns | Where-Object { $_.graph -eq $v.graph.id }); if (!$prev.Count) { $prev = @($earlierRuns | Where-Object { $_.size -eq $v.team.size }) }
    $lines.Add(("{0,-8}{1}" -f 'RUN',$(if ($prev.Count) { "Last comparable run ($((UtcText $prev[-1].at).Substring(0,10)), $($prev[-1].graph)): $(NumbersText $prev[-1])." } else { 'No comparable earlier run is measured in this project.' })))
    $lines
    if ($script:auditFails) { "$($script:auditFails) gate(s) not met."; return 1 }
    'Every gate the audit checks is met.'
    return 0
}
