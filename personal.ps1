[CmdletBinding()]
param(
    [switch]$Plan,
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')][string]$WslDistro = 'Ubuntu-24.04',
    [ValidateSet(1,2)][int]$WslVersion = 2,
    [string]$AppRoot, [string]$SdkRoot
)
$ErrorActionPreference = 'Stop'
$entry = Join-Path $PSScriptRoot 'install.ps1'
if ((Test-Path (Join-Path $PSScriptRoot '.gitignore')) -and (Test-Path $entry) -and (Select-String -LiteralPath $entry -SimpleMatch '# workstation-bootstrap' -Quiet)) {
    & $entry -Personal -Plan:$Plan -WslDistro $WslDistro -WslVersion $WslVersion -AppRoot $AppRoot -SdkRoot $SdkRoot
} else {
    $temp = Join-Path $env:TEMP ("workstation-" + [guid]::NewGuid() + ".ps1")
    try {
        Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.ps1' -OutFile $temp
        & $temp -Personal -Plan:$Plan -WslDistro $WslDistro -WslVersion $WslVersion -AppRoot $AppRoot -SdkRoot $SdkRoot
    } finally { Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue }
}
