param(
    [Alias('Demo')][ValidateSet('Training', 'Rover', 'Workshop')][string] $LaunchDemo,
    [switch] $SmokeTest
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$root = $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)
$demos = @(
    @{ Name = 'Training Lab'; Exe = 'memlab-demo'; Table = 'demo.CT' }
    @{ Name = 'Survey Rover'; Exe = 'memlab-rover'; Table = 'rover.CT' }
    @{ Name = 'Parts Workshop'; Exe = 'memlab-workshop'; Table = 'workshop.CT' }
)

function Start-Backend([string] $name) {
    $exe = Join-Path $root "bin/$name.exe"
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing $name.exe. Run jaic build.jai first." }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $exe
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.StandardOutputEncoding = $utf8
    [Diagnostics.Process]::Start($info)
}

function Send-Line($process, [string] $line) {
    if ($line -match '[\x00\r\n]') { throw 'Enter a single line.' }
    $bytes = $utf8.GetBytes($line + [char]10)
    if ($bytes.Length -gt 4097) { throw 'Command exceeds 4096 UTF-8 bytes.' }
    $stream = $process.StandardInput.BaseStream
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
}

function Receive-Line($process, [int] $timeout = 3000) {
    $task = $process.StandardOutput.ReadLineAsync()
    if (!$task.Wait([Math]::Max(1, $timeout)) -or $null -eq $task.Result) { throw 'The native backend stopped responding.' }
    $task.Result
}

function Stop-Backend($process) {
    if (!$process) { return }
    try {
        if (!$process.HasExited) {
            try { Send-Line $process 'quit' } catch {}
            if (!$process.WaitForExit(600)) { $process.Kill(); $null = $process.WaitForExit(1000) }
        }
    } finally { $process.Dispose() }
}

function Invoke-Backend([string] $command) {
    if (!$script:inspector) { throw 'MemLab backend is offline; reopen this window.' }
    Send-Line $script:inspector $command
    $rows = [Collections.Generic.List[string]]::new()
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        Send-Line $script:inspector 'gui-sync'
        do {
            $line = Receive-Line $script:inspector (3000 - $clock.ElapsedMilliseconds)
            if ($line -cne '@memlab/end') { $rows.Add($line) }
        } while ($line -cne '@memlab/end')
    } catch {
        Stop-Backend $script:inspector
        $script:inspector = $null
        throw
    }
    foreach ($row in $rows) {
        if ($row.StartsWith('Error: ')) { throw $row.Substring(7) }
    }
    $rows.ToArray()
}

function Quote-Field([string] $value) { '"' + $value + '"' }

function Read-Fields([string] $title, [string[]] $labels, [string[]] $defaults) {
    $dialog = [Windows.Window]::new()
    $dialog.Owner = $window
    $dialog.Title = $title
    $dialog.WindowStartupLocation = 'CenterOwner'
    $dialog.SizeToContent = 'Height'
    $dialog.Width = 430
    $dialog.ResizeMode = 'NoResize'
    $panel = [Windows.Controls.StackPanel]::new()
    $panel.Margin = [Windows.Thickness]::new(16)
    $inputs = @()
    for ($i = 0; $i -lt $labels.Count; $i++) {
        $label = [Windows.Controls.Label]::new()
        $label.Content = $labels[$i]
        $field = [Windows.Controls.TextBox]::new()
        $field.Text = $defaults[$i]
        $field.Margin = [Windows.Thickness]::new(0,0,0,8)
        $field.Padding = [Windows.Thickness]::new(5)
        $label.Target = $field
        $null = $panel.Children.Add($label)
        $null = $panel.Children.Add($field)
        $inputs += $field
    }
    $accept = [Windows.Controls.Button]::new()
    $accept.Content = 'Apply'
    $accept.IsDefault = $true
    $accept.Add_Click({ $dialog.DialogResult = $true }.GetNewClosure())
    $cancel = [Windows.Controls.Button]::new()
    $cancel.Content = 'Cancel'
    $cancel.IsCancel = $true
    $buttons = [Windows.Controls.WrapPanel]::new()
    foreach ($button in @($accept, $cancel)) {
        $button.Padding = [Windows.Thickness]::new(14,5,14,5)
        $button.Margin = [Windows.Thickness]::new(0,6,8,0)
        $null = $buttons.Children.Add($button)
    }
    $null = $panel.Children.Add($buttons)
    $dialog.Content = $panel
    $first = $inputs[0]
    $dialog.Add_ContentRendered({ $null = $first.Focus(); $first.SelectAll() }.GetNewClosure())
    if ($dialog.ShowDialog()) { @{ Values = @($inputs | ForEach-Object Text) } }
}

