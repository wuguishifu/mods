param([string]$Win64, [switch]$Elevated)

. (Join-Path $PSScriptRoot 'common.ps1')

# Mods that ship with UE4SS itself. If ue4ss\Mods has anything else, the player added other
# mods, and UE4SS stays even if this installer put it there.
$StockUe4ssMods = @('BPML_GenericFunctions', 'BPModLoaderMod', 'CheatManagerEnablerMod', 'ConsoleCommandsMod',
                    'ConsoleEnablerMod', 'Keybinds', 'LineTraceMod', 'SplitScreenMod', 'shared', 'HotbarCycle')

function Uninstall-HotbarCycle {
    Write-Host ''
    Write-Host 'HotbarCycle uninstaller' -ForegroundColor Cyan
    Write-Host ''

    if (-not $Win64) { $Win64 = Get-GroundedWin64 }
    if (-not $Win64) { return 1 }
    Write-Step "Game folder: $Win64"

    $manifestPath = Join-Path $Win64 $ManifestName
    $modDir = Join-Path $Win64 'ue4ss\Mods\HotbarCycle'
    $xinput = Join-Path $Win64 'xinput1_3.dll'
    $ourXInput = Test-OurXInput $xinput
    if (-not (Test-Path -LiteralPath $manifestPath) -and -not (Test-Path -LiteralPath $modDir) -and -not $ourXInput) {
        Write-Ok 'HotbarCycle is not installed. Nothing to do.'
        return 0
    }

    Wait-GameClosed
    if (-not $Elevated -and (Invoke-ElevatedIfNeeded $PSCommandPath $Win64)) { return 0 }

    $manifest = Read-Manifest $Win64

    Write-Step 'Removing HotbarCycle...'
    if ($ourXInput) { Remove-Item -LiteralPath $xinput -Force }
    Remove-Item -LiteralPath "$xinput.old" -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $modDir) { Remove-Item -LiteralPath $modDir -Recurse -Force }

    if ($manifest['ue4ss'] -eq 'installed') {
        $modsDir = Join-Path $Win64 'ue4ss\Mods'
        $others = @()
        if (Test-Path -LiteralPath $modsDir) {
            $others = @(Get-ChildItem -LiteralPath $modsDir -Directory | Where-Object { $StockUe4ssMods -notcontains $_.Name })
        }
        if ($others.Count -gt 0) {
            Write-Warn "Keeping UE4SS because other mods use it: $(($others | ForEach-Object Name) -join ', ')"
        } else {
            Write-Step 'Removing UE4SS (installed together with HotbarCycle)...'
            Remove-Item -LiteralPath (Join-Path $Win64 'dwmapi.dll') -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath (Join-Path $Win64 'ue4ss') -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Remove-Item -LiteralPath $manifestPath -Force -ErrorAction SilentlyContinue

    Write-Host ''
    Write-Ok 'Done! Grounded is back to normal controls.'
    return 0
}

try {
    $code = @(Uninstall-HotbarCycle)[-1]
} catch {
    Write-Fail "Uninstall failed: $($_.Exception.Message)"
    $code = 1
}
if ($Elevated) { Write-Host ''; Read-Host 'Press Enter to close' | Out-Null }
exit $code
