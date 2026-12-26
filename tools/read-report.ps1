#requires -Version 5.1
<#
.SYNOPSIS
Print the most recent diagnostic / unlock reports from a dedicated unlock ESP (read-only).

.DESCRIPTION
Finds the FAT32 ESP by -EspGuid (mounting it temporarily if needed), lists
\RTX3090-UNLOCK\RUN*\REPORT.TXT and prints the last -Count reports.
Run from an elevated PowerShell if the ESP is not mounted with a drive letter.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$EspGuid,
    [int]$Count = 2
)
$ErrorActionPreference = 'Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated (Administrator) PowerShell.'
}
$part = @(Get-Partition | Where-Object { $_.Guid -and [guid]$_.Guid -eq $EspGuid })
if ($part.Count -ne 1) { throw "No unique partition with GUID $EspGuid." }
$part = $part[0]
$letter = $part.DriveLetter
if (-not $letter) {
    foreach ($c in [char[]]'UVWSRQPO') {
        if (-not (Get-Partition -DriveLetter $c -ErrorAction SilentlyContinue)) { $letter = $c; break }
    }
    if (-not $letter) { throw 'No free drive letter to mount the ESP.' }
    Add-PartitionAccessPath -DiskNumber $part.DiskNumber -PartitionNumber $part.PartitionNumber -AccessPath "$letter`:\"
}
$root = "$letter`:\RTX3090-UNLOCK"
if (-not (Test-Path -LiteralPath $root)) { throw "$letter`: has no \RTX3090-UNLOCK folder." }
$runs = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -match '^RUN\d\d$' } | Sort-Object Name)
"ESP at $letter`:, RUN folders: $($runs.Count)"
foreach ($r in ($runs | Select-Object -Last $Count)) {
    $rp = Join-Path $r.FullName 'REPORT.TXT'
    "==================== $($r.Name) ===================="
    if (Test-Path -LiteralPath $rp) { Get-Content -LiteralPath $rp -Raw } else { "(no REPORT.TXT)" }
}
