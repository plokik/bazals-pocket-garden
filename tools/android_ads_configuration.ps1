# Build inputs only; these IDs are not credentials. Never read production IDs
# for a debug build. Keep rules aligned with android/build/bazal-ads.gradle.
function Resolve-AndroidAdsConfiguration {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Debug', 'Release')][string]$BuildType,
        [string]$Mode = '',
        [string]$AppId = '',
        [string]$RewardedUnitId = ''
    )
    $resolvedMode = if ($BuildType -ieq 'Debug') { 'test' } elseif ($Mode -eq '') { 'production' } else { $Mode.ToLowerInvariant() }
    if ($resolvedMode -eq 'test') {
        return [pscustomobject]@{ BuildType=$BuildType; Mode='test'; AppId='ca-app-pub-3940256099942544~3347511713'; RewardedUnitId='ca-app-pub-3940256099942544/5224354917' }
    }
    if ($resolvedMode -cne 'production') { throw 'Ads mode must be test or production.' }
    if ($AppId -cnotmatch '\Aca-app-pub-[0-9]{16}~[0-9]{10}\z') { throw 'Production AdMob App ID is missing or malformed.' }
    if ($RewardedUnitId -cnotmatch '\Aca-app-pub-[0-9]{16}/[0-9]{10}\z') { throw 'Production rewarded ad unit ID is missing or malformed.' }
    $appPublisher = $AppId.Substring(11, 16)
    $unitPublisher = $RewardedUnitId.Substring(11, 16)
    if ($appPublisher -ceq '3940256099942544' -or $unitPublisher -ceq '3940256099942544') {
        throw 'Production ads must not use the Google sample publisher.'
    }
    if ($appPublisher -cne $unitPublisher) { throw 'AdMob app and rewarded unit must belong to the same publisher.' }
    return [pscustomobject]@{ BuildType=$BuildType; Mode='production'; AppId=$AppId; RewardedUnitId=$RewardedUnitId }
}

function Assert-AndroidAdsManifestContract {
    param(
        [Parameter(Mandatory = $true)][string]$ManifestText,
        [Parameter(Mandatory = $true)]$AdsConfiguration
    )
    $expected = Resolve-AndroidAdsConfiguration -BuildType $AdsConfiguration.BuildType -Mode $AdsConfiguration.Mode -AppId $AdsConfiguration.AppId -RewardedUnitId $AdsConfiguration.RewardedUnitId
    $document = [System.Xml.XmlDocument]::new()
    $document.XmlResolver = $null
    try { $document.LoadXml($ManifestText) } catch { throw 'Ads Android manifest is not valid XML.' }
    $applications = @($document.SelectNodes('/manifest/application'))
    if ($applications.Count -ne 1) { throw 'Ads manifest must contain exactly one application.' }
    $ns = 'http://schemas.android.com/apk/res/android'
    $metadata = @{
        'com.google.android.gms.ads.APPLICATION_ID' = $expected.AppId
        'com.howtogrow.ads.MODE' = $expected.Mode
        'com.howtogrow.ads.REWARDED_UNIT_ID' = $expected.RewardedUnitId
    }
    foreach ($name in $metadata.Keys) {
        $nodes = @($applications[0].SelectNodes('meta-data') | Where-Object { $_.GetAttribute('name', $ns) -ceq $name })
        if ($nodes.Count -ne 1 -or $nodes[0].GetAttribute('value', $ns) -cne $metadata[$name]) {
            throw "Android ads metadata missing, duplicated or mismatched: $name"
        }
    }
}
