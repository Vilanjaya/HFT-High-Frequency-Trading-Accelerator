# Builds the design and loads it into the board.
#   pwsh board/build_and_load.ps1 -Prebuilt  load the ready-made design, without building
#   pwsh board/build_and_load.ps1            build, then load until power off
#   pwsh board/build_and_load.ps1 -Flash     keep it after power off
#   pwsh board/build_and_load.ps1 -NoBuild   load the last build
param(
    [string]$Gowin = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64',
    [switch]$Flash,
    [switch]$NoBuild,
    [switch]$Prebuilt
)

Set-Location "$PSScriptRoot\.."
if (-not ($NoBuild -or $Prebuilt)) {
    $env:PYTHONIOENCODING = $null       # it stops the Gowin tools from starting
    $log = & "$Gowin\IDE\bin\gw_sh.exe" board/build.tcl 2>&1
    if ($LASTEXITCODE) { $log | Select-String 'ERROR'; exit 1 }
    python board/report.py
    if ($LASTEXITCODE) { exit 1 }
}
$design = Join-Path $PWD $(if ($Prebuilt) { 'prebuilt\market_data.fs' } else { 'impl\pnr\market_data.fs' })
if (-not (Test-Path $design)) { Write-Host "$design is missing. Build it first, or use -Prebuilt."; exit 1 }
$operation = if ($Flash) { 6 } else { 2 }
Push-Location "$Gowin\Programmer\bin"
$log = & .\programmer_cli.exe --device GW1NR-9C --operation_index $operation --fsFile $design 2>&1
Pop-Location
if ("$log" -match 'Error|No Gowin|failed') { $log; exit 1 }
Write-Host 'Loaded'
