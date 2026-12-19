# 量截图最下面一段:沿某一列从下往上,把颜色分成一段一段打印出来(用来量底栏胶囊 / 手势条离屏幕底边多远)
# 用法: powershell -NoProfile -ExecutionPolicy Bypass -File zc-measure-bar.ps1 <jpeg> [列 x,默认 630] [从哪一行开始,默认 2250]
param([string]$In,[int]$X = 630,[int]$Y0 = 2250)
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap($In)
$w = $bmp.Width; $h = $bmp.Height
Write-Output "size ${w}x${h}, column x=$X"
$prev = ''; $start = $Y0
function Name($c) {
    $r = $c.R; $g = $c.G; $b = $c.B
    if ($r -ge 246 -and $g -ge 246 -and $b -ge 246) { return 'white' }
    if ($r -ge 228 -and $g -ge 228 -and $b -ge 228) { return 'near-white' }
    if ($r -ge 200 -and $g -ge 200 -and $b -ge 200) { return 'light-grey' }
    if ($r -lt 90 -and $g -lt 90 -and $b -lt 90) { return 'dark' }
    return "rgb($r,$g,$b)"
}
for ($y = $Y0; $y -lt $h; $y++) {
    $n = Name ($bmp.GetPixel($X, $y))
    if ($n -ne $prev) {
        if ($prev -ne '') { Write-Output ("{0,5}-{1,5}  {2}" -f $start, ($y - 1), $prev) }
        $prev = $n; $start = $y
    }
}
Write-Output ("{0,5}-{1,5}  {2}" -f $start, ($h - 1), $prev)
$bmp.Dispose()