function Update-Grid([bool] $scan) {
    $state = if ($scan) { $pages.Scan } else { $pages.Watch }
    $grid = if ($scan) { $ui.Results } else { $ui.Watches }
    $label = if ($scan) { $ui.ResultPage } else { $ui.WatchPage }
    $previous = if ($scan) { $ui.PrevResult } else { $ui.PrevWatch }
    $next = if ($scan) { $ui.NextResult } else { $ui.NextWatch }
    $query = if ($scan) { 'gui-results' } else { 'gui-watches' }
    try { $lines = @(Invoke-Backend "$query $($state.Start) 50") }
    catch {
        if (!$scan -or $_.Exception.Message -notin @('no scan yet','published region unavailable')) { throw }
        $lines = @('Matches: 0')
    }
    $total = [int]($lines[0] -replace '^\w+: ', '')
    if ($state.Start -gt $total -and $state.Start -gt 1) {
        $state.Start = if ($total -eq 0) { 1 } else { [int]([Math]::Floor(($total - 1) / 50) * 50 + 1) }
        Update-Grid $scan
        return
    }
    $key = $lines -join [char]10
    if ($state.Key -cne $key) {
        $selected = if ($grid.SelectedItem) { $grid.SelectedItem.Id }
        $items = @(
            foreach ($line in ($lines | Select-Object -Skip 1)) {
                $fields = $line.Split([char]9)
                if ($scan) {
                    [pscustomobject]@{ Id = $fields[1]; Address = $fields[2]; Value = $fields[3]; Snapshot = $fields[4] }
                } else {
                    [pscustomobject]@{ Id = $fields[1]; Description = $fields[2]; Address = $fields[3]; Type = $fields[4]; Value = $fields[5]; Freeze = $fields[6] }
                }
            }
        )
        $grid.ItemsSource = $items
        $item = $items | Where-Object Id -eq $selected | Select-Object -First 1
        if ($item) { $grid.SelectedItem = $item }
        $state.Key = $key
    }
    $label.Text = if ($total) { "$($state.Start)-$([Math]::Min($state.Start + 49, $total)) of $total" } else { '0 entries' }
    $previous.IsEnabled = $state.Start -gt 1
    $next.IsEnabled = ($state.Start + 49) -lt $total
}

function Refresh-Session {
    $ui.SessionState.Text = if ((Invoke-Backend 'status') -like 'Session: online*') { 'Connected' } else { 'Offline' }
}

function Run-Action([string] $command) { $ui.Notice.Text = (Invoke-Backend $command) -join ' ' }

function Selected-Watch {
    if (!$ui.Watches.SelectedItem) { throw 'Select a watch first.' }
    $ui.Watches.SelectedItem
}

function Change-Table([string] $verb) {
    $dialog = if ($verb -eq 'save') { [Microsoft.Win32.SaveFileDialog]::new() } else { [Microsoft.Win32.OpenFileDialog]::new() }
    $dialog.Filter = 'Cheat tables (*.CT)|*.CT|All files (*.*)|*.*'
    $dialog.DefaultExt = '.CT'
    if ($verb -eq 'save') { $dialog.OverwritePrompt = $false }
    if ($dialog.ShowDialog($window)) {
        Run-Action "$verb $(Quote-Field $dialog.FileName)"
        if ($verb -ne 'save') {
            if ($verb -eq 'open') { $ui.Watches.UnselectAll() }
            $pages.Watch.Start = 1
            Update-Grid $false
        }
    }
}

