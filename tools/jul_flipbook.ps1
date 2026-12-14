<#
Makes media/jul.tga from a GIF: every frame of it in rows, for the Christmas picture in the
guild window (UI.lua, "Christmas"). Prints the numbers for UI.lua's XMAS table.

  powershell -ExecutionPolicy Bypass -File tools/jul_flipbook.ps1 -Gif <file.gif>
     [-Size 256] [-SheetWidth 2048] [-MaxFrames 64] [-Preview <folder>]

Size is a frame's width in the sheet; its height follows the GIF's. MaxFrames keeps every n-th
frame when the GIF has more (each kept frame then lasts as long as the ones it stands for).
The TGA is written as the other textures in media/: uncompressed, 32 bits, rows from the bottom.
Preview writes each frame there as a PNG, to look at.
#>
param(
    [Parameter(Mandatory = $true)][string]$Gif,
    [int]$Size = 256,
    [int]$SheetWidth = 2048,
    [int]$MaxFrames = 64,
    [string]$Out = '',
    [string]$Preview = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Out) { $Out = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) '..\Nerdelandslaget_Riket\media\jul.tga' }
Add-Type -AssemblyName System.Drawing
# numbers as Lua writes them (a Norwegian Windows would print 0,23)
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

function NextPow2([int]$n) { $p = 1; while ($p -lt $n) { $p *= 2 }; return $p }

$img = [System.Drawing.Image]::FromFile((Resolve-Path -LiteralPath $Gif).Path)
$dim = [System.Drawing.Imaging.FrameDimension]::Time
$count = 1
try { $count = $img.GetFrameCount($dim) } catch { $count = 1 }

# Each frame's delay in seconds (the GIF's 1/100 s; 0 or missing counts as 0.1 s, as browsers do).
$delays = @()
$prop = $null
try { $prop = $img.GetPropertyItem(0x5100) } catch { $prop = $null }
for ($i = 0; $i -lt $count; $i++) {
    $d = 0
    if ($prop -and $prop.Value.Length -ge ($i + 1) * 4) { $d = [BitConverter]::ToInt32($prop.Value, $i * 4) }
    if ($d -le 1) { $d = 10 }
    $delays += $d / 100.0
}

$step = [Math]::Max(1, [Math]::Ceiling($count / $MaxFrames))
$keep = @()
for ($i = 0; $i -lt $count; $i += $step) { $keep += $i }

$frameW = $Size
$frameH = [int][Math]::Round($Size * $img.Height / $img.Width)
$cols = [Math]::Floor($SheetWidth / $frameW)
$rows = [Math]::Ceiling($keep.Count / $cols)
$sheetW = NextPow2 ($cols * $frameW)
$sheetH = NextPow2 ($rows * $frameH)

$sheet = New-Object System.Drawing.Bitmap($sheetW, $sheetH, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($sheet)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
$attrs = New-Object System.Drawing.Imaging.ImageAttributes
$attrs.SetWrapMode([System.Drawing.Drawing2D.WrapMode]::TileFlipXY)   # no dark seams at the edges

$kept = @()
for ($k = 0; $k -lt $keep.Count; $k++) {
    $i = $keep[$k]
    if ($count -gt 1) { [void]$img.SelectActiveFrame($dim, $i) }
    # the frame as the GIF shows it, copied out before scaling
    $full = New-Object System.Drawing.Bitmap($img.Width, $img.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $fg = [System.Drawing.Graphics]::FromImage($full)
    $fg.DrawImage($img, 0, 0, $img.Width, $img.Height)
    $fg.Dispose()
    $x = ($k % $cols) * $frameW
    $y = [Math]::Floor($k / $cols) * $frameH
    $rect = New-Object System.Drawing.Rectangle($x, $y, $frameW, $frameH)
    $g.DrawImage($full, $rect, 0, 0, $full.Width, $full.Height, [System.Drawing.GraphicsUnit]::Pixel, $attrs)
    if ($Preview) {
        New-Item -ItemType Directory -Force -Path $Preview | Out-Null
        $full.Save((Join-Path $Preview ('frame{0:D3}.png' -f $k)), [System.Drawing.Imaging.ImageFormat]::Png)
    }
    $full.Dispose()
    $sum = 0.0
    for ($j = $i; $j -lt [Math]::Min($i + $step, $count); $j++) { $sum += $delays[$j] }
    $kept += $sum
}
$g.Dispose()

# TGA: type 2 (true colour, uncompressed), 32 bits, 8 alpha bits, rows from the bottom.
$data = $sheet.LockBits((New-Object System.Drawing.Rectangle(0, 0, $sheetW, $sheetH)),
    [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$stride = $data.Stride
$pixels = New-Object byte[] ($stride * $sheetH)
[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $pixels, 0, $pixels.Length)
$sheet.UnlockBits($data)
$sheet.Dispose()

$fs = [System.IO.File]::Create([System.IO.Path]::GetFullPath($Out))
$w = New-Object System.IO.BinaryWriter($fs)
$w.Write([byte[]](0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0))
$w.Write([uint16]$sheetW)
$w.Write([uint16]$sheetH)
$w.Write([byte[]](32, 8))
for ($row = $sheetH - 1; $row -ge 0; $row--) { $w.Write($pixels, $row * $stride, $sheetW * 4) }   # BGRA already
$w.Write([byte[]](0, 0, 0, 0, 0, 0, 0, 0))
$w.Write([System.Text.Encoding]::ASCII.GetBytes("TRUEVISION-XFILE."))
$w.Write([byte]0)
$w.Close()
$gifW, $gifH = $img.Width, $img.Height
$img.Dispose()

$total = ($kept | Measure-Object -Sum).Sum
$uniform = ($kept | ForEach-Object { [Math]::Round($_, 3) } | Select-Object -Unique).Count -eq 1
Write-Host ("GIF: {0} x {1}, {2} frames, {3:N2} s; kept every {4}." -f $gifW, $gifH, $count, (($delays | Measure-Object -Sum).Sum), $step)
Write-Host ("Wrote {0}: {1} x {2}, {3} frames of {4} x {5} in {6} columns." -f $Out, $sheetW, $sheetH, $keep.Count, $frameW, $frameH, $cols)
Write-Host ("For UI.lua: sheetW = {0}, sheetH = {1}, frameW = {2}, frameH = {3}, cols = {4}, frames = {5}, delay = {6}" -f `
    $sheetW, $sheetH, $frameW, $frameH, $cols, $keep.Count, [Math]::Round($total / $keep.Count, 3))
if (-not $uniform) {
    Write-Host ("Frame delays differ: " + (($kept | ForEach-Object { [Math]::Round($_, 2) }) -join ', '))
}
