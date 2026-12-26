# GPL-2.0-only. Local port build for this B650E-E / EVGA RTX 3090 machine.
param(
 [string]$Clang='clang',
 [string]$LldLink='lld-link',
 [string]$Python='python',
 [switch]$Diag,
 [switch]$Experimental,
 [switch]$Auto,
 [ValidateSet('entryLatchedSs1Full','entryLatchedSs1Preserve')][string]$StockProfile='entryLatchedSs1Full',
 [string]$Name='PORT-UNLOCK.EFI'
)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$unlock=Join-Path $root 'unlock'
$out=Join-Path $root 'out'
$obj=Join-Path $out 'obj'
New-Item -ItemType Directory -Path $out,$obj -Force | Out-Null
$sources=@('app','app_io','ownership','format','runtime','sha256','checks','port','compat',
 'vendor/unlock_610','vendor/prep_610','vendor/layout_610','vendor/vbios_610','vendor/gfw_eval')
if($Auto){$sources+='winboot'}
$defines=@('-D__KERNEL__','-DGU_UEFI_PORT','-DGU_PORT_INTERNAL_ESP','-DGU_PORT_ANY_MEDIA')
if($Diag){$defines+='-DGU_PORT_DIAG'}
if($Auto){$defines+='-DGU_PORT_AUTO'}
if($Experimental -and $StockProfile -eq 'entryLatchedSs1Full'){$defines+='-DGU_EXPERIMENTAL_3090';$defines+='-DGU_ENTRY_LATCHED_SS1_FULL'}
if($Experimental -and $StockProfile -eq 'entryLatchedSs1Preserve'){$defines+='-DGU_EXPERIMENTAL_3090';$defines+='-DGU_ENTRY_LATCHED_SS1_PRESERVE'}
if(!$Diag -and !$Experimental){throw 'Choose -Diag or -Experimental'}
$objects=@()
Push-Location -LiteralPath $unlock
try {
 foreach($source in $sources) {
  $o=Join-Path $obj (($source -replace '/','_')+'.obj')
  & $Clang -target x86_64-pc-windows-msvc -std=c11 -ffreestanding -fno-builtin -fno-stack-protector -mno-red-zone -fshort-wchar -Os -Wall -Wextra -Werror -Wno-unused-parameter @defines -I compat -I ../deps/edk2/MdePkg/Include -I ../deps/edk2/MdePkg/Include/X64 -c "$source.c" -o $o
  if($LASTEXITCODE -ne 0){throw "Compile failed: $source"}
  $objects+=$o
 }
 $efi=Join-Path $out $Name
 $map=Join-Path $out ($Name+'.map')
 & $LldLink /nologo /nodefaultlib /subsystem:efi_application /entry:efi_main /machine:x64 /base:0 /dynamicbase /nxcompat /timestamp:0 /opt:ref /opt:icf "/map:$map" "/out:$efi" @objects
 if($LASTEXITCODE -ne 0){throw 'EFI link failed'}
 & $Python -I verify_pe.py $efi $map --output (Join-Path $out ($Name+'.pe.json'))
 if($LASTEXITCODE -ne 0){throw 'PE verification failed'}
 "Built $efi"
 "sha256=" + (Get-FileHash -LiteralPath $efi -Algorithm SHA256).Hash.ToLowerInvariant()
 "bytes=" + (Get-Item -LiteralPath $efi).Length
} finally { Pop-Location }