function Add-ManualWatch([bool] $pointer) {
    $labels = @('Type', 'Logical address', 'Description')
    $defaults = @($ui.MemoryType.Text, $ui.Address.Text, '')
    if ($pointer) {
        $labels += 'Hex offsets (final hop first, comma separated)'
        $defaults += '0,0'
    }
    $answer = Read-Fields 'Add watch' $labels $defaults
    if (!$answer) { return }
    $type, $address, $name, $offsets = $answer.Values
    $quoted = Quote-Field $name
    if ($pointer) { Run-Action "pointer $type $address $offsets $quoted" }
    else { Run-Action "watch $type $address $quoted" }
    Update-Grid $false
}

function Edit-SelectedWatch {
    $row = Selected-Watch
    $value = if ($row.Value -in @('(offline)', '(unresolved)')) { '' } else { $row.Value }
    $answer = Read-Fields "Edit $($row.Description)" @('Value (use "" for empty text)') @($value)
    if ($answer) { Set-WatchValue $row.Id $answer.Values[0] }
}

function Set-WatchValue([string] $id, [string] $value) {
    Run-Action "set $id $value"
    Update-Grid $false
}

function Invoke-Scan([bool] $refine) {
    if ($refine) { $mode = $ui.NextMode.SelectedItem; $command = 'next' }
    else {
        $mode = $ui.ScanMode.SelectedItem
        $command = "scan $($ui.ScanType.Text)"
        $null = Invoke-Backend "range $($ui.ScanStart.Text) $($ui.ScanEnd.Text)"
        $null = Invoke-Backend "stride $($ui.Stride.Text)"
    }
    if ($refine -and $ui.CompareFirst.IsChecked -and $mode -in @('changed','unchanged','increased','decreased','incby','decby')) {
        $command += ' first'
    }
    $command += " $mode"
    if ($mode -in @('exact','gt','lt','between','incby','decby')) { $command += " $($ui.ScanValue.Text)" }
    if ($mode -eq 'between') { $command += " $($ui.ScanHigh.Text)" }
    Run-Action $command
    $pages.Scan.Start = 1
    Update-Grid $true
}

function Send-Demo([string] $command) {
    if (!$script:demo -or $script:demo.HasExited) { throw 'Launch a demo first.' }
    Send-Line $script:demo $command
    $reply = Receive-Line $script:demo
    if ($reply.StartsWith('Error: ')) { throw $reply.Substring(7) }
    $ui.DemoState.Text = $reply
}

function Start-Demo([int] $index) {
    $definition = $demos[$index]
    $candidate = Start-Backend $definition.Exe
    try {
        $message = Receive-Line $candidate
        if ($message -notmatch '^Session: ([0-9A-F]{32})$') { throw "Invalid demo response: $message" }
        $token = $Matches[1]
        $null = Receive-Line $candidate
        $null = Invoke-Backend "attach $token"
        $ui.SessionToken.Text = $token
        Stop-Backend $script:demo
        $script:demo = $candidate
        $candidate = $null
        Run-Action "open $(Quote-Field (Join-Path $root ('examples/' + $definition.Table)))"
        $ui.Watches.UnselectAll()
        $pages.Watch.Start = 1
        $pages.Scan.Start = 1
        Send-Demo 'show'
        Refresh-Session
        Update-Grid $false
        Update-Grid $true
    } finally { Stop-Backend $candidate }
}

function Bind-Click([string] $name, [scriptblock] $action) {
    $ui[$name].Add_Click({
        try { & $action }
        catch { $ui.Notice.Text = $_.Exception.Message }
    }.GetNewClosure())
}

