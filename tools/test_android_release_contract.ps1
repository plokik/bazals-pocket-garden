param([string]$JavaHome = '')

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
. (Join-Path $PSScriptRoot 'android_export_contract.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if ([string]::IsNullOrWhiteSpace($JavaHome)) {
    $JavaHome = Get-ChildItem -LiteralPath (Join-Path $projectRoot '.tooling/jdk') -Directory |
        Select-Object -First 1 -ExpandProperty FullName
}
$java = Join-Path $JavaHome 'bin/java.exe'
$keytool = Join-Path $JavaHome 'bin/keytool.exe'
$jarsigner = Join-Path $JavaHome 'bin/jarsigner.exe'
foreach ($executable in @($java, $keytool, $jarsigner)) {
    if (!(Test-Path -LiteralPath $executable)) { throw "Required JDK tool is missing: $executable" }
}
$fixtureRoot = Join-Path $projectRoot ('.godot/android-release-contract-tests/' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmssZ') + '-' + [Guid]::NewGuid().ToString('N'))
[System.IO.Directory]::CreateDirectory($fixtureRoot) | Out-Null
$verifier = Join-Path $PSScriptRoot 'java/VerifyAndroidBundle.java'
$sourceHash = (Get-FileHash -LiteralPath $verifier -Algorithm SHA256).Hash.ToLowerInvariant()
$contractHash = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'android_export_contract.ps1') -Algorithm SHA256).Hash.ToLowerInvariant()
$exportHash = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'export_android_release_aab.ps1') -Algorithm SHA256).Hash.ToLowerInvariant()
$results = @()

function Invoke-FixtureTool {
    param([string]$Executable, [string[]]$Arguments, [string]$LogName)
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $Executable @Arguments 2>&1)
        $nativeExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    [System.IO.File]::WriteAllLines((Join-Path $fixtureRoot $LogName), [string[]]$output, [System.Text.UTF8Encoding]::new($false))
    if ($nativeExit -ne 0) { throw "Fixture tool failed: $LogName (exit $nativeExit)" }
}

function Write-ZipText {
    param([System.IO.Compression.ZipArchive]$Zip, [string]$Name, [string]$Text)
    $entry = $Zip.CreateEntry($Name)
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $stream = $entry.Open()
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
}

function Edit-FixtureArchive {
    param([string]$Path, [scriptblock]$Edit)
    $archive = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Update)
    try { & $Edit $archive } finally { $archive.Dispose() }
}

