Describe 'VSCodium release manifest' {
    BeforeAll {
        $version = '1.151.1'
        $sha256 = 'a' * 64
        $manifest = & "$PSScriptRoot/New-Manifest.ps1" -Version $version -Sha256 $sha256 | ConvertFrom-Json
        $checkVersion = [scriptblock]::Create($manifest.checkver.script -join "`n")
    }

    It 'uses the verified ZIP digest and supports only Windows x64' {
        $manifest.version | Should -Be $version
        $manifest.architecture.PSObject.Properties.Name | Should -Be '64bit'
        $manifest.bin | Should -Be 'bin\vscodium.cmd'
        $manifest.shortcuts[0][0] | Should -Be 'VSCodium.exe'
        $manifest.shortcuts[0][1] | Should -Be 'VSCodium'
        $manifest.architecture.'64bit'.hash | Should -Be $sha256
        $manifest.architecture.'64bit'.url | Should -Be ($manifest.autoupdate.architecture.'64bit'.url.Replace('$version', $version))
        $manifest.autoupdate.architecture.'64bit'.hash.url | Should -Be '$url.sha256'
        "$sha256  VSCodium-win32-x64-$version.zip" | Should -Match $manifest.autoupdate.architecture.'64bit'.hash.regex
    }

    It 'selects the highest complete version numerically' {
        $assets = @(
            foreach ($publishedVersion in '1.9.1', '1.151.1', '1.152.0') {
                foreach ($name in "VSCodium-win32-x64-$publishedVersion.zip", "VSCodium-win32-x64-$publishedVersion.zip.sha256", "vscodium-$publishedVersion.json") {
                    $state = if ($name -ceq 'vscodium-1.152.0.json') { 'starter' } else { 'uploaded' }
                    @{ name = $name; state = $state }
                }
            }
            @{ name = 'vscodium-1.153.0.json'; state = 'uploaded' }
        )
        $page = @{ assets = $assets } | ConvertTo-Json -Depth 4 -Compress
        (& $checkVersion) | Should -Be $version
    }

    It 'does not advertise a version without all release assets' {
        $page = '{"assets":[{"name":"vscodium-1.151.1.json","state":"uploaded"}]}'
        (& $checkVersion) | Should -BeNullOrEmpty
    }
}
