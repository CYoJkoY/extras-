param(
    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string] $Version,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-f0-9]{64}$')]
    [string] $Sha256
)

$ErrorActionPreference = 'Stop'
$template = Get-Content -LiteralPath "$PSScriptRoot/vscodium.json.template" -Raw
$template.Replace('<version>', $Version).Replace('<sha256>', $Sha256.ToLowerInvariant()).TrimEnd()
