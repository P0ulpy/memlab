$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$scratch = Join-Path $root ('bin/integration-' + [Guid]::NewGuid().ToString('N'))
$demoExe = Join-Path $root 'games/bin/memlab-demo.exe'
$inspectorExe = Join-Path $root 'bin/memlab.exe'
$processes = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()

function Start-ClosedConsole([string] $exe, [string] $arguments = '') {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $exe
    $start.Arguments = $arguments
    $start.WorkingDirectory = $root
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process = [System.Diagnostics.Process]::Start($start)
    $processes.Add($process)
    return $process
}

function Read-Line([System.Diagnostics.Process] $process) {
    $read = $process.StandardOutput.ReadLineAsync()
    if (!$read.Wait(5000) -or $null -eq $read.Result) {
        throw "Timed out or reached EOF reading from $($process.StartInfo.FileName)"
    }
    return $read.Result
}

function Assert-Line([System.Diagnostics.Process] $process, [string] $expected) {
    $line = Read-Line $process
    if ($line -notmatch $expected) {
        throw "Expected /$expected/, got: $line"
    }
    return $line
}

function Invoke-Line([System.Diagnostics.Process] $process, [string] $command, [string] $expected) {
    $process.StandardInput.WriteLine($command)
    $process.StandardInput.Flush()
    return (Assert-Line $process $expected)
}

