param([Parameter(Mandatory)][string]$Executable)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore,PresentationFramework,WindowsBase
$app = [Reflection.Assembly]::LoadFrom((Resolve-Path $Executable).Path)
$root = Split-Path $app.Location
# The PowerShell test host has a different base directory than the installed executable.
$app.GetType('OnTheWay.Files').GetField('Root').SetValue($null, $root)
$laneType = $app.GetType('OnTheWay.ProgressLane')
$draw = $laneType.GetMethod('DrawFrame', [Reflection.BindingFlags]'Instance,NonPublic')
$row = New-Object OnTheWay.TaskRow
$row.status = 'running'
$lanes = @{}
foreach ($file in Get-ChildItem "$root/skins/builtin/*.json") {
    $spec = Get-Content $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    $skin = New-Object OnTheWay.Skin
    foreach ($prop in $spec.psobject.Properties) { $skin.($prop.Name) = $prop.Value }
    $lanes[$skin.renderer] = $laneType.GetConstructors()[0].Invoke([object[]]@($row.psobject.BaseObject,$skin.psobject.BaseObject,0.0,0.0,$true))
}

function Render-Frame($lane, [double]$fraction, [double]$time, [bool]$moving, [bool]$advancing, [int]$width = 220) {
    $visual = New-Object Windows.Media.DrawingVisual
    $context = $visual.RenderOpen()
    try { [void]$draw.Invoke($lane, @($context.psobject.BaseObject,[double]$width,$fraction,$time,$moving,$advancing)) }
    finally { $context.Close() }
    $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new($width,[int]$lane.Height,96,96,[Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    return $bitmap
}

function Get-PixelHash($bitmap) {
    $stride = 4 * $bitmap.PixelWidth
    $pixels = [byte[]]::new($stride * $bitmap.PixelHeight)
    $bitmap.CopyPixels($pixels,$stride,0)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToBase64String($sha.ComputeHash($pixels)) } finally { $sha.Dispose() }
}

foreach ($id in 'classic','pacman','dj','flow','milkfrog','dna','ecg') {
    $lane = $lanes[$id]
    $empty = Get-PixelHash (Render-Frame $lane 0 .22 $true $true)
    $middle = Get-PixelHash (Render-Frame $lane .62 .22 $true $true)
    $full = Get-PixelHash (Render-Frame $lane 1 .22 $true $true)
    if (@($empty,$middle,$full | Select-Object -Unique).Count -ne 3) { throw "$id lost progress extent" }
    $later = Get-PixelHash (Render-Frame $lane 1 .81 $true $true)
    if (($full -eq $later) -ne ($id -eq 'milkfrog')) { throw "$id wrong completion motion" }
    $still = Get-PixelHash (Render-Frame $lane .62 .22 $false $false)
    if ($still -ne (Get-PixelHash (Render-Frame $lane .62 .81 $false $false))) { throw "$id ignores reduced motion" }
    if ($middle -eq (Get-PixelHash (Render-Frame $lane .62 .81 $true $true))) { throw "$id has no running animation" }
    $null = Render-Frame $lane 1 .22 $true $true 6
    Write-Output "$id OK"
}
