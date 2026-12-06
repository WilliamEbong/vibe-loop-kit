[CmdletBinding()]
param([Parameter(Mandatory)][string]$Project,
      [ValidateSet('project','user','none')][string]$AgentsScope='project',[switch]$ValidateOnly)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
$pending = [ordered]@{}

function Assert-PlainPath($path) {
    while ($path) {
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        # A link directly under / belongs to the system (macOS /var and /tmp), not to the owner.
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and [IO.Path]::GetDirectoryName($path) -ne '/') {
            throw "Refusing reparse point: $path"
        }
        $path = [IO.Path]::GetDirectoryName($path)
    }
}
function KitText($name) {
    $path = Join-Path $PSScriptRoot $name
    if (![IO.File]::Exists($path)) { throw "Missing kit file: $path. Complete the kit before installing." }
    [IO.File]::ReadAllText($path)
}
function Sha($text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [Convert]::ToBase64String($sha.ComputeHash($utf8.GetBytes($text))) } finally { $sha.Dispose() }
}
# Hash of a managed file without its marker line, ignoring line-ending style.
function BodyHash($text) {
    # Remove only the first marker line, so an extra marker-like line added by the owner still counts as an edit.
    $marker = [regex]'(?m)^(?:<!-- |// )vibe-loop:managed v\d[^\r\n]*\r?\n'
    Sha ($marker.Replace($text.TrimStart([char]0xFEFF),'',1).Replace("`r`n","`n"))
}
function PlanFile($path, [byte[]]$bytes, $mode) {
    Assert-PlainPath $path
    $parent = [IO.Path]::GetDirectoryName($path)
    while ($parent -and ![IO.Directory]::Exists($parent)) {
        if ([IO.File]::Exists($parent)) { throw "Conflict: expected a folder at $parent" }
        $parent = [IO.Path]::GetDirectoryName($parent)
    }
    if ([IO.Directory]::Exists($path)) { throw "Conflict: expected a file at $path" }
    if ([IO.File]::Exists($path)) {
        if ($mode -eq 'keep') { Write-Host "Keeping project file: $path"; return }
        $old = [IO.File]::ReadAllBytes($path)
        if ([Convert]::ToBase64String($old) -ceq [Convert]::ToBase64String($bytes)) { return }
        $managedUpgrade = $false
        if ($mode -in 'agent','workflow') {
            # A managed copy records the hash of what setup wrote. Replace it only while that hash still matches,
            # so kit updates reach unedited copies and owner edits are kept.
            $text = $utf8.GetString($old)
            $marker = [regex]::Match($text,'(?m)^(?:<!-- |// )vibe-loop:managed v2 sha256=([A-Za-z0-9+/=]{44})(?: -->)?\r?$')
            if ($marker.Success) { $managedUpgrade = $marker.Groups[1].Value -ceq (BodyHash $text) }
            else {
                # Unedited files shipped by earlier releases, which had no hash in the marker.
                $previous = @{
                    'vibe-loop.js' = 'mtWLCH5va3UK2fboomlwNXRxV75W1BCdJozfHYZOohA=','7vPsbVjNBIl9MPSUBSwTLpHv5V7Z6F68Al4x0FYfA74='
                    'vibe-planner.md' = 'j9wQB41c6ZRoe7k6jB3XJSA0LGBXYgFZiCCQKiwIoE4=','fdOoPji1Sz8DWy3MxTuoIvlc7Yd25UFlpKXOROBYu+8='
                    'vibe-reviewer.md' = 'JMVX3jWr4YB5KXvvUuVYQMNGUzhsrwgdCo2N7hnYj3w=','4ro8OCdFjUIsMf7Ag91dVOJpWrcGQThDgfmwhV2Hmxg='
                    'vibe-builder.md' = 'uQe95Yvo8TJwUQNG1yHVh62Z5bYvMbHLhtLBxpL4ugw='
                    'vibe-tester.md' = '1WEZEeVz7MQRSIBlBvjliMxGRafrSbIfMFqszoXCISs='
                    'vibe-investigator.md' = '+pX0/IeItdhuiN2Y3RzIAUKmEN6Yxj4pDwZ2kpEN3RU='
                    'vibe-specialist.md' = '1tt8YYYjLzEeM4PR1Fp0dMJyEuJ/nPOWvF7vdX9YqFM='
                }
                $managedUpgrade = $previous[[IO.Path]::GetFileName($path)] -ccontains (Sha $text.TrimStart([char]0xFEFF).Replace("`r`n","`n"))
            }
        }
        if (!$managedUpgrade -and $mode -ne 'block') { throw "Conflict: $path differs. Review the existing file before installing." }
    }
    $pending[$path] = $bytes
}
function Instructions($path, $block) {
    Assert-PlainPath $path
    if (![IO.File]::Exists($path)) { PlanFile $path ($utf8.GetBytes($block+"`n")) block; return }
    $old = [IO.File]::ReadAllBytes($path)
    $reader = New-Object IO.StreamReader($path,(New-Object Text.UTF8Encoding($false,$true)),$true)
    try {
        try { $body = $reader.ReadToEnd(); $enc = $reader.CurrentEncoding }
        catch [Text.DecoderFallbackException] { $enc = [Text.Encoding]::Default; $body = $enc.GetString($old) }
    } finally { $reader.Dispose() }
    $prefix = $enc.GetPreamble()
    $original = [byte[]]($prefix + $enc.GetBytes($body))
    if ([Convert]::ToBase64String($original) -cne [Convert]::ToBase64String($old)) {
        throw "Conflict: cannot preserve encoding of $path"
    }
    $nl = [regex]::Match($body,"\r\n|\n|\r").Value
    if (!$nl) { $nl = [Environment]::NewLine }
    $block = $block -replace '\r?\n',$nl
    $pattern = '(?s)(?<![^\r\n])<!-- vibe-loop:start v\d+ -->(?:\r\n|\r|\n).*?(?<![^\r\n])<!-- vibe-loop:end -->(?=[\r\n]|$)'
    $match = [regex]::Match($body,$pattern)
    if ($body.Contains('<!-- vibe-loop:')) {
        if (!$match.Success -or [regex]::Matches($body,'<!-- vibe-loop:').Count -ne 2) {
            throw "Conflict: malformed vibe-loop block in $path"
        }
        $body = $body.Remove($match.Index,$match.Length).Insert($match.Index,$block)
    } else {
        if ($body -and !$body.EndsWith($nl)) { $body += $nl }
        $body += $block + $nl
    }
    PlanFile $path ([byte[]]($prefix + $enc.GetBytes($body))) block
}

