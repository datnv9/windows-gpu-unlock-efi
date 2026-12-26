#requires -Version 5.1
<#
.SYNOPSIS
Stage the built unlock EFI + firmware assets onto a dedicated FAT32 ESP and register a
firmware boot entry (Windows GPU unlock, local per-machine port).

.DESCRIPTION
Run from an ELEVATED Windows PowerShell (Administrator). The script never formats, creates
or resizes partitions; it only writes files to an existing ESP that you name by -EspGuid.

  * Verifies the EFI file and the five firmware assets (against unlock/assets.json).
  * Copies the EFI to <ESP>:\EFI\BOOT\BOOTX64.EFI (previous file backed up to
    <ESP>:\RTX3090-UNLOCK\backup\) and the assets to <ESP>:\RTX3090-UNLOCK\ASSETS\.
  * Exports a BCD backup, then creates/reuses the firmware entry
    "GPU Unlock Auto (UNLOCKESP)" pointing at that ESP and path.
  * -OneShotTest : Windows Boot Manager stays first; the entry runs exactly once
                   (firmware bootsequence) so you can inspect the log / dry-run.
  * -EnableAuto  : the entry becomes the FIRST firmware boot option, Windows Boot
                   Manager second (auto unlock on every cold boot).
  * Neither     : files staged + entry registered only (not in boot order).

.PARAMETER EspGuid
GPT partition GUID of your dedicated FAT32 unlock ESP, e.g. from
  Get-Partition | Where-Object { $_.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' } | Format-Table
.PARAMETER Efi
Path to the built EFI (e.g. .\out\UNLOCK-AUTO.EFI or .\out\DIAG.EFI).
.PARAMETER Assets
Folder with the five firmware assets (default: <repo>\assets). Ignored with -SkipAssets.
.PARAMETER OneShotTest
Set firmware bootsequence to the entry for the next boot only.
.PARAMETER EnableAuto
Put the entry first in the firmware display order (Windows Boot Manager second).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$EspGuid,
    [Parameter(Mandatory)][string]$Efi,
    [string]$Assets = (Join-Path $PSScriptRoot '..\assets'),
    [switch]$OneShotTest,
    [switch]$EnableAuto,
    [switch]$SkipAssets
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$stateFile = Join-Path $repo 'out\stage-state.json'
$entryDesc = 'GPU Unlock Auto (UNLOCKESP)'

function Fail([string]$m) { throw $m }
function Bcd([string[]]$a) {
    $o = & bcdedit @a 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { Fail ("bcdedit " + ($a -join ' ') + " failed:`n" + $o) }
    return $o
}
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Fail 'Run this script from an elevated (Administrator) PowerShell.'
}
if ($OneShotTest -and $EnableAuto) { Fail 'Choose either -OneShotTest or -EnableAuto (or neither), not both.' }

# ---- find the dedicated ESP by GPT partition GUID --------------------------------
$part = @(Get-Partition | Where-Object { $_.Guid -and [guid]$_.Guid -eq $EspGuid })
if ($part.Count -ne 1) { Fail "No unique partition with GUID $EspGuid." }
$part = $part[0]
if ($part.GptType -ne '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}') { Fail 'The partition is not an EFI System Partition (GPT type c12a7328-...).' }
if ($part.IsSystem) { Fail 'Refusing to use the Windows/system ESP. Use a SEPARATE dedicated ESP.' }
$vol = $part | Get-Volume
if ($vol.FileSystem -ne 'FAT32') { Fail "The partition is $($vol.FileSystem), expected FAT32." }
$letter = $part.DriveLetter
if (-not $letter) {
    foreach ($c in [char[]]'UVWSRQPO') {
        if (-not (Get-Partition -DriveLetter $c -ErrorAction SilentlyContinue)) { $letter = $c; break }
    }
    if (-not $letter) { Fail 'No free drive letter to mount the ESP.' }
    Add-PartitionAccessPath -DiskNumber $part.DiskNumber -PartitionNumber $part.PartitionNumber -AccessPath "$letter`:\"
}
$root = "$letter`:\"
"ESP $($part.Guid) mounted at $root ($([math]::Round($vol.Size/1GB,2)) GiB FAT32)"

