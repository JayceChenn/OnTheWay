param([Parameter(Mandatory)][string]$Executable)

$ErrorActionPreference = 'Stop'
$app = [Reflection.Assembly]::LoadFrom((Resolve-Path $Executable).Path)
$anchors = $app.GetType('OnTheWay.Anchors', $true)
$flags = [Reflection.BindingFlags]'NonPublic,Static'
$match = $anchors.GetMethod('SourceForProcess', $flags)
foreach ($case in @(
    @('ChatGPT', 'OpenAI.Codex_2p2nqsd0c76g0', 'codex'),
    @('ChatGPT', 'Unrelated_2p2nqsd0c76g0', $null),
    @('ChatGPT', $null, $null),
    @('Codex', $null, 'codex'),
    @('Claude', $null, 'claude'),
    @('DeepSeek Harness', $null, 'deepseek'),
    @('dsh', $null, 'deepseek')
)) {
    $actual = $match.Invoke($null, [object[]]@($case[0], $case[1]))
    if ($actual -ne $case[2]) { throw "Incorrect Agent for $($case[0]) / $($case[1])" }
}
Write-Output 'Window process identity checks passed.'

Add-Type -AssemblyName System.Drawing
$project = $anchors.GetMethod('Project', $flags)
$hostFrame = [Drawing.Rectangle]::new(400, 300, 600, 400)
$desktopArea = [Drawing.Rectangle]::new(0, 0, 1600, 1100)
$grab = [Drawing.Point]::new(60, 15)
function Project-At([int]$x, [int]$y, [string]$previous) {
    $project.Invoke($null, [object[]]@($hostFrame, $desktopArea, [Drawing.Point]::new($x,$y), $grab, 260, 100, 112, 64, 4, $previous))
}
$previous = 'bottom'
foreach ($case in @(
    @(760,719,'bottom',700,704), @(1040,719,'bottom',980,704),
    @(1064,719,'bottom',1004,704), @(1064,640,'right',1004,625),
    @(1064,211,'right',1004,196), @(850,211,'top',790,196),
    @(196,211,'top',136,196), @(196,400,'left',136,385),
    @(196,719,'left',136,704), @(350,719,'bottom',290,704)
)) {
    $p = Project-At $case[0] $case[1] $previous
    if ($null -eq $p -or $p.Edge -ne $case[2] -or $p.Frame.X -ne $case[3] -or $p.Frame.Y -ne $case[4]) {
        throw "Unexpected docking frame at $($case[0]),$($case[1])"
    }
    $previous = $p.Edge
}
for ($x = 50; $x -lt 1500; $x += 37) {
    $p = Project-At $x 480 'left'
    $r = $p.Frame
    if ($hostFrame.IntersectsWith($r) -or ($r.Bottom -ne 296 -and $r.Top -ne 704 -and $r.Left -ne 1004 -and $r.Right -ne 396)) {
        throw 'Drag detached from the perimeter'
    }
}
$desktopArea = [Drawing.Rectangle]::new(0,0,1150,1100)
$p = Project-At 1064 480 'right'
if ($p.Edge -ne 'right' -or $p.Frame.Width -ne 146 -or $p.Frame.Left -ne 1004) { throw 'Narrow right edge must shrink width' }
$desktopArea = [Drawing.Rectangle]::new(265,0,1335,1100)
$p = Project-At 329 480 'left'
if ($p.Edge -ne 'left' -or $p.Frame.Width -ne 131 -or $p.Frame.Right -ne 396) { throw 'Narrow left edge must shrink width' }
$desktopArea = [Drawing.Rectangle]::new(0,218,1600,560)
$p = Project-At 760 233 'top'
if ($p.Edge -ne 'top' -or $p.Frame.Height -ne 78 -or $p.Frame.Bottom -ne 296) { throw 'Low top clearance must shrink height' }
$p = Project-At 760 719 'bottom'
if ($p.Edge -ne 'bottom' -or $p.Frame.Height -ne 74 -or $p.Frame.Top -ne 704) { throw 'Low bottom clearance must shrink height' }
$desktopArea = [Drawing.Rectangle]::new(0,0,1080,1100)
$p = Project-At 1064 650 'right'
if (!$p -or $p.Edge -eq 'right' -or !$desktopArea.Contains($p.Frame)) { throw 'An unusable side must permit dragging onto an adjacent edge' }
$desktopArea = [Drawing.Rectangle]::new(0,0,1600,1100)
$p = Project-At 1064 480 'right'
if ($p.Frame.Width -ne 260 -or $p.Frame.Height -ne 100) { throw 'Unconstrained side must restore desired dimensions' }
Write-Output 'Four narrow margins, fallback, restoration and perimeter checks passed.'

