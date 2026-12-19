# 裁剪截图的某一块并放大,用来看细节:crop.ps1 <输入jpeg> <x> <y> <w> <h> <放大倍数> <输出png>(坐标是 1260×2720 原图像素)
param([string]$In,[int]$X,[int]$Y,[int]$W,[int]$H,[double]$Scale,[string]$Out)
Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Image]::FromFile($In)
$bmp = New-Object System.Drawing.Bitmap([int]($W*$Scale), [int]($H*$Scale))
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g.DrawImage($src, (New-Object System.Drawing.Rectangle(0,0,$bmp.Width,$bmp.Height)), (New-Object System.Drawing.Rectangle($X,$Y,$W,$H)), [System.Drawing.GraphicsUnit]::Pixel)
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose(); $src.Dispose()
Write-Output $Out
