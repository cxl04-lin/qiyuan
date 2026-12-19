# Is the point (X,Y) of a phone screenshot on the red emergency-call button of the Yian app? (1260x2720 screenshot pixels)
# Prints SOS when at least 2 of the 9 sample points around (X,Y) have the button's red; prints OK otherwise.
# Prints ERR (exit code 1) when the screenshot cannot be read, so that the caller can refuse to tap instead of tapping blind.
# Used by ui.sh / phone.sh so that a mis-aimed tap on the tab bar cannot fire an emergency call (no confirm dialog there).
# Sampled on a Mate 60 Pro screenshot: button red is about (250, 85, 75); neighbour tabs are dark blue (28, 43, 82);
# the "save" button of full-screen pages, which sits in the same place, is grey-blue (96, 107, 135) with white text.
# NOTE: keep this file ASCII-only. Windows PowerShell 5.1 reads BOM-less UTF-8 as GBK, and a non-ASCII comment can swallow the newline after it.
param([int]$X, [int]$Y, [string]$Path)
Add-Type -AssemblyName System.Drawing
if (-not (Test-Path -LiteralPath $Path)) { Write-Output 'ERR'; exit 1 }
try { $bmp = New-Object System.Drawing.Bitmap $Path } catch { Write-Output 'ERR'; exit 1 }
$hits = 0
foreach ($o in @(@(0,0),@(60,0),@(-60,0),@(0,60),@(0,-60),@(45,45),@(-45,45),@(45,-45),@(-45,-45))) {
  $x = $X + $o[0]; $y = $Y + $o[1]
  if ($x -lt 0 -or $y -lt 0 -or $x -ge $bmp.Width -or $y -ge $bmp.Height) { continue }
  try { $c = $bmp.GetPixel($x, $y) } catch { $bmp.Dispose(); Write-Output 'ERR'; exit 1 }
  if ($c.R -gt 215 -and $c.G -lt 130 -and $c.B -lt 130 -and ($c.R - $c.G) -gt 100) { $hits++ }
}
$bmp.Dispose()
if ($hits -ge 2) { Write-Output 'SOS' } else { Write-Output 'OK' }