$root = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Project))
if ($root.TrimEnd('\') -in @([IO.Path]::GetPathRoot($root).TrimEnd('\'),$HOME.TrimEnd('\'))) {
    throw "Refusing drive root or home folder: $root"
}
Assert-PlainPath $root
if (![IO.Directory]::Exists($root)) { throw "Choose an existing project folder: $root" }
if ($ValidateOnly) { return }
$claudeBase = Join-Path $root '.claude'
if ($AgentsScope -eq 'user') { $claudeBase = Join-Path $HOME '.claude' }
foreach ($role in 'planner','builder','tester','reviewer','investigator','specialist') {
    $header = KitText "claude/headers/$role.yml"
    $body = KitText "roles/$role.md"
    if ($AgentsScope -ne 'none') {
        $hash = BodyHash ($header.TrimEnd() + "`n" + $body)
        PlanFile (Join-Path $claudeBase "agents/vibe-$role.md") ($utf8.GetBytes($header.TrimEnd() + "`n<!-- vibe-loop:managed v2 sha256=$hash -->`n" + $body)) agent
    }
}
$workflow = KitText 'claude/workflows/vibe-loop.js'
$workflowHash = BodyHash $workflow
$workflow = [regex]::Replace($workflow,'\A(export const meta[^\r\n]*\r?\n)',('$1' + "// vibe-loop:managed v2 sha256=$workflowHash`n"))
if ($AgentsScope -ne 'none') { PlanFile (Join-Path $claudeBase 'workflows/vibe-loop.js') ($utf8.GetBytes($workflow)) workflow }
# The block names this kit's own folder, wherever it was cloned.
$block = (KitText 'templates/instruction-block.md').TrimEnd().Replace('{{KIT}}', $PSScriptRoot.Replace('\','/'))
foreach ($name in 'AGENTS.md','CLAUDE.md') { Instructions (Join-Path $root $name) $block }
PlanFile (Join-Path $root '.vibe-loop/lessons.md') ($utf8.GetBytes((KitText 'templates/lessons.md'))) keep
$config = (KitText 'templates/checks.json') | ConvertFrom-Json
$config.proposedSourcePaths = @('src','lib','app' | Where-Object { [IO.Directory]::Exists((Join-Path $root $_)) })
$config.proposedTestPaths = @('test','tests','__tests__' | Where-Object { [IO.Directory]::Exists((Join-Path $root $_)) })
$manifest = Join-Path $root 'package.json'
if ([IO.File]::Exists($manifest)) {
    Assert-PlainPath $manifest
    $pkg = [IO.File]::ReadAllText($manifest) | ConvertFrom-Json
    foreach ($name in 'test','lint','typecheck','build') {
        if ($pkg.scripts.$name) { $config.proposedChecks += @{id=$name;exe='npm';args=@('run',$name);expect='exit 0'} }
    }
}
if ([IO.File]::Exists((Join-Path $root 'pyproject.toml'))) {
    $config.proposedChecks += @{id='suite';exe='python';args=@('-m','pytest');expect='exit 0'}
}
PlanFile (Join-Path $root '.vibe-loop/checks.json') ($utf8.GetBytes(($config | ConvertTo-Json -Depth 5))) keep
foreach ($path in $pending.Keys) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllBytes($path,$pending[$path])
}
Write-Host "Setup complete. Files changed: $($pending.Count)"
