param(
    [Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+$')] [string] $Version,
    [Parameter(Mandatory)] [string] $Packages
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$tag = 'VSCodium'
$target = "VSCodium-win32-x64-$Version.zip"
$manifest = "vscodium-$Version.json"
$repository = $env:GITHUB_REPOSITORY
$archive = Join-Path $Packages $target
if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw "Missing build artifact: $target" }
$sha256 = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()

$releaseIds = @(gh api --paginate "repos/$repository/releases?per_page=100" --jq ".[] | select(.tag_name == `"$tag`") | .id")
if ($releaseIds.Count -gt 1) { throw "Multiple releases use the tag $tag." }
$releaseId = $releaseIds | Select-Object -First 1
if (!$releaseId) {
    $request = @{
        tag_name = $tag
        target_commitish = $env:GITHUB_SHA
        draft = $true
        prerelease = $false
        make_latest = 'false'
        name = 'VSCodium Extras Windows x64 builds'
        body = 'Independent, unsigned Windows x64 editions of Code - OSS built by extras- from stable microsoft/vscode tags. These are not official Microsoft or VSCodium packages. Each ZIP includes its build provenance and license notices.'
    } | ConvertTo-Json
    $releaseId = $request | gh api --method POST "repos/$repository/releases" --input - --jq '.id'
}
if (!$releaseId) { throw "Could not resolve release $tag." }

function Get-Assets {
    gh api --paginate "repos/$repository/releases/$releaseId/assets?per_page=100" --jq '.[] | @json' |
        ForEach-Object { ConvertFrom-Json -InputObject $_ }
}

$manifestPath = Join-Path $Packages $manifest
& "$PSScriptRoot/New-Manifest.ps1" -Version $Version -Sha256 $sha256 |
    Set-Content -LiteralPath $manifestPath -Encoding utf8
"$sha256  $target" | Set-Content -LiteralPath "$archive.sha256" -Encoding ascii

$assets = @(Get-Assets)
foreach ($assetPath in $archive, "$archive.sha256", $manifestPath) {
    $name = Split-Path -Path $assetPath -Leaf
    $expected = (Get-FileHash -LiteralPath $assetPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $asset = $assets | Where-Object name -CEQ $name
    if (!$asset) {
        gh release upload $tag $assetPath --repo $repository
        $asset = Get-Assets | Where-Object name -CEQ $name
    }
    if ($asset.state -cne 'uploaded' -or $asset.digest -cne "sha256:$expected") {
        throw "Invalid release asset: $name. Existing assets are never replaced."
    }
}

$draft = gh api "repos/$repository/releases/$releaseId" --jq '.draft'
if ($draft -ceq 'true') {
    gh api --method PATCH "repos/$repository/releases/$releaseId" -f draft=false -f make_latest=false | Out-Null
}
