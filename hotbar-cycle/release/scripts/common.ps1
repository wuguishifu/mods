# Shared helpers for install.ps1 / uninstall.ps1.

$ErrorActionPreference = 'Stop'
# Always use -LiteralPath: with -Path, a folder name like "HotbarCycle [1]" is a wildcard that matches nothing.
$GameExe = 'Maine-Win64-Shipping.exe'
$ManifestName = 'HotbarCycle-installed.txt'

function Write-Step($msg) { Write-Host "  $msg" }
function Write-Ok($msg) { Write-Host "  $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "  $msg" -ForegroundColor Yellow }
function Write-Fail($msg) { Write-Host "  $msg" -ForegroundColor Red }

# Returns the game's Win64 folder (where Maine-Win64-Shipping.exe lives), or $null.
function Find-GroundedWin64 {
    $libraries = New-Object System.Collections.Generic.List[string]
    $steam = $null
    try { $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath } catch {}
    if ($steam) {
        $libraries.Add($steam)
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($m in (Select-String -LiteralPath $vdf -Pattern '"path"\s+"([^"]+)"')) {
                $libraries.Add(($m.Matches[0].Groups[1].Value -replace '\\\\', '\'))
            }
        }
    }
    $libraries.Add('C:\Program Files (x86)\Steam')
    $libraries.Add('C:\Program Files\Steam')

    foreach ($lib in $libraries) {
        $win64 = Join-Path $lib 'steamapps\common\Grounded\Maine\Binaries\Win64'
        if (Test-Path -LiteralPath (Join-Path $win64 $GameExe)) { return (Resolve-Path -LiteralPath $win64).Path }
    }
    return $null
}

# Lets the user point at the game folder themselves.
function Select-GroundedWin64 {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Could not find Grounded automatically. Select your Grounded game folder (the one that contains Grounded.exe).'
    $dialog.ShowNewFolderButton = $false
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }

    foreach ($candidate in @($dialog.SelectedPath,
                             (Join-Path $dialog.SelectedPath 'Maine\Binaries\Win64'),
                             (Join-Path $dialog.SelectedPath 'Binaries\Win64'))) {
        if (Test-Path -LiteralPath (Join-Path $candidate $GameExe)) { return (Resolve-Path -LiteralPath $candidate).Path }
    }
    return $null
}

function Get-GroundedWin64 {
    $win64 = Find-GroundedWin64
    if (-not $win64) { $win64 = Select-GroundedWin64 }
    if (-not $win64) {
        Write-Fail 'Could not find Grounded.'
        Write-Fail "This mod needs the Steam version of Grounded (the folder with Maine\Binaries\Win64\$GameExe)."
        Write-Fail 'The Xbox / Game Pass version is not supported.'
    }
    return $win64
}

# Waits until the game is closed (files can't be replaced while it runs).
function Wait-GameClosed {
    while (Get-Process -Name ($GameExe -replace '\.exe$', '') -ErrorAction SilentlyContinue) {
        Write-Warn 'Grounded is running. Save and quit the game, then press Enter to continue.'
        [void](Read-Host)
    }
}

function Test-CanWrite($dir) {
    $probe = Join-Path $dir ('hotbarcycle-write-test-' + [guid]::NewGuid().ToString('N'))
    try { Set-Content -LiteralPath $probe -Value '' -ErrorAction Stop; Remove-Item -LiteralPath $probe -Force; return $true }
    catch { return $false }
}

# Re-runs the calling script as administrator if the game folder isn't writable.
# Returns $true if the caller should stop (the elevated copy took over).
function Invoke-ElevatedIfNeeded($scriptPath, $win64) {
    if (Test-CanWrite $win64) { return $false }
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
               ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { throw "Can't write to $win64 even as administrator." }

    Write-Warn 'Windows needs administrator permission to change the game folder. Click Yes on the prompt.'
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Win64 `"$win64`" -Elevated"
    $p = Start-Process powershell -Verb RunAs -ArgumentList $argList -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw 'The administrator step did not finish (see the other window).' }
    Write-Ok 'Finished in the administrator window.'
    return $true
}

# Copies one file and throws unless the copy really exists with the same size.
function Copy-Checked($source, $destination) {
    if (-not (Test-Path -LiteralPath $source)) {
        throw "missing from the download: $source. Extract the whole zip again and retry."
    }
    Copy-Item -LiteralPath $source -Destination $destination -Force
    $copy = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
    if (-not $copy -or $copy.Length -ne (Get-Item -LiteralPath $source -Force).Length) {
        throw "could not copy $destination (antivirus may have blocked it)."
    }
}

# True if the file is HotbarCycle's xinput1_3.dll (it contains this marker string).
function Test-OurXInput($path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    $text = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($path))
    return $text.Contains('HOTBARCYCLE_TAPS')
}

function Read-Manifest($win64) {
    $path = Join-Path $win64 $ManifestName
    $result = @{}
    if (Test-Path -LiteralPath $path) {
        foreach ($line in Get-Content -LiteralPath $path) {
            if ($line -match '^\s*([^=#]+?)\s*=\s*(.*)$') { $result[$Matches[1]] = $Matches[2] }
        }
    }
    return $result
}
