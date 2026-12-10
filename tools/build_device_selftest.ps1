param(
    [string]$GodotPath = 'R:\_projekty\Godot_v4.7-stable_win64.exe',
    [ValidateSet('screenshots','performance','render')][string]$Mode = 'screenshots'
)
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$variant = switch ($Mode) {
    'screenshots' { @{ Folder='device-selftest-20261101'; Package='com.howtogrow.deviceaudit'; Name='Bazal QA'; Artifact='bazals-pocket-garden-device-qa-20261101-arm64.apk' } }
    'performance' { @{ Folder='device-selftest-performance-20261101'; Package='com.howtogrow.deviceperformance'; Name='Bazal QA Performance'; Artifact='bazals-pocket-garden-device-performance-20261101-arm64.apk' } }
    'render' { @{ Folder='device-selftest-render-20261101'; Package='com.howtogrow.devicerender'; Name='Bazal QA Render'; Artifact='bazals-pocket-garden-device-render-20261101-arm64.apk' } }
}
$variantFolder = $variant.Folder
$packageName = $variant.Package
$appName = $variant.Name
$artifactName = $variant.Artifact
$qaRoot = Join-Path $projectRoot ('.godot\' + $variantFolder)
$mirror = Join-Path $qaRoot 'project'
$helper = Join-Path $projectRoot 'tools\prepare_device_selftest.py'
$prepareArgs = @($helper, '--source', $projectRoot, '--output', $mirror, '--mode', $Mode)
if (Test-Path -LiteralPath (Join-Path $mirror '.qa-mirror.json')) { $prepareArgs += '--sync-only' }
& python @prepareArgs
if ($LASTEXITCODE -ne 0) { throw 'QA mirror preparation failed' }
$manifest = Get-Content -LiteralPath (Join-Path $qaRoot 'mirror-manifest.json') -Raw | ConvertFrom-Json
if (-not $manifest.harness_present -or $manifest.package -ne $packageName -or $manifest.mode -ne $Mode) { throw 'QA marker/package/mode missing' }
foreach ($property in $manifest.source_hashes.PSObject.Properties) {
    if ($property.Name -in @('project.godot','export_presets.cfg')) { continue }
    $copy = Join-Path $mirror $property.Name
    if (-not (Test-Path -LiteralPath $copy) -or (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash.ToLowerInvariant() -ne $property.Value) {
        throw "QA mirror stale: $($property.Name); refresh the isolated copy"
    }
}
$toolRoot = Join-Path $projectRoot '.tooling'
$javaRoot = Get-ChildItem -LiteralPath (Join-Path $toolRoot 'jdk') -Directory | Select-Object -First 1 -ExpandProperty FullName
$sdk = Join-Path $toolRoot 'android-sdk'
$buildTools = Get-ChildItem -LiteralPath (Join-Path $sdk 'build-tools') -Directory | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
$aapt = Join-Path $buildTools.FullName 'aapt.exe'
$signer = Join-Path $buildTools.FullName 'apksigner.bat'
$apk = Join-Path $projectRoot ('builds\android\' + $artifactName)
if (Test-Path -LiteralPath $apk) { throw 'QA artifact already exists; refusing silent replacement' }
$log = Join-Path $qaRoot 'android-export.log'
$appData = Join-Path $qaRoot 'export-appdata'
$keys = Join-Path $appData 'Godot\keystores'
New-Item -ItemType Directory -Path $keys -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $toolRoot 'debug-signing\debug.keystore') -Destination (Join-Path $keys 'debug.keystore')
$names = @('APPDATA','JAVA_HOME','ANDROID_HOME','ANDROID_SDK_ROOT','GRADLE_USER_HOME','PATH')
$previous = @{}
foreach ($name in $names) { $previous[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
try {
    $env:APPDATA = $appData
    $env:JAVA_HOME = $javaRoot
    $env:ANDROID_HOME = $sdk
    $env:ANDROID_SDK_ROOT = $sdk
    $env:GRADLE_USER_HOME = Join-Path $toolRoot 'gradle-home'
    $env:PATH = "$javaRoot\bin;$env:PATH"
    $process = Start-Process -FilePath $GodotPath -WorkingDirectory $mirror -ArgumentList @(
        '--headless','--path','.', '--export-debug','"Android Device QA"',
        ('"' + $apk + '"'),'--log-file',('"' + $log + '"')
    ) -WindowStyle Hidden -PassThru
    $exportDeadline = [DateTime]::UtcNow.AddMinutes(10)
    while (-not $process.WaitForExit(1000)) {
        if ([DateTime]::UtcNow -gt $exportDeadline) { $process.Kill(); throw 'QA export timeout' }
    }
    if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $apk)) { throw "QA export failed; inspect $log" }
    $signatureLog = Join-Path $qaRoot 'apk-signature.log'
    & $signer verify --verbose --print-certs $apk *> $signatureLog
    if ($LASTEXITCODE -ne 0) { throw 'QA APK signature invalid' }
    $badging = (& $aapt dump badging $apk | Out-String)
    if ($LASTEXITCODE -ne 0 -or -not $badging.StartsWith("package: name='$packageName'")) { throw 'QA package identity invalid' }
    if (-not $badging.Contains("application-label:'$appName'") -or $badging -notmatch "native-code: 'arm64-v8a'") { throw 'QA app label or ABI invalid' }
    $permissions = (& $aapt dump permissions $apk | Out-String)
    if ($LASTEXITCODE -ne 0 -or $permissions -match 'BIND_ACCESSIBILITY_SERVICE|SYSTEM_ALERT_WINDOW|MANAGE_EXTERNAL_STORAGE|WRITE_SECURE_SETTINGS|REQUEST_INSTALL_PACKAGES') { throw 'Unexpected privileged QA permission' }
    $badging | Set-Content -LiteralPath (Join-Path $qaRoot 'apk-badging.txt') -Encoding utf8
    $permissions | Set-Content -LiteralPath (Join-Path $qaRoot 'apk-permissions.txt') -Encoding utf8
    foreach ($property in $manifest.source_hashes.PSObject.Properties) {
        if ((Get-FileHash -LiteralPath (Join-Path $projectRoot $property.Name) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $property.Value) {
            throw "Production source changed during QA build: $($property.Name)"
        }
    }
    [ordered]@{
        status='QA_APK_PREPARED_NOT_DEVICE_TESTED'; mode=$Mode; package=$packageName; name=$appName;
        artifact=$apk; bytes=(Get-Item -LiteralPath $apk).Length; sha256=(Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash.ToLowerInvariant();
        abi='arm64-v8a'; signature_verified=$true; source_files_unchanged=@($manifest.source_hashes.PSObject.Properties).Count;
        harness_sha256=$manifest.harness_sha256; physical_test='NOT_RUN'; production_save_access=$false;
        remote_input_permission=$false; security_settings_changed=$false; report_export='User-selected native Android file picker'
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $qaRoot 'android-artifact.json') -Encoding utf8
    Get-Content -LiteralPath (Join-Path $qaRoot 'android-artifact.json') -Raw
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $previous[$name], 'Process') }
}
