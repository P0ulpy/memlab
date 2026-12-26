param([switch] $SmokeTest)
$ErrorActionPreference = 'Stop'
$exe = Join-Path $PSScriptRoot 'bin/memlab.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Run jaic build.jai first.' }
if ($SmokeTest) { & $exe --gui-test }
else { & $exe --gui }
exit $LASTEXITCODE
