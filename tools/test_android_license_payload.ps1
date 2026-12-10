param()
$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
. (Join-Path $PSScriptRoot 'android_export_contract.ps1')
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression
$fixtureRoot = Join-Path $projectRoot ('.godot\license-payload-tests\' + [Guid]::NewGuid().ToString('N'))
[System.IO.Directory]::CreateDirectory($fixtureRoot) | Out-Null
$licensePaths = @(Get-AndroidLicenseSourcePaths -ProjectRoot $projectRoot)
foreach ($case in @('apk-valid', 'aab-valid', 'missing-font', 'changed-text', 'missing-catalog', 'changed-catalog', 'missing-android-notice')) {
    $format = if ($case -eq 'aab-valid') { 'AAB' } else { 'APK' }
    $prefix = if ($format -eq 'AAB') { 'base/assets/' } else { 'assets/' }
    $path = Join-Path $fixtureRoot ($case + '.zip')
    $zip = [System.IO.Compression.ZipFile]::Open($path, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($relativePath in $licensePaths) {
            if ($case -eq 'missing-font' -and $relativePath -like '*OFL*') { continue }
            if ($case -eq 'missing-catalog' -and $relativePath -like '*.json') { continue }
            if ($case -eq 'missing-android-notice' -and $relativePath -like '*APACHE-2.0.txt') { continue }
            $entry = $zip.CreateEntry($prefix + $relativePath)
            $stream = $entry.Open()
            try {
                $bytes = [System.IO.File]::ReadAllBytes((Join-Path $projectRoot $relativePath))
                if ($case -eq 'changed-text' -and $relativePath -like '*GODOT-LICENSE*') {
                    $bytes[0] = $bytes[0] -bxor 1
                }
                if ($case -eq 'changed-catalog' -and $relativePath -like '*.json') { $bytes[0] = $bytes[0] -bxor 1 }
                $stream.Write($bytes, 0, $bytes.Length)
            } finally { $stream.Dispose() }
        }
    } finally { $zip.Dispose() }
    $failure = ''
    try {
        Assert-AndroidLicensePayloadContract -ArchivePath $path -ProjectRoot $projectRoot -Format $format
    } catch { $failure = $_.Exception.Message }
    switch ($case) {
        'missing-font' { if ($failure -notlike '*missing a required license text*OFL-Poppins.txt') { throw "Missing font notice was not rejected correctly: $failure" } }
        'changed-text' { if ($failure -notlike '*does not match the source*GODOT-LICENSE.txt') { throw "Changed license text was not rejected correctly: $failure" } }
        'missing-catalog' { if ($failure -notlike '*missing a required license text*third_party_notices.json') { throw "Missing catalog was not rejected correctly: $failure" } }
        'changed-catalog' { if ($failure -notlike '*does not match the source*third_party_notices.json') { throw "Changed catalog was not rejected correctly: $failure" } }
        'missing-android-notice' { if ($failure -notlike '*missing a required license text*APACHE-2.0.txt') { throw "Missing Android license was not rejected correctly: $failure" } }
        default { if ($failure) { throw $failure } }
    }
}
Write-Output 'ANDROID_LICENSE_PAYLOAD_TESTS=7 FAILURES=0'
Write-Output "ANDROID_LICENSE_PAYLOAD_EVIDENCE=$fixtureRoot"
