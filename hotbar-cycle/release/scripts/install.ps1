param([string]$Win64, [switch]$Elevated)

. (Join-Path $PSScriptRoot 'common.ps1')
$Files = Join-Path (Split-Path $PSScriptRoot -Parent) 'files'

function Install-HotbarCycle {
    Write-Host ''
    Write-Host 'HotbarCycle installer' -ForegroundColor Cyan
    Write-Host ''

    if (-not $Win64) { $Win64 = Get-GroundedWin64 }
    if (-not $Win64) { return 1 }
    Write-Step "Game folder: $Win64"

    Wait-GameClosed
    if (-not $Elevated -and (Invoke-ElevatedIfNeeded $PSCommandPath $Win64)) { return 0 }

    $manifest = Read-Manifest $Win64
    $ours = $manifest.Count -gt 0

    # xinput1_3.dll is ours to replace only if it is HotbarCycle's (old UE4SS releases and some
    # other mods use the same file name).
    $xinput = Join-Path $Win64 'xinput1_3.dll'
    if ((Test-Path $xinput) -and -not (Test-OurXInput $xinput)) {
        Write-Fail 'Another mod already uses xinput1_3.dll in the game folder (possibly an old UE4SS version).'
        Write-Fail 'Remove that mod first, then run this installer again.'
        return 1
    }

    # UE4SS: install it unless the player already has their own copy.
    $ue4ssPresent = (Test-Path (Join-Path $Win64 'ue4ss\UE4SS.dll')) -or (Test-Path (Join-Path $Win64 'UE4SS.dll'))
    if ($ours) {
        $installedUe4ss = $manifest['ue4ss'] -eq 'installed'
    } else {
        $installedUe4ss = -not $ue4ssPresent
    }

    Get-ChildItem -Path $Files -Recurse -File | Unblock-File

    if ($installedUe4ss) {
        Write-Step 'Installing UE4SS (mod loader)...'
        Copy-Item (Join-Path $Files 'dwmapi.dll') $Win64 -Force
        $ue4ssSrc = Join-Path $Files 'ue4ss'
        $ue4ssDst = Join-Path $Win64 'ue4ss'
        # Copy everything except our own mod folder (handled below, to keep the player's config).
        foreach ($item in Get-ChildItem $ue4ssSrc -Recurse -File) {
            $rel = $item.FullName.Substring($ue4ssSrc.Length + 1)
            if ($rel -like 'Mods\HotbarCycle\*') { continue }
            $dst = Join-Path $ue4ssDst $rel
            New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
            Copy-Item $item.FullName $dst -Force
        }
    } else {
        Write-Step 'UE4SS is already installed; leaving it as is.'
    }

    Write-Step 'Installing HotbarCycle...'
    $modSrc = Join-Path $Files 'ue4ss\Mods\HotbarCycle'
    $modDst = Join-Path $Win64 'ue4ss\Mods\HotbarCycle'
    New-Item -ItemType Directory -Force -Path (Join-Path $modDst 'Scripts') | Out-Null
    Copy-Item (Join-Path $modSrc 'enabled.txt') $modDst -Force
    Copy-Item (Join-Path $modSrc 'Scripts\main.lua') (Join-Path $modDst 'Scripts') -Force
    if (-not (Test-Path (Join-Path $modDst 'config.ini'))) {
        Copy-Item (Join-Path $modSrc 'config.ini') $modDst
    } else {
        Write-Step 'Kept your existing settings (config.ini).'
    }

    if (Test-Path $xinput) {
        Remove-Item "$xinput.old" -Force -ErrorAction SilentlyContinue
        Remove-Item $xinput -Force
    }
    Copy-Item (Join-Path $Files 'xinput1_3.dll') $Win64 -Force

    @(
        '# Written by the HotbarCycle installer. Used by Uninstall.bat; do not edit.'
        "ue4ss=$(if ($installedUe4ss) { 'installed' } else { 'preexisting' })"
        "date=$(Get-Date -Format s)"
    ) | Set-Content -Path (Join-Path $Win64 $ManifestName) -Encoding ASCII

    Write-Host ''
    Write-Ok 'Done! Start Grounded from Steam as usual.'
    Write-Ok 'Tap RB / LB to switch hotbar slots. Hold them to throw / open the hot pouch like normal.'
    Write-Host ''
    Write-Step "Settings: $(Join-Path $modDst 'config.ini')"
    return 0
}

try {
    $code = @(Install-HotbarCycle)[-1]
} catch {
    Write-Fail "Install failed: $($_.Exception.Message)"
    $code = 1
}
if ($Elevated) { Write-Host ''; Read-Host 'Press Enter to close' | Out-Null }
exit $code