# With a grab near the end of a wide title bar, old scoring kept the
# companion on the previous edge even after the pointer reached the next face.
foreach ($grabX in @(10,130,205)) {
    $grab = [Drawing.Point]::new($grabX,15)
    foreach ($prior in @('top','bottom')) {
        foreach ($y in @(320,420,550,680)) {
            $p = Project-At 1000 $y $prior
            if ($p.Edge -ne 'right' -or $p.Frame.Left -ne 1004 -or $p.Frame.Top -ne ($y-15)) {throw 'Right face ignored'}
        }
    }
    foreach ($case in @(@(400,330,'left'),@(650,300,'top'),@(650,700,'bottom'))) {
        if ((Project-At $case[0] $case[1] 'right').Edge -ne $case[2]) {throw 'Could not leave right edge'}
    }
}
$desktopArea = [Drawing.Rectangle]::new(0,0,1120,1100)
$p = Project-At 1000 680 'bottom'
if ($p.Edge -ne 'right' -or $p.Frame.Width -ne 116) {throw 'Right face should accept a narrow dock'}
Write-Output 'Right-edge acquisition, motion, exit and narrow width passed.'

$hit = $anchors.GetMethod('ResizeBorders',$flags)
$resize = $anchors.GetMethod('ResizeFrame',$flags)
$start = [Drawing.Rectangle]::new(400,300,260,100)
foreach ($edge in @('bottom','right','top','left')) {
    $locked = @{bottom=4; right=1; top=8; left=2}[$edge]
    foreach ($point in @(@(1,50,1),@(258,50,2),@(130,1,4),@(130,98,8),
                         @(1,1,5),@(258,1,6),@(1,98,9),@(258,98,10),@(130,50,0))) {
        $sides = $hit.Invoke($null,[object[]]@($edge,[double]$point[0],[double]$point[1],260.0,100.0))
        $expected = $point[2] -band (-bnot $locked)
        if ([int]$sides -ne $expected) { throw "Unexpected resize hit on $edge at $point" }
        $frame = $resize.Invoke($null,[object[]]@($start,$desktopArea,$sides,[Drawing.Point]::new(32,20),112,64,750,700))
        $left = 400; $right = 660; $top = 300; $bottom = 400
        if ($expected -band 1) { $left += 32 }; if ($expected -band 2) { $right += 32 }
        if ($expected -band 4) { $top += 20 }; if ($expected -band 8) { $bottom += 20 }
        if ($frame -ne [Drawing.Rectangle]::FromLTRB($left,$top,$right,$bottom)) { throw "Opposite edge moved on $edge at $point" }
    }
}
Write-Output 'Resize hit zones and fixed opposite edges passed for all docking orientations.'

Add-Type -AssemblyName PresentationFramework
$d = [Activator]::CreateInstance($app.GetType('OnTheWay.Desktop'), $true)
$d.Prefs = [Activator]::CreateInstance($app.GetType('OnTheWay.Settings'))
$type = $app.GetType('OnTheWay.Companion')
$win = [Activator]::CreateInstance($type, [object[]]@($d,'codex'))
$instance = [Reflection.BindingFlags]'NonPublic,Instance'
$type.GetField('verified',$instance).SetValue($win,$true)
$body = $type.GetField('body',$instance).GetValue($win)
foreach ($lang in @('zh','en')) {
    $d.Prefs.language = $lang
    $win.Refresh()
    foreach ($size in @(@(225,78),@(382,250),@(550,400))) {
        $frame = $win.Content
        $frame.Measure([Windows.Size]::new($size[0],$size[1]))
        $frame.Arrange([Windows.Rect]::new(0,0,$size[0],$size[1]))
        $label = $body.Children[0]
        if ($label -isnot [Windows.Controls.TextBlock]) { throw 'Empty state must occupy the body directly' }
        $origin = $label.TranslatePoint([Windows.Point]::new(0,0),$body)
        if ([Math]::Abs($origin.Y + $label.ActualHeight/2 - $body.ActualHeight/2) -gt 1 -or
            [Math]::Abs($origin.X + $label.ActualWidth/2 - $body.ActualWidth/2) -gt 1) { throw 'Empty state is off center' }
    }
}
Write-Output 'Chinese and English empty-state centering passed at three sizes.'

