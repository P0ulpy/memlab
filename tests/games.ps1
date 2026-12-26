$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$games = @('orbit-salvage','alpine-slalom','foundry-siege','tide-survey','canopy-courier',
           'prism-lab','metro-switch','glider-ring-run','relay-defense','crater-rally')

function Start-GameProbe([string] $exe, [string] $arguments, [string] $standaloneDir = '') {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = Join-Path $root "bin/$exe.exe"
    $start.Arguments = $arguments
    $start.WorkingDirectory = $root
    if ($standaloneDir) {
        $start.FileName = Join-Path $standaloneDir "$exe.exe"
        $start.WorkingDirectory = $standaloneDir
    }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    [Diagnostics.Process]::Start($start)
}

function Expect-Line($process, [string] $pattern) {
    $read = $process.StandardOutput.ReadLineAsync()
    if (!$read.Wait(5000) -or $read.Result -notmatch $pattern) {
        $actual = if ($read.IsCompleted) { $read.Result } else { '(timeout)' }
        throw "Expected /$pattern/, got '$actual' from $($process.StartInfo.FileName)"
    }
    $read.Result
}

function Expect-Command($process, [string] $command, [string] $pattern) {
    $process.StandardInput.WriteLine($command)
    $process.StandardInput.Flush()
    $null = Expect-Line $process $pattern
}

function Close-GameProbe($process) {
    if (!$process) { return }
    try {
        if (!$process.HasExited) {
            $process.StandardInput.WriteLine('quit')
            $process.StandardInput.Close()
            if (!$process.WaitForExit(3000)) { $process.Kill(); $null = $process.WaitForExit(3000) }
        }
    } finally { $process.Dispose() }
}

& (Join-Path $root 'bin/memlab.exe') --gui-test
if ($LASTEXITCODE -ne 0) { throw 'Native GUI smoke test failed.' }

foreach ($game in $games) {
    & (Join-Path $root "games/bin/$game.exe") --render-test
    if ($LASTEXITCODE -ne 0) { throw "$game framebuffer test failed." }

    $publisher = $null
    $reader = $null
    $standalone = Join-Path $root ('bin/standalone-test-' + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $standalone
    $standaloneExe = Join-Path $standalone "$game.exe"
    try {
        Copy-Item -LiteralPath (Join-Path $root "games/bin/$game.exe") -Destination $standaloneExe
        $publisher = Start-GameProbe $game '--live-test' $standalone
        $session = Expect-Line $publisher '^Session: [A-F0-9]{32}$'
        & (Join-Path $root 'bin/memlab.exe') --gui-test ($session.Substring(9))
        if ($LASTEXITCODE -ne 0) { throw "$game could not be discovered by a separately started MemLab." }
        Expect-Command $publisher 'show' '^Score=0 Resource=79 Time=0$'
        $reader = Start-GameProbe 'memlab' $session.Substring(9)
        $null = Expect-Line $reader '^Attached to published region'
        Expect-Command $reader "open games/tables/$game.CT" '^Loaded 14 data watches; skipped 0 .*0 script'
        Expect-Command $reader 'set 12 77' '^Wrote 77'
        Expect-Command $reader 'set 13 9.5' '^Wrote 9\.5'
        Expect-Command $reader 'peek f32 region+8' '= 9\.5$'
        Expect-Command $reader 'set 9 1' '^Wrote'
        Expect-Command $reader 'set 10 1' '^Wrote'
        Expect-Command $reader 'set 6 12.5' '^Wrote 12\.5'
        Expect-Command $reader 'peek u8 region+12' '= 7$'
        Expect-Command $publisher 'tick' '^Score=0 Resource=77 Time=12\.5$'
        Expect-Command $publisher 'relocate' '^Score=0 Resource=77 Time=12\.5$'
        Expect-Command $reader 'get 12' '0x10000000 via 0x10000040'
        Expect-Command $reader 'set 12 2' '^Wrote 2'
        Expect-Command $reader 'set 5 10' '^Wrote 10'
        Expect-Command $reader 'set 10 0' '^Wrote'
        Expect-Command $reader 'peek u8 region+12' '= 5$'
        Expect-Command $publisher 'tick' '^Score=2 Resource=77 Time=12\.51'
        Write-Output "PASS $game table: typed edits, bitfield independence, pause/resume and both pointer paths."
    } finally {
        Close-GameProbe $reader
        Close-GameProbe $publisher
        if (Test-Path -LiteralPath $standaloneExe) { Remove-Item -LiteralPath $standaloneExe }
        Remove-Item -LiteralPath $standalone
    }
}
