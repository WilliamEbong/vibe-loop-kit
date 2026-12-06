# Shared text screening for run.ps1 (lessons) and loop.ps1 (owner feedback, owner lessons, proposed checks).
# Rules match notes.cjs: no secrets, credentials, email addresses, links, drive or relative paths, control characters.
# Windows or not: macOS runs the kit under PowerShell 7, and Windows PowerShell 5.1 has no $IsWindows.
$IsWin = [Environment]::OSVersion.Platform -eq 'Win32NT'
function Exe([string]$name) { if ($IsWin) { "$name.exe" } else { $name } }
# PowerShell 7's ConvertFrom-Json turns ISO time strings into DateTime; give them back as ISO text.
function UtcText($v) { if ($v -is [DateTime]) { $v.ToUniversalTime().ToString('o') } else { "$v" } }
$VibeControl = '[\x00-\x1f\x7f-\x9f\p{Cf}\p{Zl}\p{Zp}]'
$VibeCredential = @(
    'password|secret|token|api[-_ ]?key|\bkey\s*[:=]|private[-_ ]?key|\bpass(?:wd)?\s*[:=]'
    'sk-|gh[pousr]_|github_pat_|AKIA|ASIA|xox[baprs]-|AIza|Bearer\s'
    '\b(?:Bearer|Basic)\s+[A-Za-z0-9+/=._-]{8,}|\bAuthorization\s*:'
    '[a-f0-9]{24,}|[A-Za-z0-9_+/-]{32,}={0,2}'
    '(?:server|data source|user id|uid|pwd|accountkey)\s*='
) -join '|'
$VibeLink = '[^\s@]+@[^\s@]+|://|\bwww\.[\w-]'
$VibePath = '[a-z]:[\\/]|(?:^|[^\w.-])\\|\\\\|(?:^|[^a-z0-9._-])/|[\w.-]+[\\/][\w.-]+'
$VibeSecret = "$VibeCredential|$VibeLink|$VibePath"

# One plain line of at most $max characters, or $fallback when anything sensitive appears.
# Screen before truncation so a credential near the end rejects the whole line.
function LessonText([string]$text,[string]$fallback,[int]$max=200) {
    if (!$text.Trim() -or $text -match "$VibeControl|$VibeSecret") { return $fallback }
    $text = ($text -replace '[|\x60]',' ' -replace '\s+',' ').Trim()
    if (!$text) { return $fallback }
    $length = [Math]::Min($max,$text.Length)
    if ([char]::IsHighSurrogate($text[$length-1])) { $length-- }
    return $text.Substring(0,$length).TrimEnd()
}

# The owner's own words, kept as written except that each sensitive word becomes [removed]. A word that
# introduces a value (password=, Bearer, token:, Authorization:) takes the next word with it.
function HideSensitive([string]$text,[int]$max=2000) {
    $words = @(($text -replace $VibeControl,' ') -split '\s+' | Where-Object { $_ })
    $out = New-Object Collections.Generic.List[string]
    for ($i = 0; $i -lt $words.Count; $i++) {
        $word = $words[$i]
        if ($word -match $VibeSecret -or $word -match '[\\/]' -or $word -match '(?i)^(?:bearer|basic|authorization:?)$') {
            if ($out.Count -eq 0 -or $out[$out.Count-1] -ne '[removed]') { $out.Add('[removed]') }
            if ($word -match '(?i)^(?:bearer|basic|authorization:?|password\W*|passwd\W*|pass\W*|token\W*|secret\W*|key\W*|pwd\W*|.*[:=])$') {
                $i++
                # "password = value" and "Authorization: Basic value" hide the value after the separator too.
                while ($i -lt $words.Count -and $words[$i] -match '^(?:[:=]+|(?i:bearer|basic))$') { $i++ }
            }
            # A quoted path with spaces ("C:\My Docs\notes.txt") is hidden up to its closing quote.
            if ($word -match '^["'']' -and $word.TrimEnd('.,;:!?)') -notmatch '.["'']$') {
                $quote = [string]$word[0]
                while ($i + 1 -lt $words.Count) { $i++; if ($words[$i].TrimEnd('.,;:!?)').EndsWith($quote)) { break } }
            }
        } else { $out.Add($word) }
    }
    $text = ($out -join ' ').Trim()
    if ($text.Length -gt $max) { $text = $text.Substring(0,$max).TrimEnd() }
    return $text
}

# A proposed check command may name paths, but never credentials or links.
function SafeCommandText([string]$text) { return !($text -match "$VibeControl|$VibeCredential|$VibeLink|(?i)--?(?:user|username|password|pass|token|auth|key)\b|\b[\w.-]+:[^\s\\/:]{2,}@|\b[A-Za-z][\w.-]*:[^\s\\/:]{3,}(?:\s|$)") }

