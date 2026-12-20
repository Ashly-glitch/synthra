# Installs the finished app the way a person would, opens it, and takes a picture of the screen.
$ErrorActionPreference = 'Stop'
$exe = 'dist\Synthra-windows.exe'
$p = Start-Process $exe -ArgumentList '/S' -PassThru
if (-not $p.WaitForExit(90000)) { throw 'The installer did not finish' }
$app = "$env:LOCALAPPDATA\Programs\synthra\Synthra.exe"
if (-not (Test-Path $app)) { throw "Synthra was not installed at $app" }
$lnk = @("$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Synthra.lnk", "$([Environment]::GetFolderPath('Desktop'))\Synthra.lnk")
foreach ($l in $lnk) { if (-not (Test-Path $l)) { throw "Missing shortcut $l" } }
(New-Object -ComObject Shell.Application).MinimizeAll()
Start-Process $app
Start-Sleep 15
$w = Get-Process Synthra -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $w) { throw 'Synthra did not open a window' }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$s = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$b = New-Object System.Drawing.Bitmap $s.Width, $s.Height
[System.Drawing.Graphics]::FromImage($b).CopyFromScreen(0, 0, 0, 0, $b.Size)
$small = New-Object System.Drawing.Bitmap $b, 640, ([int](640 * $s.Height / $s.Width))
$small.Save("$PWD\screen.jpg", [System.Drawing.Imaging.ImageFormat]::Jpeg)
Get-Process Synthra | Stop-Process -Force
Start-Sleep 2
$mb = [math]::Round((Get-Item $exe).Length / 1MB)
"PASS installed, shortcuts made, window '$($w.MainWindowTitle)' opened, installer is $mb MB" | Tee-Object install-results.txt