# Exercise the actual WPF row, viewport and adorner, with in-memory task state.
$skin = [Activator]::CreateInstance($app.GetType('OnTheWay.Skin'))
$skin.id = 'classic'; $skin.renderer = 'classic'; $skin.colors = [string[]]@('#009977','#0077FF')
$d.Modes = [Activator]::CreateInstance($d.GetType().GetField('Modes').FieldType)
$d.Modes.Add($skin)
$d.Prefs.sources.Add('codex')
$testRows = foreach ($i in 1..12) {
    $r = [Activator]::CreateInstance($app.GetType('OnTheWay.TaskRow'))
    $r.source = 'codex'; $r.title = "Sample $i"; $r.key = "key$i"; $r.identity = "round$i"; $r.status = 'running'
    $r
}
$d.State.tasks = $testRows
$win.Refresh()
$frame = $win.Content
$frame.Measure([Windows.Size]::new(382,230)); $frame.Arrange([Windows.Rect]::new(0,0,382,230)); $frame.UpdateLayout()
$scroll = $type.GetField('scroll',$instance).GetValue($win)
$bar = $scroll.Template.FindName('PART_VerticalScrollBar',$scroll)
if (!$bar -or $scroll.ScrollableHeight -le 0) {throw 'Expected overflowing task list'}
if (![Windows.SystemParameters]::HighContrast) {
    $bar.ApplyTemplate() | Out-Null
    $track = $bar.Template.FindName('PART_Track',$bar); $thumb = $track.Thumb
    $thumb.ApplyTemplate() | Out-Null
    $pill = $thumb.Template.FindName('pill',$thumb)
    if (!$pill -or $pill.Width -ne 4 -or $bar.ActualWidth -lt 10) {throw 'Scroll thumb or hit target incorrect'}
}
$sort = $type.GetField('sorting',$instance).GetValue($win)
$st = $sort.GetType()
$rows = $type.GetField('rows',$instance).GetValue($win)
$source = $rows.Children[0]
if ($source.Opacity -ne 1) {throw 'Idle row looks selected'}
$st.GetField('source',$instance).SetValue($sort,$source)
if (!$st.GetMethod('BeginLift',$instance).Invoke($sort,@())) {throw 'Missing lifted preview'}
$win.Refresh()
if (![object]::ReferenceEquals($source,$rows.Children[0])) {throw 'Refresh replaced the captured row'}
$st.GetMethod('Track',$instance).Invoke($sort,@([Windows.Point]::new(80,114)))
if ($st.GetField('target',$instance).GetValue($sort) -ne 3 -or $source.Opacity -ge 1) {throw 'No live preview of destination'}
$st.GetMethod('Track',$instance).Invoke($sort,@([Windows.Point]::new(-30,114)))
if ($st.GetField('valid',$instance).GetValue($sort)) {throw 'Outside drop must cancel'}
$st.GetMethod('End',$instance).Invoke($sort,@($false))
if ($sort.DeferRefresh() -or $rows.Children[0].Tag.key -ne 'key1' -or $source.Opacity -ne 1) {throw 'Cancelled move left stale state'}
Write-Output 'Slim thumb, multi-task lift, live insertion, refresh during drag and cancelled drop passed.'