function Wait-ForValue([System.Diagnostics.Process] $process, [string] $command, [string] $expected) {
    $deadline = [DateTime]::UtcNow.AddSeconds(3)
    do {
        $process.StandardInput.WriteLine($command)
        $process.StandardInput.Flush()
        $line = Read-Line $process
        if ($line -match $expected) { return }
        Start-Sleep -Milliseconds 25
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Expected /$expected/ after '$command', last read: $line"
}

function Exit-Console([System.Diagnostics.Process] $process, [int] $expected = 0) {
    $process.StandardInput.WriteLine('quit')
    $process.StandardInput.Close()
    if (!$process.WaitForExit(5000) -or $process.ExitCode -ne $expected) {
        throw "Unexpected exit from $($process.StartInfo.FileName); expected code $expected"
    }
}

if (!(Test-Path -LiteralPath $demoExe) -or !(Test-Path -LiteralPath $inspectorExe)) {
    throw 'Build both native executables first with: jaic build.jai'
}

$null = New-Item -ItemType Directory -Path $scratch
$roundTrip = Join-Path $scratch 'Round Trip.CT'
$ignored = Join-Path $scratch 'Inactive Scripts.CT'
$badTable = Join-Path $scratch 'Malformed.CT'
$dtd = Join-Path $scratch 'DTD.CT'
try {
    $demo = Start-ClosedConsole $demoExe
    $session = Assert-Line $demo '^Session: [A-F0-9]{32}$'
    $token = $session.Substring(9)
    $null = Assert-Line $demo '^Commands:'
    $null = Invoke-Line $demo 'show' '^health=100 gold=25 speed=1\.5 temperature=-3\.25'

    $tool = Start-ClosedConsole $inspectorExe $token
    $null = Assert-Line $tool '^Attached to published region 0x10000000-0x10000FFF'
    $null = Invoke-Line $tool 'range region region+07' '0x10000000 through 0x10000007'
    $null = Invoke-Line $tool 'scan u32 exact 100' '^Matches: 1$'
    $null = Invoke-Line $tool 'watch-result 1 Health' '^Added watch #1'
    $null = Invoke-Line $tool 'scan u32 unknown' '^Matches: 2$'
    $null = Invoke-Line $demo 'tick' '^health=93 gold=28'
    $null = Invoke-Line $tool 'next changed' '^Matches: 2$'
    $null = Invoke-Line $tool 'next first increased' '^Matches: 1$'
    $null = Invoke-Line $tool 'results' '^Matches: 1$'
    $null = Assert-Line $tool '0x10000004\s+live=28\s+scan=28'
    $null = Invoke-Line $tool 'undo' '^Matches: 2$'
    $null = Invoke-Line $tool 'next first decby 7' '^Matches: 1$'
    $null = Invoke-Line $tool 'next unchanged' '^Matches: 1$'
    $null = Invoke-Line $tool 'scan u32 between 20 30' '^Matches: 1$'
    $null = Invoke-Line $tool 'next gt 27' '^Matches: 1$'
    $null = Invoke-Line $tool 'next lt 28' '^Matches: 0$'
    $null = Invoke-Line $tool 'range all' '0x10000FFF'
    $null = Invoke-Line $tool 'scan bytes:4 exact DB 7? ?? 4A' '^Matches: 1$'
    $null = Invoke-Line $tool 'scan text:16 exact "Training Lab"' '^Matches: 1$'
    $null = Invoke-Line $tool 'scan f64 exact -3.25' '^Matches: 1$'
    $null = Invoke-Line $tool 'scan f32 exact 1.5' '^Matches: 1$'

    $null = Invoke-Line $tool 'set 1 400' '^Wrote 400'
    $null = Invoke-Line $demo 'show' '^health=400 gold=28'
    $null = Invoke-Line $tool 'freeze 1 exact' '^Freeze #1: EXACT'
    $null = Invoke-Line $demo 'tick' '^health=(393|400) gold=31'
    Wait-ForValue $demo 'show' '^health=400 gold=31'
    $null = Invoke-Line $tool 'set 1 410' '^Wrote 410'
    $null = Invoke-Line $demo 'tick' '^health=(403|410) gold=34'
    Wait-ForValue $demo 'show' '^health=410 gold=34'
    $null = Invoke-Line $tool 'freeze 1 off' '^Freeze #1: OFF'
    $null = Invoke-Line $demo 'tick' '^health=403 gold=37'
    $null = Invoke-Line $tool 'freeze 1 min' '^Freeze #1: MIN'
    $null = Invoke-Line $demo 'tick' '^health=(396|403) gold=40'
    Wait-ForValue $demo 'show' '^health=403 gold=40'
    $null = Invoke-Line $tool 'watch u32 region+4 Gold' '^Added watch #2'
    $null = Invoke-Line $tool 'freeze 2 max' '^Freeze #2: MAX'
    $null = Invoke-Line $demo 'tick' '^health=(396|403) gold=(40|43)'
    Wait-ForValue $demo 'show' '^health=403 gold=40'
    $null = Invoke-Line $tool 'freeze 1 off' '^Freeze #1: OFF'
    $null = Invoke-Line $tool 'unwatch 2' '^Removed watch #2'

    $null = Invoke-Line $tool 'find-pointers region' '0x10000050\s+offsets=0$'
    $null = Assert-Line $tool '0x10000040\s+offsets=0,0$'
    $null = Assert-Line $tool '^Pointer paths: 2$'
    $null = Invoke-Line $tool 'pointer u32 region+40 0,0 Manual-chain' '^Added watch #3'
    $null = Invoke-Line $tool 'get 3' '0x10000000 via 0x10000040 \(2 hops\).* = 403'
    $null = Invoke-Line $demo 'relocate' 'indirect=0x10000004'
    $null = Invoke-Line $tool 'get 3' '0x10000004 via 0x10000040 \(2 hops\).* = 40'
    $null = Invoke-Line $tool 'pointer u32 region+40 -4,0 Negative-offset' '^Added watch #4'
    $null = Invoke-Line $tool 'get 4' '0x10000000 via 0x10000040 \(2 hops\).* = 403'
    $null = Invoke-Line $tool 'load games/tables/demo.CT' '^Loaded 6 data watches; skipped 0 .*0 script.*flattened 1'
    $null = Invoke-Line $tool 'get 5' 'Health & stamina.*u32 = 403'
    $null = Invoke-Line $tool 'get 6' 'Current stat.*0x10000004.*u32 = 40'
    $null = Invoke-Line $tool 'get 7' 'Speed.*f32 = 1\.5'
    $null = Invoke-Line $tool 'get 8' 'Temperature.*f64 = -3\.25'
    $null = Invoke-Line $tool 'get 9' 'Title.*text:16 = "Training Lab"'
    $null = Invoke-Line $tool 'get 10' 'Marker.*bytes:4 = DB 7F B2 4A'
    $null = Invoke-Line $tool 'dump region+60 4' '0x10000060\s+DB 7F B2 4A'
    $null = Invoke-Line $tool 'poke u16 region+90 0xAAA5' '^Wrote 43685'
    $null = Invoke-Line $tool 'poke bits:6:4 region+90 0b0101' '^Wrote 5'
    $null = Invoke-Line $tool 'dump region+90 2' '0x10000090\s+65 A9'
    $null = Invoke-Line $tool 'range region+90 region+91' '0x10000090 through 0x10000091'
    $null = Invoke-Line $tool 'scan bits:6:4 exact 5' '^Matches: 1$'

    @'
<CheatTable>
  <CheatEntries>
    <CheatEntry>
      <Description><![CDATA["Signed & hex"]]></Description>
      <VariableType>2 Bytes</VariableType><ShowAsSigned>1</ShowAsSigned><ShowAsHex>1</ShowAsHex>
      <LastState Value="1" Activated="1" />
      <Address>region + 70</Address>
    </CheatEntry>
    <CheatEntry>
      <Description>"Wide &#x03A9; label"</Description><VariableType>String</VariableType>
      <Length>8</Length><Unicode>1</Unicode><Address>10000090 - 10</Address>
    </CheatEntry>
    <CheatEntry>
      <Description>"Cross-byte flags"</Description><VariableType>Binary</VariableType>
      <BitStart>6</BitStart><BitLength>4</BitLength><ShowAsBinary>1</ShowAsBinary>
      <Address>10000090</Address>
    </CheatEntry>
    <CheatEntry>
      <Description>"Ignored assembler"</Description><VariableType>Auto Assembler Script</VariableType>
      <AssemblerScript>Inert test fixture</AssemblerScript>
    </CheatEntry>
    <CheatEntry><VariableType>Byte</VariableType><Address>10000FFF + 1</Address></CheatEntry>
  </CheatEntries>
  <LuaScript>Inert test fixture</LuaScript>
</CheatTable>
'@ | Set-Content -LiteralPath $ignored -Encoding Unicode
    $null = Invoke-Line $tool ('load "' + $ignored + '"') '^Loaded 3 data watches; skipped 1 .*2 script.*1 unmapped address'
    $null = Invoke-Line $tool 'get 11' 'Signed & hex.*i16 = 0x0000'
    $null = Invoke-Line $tool 'set 11 -32768' '^Wrote 0x8000'
    $null = Invoke-Line $tool 'peek i16 region+70' '= -32768$'
    $null = Invoke-Line $tool 'poke u64 region+77 18446744073709551615' '^Wrote 18446744073709551615'
    $null = Invoke-Line $tool 'peek u64 region+77' '= 18446744073709551615$'
    $null = Invoke-Line $tool 'set 12 "Delta"' '^Wrote "Delta"'
    $null = Invoke-Line $tool 'get 12' ('Wide ' + [char]0x03A9 + ' label.*wide:8 = "Delta"')
    $null = Invoke-Line $tool 'poke wide:8 region+80 ""' '^Wrote ""'
    $null = Invoke-Line $tool 'get 13' 'Cross-byte flags.*bits:6:4 = 0b0101'
    $null = Invoke-Line $tool 'set 13 0011' '^Wrote 0b0011'
    $null = Invoke-Line $tool 'dump region+90 2' '0x10000090\s+E5 A8'
    $null = Invoke-Line $tool ('save "' + $roundTrip + '"') '^Saved 12 data watches'
    $tableText = [IO.File]::ReadAllText($roundTrip)
    if ($tableText -match 'AssemblerScript|LuaScript|LastState') { throw 'Export included an inactive artifact' }
    Exit-Console $tool

    $reader = Start-ClosedConsole $inspectorExe
    $null = Invoke-Line $reader ('load "' + $roundTrip + '"') '^Loaded 12 data watches; skipped 0 .*0 script'
    $null = Invoke-Line $reader ('attach ' + $token) '^Attached'
    $null = Invoke-Line $reader 'get 2' 'Manual-chain.*0x10000004.*u32 = 40.*OFF'
    $null = Invoke-Line $reader 'get 3' 'Negative-offset.*0x10000000.*u32 = 403'
    $null = Invoke-Line $reader 'get 10' 'Signed & hex.*i16 = 0x8000'
    $null = Invoke-Line $reader 'get 11' ('Wide ' + [char]0x03A9 + ' label.*wide:8 = ""')
    $null = Invoke-Line $reader 'get 12' 'Cross-byte flags.*bits:6:4 = 0b0011'

    '<CheatTable><CheatEntries><CheatEntry><Address>10000010</Address><VariableType>Byte</VariableType></CheatEntry></CheatEntries>' |
        Set-Content -LiteralPath $badTable -Encoding UTF8
    '<!DOCTYPE CheatTable []><CheatTable />' | Set-Content -LiteralPath $dtd -Encoding UTF8
    $null = Invoke-Line $reader ('load "' + $badTable + '"') '^Error: invalid .CT XML'
    $null = Invoke-Line $reader ('load "' + $dtd + '"') '^Error:'
    $null = Invoke-Line $reader ('save "' + $roundTrip + '"') '^Error:.*destination'
    if ($tableText -ne [IO.File]::ReadAllText($roundTrip)) { throw 'Export overwrote the previous table' }
    $null = Invoke-Line $reader 'poke u32 region+FFF 1' '^Error:.*beyond'
    $null = Invoke-Line $reader 'poke u64 region+77 18446744073709551616' '^Error:.*does not fit'
    $null = Invoke-Line $reader 'attach 1234' '^Error: session unavailable'
    $null = Invoke-Line $reader 'status' '^Session: online \| watches=12'
    $null = Invoke-Line $reader 'poke u64 region+50 0x20000000' '^Wrote'
    $null = Invoke-Line $reader 'get 2' '\(unresolved\)'
    $null = Invoke-Line $reader 'set 2 999' '^Error: write failed'
    $null = Invoke-Line $reader 'peek u32 region' '= 403$'
    Exit-Console $demo
    $null = Invoke-Line $reader 'status' '^Session: offline'
    $null = Invoke-Line $reader 'poke u32 region 1' '^Error: write failed'
    Exit-Console $reader 1

    # A reader must also stop seeing the region if the publisher exits without
    # running its normal cleanup.
    $killedDemo = Start-ClosedConsole $demoExe
    $session = Assert-Line $killedDemo '^Session: [A-F0-9]{32}$'
    $null = Assert-Line $killedDemo '^Commands:'
    $liveReader = Start-ClosedConsole $inspectorExe $session.Substring(9)
    $null = Assert-Line $liveReader '^Attached'
    $killedDemo.Kill()
    if (!$killedDemo.WaitForExit(5000)) { throw 'Test publisher did not exit' }
    $null = Invoke-Line $liveReader 'status' '^Session: offline'
    Exit-Console $liveReader

    Write-Output 'PASS: cross-process scans, writes, freezes, pointers, .CT import/export, and rejection cases.'
}
finally {
    foreach ($process in $processes) {
        if (!$process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
        $process.Dispose()
    }
    foreach ($file in @($roundTrip, $ignored, $badTable, $dtd)) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    if ((Test-Path -LiteralPath $scratch) -and !(Get-ChildItem -LiteralPath $scratch -Force)) {
        Remove-Item -LiteralPath $scratch
    }
}
