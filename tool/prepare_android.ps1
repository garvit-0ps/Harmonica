# Adjusts the Android project that `flutter create` generates during the build.
$ErrorActionPreference = 'Stop'

$manifest = 'android/app/src/main/AndroidManifest.xml'
$text = Get-Content $manifest -Raw
# The release app needs internet access; the template only grants it to debug builds.
if ($text -notmatch 'android\.permission\.INTERNET') {
  $text = $text -replace '(<manifest[^>]*>)', "`$1`n    <uses-permission android:name=`"android.permission.INTERNET`"/>"
}
$text = $text -replace 'android:label="[^"]*"', 'android:label="Harmonica"'
Set-Content $manifest $text -Encoding utf8

$gradle = Get-ChildItem 'android/app/build.gradle*' | Select-Object -First 1
if ((Get-Content $gradle -Raw) -notmatch 'io\.github\.garvit0ps\.harmonica') { throw 'Wrong application ID' }

# App icon
Add-Type -AssemblyName System.Drawing
$source = [System.Drawing.Image]::FromFile((Resolve-Path 'assets/logo_dark.png').Path)
$sizes = @{ mdpi = 48; hdpi = 72; xhdpi = 96; xxhdpi = 144; xxxhdpi = 192 }
foreach ($density in $sizes.Keys) {
  $size = $sizes[$density]
  $bitmap = New-Object System.Drawing.Bitmap $size, $size
  $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
  $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $graphics.DrawImage($source, 0, 0, $size, $size)
  $bitmap.Save((Join-Path $PWD "android/app/src/main/res/mipmap-$density/ic_launcher.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  $graphics.Dispose()
  $bitmap.Dispose()
}
$source.Dispose()
