# Tell which screen a phone screenshot shows, so that nobody taps while someone else is using an app.
# Usage (Git Bash): YA_IMG='<Windows path of jpeg>' powershell -NoProfile -ExecutionPolicy Bypass -File screencheck.ps1
# Prints one of:
#   PANEL    card preview bottom sheet is open (blue "add to desktop" button visible)
#   (the long-press menu is deliberately not detected: the wallpaper has dark areas too, it gave false positives)
#   CARDPAGE launcher, with the Yian card + icon on this page
#   HOME     launcher, some other page
#   OTHER    anything else (an app in the foreground, dimmed transition, ...)
# NOTE: keep this file ASCII-only. Windows PowerShell 5.1 reads BOM-less UTF-8 as GBK, and a Chinese comment can swallow the newline after it.
Add-Type -AssemblyName System.Drawing
$bmp = New-Object System.Drawing.Bitmap $env:YA_IMG
function Px([int]$x,[int]$y) { $c = $bmp.GetPixel($x,$y); return @( $c.R, $c.G, $c.B ) }
function IsGreen($p) { return ($p[1] -gt 150 -and ($p[1] - $p[0]) -gt 60 -and ($p[1] - $p[2]) -gt 40) }
function IsBlue($p)  { return ($p[2] -gt 170 -and ($p[2] - $p[0]) -gt 60 -and ($p[2] - $p[1]) -gt 25) }
function IsDarkGray($p) { $m = [Math]::Max($p[0], [Math]::Max($p[1], $p[2])); $n = [Math]::Min($p[0], [Math]::Min($p[1], $p[2])); return ($m -lt 120 -and ($m - $n) -lt 30) }
function Count($fn, $pts) { $k = 0; foreach ($pt in $pts) { if (& $fn (Px $pt[0] $pt[1])) { $k++ } }; return $k }
# All coords are in 1260x2720 screenshot pixels.
# Panel: the blue "add to desktop" button above the gesture bar.
if ((Count ${function:IsBlue} @(@(300,2566),@(646,2566),@(900,2566))) -eq 3) { Write-Output 'PANEL'; $bmp.Dispose(); exit 0 }
# Menu: dark translucent block to the lower right of the icon.
# Menu: dark translucent block to the lower right of the icon, AND white glyphs where the 'card' menu item's text is.
$dark = Count ${function:IsDarkGray} @(@(650,1222),@(650,1350),@(650,1500))
$white = 0; for ($yy = 1200; $yy -le 1245; $yy += 4) { for ($xx = 230; $xx -le 345; $xx += 3) { $c = $bmp.GetPixel($xx,$yy); $lo = [Math]::Min($c.R,[Math]::Min($c.G,$c.B)); $hi = [Math]::Max($c.R,[Math]::Max($c.G,$c.B)); if ($lo -gt 215 -and ($hi - $lo) -lt 25) { $white++ } } }
if ($false -and ($dark -eq 3 -and $white -ge 25)) { Write-Output 'MENU'; $bmp.Dispose(); exit 0 }
# Dock: green phone icon. 3+ of 4 green sample points => launcher.
if ((Count ${function:IsGreen} @(@(110,2500),@(110,2540),@(250,2500),@(250,2540))) -lt 3) { Write-Output 'OTHER'; $bmp.Dispose(); exit 0 }
# Yian page: blue buddy avatar at the top-left of the card, blue app icon below it.
$buddy = Count ${function:IsBlue} @(@(150,330),@(212,330),@(150,385))
$icon = Count ${function:IsBlue} @(@(110,940),@(110,1070),@(250,940),@(250,1070))
if ($buddy -ge 2 -and $icon -ge 3) { Write-Output 'CARDPAGE' } else { Write-Output 'HOME' }
$bmp.Dispose()
