[CmdletBinding()]
param([switch]$Plan, [switch]$Desktop, [switch]$SdkOnly)
$ErrorActionPreference = 'Stop'
if ($Desktop -and $SdkOnly) { throw 'Choose one mode.' }
Write-Output 'Windows: mise; JDK 8, 17 (global), 25; Maven 3.6.3; Node 24; Python 3.14.'
if (!$SdkOnly) { Write-Output 'WSL (Ubuntu on a fresh install), Git, Starship, zoxide, Codex CLI, Claude Code, Antigravity CLI (agy).' }
if ($Desktop) { Write-Output 'Install desktop applications including Antigravity Desktop and Claude Desktop.' }
if ($Plan) { return }

function Invoke-Mise {
    & mise @args
    if ($LASTEXITCODE -ne 0) { throw "mise $args failed ($LASTEXITCODE)" }
}
function Install-Sdks {
    Push-Location $env:USERPROFILE
    try {
        Invoke-Mise install java@zulu-8 java@temurin-25
        Invoke-Mise use --global java@temurin-17 maven@3.6.3 node@24 python@3.14
        Invoke-Mise reshim
        foreach ($jdk in 'zulu-8', 'temurin-17', 'temurin-25') {
            Invoke-Mise exec "java@$jdk" -- javac -version
        }
        $version = Invoke-Mise exec -- javac -version
        if ("$version" -notmatch 'javac 17\.') { throw "Expected JDK 17, got $version" }
        Invoke-Mise exec -- cmd /d /c mvn -v
        Invoke-Mise exec -- node --version
        Invoke-Mise exec -- python --version
    } finally { Pop-Location }
}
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

    $existing = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue |
        Where-Object { $_.GetValue('DistributionName') }
    if ($existing) { Write-Output 'WSL already has a registered distribution.'; return }

    & $wsl --install -d Ubuntu --no-launch
    if ($LASTEXITCODE -eq 3010) {
        Write-Warning 'Restart Windows and rerun this script to finish Ubuntu setup.'
    } elseif ($LASTEXITCODE -ne 0) {
        throw "Ubuntu installation failed ($LASTEXITCODE). If Windows requested a restart, restart and rerun."
    } else {
        Write-Output 'Open Ubuntu with wsl -d Ubuntu to complete first-time user setup.'
    }
}
try { Install-Wsl } catch { $failures.Add("WSL: $_") }

function Install-App([string]$Id, [string]$Source = 'winget') {
    & winget install --exact --id $Id --source $Source --accept-package-agreements --accept-source-agreements
    # APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE also means already current.
    if ($LASTEXITCODE -notin 0, -1978335189, 3010) { $failures.Add("$Id ($LASTEXITCODE)") }
}
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path
}
if (!(Get-Command winget -ErrorAction SilentlyContinue)) { throw 'Install Microsoft App Installer (winget), then rerun.' }
foreach ($id in 'Git.Git', 'jdx.mise', 'Starship.Starship', 'ajeetdsouza.zoxide') { Install-App $id }
Refresh-Path
try { Install-Sdks } catch { $failures.Add($_.Exception.Message) }

$shims = Join-Path $env:LOCALAPPDATA 'mise\shims'
$userPath = [Environment]::GetEnvironmentVariable('Path','User')
if ($shims -notin ($userPath -split ';')) { [Environment]::SetEnvironmentVariable('Path', "$shims;$userPath", 'User') }
$profileFile = $PROFILE.CurrentUserAllHosts
$marker = '# workstation-bootstrap'
if (!(Test-Path $profileFile) -or !(Select-String -LiteralPath $profileFile -SimpleMatch $marker -Quiet)) {
    New-Item -Type Directory -Force (Split-Path $profileFile) | Out-Null
    @'

# workstation-bootstrap
if (Get-Command mise -ErrorAction SilentlyContinue) { mise activate pwsh | Out-String | Invoke-Expression }
if (Get-Command zoxide -ErrorAction SilentlyContinue) { zoxide init powershell | Out-String | Invoke-Expression }
if (Get-Command starship -ErrorAction SilentlyContinue) { starship init powershell | Out-String | Invoke-Expression }
'@ | Add-Content -LiteralPath $profileFile
}
$installer = Join-Path ([IO.Path]::GetTempPath()) ("codex-" + [guid]::NewGuid() + ".ps1")
try {
    Invoke-WebRequest -UseBasicParsing 'https://chatgpt.com/codex/install.ps1' -OutFile $installer
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
    if ($LASTEXITCODE -ne 0) { throw "installer exit $LASTEXITCODE" }
} catch { $failures.Add("Codex CLI: $_") }
finally { Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue }
Install-App 'Anthropic.ClaudeCode'
Install-App 'Google.AntigravityCLI'
if ($Desktop) {
    foreach ($id in 'Google.Antigravity','Anthropic.Claude','Obsidian.Obsidian','T3Tools.T3Code','ZedIndustries.Zed','Bruno.Bruno',
        'Zulip.Zulip','Microsoft.VisualStudioCode','JetBrains.Toolbox') { Install-App $id }
    Install-App '9NT1R1C2HH7J' 'msstore' # ChatGPT
    Install-App '9NRX63209R7B' 'msstore' # Outlook
    Write-Output 'Manual install: magpie for Windows from https://github.com/yetone/magpie-releases/releases'
}
if ($failures.Count) { throw ("Retry or install manually: " + ($failures -join ', ')) }
Write-Output 'Open a new PowerShell session to load the prompt and SDKs.'
