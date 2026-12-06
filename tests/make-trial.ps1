[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
for ($ancestor = $root; $ancestor; $ancestor = [IO.Path]::GetDirectoryName($ancestor)) {
    $item = Get-Item -LiteralPath $ancestor -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and [IO.Path]::GetDirectoryName($ancestor) -ne '/') { throw "Refusing linked path $ancestor" }
}
if ([IO.Directory]::Exists($root) -and [IO.Directory]::GetFileSystemEntries($root).Length) {
    throw "Choose an empty trial folder: $root"
}
[void][IO.Directory]::CreateDirectory("$root/src")
[void][IO.Directory]::CreateDirectory("$root/test")
[IO.File]::WriteAllText("$root/package.json",'{"private":true,"scripts":{"test":"node --test"}}')
[IO.File]::WriteAllText("$root/src/cart.js",@"
function total(items) {
  if (!items || !items.length) return NaN;
  return items.reduce((sum, item) => sum + item.price * item.qty, 0);
}
module.exports = { total };
"@)
[IO.File]::WriteAllText("$root/test/cart.test.js",@"
const test = require('node:test');
const assert = require('node:assert/strict');
const { total } = require('../src/cart');

test('sums the prices and quantities of two items', () => {
  assert.equal(total([{ price: 4, qty: 3 }, { price: 2, qty: 5 }]), 22);
});
"@)
[IO.File]::WriteAllText("$root/TASK.txt",'Fix total() so an empty or missing cart returns 0, and add applyDiscount(total, code) in src/cart.js: SAVE10 takes 10 percent off, FREESHIP leaves the total unchanged, any other code throws an Error.')
& "$PSScriptRoot/../bootstrap.ps1" -Project $root
$configPath = "$root/.vibe-loop/checks.json"
$config = [IO.File]::ReadAllText($configPath) | ConvertFrom-Json
$config.sourcePaths = @('src')
$config.testPaths = @('test')
$config.checks = @(@{id='suite';exe='node';args=@('--test');expect='exit 0'})
$config.maxRounds = 3
$config.minutesPerCall = 10
$config.minutesTotal = 40
[IO.File]::WriteAllText($configPath,($config | ConvertTo-Json -Depth 5))
