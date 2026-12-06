[CmdletBinding()]
param(
    [switch]$Plan, [Alias('Personal')][switch]$Desktop, [switch]$SdkOnly,
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')][string]$WslDistro = 'Ubuntu-24.04',
    [ValidateSet(1,2)][int]$WslVersion = 2,
    [string]$AppRoot, [string]$SdkRoot
)
$ErrorActionPreference = 'Stop'
if ($Desktop -and $SdkOnly) { throw 'Choose one mode.' }
Write-Output 'Windows: mise; JDK 8, 17 (global), 25; Maven 3.6.3; Node 24; Python 3.14; Go.'
if (!$SdkOnly) { Write-Output "WSL $WslVersion ($WslDistro), 7-Zip, Git, GitHub CLI (gh), Starship, Codex CLI, Claude Code, Antigravity CLI, magpie, Chrome, Sublime Text." }
if ($Desktop) { Write-Output 'Personal apps: Another Redis Desktop Manager, DBX, Obsidian, T3 Code, Zed, Bruno, Zulip, VS Code, Toolbox, Tailscale, Clash Verge Rev, Outlook, ChatGPT, Antigravity Desktop and Claude Desktop.' }
if (!$SdkRoot) { $SdkRoot = [Environment]::GetEnvironmentVariable('MISE_DATA_DIR', 'User') }
if (!$SdkRoot) { $SdkRoot = $env:MISE_DATA_DIR }
if (!$SdkRoot) { $SdkRoot = "$env:USERPROFILE\sdk" }
foreach ($root in $AppRoot, $SdkRoot) {
    if ($root -and $root -notmatch '^[a-zA-Z]:[\\/]') { throw "Use an absolute drive path: $root" }
}
if ($AppRoot) { Write-Output "Application install location where supported: $AppRoot; new WSL distro: $AppRoot\WSL\$WslDistro" }
Write-Output "mise SDK data and shims: $SdkRoot"
if ($Plan) { return }
foreach ($root in $AppRoot, $SdkRoot) {
    if ($root) { [IO.Directory]::CreateDirectory($root) | Out-Null }
}
$env:MISE_DATA_DIR = [IO.Path]::GetFullPath($SdkRoot)
[Environment]::SetEnvironmentVariable('MISE_DATA_DIR', $env:MISE_DATA_DIR, 'User')