# These unrelated throwaway keys exist only under the ignored .godot fixture
# directory. Neither the production upload key nor the shared debug key is used.
$previousFixturePassword = $env:BAZAL_AAB_FIXTURE_PASSWORD
try {
    $env:BAZAL_AAB_FIXTURE_PASSWORD = [Guid]::NewGuid().ToString('N')
    foreach ($identity in @('expected', 'other')) {
        $store = Join-Path $fixtureRoot ($identity + '.p12')
        Invoke-FixtureTool -Executable $keytool -LogName ($identity + '-keygen.log') -Arguments @(
            '-genkeypair', '-keystore', $store, '-storetype', 'PKCS12',
            '-storepass:env', 'BAZAL_AAB_FIXTURE_PASSWORD', '-keypass:env', 'BAZAL_AAB_FIXTURE_PASSWORD',
            '-alias', $identity, '-dname', "CN=Local $identity AAB Fixture,OU=Test Only,O=Not a Publisher",
            '-keyalg', 'RSA', '-keysize', '2048', '-validity', '10', '-noprompt'
        )
        Invoke-FixtureTool -Executable $keytool -LogName ($identity + '-certificate.log') -Arguments @(
            '-exportcert', '-keystore', $store, '-storepass:env', 'BAZAL_AAB_FIXTURE_PASSWORD',
            '-alias', $identity, '-file', (Join-Path $fixtureRoot ($identity + '.der'))
        )
    }
    $expectedSigner = (Get-FileHash -LiteralPath (Join-Path $fixtureRoot 'expected.der') -Algorithm SHA256).Hash
    $unsigned = Join-Path $fixtureRoot 'unsigned.aab'
    $zip = [System.IO.Compression.ZipFile]::Open($unsigned, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        Write-ZipText -Zip $zip -Name 'BundleConfig.pb' -Text 'Small synthetic bundle config'
        Write-ZipText -Zip $zip -Name 'base/assets/probe.txt' -Text 'Original signed payload'
    } finally { $zip.Dispose() }

    foreach ($identity in @('expected', 'other')) {
        $name = if ($identity -eq 'expected') { 'valid' } else { 'wrong-signer' }
        $path = Join-Path $fixtureRoot ($name + '.aab')
        Copy-Item -LiteralPath $unsigned -Destination $path
        Invoke-FixtureTool -Executable $jarsigner -LogName ($name + '-sign.log') -Arguments @(
            '-keystore', (Join-Path $fixtureRoot ($identity + '.p12')),
            '-storepass:env', 'BAZAL_AAB_FIXTURE_PASSWORD', '-sigfile', $identity.ToUpperInvariant(), $path, $identity
        )
    }
    $valid = Join-Path $fixtureRoot 'valid.aab'
    foreach ($name in @('tampered', 'unsigned-added', 'unsigned-metadata', 'multiple-signers', 'duplicate-entry', 'metadata-only')) {
        Copy-Item -LiteralPath $valid -Destination (Join-Path $fixtureRoot ($name + '.aab'))
    }
    Edit-FixtureArchive -Path (Join-Path $fixtureRoot 'tampered.aab') -Edit {
        param($archive)
        $archive.GetEntry('base/assets/probe.txt').Delete()
        Write-ZipText -Zip $archive -Name 'base/assets/probe.txt' -Text 'Changed after signing'
    }
    Edit-FixtureArchive -Path (Join-Path $fixtureRoot 'unsigned-added.aab') -Edit {
        param($archive)
        Write-ZipText -Zip $archive -Name 'base/assets/extra.txt' -Text 'Added after signing'
    }
    Edit-FixtureArchive -Path (Join-Path $fixtureRoot 'unsigned-metadata.aab') -Edit {
        param($archive)
        Write-ZipText -Zip $archive -Name 'META-INF/extra.txt' -Text 'Not signature bookkeeping'
    }
    Edit-FixtureArchive -Path (Join-Path $fixtureRoot 'duplicate-entry.aab') -Edit {
        param($archive)
        Write-ZipText -Zip $archive -Name 'base/assets/probe.txt' -Text 'Duplicate entry'
    }
    Edit-FixtureArchive -Path (Join-Path $fixtureRoot 'metadata-only.aab') -Edit {
        param($archive)
        $archive.GetEntry('BundleConfig.pb').Delete()
        $archive.GetEntry('base/assets/probe.txt').Delete()
    }
    Invoke-FixtureTool -Executable $jarsigner -LogName 'multiple-signers-sign.log' -Arguments @(
        '-keystore', (Join-Path $fixtureRoot 'other.p12'), '-storepass:env', 'BAZAL_AAB_FIXTURE_PASSWORD',
        '-sigfile', 'OTHER', (Join-Path $fixtureRoot 'multiple-signers.aab'), 'other'
    )
} finally {
    $env:BAZAL_AAB_FIXTURE_PASSWORD = $previousFixturePassword
}

