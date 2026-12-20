# Puts a small test picture into the build results, in pieces (GitHub limits how long each one can be).
param($file)
if (-not (Test-Path $file)) { exit 0 }
$t = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\$file"))
for ($i = 0; $i -lt [math]::Min(10, [math]::Ceiling($t.Length / 4000)); $i++) { "::notice title=$file $i::" + $t.Substring($i * 4000, [math]::Min(4000, $t.Length - $i * 4000)) }
"$file is $($t.Length) characters"
