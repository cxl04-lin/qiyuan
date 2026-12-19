param([string]$Path, [string]$Pts)
# Print R,G,B of the given pixels in a screenshot (real-device pixel coordinates, 1260x2720). Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File zc-pixel.ps1 -Path 'D:\www\com\yian\%P%\shots\x.jpeg' -Pts '630,60,630,160'
Add-Type -AssemblyName System.Drawing
if (-not (Test-Path $Path)) { Write-Output 'ERR: file not found'; exit 1 }
$bmp = [System.Drawing.Bitmap]::FromFile($Path)
$v = $Pts.Split(',')
for ($i = 0; $i -lt $v.Length; $i += 2) {
  $c = $bmp.GetPixel([int]$v[$i], [int]$v[$i + 1])
  Write-Output ('{0},{1}: {2},{3},{4}' -f $v[$i], $v[$i + 1], $c.R, $c.G, $c.B)
}
$bmp.Dispose()
