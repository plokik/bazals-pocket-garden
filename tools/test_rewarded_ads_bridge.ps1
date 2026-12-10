param(
    [string]$JavaHome = '',
    [string]$OutputRoot = ''
)

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if ([string]::IsNullOrWhiteSpace($JavaHome)) {
    $JavaHome = Get-ChildItem -LiteralPath (Join-Path $projectRoot '.tooling/jdk') -Directory |
        Select-Object -First 1 -ExpandProperty FullName
}
$javac = Join-Path $JavaHome 'bin/javac.exe'
$java = Join-Path $JavaHome 'bin/java.exe'
if (!(Test-Path -LiteralPath $javac) -or !(Test-Path -LiteralPath $java)) {
    throw 'JDK 17 javac/java are required; supply -JavaHome or install the portable project toolchain.'
}
if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path $projectRoot ('.godot/native-ads-tests/' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss-fffffffZ'))
}
$OutputRoot = [System.IO.Path]::GetFullPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot) { throw 'Use a fresh output directory to preserve previous evidence.' }
[System.IO.Directory]::CreateDirectory($OutputRoot) | Out-Null
$classes = Join-Path $OutputRoot 'classes'
[System.IO.Directory]::CreateDirectory($classes) | Out-Null
$fixtureRoot = Join-Path $projectRoot 'tests/native_rewarded_ads'
$production = Join-Path $projectRoot 'android/build/src/main/java/com/howtogrow/ads/RewardedWheelBridge.java'
$sourceHash = (Get-FileHash -LiteralPath $production -Algorithm SHA256).Hash.ToLowerInvariant()
$sources = @(Get-ChildItem -LiteralPath $fixtureRoot -Filter '*.java' -Recurse | ForEach-Object FullName)
$sources += $production
$quotedSources = $sources | ForEach-Object { '"' + $_.Replace('\', '/') + '"' }
$argumentsFile = Join-Path $OutputRoot 'sources.txt'
[System.IO.File]::WriteAllLines($argumentsFile, $quotedSources, [System.Text.UTF8Encoding]::new($false))
$compileOutput = & $javac -encoding UTF-8 --release 17 -d $classes "@$argumentsFile" 2>&1
$compileExit = $LASTEXITCODE
$compileOutput | Set-Content -LiteralPath (Join-Path $OutputRoot 'compile.log') -Encoding UTF8
if ($compileExit -ne 0) {
    $compileOutput | Write-Output
    throw "Production bridge plus doubles failed javac: $compileExit"
}
$scenarios = @(
    'cold_start', 'startup_privacy', 'startup_timeout', 'startup_replacement',
    'invalid_requests', 'required_consent', 'denied_consent',
    'update_error', 'cached_permission', 'form_error', 'consent_timeout', 'form_timeout',
    'ad_timeout', 'initialization_timeout', 'cancel_loading', 'permission_before_load',
    'cancel_loading_storage_error', 'unearned_error_storage_error',
    'permission_before_show', 'load_failure', 'dismiss_unearned', 'earned_once',
    'receipt_write_retry', 'receipt_dismiss_retry', 'receipt_detach_retry', 'receipt_ack_retry',
    'persisted_receipt', 'detach_update', 'detach_form', 'detach_showing', 'detach_earned',
    'privacy_options', 'privacy_error'
)
$totalChecks = 0
$results = @()
foreach ($scenario in $scenarios) {
    $scenarioOutput = & $java -ea -cp $classes com.howtogrow.ads.BridgeHarness $scenario 2>&1
    $scenarioExit = $LASTEXITCODE
    $scenarioOutput | Set-Content -LiteralPath (Join-Path $OutputRoot ($scenario + '.log')) -Encoding UTF8
    $line = $scenarioOutput | Where-Object { "$_" -match "^PASS $scenario checks=(\d+)$" } | Select-Object -Last 1
    if ($scenarioExit -ne 0 -or !$line) {
        $scenarioOutput | Write-Output
        throw "Native bridge scenario failed: $scenario (exit $scenarioExit)"
    }
    $checks = [int]([regex]::Match("$line", 'checks=(\d+)').Groups[1].Value)
    $totalChecks += $checks
    $results += [ordered]@{ scenario = $scenario; exit_code = $scenarioExit; checks = $checks }
    Write-Output $line
}
# Compile a second, isolated configuration against the same SDK doubles.
# These syntactically production-shaped IDs are synthetic fixtures, never sent to Google.
$testModeChecks = $totalChecks
$syntheticUnit = 'ca-app-pub-1111111111111111/0987654321'
$productionFixtureRoot = Join-Path $OutputRoot 'production-config-fixture'
$productionClasses = Join-Path $productionFixtureRoot 'classes'
[System.IO.Directory]::CreateDirectory($productionClasses) | Out-Null
$productionBuildConfig = Join-Path $productionFixtureRoot 'BuildConfig.java'
$productionBuildConfigText = @"
package com.godot.game;
public final class BuildConfig {
    public static final String BAZAL_ADS_MODE = "production";
    public static final String BAZAL_REWARDED_AD_UNIT_ID = "$syntheticUnit";
}
"@
[System.IO.File]::WriteAllText($productionBuildConfig, $productionBuildConfigText, [System.Text.UTF8Encoding]::new($false))
$fixtureBuildConfig = Join-Path $fixtureRoot 'com/godot/game/BuildConfig.java'
$productionSources = @($sources | Where-Object { [System.IO.Path]::GetFullPath($_) -ne [System.IO.Path]::GetFullPath($fixtureBuildConfig) })
$productionSources += $productionBuildConfig
$productionArgumentsFile = Join-Path $productionFixtureRoot 'sources.txt'
$quotedProductionSources = $productionSources | ForEach-Object { '"' + $_.Replace('\', '/') + '"' }
[System.IO.File]::WriteAllLines($productionArgumentsFile, $quotedProductionSources, [System.Text.UTF8Encoding]::new($false))
$productionCompileOutput = & $javac -encoding UTF-8 --release 17 -d $productionClasses "@$productionArgumentsFile" 2>&1
$productionCompileExit = $LASTEXITCODE
$productionCompileOutput | Set-Content -LiteralPath (Join-Path $productionFixtureRoot 'compile.log') -Encoding UTF8
if ($productionCompileExit -ne 0) {
    $productionCompileOutput | Write-Output
    throw "Production-config fixture plus SDK doubles failed javac: $productionCompileExit"
}
$productionScenarios = @('cold_start', 'required_consent', 'denied_consent', 'permission_before_load', 'permission_before_show', 'earned_once')
$productionChecks = 0
foreach ($scenario in $productionScenarios) {
    $scenarioOutput = & $java -ea "-Dbazal.test.expectedUnit=$syntheticUnit" "-Dbazal.test.expectedMode=production" -cp $productionClasses com.howtogrow.ads.BridgeHarness $scenario 2>&1
    $scenarioExit = $LASTEXITCODE
    $scenarioOutput | Set-Content -LiteralPath (Join-Path $productionFixtureRoot ($scenario + '.log')) -Encoding UTF8
    $line = $scenarioOutput | Where-Object { "$_" -match "^PASS $scenario checks=(\d+)$" } | Select-Object -Last 1
    if ($scenarioExit -ne 0 -or !$line) {
        $scenarioOutput | Write-Output
        throw "Production-config native scenario failed: $scenario (exit $scenarioExit)"
    }
    $checks = [int]([regex]::Match("$line", 'checks=(\d+)').Groups[1].Value)
    $productionChecks += $checks
    $totalChecks += $checks
    $results += [ordered]@{ scenario='production-config-' + $scenario; exit_code=$scenarioExit; checks=$checks }
    Write-Output "PRODUCTION_CONFIG $line"
}

$receipt = [ordered]@{
    status = 'PASSED'
    scope = 'Production bridge against deterministic JVM test doubles, not a real Android or SDK form test'
    source = 'android/build/src/main/java/com/howtogrow/ads/RewardedWheelBridge.java'
    source_sha256 = $sourceHash
    test_mode_checks = $testModeChecks
    production_config_fixture_checks = $productionChecks
    production_config_fixture_unit = $syntheticUnit
    live_ad_requests = $false
    scenarios = $results
    checks = $totalChecks
}
if ((Get-FileHash -LiteralPath $production -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sourceHash) {
    throw 'The production bridge changed during testing; rerun to obtain an immutable source receipt.'
}
$receipt | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $OutputRoot 'receipt.json') -Encoding UTF8
Write-Output "NATIVE_REWARDED_ADS_TESTS_PASSED=$totalChecks SCENARIOS=$($results.Count)"
Write-Output "Evidence: $OutputRoot"
