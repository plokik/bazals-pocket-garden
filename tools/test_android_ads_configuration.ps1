param([string]$JavaHome = '', [string]$OutputRoot = '')

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
. (Join-Path $PSScriptRoot 'android_ads_configuration.ps1')
if ([string]::IsNullOrWhiteSpace($JavaHome)) {
    $JavaHome = Get-ChildItem -LiteralPath (Join-Path $projectRoot '.tooling/jdk') -Directory |
        Select-Object -First 1 -ExpandProperty FullName
}
$gradle = Get-ChildItem -LiteralPath (Join-Path $projectRoot '.tooling/gradle-home/wrapper/dists') -Filter 'gradle.bat' -Recurse |
    Select-Object -First 1 -ExpandProperty FullName
if (!$gradle -or !(Test-Path -LiteralPath (Join-Path $JavaHome 'bin/java.exe'))) {
    throw 'The cached local Gradle distribution and JDK are required; this test never downloads them.'
}
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $projectRoot ('.godot/ads-configuration-tests/' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fffffffZ'))
}
$OutputRoot = [System.IO.Path]::GetFullPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot) { throw 'Use a fresh output directory to preserve prior evidence.' }
[System.IO.Directory]::CreateDirectory($OutputRoot) | Out-Null
$gradleSource = Join-Path $projectRoot 'android/build/bazal-ads.gradle'
$psSource = Join-Path $PSScriptRoot 'android_ads_configuration.ps1'
$sourceHashes = [ordered]@{
    'android/build/bazal-ads.gradle' = (Get-FileHash -LiteralPath $gradleSource -Algorithm SHA256).Hash.ToLowerInvariant()
    'tools/android_ads_configuration.ps1' = (Get-FileHash -LiteralPath $psSource -Algorithm SHA256).Hash.ToLowerInvariant()
}
$sampleApp = 'ca-app-pub-3940256099942544~3347511713'
$sampleUnit = 'ca-app-pub-3940256099942544/5224354917'
# Syntactically production-shaped fixtures only; no real SDK/network operations.
$fixtureApp = 'ca-app-pub-1111111111111111~1234567890'
$fixtureUnit = 'ca-app-pub-1111111111111111/0987654321'
$cases = @(
    @{ name='debug-default'; buildType='Debug'; mode=''; appId=''; unit=''; reject=$false; expectedMode='test' },
    @{ name='debug-ignores-production'; buildType='Debug'; mode='production'; appId=$fixtureApp; unit=$fixtureUnit; reject=$false; expectedMode='test' },
    @{ name='debug-ignores-malformed'; buildType='Debug'; mode='bad'; appId='bad'; unit='bad'; reject=$false; expectedMode='test' },
    @{ name='release-explicit-test'; buildType='Release'; mode='test'; appId=''; unit=''; reject=$false; expectedMode='test' },
    @{ name='release-test-ignores-real-shaped'; buildType='Release'; mode='test'; appId=$fixtureApp; unit=$fixtureUnit; reject=$false; expectedMode='test' },
    @{ name='release-default-missing'; buildType='Release'; mode=''; appId=''; unit=''; reject=$true },
    @{ name='release-production-missing'; buildType='Release'; mode='production'; appId=''; unit=''; reject=$true },
    @{ name='release-valid-default'; buildType='Release'; mode=''; appId=$fixtureApp; unit=$fixtureUnit; reject=$false; expectedMode='production' },
    @{ name='release-valid-explicit'; buildType='Release'; mode='production'; appId=$fixtureApp; unit=$fixtureUnit; reject=$false; expectedMode='production' },
    @{ name='release-missing-app'; buildType='Release'; mode='production'; appId=''; unit=$fixtureUnit; reject=$true },
    @{ name='release-missing-unit'; buildType='Release'; mode='production'; appId=$fixtureApp; unit=''; reject=$true },
    @{ name='release-invalid-mode'; buildType='Release'; mode='live'; appId=$fixtureApp; unit=$fixtureUnit; reject=$true },
    @{ name='release-short-publisher'; buildType='Release'; mode='production'; appId='ca-app-pub-111~1234567890'; unit=$fixtureUnit; reject=$true },
    @{ name='release-short-suffix'; buildType='Release'; mode='production'; appId=$fixtureApp; unit='ca-app-pub-1111111111111111/123'; reject=$true },
    @{ name='release-app-wrong-delimiter'; buildType='Release'; mode='production'; appId=$fixtureUnit; unit=$fixtureUnit; reject=$true },
    @{ name='release-unit-wrong-delimiter'; buildType='Release'; mode='production'; appId=$fixtureApp; unit=$fixtureApp; reject=$true },
    @{ name='release-app-injection'; buildType='Release'; mode='production'; appId=($fixtureApp + '";'); unit=$fixtureUnit; reject=$true },
    @{ name='release-unit-injection'; buildType='Release'; mode='production'; appId=$fixtureApp; unit=($fixtureUnit + '";'); reject=$true },
    @{ name='release-mismatched-publishers'; buildType='Release'; mode='production'; appId=$fixtureApp; unit='ca-app-pub-2222222222222222/0987654321'; reject=$true },
    @{ name='release-sample-both'; buildType='Release'; mode='production'; appId=$sampleApp; unit=$sampleUnit; reject=$true },
    @{ name='release-sample-app'; buildType='Release'; mode='production'; appId=$sampleApp; unit=$fixtureUnit; reject=$true },
    @{ name='release-sample-unit'; buildType='Release'; mode='production'; appId=$fixtureApp; unit=$sampleUnit; reject=$true },
    @{ name='release-other-google-demo'; buildType='Release'; mode='production'; appId='ca-app-pub-3940256099942544~0000000000'; unit='ca-app-pub-3940256099942544/0000000000'; reject=$true }
)
$results = @()
foreach ($case in $cases) {
    $failure = ''
    $actual = $null
    try { $actual = Resolve-AndroidAdsConfiguration -BuildType $case.buildType -Mode $case.mode -AppId $case.appId -RewardedUnitId $case.unit }
    catch { $failure = $_.Exception.Message }
    if ($case.reject) {
        if (!$failure) { throw "PowerShell accepted invalid case: $($case.name)" }
    } else {
        if ($failure) { throw "PowerShell rejected $($case.name): $failure" }
        $expectedApp = if ($case.expectedMode -eq 'test') { $sampleApp } else { $fixtureApp }
        $expectedUnit = if ($case.expectedMode -eq 'test') { $sampleUnit } else { $fixtureUnit }
        if ($actual.Mode -cne $case.expectedMode -or $actual.AppId -cne $expectedApp -or $actual.RewardedUnitId -cne $expectedUnit) {
            throw "PowerShell returned unexpected exact configuration for $($case.name)"
        }
    }
    $results += [ordered]@{ implementation='PowerShell'; case=$case.name; rejected=$case.reject; status='PASSED' }
}

