$ErrorActionPreference = 'Stop'
$isWin = [Environment]::OSVersion.Platform -eq 'Win32NT'
$shell = (Get-Process -Id $PID).Path
function Assert($ok,$why) { if (!$ok) { throw $why } }
function Snapshot($dir) {
    @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        $_.FullName + '=' + (Get-FileHash -LiteralPath $_.FullName).Hash
    }) -join '|'
}
function Install($dir,$expectedError,$options=@()) {
    $ErrorActionPreference = 'Continue'
    $output = & $shell -NoProfile -ExecutionPolicy Bypass -File "$kit/bootstrap.ps1" -Project $dir @options 2>&1 | Out-String
    $ErrorActionPreference = 'Stop'
    if ($expectedError) {
        Assert (($LASTEXITCODE -ne 0) -and ($output -match $expectedError)) "Expected $expectedError for $dir. $output"
    } else { Assert ($LASTEXITCODE -eq 0) "Install failed. $output" }
}
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$trial = Join-Path $temp ("vibe-kit-test-" + [guid]::NewGuid())
$kit = Join-Path $trial 'kit'
try {
    $source = Split-Path $PSScriptRoot
    [void][IO.Directory]::CreateDirectory("$kit/claude/headers")
    [void][IO.Directory]::CreateDirectory("$kit/claude/workflows")
    foreach ($name in 'roles','templates','bootstrap.ps1') { Copy-Item -LiteralPath "$source/$name" -Destination $kit -Recurse }
    Copy-Item "$source/claude/headers/*.yml" "$kit/claude/headers"
    $fresh = "$trial/empty"
    [void][IO.Directory]::CreateDirectory($fresh)
    Install $fresh 'Missing kit file'
    Assert (!(Snapshot $fresh)) 'Missing workflow caused partial install'
    [IO.File]::WriteAllText("$kit/claude/workflows/vibe-loop.js","export const meta = {`n}`n")
    Install $fresh
    foreach ($name in 'AGENTS.md','CLAUDE.md','.vibe-loop/checks.json','.vibe-loop/lessons.md','.claude/workflows/vibe-loop.js') {
        Assert ([IO.File]::Exists("$fresh/$name")) "Missing $name"
    }
    foreach ($role in 'planner','builder','tester','reviewer','investigator','specialist') {
        $agent = [IO.File]::ReadAllText("$fresh/.claude/agents/vibe-$role.md")
        Assert ($agent -cmatch "(?ms)\A---\r?\n(?:(?!^---\r?$).)*^name: vibe-$role\r?$.*?^---\r?\n<!-- vibe-loop:managed v2 sha256=[A-Za-z0-9+/=]{44} -->" -and $agent.Contains([IO.File]::ReadAllText("$kit/roles/$role.md"))) "Incomplete agent $role"
    }
    $dir = "$trial/folder with spaces"
    [void][IO.Directory]::CreateDirectory("$dir/.vibe-loop")
    $encodings = @{'CLAUDE.md'=[Text.Encoding]::Unicode;'AGENTS.md'=(New-Object Text.UTF8Encoding($false))}
    $before = "owner " + [char]0xe9 + [Environment]::NewLine
    $after = [char]10 + "owner footer"
    foreach ($name in $encodings.Keys) {
        $enc = $encodings[$name]
        $oldBlock = "<!-- vibe-loop:start v1 -->" + [char]10 + 'old' + [char]10 + '<!-- vibe-loop:end -->'
        [IO.File]::WriteAllText("$dir/$name",$before+$oldBlock+$after,$enc)
    }
    foreach ($name in 'checks.json','lessons.md') { [IO.File]::WriteAllText("$dir/.vibe-loop/$name",'owner data') }
    Install $dir
    foreach ($name in $encodings.Keys) {
        $enc = $encodings[$name]
        $expectedBlock = ([IO.File]::ReadAllText("$kit/templates/instruction-block.md").TrimEnd().Replace('{{KIT}}', $kit.Replace('\','/')) -replace '\r?\n',[Environment]::NewLine)
        $expected = [byte[]]($enc.GetPreamble()+$enc.GetBytes($before+$expectedBlock+$after))
        Assert ([Convert]::ToBase64String($expected) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes("$dir/$name"))) "Changed owner bytes in $name"
    }
    foreach ($name in 'checks.json','lessons.md') { Assert ([IO.File]::ReadAllText("$dir/.vibe-loop/$name") -ceq 'owner data') "Overwrote $name" }
    $snap = Snapshot $dir
    Install $dir
    Assert ((Snapshot $dir) -ceq $snap) 'Second install changed bytes'
    $conflict = "$trial/conflict"
    [void][IO.Directory]::CreateDirectory("$conflict/.claude/agents")
    [IO.File]::WriteAllText("$conflict/.claude/agents/vibe-reviewer.md",'owner agent')
    $snap = Snapshot $conflict
    Install $conflict 'Conflict'
    Assert ((Snapshot $conflict) -ceq $snap) 'Conflict caused partial write'
    $agentPath = "$fresh/.claude/agents/vibe-builder.md"
    $workflowPath = "$fresh/.claude/workflows/vibe-loop.js"
    # A kit update replaces unedited managed copies and refuses to touch edited ones.
    [IO.File]::AppendAllText("$kit/roles/builder.md","`nKit update.`n")
    [IO.File]::AppendAllText("$kit/claude/workflows/vibe-loop.js","// kit update`n")
    Install $fresh
    Assert ([IO.File]::ReadAllText($agentPath).Contains('Kit update.') -and [IO.File]::ReadAllText($workflowPath).Contains('// kit update')) 'Kit update did not reach unedited copies'
    foreach ($path in $agentPath,$workflowPath) { [IO.File]::AppendAllText($path,"`nowner edit`n") }
    [IO.File]::AppendAllText("$kit/roles/builder.md","`nSecond kit update.`n")
    $snap = Snapshot $fresh
    Install $fresh 'Conflict'
    Assert ((Snapshot $fresh) -ceq $snap) 'Kit update overwrote an owner edit'
    # Older markers carry no hash: an edited copy under the v1 marker is a conflict, not an overwrite.
    $text = [regex]::Replace([IO.File]::ReadAllText($agentPath),'managed v2 sha256=\S+ -->','managed v1 -->')
    [IO.File]::WriteAllText($agentPath,$text)
    Install $fresh 'Conflict'
    Assert ([IO.File]::ReadAllText($agentPath).Contains('owner edit')) 'v1 upgrade overwrote an owner edit'
    # An owner line that looks like a marker is still an edit.
    $marked = "$trial/marked"
    [void][IO.Directory]::CreateDirectory($marked)
    Install $marked
    $markedWorkflow = "$marked/.claude/workflows/vibe-loop.js"
    [IO.File]::AppendAllText($markedWorkflow,"// vibe-loop:managed v2 local maintenance comment`n")
    [IO.File]::AppendAllText("$kit/claude/workflows/vibe-loop.js","// another kit update`n")
    $snap = Snapshot $marked
    Install $marked 'Conflict'
    Assert ((Snapshot $marked) -ceq $snap) 'A marker-like owner line hid an edit'
    $none = "$trial/none"
    [void][IO.Directory]::CreateDirectory("$none/src")
    [void][IO.Directory]::CreateDirectory("$none/test")
    [IO.File]::WriteAllText("$none/package.json",'{"scripts":{"test":"node --test"}}')
    Install $none $null @('-AgentsScope','none')
    Assert (!(Test-Path "$none/.claude")) 'none installed Claude files'
    $cfg = Get-Content "$none/.vibe-loop/checks.json" -Raw | ConvertFrom-Json
    Assert ($cfg.proposedChecks[0].id -eq 'test' -and $cfg.proposedChecks[0].exe -eq 'npm' -and ($cfg.proposedChecks[0].args -join ' ') -eq 'run test') 'Missing proposed npm check'
    Assert ($cfg.proposedSourcePaths -contains 'src' -and $cfg.proposedTestPaths -contains 'test') 'Missing path proposals'
    [IO.File]::WriteAllText("$none/CLAUDE.md",'<!-- vibe-loop:start v1 -->')
    $snap = Snapshot $none
    Install $none 'Conflict: malformed'
    Assert ((Snapshot $none) -ceq $snap) 'Malformed block caused partial edit'
    $junction = "$trial/junction"
    New-Item -ItemType $(if ($isWin) { 'Junction' } else { 'SymbolicLink' }) -Path $junction -Target $fresh | Out-Null
    try { Install $junction 'Refusing reparse point' } finally { if ($isWin) { [IO.Directory]::Delete($junction) } else { [IO.File]::Delete($junction) } }
    # install.ps1 writes both host skills with this kit's own path and no placeholder left.
    [void][IO.Directory]::CreateDirectory("$kit/commands/vibe-loop")
    Copy-Item "$source/commands/vibe-loop/SKILL.md" "$kit/commands/vibe-loop/SKILL.md"
    Copy-Item "$source/install.ps1" "$kit/install.ps1"
    $userHome = "$trial/user home"
    & $shell -NoProfile -ExecutionPolicy Bypass -File "$kit/install.ps1" -UserHome $userHome -Shortcut | Out-Null
    foreach ($h in '.claude','.agents') {
        $text = [IO.File]::ReadAllText("$userHome/$h/skills/vibe-loop/SKILL.md")
        Assert (!$text.Contains('{{KIT}}') -and $text.Contains($kit.Replace('\','/') + '/notes.cjs')) "Skill for $h does not name this kit"
    }
    if ($isWin) { Assert (Test-Path "$userHome/Desktop/Vibe Loop demo.lnk") 'Demo shortcut not made' }
    else { Assert ([IO.File]::ReadAllText("$userHome/.claude/skills/vibe-loop/SKILL.md").Contains('pwsh -NoProfile -File') -and ![IO.File]::ReadAllText("$userHome/.claude/skills/vibe-loop/SKILL.md").Contains('-Display <choice>')) 'The Mac skill does not run the kit with pwsh and display none' }
    Assert (!@(Get-ChildItem -LiteralPath $trial -Recurse -Force | Where-Object { $_.Name.Contains('\') }).Count) 'A file or folder name holds a backslash'
    Assert (![IO.File]::ReadAllText("$fresh/CLAUDE.md").Contains('{{KIT}}')) 'Instruction block kept its placeholder'
    Assert ([IO.File]::ReadAllText("$fresh/CLAUDE.md").Contains('<!-- vibe-loop:start v2 -->') -and [IO.File]::ReadAllText("$fresh/AGENTS.md").Contains('This codebase is yours.')) 'Instruction block v2 with the ownership line missing'
    Install $HOME 'Refusing drive root or home' @('-ValidateOnly')
    Install ([IO.Path]::GetPathRoot($HOME)) 'Refusing drive root or home' @('-ValidateOnly')
} finally {
    if (([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($trial))).TrimEnd('\','/') -ne $temp.TrimEnd('\','/')) { throw 'Invalid cleanup path' }
    Remove-Item -LiteralPath $trial -Recurse -Force
}
Write-Output 'PASS: all bootstrap tests passed.'