# Contract A14: one line in .vibe-loop/sessions/<session>/log.md, rotating to log-1.md at 400 lines.
# Returns the cleaned text, or $null when the text is empty or unsafe.
$VibeLogKinds = 'plan','decision','done','failed','tried','blocker','held','resume'
# D11: log text may name files, paths and links; it is still refused when it holds a credential. Long-run secret
# patterns are matched per path segment, so a long path is not mistaken for a key; $known strings (the project path,
# the session id) are not screened. Returns one line of at most 2000 characters, or '' when refused.
# ponytail: a base64 secret split by slashes into short segments passes the per-segment screen; the word and prefix
# patterns (password=, sk-, ghp_, Bearer ...) still catch the usual forms.
function LogText([string]$text,[string[]]$known=@()) {
    $text = ($text -replace $VibeControl,' ' -replace '\s+',' ').Trim()
    if (!$text) { return '' }
    $screen = $text
    foreach ($k in $known) { if ($k) { $screen = $screen.Replace($k,' ') } }
    # Word, prefix and header patterns on the whole text (they can span spaces); the long-run key patterns per segment.
    $words = @($VibeCredential -split '\|' | Where-Object { $_ -notin '[a-f0-9]{24,}','[A-Za-z0-9_+/-]{32,}={0,2}' }) -join '|'
    if ($screen -match "$words|://[^\s/@:]+:[^\s/@]+@") { return '' }
    foreach ($part in ($screen -split '[\s\\/]+')) { if ($part -match '[a-f0-9]{24,}|[A-Za-z0-9_+-]{32,}={0,2}') { return '' } }
    if ($text.Length -gt 2000) { $text = $text.Substring(0,2000).TrimEnd() }
    return $text
}
function AddLogLine([string]$folder,[string]$kind,[string]$text,[string[]]$known=@()) {
    if ($kind -cnotin $VibeLogKinds) { throw "Log kind must be one of: $($VibeLogKinds -join ', ')." }
    $clean = LogText $text (@($known) + @($folder))
    if (!$clean) { return $null }
    [void][IO.Directory]::CreateDirectory($folder)
    $log = Join-Path $folder 'log.md'
    if ([IO.File]::Exists($log) -and @([IO.File]::ReadAllLines($log)).Count -ge 400) {
        $old = Join-Path $folder 'log-1.md'
        if ([IO.File]::Exists($old)) { [IO.File]::Delete($old) }
        [IO.File]::Move($log,$old)
    }
    [IO.File]::AppendAllText($log,"- $([DateTime]::Now.ToString('yyyy-MM-dd HH:mm')) [$kind] $clean" + [Environment]::NewLine,(New-Object Text.UTF8Encoding($false)))
    return $clean
}