$xaml = [IO.File]::ReadAllText((Join-Path $root 'gui/MemLab.xaml'))
$reader = [Xml.XmlNodeReader]::new([xml]$xaml)
try { $window = [Windows.Markup.XamlReader]::Load($reader) }
finally { $reader.Close() }
$ui = @{}
foreach ($match in [regex]::Matches($xaml, 'x:Name="(\w+)"')) {
    $name = $match.Groups[1].Value
    $ui[$name] = $window.FindName($name)
}
$types = @('u32','i32','u8','i8','u16','i16','u64','i64','f32','f64','bits:0:4','bytes:4','text:16','wide:8')
foreach ($box in @($ui.ScanType, $ui.MemoryType)) { $box.ItemsSource = $types; $box.SelectedIndex = 0 }
$ui.ScanMode.ItemsSource = @('unknown','exact','gt','lt','between')
$ui.ScanMode.SelectedIndex = 1
$ui.NextMode.ItemsSource = @('changed','unchanged','increased','decreased','incby','decby','exact','gt','lt','between')
$ui.NextMode.SelectedIndex = 0
$ui.FreezeMode.ItemsSource = @('exact','min','max','off')
$ui.FreezeMode.SelectedIndex = 0
$ui.DemoChoice.ItemsSource = @($demos | ForEach-Object { $_.Name })
$ui.DemoChoice.SelectedIndex = 0
$pages = @{ Watch = @{ Start = 1; Key = $null }; Scan = @{ Start = 1; Key = $null } }
$script:demo = $null

Bind-Click 'Attach' { Run-Action "attach $($ui.SessionToken.Text.Trim())"; Refresh-Session; Update-Grid $false; Update-Grid $true }
Bind-Click 'Detach' { Run-Action 'detach'; Refresh-Session; Update-Grid $false; Update-Grid $true }
Bind-Click 'OpenTable' { Change-Table 'open' }
Bind-Click 'AppendTable' { Change-Table 'load' }
Bind-Click 'SaveTable' { Change-Table 'save' }
Bind-Click 'AddWatch' { Add-ManualWatch $false }
Bind-Click 'AddPointer' { Add-ManualWatch $true }
Bind-Click 'EditWatch' { Edit-SelectedWatch }
Bind-Click 'RenameWatch' {
    $row = Selected-Watch
    $answer = Read-Fields 'Rename watch' @('Description') @($row.Description)
    if ($answer) { Run-Action "rename $($row.Id) $(Quote-Field $answer.Values[0])"; Update-Grid $false }
}
Bind-Click 'RemoveWatch' { $row = Selected-Watch; Run-Action "unwatch $($row.Id)"; Update-Grid $false }
Bind-Click 'Freeze' { $row = Selected-Watch; Run-Action "freeze $($row.Id) $($ui.FreezeMode.SelectedItem)"; Update-Grid $false }
Bind-Click 'RefreshWatches' { Update-Grid $false }
Bind-Click 'PrevWatch' { $pages.Watch.Start -= 50; Update-Grid $false }
Bind-Click 'NextWatch' { $pages.Watch.Start += 50; Update-Grid $false }
Bind-Click 'StartScan' { Invoke-Scan $false }
Bind-Click 'RefineScan' { Invoke-Scan $true }
Bind-Click 'UndoScan' { Run-Action 'undo'; Update-Grid $true }
Bind-Click 'ResetScan' { Run-Action 'reset'; Update-Grid $true }
Bind-Click 'RefreshResults' { Update-Grid $true }
Bind-Click 'PrevResult' { $pages.Scan.Start -= 50; Update-Grid $true }
Bind-Click 'NextResult' { $pages.Scan.Start += 50; Update-Grid $true }
Bind-Click 'AddResult' {
    if (!$ui.Results.SelectedItem) { throw 'Select a scan result first.' }
    Run-Action "watch-result $($ui.Results.SelectedItem.Id)"
    Update-Grid $false
}
Bind-Click 'ReadValue' { $ui.MemoryOutput.Text = (Invoke-Backend "peek $($ui.MemoryType.Text) $($ui.Address.Text)") -join [char]10 }
Bind-Click 'WriteValue' { Run-Action "poke $($ui.MemoryType.Text) $($ui.Address.Text) $($ui.MemoryValue.Text)"; Update-Grid $false }
Bind-Click 'Dump' { $ui.MemoryOutput.Text = (Invoke-Backend "dump $($ui.Address.Text) $($ui.DumpSize.Text)") -join [char]10 }
Bind-Click 'FindPointers' {
    $ui.MemoryOutput.Text = (Invoke-Backend "find-pointers $($ui.Address.Text) $($ui.PointerDepth.Text) $($ui.PointerOffset.Text)") -join [char]10
}
Bind-Click 'StartDemo' { Start-Demo $ui.DemoChoice.SelectedIndex }
Bind-Click 'StopDemo' {
    Stop-Backend $script:demo
    $script:demo = $null
    $ui.AutoTick.IsChecked = $false
    $ui.DemoState.Text = 'No demo running.'
    Refresh-Session
    Update-Grid $false
    Update-Grid $true
}
Bind-Click 'TickDemo' { Send-Demo 'tick'; Update-Grid $false }
Bind-Click 'RelocateDemo' { Send-Demo 'relocate'; Update-Grid $false }
Bind-Click 'ResetDemo' { Send-Demo 'reset'; Update-Grid $false }
Bind-Click 'ShowTable' { $ui.Tabs.SelectedItem = $ui.WatchTab }
$ui.Watches.Add_MouseDoubleClick({
    if ($ui.Watches.SelectedItem) {
        try { Edit-SelectedWatch } catch { $ui.Notice.Text = $_.Exception.Message }
    }
})

