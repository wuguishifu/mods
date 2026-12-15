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
    if ((Test-Path -LiteralPath $xinput) -and -not (Test-OurXInput $xinput)) {
        Write-Fail 'Another mod already uses xinput1_3.dll in the game folder (possibly an old UE4SS version).'
        Write-Fail 'Remove that mod first, then run this installer again.'
        return 1
    }

    # UE4SS: install it unless the player already has their own copy.
    $ue4ssPresent = (Test-Path -LiteralPath (Join-Path $Win64 'ue4ss\UE4SS.dll')) -or (Test-Path -LiteralPath (Join-Path $Win64 'UE4SS.dll'))
    if ($ours) {
        $installedUe4ss = $manifest['ue4ss'] -eq 'installed'
    } else {
        $installedUe4ss = -not $ue4ssPresent
    }

    # Written before copying, so a failed install can still be repaired or uninstalled.
    @(
        '# Written by the HotbarCycle installer. Used by Uninstall.bat; do not edit.'
        "ue4ss=$(if ($installedUe4ss) { 'installed' } else { 'preexisting' })"
        "date=$(Get-Date -Format s)"
    ) | Set-Content -LiteralPath (Join-Path $Win64 $ManifestName) -Encoding ASCII

    Get-ChildItem -LiteralPath $Files -Recurse -File | Unblock-File

    if ($installedUe4ss) {
        Write-Step 'Installing UE4SS (mod loader)...'
        Copy-Checked (Join-Path $Files 'dwmapi.dll') (Join-Path $Win64 'dwmapi.dll')
        $ue4ssSrc = Join-Path $Files 'ue4ss'
        $ue4ssDst = Join-Path $Win64 'ue4ss'
        # Copy everything except our own mod folder (handled below, to keep the player's config).
        foreach ($item in Get-ChildItem -LiteralPath $ue4ssSrc -Recurse -File) {
            $rel = $item.FullName.Substring($ue4ssSrc.Length + 1)
            if ($rel -like 'Mods\HotbarCycle\*') { continue }
            $dst = Join-Path $ue4ssDst $rel
            New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
            Copy-Checked $item.FullName $dst
        }
    } else {
        Write-Step 'UE4SS is already installed; leaving it as is.'
    }

    Write-Step 'Installing HotbarCycle...'
    $modSrc = Join-Path $Files 'ue4ss\Mods\HotbarCycle'
    $modDst = Join-Path $Win64 'ue4ss\Mods\HotbarCycle'
    New-Item -ItemType Directory -Force -Path (Join-Path $modDst 'Scripts') | Out-Null
    Copy-Checked (Join-Path $modSrc 'enabled.txt') (Join-Path $modDst 'enabled.txt')
    Copy-Checked (Join-Path $modSrc 'Scripts\main.lua') (Join-Path $modDst 'Scripts\main.lua')
    if (-not (Test-Path -LiteralPath (Join-Path $modDst 'config.ini'))) {
        Copy-Checked (Join-Path $modSrc 'config.ini') (Join-Path $modDst 'config.ini')
    } else {
        Write-Step 'Kept your existing settings (config.ini).'
    }

    if (Test-Path -LiteralPath $xinput) {
        Remove-Item -LiteralPath "$xinput.old" -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $xinput -Force
    }
    Copy-Checked (Join-Path $Files 'xinput1_3.dll') $xinput

    # Antivirus can remove files right after they are copied, so check before reporting success.
    Start-Sleep -Seconds 2
    $required = @('xinput1_3.dll', 'ue4ss\Mods\HotbarCycle\enabled.txt',
                  'ue4ss\Mods\HotbarCycle\config.ini', 'ue4ss\Mods\HotbarCycle\Scripts\main.lua')
    if ($installedUe4ss) { $required += 'dwmapi.dll', 'ue4ss\UE4SS.dll', 'ue4ss\UE4SS-settings.ini' }
    $missing = @($required | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Win64 $_)) })
    if ($missing.Count -gt 0) {
        throw "these files disappeared after copying (antivirus may have removed them): $($missing -join ', ')"
    }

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
