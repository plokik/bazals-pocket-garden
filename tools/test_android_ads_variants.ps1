param([string]$ProjectRoot = "R:\_projekty\Bazal's Pocket Garden")
$ErrorActionPreference = 'Stop'
. (Join-Path $ProjectRoot 'tools/android_ads_configuration.ps1')
$runRoot = Join-Path $ProjectRoot ('.godot/ads-variant-tests/' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmssZ'))
if (Test-Path -LiteralPath $runRoot) { throw 'Evidence directory already exists.' }
[System.IO.Directory]::CreateDirectory($runRoot) | Out-Null
$javaHome = Get-ChildItem -LiteralPath (Join-Path $ProjectRoot '.tooling/jdk') -Directory | Select-Object -First 1 -ExpandProperty FullName
$oldEnvironment = @{}
foreach ($name in @('JAVA_HOME','ANDROID_HOME','ANDROID_SDK_ROOT','GRADLE_USER_HOME','BAZAL_RELEASE_ADS_MODE','BAZAL_ADMOB_APP_ID','BAZAL_ADMOB_REWARDED_UNIT_ID')) {
    $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
$results = @()
$sourceFiles = @('android/build/build.gradle','android/build/bazal-ads.gradle','android/build/src/main/AndroidManifest.xml','tools/android_ads_configuration.ps1','tools/test_android_ads_variants.ps1')
$sourceHashes = @{}
foreach ($relative in $sourceFiles) { $sourceHashes[$relative] = (Get-FileHash -LiteralPath (Join-Path $ProjectRoot $relative) -Algorithm SHA256).Hash.ToLowerInvariant() }
try {
    $env:JAVA_HOME = $javaHome
    $env:ANDROID_HOME = Join-Path $ProjectRoot '.tooling/android-sdk'
    $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
    $env:GRADLE_USER_HOME = Join-Path $ProjectRoot '.tooling/gradle-home'
    $buildRoot = Join-Path $ProjectRoot 'android/build'
    Push-Location -LiteralPath $buildRoot
    try {
        # Synthetic production-shaped IDs never leave this offline metadata build.
        $cases = @(
            @{Name='debug-ignores-invalid-release-inputs';Variant='Debug';Mode='invalid';App='invalid"<';Unit='invalid';Reject=$false;Expected='test'},
            @{Name='release-missing-production';Variant='Release';Mode=$null;App=$null;Unit=$null;Reject=$true;Error='Production AdMob App ID is missing or malformed'},
            @{Name='release-explicit-test';Variant='Release';Mode='test';App=$null;Unit=$null;Reject=$false;Expected='test'},
            @{Name='release-synthetic-production';Variant='Release';Mode='production';App='ca-app-pub-1234567890123456~1234567890';Unit='ca-app-pub-1234567890123456/0987654321';Reject=$false;Expected='production'},
            @{Name='release-synthetic-production-cached';Variant='Release';Mode='production';App='ca-app-pub-1234567890123456~1234567890';Unit='ca-app-pub-1234567890123456/0987654321';Reject=$false;Expected='production'},
            @{Name='release-invalid-after-cached-success';Variant='Release';Mode='production';App='bad';Unit='bad';Reject=$true;Error='Production AdMob App ID is missing or malformed'},
            @{Name='debug-final-test-state';Variant='Debug';Mode=$null;App=$null;Unit=$null;Reject=$false;Expected='test'}
        )
        foreach ($case in $cases) {
            $env:BAZAL_RELEASE_ADS_MODE = $case.Mode
            $env:BAZAL_ADMOB_APP_ID = $case.App
            $env:BAZAL_ADMOB_REWARDED_UNIT_ID = $case.Unit
            $taskArguments = @('--offline','--no-daemon','--console=plain','-Pperform_signing=false','-Pexport_package_name=com.howtogrow.game','-Pexport_version_code=78','-Pexport_version_name=0.71.0-rc61',("generateStandard{0}BuildConfig" -f $case.Variant),("processStandard{0}MainManifest" -f $case.Variant))
            $previousPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $output = @(& (Join-Path $buildRoot 'gradlew.bat') @taskArguments 2>&1)
                $nativeExit = $LASTEXITCODE
            } finally { $ErrorActionPreference = $previousPreference }
            $text = $output -join "`n"
            $log = Join-Path $runRoot ($case.Name + '.log')
            [System.IO.File]::WriteAllLines($log, [string[]]$output, [System.Text.UTF8Encoding]::new($false))
            if ($case.Reject) {
                if ($nativeExit -eq 0 -or $text -notmatch [regex]::Escape($case.Error)) { throw "Expected release rejection was not observed: $($case.Name). See $log" }
            } else {
                if ($nativeExit -ne 0) { throw "Gradle variant failed: $($case.Name). See $log" }
                $variantLower = $case.Variant.ToLowerInvariant()
                $buildConfig = Join-Path $buildRoot "build/generated/source/buildConfig/standard/$variantLower/com/godot/game/BuildConfig.java"
                $manifest = Join-Path $buildRoot "build/intermediates/merged_manifest/standard$($case.Variant)/processStandard$($case.Variant)MainManifest/AndroidManifest.xml"
                $configuration = Resolve-AndroidAdsConfiguration -BuildType $case.Variant -Mode $case.Mode -AppId $case.App -RewardedUnitId $case.Unit
                $configText = Get-Content -LiteralPath $buildConfig -Raw
                if ($configText -notmatch ('BAZAL_ADS_MODE = "' + $configuration.Mode + '"') -or $configText -notmatch ('BAZAL_REWARDED_AD_UNIT_ID = "' + [regex]::Escape($configuration.RewardedUnitId) + '"')) { throw "Generated BuildConfig mismatch: $($case.Name)" }
                Assert-AndroidAdsManifestContract -ManifestText (Get-Content -LiteralPath $manifest -Raw) -AdsConfiguration $configuration
                if ($case.Variant -eq 'Release' -and $text -notmatch ('BAZAL_RELEASE_ADS_CONFIGURATION=VALID mode=' + $configuration.Mode)) { throw 'Release validation dependency did not execute.' }
                if ($case.Name -eq 'release-synthetic-production-cached' -and $text -notmatch 'generateStandardReleaseBuildConfig UP-TO-DATE') { throw 'Cached release scenario did not exercise up-to-date codegen.' }
                Copy-Item -LiteralPath $buildConfig -Destination (Join-Path $runRoot ($case.Name + '-BuildConfig.java'))
                Copy-Item -LiteralPath $manifest -Destination (Join-Path $runRoot ($case.Name + '-AndroidManifest.xml'))
            }
            $results += [ordered]@{name=$case.Name;expected_rejection=$case.Reject;exit_code=$nativeExit;status='PASSED'}
            Write-Output "PASS $($case.Name)"
        }
    } finally {
        # A failed case may leave synthetic release constants in intermediate
        # outputs. Restore both variants even when an assertion above failed.
        try {
            $env:BAZAL_RELEASE_ADS_MODE = 'test'
            $env:BAZAL_ADMOB_APP_ID = $null
            $env:BAZAL_ADMOB_REWARDED_UNIT_ID = $null
            $restoreArguments = @('--offline','--no-daemon','--console=plain','-Pperform_signing=false','-Pexport_package_name=com.howtogrow.game','-Pexport_version_code=78','-Pexport_version_name=0.71.0-rc61','generateStandardDebugBuildConfig','processStandardDebugMainManifest','generateStandardReleaseBuildConfig','processStandardReleaseMainManifest')
            $restorePreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $restoreOutput = @(& (Join-Path $buildRoot 'gradlew.bat') @restoreArguments 2>&1)
                $restoreExit = $LASTEXITCODE
            } finally { $ErrorActionPreference = $restorePreference }
            [System.IO.File]::WriteAllLines((Join-Path $runRoot 'restore-test-metadata.log'), [string[]]$restoreOutput, [System.Text.UTF8Encoding]::new($false))
            if ($restoreExit -ne 0) { throw 'Could not restore test metadata; see restore-test-metadata.log.' }
            foreach ($restoreVariant in @('Debug', 'Release')) {
                $restoreLower = $restoreVariant.ToLowerInvariant()
                $restoreConfigPath = Join-Path $buildRoot "build/generated/source/buildConfig/standard/$restoreLower/com/godot/game/BuildConfig.java"
                $restoreManifestPath = Join-Path $buildRoot "build/intermediates/merged_manifest/standard$restoreVariant/processStandard$($restoreVariant)MainManifest/AndroidManifest.xml"
                $restoreConfigText = Get-Content -LiteralPath $restoreConfigPath -Raw
                $expectedTest = Resolve-AndroidAdsConfiguration -BuildType $restoreVariant -Mode test
                if ($restoreConfigText -notmatch 'BAZAL_ADS_MODE = "test"' -or $restoreConfigText -notmatch ('BAZAL_REWARDED_AD_UNIT_ID = "' + [regex]::Escape($expectedTest.RewardedUnitId) + '"')) { throw 'Restored BuildConfig is not test-only.' }
                Assert-AndroidAdsManifestContract -ManifestText (Get-Content -LiteralPath $restoreManifestPath -Raw) -AdsConfiguration $expectedTest
                Copy-Item -LiteralPath $restoreConfigPath -Destination (Join-Path $runRoot ("restored-$restoreVariant-BuildConfig.java"))
                Copy-Item -LiteralPath $restoreManifestPath -Destination (Join-Path $runRoot ("restored-$restoreVariant-AndroidManifest.xml"))
            }
            $results += [ordered]@{name='restore-both-variants-to-test';expected_rejection=$false;exit_code=0;status='PASSED'}
            Write-Output 'PASS restore-both-variants-to-test'
        } finally { Pop-Location }
    }
} finally {
    foreach ($name in $oldEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process') }
}
foreach ($relative in $sourceFiles) {
    if ((Get-FileHash -LiteralPath (Join-Path $ProjectRoot $relative) -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHashes[$relative]) { throw "Source changed while checking variants: $relative" }
}
[ordered]@{status='PASSED';scope='Offline real Android Gradle metadata/codegen, no APK, signing, installation or ad requests; production IDs are synthetic fixtures';cases=$results;source_hashes=$sourceHashes} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $runRoot 'receipt.json') -Encoding UTF8
Write-Output "ANDROID_ADS_VARIANTS_PASSED=$($results.Count)"
Write-Output "Evidence: $runRoot"