$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(750)
$timer.Add_Tick({
    try {
        if ($script:demo -and !$script:demo.HasExited) {
            if ($ui.AutoTick.IsChecked) { Send-Demo 'tick' }
            elseif ($ui.Tabs.SelectedItem -eq $ui.DemoTab) { Send-Demo 'show' }
        }
        Refresh-Session
        if ($ui.Live.IsChecked -and $ui.Tabs.SelectedItem -eq $ui.WatchTab) { Update-Grid $false }
        if ($ui.Live.IsChecked -and $ui.Tabs.SelectedItem -eq $ui.ScanTab) { Update-Grid $true }
    } catch { $ui.Notice.Text = $_.Exception.Message; $timer.Stop() }
})

$script:inspector = $null
try {
    $script:inspector = Start-Backend 'memlab'
    Update-Grid $false
    Update-Grid $true
    if ($SmokeTest) {
        $counterNames = @('health','battery','stock')
        $watchCounts = @(6, 5, 5)
        foreach ($index in 0..2) {
            $ui.DemoChoice.SelectedIndex = $index
            $ui.StartDemo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if ($ui.SessionState.Text -ne 'Connected' -or $ui.Watches.Items.Count -ne $watchCounts[$index]) {
                throw "Demo table did not bind: $($ui.Notice.Text)"
            }
            $ui.Watches.SelectedIndex = 0
            Set-WatchValue $ui.Watches.SelectedItem.Id '210'
            $ui.Freeze.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if ($ui.Watches.SelectedItem.Freeze -ne 'EXACT') { throw 'Freeze button did not update its watch.' }
            Send-Demo 'tick'
            Start-Sleep -Milliseconds 120
            Send-Demo 'show'
            if ($ui.DemoState.Text -notmatch "^$($counterNames[$index])=210\b") { throw 'Live edit or freeze did not reach the demo.' }
            $ui.ScanValue.Text = '210'
            Invoke-Scan $false
            if ($ui.Results.Items.Count -lt 1) { throw 'Scan grid did not bind.' }
            $ui.FindPointers.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if ($ui.MemoryOutput.Text -notmatch 'Pointer paths: 2') { throw 'Pointer search button did not update its output.' }
            $ui.RelocateDemo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $chain = $ui.Watches.Items | Where-Object Address -like '0x10000004 via*'
            if (!$chain) { throw 'Live pointer row did not follow relocation.' }
        }
        $ui.StopDemo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        if ($ui.SessionState.Text -ne 'Offline') { throw 'Stopping the demo did not disconnect the inspector.' }
        'PASS: WPF layout, three native demos, table edits, freeze, scan grids and live pointer relocation.'
    } else {
        if ($LaunchDemo) {
            $ui.DemoChoice.SelectedIndex = @('training','rover','workshop').IndexOf($LaunchDemo.ToLowerInvariant())
            Start-Demo $ui.DemoChoice.SelectedIndex
            $ui.Tabs.SelectedItem = $ui.DemoTab
        }
        $timer.Start()
        $null = $window.ShowDialog()
    }
} finally {
    $timer.Stop()
    Stop-Backend $script:demo
    Stop-Backend $script:inspector
}
