param(
    [string]$GodotPath = ''
)

$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
. (Join-Path $PSScriptRoot 'resolve_godot_executable.ps1')
. (Join-Path $PSScriptRoot 'assert_test_diagnostics.ps1')
$GodotPath = Resolve-HowToGrowGodotExecutable -ExplicitPath $GodotPath -ProjectRoot $projectRoot
$logDirectory = Join-Path $projectRoot '.godot'
if (-not (Test-Path -LiteralPath $logDirectory)) {
    New-Item -ItemType Directory -Path $logDirectory | Out-Null
}
$logPath = Join-Path $logDirectory 'mvp-tests.log'
$importLogPath = Join-Path $logDirectory 'asset-import.log'
$isolatedAppData = Join-Path $logDirectory ("test-appdata\" + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmssfffZ'))
New-Item -ItemType Directory -Path $isolatedAppData -Force | Out-Null
$previousAppData = $env:APPDATA
try {
    $env:APPDATA = $isolatedAppData
    $importArguments = @(
        '--headless',
        '--import',
        '--path', '.',
        '--log-file', '.godot/asset-import.log'
    )
    $importProcess = Start-Process `
        -FilePath $GodotPath `
        -WorkingDirectory $projectRoot `
        -ArgumentList $importArguments `
        -PassThru `
        -Wait `
        -WindowStyle Hidden
    if ($importProcess.ExitCode -ne 0) {
        throw "Godot asset import failed. Native exit code: $($importProcess.ExitCode)"
    }
    $importOutput = Get-Content -LiteralPath $importLogPath -Raw -Encoding UTF8
    $importDiagnostics = Assert-HowToGrowTestDiagnostics -LogText $importOutput -Phase Import
    if ($importOutput -match 'SCRIPT ERROR|Parse Error') {
        throw 'Godot asset import emitted a script or parse error.'
    }
    Write-Output "GODOT_IMPORT_DIAGNOSTICS=$($importDiagnostics.Status)"
    $godotArguments = @(
        '--headless',
        '--path', '.',
        '--log-file', '.godot/mvp-tests.log',
        '--script', 'res://tests/test_runner.gd'
    )
    $process = Start-Process `
        -FilePath $GodotPath `
        -WorkingDirectory $projectRoot `
        -ArgumentList $godotArguments `
        -PassThru `
        -Wait `
        -WindowStyle Hidden
} finally {
    $env:APPDATA = $previousAppData
}

$output = Get-Content -LiteralPath $logPath -Raw -Encoding UTF8
Write-Output $output
$testDiagnostics = Assert-HowToGrowTestDiagnostics -LogText $output -Phase Tests
Write-Output "GODOT_TEST_DIAGNOSTICS=$($testDiagnostics.Status) EXPECTED_FIXTURES=$($testDiagnostics.ExpectedFixtureErrorCount)"
if ($process.ExitCode -eq 0 -and
    $output -match 'MVP_TESTS_PASSED=\d+' -and
    $output -notmatch 'SCRIPT ERROR|Parse Error|MVP TESTY SELHALY') {
    $localeLogPath = Join-Path $logDirectory 'localization-tests.log'
    try {
        $env:APPDATA = $isolatedAppData
        $localeProcess = Start-Process -FilePath $GodotPath -WorkingDirectory $projectRoot `
            -ArgumentList @('--headless', '--path', '.', '--script', 'res://tests/test_localization.gd', '--log-file', '.godot/localization-tests.log') `
            -PassThru -Wait -WindowStyle Hidden
    } finally {
        $env:APPDATA = $previousAppData
    }
    $localeOutput = Get-Content -LiteralPath $localeLogPath -Raw -Encoding UTF8
    Write-Output $localeOutput
    if ($localeProcess.ExitCode -ne 0 -or $localeOutput -notmatch 'LOCALIZATION_TESTS_PASSED=\d+' -or $localeOutput -match 'SCRIPT ERROR|Parse Error|ERROR:') {
        throw "English/Czech localization regression failed. Native exit code: $($localeProcess.ExitCode)"
    }
    exit 0
}
throw "Godot regression failed. Native exit code: $($process.ExitCode)"
