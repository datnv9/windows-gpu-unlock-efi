#requires -Version 5.1
<#
.SYNOPSIS
Recovery helper: put Windows Boot Manager first in the firmware boot order, clear the
one-shot bootsequence, and optionally delete the unlock boot entry.

.DESCRIPTION
Run from an elevated PowerShell. Works even when the staged files are missing; it only
touches BCD firmware boot settings.

  * moves {bootmgr} (Windows Boot Manager) to the front of {fwbootmgr} displayorder
  * removes {fwbootmgr} bootsequence if present
  * with -RemoveEntry: deletes the unlock entry saved in out\stage-state.json (or -EntryGuid)
#>
[CmdletBinding()]
param(
    [switch]$RemoveEntry,
    [string]$EntryGuid,
    [string]$StateFile = (Join-Path $PSScriptRoot '..\out\stage-state.json')
)
$ErrorActionPreference = 'Stop'
function Bcd([string[]]$a) {
    $o = & bcdedit @a 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw ("bcdedit " + ($a -join ' ') + " failed:`n" + $o) }
    return $o
}
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated (Administrator) PowerShell.'
}
$fw = Bcd @('/enum', '{fwbootmgr}')
$m = [regex]::Match($fw, '(?ms)^displayorder\s+(.*?)(?=^\S|\z)')
$order = @()
if ($m.Success) { $order = @([regex]::Matches($m.Groups[1].Value, '\{(?:bootmgr|[0-9a-fA-F-]{36})\}') | ForEach-Object { $_.Value }) }
$rest = @($order | Where-Object { $_ -ne '{bootmgr}' })
$null = Bcd (@('/set', '{fwbootmgr}', 'displayorder', '{bootmgr}') + $rest)
try { $null = Bcd @('/deletevalue', '{fwbootmgr}', 'bootsequence') } catch { }
"Windows Boot Manager is now first:"
(Bcd @('/enum', '{fwbootmgr}')).Trim()

if (-not $EntryGuid -and (Test-Path -LiteralPath $StateFile)) {
    try { $EntryGuid = (Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json).EntryGuid } catch { }
}
if ($RemoveEntry -and $EntryGuid) {
    try { $null = Bcd @('/delete', $EntryGuid, '/cleanup'); "Deleted unlock boot entry $EntryGuid" }
    catch { "Could not delete entry $EntryGuid (already gone?): $($_.Exception.Message)" }
}
"Recovery: if Windows still does not start, power off, press F8 at power-on and choose 'Windows Boot Manager'."