# Exercise the saved result without pointing any preference writes at a user profile.
$files = $app.GetType('OnTheWay.Files')
$dataField = $files.GetField('Data')
$oldData = $dataField.GetValue($null)
$testData = Join-Path ([IO.Path]::GetTempPath()) ('OnTheWay-sort-' + [guid]::NewGuid())
try {
    $dataField.SetValue($null,$testData)
    if ($dataField.GetValue($null) -ne $testData) {throw 'Expected isolated preferences'}
    $d.Floats.Add('codex',$win)
    $source = $rows.Children[0]
    $st.GetField('source',$instance).SetValue($sort,$source)
    $frame.UpdateLayout()
    if (!$st.GetMethod('BeginLift',$instance).Invoke($sort,@())) {throw 'Could not lift for valid drop'}
    $st.GetMethod('Track',$instance).Invoke($sort,@([Windows.Point]::new(80,114)))
    $st.GetMethod('End',$instance).Invoke($sort,@($true))
    $pump = New-Object Windows.Threading.DispatcherFrame
    $limit = New-Object Windows.Threading.DispatcherTimer
    $limit.Interval = [TimeSpan]::FromMilliseconds(700)
    $limit.Add_Tick({$limit.Stop(); $pump.Continue = $false})
    $limit.Start(); [Windows.Threading.Dispatcher]::PushFrame($pump)
    $order = (Get-Content -Raw "$testData/settings.json" | ConvertFrom-Json).order.codex
    if (($order[0..3] -join ',') -ne 'key2,key3,key4,key1' -or $rows.Children[3].Tag.key -ne 'key1') {
        throw 'Committed drop did not persist after its landing animation'
    }
} finally {
    $dataField.SetValue($null,$oldData)
    if (Test-Path -LiteralPath $testData) {Remove-Item -LiteralPath $testData -Recurse -Force}
}
Write-Output 'Dropping after a sibling updates the actual view and isolated saved preferences.'

function Assert-CompanionScroll([double]$height, [bool]$overflow) {
    $frame.Measure([Windows.Size]::new(382,$height))
    $frame.Arrange([Windows.Rect]::new(0,0,382,$height))
    $frame.UpdateLayout()
    $expected = if ($overflow) {'Visible'} else {'Collapsed'}
    if ($bar.Visibility.ToString() -ne $expected -or ($scroll.ScrollableHeight -gt 0) -ne $overflow) {
        throw "At height $height expected $expected, got $($bar.Visibility), scroll range $($scroll.ScrollableHeight), viewport $($scroll.ViewportHeight), body $($body.ActualHeight)"
    }
    if (!$overflow -and ($scroll.VerticalOffset -ne 0 -or [Math]::Abs($body.ActualWidth - $scroll.ViewportWidth) -gt 0.01)) {
        throw 'A fitting list must reset its offset and leave no scrollbar gutter'
    }
}
$rows = $type.GetField('rows',$instance).GetValue($win)
$fitHeight = [int]($frame.ActualHeight - $body.ActualHeight + $rows.DesiredSize.Height)
Assert-CompanionScroll $fitHeight $false
$dpiScale = [Windows.Media.VisualTreeHelper]::GetDpi($body).DpiScaleY
Assert-CompanionScroll ($fitHeight - 0.2 / $dpiScale) $false
Assert-CompanionScroll ($fitHeight - 1) $true
$scroll.ScrollToBottom()
$frame.UpdateLayout()
Assert-CompanionScroll ($fitHeight + 20) $false
Assert-CompanionScroll 230 $true
$scroll.ScrollToBottom()
$frame.UpdateLayout()
$d.State.tasks = @($testRows[0],$testRows[1])
$win.Refresh()
Assert-CompanionScroll 230 $false
$d.State.tasks = $testRows
$win.Refresh()
Assert-CompanionScroll 230 $true
Write-Output 'Companion scrollbar appears only on overflow and releases its gutter after resize or task removal.'

# Narrow panels keep the drawing lane below the label, as on macOS.
$frame.Measure([Windows.Size]::new(245,230))
$frame.Arrange([Windows.Rect]::new(0,0,245,230))
$frame.UpdateLayout()
$first = $rows.Children[0]
$lane = $first.Children | Where-Object { $_.GetType().Name -eq 'ProgressLane' } | Select-Object -First 1
if (!$lane -or [Windows.Controls.Grid]::GetRow($lane) -ne 1 -or $lane.ActualWidth -lt $first.ActualWidth - 2) {
    throw 'Narrow companion should give the Mode its own full-width row'
}
$frame.Measure([Windows.Size]::new(382,230))
$frame.Arrange([Windows.Rect]::new(0,0,382,230))
$frame.UpdateLayout()
$lane = $rows.Children[0].Children | Where-Object { $_.GetType().Name -eq 'ProgressLane' } | Select-Object -First 1
if ([Windows.Controls.Grid]::GetRow($lane) -ne 0 -or [Windows.Controls.Grid]::GetColumn($lane) -ne 1) {
    throw 'Widening the companion should restore the inline Mode'
}