function Invoke-Mise {
    & mise @args
    if ($LASTEXITCODE -ne 0) { throw "mise $args failed ($LASTEXITCODE)" }
}
function Get-InstalledToolPath([string]$Spec) {
    $ErrorActionPreference = 'Continue'
    $path = & mise where $Spec 2>$null
    if ($LASTEXITCODE -eq 0) { return $path }
}
function Install-Sdks {
    Push-Location $env:USERPROFILE
    try {
        foreach ($spec in 'java@zulu-8','java@temurin-25') {
            if (!(Get-InstalledToolPath $spec)) { Invoke-Mise install $spec }
        }
        $tools = foreach ($spec in 'java@temurin-17','maven@3.6.3','node@24','python@3.14','go@latest') {
            $installed = Get-InstalledToolPath $spec
            if ($installed) {
                ($spec.Split('@')[0] + '@' + (Split-Path -Leaf $installed))
            } else { $spec }
        }
        Invoke-Mise use --global @tools
        Invoke-Mise reshim
        foreach ($jdk in 'zulu-8', 'temurin-17', 'temurin-25') {
            Invoke-Mise exec "java@$jdk" '--' javac -version
        }
        $version = Invoke-Mise exec '--' javac -version
        if ("$version" -notmatch 'javac 17\.') { throw "Expected JDK 17, got $version" }
        Invoke-Mise exec '--' cmd /d /c mvn -v
        Invoke-Mise exec '--' node --version
        Invoke-Mise exec '--' python --version
        $python = Invoke-Mise which python
        Register-MisePython $python
        Invoke-Mise exec '--' go version
    } finally { Pop-Location }
}
function Register-MisePython([string]$Python) {
    # PEP 514 consumers can discover the interpreter without loading a shell profile.
    @'
import os
import struct
import sys
import winreg

tag = f"{sys.version_info.major}.{sys.version_info.minor}"
version = sys.version.split()[0]
path = rf"Software\Python\mise\{version}"
with winreg.CreateKey(winreg.HKEY_CURRENT_USER, path) as key:
    for name, value in {
        "DisplayName": f"Python {version} (mise)",
        "Version": version,
        "SysVersion": tag,
        "SysArchitecture": f"{struct.calcsize('P') * 8}bit",
    }.items():
        winreg.SetValueEx(key, name, 0, winreg.REG_SZ, value)
    with winreg.CreateKey(key, "InstallPath") as install:
        winreg.SetValueEx(install, "", 0, winreg.REG_SZ, sys.base_prefix)
        winreg.SetValueEx(install, "ExecutablePath", 0, winreg.REG_SZ, sys.executable)
        pythonw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
        if os.path.isfile(pythonw):
            winreg.SetValueEx(install, "WindowedExecutablePath", 0, winreg.REG_SZ, pythonw)
'@ | & $Python -I -
    if ($LASTEXITCODE -ne 0) { throw "Python IDE registration failed ($LASTEXITCODE)" }
    $originalPath = $env:Path
    try {
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                    [Environment]::GetEnvironmentVariable('Path', 'User')
        foreach ($name in 'python.exe', 'python3.exe') {
            $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($command -and $command.Source -ieq (Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\$name")) {
                Write-Warning "WindowsApps takes precedence for $name. In Settings > Apps > Advanced app settings > App execution aliases, turn off the App Installer alias for $name."
            }
        }
    } finally { $env:Path = $originalPath }
}
$dataDir = if ($env:MISE_DATA_DIR) { $env:MISE_DATA_DIR } else { Join-Path $env:LOCALAPPDATA 'mise' }
$shims = if ($env:MISE_SHIMS_DIR) { $env:MISE_SHIMS_DIR } else { Join-Path $dataDir 'shims' }
$userPath = [Environment]::GetEnvironmentVariable('Path','User')
$rest = @($userPath -split ';' | Where-Object { $_ -and $_.Trim().Trim('"').TrimEnd('\') -ne $shims.TrimEnd('\') })
$newPath = (@($shims) + $rest) -join ';'
if ($newPath -ne $userPath) { [Environment]::SetEnvironmentVariable('Path', $newPath, 'User') }
if ($SdkOnly) { Install-Sdks; return }
$failures = [Collections.Generic.List[string]]::new()
function Install-Wsl {
    $wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
    if ([Environment]::Is64BitOperatingSystem -and ![Environment]::Is64BitProcess) {
        $wsl = Join-Path $env:SystemRoot 'Sysnative\wsl.exe'
    }
    if (!(Test-Path -LiteralPath $wsl)) { throw 'Update Windows to a version supporting wsl --install and rerun.' }

    # Close stdin during the status probe on machines with the inbox launcher.
    @() | & $wsl --status *> $null
    if ($LASTEXITCODE -ne 0) {
        # Elevate only machine setup. Register Ubuntu below under the invoking user.
        $setup = Start-Process -FilePath $wsl -ArgumentList '--install','--no-distribution' -Verb RunAs -Wait -PassThru
        if ($setup.ExitCode -notin 0, 3010) { throw "WSL setup failed ($($setup.ExitCode))." }
        if ($setup.ExitCode -eq 3010) {
            Write-Warning 'Restart Windows and rerun this script to finish WSL setup.'
            return
        }
    }

    & $wsl --set-default-version $WslVersion
    if ($LASTEXITCODE -ne 0) { throw "Could not set WSL default version to $WslVersion. Check virtualization and Windows features, restart and retry." }
    $existing = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue |
        Where-Object { $_.GetValue('DistributionName') -eq $WslDistro }
    if ($existing) {
        if ($existing.GetValue('Version') -ne $WslVersion) {
            & $wsl --set-version $WslDistro $WslVersion
            if ($LASTEXITCODE -ne 0) { throw "WSL version conversion failed for $WslDistro." }
        }
        return
    }
    $location = @()
    if ($AppRoot) {
        $wslParent = Join-Path $AppRoot 'WSL'
        [IO.Directory]::CreateDirectory($wslParent) | Out-Null
        $location = @('--location', (Join-Path $wslParent $WslDistro))
    }
    & $wsl --install -d $WslDistro --no-launch @location
    if ($LASTEXITCODE -eq 3010) {
        Write-Warning "Restart and rerun with the same -WslDistro $WslDistro."
    } elseif ($LASTEXITCODE -ne 0) {
        throw "Installation of $WslDistro failed ($LASTEXITCODE). Check wsl --list --online and any pending restart."
    } else {
        Write-Output "Open wsl -d $WslDistro to complete first-time user setup."
    }
}
try { Install-Wsl } catch { $failures.Add("WSL: $_") }

function Install-App([string]$Id, [string]$Source = 'winget') {
    & winget list --exact --id $Id --source $Source --accept-source-agreements *> $null
    if ($LASTEXITCODE -eq 0) { Write-Output "Installed: $Id"; return }
    $location = @()
    if ($AppRoot -and $Source -eq 'winget') { $location = @('--location', (Join-Path $AppRoot $Id)) }
    & winget install --exact --id $Id --source $Source --accept-package-agreements --accept-source-agreements @location
    # APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE also means already current.
    if ($LASTEXITCODE -notin 0, -1978335189, 3010) { $failures.Add("$Id ($LASTEXITCODE)") }
}
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path
}
if (!(Get-Command winget -ErrorAction SilentlyContinue)) { throw 'Install Microsoft App Installer (winget), then rerun.' }
foreach ($id in '7zip.7zip', 'Git.Git', 'GitHub.cli', 'jdx.mise', 'Starship.Starship') { Install-App $id }
Refresh-Path
try { Install-Sdks } catch { $failures.Add($_.Exception.Message) }

$profileFile = $PROFILE.CurrentUserAllHosts
$marker = '# workstation-bootstrap'
if (!(Test-Path $profileFile) -or !(Select-String -LiteralPath $profileFile -SimpleMatch $marker -Quiet)) {
    New-Item -Type Directory -Force (Split-Path $profileFile) | Out-Null
    @'

# workstation-bootstrap
if (Get-Command mise -ErrorAction SilentlyContinue) { mise activate pwsh | Out-String | Invoke-Expression }
if (Get-Command starship -ErrorAction SilentlyContinue) { starship init powershell | Out-String | Invoke-Expression }
'@ | Add-Content -LiteralPath $profileFile
}
$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($codex) { & $codex.Source --version }
if (!$codex -or $LASTEXITCODE -ne 0) {
    $installer = Join-Path ([IO.Path]::GetTempPath()) ("codex-" + [guid]::NewGuid() + ".ps1")
    try {
        Invoke-WebRequest -UseBasicParsing 'https://chatgpt.com/codex/install.ps1' -OutFile $installer
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
        if ($LASTEXITCODE -ne 0) { throw "installer exit $LASTEXITCODE" }
    } catch { $failures.Add("Codex CLI: $_") }
    finally { Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue }
}
Install-App 'Anthropic.ClaudeCode'
Install-App 'Google.AntigravityCLI'
Install-App 'Google.Chrome'
Install-App 'SublimeHQ.SublimeText.4'
function Install-Magpie {
    $dir = if ($AppRoot) { Join-Path $AppRoot 'magpie' } else { Join-Path $env:LOCALAPPDATA 'Programs\magpie' }
    $exe = Join-Path $dir 'magpie.exe'
    if (!(Test-Path -LiteralPath $exe -PathType Leaf) -and !(Get-Command magpie.exe -ErrorAction SilentlyContinue)) {
        $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        $cpu = @{ X64='amd64'; Arm64='arm64' }[$arch]
        if (!$cpu) { throw "No magpie release for $arch" }
        New-Item -ItemType Directory -Force $dir | Out-Null
        Invoke-WebRequest -UseBasicParsing "https://github.com/yetone/magpie-releases/releases/latest/download/magpie-windows-$cpu.exe" -OutFile "$exe.partial"
        Move-Item -Force "$exe.partial" $exe
    }
    if (Test-Path -LiteralPath $exe) {
        $menu = [Environment]::GetFolderPath('Programs')
        $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $menu 'magpie.lnk'))
        $shortcut.TargetPath = $exe
        $shortcut.Save()
    }
}
try { Install-Magpie } catch { $failures.Add("magpie: $_") }
if ($Desktop) {
    foreach ($id in 'qishibo.AnotherRedisDesktopManager','t8y2.DBX','Google.Antigravity','Anthropic.Claude','Obsidian.Obsidian','T3Tools.T3Code','ZedIndustries.Zed','Bruno.Bruno',
        'Zulip.Zulip','ClashVergeRev.ClashVergeRev','Tailscale.Tailscale','Microsoft.VisualStudioCode','JetBrains.Toolbox') { Install-App $id }
    Install-App '9NT1R1C2HH7J' 'msstore' # ChatGPT
    Install-App '9NRX63209R7B' 'msstore' # Outlook
    Write-Output 'Manual if needed: select the Hillstone Secure Connect client supplied for your VPN gateway.'
}
if ($failures.Count) { throw ("Retry or install manually: " + ($failures -join ', ')) }
Write-Output 'Open a new PowerShell session to load the prompt and SDKs.'