$signatureCases = @(
    @{ Name = 'valid'; ExpectedError = '' },
    @{ Name = 'unsigned'; ExpectedError = 'Unsigned payload entry' },
    @{ Name = 'wrong-signer'; ExpectedError = 'Unexpected payload signer' },
    @{ Name = 'tampered'; ExpectedError = 'digest error' },
    @{ Name = 'unsigned-added'; ExpectedError = 'Unsigned payload entry' },
    @{ Name = 'unsigned-metadata'; ExpectedError = 'Unsigned payload entry: META-INF/extra.txt' },
    @{ Name = 'multiple-signers'; ExpectedError = 'Unexpected number of payload signers' },
    @{ Name = 'duplicate-entry'; ExpectedError = 'Duplicate archive entry' },
    @{ Name = 'metadata-only'; ExpectedError = 'no signed payload entries' }
)
foreach ($case in $signatureCases) {
    $path = Join-Path $fixtureRoot ($case.Name + '.aab')
    $log = Join-Path $fixtureRoot ($case.Name + '-verify.log')
    $failure = ''
    try {
        Assert-AndroidAabSignatureContract -ArchivePath $path -JavaPath $java -VerifierSourcePath $verifier `
            -ExpectedSignerSha256 $expectedSigner -LogPath $log | Out-Null
    } catch { $failure = $_.Exception.Message }
    $text = Get-Content -LiteralPath $log -Raw
    if ($case.ExpectedError) {
        if (!$failure -or $text -notlike ('*' + $case.ExpectedError + '*')) {
            throw "Signature case $($case.Name) did not reject its expected failure: $failure / $text"
        }
    } elseif ($failure) { throw $failure }
    $results += [ordered]@{
        case = 'signature-' + $case.Name; status = 'PASSED'; rejected = [bool]$case.ExpectedError
        archive_sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    Write-Output "PASS signature-$($case.Name)"
}

$permissions = @('POST_NOTIFICATIONS', 'VIBRATE', 'RECEIVE_BOOT_COMPLETED', 'INTERNET', 'ACCESS_NETWORK_STATE', 'WAKE_LOCK', 'FOREGROUND_SERVICE') |
    ForEach-Object { '<uses-permission android:name="android.permission.' + $_ + '" />' }
$permissions += '<uses-permission android:name="com.howtogrow.game.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" />'
$manifestCases = @(
    @{ Name='release-omitted'; Preset='Android Release AAB'; Flags=''; Reject=$false },
    @{ Name='release-false'; Preset='Android Release AAB'; Flags='android:debuggable="false" android:testOnly="false"'; Reject=$false },
    @{ Name='release-zero'; Preset='Android Release AAB'; Flags='android:debuggable="0" android:testOnly="0"'; Reject=$false },
    @{ Name='release-debuggable'; Preset='Android Release AAB'; Flags='android:debuggable="true"'; Reject=$true },
    @{ Name='release-test-only'; Preset='Android Release AAB'; Flags='android:testOnly="true"'; Reject=$true },
    @{ Name='release-debuggable-one'; Preset='Android Release AAB'; Flags='android:debuggable="1"'; Reject=$true },
    @{ Name='release-test-only-one'; Preset='Android Release AAB'; Flags='android:testOnly="1"'; Reject=$true },
    @{ Name='release-unresolved'; Preset='Android Release AAB'; Flags='android:debuggable="@bool/debug_flag"'; Reject=$true },
    @{ Name='release-prefix-alias'; Preset='Android Release AAB'; Flags='a:debuggable="true"'; Reject=$true },
    @{ Name='apk-debug-preserved'; Preset='Android'; Flags='android:debuggable="true" android:testOnly="true"'; Reject=$false },
    @{ Name='emulator-debug-preserved'; Preset='Android Emulator x86_64'; Flags='android:debuggable="true" android:testOnly="true"'; Reject=$false }
)
foreach ($case in $manifestCases) {
    $contract = [pscustomobject]@{ Name=$case.Preset; PackageName='com.howtogrow.game'; VersionCode=78; VersionName='0.71.0-rc61'; MinSdk=24; TargetSdk=36 }
    $manifest = @"
<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:a="http://schemas.android.com/apk/res/android" package="com.howtogrow.game" android:versionCode="78" android:versionName="0.71.0-rc61">
  <uses-sdk android:minSdkVersion="24" android:targetSdkVersion="36" />
  $($permissions -join "`n  ")
  <application android:allowBackup="false" android:isGame="true" android:enableOnBackInvokedCallback="false" android:appCategory="game" $($case.Flags)>
    <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-3940256099942544~3347511713" />
    <meta-data android:name="com.howtogrow.ads.MODE" android:value="test" />
    <meta-data android:name="com.howtogrow.ads.REWARDED_UNIT_ID" android:value="ca-app-pub-3940256099942544/5224354917" />
    <activity android:name=".GodotApp" android:screenOrientation="portrait" />
    <receiver android:name="com.howtogrow.notifications.CareNotificationReceiver" />
    <receiver android:name="com.howtogrow.notifications.CareBootReceiver" />
  </application>
</manifest>
"@
    $failure = ''
    try {
        if ($case.Preset -ceq 'Android Release AAB') {
            $ads = Resolve-AndroidAdsConfiguration -BuildType Release -Mode test
            Assert-AndroidMergedManifestContract -ManifestText $manifest -PresetContract $contract -AdsConfiguration $ads
        } else {
            Assert-AndroidMergedManifestContract -ManifestText $manifest -PresetContract $contract
        }
    }
    catch { $failure = $_.Exception.Message }
    if ($case.Reject) {
        if ($failure -notlike 'Release Android manifest must disable android:*') { throw "Manifest case $($case.Name) was not rejected correctly: $failure" }
    } elseif ($failure) { throw "Manifest case $($case.Name) failed: $failure" }
    [System.IO.File]::WriteAllText((Join-Path $fixtureRoot ($case.Name + '.xml')), $manifest, [System.Text.UTF8Encoding]::new($false))
    $results += [ordered]@{ case='manifest-' + $case.Name; status='PASSED'; rejected=$case.Reject }
    Write-Output "PASS manifest-$($case.Name)"
}

if ((Get-FileHash -LiteralPath $verifier -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sourceHash -or
    (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'android_export_contract.ps1') -Algorithm SHA256).Hash.ToLowerInvariant() -ne $contractHash -or
    (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'export_android_release_aab.ps1') -Algorithm SHA256).Hash.ToLowerInvariant() -ne $exportHash) {
    throw 'Release verification sources changed during testing; rerun for a stable source receipt.'
}
$receipt = [ordered]@{
    status='PASSED'; scope='Synthetic local JAR/AAB signature and merged-manifest fixtures, not a production build or readiness approval'
    verifier_sha256=$sourceHash; contract_sha256=$contractHash; exporter_sha256=$exportHash
    fixture_signer_sha256=$expectedSigner.ToLowerInvariant(); production_key_used=$false
    cases=$results
}
$receipt | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $fixtureRoot 'receipt.json') -Encoding UTF8
Write-Output "ANDROID_RELEASE_CONTRACT_TESTS=$($results.Count) FAILURES=0"
Write-Output "ANDROID_RELEASE_CONTRACT_EVIDENCE=$fixtureRoot"
