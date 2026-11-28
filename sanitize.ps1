# Shared text screening for run.ps1 (lessons) and loop.ps1 (owner feedback, owner lessons, proposed checks).
# Rules match notes.cjs: no secrets, credentials, email addresses, links, drive or relative paths, control characters.
$VibeControl = '[\x00-\x1f\x7f\p{Cf}\p{Zl}\p{Zp}]'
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
function AddLogLine([string]$folder,[string]$kind,[string]$text) {
    if ($kind -cnotin $VibeLogKinds) { throw "Log kind must be one of: $($VibeLogKinds -join ', ')." }
    $clean = LessonText $text '' 300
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
