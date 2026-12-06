# Session mode (specs/session-agents/contract.md). Dot-sourced by loop.ps1 after it has read the session's events.
# Uses loop.ps1's script state: $projectPath, $Session, $dir, $sessionFolder, $history, $latest, $approved, $phase,
# $utf8, $lock, $kit, Emit, FileText, NodeText, and the parameters ($Node, $Name, $Helper, $State, $Text, ...).
$SessionReserved = 'reviewer','orchestrator','owner','checks','final-review','intent','planner','you','codex-review','constructor','values','keys','count','item'
$SessionProtected = '.vibe-loop','.git','.claude','.codex','.agents','.specify'
$SessionSizeRow = @{small=@(0,0,0,1);medium=@(1,1,0,1);large=@(2,2,1,2);research=@(2,1,2,2)}

function NowUtc { [DateTime]::UtcNow.ToString('o') }
function JsonOut($value) { $value | ConvertTo-Json -Depth 10 }
function WriteText([string]$path,[string]$text) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)); [IO.File]::WriteAllText($path,$text,$utf8) }
function Has($o,[string]$key) { $o -and $o.PSObject.Properties[$key] }

# One line of safe text that may name paths (D11 screen); throws with the field name.
function OneLine($value,[string]$field,[int]$max,[switch]$Optional) {
    if ($null -eq $value -or ($value -is [string] -and !$value.Trim())) { if ($Optional) { return '' }; throw "$field needs text." }
    if ($value -isnot [string]) { throw "$field must be text." }
    if ($value -match '[\r\n]') { throw "$field must be one line." }
    $probe = $value -replace '(?i)\b(tokens?|secrets?|passwords?)\b(?!\s*[:=])','word'
    if (!(LogText $probe @($projectPath))) { throw "$field holds a secret or credential. Reword it." }
    $clean = ($value -replace $VibeControl,' ' -replace '\s+',' ').Trim()
    if ($clean.Length -gt $max) { throw "$field is longer than $max characters." }
    return $clean
}
# A finding keeps its paths (the kit routes on them); a credential in it hides the risky words instead.
function FindingText([string]$text,[int]$max) { $clean = LogText $text @($projectPath); if (!$clean) { $clean = HideSensitive $text $max }; if ($clean.Length -gt $max) { $clean = $clean.Substring(0,$max) }; $clean }
# Backlog 14: the standard skills every plan must decide on, from VIBE_LOOP_HOME\standard-skills.json when the owner
# keeps a list there, else the kit's templates\standard-skills.json. The kit finds which are installed itself: a
# "find" entry is a skill folder name (user or project .claude\skills or .agents\skills), "plugin:<name>" (enabled in
# the user's Claude settings) or "command:<exe>" (on PATH).
function StandardSkillList {
    $vibeHome = if ($env:VIBE_LOOP_HOME) { $env:VIBE_LOOP_HOME } else { Join-Path $HOME '.vibe-loop' }
    $file = Join-Path $vibeHome 'standard-skills.json'
    if (![IO.File]::Exists($file)) { $file = Join-Path $kit 'templates\standard-skills.json' }
    $userHome = if ($env:VIBE_LOOP_USER_HOME) { $env:VIBE_LOOP_USER_HOME } else { $HOME }
    $plugins = @{}
    $settings = Join-Path $userHome '.claude\settings.json'
    if ([IO.File]::Exists($settings)) { try { foreach ($pp in @(((FileText $settings) | ConvertFrom-Json).enabledPlugins.PSObject.Properties)) { if ($pp.Value -eq $true) { $plugins[($pp.Name -split '@')[0]] = $true } } } catch { } }
    $roots = @(foreach ($b in $userHome,$projectPath) { foreach ($h in '.claude','.agents') { Join-Path $b "$h\skills" } })
    $seen = @{}
    foreach ($s in @(((FileText $file) | ConvertFrom-Json).skills)) {
        if ($s.key -isnot [string] -or $s.key -cnotmatch '^[a-zA-Z][a-zA-Z0-9]{0,39}$' -or $s.key -eq 'others' -or $s.key -eq 'names' -or $seen[$s.key] -or $s.name -isnot [string] -or !$s.name.Trim()) { throw "$file has an invalid skill entry: each needs a unique key (letters and digits; not others or names), a name and a find list." }
        $seen[$s.key] = $true
        $found = @(foreach ($f in @($s.find)) {
            if ($f -isnot [string] -or $f -cnotmatch '^((plugin|command):)?[A-Za-z0-9_-][A-Za-z0-9._-]*$' -or $f -match '\.\.') { throw "$file has an invalid find entry for $($s.key): $f" }
            if ($f -like 'plugin:*') { if ($plugins[$f.Substring(7)]) { $f } }
            elseif ($f -like 'command:*') { if (Get-Command $f.Substring(8) -CommandType Application -ErrorAction SilentlyContinue) { $f } }
            elseif (@($roots | Where-Object { [IO.File]::Exists((Join-Path $_ "$f\SKILL.md")) }).Count) { $f }
        })
        [ordered]@{key=$s.key;name=$s.name.Trim();installed=[bool]$found.Count;found=@($found);find=@($s.find)}
    }
}
function SkillChoices($p) {
    $list = @(StandardSkillList)
    # Lean loop (D4): skills are optional; a plan names them only when they matter for the job.
    if (!(Has $p 'skills')) { return $null }
    $sk = $p.skills
    $example = '{' + ((@($list | ForEach-Object { "`"$($_.key)`": `"$(if ($_.installed) { 'use' } else { 'skip: not installed' })`"" }) + '"others": ["<installed skill>: use", "<installed skill>: skip: <reason>"]') -join ', ') + '}'
    $need = "A session-mode proposal needs skills (R23). Add this key to the proposal JSON and propose again: `"skills`": $example. Each of $(@($list | ForEach-Object { $_.key }) -join ', ') is exactly `"use`" or `"skip: <reason>`"; the kit finds which are installed itself (-Action Skills lists them), and one that is not installed is `"skip: not installed`"; others may be []."
    if ($sk -isnot [Management.Automation.PSCustomObject]) { throw $need }
    $out = [ordered]@{}; $names = [ordered]@{}
    foreach ($s in $list) {
        $value = if (Has $sk $s.key) { $sk.($s.key) } else { $null }
        if ($value -isnot [string] -or $value.Trim() -cnotmatch '^(use|skip: \S.*)$') { throw "skills.$($s.key) must be `"use`" or `"skip: <reason>`". $need" }
        $value = $value.Trim()
        if ($value -eq 'use' -and !$s.installed) { throw "skills.$($s.key): $($s.name) is not installed on this machine (the kit looked for $(@($s.find) -join ', ')). Write `"skip: not installed`"." }
        if ($value -eq 'skip: not installed' -and $s.installed) { throw "skills.$($s.key): $($s.name) is installed (found $(@($s.found) -join ', ')). Write `"use`" or `"skip: <reason>`"." }
        $out[$s.key] = OneLine $value "skills.$($s.key)" 300
        $names[$s.key] = $s.name
    }
    if (!(Has $sk 'others') -or $sk.others -isnot [array]) { throw "skills.others must be a list (it may be empty). $need" }
    # A plugin skill keeps its plugin prefix, such as design:accessibility-review: use.
    $out.others = @(foreach ($o in @($sk.others | Where-Object { $null -ne $_ })) {
        if ($o -isnot [string] -or $o.Trim() -cnotmatch '^[^:\s][^:]*(:[^:\s][^:]*)*: (use|skip: \S.*)$') { throw "Each skills.others item must be `"<skill>: use`" or `"<skill>: skip: <reason>`": $o" }
        OneLine $o.Trim() 'skills.others' 300
    })
    foreach ($k in $sk.PSObject.Properties.Name) { if (!$names.Contains($k) -and $k -cne 'others') { throw "Unsupported skills key: $k. The standard skills are $(@($list | ForEach-Object { $_.key }) -join ', ')." } }
    $out.names = $names
    return $out
}
# The plan's skill choices in words, for briefs and the audit. A plan from before backlog 14 has no names.
function SkillNames($sk) { if (Has $sk 'names') { $sk.names } else { [pscustomobject][ordered]@{ponytail='ponytail';specKit='Spec Kit';graphify='graphify'} } }
function SkillsText($sk) { $names = SkillNames $sk; (@(foreach ($k in $names.PSObject.Properties.Name) { "$($names.$k) $($sk.$k)" }) + @($sk.others | Where-Object { $_ })) -join '; ' }
function SlugOk([string]$s,[int]$max) { $s -cmatch '^[a-z0-9]+(-[a-z0-9]+)*$' -and $s.Length -le $max }

function RelPath([string]$p,[string]$field) {
    $segments = @(($p.Trim() -replace '\\','/') -split '/+' | Where-Object { $_ -and $_ -ne '.' })
    $r = $segments -join '/'
    if (!$r) { throw "$field may not own the whole project; name folders or files." }
    if ($r -match '^[a-zA-Z]:' -or ($segments -contains '..') -or $r -match '[*?<>|":]' -or @($segments | Where-Object { $_ -match '^\s|\s$|\.$' }).Count) { throw "$field has an invalid project path: $p" }
    $top = ($r -split '/')[0]
    if ($top -in $SessionProtected) { throw "$field may not own $top." }
    return $r
}
function SamePath([string]$a,[string]$b) { $a -and $b -and [IO.Path]::GetFullPath($a).TrimEnd('\','/') -eq [IO.Path]::GetFullPath($b).TrimEnd('\','/') }
# git in a folder; exit, output and error text. A missing git is exit -1.
function GitRun([string[]]$argv,[string]$cwd=$projectPath) {
    $git = Get-Command (Exe 'git') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$git) { return @{exit=-1;out='';err='git was not found'} }
    $r = RunProcess $git.Source $argv '' 60 $cwd
    return @{exit=$r.exit;out="$($r.stdout)".Trim();err="$($r.stderr)".Trim()}
}
function RepoTop([string]$dir) { $r = GitRun @('rev-parse','--show-toplevel') $dir; if ($r.exit -eq 0 -and $r.out) { [IO.Path]::GetFullPath($r.out) } else { '' } }
function Under([string]$path,[string]$owned) { $a = $path.ToLowerInvariant(); $b = $owned.ToLowerInvariant(); $a -eq $b -or $a.StartsWith("$b/") }

# --- Graphs -----------------------------------------------------------------------------------------------------
# Validate a graph object and return the normalised form. Paths for empty builder/tester nodes come from checks.json.
function NormalizeGraph($g,$cfg,[string]$size,[string]$forceSource) {
    if ($g -isnot [Management.Automation.PSCustomObject]) { throw 'The graph must be a JSON object.' }
    foreach ($prop in $g.PSObject.Properties) { if ($prop.Name -cnotin 'id','label','source','reason','defaultId','nodes','reviewer','gates') { throw "Unsupported graph key: $($prop.Name)." } }
    if ($g.id -isnot [string] -or !(SlugOk $g.id 40)) { throw 'Graph id must be lower-case words joined by hyphens, at most 40 characters.' }
    $source = if ($forceSource) { $forceSource } else { "$($g.source)" }
    if ($source -cnotin 'built-in','catalog','project') { throw 'Graph source must be built-in, catalog or project.' }
    $out = [ordered]@{id=$g.id;label=(OneLine $g.label 'Graph label' 60);source=$source;reason=(OneLine $g.reason 'Graph reason' 300 -Optional);defaultId="$(if (Has $g 'defaultId') { $g.defaultId })";nodes=@();reviewer=$null;gates=@('checks','final-review','owner')}
    if ($source -eq 'project' -and !$out.reason) { throw 'A project graph needs reason: why no default fitted.' }
    if ($out.defaultId -and !(SlugOk $out.defaultId 80)) { throw 'Graph defaultId is not a catalog id.' }
    $nodes = @($g.nodes)
    if (!(Has $g 'nodes') -or $g.nodes -isnot [array] -or $nodes.Count -lt 1 -or $nodes.Count -gt 8) { throw 'A graph needs 1 to 8 nodes.' }
    $row = $SessionSizeRow[$size]
    $ids = @{}
    foreach ($n in $nodes) {
        if ($n -isnot [Management.Automation.PSCustomObject]) { throw 'Each node must be an object.' }
        foreach ($prop in $n.PSObject.Properties) { if ($prop.Name -cnotin 'id','kind','label','job','paths','helpers','review','risk','after','worktree') { throw "Unsupported node key: $($prop.Name)." } }
        if ($n.id -isnot [string] -or !(SlugOk $n.id 30) -or $n.id -in $SessionReserved) { throw "Invalid node id: $($n.id). Use lower-case words joined by hyphens, not a gate name." }
        if ($ids[$n.id]) { throw "Duplicate node id: $($n.id)." }
        $ids[$n.id] = $true
        if ($n.kind -isnot [string] -or !(SlugOk $n.kind 30)) { throw "Node $($n.id) needs a kind (lower-case words joined by hyphens)." }
        $paths = @(foreach ($p in @($n.paths | Where-Object { $null -ne $_ })) { if ($p -isnot [string]) { throw "Node $($n.id) paths must be text." }; RelPath $p "Node $($n.id)" })
        if (!$paths.Count -and $n.kind -eq 'builder') { $paths = @($cfg.sourcePaths | ForEach-Object { RelPath $_ 'checks.json sourcePaths' }); if (!$paths.Count) { throw 'The builder owns sourcePaths, but checks.json has none. Set sourcePaths or give the node paths.' } }
        if (!$paths.Count -and $n.kind -eq 'tester') { $paths = @($cfg.testPaths | ForEach-Object { RelPath $_ 'checks.json testPaths' }); if (!$paths.Count) { throw 'The tester owns testPaths, but checks.json has none. Set testPaths or give the node paths.' } }
        $helpers = if (Has $n 'helpers') { $n.helpers } else { $null }
        $default = if ($n.kind -eq 'tester') { $row[1] } else { $row[0] }
        if ($null -eq $helpers) { $helpers = $default }
        if (!(($helpers -is [int] -or $helpers -is [long]) -and $helpers -ge 0 -and $helpers -le 5)) { throw "Node $($n.id) helpers must be a whole number from 0 to 5." }
        # Built-in shapes and catalog drafts are starting points: they never cut below the proposal's size.
        if ($source -ne 'project') { $helpers = [Math]::Max([int]$helpers,$default) }
        # Lean loop (D1): no per-agent Codex review by default. A project graph turns one on for a node it names as
        # risky, with the reason in risk. Built-in and catalog drafts never carry one.
        $review = if (Has $n 'review') { $n.review } else { $false }
        if ($review -isnot [bool]) { throw "Node $($n.id) review must be true or false." }
        $risk = if ($source -eq 'project') { OneLine $(if (Has $n 'risk') { $n.risk } else { $null }) "Node $($n.id) risk" 200 -Optional } else { '' }
        if ($review -and $source -eq 'project' -and !$risk) { throw "Node $($n.id) asks for its own Codex review: that is only for a risky node. Add risk: one line saying what is risky, or leave review out (the final review covers it)." }
        $review = $review -and [bool]$risk
        $after = @($n.after | Where-Object { $null -ne $_ })
        # Backlog 12: a node may run in its own git worktree, only when the project is the root of a git repository.
        $worktree = if (Has $n 'worktree') { $n.worktree } else { $false }
        if ($worktree -isnot [bool]) { throw "Node $($n.id) worktree must be true or false." }
        if ($worktree -and (($gitPrefix = GitRun @('rev-parse','--show-prefix') $projectPath).exit -ne 0 -or $gitPrefix.out)) { throw "Node $($n.id) asks for its own worktree, but the project is not the root of a git repository. Leave worktree out: the agents share the project folder." }
        $out.nodes += [ordered]@{id=$n.id;kind=$n.kind;label=(OneLine $n.label "Node $($n.id) label" 40);job=(OneLine $n.job "Node $($n.id) job" 600);paths=@($paths);helpers=[int]$helpers;review=$review;risk=$risk;after=@($after);defaultHelpers=$default;worktree=$worktree}
    }
    foreach ($n in $out.nodes) { foreach ($a in $n.after) { if ($a -isnot [string] -or !$ids[$a] -or $a -eq $n.id) { throw "Node $($n.id) follows an unknown node: $a." } } }
    # No cycles: repeatedly remove nodes whose predecessors are gone.
    $left = @($out.nodes); $doneIds = @{}
    while ($left.Count) {
        $ready = @($left | Where-Object { $n = $_; !@($n.after | Where-Object { !$doneIds[$_] }).Count })
        if (!$ready.Count) { throw 'The graph has a cycle in its after lists.' }
        foreach ($n in $ready) { $doneIds[$n.id] = $true }
        $left = @($left | Where-Object { !$doneIds[$_.id] })
    }
    # Agents share the folder: no two nodes may own the same path or one inside another.
    for ($i = 0; $i -lt $out.nodes.Count; $i++) { for ($j = $i + 1; $j -lt $out.nodes.Count; $j++) {
        foreach ($a in $out.nodes[$i].paths) { foreach ($b in $out.nodes[$j].paths) {
            if ((Under $a $b) -or (Under $b $a)) { throw "Nodes $($out.nodes[$i].id) and $($out.nodes[$j].id) both own $a / $b. Give each node its own paths." }
        } }
    } }
    # Lean loop (D1): no reviewer session by default. Only a project graph may add one, as an object.
    $rv = if ($source -eq 'project' -and (Has $g 'reviewer') -and $g.reviewer -isnot [bool]) { $g.reviewer } else { $null }
    if (!$rv) { return $out }
    $out.gates = @('checks','reviewer','final-review','owner')
    $rvHelpers = if ($rv -and (Has $rv 'helpers')) { $rv.helpers } else { $row[2] }
    if (!(($rvHelpers -is [int] -or $rvHelpers -is [long]) -and $rvHelpers -ge 0 -and $rvHelpers -le 5)) { throw 'reviewer.helpers must be a whole number from 0 to 5.' }
    if ($source -ne 'project') { $rvHelpers = [Math]::Max([int]$rvHelpers,$row[2]) }
    $rvJob = if ($rv -and (Has $rv 'job')) { OneLine $rv.job 'reviewer.job' 600 } else { 'Judge the proof against the criteria first and the diff second; record a verdict.' }
    $out.reviewer = [ordered]@{job=$rvJob;helpers=[int]$rvHelpers;defaultHelpers=$row[2]}
    return $out
}
# Lean loop (D6, display "image"): one static SVG picture of the graph and its gates; returns the file path.
function GraphSvg($g,[string]$file) {
    $nodes = @($g.nodes); $depth = @{}
    while ($depth.Count -lt $nodes.Count) { foreach ($n in $nodes) { if (!$depth.ContainsKey($n.id) -and !@(@($n.after) | Where-Object { !$depth.ContainsKey($_) }).Count) { $depth[$n.id] = 1 + [int](@(@($n.after) | ForEach-Object { $depth[$_] }) + -1 | Measure-Object -Maximum).Maximum } } }
    $pos = @{}; $rows = @{}
    foreach ($n in $nodes) { $c = $depth[$n.id]; $row = [int]$rows[$c]; $rows[$c] = $row + 1; $pos[$n.id] = @((20 + 230 * $c),(20 + 80 * $row),"$($n.label)$(if ($n.review) { ' (own review)' })") }
    $maxCol = [int]($depth.Values | Measure-Object -Maximum).Maximum
    $tall = [int]($rows.Values | Measure-Object -Maximum).Maximum
    $gates = @('Checks') + @(if ($g.reviewer) { 'Reviewer' }) + @('Final review','Owner')
    for ($i = 0; $i -lt $gates.Count; $i++) { $pos["gate$i"] = @((20 + 230 * ($maxCol + 1 + $i)),(20 + 40 * ($tall - 1)),$gates[$i]) }
    $edges = @(foreach ($n in $nodes) { foreach ($a in @($n.after)) { "$a|$($n.id)" } }) + @(foreach ($n in $nodes) { if (!@($nodes | Where-Object { @($_.after) -contains $n.id }).Count) { "$($n.id)|gate0" } }) + @(for ($i = 1; $i -lt $gates.Count; $i++) { "gate$($i - 1)|gate$i" })
    $esc = { param($t) [Security.SecurityElement]::Escape("$t") }
    $out = @("<svg xmlns='http://www.w3.org/2000/svg' width='$(20 + 230 * ($maxCol + 1 + $gates.Count))' height='$(40 + 80 * $tall)' font-family='Segoe UI, sans-serif' font-size='13'>",
        "<defs><marker id='a' markerWidth='8' markerHeight='8' refX='8' refY='4' orient='auto'><path d='M0,0 L8,4 L0,8 z' fill='#555'/></marker></defs>",
        "<rect width='100%' height='100%' fill='#fff'/>")
    foreach ($e in $edges) { $f, $t = $e -split '\|'; $a = $pos[$f]; $b = $pos[$t]; $out += "<line x1='$($a[0] + 190)' y1='$($a[1] + 25)' x2='$($b[0])' y2='$($b[1] + 25)' stroke='#555' marker-end='url(#a)'/>" }
    foreach ($k in $pos.Keys) { $q = $pos[$k]; $gate = $k -like 'gate*'; $out += "<rect x='$($q[0])' y='$($q[1])' width='190' height='50' rx='8' fill='$(if ($gate) { '#eef2f7' } else { '#fdf6e3' })' stroke='#555'/><text x='$($q[0] + 95)' y='$($q[1] + 30)' text-anchor='middle'>$(& $esc $q[2])</text>" }
    WriteText $file (($out + '</svg>') -join "`n")
    return $file
}
function GraphFolder { Join-Path $projectPath '.vibe-loop\graphs' }
# Resolve a proposal's graph name to its raw object and, for a project graph, its file hash.
function ResolveGraph([string]$name) {
    if ($name -in 'standard','investigate-first' -or $name -like 'catalog:*') {
        $id = $name -replace '^catalog:',''
        if (!(SlugOk $id 80)) { throw "Unknown graph: $name." }
        $json = NodeText (Join-Path $kit 'defaults\catalog.cjs') @('graph',$id)
        return @{graph=($json | ConvertFrom-Json);hash='';file=''}
    }
    if (!(SlugOk $name 40)) { throw "Unknown graph: $name. Use standard, investigate-first, catalog:<id> or a saved project graph id." }
    $file = Join-Path (GraphFolder) "$name.json"
    if (![IO.File]::Exists($file)) { throw "No saved project graph $name. Save it first with -Action SaveGraph." }
    return @{graph=((FileText $file) | ConvertFrom-Json);hash=(Get-FileHash -LiteralPath $file).Hash;file=$file}
}
function SaveGraphAction([string]$graphFile) {
    $raw = (FileText (Resolve-Path -LiteralPath $graphFile).Path) | ConvertFrom-Json
    $cfg = (FileText (Join-Path $projectPath '.vibe-loop\checks.json')) | ConvertFrom-Json
    $norm = NormalizeGraph $raw $cfg 'small' 'project'
    if ($norm.id -in 'standard','investigate-first') { throw "$($norm.id) is a built-in graph. Give the custom graph its own id." }
    $node = (Get-Command (Exe 'node') -CommandType Application | Select-Object -First 1).Source
    $saved = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $said = (& $node (Join-Path $kit 'defaults\catalog.cjs') show $norm.id 2>&1 | Out-String); $isCatalog = $LASTEXITCODE -eq 0 } finally { $ErrorActionPreference = $saved }
    if (!$isCatalog -and $said -notmatch 'Use list \[pack\]') { throw "The catalog could not be checked, so the graph was not saved: $(($said.Trim() -split '\r?\n')[0])" }
    if ($isCatalog) { throw "$($norm.id) is a catalog default. Give the custom graph its own id." }
    $save = [ordered]@{id=$norm.id;label=$norm.label;source='project';reason=$norm.reason;defaultId=$norm.defaultId;nodes=@($raw.nodes);reviewer=$(if (Has $raw 'reviewer') { $raw.reviewer } else { $null })}
    if ($null -eq $save.reviewer) { $save.Remove('reviewer') }
    $file = Join-Path (GraphFolder) "$($norm.id).json"
    WriteText $file (JsonOut $save)
    return $file
}

# --- State from the records -------------------------------------------------------------------------------------
function SinceApproval {
    if (!$approved) { return @() }
    $at = -1; for ($i = 0; $i -lt @($history).Count; $i++) { $e = @($history)[$i]; if ($e.kind -eq 'approved' -and [int]$e.revision -eq [int]$approved.revision) { $at = $i } }
    $out = @(); foreach ($e in @($history | Select-Object -Skip ($at + 1))) { if ($e.kind -eq 'approved') { break }; $out += $e }
    return $out
}
# The graph and team the run executes are the ones bound into plan-<n>.txt (planHash), not the event's copy.
function BoundLine([string]$name) {
    $plan = Join-Path $dir "plan-$([int]$approved.revision).txt"
    if ((Get-FileHash -LiteralPath $plan).Hash -ne (ApprovedProposal).planHash) { throw 'The approved plan file changed. Propose again.' }
    $line = @(Get-Content -LiteralPath (Join-Path $dir "plan-$([int]$approved.revision).txt") -Encoding UTF8 | Where-Object { $_ -like "${name}: *" } | Select-Object -First 1)
    if (!$line.Count) { throw "The approved plan has no $name line." }
    return ($line[0].Substring($name.Length + 2) | ConvertFrom-Json)
}
function ApprovedProposal { $history | Where-Object { $_.kind -eq 'proposal' -and [int]$_.revision -eq [int]$approved.revision } | Select-Object -Last 1 }
function ParseUtc($s) { if ($s -is [DateTime]) { return $s.ToUniversalTime() }; if ($s) { try { return [DateTime]::Parse($s,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } catch { } }; return [DateTime]::MinValue }
# The confirmed checks as they were at Approve (kept outside the project, so an agent cannot swap them).
function BoundChecks { $f = Join-Path $dir "checks-r$([int]$approved.revision).json"; if (![IO.File]::Exists($f)) { throw 'The checks bound at Approve are missing. Propose again.' }; $list = (FileText $f) | ConvertFrom-Json; @($list | ForEach-Object { $_ }) }
function SessionCfg { (FileText (Join-Path $projectPath '.vibe-loop\checks.json')) | ConvertFrom-Json }
function StallSeconds($cfg) { 60 * $(if (Has $cfg 'stallMinutes') { [double]$cfg.stallMinutes } else { 10 }) }

function View {
    $prop = ApprovedProposal
    $g = BoundLine 'GRAPH'
    $v = [ordered]@{revision=[int]$approved.revision;graph=$g;team=(BoundLine 'TEAM');round=1;nodes=[ordered]@{};gates=@{};gateFiles=@{};gateFindings=@{};end=$null;proposal=$prop}
    $specs = @($g.nodes) + @(if ($g.reviewer) { [pscustomobject]@{id='reviewer';kind='reviewer';label='Reviewer';job=$g.reviewer.job;paths=@();helpers=$g.reviewer.helpers;review=$false;after=@()} })
    foreach ($s in $specs) { $v.nodes[$s.id] = @{spec=$s;state='waiting';session='';hostId='';claudeId='';transcript='';lastUtc=$null;helpers=@();reviews=@();stalls=@();sent=$true;file='';round=0;regUtc=$null;briefed=$false;go=$false;goRound=0;busyUntil=[DateTime]::MinValue;ready=$false;worktree='';branch='';merged='';conflicts=@()} }
    # A registration in an earlier revision of this graph session still names the node's session (fix rounds and
    # later revisions go back to the same session).
    foreach ($e in $history) {
        if ($e.kind -eq 'node' -and $e.registered -and $v.nodes.Contains("$($e.node)")) { $n = $v.nodes["$($e.node)"]; $n.session = $e.session; $n.hostId = "$($e.hostId)"; $n.claudeId = "$($e.claudeSessionId)"; $n.transcript = "$($e.transcript)"; $n.worktree = "$($e.worktree)"; $n.branch = "$($e.branch)" }
        # A worktree node's branch is merged into the project folder up to this commit (backlog 12), across revisions.
        if ($e.kind -eq 'merge' -and $v.nodes.Contains("$($e.node)")) { $n = $v.nodes["$($e.node)"]; if ($e.state -eq 'merged') { $n.merged = "$($e.commit)"; $n.conflicts = @() } else { $n.conflicts = @($e.files) } }
    }
    foreach ($e in (SinceApproval)) {
        if ($e.round -and [int]$e.round -gt $v.round -and $e.kind -in 'node','gate') { $v.round = [int]$e.round }
        $n = if ($e.node -and $v.nodes.Contains("$($e.node)")) { $v.nodes["$($e.node)"] } else { $null }
        switch ($e.kind) {
            'node' { if ([int]$e.round -lt $n.round) { continue }; if ($e.briefed) { $n.briefed = $true }; if ($e.go) { $n.go = $true; $n.goRound = [int]$e.round }; $n.state = $e.state; $n.sent = [bool]$e.sent; $n.round = [int]$e.round; if ($e.file) { $n.file = $e.file }; if ($e.state -ne 'stalled') { $n.lastUtc = ParseUtc $e.utc }; if ($e.registered) { $n.regUtc = ParseUtc $e.utc } }
            'helper' { $n.helpers += $e; $n.lastUtc = ParseUtc $e.utc }
            'ready' { if ($n) { $n.ready = $true; $n.lastUtc = ParseUtc $e.utc } }
            'busy' { if ($n) { $n.lastUtc = ParseUtc $e.utc; $n.busyUntil = $n.lastUtc.AddMinutes([int]$e.minutes) } }
            'review' { if ($n) { $n.reviews += $e; $n.lastUtc = ParseUtc $e.utc } }
            'stalled' { if ($n) { $n.stalls += $e } }
            'gate' {
                if ($e.state -in 'fail','blocked') { $v.gateFindings["$($e.gate)/$($e.round)"] = @($e.findings) }
                # A gate left 'running' by a process that is gone (a host tool timeout) counts as not started.
                $st = $e.state
                if ($st -eq 'running' -and !($e.pid -and (Get-Process -Id ([int]$e.pid) -ErrorAction SilentlyContinue))) {
                    $st = $null
                    if ($e.gate -eq 'final-review' -and $e.file -and [IO.File]::Exists($e.file)) { $saved = (FileText $e.file) | ConvertFrom-Json; if ($saved.state -eq 'revise') { $st = 'fail'; $v.gateFindings["final-review/$($e.round)"] = @($saved.findings) } }
                }
                $v.gates["$($e.gate)/$($e.round)"] = $st; if ($e.file) { $v.gateFiles["$($e.gate)/$($e.round)"] = $e.file }
            }
            'end' { $v.end = $e }
        }
    }
    return $v
}
function NodeOf($v,[string]$id) { if (!$id -or !$v.nodes.Contains($id)) { throw "Unknown node: $id. Nodes: $(@($v.nodes.Keys) -join ', ')." }; $v.nodes[$id] }
function WorkNodes($v) { @($v.nodes.Values | Where-Object { $_.spec.id -ne 'reviewer' }) }
function RevFolder { Join-Path $sessionFolder "r$([int]$approved.revision)" }
function Brief([string]$id) { Join-Path (RevFolder) "briefs\$id.md" }
function ReportFile([string]$id) { Join-Path (RevFolder) "reports\$id.md" }
function BaselineDir { Join-Path $dir "baseline-r$([int]$approved.revision)" }
function Q([string]$text) { "'" + $text.Replace("'","''") + "'" }
function KitLine([string]$action,[string]$rest) { "& $(Q (Join-Path $kit 'loop.ps1')) -Action $action -Project $(Q $projectPath) -Engine $Engine -Session $Session$(if ($rest) { " $rest" })" }
function SessionName($v,$spec) { $t = "VL $($v.graph.label): $($spec.label)"; if ($t.Length -gt 60) { $t = $t.Substring(0,60).TrimEnd() }; $t }
function NodeEvent($v,$n,[string]$state,[string]$text,$extra=@{}) {
    $e = [ordered]@{kind='node';node=$n.spec.id;nodeKind=$n.spec.kind;label=$n.spec.label;state=$state;session=$n.session;hostId=$n.hostId;round=$v.round;text=$text;utc=(NowUtc)}
    foreach ($k in $extra.Keys) { $e[$k] = $extra[$k] }
    Emit $e
}
function Log2([string]$kind,[string]$text) { if ($NoEmit) { return } $clean = AddLogLine $sessionFolder $kind $text @($projectPath,$Session); if ($clean) { Emit ([ordered]@{kind='log';entry=$kind;text=$clean}) } }

# --- Files: baseline, diffs, snapshots ---------------------------------------------------------------------------
function FilesUnder([string]$root,[string[]]$rels) {
    $found = @{}
    foreach ($r in $rels) {
        $full = Join-Path $root ($r -replace '/',[IO.Path]::DirectorySeparatorChar)
        $linked = $false
        for ($at = $full; $at -and $at.Length -gt $root.TrimEnd('\').Length; $at = [IO.Path]::GetDirectoryName($at)) { $item = Get-Item -LiteralPath $at -Force -ErrorAction SilentlyContinue; if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $linked = $true } }
        if ($linked) { continue }
        if ([IO.File]::Exists($full)) { $found[$r] = $full }
        elseif ([IO.Directory]::Exists($full) -and !((Get-Item -LiteralPath $full -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $stack = New-Object Collections.Generic.Stack[string]; $stack.Push($full)
            while ($stack.Count) {
                $d = $stack.Pop()
                foreach ($f in [IO.Directory]::GetFiles($d)) { if (!((Get-Item -LiteralPath $f -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { $found[($f.Substring($root.TrimEnd('\').Length + 1) -replace '\\','/')] = $f } }
                foreach ($sub in [IO.Directory]::GetDirectories($d)) {
                    if ([IO.Path]::GetFileName($sub) -in 'node_modules','.git' -or ((Get-Item -LiteralPath $sub -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                    $stack.Push($sub)
                }
            }
        }
    }
    return $found
}
function CopySnapshot([string[]]$rels,[string]$target) {
    foreach ($kv in (FilesUnder $projectPath $rels).GetEnumerator()) {
        $to = Join-Path $target ($kv.Key -replace '/',[IO.Path]::DirectorySeparatorChar)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        [IO.File]::Copy($kv.Value,$to,$true)
    }
    WriteText (Join-Path $target '.paths.json') (JsonOut @($rels))
}
function AllPaths($graph) { @($graph.nodes | ForEach-Object { $_.paths }) | Sort-Object -Unique }
function DiffOf([string[]]$rels,[int]$max=150000) { (DiffChunks $rels $max) -join "`n" }
# The folder holding the files as one review read them (backlog 16: a later review in the round reads only what changed since).
function ReviewedDir([string]$id,[int]$round,[int]$k) { Join-Path $dir "reviewed-r$([int]$approved.revision)\$id-r$round-$k" }
# A list of chunks of at most $max characters, split between files (a larger file's diff is split in parts).
function DiffChunks([string[]]$rels,[int]$max=150000,[string]$base=(BaselineDir)) {
    $old = FilesUnder $base $rels; $new = FilesUnder $projectPath $rels
    $git = Get-Command (Exe 'git') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $parts = New-Object Collections.Generic.List[string]
    foreach ($rel in (@($old.Keys) + @($new.Keys) | Sort-Object -Unique)) {
        $a = $old[$rel]; $b = $new[$rel]
        if ($a -and $b -and (Get-FileHash -LiteralPath $a).Hash -eq (Get-FileHash -LiteralPath $b).Hash) { continue }
        if ($git -and $a -and $b) {
            $d = & $git.Source -c core.autocrlf=false -c core.safecrlf=false diff --no-index --no-color -- $a $b 2>$null | Out-String
            $global:LASTEXITCODE = 0
            $d = $d.Replace(($a -replace '\\','/'),"a/$rel").Replace(($b -replace '\\','/'),"b/$rel")
            $parts.Add("=== $rel (changed)`n$d")
        } elseif ($b) {
            $size = (Get-Item -LiteralPath $b).Length
            $head = [IO.File]::ReadAllBytes($b) | Select-Object -First 8000
            if ($head -contains 0) { $parts.Add("=== $rel ($(if ($a) { 'changed' } else { 'new' }), binary file of $size bytes: not reviewed as text; judge it from its name, size and the agent's report)") }
            else { $parts.Add("=== $rel ($(if ($a) { 'changed' } else { 'new' }))`n$([IO.File]::ReadAllText($b))") }
        }
        else { $parts.Add("=== $rel (deleted)") }
    }
    if (!$parts.Count) { return @('(no changes in these paths)') }
    $chunks = @(); $cur = ''
    foreach ($p in $parts) {
        $pieces = @(); for ($i = 0; $i -lt $p.Length; $i += $max) { $pieces += $p.Substring($i,[Math]::Min($max,$p.Length - $i)) }
        foreach ($piece in $pieces) {
            if ($cur -and ($cur.Length + $piece.Length + 1) -gt $max) { $chunks += $cur; $cur = '' }
            $cur = if ($cur) { "$cur`n$piece" } else { $piece }
        }
    }
    if ($cur) { $chunks += $cur }
    return $chunks
}
# One Codex review per chunk; every chunk must pass. The record keeps every chunk's process evidence.
function KitCodexChunked([string]$head,[string[]]$chunks,[string]$tail,[string]$recordBase) {
    $all = [ordered]@{state='pass';reason='';verdict='PASS';findings=@();bans=@();tests=@();notes=@();improve=@();fine=@();process=$null;processes=@()}
    for ($i = 0; $i -lt $chunks.Count; $i++) {
        $part = if ($chunks.Count -gt 1) { "This is part $($i + 1) of $($chunks.Count) of the changes; the other parts are reviewed separately.`n" } else { '' }
        $rec = KitCodex "$head`n$part$($chunks[$i])`n$tail" $(if ($chunks.Count -gt 1) { "$recordBase-part$($i + 1)" } else { $recordBase })
        if ($rec.process) { $all.processes += @($rec.processes | Where-Object { $_ }); if (!@($rec.processes).Count) { $all.processes += $rec.process }; $all.process = $rec.process }
        $all.findings += @($rec.findings); $all.bans += @($rec.bans); $all.tests += @($rec.tests); $all.notes += @($rec.notes); $all.improve += @($rec.improve); $all.fine += @($rec.fine); if ("$($rec.built)" -like 'no*' -or !$all.built) { $all.built = "$($rec.built)" }
        if ($rec.state -eq 'revise') { $all.state = 'revise'; $all.verdict = 'REVISE' }
        elseif ($rec.state -eq 'unavailable' -and $all.state -ne 'revise') { $all.state = 'unavailable'; $all.reason = $rec.reason }
    }
    return $all
}

# --- Codex, run by the kit (D2, D6) ------------------------------------------------------------------------------
function QuoteArgument([string]$s) { '"' + (($s -replace '(\\*)"','$1$1\"') -replace '(\\+)$','$1$1') + '"' }
function FindCodexCli {
    $native = Get-Command (Exe 'codex') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($native) { return @{exe=$native.Source;prefix=@()} }
    $shim = Get-Command codex.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$shim) { return $null }
    $entry = Join-Path (Split-Path $shim.Source) 'node_modules\@openai\codex\bin\codex.js'
    if (![IO.File]::Exists($entry)) { return $null }
    return @{exe=(Get-Command (Exe 'node') -CommandType Application | Select-Object -First 1).Source;prefix=@($entry)}
}
# No Codex CLI: the same review runs as a blind Claude review (a fresh claude -p process that only reads the project).
function FindClaudeCli {
    $native = Get-Command (Exe 'claude') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($native) { return @{exe=$native.Source;prefix=@()} }
    $shim = Get-Command claude.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$shim) { return $null }
    $pkg = Join-Path (Split-Path $shim.Source) 'node_modules\@anthropic-ai\claude-code'
    if ([IO.File]::Exists((Join-Path $pkg 'bin\claude.exe'))) { return @{exe=(Join-Path $pkg 'bin\claude.exe');prefix=@()} }
    if ([IO.File]::Exists((Join-Path $pkg 'cli.js'))) { return @{exe=(Get-Command (Exe 'node') -CommandType Application | Select-Object -First 1).Source;prefix=@((Join-Path $pkg 'cli.js'))} }
    return $null
}
# Run one process with stdin text and a time limit; returns exit, output and process evidence. $unset: environment
# variables the child must not inherit.
function RunProcess([string]$exe,[string[]]$argv,[string]$stdin,[int]$seconds,[string]$cwd=$projectPath,[string[]]$unset=@()) {
    $psi = New-Object Diagnostics.ProcessStartInfo $exe
    $psi.Arguments = (@($argv) | ForEach-Object { QuoteArgument $_ }) -join ' '
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $cwd
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
    foreach ($name in $unset) { $psi.EnvironmentVariables.Remove($name) }
    $start = NowUtc
    $p = [Diagnostics.Process]::Start($psi)
    $so = $p.StandardOutput.ReadToEndAsync(); $se = $p.StandardError.ReadToEndAsync()
    try { $bytes = $utf8.GetBytes("$stdin"); $p.StandardInput.BaseStream.Write($bytes,0,$bytes.Length); $p.StandardInput.Close() } catch { }
    $timedOut = !$p.WaitForExit($seconds * 1000)
    if ($timedOut) { if ($IsWin) { & taskkill.exe /T /F /PID $p.Id 2>$null | Out-Null } else { $p.Kill($true) }; [void]$p.WaitForExit(5000) }
    $p.WaitForExit()
    return [ordered]@{exe=$exe;args=@($argv);pid=$p.Id;startUtc=$start;endUtc=(NowUtc);exit=$(if ($timedOut) { $null } else { $p.ExitCode });timedOut=$timedOut;stdout=$so.Result;stderr=$se.Result}
}
function KitCodex([string]$prompt,[string]$recordBase,[switch]$Repair) {
    $rec = [ordered]@{state='unavailable';reason='';verdict='';findings=@();bans=@();tests=@();notes=@();improve=@();fine=@();process=$null}
    if ($env:VIBE_LOOP_CODEX_REVIEW -eq 'off') { $rec.reason = 'turned off by VIBE_LOOP_CODEX_REVIEW=off'; return $rec }
    $reviewer = 'codex'; $cli = FindCodexCli
    if (!$cli) { $reviewer = 'claude'; $cli = FindClaudeCli }
    if (!$cli) { $rec.reason = 'codex CLI not found'; return $rec }
    $out = "$recordBase.md"
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out))
    $minutes = [double]((SessionCfg).minutesPerCall); if ($minutes -le 0) { $minutes = 15 }
    if ($reviewer -eq 'codex') {
        $argv = @($cli.prefix) + @('exec','--ephemeral','--disable','shell_tool','--disable','unified_exec','--ignore-user-config','--skip-git-repo-check','-s','read-only','-C',$projectPath,'-o',$out,'-')
        $r = RunProcess $cli.exe $argv $prompt ([int]($minutes * 60))
    } else {
        # Read and search tools only; safe mode skips the user's CLAUDE.md, hooks, plugins and MCP servers; nothing saved;
        # the ids of a calling Claude Code session are not passed on.
        $argv = @($cli.prefix) + @('-p','--no-session-persistence','--tools','Read,Grep,Glob','--safe-mode')
        $r = RunProcess $cli.exe $argv $prompt ([int]($minutes * 60)) $projectPath @('CLAUDECODE','CLAUDE_CODE_ENTRYPOINT','CLAUDE_CODE_SESSION_ID','CLAUDE_CODE_HOST_SESSION_ID','CLAUDE_CODE_CHILD_SESSION','CLAUDE_CODE_SESSION_ATTENDED','CLAUDE_CODE_MESSAGING_SOCKET','CLAUDE_CODE_MESSAGING_TOKEN')
        WriteText $out "$($r.stdout)"
    }
    $text = if ([IO.File]::Exists($out)) { [IO.File]::ReadAllText($out,$utf8).Trim() } else { '' }
    $rec.process = [ordered]@{reviewer=$reviewer;exe=$r.exe;args=$r.args;pid=$r.pid;startUtc=$r.startUtc;endUtc=$r.endUtc;exit=$r.exit;outFile=$out;outSha256=$(if ([IO.File]::Exists($out)) { (Get-FileHash -LiteralPath $out).Hash } else { '' })}
    if ($r.timedOut) { $rec.reason = "$reviewer did not finish in $minutes minutes"; return $rec }
    if ($r.exit -ne 0) { $rec.reason = "$reviewer exited $($r.exit)"; return $rec }
    $lines = @($text -split '\r?\n' | ForEach-Object { $_.TrimEnd() } | Where-Object { $_.Trim() })
    if (@($lines | Where-Object { $_ -cmatch '^VERDICT: ' }).Count -ne 1 -or !$lines.Count -or $lines[-1] -cnotmatch '^VERDICT: (PASS|REVISE)$') { $rec.reason = "$reviewer returned no single last VERDICT line"; return $rec }
    $rec.verdict = $Matches[1]
    $rec.findings = @($lines | Where-Object { $_ -cmatch '^(FINDING|CLAIM): \S' } | ForEach-Object { FindingText ($_ -creplace '^FINDING:\s*','') 400 })
    $rec.notes = @($lines | Where-Object { $_ -cmatch '^NOTE: \S' } | ForEach-Object { FindingText ($_ -creplace '^NOTE:\s*','') 300 })
    # Gain ratings (rounds follow gain): IMPROVE: <high|medium|low>: <area> - <what>, and FINE: <area> for parts already fine.
    $rec.improve = @($lines | Where-Object { $_ -cmatch '^IMPROVE: (high|medium|low): \S' } | ForEach-Object { $null = $_ -cmatch '^IMPROVE: (high|medium|low): (.+)$'; [ordered]@{gain=$Matches[1];text=(FindingText $Matches[2].Trim() 300)} })
    $rec.fine = @($lines | Where-Object { $_ -cmatch '^FINE: \S' } | ForEach-Object { FindingText ($_ -creplace '^FINE:\s*','') 200 })
    $rec.built = @($lines | Where-Object { $_ -cmatch '^BUILT: (yes|no)\b' } | Select-Object -First 1 | ForEach-Object { FindingText ($_ -creplace '^BUILT:\s*','') 300 })
    $rec.tests = @($lines | Where-Object { $_ -cmatch '^TEST: \S' } | ForEach-Object { FindingText ($_ -creplace '^TEST:\s*','') 300 })
    $rec.bans = @($lines | Where-Object { $_ -cmatch '^BAN: (.+?) :: (.+)$' } | ForEach-Object { $null = $_ -cmatch '^BAN: (.+?) :: (.+)$'; [ordered]@{pattern=$Matches[1].Trim();message=$Matches[2].Trim()} })
    # REVISE with no FINDING line: ask once more, with a short repair prompt. A second REVISE without a FINDING is a
    # pass with notes when it has notes, otherwise unavailable (held for the owner).
    if (!$rec.findings.Count -and $rec.verdict -eq 'REVISE') {
        if (!$Repair) {
            $again = KitCodex ($prompt + "`n`nYour answer said VERDICT: REVISE but gave no FINDING line. Give each blocking problem as a FINDING line tied to a numbered criterion, or end with VERDICT: PASS.") "$recordBase-repair" -Repair
            $again.processes = @($rec.process) + @($again.process | Where-Object { $_ })
            $again.notes = @(@($rec.notes) + @($again.notes) | Select-Object -Unique)
            return $again
        }
        if ($rec.notes.Count) { $rec.state = 'pass'; $rec.reason = 'pass with notes: REVISE twice without a FINDING line' } else { $rec.state = 'unavailable'; $rec.reason = 'codex said REVISE twice without a FINDING line' }
        return $rec
    }
    if ($rec.findings.Count) { $rec.state = 'revise' } else { $rec.state = 'pass' }
    $rec.processes = @($rec.process)
    return $rec
}
function NodeHashes($v) { $h = [ordered]@{}; foreach ($n in (WorkNodes $v)) { $h[$n.spec.id] = WorkHash $n }; $h }
function ChangedNodes($v,$was,$now) { @(WorkNodes $v | Where-Object { "$($was.($_.spec.id))" -ne "$($now[$_.spec.id])" }) }
function GapNoteText {
    $gapFile = Join-Path $projectPath '.vibe-loop\review-gaps.md'
    if (![IO.File]::Exists($gapFile)) { return '' }
    $rows = @([IO.File]::ReadAllLines($gapFile,$utf8) | Where-Object { $_ -match '^\|\s*R-\d+\s*\|' } | Select-Object -Last 5)
    if (!$rows.Count) { return '' }
    $items = foreach ($row in $rows) { $c = $row -split '\|'; "$(LessonText $c[2].Trim() 'a miss' 60) (passed by $(LessonText $c[3].Trim() 'earlier gates' 80)): $(LessonText $c[4].Trim() 'text withheld')" }
    return "`nEarlier gates in this project let these problems through; look for misses like them: $($items -join '; ')."
}
# Backlog 16: a node review's finding must name the numbered criterion it breaks, so reviews converge.
$CriterionPattern = '(?i)\bcriteri(?:on|a)\s*[:#]?\s*\d+|\bAC\s*-?\s*\d+'
$NodeReviewRule = 'Each FINDING must name the numbered acceptance criterion it breaks, as "criterion <n>"; a finding that names none is recorded as a note and does not block.'
$ReviewProtocol = 'Raise FINDING only for something that breaks a numbered acceptance criterion, the request of this round (the findings it was reopened for), or the agent''s own paths. Report any other behaviour change or edge case the criteria do not ask about as "NOTE: <text>"; notes are reported to the owner and are never sent back as work. Never ask to remove or weaken an existing test. Report each problem as "FINDING: <project-relative path>:<line> - <problem, the criterion it breaks, and proof>". Report a pattern agents must never write as "BAN: <regular expression> :: <message>". Report a test that would have caught a problem as "TEST: <what the test checks>". End with exactly one last line: "VERDICT: PASS" or "VERDICT: REVISE".'

# Lean loop (D2): the final review judges the product only. A finding blocks only when it names the criterion or quotes
# the owner's words it breaks, and points at a file and line or a visible defect; anything else is a note.
$FinalProtocol = 'Judge the product only, against the criteria and the owner''s request. First say on one line whether everything the plan lays out is built and working: "BUILT: yes" or "BUILT: no: <what is missing or broken>"; anything missing is a blocking defect. Write each blocking defect as "FINDING: <path>:<line> - criterion <n>: <defect and proof>" or "FINDING: <path>:<line> - request \"<the owner''s exact words>\": <defect and proof>"; for a defect seen in the output rather than at a line, write "visible: <where>" in place of <path>:<line>. A blocking defect counts as high gain. Then rate what could still be improved against the owner''s request, one line each, as "IMPROVE: <high|medium|low>: <path or area> - <what and why it matters to the request>"; high only when the owner would clearly notice the gain. List each part that is already fine as "FINE: <path or area>". When nothing left is worth another round, give no high item and say so on a NOTE line. Procedure, process, style, who did what, which tool or browser was used, and anything the criteria and request do not ask for go on "NOTE: <text>" lines; notes never block. Never ask to remove or weaken a test. Report a test that would have caught a defect as "TEST: <what it checks>", and a pattern agents must never write as "BAN: <regular expression> :: <message>". End with exactly one last line: "VERDICT: PASS" or "VERDICT: REVISE".'
# Rounds follow gain (owner, 2026-12-03). Everything left after a final review, highest gain first: a blocking finding
# is high; an IMPROVE line carries the reviewer's rating; with no ratings at all the notes count as low (fail-safe).
function AreaOf([string]$t) { if ($t -match '^\s*[`*]*([^\s:`*]+)') { ($Matches[1] -replace '\\','/') -replace '^(\./)+','' } else { '' } }
function GainItems($rec,[string[]]$frozen=@()) {
    $items = @(foreach ($f in @($rec.findings)) { [ordered]@{gain='high';text=$f;blocking=$true} })
    foreach ($i in @($rec.improve)) {
        # An area the last review called fine and that did not change stays frozen: its suggestions are notes.
        $ia = AreaOf $i.text
        if (@($frozen | Where-Object { Under $ia $_ }).Count) { $rec.notes += "Not reworked (an area already called fine): $($i.text)"; continue }
        $items += [ordered]@{gain=$i.gain;text=$i.text;blocking=$false}
    }
    if (!@($rec.improve).Count -and !@($rec.fine).Count) {
        $rec.ratings = 'none given: blocking findings count as high, the notes as low'
        $items += @(foreach ($nt in @($rec.notes)) { [ordered]@{gain='low';text=$nt;blocking=$false} })
    } else { $rec.ratings = 'given' }
    $rank = @{high=0;medium=1;low=2}
    $k = 0; @($items | ForEach-Object { [pscustomobject]@{i=$_;r=$rank[$_.gain];k=($k++)} } | Sort-Object r,k | ForEach-Object { $_.i })
}
# Round 1 is the build (owner, 2026-12-03): it ends only when the product is built to plan, the checks pass and the final
# review finds no blocking defect. Passes that repair it stay round 1 (at most repairPasses, default 2); rounds 2 and 3
# only improve. The kit records the pass that finished round 1 as a 'round1' event.
function RepairLimit { $c = SessionCfg; if ($null -ne $c.repairPasses) { [int]$c.repairPasses } else { 2 } }
function Round1Pass { $e = @(SinceApproval | Where-Object { $_.kind -eq 'round1' } | Select-Object -First 1); if ($e.Count) { [int]$e[0].pass } else { 0 } }
function LoopRound([int]$pass) { $k = Round1Pass; if ($k) { 1 + $pass - $k } else { 1 } }
function RoundLabel([int]$pass) { $k = Round1Pass; if ($k -and $pass -gt $k) { "Round $(1 + $pass - $k)" } elseif ($pass -gt 1) { "Round 1, repair pass $($pass - 1)" } else { 'Round 1' } }
# The next round's targets: the high items in the (at most three) areas with the most to gain.
function TopTargets($items) {
    $areas = @()
    foreach ($i in @($items | Where-Object { $_.gain -eq 'high' })) { $a = AreaOf $i.text; if ($a -notin $areas -and $areas.Count -lt 3) { $areas += $a } }
    @($items | Where-Object { $_.gain -eq 'high' -and (AreaOf $_.text) -in $areas } | ForEach-Object { $_.text })
}
# The two lists every round ends with, written beside the reviews, logged and returned for printing.
function RoundSummary($v,[int]$r,$items,[string[]]$prevTargets,[string[]]$moved,[string]$built='') {
    $label = RoundLabel $r
    $nowAreas = @($items | Where-Object { $_.gain -eq 'high' } | ForEach-Object { AreaOf $_.text })
    $improved = @(@($prevTargets | Where-Object { $_ -and (AreaOf $_) -notin $nowAreas } | ForEach-Object { "closed: $_" }) + @($moved | Where-Object { $_ }))
    if (!$improved.Count) { $improved = @(if ($r -eq 1) { 'first pass' } else { 'nothing measurable' }) }
    $left = @($items | Select-Object -First 10 | ForEach-Object { "[$($_.gain)$(if ($_.blocking) { ', blocking' })] $($_.text)" })
    WriteText (Join-Path (RevFolder) "round-$r-summary.md") ((@("# $label", '') + @(if ($built) { "Built to plan: $built"; '' }) + @('Improved this round:') + @($improved | ForEach-Object { "- $_" }) + @('', 'Could still be improved (highest gain first):') + @(if ($left.Count) { $left | ForEach-Object { "- $_" } } else { '- nothing worth another round' })) -join "`r`n")
    $line = "${label}: $(if ($built) { "built to plan: $built. " })improved: $($improved -join '; '). Could still be improved: $(if ($left.Count) { $left -join '; ' } else { 'nothing worth another round' })."
    Log2 'done' $line
    return $line
}
# Fail-safe (review fix 2): when Codex says REVISE but no finding follows the format, the format is what failed, not
# the product. Every FINDING then blocks for that review, and the record says so; a defect is never dropped as a note.
function FindingsFormatOk($rec,[string]$task) {
    if ($rec.state -ne 'revise' -or !@($rec.findings).Count) { return $true }
    if (@($rec.findings | Where-Object { FinalFindingBlocks $_ $task }).Count) { return $true }
    $rec.notes += 'The review did not follow the finding format (criterion or owner''s words, and a place), so every FINDING blocks for this review.'
    $rec.reason = 'finding format not followed; every FINDING blocks'
    return $false
}
function FinalFindingBlocks([string]$f,[string]$task) {
    if ($f -notmatch '^\s*[`*]*(visible:|[^\s:]+:\d+)') { return $false }
    if ($f -match $CriterionPattern) { return $true }
    $norm = { param($t) ("$t".ToLowerInvariant() -replace '\s+',' ').Trim() }
    foreach ($m in [regex]::Matches($f,'["“]([^"”]{3,})["”]')) { if ((& $norm $task).Contains((& $norm $m.Groups[1].Value))) { return $true } }
    return $false
}

# --- Learning (D8): same files and formats as the runner ----------------------------------------------------------
function WithLearnLock([scriptblock]$body) {
    $path = Join-Path $projectPath '.vibe-loop\learn.lock'
    for ($try = 0; ; $try++) { try { $h = [IO.File]::Open($path,'OpenOrCreate','ReadWrite','None'); break } catch [IO.IOException] { if ($try -ge 240) { throw 'The learning files stayed busy for a minute.' }; Start-Sleep -Milliseconds 250 } }
    try { & $body } finally { $h.Dispose() }
}
function AddGapRow([string]$category,[string]$finding,$passed,[string]$caughtBy) { WithLearnLock { AddGapRowLocked $category $finding $passed $caughtBy } }
function AddGapRowLocked([string]$category,[string]$finding,$passed,[string]$caughtBy) {
    $gapFile = Join-Path $projectPath '.vibe-loop\review-gaps.md'
    $body = if ([IO.File]::Exists($gapFile)) { [IO.File]::ReadAllText($gapFile,$utf8) } else { "| ID | Missed | Passed by | Finding | When | Caught by |`r`n|---|---|---|---|---|---|`r`n" }
    $rows = @($body -split '\r?\n' | Where-Object { $_ -match '^\|\s*R-\d+\s*\|' })
    $next = [int](1 + (@($rows | ForEach-Object { [int]([regex]::Match($_,'R-(\d+)').Groups[1].Value) }) + 0 | Measure-Object -Maximum).Maximum)
    $category = LessonText $category 'uncategorised' 60
    $said = LessonText $finding 'A problem the earlier gates passed.'
    $gates = (@($passed) | ForEach-Object { LessonText $_ '' 40 }) -join ', '
    $id = 'R-{0:D3}' -f $next
    $rows = @($rows | Select-Object -Last 19) + "| $id | $category | $gates | $said | $([DateTime]::UtcNow.ToString('yyyy-MM-dd')) | $caughtBy |"
    $header = @($body -split '\r?\n' | Where-Object { $_ -and $_ -notmatch '^\|\s*R-\d+\s*\|' })
    WriteText $gapFile (((@($header) + $rows) -join "`r`n") + "`r`n")
    Emit ([ordered]@{kind='gap';id=$id;category=$category;passed=@($passed);caughtBy=$caughtBy;text=$said;utc=(NowUtc)})
}
function LearnedItems { $f = Join-Path $projectPath '.vibe-loop\learned.json'; if ([IO.File]::Exists($f)) { @(((FileText $f) | ConvertFrom-Json).items | Where-Object { $_ }) } else { @() } }
function NextId($items,[string]$prefix) { $high = (@($items | ForEach-Object { if ($_.id -match "^$prefix-(\d+)$") { [int]$Matches[1] } }) + 0 | Measure-Object -Maximum).Maximum; '{0}-{1:D3}' -f $prefix,([int]$high + 1) }
function RecordLearnedItem($item) {
    if ($item.type -eq 'test') { WithLearnLock { $item.id = NextId @(LearnedItems) 'T'; RecordLearnedLocked $item }; return }
    RecordLearnedLocked $item
}
function RecordLearnedLocked($item) {
    $items = @(LearnedItems) + $item
    WriteText (Join-Path $projectPath '.vibe-loop\learned.json') ([ordered]@{items=@($items)} | ConvertTo-Json -Depth 8)
    Emit ([ordered]@{kind='learned';id=$item.id;type=$item.type;state=$item.state;text=$item.text;proof=$item.proof;finding=$item.finding;caughtBy=$item.caughtBy;utc=(NowUtc)})
}
function BanHits([string]$pattern,[string[]]$rels,[string]$root=$projectPath) {
    $rx = New-Object Text.RegularExpressions.Regex($pattern,[Text.RegularExpressions.RegexOptions]::Multiline,[TimeSpan]::FromSeconds(1))
    $hits = @()
    foreach ($kv in ((FilesUnder $root $rels).GetEnumerator() | Sort-Object Key)) {
        $n = 0
        foreach ($line in ([IO.File]::ReadAllText($kv.Value) -split '\r?\n')) { $n++; if ($rx.IsMatch($line)) { $hits += "$($kv.Key):$n" } }
    }
    return $hits
}
# A BAN idea from a review is proven when it matched the reviewed text and matches nothing in scope now.
function ProveBans($candidates,[string[]]$rels,[string]$caughtBy) { WithLearnLock { ProveBansLocked $candidates $rels $caughtBy } }
function ProveBansLocked($candidates,[string[]]$rels,[string]$caughtBy) {
    foreach ($b in @($candidates)) {
        $items = @(LearnedItems)
        $known = @($items | Where-Object { $_.type -eq 'ban' -and $_.pattern -ceq $b.pattern } | Select-Object -Last 1)
        if ($known.Count) {
            $hitsNow = @(); try { $hitsNow = @(BanHits $b.pattern $rels) } catch { continue }
            if ($known[0].state -eq 'proposed' -and $known[0].matchedBefore -and !$hitsNow.Count) {
                $bansFile = Join-Path $projectPath '.vibe-loop\bans.json'
                $raw = (FileText $bansFile) | ConvertFrom-Json
                foreach ($ban in @($raw.bans)) { if ($ban.id -ceq $known[0].id) { $ban.state = 'on'; $ban.proof = [ordered]@{before="matched $($known[0].matchedBefore) when the review found it";after='matches no line in scope after the fix'} } }
                WriteText $bansFile ($raw | ConvertTo-Json -Depth 6)
                $all = @(LearnedItems); foreach ($it in $all) { if ($it.id -ceq $known[0].id) { $it.state = 'adopted' } }
                WriteText (Join-Path $projectPath '.vibe-loop\learned.json') ([ordered]@{items=@($all)} | ConvertTo-Json -Depth 8)
                Emit ([ordered]@{kind='learned';id=$known[0].id;type='ban';state='adopted';text=$known[0].text;proof=[ordered]@{before="matched $($known[0].matchedBefore)";after='matches nothing now'};caughtBy=$caughtBy;utc=(NowUtc)})
            }
            continue
        }
        $id = NextId $items 'B'
        if (!(SafeCommandText $b.pattern)) { RecordLearnedItem ([ordered]@{id=$id;type='ban';state='note-only';text='A suggested ban held a credential or link and was not kept.';proof=$null;finding='';caughtBy=$caughtBy}); continue }
        try { $now = @(BanHits $b.pattern $rels) } catch { RecordLearnedItem ([ordered]@{id=$id;type='ban';state='note-only';text="The suggested ban is not a usable pattern: $(LessonText $b.message 'no message')";proof=$null;finding='';caughtBy=$caughtBy}); continue }
        $entry = [ordered]@{id=$id;pattern=$b.pattern;paths=@($rels);message=(LessonText $b.message 'A banned pattern.' 200);fix='Write it the way the fix did.';state='proposed';source='learned';proof=$null}
        if ($b.matchedBefore -and !$now.Count) { $entry.state = 'on'; $entry.proof = [ordered]@{before="matched $($b.matchedBefore) when the review found it";after='matches no line in scope after the fix'} }
        $bansFile = Join-Path $projectPath '.vibe-loop\bans.json'
        $raw = if ([IO.File]::Exists($bansFile)) { (FileText $bansFile) | ConvertFrom-Json } else { [pscustomobject]@{bans=@()} }
        $raw.bans = @($raw.bans | Where-Object { $_ }) + $entry
        WriteText $bansFile ($raw | ConvertTo-Json -Depth 6)
        RecordLearnedItem ([ordered]@{id=$id;type='ban';state=$(if ($entry.state -eq 'on') { 'adopted' } else { 'proposed' });matchedBefore=$b.matchedBefore;pattern=$b.pattern;text="Ban: $($entry.message)";proof=$entry.proof;finding='';caughtBy=$caughtBy})
    }
}
function ActiveBans {
    $list = @()
    $f = Join-Path $projectPath '.vibe-loop\bans.json'
    if ([IO.File]::Exists($f)) { $list += @(((FileText $f) | ConvertFrom-Json).bans | Where-Object { $_ -and $_.state -eq 'on' }) }
    $vibeHome = if ($env:VIBE_LOOP_HOME) { $env:VIBE_LOOP_HOME } else { Join-Path $HOME '.vibe-loop' }
    $g = Join-Path $vibeHome 'bans.json'
    if ([IO.File]::Exists($g)) { try { $list += @(((FileText $g) | ConvertFrom-Json).bans | Where-Object { $_ -and $_.state -eq 'on' }) } catch { } }
    return $list
}
function RunOneCheck($check,[string]$root=$projectPath) {
    $name = [string]$check.exe; $argv = @($check.args)
    if ($name -eq 'npm' -and $IsWin) {
        $shim = (Get-Command npm.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $name = 'node.exe'; $argv = @((Join-Path (Split-Path $shim) 'node_modules\npm\bin\npm-cli.js')) + $argv
    }
    $exe = (Get-Command $name -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $minutes = [double]((SessionCfg).minutesPerCall); if ($minutes -le 0) { $minutes = 15 }
    return (RunProcess $exe $argv '' ([int]($minutes * 60)) $root)
}
# Learned test (NodeDone -Test): fails on a copy of the project with the node's files as they were when the finding
# was raised, passes in the project. The live project is never touched by the proof.
function ProveTest($v,$n,[string]$testRel) {
    $cfg = SessionCfg
    $rel = RelPath $testRel 'Test'
    if (!@($cfg.testPaths | Where-Object { Under $rel (RelPath $_ 'testPaths') }).Count) { throw "The test $rel is not inside checks.json testPaths." }
    if (![IO.File]::Exists((Join-Path $projectPath ($rel -replace '/',[IO.Path]::DirectorySeparatorChar)))) { throw "The test $rel does not exist." }
    if ([IO.File]::Exists((Join-Path (BaselineDir) ($rel -replace '/',[IO.Path]::DirectorySeparatorChar)))) { throw "The test $rel existed before this run; name a test you added for the finding." }
    $prefix = @(Get-ChildItem -LiteralPath (Join-Path $dir "prefix-r$($v.revision)") -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$($n.spec.id)-*" } | Sort-Object LastWriteTimeUtc | Select-Object -Last 1)
    $items = @(LearnedItems); $id = NextId $items 'T'
    $finding = LessonText "$(@($n.reviews | Where-Object { $_.state -in 'revise','held' } | Select-Object -Last 1).findings | Select-Object -First 1)" ''
    if (!$prefix.Count) { RecordLearnedItem ([ordered]@{id=$id;type='test';state='note-only';path=$rel;text="No finding was raised for $($n.spec.id) in this run, so $rel stays an ordinary test.";proof=$null;finding='';caughtBy="$($n.spec.id)-review"}); return "Test $rel kept as an ordinary test (no finding to prove it against)." }
    $copy = Join-Path ([IO.Path]::GetTempPath()) ('vibe-proof-' + [guid]::NewGuid().ToString('N'))
    try {
        if ($IsWin) { & robocopy.exe $projectPath $copy /E /XD .git node_modules .vibe-loop /NFL /NDL /NJH /NJS /NP | Out-Null }
        else { & rsync -a --exclude .git --exclude node_modules --exclude .vibe-loop "$projectPath/" $copy | Out-Null; if ($LASTEXITCODE -ne 0) { throw "Could not copy the project for the test proof (rsync exited $LASTEXITCODE)." } }
        if (Test-Path -LiteralPath (Join-Path $projectPath 'node_modules')) { [void](New-Item -ItemType $(if ($IsWin) { 'Junction' } else { 'SymbolicLink' }) -Path (Join-Path $copy 'node_modules') -Value (Join-Path $projectPath 'node_modules')) }
        $snap = $prefix[0].FullName
        $relList = (FileText (Join-Path $snap '.paths.json')) | ConvertFrom-Json
        $rels = @($relList | ForEach-Object { $_ })
        foreach ($kv in (FilesUnder $copy $rels).GetEnumerator()) { if ($kv.Key -ne $rel) { [IO.File]::Delete($kv.Value) } }
        foreach ($kv in (FilesUnder $snap $rels).GetEnumerator()) { if ($kv.Key -ne $rel) { $to = Join-Path $copy ($kv.Key -replace '/',[IO.Path]::DirectorySeparatorChar); [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)); [IO.File]::Copy($kv.Value,$to,$true) } }
        $with = @(foreach ($c in @(BoundChecks)) { $r = RunOneCheck $c $copy; if ($r.exit -ne 0) { $c.id } })
        [IO.File]::Delete((Join-Path $copy ($rel -replace '/',[IO.Path]::DirectorySeparatorChar)))
        $without = @(foreach ($c in @(BoundChecks)) { $r = RunOneCheck $c $copy; if ($r.exit -ne 0) { $c.id } })
        $before = @($with | Where-Object { $_ -notin $without })
        $after = @(foreach ($c in @(BoundChecks)) { $r = RunOneCheck $c $projectPath; if ($r.exit -ne 0) { $c.id } })
    } finally {
        # Unlink the node_modules junction first, so the recursive delete can never reach the project's own folder.
        $junction = Join-Path $copy 'node_modules'
        if ((Test-Path -LiteralPath $junction) -and ((Get-Item -LiteralPath $junction -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { if ($IsWin) { [IO.Directory]::Delete($junction) } else { [IO.File]::Delete($junction) } }
        if (Test-Path -LiteralPath $junction) { throw "Could not unlink $junction; remove $copy by hand." }
        Remove-Item -LiteralPath $copy -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($before.Count -and !$after.Count) {
        RecordLearnedItem ([ordered]@{id=$id;type='test';state='adopted';path=$rel;checks=@($before);text="Test $rel, run by check $($before -join ', '), enforces: $(if ($finding) { $finding } else { 'the reviewed fix' })";proof=[ordered]@{before="check $($before -join ', ') failed on the code before the fix with this test";after='all confirmed checks pass with the fix'};finding=$finding;caughtBy="$($n.spec.id)-review"})
        return "Learned test $id adopted: $rel fails before the fix and passes after it."
    }
    RecordLearnedItem ([ordered]@{id=$id;type='test';state='note-only';path=$rel;text="The test $rel did not fail on the code before the fix (or a check fails now), so it stays an ordinary test.";proof=$null;finding=$finding;caughtBy="$($n.spec.id)-review"})
    return "Test $rel did not prove itself (failed before: $(if ($before.Count) { $before -join ', ' } else { 'none' }); failing now: $(if ($after.Count) { $after -join ', ' } else { 'none' })); kept as an ordinary test."
}

# The run's graph cut down to the given nodes (their after lists keep only each other), saved in the project.
function SaveFixGraph($v,[string[]]$ids) {
    $g = $v.graph
    $id = ($g.id.Substring(0,[Math]::Min($g.id.Length,36)).TrimEnd('-')) + '-fix'
    $label = "$($g.label) (fix)"; if ($label.Length -gt 60) { $label = $label.Substring(0,60).TrimEnd() }
    $nodes = @(foreach ($n in @($g.nodes | Where-Object { $_.id -in $ids })) { [ordered]@{id=$n.id;kind=$n.kind;label=$n.label;job=$n.job;paths=@($n.paths);helpers=[int]$n.helpers;review=[bool]$n.review;risk="$($n.risk)";after=@($n.after | Where-Object { $_ -in $ids });worktree=[bool]$n.worktree} })
    $save = [ordered]@{id=$id;label=$label;source='project';reason="Fix revision for the findings left at the round limit: $($ids -join ', ').";defaultId="$($g.defaultId)";nodes=$nodes;reviewer=$(if ($g.reviewer) { [ordered]@{job=$g.reviewer.job;helpers=[int]$g.reviewer.helpers} } else { $false })}
    $null = NormalizeGraph ($save | ConvertTo-Json -Depth 6 | ConvertFrom-Json) (SessionCfg) 'small' 'project'
    WriteText (Join-Path (GraphFolder) "$id.json") (JsonOut $save)
    return $id
}
# --- Findings go back to the node that owns the path (contract section 4) ----------------------------------------
# -SameRound (backlog 3): late findings join the round already under way instead of starting the next one.
function RouteFindings($v,[string[]]$findings,[string]$gate,$passed,[switch]$SameRound) {
    $r = $v.round
    $cfg = SessionCfg
    foreach ($f in @($findings | Select-Object -First 3)) { AddGapRow "missed before $gate" $f $passed $gate }
    $work = @(WorkNodes $v)
    $byNode = [ordered]@{}
    foreach ($f in $findings) {
        $owner = $null
        # "[node:<id>]" names the owner directly (the kit's own findings, such as files changed after the checks).
        if ($f -match '^\[node:([a-z0-9-]+)\]' -and $v.nodes.Contains($Matches[1])) { $owner = $v.nodes[$Matches[1]] }
        if (!$owner) { foreach ($m in [regex]::Matches($f,'([\w.\-]+(?:[\\/][\w.\-]+)+|[\w\-]+\.\w{1,6})(?::\d+)?')) {
            $p = ($m.Groups[1].Value -replace '\\','/') -replace '^(\./)+',''
            $owner = $work | Where-Object { $n = $_; @($n.spec.paths | Where-Object { Under $p $_ }).Count } | Select-Object -First 1
            # Backlog 8: a bare file name or a path cut short (as check output prints them) belongs to the node holding that file.
            if (!$owner) { $owner = $work | Where-Object { @((FilesUnder $projectPath @($_.spec.paths)).Keys | Where-Object { $_ -eq $p -or $_.EndsWith("/$p",[StringComparison]::OrdinalIgnoreCase) }).Count } | Select-Object -First 1 }
            if ($owner) { break }
        } }
        if (!$owner) { $owner = @($work)[0] }
        if (!$byNode.Contains($owner.spec.id)) { $byNode[$owner.spec.id] = @() }
        $byNode[$owner.spec.id] += $f
    }
    $k1 = Round1Pass
    $unfinished = !$k1 -and $gate -ne 'final-review' -and $r -ge 1 + (RepairLimit)
    if (!$SameRound -and ($unfinished -or ($k1 -and (LoopRound $r) -ge [int]$cfg.maxRounds) -or (!$k1 -and $r -ge [int]$cfg.maxRounds -and $gate -eq 'final-review'))) {
        $why = if ($unfinished) { "Round 1 is not finished: the $gate still found problems after $($r - 1) repair pass(es), so the product is not yet built to plan. Missing or failing: $(@($findings | Select-Object -First 5) -join ' | ')" } else { "The $gate found problems in round $(LoopRound $r), and the project's limit is $($cfg.maxRounds) round(s)." }
        $end = [ordered]@{kind='end';status='STOP';run='session';round=$r;text=$why;round1Unfinished=[bool]$unfinished;utc=(NowUtc)}
        if ($unfinished) { $null = RoundSummary $v $r @($findings | ForEach-Object { [ordered]@{gain='high';text=$_;blocking=$true} }) @() @() "no: $(@($findings).Count) failure(s) from the $gate" }
        # Backlog 7 (note G-006): findings for one or two agents of a larger graph become a fix revision on a smaller
        # saved graph with only those agents, under the same node ids, so the same sessions take the fix.
        $fixGraph = ''
        if ($byNode.Count -le 2 -and $byNode.Count -lt $work.Count) { try { $fixGraph = SaveFixGraph $v @($byNode.Keys) } catch { Log2 'failed' "The fix graph could not be saved: $($_.Exception.Message)" } }
        if ($fixGraph) {
            $end.fixGraph = $fixGraph
            $end.fixNodes = @($byNode.Keys)
            $end.fixFindings = Join-Path (RevFolder) "findings\fix-revision-r$r.md"
            WriteText $end.fixFindings ((@("# Findings left at the round limit (round $r, $gate)", '') + @($findings | ForEach-Object { "- $_" })) -join "`r`n")
            $why += " The next step is a fix revision for $(@($byNode.Keys) -join ' and ') on graph $($end.fixGraph)."
            $end.text = $why
        }
        Emit $end
        Log2 'failed' $why
        $perf = WriteMeasurement $v 'STOP'
        VibeNotify $kit $dir "stopped/$($v.revision)" 'Vibe Loop: stopped' $why
        return "STOP. $why$(if ($perf) { "`n$perf" })"
    }
    if (!$SameRound) { $v.round = $r + 1 }
    $batch = @()
    foreach ($id in $byNode.Keys) {
        $n = $v.nodes[$id]
        $items = @($byNode[$id] | ForEach-Object { "- $_" })
        if ($SameRound -and $n.state -eq 'fixing' -and !$n.sent -and $n.file -and [IO.File]::Exists($n.file)) {
            # Not sent yet: the late findings join the file the agent is about to get.
            $file = $n.file
            [IO.File]::AppendAllText($file,"`r`n`r`nAdded later by the $($gate):`r`n$($items -join "`r`n")`r`n",$utf8)
        } else {
            $file = Join-Path (RevFolder) "findings\$id-r$($v.round)$(if ($SameRound) { '-late' }).md"
            WriteText $file ((@("# Findings for $($n.spec.label), round $($v.round)", '', "Found by: $gate$(if ($SameRound) { ', added after this round started' } else { " in round $r" }).", '') + $items + @('', 'Fix each one you confirm in your own paths, then run NodeDone again (Review first if your brief has a Review line).')) -join "`r`n")
        }
        CopySnapshot @($n.spec.paths) (Join-Path $dir "prefix-r$($v.revision)\$id-r$($v.round)-gate")
        $batch += [ordered]@{kind='node';node=$n.spec.id;nodeKind=$n.spec.kind;label=$n.spec.label;state='fixing';session=$n.session;hostId=$n.hostId;round=$v.round;text="$gate found $(@($byNode[$id]).Count) problem(s); sent back.";utc=(NowUtc);sent=$false;file=$file;findings=@($byNode[$id])}
    }
    Emit @($batch)
    if (!$SameRound -and $gate -ne 'final-review') { $null = RoundSummary $v $r @($findings | ForEach-Object { [ordered]@{gain='high';text=$_;blocking=$true} }) @() @() $(if (!$k1) { "no: the $gate failed" } else { '' }) }
    if ($SameRound) { Log2 'failed' "Late $gate finding(s) in round ${r}: $(@($findings).Count) sent to $(@($byNode.Keys) -join ', ')."; return "Late finding(s): $(@($findings).Count) sent to $(@($byNode.Keys) -join ', ') in round $r." }
    Log2 'failed' "$gate failed in round ${r}: $(@($findings).Count) finding(s) sent back to $(@($byNode.Keys) -join ', ')."
    return "FAIL. $(@($findings).Count) finding(s) sent back to $(@($byNode.Keys) -join ', ') for round $($v.round)."
}

# Backlog 20: where each agent's time went since Approve: waiting for its go, in its Codex reviews, and working.
function TimeBreakdown($v) {
    $since = @(SinceApproval); $start = ParseUtc $approved.utc; $now = [DateTime]::UtcNow
    $out = [ordered]@{}
    foreach ($n in $v.nodes.Values) {
        $id = $n.spec.id
        $mine = @($since | Where-Object { $_.node -eq $id })
        $go = @($mine | Where-Object { $_.kind -eq 'node' -and $_.go } | Select-Object -First 1)
        $goUtc = if ($go.Count) { ParseUtc $go[0].utc } else { $now }
        $done = @($mine | Where-Object { $_.kind -eq 'node' -and $_.state -eq 'done' } | Select-Object -Last 1)
        $endUtc = if ($done.Count -and $n.state -eq 'done') { ParseUtc $done[0].utc } else { $now }
        $review = 0.0; $open = $null
        foreach ($e in @($mine | Where-Object { $_.kind -eq 'review' })) { if ($e.state -eq 'running') { $open = ParseUtc $e.utc } elseif ($open) { $review += ((ParseUtc $e.utc) - $open).TotalMinutes; $open = $null } }
        $out[$id] = [ordered]@{working=[Math]::Round([Math]::Max(0,($endUtc - $goUtc).TotalMinutes - $review),1);review=[Math]::Round($review,1);waiting=[Math]::Round([Math]::Max(0,($goUtc - $start).TotalMinutes),1)}
    }
    return $out
}
# Backlog 20: a warning (logged once) when the run has passed the proposal's time budget.
# Backlog 21: also when half of it is used. Each is logged once.
function BudgetMinutes { $p = ApprovedProposal; if ($p.budget) { [double]$p.budget.minutes } else { [double]"$($p.minutesBudget)" } }
function BudgetWarning {
    $budget = BudgetMinutes
    if ($budget -le 0) { return '' }
    $since = ParseUtc $approved.utc; if ($since -eq [DateTime]::MinValue) { return '' }
    $elapsed = ([DateTime]::UtcNow - $since).TotalMinutes
    if ($elapsed -lt $budget / 2) { return '' }
    $text = if ($elapsed -ge $budget) { "The run has passed its time budget of $budget minute(s): $([Math]::Round($elapsed,1)) minutes since approval. Tell the owner where the time went (-Action Audit lists it) and carry on unless they stop it." } else { "Half of the time budget is used: $([Math]::Round($elapsed,1)) of $budget minute(s) since approval. Keep to the smallest change that meets the criteria." }
    $key = if ($elapsed -ge $budget) { 'passed its time budget' } else { 'Half of the time budget' }
    if (!@(SinceApproval | Where-Object { $_.kind -eq 'log' -and "$($_.text)" -match $key }).Count) { Log2 'held' $text }
    return $text
}
# Lean loop (D7): token use read from Claude Code transcripts. Each assistant message carries message.usage; a message
# is written once per content block, so it is counted once by its id. Only lines at or after $since count.
function TranscriptTokens([string]$file,[DateTime]$since=[DateTime]::MinValue) {
    if (!$file -or ![IO.File]::Exists($file)) { return $null }
    $t = [ordered]@{input=0;cacheWrite=0;cacheRead=0;output=0}; $seen = @{}
    $reader = New-Object IO.StreamReader((New-Object IO.FileStream($file,'Open','Read','ReadWrite')),$utf8)
    try { while ($null -ne ($line = $reader.ReadLine())) {
        if ($line -notmatch '"usage":\{') { continue }
        $id = if ($line -match '"id":"(msg_[^"]+)"') { $Matches[1] } else { '' }
        if ($id -and $seen[$id]) { continue }
        # With a start time, a line without a timestamp cannot be placed after it, so it is not counted.
        if ($since -ne [DateTime]::MinValue -and ($line -notmatch '"timestamp":"([^"]+)"' -or (ParseUtc $Matches[1]) -lt $since)) { continue }
        if ($id) { $seen[$id] = $true }
        foreach ($k in @{input='input_tokens';cacheWrite='cache_creation_input_tokens';cacheRead='cache_read_input_tokens';output='output_tokens'}.GetEnumerator()) { if ($line -match "`"$($k.Value)`":(\d+)") { $t[$k.Key] += [long]$Matches[1] } }
    } } finally { $reader.Dispose() }
    return $t
}
# The numbers a run is judged by (L5): elapsed and agent minutes, sessions, review calls, rounds and tokens.
function RunNumbers($v) {
    $start = ParseUtc $approved.utc
    $times = TimeBreakdown $v
    $agentMinutes = [Math]::Round([double](@($times.Values | ForEach-Object { $_.working + $_.review }) + 0 | Measure-Object -Sum).Sum,1)
    $tokens = [ordered]@{input=0;cacheWrite=0;cacheRead=0;output=0}; $read = 0
    $files = @(foreach ($n in $v.nodes.Values) { if ($n.session) { @{file=$(if ($n.transcript) { $n.transcript } else { FindTranscript $n.claudeId });since=[DateTime]::MinValue} } }) + @(@{file=(FindTranscript "$($approved.orchestratorSessionId)");since=$start})
    foreach ($f in $files) { $t = TranscriptTokens $f.file $f.since; if ($t) { $read++; foreach ($k in @($tokens.Keys)) { $tokens[$k] += $t[$k] } } }
    [ordered]@{
        elapsedMinutes=$(if ($start -eq [DateTime]::MinValue) { 0 } else { [Math]::Round(([DateTime]::UtcNow - $start).TotalMinutes,1) })
        agentMinutes=$agentMinutes
        sessions=1 + @($v.nodes.Values | Where-Object { $_.session }).Count
        reviewCalls=@(SinceApproval | Where-Object { ($_.kind -eq 'review' -or ($_.kind -eq 'gate' -and $_.gate -eq 'final-review')) -and $_.state -notin 'running','unavailable' }).Count
        rounds=(LoopRound $v.round)
        passes=$v.round
        round1Done=[bool](Round1Pass)
        firstPassMisses=$(if (Round1Pass) { (Round1Pass) - 1 } else { $v.round })
        tokens=$tokens
        tokenTranscripts=$read
        minutes=$times
    }
}
function NumbersText($m) { "$($m.elapsedMinutes) min elapsed, $($m.agentMinutes) agent min, $($m.sessions) session(s), $(if ($null -ne $m.reviewCalls) { $m.reviewCalls } else { $m.calls }) review call(s), $($m.rounds) round(s)$(if ($m.tokens -and [long]$m.tokens.output -gt 0) { ", tokens: $([long]$m.tokens.input + [long]$m.tokens.cacheWrite) in, $($m.tokens.cacheRead) cache read, $($m.tokens.output) out" } else { ', tokens not read' })" }
function WriteMeasurement($v,[string]$outcome) {
    # Review fix 7: a failure while counting never loses the run record (and so its trial input): zeroed numbers and the error are recorded instead.
    $numbersError = ''
    try { $m = RunNumbers $v } catch {
        $numbersError = "$($_.Exception.Message)"
        $m = [ordered]@{elapsedMinutes=0;agentMinutes=0;sessions=0;reviewCalls=0;rounds=$v.round;passes=$v.round;round1Done=$false;firstPassMisses=0;tokens=[ordered]@{input=0;cacheWrite=0;cacheRead=0;output=0};tokenTranscripts=0;minutes=[ordered]@{}}
        try { $m.elapsedMinutes = [Math]::Round(([DateTime]::UtcNow - (ParseUtc $approved.utc)).TotalMinutes,1) } catch { }
    }
    try {
        $helpers = @(foreach ($n in $v.nodes.Values) { [ordered]@{lead=$n.spec.id;approved=[int]$n.spec.helpers;asked=[int]$n.spec.helpers;ran=@($n.helpers | Where-Object { $_.state -eq 'finished' }).Count} })
        $fix = [ordered]@{}; foreach ($n in (WorkNodes $v)) { $fix[$n.spec.id] = [Math]::Max(0,@($n.reviews | Where-Object { $_.state -eq 'pass' -or $_.state -eq 'revise' -or $_.state -eq 'held' }).Count - 1) }
        $caught = [ordered]@{}; foreach ($e in @(SinceApproval | Where-Object { $_.kind -eq 'gap' })) { $caught[$e.caughtBy] = 1 + [int]$caught[$e.caughtBy] }
        $null = AddMeasurement $projectPath ([ordered]@{kind='run';numbersError=$numbersError;at=(NowUtc);session=$Session;revision=$v.revision;runId=$Session;graph=$v.graph.id;size=$v.team.size;teamReason=$v.team.teamReason;teamSource=$v.team.source;helpers=$helpers;fixRounds=$fix;caught=$caught;rounds=$m.rounds;passes=$m.passes;round1Done=$m.round1Done;firstPassMisses=$m.firstPassMisses;calls=$m.reviewCalls;reviewCalls=$m.reviewCalls;sessions=$m.sessions;agentMinutes=$m.agentMinutes;tokens=$m.tokens;tokenTranscripts=$m.tokenTranscripts;promptChars=0;tokensIn=([long]$m.tokens.input + [long]$m.tokens.cacheWrite + [long]$m.tokens.cacheRead);tokensOut=[long]$m.tokens.output;codexTokens=0;outcome=$outcome;run='session';minutes=$m.minutes;elapsedMinutes=$m.elapsedMinutes;budgetMinutes=(BudgetMinutes);lessons=@(@($v.proposal.lessonsUsed) | Where-Object { $_ } | ForEach-Object { $_.id })})
    } catch { return }
    # D8 (b, d, e): the performance record, trial results and any retirement candidate, with no model call.
    try { NodeText (Join-Path $kit 'lessons.cjs') @('settle',$projectPath,$Session,"$($v.revision)") } catch { "Performance record not written: $($_.Exception.Message)" }
}

# --- Approve (session mode) ---------------------------------------------------------------------------------------
# Lean loop (D5): roles/lead.md for every agent, plus roles/custom.md for a kind with no fixed role. The background
# role files (builder.md, tester.md, ...) belong to codex/run.ps1 and stay out of session briefs.
function RoleText([string]$kind) {
    $roles = Join-Path $kit 'roles'
    $files = @((Join-Path $roles 'lead.md')) + @(if ($kind -notin 'builder','tester','investigator','specialist','reviewer') { Join-Path $roles 'custom.md' })
    (@($files | Where-Object { [IO.File]::Exists($_) } | ForEach-Object { [IO.File]::ReadAllText($_,$utf8).Trim() })) -join "`r`n`r`n"
}
function WriteBriefs($v) {
    $prop = $v.proposal
    foreach ($n in $v.nodes.Values) {
        $s = $n.spec
        $isReviewer = $s.id -eq 'reviewer'
        $others = @(foreach ($o in (WorkNodes $v)) { if ($o.spec.id -ne $s.id) { "$($o.spec.id) ($(if (@($o.spec.paths).Count) { @($o.spec.paths) -join ', ' } else { 'report only' }))" } })
        $followers = @(WorkNodes $v | Where-Object { @($_.spec.after) -contains $s.id }).Count
        # D8 (a): the lessons and notes the plan chose for this agent's kind; Propose capped them at 1,500 characters.
        $lessons = @(foreach ($l in @($prop.lessonsUsed)) { if ($l -and (!@($l.kinds).Count -or @($l.kinds) -contains $s.kind)) { "- $($l.id): $($l.text)" } })
        $cmds = @((KitLine 'Register' "-Node $($s.id) -Name $(Q (SessionName $v $s))"))
        if ($isReviewer) { $cmds += (KitLine 'ReviewerVerdict' "-Verdict pass -TextFile '<verdict file>'"); $cmds += (KitLine 'ReviewerVerdict' "-Verdict fail -TextFile '<verdict file>'") }
        else {
            if ($s.review) { $cmds += (KitLine 'Review' "-Node $($s.id)") }
            $cmds += (KitLine 'NodeDone' "-Node $($s.id) -Text '<one-line summary>'")
            if ($followers) { $cmds += (KitLine 'Ready' "-Node $($s.id) -Text '<what is final>'") }
            $cmds += (KitLine 'Working' "-Node $($s.id) -Minutes 20 -Text '<what is running>'")
        }
        $cmds += (KitLine 'Log' "-Kind blocker -Text '<why>'")
        $lines = @(
            "# $($s.label)", '',
            "Vibe Loop agent. Node $($s.id), graph $($v.graph.id), revision $($v.revision).",
            $(if ($isReviewer -or @($s.after).Count) { "Register now, then wait for the kit's go message ($(if ($isReviewer) { 'after the checks pass' } else { "when $(@($s.after) -join ', ') is done" }))." } else { 'Register, then start.' }), '',
            '## Job', '', $s.job, '', "Owner's request: $($prop.task)", '', 'Criteria:', $prop.text, '',
            $(if ($prop.ownerFix) { "This revision fixes what the owner sent back: $($prop.ownerFix.feedback)`n" } else { '' }),
            $(if ($prop.intentFix) { "This revision fixes a gap against the request: $($prop.intentFix.gap)`n" } else { '' }),
            $(if ($prop.skills) { "Skills the plan chose: $(SkillsText $prop.skills).`n" } else { '' }),
            '## Paths', '',
            $(if ($isReviewer) { 'You edit no project files; you judge the whole change.' } elseif (@($s.paths).Count) { "You own: $(@($s.paths) -join ', '). Edit nothing else." } else { 'You own no project files; your report is your output.' }),
            $(if ($others.Count) { "Other agents: $($others -join '; ')." } else { '' }),
            $(if ($s.worktree) { "You work in your own git worktree. Run kit commands from it. Commit your own paths on your branch (git add $(@($s.paths) -join ' '); git commit -m '<what>') before NodeDone$(if ($s.review) { ' and Review' }); the kit merges them into $projectPath. Never push or commit in the project folder. On a merge conflict, settle the named files in your worktree, commit, and run the command again." } else { '' }),
            $(if (@($s.after).Count) { "Read first: $(@($s.after | ForEach-Object { ReportFile $_ }) -join ', ')" } else { '' }),
            "Report: $(ReportFile $s.id). A few lines: what changed, how you checked it, what is not done.", '',
            '## How you work', '', (RoleText $s.kind), '',
            $(if ($lessons.Count) { "## Lessons from earlier runs`n`n$($lessons -join "`n")`n" } else { '' }),
            $(if ($isReviewer) { "Verdict file: one 'FINDING: <path>:<line> - criterion <n>: <problem>' per problem, and for a pass at least one 'EVIDENCE: <command> exit 0' line.`n" } else { '' }),
            $(if ($s.review) { "Your part is marked risky ($($s.risk)): run Review before NodeDone, fix what you confirm, and Review once more at most.`n" } else { '' }),
            '## Commands (run exactly as written)', '', '```powershell') + $cmds + @('```')
        WriteText (Brief $s.id) (($lines | Where-Object { $null -ne $_ }) -join "`r`n")
    }
}
function SessionApprove {
    $prop = ApprovedProposal
    if ($prop.graphFile) {
        $file = Join-Path (GraphFolder) "$($prop.graph).json"
        if (![IO.File]::Exists($file) -or (Get-FileHash -LiteralPath $file).Hash -ne $prop.graphHash) { throw 'Graph changed. Propose again.' }
    }
    # The baseline every review diffs against.
    CopySnapshot @(@(AllPaths (View).graph) + @((SessionCfg).testPaths | ForEach-Object { RelPath $_ 'testPaths' }) | Sort-Object -Unique) (BaselineDir)
    WriteText (Join-Path $dir "checks-r$([int]$approved.revision).json") (ConvertTo-Json -InputObject @((SessionCfg).checks) -Depth 6)
    $v = View
    WriteBriefs $v
    foreach ($n in $v.nodes.Values) { if ($n.spec.id -ne 'reviewer') { NodeEvent $v $n 'waiting' 'Not opened yet.' } }
    if ($prop.ownerFix) { FileOwnerFix $prop.ownerFix }
    if ($prop.intentFix) { AddGapRow 'missed the request' $prop.intentFix.gap @($prop.intentFix.passed) 'orchestrator' }
}
function FileOwnerFix($fix) {
    $lesson = "$($fix.lesson)"
    $memory = Join-Path $projectPath '.vibe-loop\lessons.md'
    if ($lesson -cmatch '^Global: (.+)$') {
        try { $id = NodeText (Join-Path $kit 'notes.cjs') @('propose','--text',$Matches[1],'--applies','Owner review','--evidence',"Owner review $([DateTime]::UtcNow.ToString('yyyy-MM-dd'))",'--project',$projectPath); Emit ([ordered]@{kind='note';scope='global';id=$id.Trim();state='proposed';source='owner';needsOwner=$true;text=$Matches[1];utc=(NowUtc)}) } catch { }
    } elseif ([IO.File]::Exists($memory)) {
        $body = [IO.File]::ReadAllText($memory)
        $high = (@([regex]::Matches($body,'(?m)^\|\s*L-(\d+)') | ForEach-Object { [int]$_.Groups[1].Value }) + 0 | Measure-Object -Maximum).Maximum
        $id = 'L-{0:D3}' -f ($high + 1)
        $obs = LessonText $lesson 'The owner found a defect that every gate passed.'
        [IO.File]::AppendAllText($memory,"$(if ($body -and $body -notmatch '[\r\n]\z') { "`r`n" })| $id | proposed | Owner review | $obs | Owner sent back a passing revision (session $Session). | The owner changes it |`r`n",$utf8)
        Emit ([ordered]@{kind='note';scope='project';id=$id;state='proposed';source='owner';needsOwner=$true;text=$obs;utc=(NowUtc)})
    }
    if ($fix.check) {
        $cfgFile = Join-Path $projectPath '.vibe-loop\checks.json'
        $cfg = (FileText $cfgFile) | ConvertFrom-Json
        if (!@($cfg.proposedChecks | Where-Object { $_ -and $_.id -ceq $fix.check.id }).Count) {
            $cfg.proposedChecks = @($cfg.proposedChecks | Where-Object { $_ }) + ([ordered]@{id=$fix.check.id;exe=$fix.check.exe;args=@($fix.check.args);expect='exit 0'})
            WriteText $cfgFile ($cfg | ConvertTo-Json -Depth 6)
        }
        Emit ([ordered]@{kind='proposed-check';id=$fix.check.id;state='proposed';text="Proposed after an owner review: $(LessonText $fix.category 'a miss every gate passed')";utc=(NowUtc)})
    }
    AddGapRow $fix.category $fix.feedback @($fix.passed) 'owner'
}

# --- Next (D5) --------------------------------------------------------------------------------------------------------
function TranscriptTime($n) { if ($n.transcript -and [IO.File]::Exists($n.transcript)) { [IO.File]::GetLastWriteTimeUtc($n.transcript) } else { [DateTime]::MinValue } }
function StallAction($v,$n,$cfg) {
    $limit = StallSeconds $cfg
    $last = @($n.lastUtc,(TranscriptTime $n) | Where-Object { $_ } | Sort-Object | Select-Object -Last 1)[0]
    if (!$last) { $last = ParseUtc $approved.utc }
    $running = @($n.reviews | Select-Object -Last 1 | Where-Object { $_.state -eq 'running' -and $_.pid -and (Get-Process -Id ([int]$_.pid) -ErrorAction SilentlyContinue) })
    if ($running.Count) { $limit = [Math]::Max($limit,60 * ([double]$cfg.minutesPerCall + 2)) }
    # An agent that reported a long job of its own (Working -Minutes N) is quiet by plan until then.
    if ($n.busyUntil -gt $last) { $limit = [Math]::Max($limit,($n.busyUntil - $last).TotalSeconds + 60) }
    $quiet = ([DateTime]::UtcNow - $last).TotalSeconds
    $stalls = @($n.stalls | Where-Object { (ParseUtc $_.utc) -gt $last })
    $who = if ($n.session) { $n.session } else { "the $($n.spec.label) session" }
    $base = [ordered]@{node=$n.spec.id;label=$n.spec.label;session=$n.session;hostId=$n.hostId}
    if (@($stalls | Where-Object { [int]$_.attempt -ge 2 }).Count) { $base.do = 'report-stall'; $base.say = "$who is still quiet after a nudge. Tell the owner; the kit has logged it."; return $base }
    if ($stalls.Count -and ([DateTime]::UtcNow - (ParseUtc $stalls[-1].utc)).TotalSeconds -gt $limit) {
        $text = "$who stayed quiet after a nudge, for $([int]($quiet / 60)) minutes."
        Emit ([ordered]@{kind='stalled';role=$n.spec.id;node=$n.spec.id;attempt=2;text=$text;utc=(NowUtc)})
        NodeEvent $v $n 'stalled' $text
        Log2 'blocker' $text
        if (!$NoEmit) { VibeNotify $kit $dir "stalled/$($v.revision)/$($n.spec.id)" 'Vibe Loop: an agent went quiet' $text }
        $base.do = 'report-stall'; $base.say = "$text Tell the owner. You may open a new session for this node; it can register because the old one stalled."; return $base
    }
    if (!$stalls.Count -and $quiet -gt $limit) {
        $text = "$who has been quiet for $([int]($quiet / 60)) minutes."
        Emit ([ordered]@{kind='stalled';role=$n.spec.id;node=$n.spec.id;attempt=1;text=$text;utc=(NowUtc)})
        Log2 'tried' "$text Nudged once."
        $base.do = 'nudge'; $base.say = "$text Send it the nudge."
        $base.prompt = if ($n.session) { "Vibe Loop: the kit has had no news from you for $([int]($quiet / 60)) minutes. Carry on with your brief ($(Brief $n.spec.id)); if you are blocked, record it with -Action Log -Kind blocker and say why." } else { "The session for $($n.spec.label) has not registered. Check that it started, or open it again with the same brief." }
        return $base
    }
    $base.do = 'wait'; $base.say = "Waiting for $who."; $base.checkAfterSeconds = [int][Math]::Max(30,[Math]::Min(300,$limit - $quiet)); return $base
}
# Every session is opened in the first batch, on the owner's own turn: the desktop app may refuse start_session on a
# later turn started by a timer or a message. A node that must wait is briefed and told to wait for the kit's go.
function OpenOrSend($v,$n,[bool]$go) {
    $a = [ordered]@{node=$n.spec.id;label=$n.spec.label;brief=(Brief $n.spec.id)}
    $state = if ($go) { 'opening' } else { 'waiting' }
    $text = if ($go) { 'The orchestrator was told to open this session.' } else { 'Opened early; it waits for the go message.' }
    if (!$n.session) {
        NodeEvent $v $n $state $text @{sent=$true;briefed=$true;go=$go}
        $a.do = 'open'; $a.name = SessionName $v $n.spec; $a.model = 'opus'; $a.worktree = [bool]$n.spec.worktree
        $a.prompt = "Read $(Brief $n.spec.id) and do what it says."
        $a.say = "Open a new session for $($n.spec.label) on Opus $(if ($a.worktree) { 'in its own worktree of the project (use_worktree: true)' } else { 'in the project folder (not a worktree)' }) named '$($a.name)', with the prompt given."
    } else {
        NodeEvent $v $n $state "Revision $($v.revision): sent its new brief." @{sent=$true;briefed=$true;go=$go}
        $a.do = 'send'; $a.session = $n.session; $a.hostId = $n.hostId
        $a.prompt = "Vibe Loop revision $($v.revision) needs you again. Read $(Brief $n.spec.id) and do what it says."
        $a.say = "Send the prompt to the existing session '$($n.session)'."
    }
    $a.go = $go
    return $a
}
function GoAction($v,$n,[string]$prompt) {
    NodeEvent $v $n 'working' 'The kit sent the go message.' @{sent=$true;go=$true}
    return [ordered]@{do='send';node=$n.spec.id;label=$n.spec.label;session=$n.session;hostId=$n.hostId;go=$true;prompt=$prompt;say="Send the go message to the existing session '$($n.session)'."}
}
function NextActions {
    $cfg = SessionCfg
    $v = View
    $r = $v.round
    $acts = @()
    $work = @(WorkNodes $v)
    $rv = $v.nodes['reviewer']
    foreach ($g in 'checks','reviewer','final-review') {
        if ($v.gates["$g/$r"] -eq 'fail' -and !$v.end -and !$NoEmit) {
            $earlier = @{checks=@();reviewer=@('checks');'final-review'=@('checks','reviewer')}[$g]
            $passedBy = @(@($work | Where-Object { $_.spec.review } | ForEach-Object { "$($_.spec.id)-review" }) + @($earlier))
            $said = RouteFindings $v @($v.gateFindings["$g/$r"] | Where-Object { $_ }) $g $passedBy
            return [ordered]@{session=$Session;revision=$v.revision;round=$v.round;state='running';actions=@([ordered]@{do='wait';say="Recovered a $g failure that was never sent back: $said Run Next again.";checkAfterSeconds=1})}
        }
    }
    # First batch: every node and the reviewer that has not been briefed in this revision.
    foreach ($n in @($work) + @($rv | Where-Object { $_ })) {
        if ($n.briefed) { continue }
        $ready = $n.spec.id -ne 'reviewer' -and !@($n.spec.after).Count
        $acts += OpenOrSend $v $n $ready
    }
    if ($acts.Count) { return [ordered]@{session=$Session;revision=$v.revision;round=$r;state='running';actions=@($acts)} }
    foreach ($n in $work) {
        if ($n.state -eq 'done') { continue }
        $ready = !@($n.spec.after | Where-Object { $v.nodes[$_].state -ne 'done' -and !$v.nodes[$_].ready }).Count
        if (!$ready) { if (!$n.session) { $acts += StallAction $v $n $cfg }; continue }
        if (!$n.go) {
            if (!$n.session) { $acts += StallAction $v $n $cfg }
            else { $acts += GoAction $v $n "Vibe Loop: go. The work you follow is done or ready; read the reports your brief names, then do your job ($(Brief $n.spec.id))." }
        } elseif ($n.state -eq 'fixing' -and !$n.sent) {
            NodeEvent $v $n 'fixing' 'Findings sent to this session.' @{sent=$true;file=$n.file}
            $acts += [ordered]@{do='send';node=$n.spec.id;label=$n.spec.label;session=$n.session;hostId=$n.hostId;file=$n.file;prompt="Vibe Loop round ${r}: findings for you are in $($n.file). Fix them in your paths, then run NodeDone again (your brief: $(Brief $n.spec.id)).";say="Send the findings to the existing session '$($n.session)'."}
        } else { $acts += StallAction $v $n $cfg }
    }
    if (!@($work | Where-Object { $_.state -ne 'done' }).Count) {
        if (!$v.gates["checks/$r"] -or $v.gates["checks/$r"] -eq 'running') {
            $acts += if ($v.gates["checks/$r"] -eq 'running') { [ordered]@{do='wait';say='The checks are running.';checkAfterSeconds=30} } else { [ordered]@{do='checks';say='Every agent is done. Run the checks.';command=(KitLine 'Checks' '')} }
        } elseif ($v.gates["checks/$r"] -eq 'blocked') {
            $acts += [ordered]@{do='report-stall';say="The checks could not run: $(@($v.gateFindings["checks/$r"]) -join '; '). Tell the owner; after the tool is installed, run the checks again.";command=(KitLine 'Checks' '')}
        } elseif ($rv -and $v.gates["checks/$r"] -eq 'pass' -and !$v.gates["reviewer/$r"]) {
            if (!$rv.session -or $rv.state -eq 'stalled' -or ($rv.go -and $rv.goRound -eq $r)) { $acts += StallAction $v $rv $cfg }
            else { $acts += GoAction $v $rv "Vibe Loop round ${r}: go. The checks passed. Review the whole change and record your verdict (your brief: $(Brief 'reviewer'))." }
        } elseif ($(if ($rv) { $v.gates["reviewer/$r"] } else { $v.gates["checks/$r"] }) -eq 'pass') {
            if ($v.gates["final-review/$r"] -eq 'running') { $acts += [ordered]@{do='wait';say='The final Codex review is running.';checkAfterSeconds=60} }
            else { $acts += [ordered]@{do='final-review';say="$(if ($rv) { 'The reviewer passed it.' } else { 'The checks passed (this small plan has no reviewer session).' }) Run the final Codex review.";command=(KitLine 'FinalReview' '')} }
        }
    } elseif ($rv -and !$rv.session) { $acts += StallAction $v $rv $cfg }
    return [ordered]@{session=$Session;revision=$v.revision;round=$r;state='running';actions=@($acts)}
}