# ---- validate inputs -------------------------------------------------------------
$efiPath = (Resolve-Path -LiteralPath $Efi).Path
$efiHash = (Get-FileHash -LiteralPath $efiPath -Algorithm SHA256).Hash.ToLowerInvariant()
"EFI  $efiPath  $($efiHash)"
$assetSpecs = Get-Content -LiteralPath (Join-Path $repo 'unlock\assets.json') -Raw | ConvertFrom-Json
if (-not $SkipAssets) {
    foreach ($a in $assetSpecs) {
        $p = Join-Path $Assets $a.Name
        if (-not (Test-Path -LiteralPath $p)) { Fail "Missing firmware asset: $p" }
        $h = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
        if ((Get-Item -LiteralPath $p).Length -ne $a.Bytes -or $h -ne $a.Sha256.ToLowerInvariant()) { Fail "Asset hash/size mismatch: $p" }
    }
    "All five firmware assets verified in $Assets"
}

# ---- stage files ------------------------------------------------------------------
New-Item -ItemType Directory -Force -Path (Join-Path $root 'EFI\BOOT'), (Join-Path $root 'RTX3090-UNLOCK\ASSETS') | Out-Null
$boot = Join-Path $root 'EFI\BOOT\BOOTX64.EFI'
if (Test-Path -LiteralPath $boot) {
    $oldHash = (Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($oldHash -ne $efiHash) {
        $bk = Join-Path $root ('RTX3090-UNLOCK\backup\BOOTX64-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $oldHash.Substring(0, 8) + '.EFI')
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bk) | Out-Null
        Copy-Item -LiteralPath $boot -Destination $bk -Force
        "Previous BOOTX64.EFI backed up to $bk"
    }
}
Copy-Item -LiteralPath $efiPath -Destination $boot -Force
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $efiHash) { Fail 'Staged EFI hash mismatch.' }
if (-not $SkipAssets) {
    foreach ($a in $assetSpecs) { Copy-Item -LiteralPath (Join-Path $Assets $a.Name) -Destination (Join-Path $root ('RTX3090-UNLOCK\ASSETS\' + $a.Name)) -Force }
}

# ---- BCD: backup, create/reuse entry, boot order ---------------------------------
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$bcdBackup = Join-Path $repo ("out\bcd-backup-$stamp.bcd")
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bcdBackup) | Out-Null
$null = Bcd @('/export', $bcdBackup)
"BCD backup exported to $bcdBackup"

$g = $null
if (Test-Path -LiteralPath $stateFile) {
    try { $st = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json } catch { $st = $null }
    if ($st -and $st.EntryGuid -match '^\{[0-9a-fA-F-]{36}\}$') {
        try { $null = Bcd @('/enum', $st.EntryGuid); $g = $st.EntryGuid } catch { $g = $null }
    }
}
if (-not $g) {
    $copy = Bcd @('/copy', '{bootmgr}', '/d', $entryDesc)
    $m = [regex]::Match($copy, '\{[0-9a-fA-F-]{36}\}')
    if (-not $m.Success) { Fail "Could not parse the new entry id from bcdedit output: $copy" }
    $g = $m.Value
}
$null = Bcd @('/set', $g, 'description', $entryDesc)
$null = Bcd @('/set', $g, 'device', "partition=$letter`:")
$null = Bcd @('/set', $g, 'path', '\EFI\BOOT\BOOTX64.EFI')

if ($EnableAuto) {
    $null = Bcd @('/deletevalue', '{fwbootmgr}', 'bootsequence')
    $null = Bcd @('/set', '{fwbootmgr}', 'displayorder', $g, '{bootmgr}')
} elseif ($OneShotTest) {
    # keep Windows Boot Manager first; run our entry once via firmware bootsequence
    try { $null = Bcd @('/deletevalue', '{fwbootmgr}', 'bootsequence') } catch { }
    $null = Bcd @('/set', '{fwbootmgr}', 'displayorder', $g, '/remove')
    $null = Bcd @('/set', '{fwbootmgr}', 'bootsequence', $g)
}

[ordered]@{ EntryGuid = $g; EspGuid = [string]$EspGuid; EspDrive = "$letter`:"; EfiSha256 = $efiHash; Mode = $(if ($EnableAuto) { 'auto' } elseif ($OneShotTest) { 'one-shot-test' } else { 'staged-only' }); UpdatedUtc = [DateTime]::UtcNow.ToString('o') } |
    ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding utf8

"Staged. Entry $g ($entryDesc) -> partition=$letter`: path \EFI\BOOT\BOOTX64.EFI"
"---- firmware boot order ----"
(Bcd @('/enum', '{fwbootmgr}')).Trim()
if ($OneShotTest) { "One-shot test set: the next boot runs the entry once, then Windows Boot Manager." }
if ($EnableAuto)  { "Auto enabled: the entry runs first on every boot, then Windows Boot Manager." }
if (-not $EnableAuto -and -not $OneShotTest) { "Entry registered only. Re-run with -OneShotTest (safe first test) or -EnableAuto." }
