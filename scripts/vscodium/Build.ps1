param(
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $SourceCommit,
    [Parameter(Mandatory)] [string] $Output
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$source = (Get-Location).Path
if ((git rev-parse HEAD) -cne $SourceCommit) { throw 'The source checkout does not match the resolved commit.' }
node "$PSScriptRoot/prepare.mjs" $source $Version

$product = Get-Content -LiteralPath 'product.json' -Raw | ConvertFrom-Json
$downloads = New-Item -Path '.build/extras-downloads' -ItemType Directory -Force
foreach ($extension in $product.builtInExtensions) {
    $repo = $extension.repo -replace '^https://github\.com/', ''
    gh release download "v$($extension.version)" --repo $repo --pattern (Split-Path $extension.vsix -Leaf) --dir $downloads.FullName
    if ((Get-FileHash -LiteralPath $extension.vsix -Algorithm SHA256).Hash -ne $extension.sha256) {
        throw "Checksum mismatch for $($extension.name)."
    }
}

$electronVersion = (Get-Content -LiteralPath 'package.json' -Raw | ConvertFrom-Json).nativeBuild.target
if ($electronVersion -cnotmatch '^\d+\.\d+\.\d+$') { throw 'Invalid upstream Electron version.' }
gh release download "v$electronVersion" --repo electron/electron --pattern "electron-v$electronVersion-win32-x64.zip" --dir $downloads.FullName
$env:GH_TOKEN = ''

$vswhere = "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe"
$visualStudio = & $vswhere -version '[17.0,18.0)' -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$visualStudio) { throw 'Visual Studio 2022 with x64 C++ build tools was not found.' }
Import-Module "$visualStudio/Common7/Tools/Microsoft.VisualStudio.DevShell.dll"
Enter-VsDevShell -VsInstallPath $visualStudio -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'

pnpm install --frozen-lockfile
pnpm run gulp vscode-win32-x64-min

$package = Join-Path (Split-Path $source -Parent) 'VSCode-win32-x64'
$editor = Join-Path $package 'VSCodium Extras.exe'
$cli = Join-Path $package 'bin/codium-extras.cmd'
$appProduct = Get-Content -LiteralPath "$package/resources/app/product.json" -Raw | ConvertFrom-Json
if ($appProduct.commit -cne $SourceCommit -or $appProduct.version -cne $Version -or
    $appProduct.enableTelemetry -ne $false -or $appProduct.enabledTelemetryLevels.usage -ne $false -or
    $appProduct.enabledTelemetryLevels.error -ne $false -or $appProduct.appCenter -or $appProduct.updateUrl -or
    $appProduct.extensionsGallery.serviceUrl -cne 'https://open-vsx.org/vscode/gallery') {
    throw 'The packaged product does not match the expected source and privacy configuration.'
}
$app = Join-Path $package 'resources/app'
foreach ($extension in $product.builtInExtensions) {
    if (!(Test-Path -LiteralPath "$app/extensions/$($extension.name)/package.json" -PathType Leaf)) {
        throw "Missing packaged extension: $($extension.name)."
    }
}
if ((Get-ChildItem -LiteralPath "$app/extensions" -Directory -Filter '*copilot*') -or
    (Get-ChildItem -LiteralPath $app -Recurse -File -Filter 'copilot-runtime.exe')) {
    throw 'The package unexpectedly contains a Copilot extension or runtime.'
}

$reader = [IO.BinaryReader]::new([IO.File]::OpenRead($editor))
try {
    if ($reader.ReadUInt16() -ne 0x5a4d) { throw 'Invalid DOS header.' }
    $reader.BaseStream.Position = 0x3c
    $reader.BaseStream.Position = $reader.ReadUInt32()
    if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
        throw 'Expected a Windows x64 PE executable.'
    }
} finally {
    $reader.Dispose()
}

$cliVersion = & $cli --version
if ($cliVersion[0] -cne $Version -or $cliVersion[1] -cne $SourceCommit -or $cliVersion[2] -cne 'x64') {
    throw "Unexpected CLI version output: $($cliVersion -join ', ')"
}
foreach ($notice in 'LICENSE.txt', 'ThirdPartyNotices.txt') {
    if (!(Test-Path -LiteralPath "$package/$notice" -PathType Leaf)) { throw "Missing $notice." }
}
@(
    "Source: https://github.com/microsoft/vscode/tree/$SourceCommit",
    "Tag: $Version",
    'Architecture: Windows x64',
    "Build: $env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID"
) | Set-Content -LiteralPath "$package/BUILD-INFO.txt" -Encoding utf8

New-Item -ItemType Directory -Path $Output -Force | Out-Null
$archive = Join-Path $Output "VSCodium-win32-x64-$Version.zip"
$sevenZip = "$env:ProgramFiles/7-Zip/7z.exe"
Push-Location $package
try {
    & $sevenZip a -tzip $archive '*' '-x!bin\copilot-shim'
    & $sevenZip t $archive
} finally {
    Pop-Location
}