# Contract A23: one JSON line per run in .vibe-loop/measurements.jsonl, rotating to measurements-1.jsonl at 200 lines.
function AddMeasurement([string]$projectPath,$record) {
    $file = Join-Path $projectPath '.vibe-loop\measurements.jsonl'
    if ([IO.File]::Exists($file) -and @([IO.File]::ReadAllLines($file)).Count -ge 200) {
        $old = Join-Path $projectPath '.vibe-loop\measurements-1.jsonl'
        if ([IO.File]::Exists($old)) { [IO.File]::Delete($old) }
        [IO.File]::Move($file,$old)
    }
    $body = if ([IO.File]::Exists($file)) { [IO.File]::ReadAllText($file) } else { '' }
    $tmp = "$file.$([guid]::NewGuid().ToString('N')).tmp"
    [IO.File]::WriteAllText($tmp,$body + ($record | ConvertTo-Json -Compress -Depth 6) + [Environment]::NewLine,(New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($file)) { [IO.File]::Replace($tmp,$file,[NullString]::Value) } else { [IO.File]::Move($tmp,$file) }
}
# The latest runs of the same size and graph, one line each, newest first; a later send-back is shown on its run.
# Backlog 21: the newest measured run of the same graph id, else of the same size, that recorded its elapsed minutes.
function MeasurementRuns([string]$projectPath) {
    $lines = @()
    foreach ($name in 'measurements-1.jsonl','measurements.jsonl') { $file = Join-Path $projectPath ".vibe-loop\$name"; if ([IO.File]::Exists($file)) { $lines += @([IO.File]::ReadAllLines($file) | Where-Object { $_.Trim() }) } }
    @(foreach ($line in $lines) { try { $r = $line | ConvertFrom-Json; if ($r.kind -eq 'run') { $r } } catch { } })
}
function LastComparableRun([string]$projectPath,[string]$graph,[string]$size) {
    $runs = @(MeasurementRuns $projectPath | Where-Object { [double]"$($_.elapsedMinutes)" -gt 0 })
    $same = @($runs | Where-Object { $_.graph -eq $graph }); if (!$same.Count) { $same = @($runs | Where-Object { $_.size -eq $size }) }
    if ($same.Count) { $same[-1] } else { $null }
}
# The time budget fraction: the project's checks.json, else the user's settings.json in VIBE_LOOP_HOME, else 1 (no cut).
function BudgetFraction($cfg) {
    $f = $null
    if ($cfg -and $null -ne $cfg.budgetFraction) { $f = $cfg.budgetFraction }
    else {
        $vibeHome = if ($env:VIBE_LOOP_HOME) { $env:VIBE_LOOP_HOME } else { Join-Path $HOME '.vibe-loop' }
        $file = Join-Path $vibeHome 'settings.json'
        if ([IO.File]::Exists($file)) { try { $s = [IO.File]::ReadAllText($file) | ConvertFrom-Json; if ($null -ne $s.budgetFraction) { $f = $s.budgetFraction } } catch { } }
    }
    if ($null -eq $f) { return 1.0 }
    if (($f -isnot [int] -and $f -isnot [long] -and $f -isnot [double] -and $f -isnot [decimal]) -or $f -le 0 -or $f -gt 1) { throw 'budgetFraction must be a number above 0 and at most 1 (checks.json or settings.json in the global notes folder).' }
    return [double]$f
}
function MeasurementSummary([string]$projectPath,[string]$size,[string]$graph,[int]$max=10) {
    $lines = @()
    foreach ($name in 'measurements-1.jsonl','measurements.jsonl') {
        $file = Join-Path $projectPath ".vibe-loop\$name"
        if ([IO.File]::Exists($file)) { $lines += @([IO.File]::ReadAllLines($file) | Where-Object { $_.Trim() }) }
    }
    $backs = Join-Path $projectPath '.vibe-loop\sessions\sent-back.jsonl'
    if ([IO.File]::Exists($backs)) { $lines += @([IO.File]::ReadAllLines($backs) | Where-Object { $_.Trim() }) }
    $records = @(foreach ($line in $lines) { try { $line | ConvertFrom-Json } catch { } })
    $sent = @{}
    foreach ($r in @($records | Where-Object { $_.kind -eq 'sent-back' })) { $sent["$($r.session)/$($r.revision)"] = $true }
    $runs = @($records | Where-Object { $_.kind -eq 'run' -and (!$size -or $_.size -eq $size) -and (!$graph -or $_.graph -eq $graph) })
    [array]::Reverse($runs)
    $out = foreach ($r in @($runs | Select-Object -First $max)) { try {
        $helpers = (@($r.helpers) | ForEach-Object { "$($_.lead) ran $($_.ran) of $($_.approved)" }) -join ', '
        $caught = (@($r.caught.PSObject.Properties) | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ', '
        $fixes = (@($r.fixRounds.PSObject.Properties) | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ', '
        $time = (@($r.minutes.PSObject.Properties | Where-Object { $_ }) | ForEach-Object { "$($_.Name) $($_.Value.working) working, $($_.Value.review) in review, $($_.Value.waiting) waiting" }) -join ', '
        "$((UtcText $r.at).Substring(0,10)) $(if ($r.size) { $r.size } else { 'unsized' }) $($r.graph): $($r.outcome) in $($r.rounds) round(s), $($r.calls) calls" +
            $(if ($helpers) { "; helpers $helpers" } else { '' }) + $(if ($fixes) { "; fix rounds $fixes" } else { '' }) +
            $(if ($caught) { "; caught by $caught" } else { '' }) + $(if ($time) { "; time in minutes: $time" } else { '' }) +
            $(if ([double]"$($r.budgetMinutes)" -gt 0) { "; budget $($r.budgetMinutes) min, took $($r.elapsedMinutes) min, $(if ([double]$r.elapsedMinutes -gt [double]$r.budgetMinutes) { 'over' } else { 'within' })" } elseif ([double]"$($r.elapsedMinutes)" -gt 0) { "; took $($r.elapsedMinutes) min" } else { '' }) + $(if ($sent["$($r.session)/$($r.revision)"]) { '; sent back by the owner' } else { '' })
    } catch { } }
    $out = @($out | ForEach-Object { LessonText $_ '' 600 } | Where-Object { $_ })
    return @($out)
}

# Contract A20: one notification per state per revision, through the host-side notify.ps1 (absent means none).
function VibeNotify([string]$kitRoot,[string]$liveDir,[string]$key,[string]$title,[string]$text) {
    $script = Join-Path $kitRoot 'notify.ps1'
    if (!$liveDir -or ![IO.File]::Exists($script) -or $env:VIBE_LOOP_NOTIFY -eq 'off') { return }
    $sent = Join-Path $liveDir 'notified.txt'
    if ([IO.File]::Exists($sent) -and @([IO.File]::ReadAllLines($sent)) -contains $key) { return }
    [IO.File]::AppendAllText($sent,$key + [Environment]::NewLine)
    $line = LessonText (HideSensitive $text 200) '' 200
    if (!$line -or !(SafeCommandText $line)) { $line = 'Open the window for details.' }
    try { & $script -Title $title -Text $line | Out-Null } catch { }
}