# Run the actual Gradle resolver in a tiny offline project, without applying the Android plugin.
$gradleFixture = Join-Path $OutputRoot 'gradle-resolver'
[System.IO.Directory]::CreateDirectory($gradleFixture) | Out-Null
$utf8 = [System.Text.UTF8Encoding]::new($false)
[System.IO.File]::WriteAllText((Join-Path $gradleFixture 'cases.json'), ($cases | ConvertTo-Json -Depth 5), $utf8)
[System.IO.File]::WriteAllText((Join-Path $gradleFixture 'settings.gradle'), "rootProject.name = 'offline-ads-config-fixture'`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $gradleFixture 'gradle.properties'), ('configSource=' + $gradleSource.Replace('\','/') + "`n"), $utf8)
$fixtureBuild = @'
import groovy.json.JsonOutput
import groovy.json.JsonSlurper
apply from: providers.gradleProperty('configSource').get()
tasks.register('resolveCases') {
    doLast {
        def cases = new JsonSlurper().parse(file('cases.json'))
        def results = cases.collect { c ->
            def actual = resolveBazalAdsConfig(c.buildType, c.mode, c.appId, c.unit)
            [name:c.name, mode:actual.mode, appId:actual.appId,
             rewardedUnitId:actual.rewardedUnitId, errors:actual.errors]
        }
        file('results.json').text = JsonOutput.prettyPrint(JsonOutput.toJson(results))
        println "OFFLINE_GRADLE_ADS_RESOLVER_CASES=${results.size()}"
    }
}
'@
[System.IO.File]::WriteAllText((Join-Path $gradleFixture 'build.gradle'), $fixtureBuild, $utf8)
$priorJava = $env:JAVA_HOME
$priorGradleHome = $env:GRADLE_USER_HOME
try {
    $env:JAVA_HOME = $JavaHome
    $env:GRADLE_USER_HOME = Join-Path $projectRoot '.tooling/gradle-home'
    Push-Location -LiteralPath $gradleFixture
    try {
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $gradleOutput = @(& $gradle '--offline' '--no-daemon' '--console=plain' '-q' 'resolveCases' 2>&1)
        $gradleExit = $LASTEXITCODE
        $ErrorActionPreference = $previousErrorAction
    } finally { Pop-Location }
} finally {
    $env:JAVA_HOME = $priorJava
    $env:GRADLE_USER_HOME = $priorGradleHome
}
[System.IO.File]::WriteAllLines((Join-Path $OutputRoot 'offline-gradle.log'), [string[]]$gradleOutput, $utf8)
if ($gradleExit -ne 0) { throw "Offline Gradle resolver failed ($gradleExit); see $OutputRoot/offline-gradle.log" }
$gradleResults = Get-Content -LiteralPath (Join-Path $gradleFixture 'results.json') -Raw | ConvertFrom-Json
if (@($gradleResults).Count -ne $cases.Count) { throw 'Gradle resolver result count mismatch.' }
foreach ($case in $cases) {
    $actual = @($gradleResults | Where-Object name -CEQ $case.name)
    if ($actual.Count -ne 1) { throw "Missing or duplicate Gradle result $($case.name)" }
    $actual = $actual[0]
    if ($case.reject) {
        if (@($actual.errors).Count -eq 0) { throw "Gradle accepted invalid case: $($case.name)" }
    } else {
        $expectedApp = if ($case.expectedMode -eq 'test') { $sampleApp } else { $fixtureApp }
        $expectedUnit = if ($case.expectedMode -eq 'test') { $sampleUnit } else { $fixtureUnit }
        if (@($actual.errors).Count -ne 0 -or $actual.mode -cne $case.expectedMode -or $actual.appId -cne $expectedApp -or $actual.rewardedUnitId -cne $expectedUnit) {
            throw "Gradle returned unexpected exact configuration for $($case.name)"
        }
    }
    $results += [ordered]@{ implementation='Gradle'; case=$case.name; rejected=$case.reject; status='PASSED' }
}

function New-AdsFixtureManifest {
    param([string]$AppId=$sampleApp, [string]$Mode='test', [string]$Unit=$sampleUnit)
    return @"
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <application>
    <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="$AppId" />
    <meta-data android:name="com.howtogrow.ads.MODE" android:value="$Mode" />
    <meta-data android:name="com.howtogrow.ads.REWARDED_UNIT_ID" android:value="$Unit" />
  </application>
</manifest>
"@
}
$testConfig = Resolve-AndroidAdsConfiguration -BuildType Release -Mode test
$prodConfig = Resolve-AndroidAdsConfiguration -BuildType Release -Mode production -AppId $fixtureApp -RewardedUnitId $fixtureUnit
$validTest = New-AdsFixtureManifest
$validProd = New-AdsFixtureManifest -AppId $fixtureApp -Mode production -Unit $fixtureUnit
$appLine = '<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="' + $sampleApp + '" />'
$modeLine = '<meta-data android:name="com.howtogrow.ads.MODE" android:value="test" />'
$unitLine = '<meta-data android:name="com.howtogrow.ads.REWARDED_UNIT_ID" android:value="' + $sampleUnit + '" />'
$manifestCases = @(
    @{ name='exact-test'; xml=$validTest; config=$testConfig; reject=$false },
    @{ name='exact-production'; xml=$validProd; config=$prodConfig; reject=$false },
    @{ name='namespace-alias'; xml=$validTest.Replace('android:','a:').Replace('xmlns:android=','xmlns:a='); config=$testConfig; reject=$false },
    @{ name='missing-app'; xml=$validTest.Replace($appLine,''); config=$testConfig; reject=$true },
    @{ name='missing-mode'; xml=$validTest.Replace($modeLine,''); config=$testConfig; reject=$true },
    @{ name='missing-unit'; xml=$validTest.Replace($unitLine,''); config=$testConfig; reject=$true },
    @{ name='duplicate-app'; xml=$validTest.Replace($appLine,$appLine+$appLine); config=$testConfig; reject=$true },
    @{ name='duplicate-mode'; xml=$validTest.Replace($modeLine,$modeLine+$modeLine); config=$testConfig; reject=$true },
    @{ name='duplicate-unit'; xml=$validTest.Replace($unitLine,$unitLine+$unitLine); config=$testConfig; reject=$true },
    @{ name='comment-spoof-app'; xml=$validTest.Replace($appLine,'<!--'+$appLine+'-->'); config=$testConfig; reject=$true },
    @{ name='activity-spoof-app'; xml=$validTest.Replace($appLine,'<activity>'+$appLine+'</activity>'); config=$testConfig; reject=$true },
    @{ name='wrong-namespace'; xml=$validTest.Replace('http://schemas.android.com/apk/res/android','https://example.invalid/not-android'); config=$testConfig; reject=$true },
    @{ name='wrong-test-app'; xml=(New-AdsFixtureManifest -AppId $fixtureApp); config=$testConfig; reject=$true },
    @{ name='wrong-test-unit'; xml=(New-AdsFixtureManifest -Unit $fixtureUnit); config=$testConfig; reject=$true },
    @{ name='wrong-test-mode'; xml=(New-AdsFixtureManifest -Mode production); config=$testConfig; reject=$true },
    @{ name='production-cannot-accept-test'; xml=$validTest; config=$prodConfig; reject=$true },
    @{ name='test-cannot-accept-production'; xml=$validProd; config=$testConfig; reject=$true },
    @{ name='unresolved-app'; xml=(New-AdsFixtureManifest -AppId '${bazalAdMobAppId}'); config=$testConfig; reject=$true },
    @{ name='extra-application'; xml=$validTest.Replace('</manifest>','<application /></manifest>'); config=$testConfig; reject=$true },
    @{ name='invalid-xml'; xml='<manifest'; config=$testConfig; reject=$true }
)
foreach ($case in $manifestCases) {
    $failure = ''
    try { Assert-AndroidAdsManifestContract -ManifestText $case.xml -AdsConfiguration $case.config }
    catch { $failure = $_.Exception.Message }
    if ($case.reject -and !$failure) { throw "Manifest case accepted incorrectly: $($case.name)" }
    if (!$case.reject -and $failure) { throw "Manifest case rejected incorrectly: $($case.name): $failure" }
    $results += [ordered]@{ implementation='Manifest'; case=$case.name; rejected=$case.reject; status='PASSED' }
}
foreach ($path in $sourceHashes.Keys) {
    if ((Get-FileHash -LiteralPath (Join-Path $projectRoot $path) -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sourceHashes[$path]) {
        throw "Tested source changed during the run: $path"
    }
}
$receipt = [ordered]@{
    status='PASSED'; scope='Offline PowerShell/actual Gradle resolver equivalence and XML manifest fixtures'
    network_requests=$false; actual_android_build=$false; production_ad_ids_used=$false
    source_hashes=$sourceHashes; cases=$results; checks=$results.Count
}
[System.IO.File]::WriteAllText((Join-Path $OutputRoot 'receipt.json'), ($receipt | ConvertTo-Json -Depth 6), $utf8)
Write-Output "ANDROID_ADS_CONFIGURATION_TESTS=$($results.Count) FAILURES=0"
Write-Output "ANDROID_ADS_CONFIGURATION_EVIDENCE=$OutputRoot"
