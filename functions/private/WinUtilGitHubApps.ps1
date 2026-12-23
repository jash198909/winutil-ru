function Get-WinUtilGitHubAppRelease {
    <#
        .SYNOPSIS
            Finds the latest GitHub release and the asset matching a pattern

        .PARAMETER Repo
            GitHub repository in owner/name form

        .PARAMETER AssetPattern
            Wildcard pattern of the release asset file name
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Repo,

        [Parameter(Mandatory)]
        [string]$AssetPattern
    )

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {
        # Older runtimes may not expose the enum; the request below still uses the system default
    }

    $headers = @{
        'User-Agent' = 'WinUtil-RU'
        'Accept'     = 'application/vnd.github+json'
    }
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers $headers -TimeoutSec 30 -ErrorAction Stop
    $assets = @($release.assets)
    $asset = $assets | Where-Object { $_.name -like $AssetPattern } | Select-Object -First 1
    if ($null -eq $asset) {
        $available = ($assets | ForEach-Object { $_.name }) -join ', '
        throw "Release $($release.tag_name) of $Repo has no asset matching '$AssetPattern'. Available: $available"
    }

    return [pscustomobject]@{
        Release = $release
        Asset   = $asset
        Assets  = $assets
    }
}

function Test-WinUtilGitHubAppInstalled {
    <#
        .SYNOPSIS
            Checks whether a GitHub-installed application is present

        .PARAMETER Package
            The application config entry (with its github object)
    #>
    param(
        [Parameter(Mandatory)]
        $Package
    )

    $config = $Package.github
    if ($null -eq $config) {
        return $false
    }

    $type = if ($config.type) { [string]$config.type } else { "installer" }
    if ($type -eq "portableZip") {
        $folder = if ($config.folder) { [string]$config.folder } else { [string]$Package.content }
        $executable = if ($config.executable) { [string]$config.executable } else { "app.exe" }
        $exePath = Join-Path (Join-Path $env:ProgramFiles $folder) $executable
        return Test-Path -LiteralPath $exePath
    }

    if ($config.uninstallKey) {
        return Test-Path -LiteralPath ([string]$config.uninstallKey)
    }

    return $false
}

function Install-WinUtilGitHubApp {
    <#
        .SYNOPSIS
            Installs or uninstalls an application downloaded from its GitHub release

        .DESCRIPTION
            Supports a regular installer executable (run silently with installArgs, removed
            through the registry uninstall entry) and a portable zip archive extracted to
            Program Files with a Start Menu shortcut. Returns a package result object in the
            same shape as the WinGet and Chocolatey adapters.

        .PARAMETER Package
            The application config entry (with its github object)

        .PARAMETER Action
            Install or Uninstall
    #>
    param(
        [Parameter(Mandatory)]
        $Package,

        [Parameter(Mandatory)]
        [ValidateSet("Install", "Uninstall")]
        [string]$Action = "Install"
    )

    $name = if ($Package.content) { [string]$Package.content } elseif ($Package.github.repo) { [string]$Package.github.repo } else { "Unknown package" }
    $config = $Package.github
    $result = [ordered]@{
        Package  = $name
        Manager  = "github"
        Action   = $Action
        ExitCode = -1
        Outcome  = "Failed"
        Detail   = "no result"
    }

    if ($null -eq $config -or [string]::IsNullOrWhiteSpace([string]$config.repo)) {
        $result.Detail = "Missing github repository configuration."
        return [pscustomobject]$result
    }

    $type = if ($config.type) { [string]$config.type } else { "installer" }
    $folder = if ($config.folder) { [string]$config.folder } else { $name }
    $executable = if ($config.executable) { [string]$config.executable } else { "app.exe" }
    $installDir = Join-Path $env:ProgramFiles $folder
    $exePath = Join-Path $installDir $executable

    function Stop-WinUtilGitHubAppProcess {
        if (-not $config.processName) { return }
        $processName = ([string]$config.processName) -replace '\.exe$', ''
        Get-Process -Name $processName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    function Get-WinUtilGitHubStartMenuPath {
        if ($env:ProgramData) {
            return (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs')
        }
        return [Environment]::GetFolderPath('CommonPrograms')
    }

    function Remove-WinUtilGitHubAppShortcut {
        $startMenu = Get-WinUtilGitHubStartMenuPath
        if (-not $startMenu) { return }
        $shortcutFile = (($name -replace '[\\/:*?"<>|]', '_') + ".lnk")
        $shortcutPath = Join-Path $startMenu $shortcutFile
        if (Test-Path -LiteralPath $shortcutPath) {
            Remove-Item -LiteralPath $shortcutPath -Force -ErrorAction SilentlyContinue
        }
    }

    try {
        if ($Action -eq "Uninstall") {
            if ($type -eq "portableZip") {
                if (-not (Test-Path -LiteralPath $installDir)) {
                    $result.Outcome = "Skipped"
                    $result.Detail = "not installed"
                    return [pscustomobject]$result
                }
                Stop-WinUtilGitHubAppProcess
                Remove-WinUtilGitHubAppShortcut
                Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction Stop
                $result.Outcome = "Succeeded"
                $result.ExitCode = 0
                $result.Detail = "uninstalled"
                return [pscustomobject]$result
            }

            $uninstallKey = if ($config.uninstallKey) { [string]$config.uninstallKey } else { $null }
            if (-not $uninstallKey -or -not (Test-Path -LiteralPath $uninstallKey)) {
                $result.Outcome = "Skipped"
                $result.Detail = "not installed"
                return [pscustomobject]$result
            }

            $entry = Get-ItemProperty -LiteralPath $uninstallKey -ErrorAction Stop
            $uninstallCommand = if ($entry.QuietUninstallString) { [string]$entry.QuietUninstallString } elseif ($entry.UninstallString) { [string]$entry.UninstallString } else { $null }
            if ([string]::IsNullOrWhiteSpace($uninstallCommand)) {
                throw "The uninstall entry for $name has no uninstall command."
            }

            $uninstallerPath = $null
            $extraArgs = @()
            if ($uninstallCommand -match '^\s*"([^"]+)"\s*(.*)$') {
                $uninstallerPath = $Matches[1]
                if ($Matches[2]) { $extraArgs = @($Matches[2]) }
            } elseif ($uninstallCommand -match '^\s*(\S+)\s*(.*)$') {
                $uninstallerPath = $Matches[1]
                if ($Matches[2]) { $extraArgs = @($Matches[2]) }
            }
            if ((-not $uninstallerPath) -or -not (Test-Path -LiteralPath $uninstallerPath)) {
                $installLocation = if ($entry.InstallLocation) { ([string]$entry.InstallLocation).Trim('"') } else { $null }
                if ($installLocation) {
                    $candidate = Join-Path $installLocation "uninstall.exe"
                    if (Test-Path -LiteralPath $candidate) {
                        $uninstallerPath = $candidate
                        $extraArgs = @()
                    }
                }
            }
            if ((-not $uninstallerPath) -or -not (Test-Path -LiteralPath $uninstallerPath)) {
                throw "Uninstaller for $name was not found."
            }

            $uninstallArgs = @()
            if ($extraArgs.Count -gt 0) { $uninstallArgs += ($extraArgs -join ' ') }
            if ($config.uninstallArgs) { $uninstallArgs += @($config.uninstallArgs | ForEach-Object { [string]$_ }) }
            $process = Start-Process -FilePath $uninstallerPath -ArgumentList $uninstallArgs -PassThru -ErrorAction Stop

            $deadline = (Get-Date).AddSeconds(120)
            while ((Test-Path -LiteralPath $uninstallKey) -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 500
            }
            if (Test-Path -LiteralPath $uninstallKey) {
                throw "The uninstaller did not remove $name within 120 seconds."
            }

            $result.Outcome = "Succeeded"
            $result.ExitCode = 0
            $result.Detail = "uninstalled"
            return [pscustomobject]$result
        }

        # Install / upgrade
        $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("WinUtil-GitHub-" + [guid]::NewGuid().ToString("N"))
        $null = New-Item -Path $tempDir -ItemType Directory -Force
        try {
            $releaseInfo = Get-WinUtilGitHubAppRelease -Repo ([string]$config.repo) -AssetPattern ([string]$config.asset)
            Write-WinUtilLog -Component "Package" -Message "Downloading $name $($releaseInfo.Release.tag_name) from GitHub $($config.repo): $($releaseInfo.Asset.name)"

            $downloadPath = Join-Path $tempDir ([string]$releaseInfo.Asset.name)
            Invoke-WebRequest -Uri ([string]$releaseInfo.Asset.browser_download_url) -OutFile $downloadPath -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop

            if ($config.checksumAsset) {
                $checksumAsset = @($releaseInfo.Assets) | Where-Object { $_.name -eq [string]$config.checksumAsset } | Select-Object -First 1
                if ($checksumAsset) {
                    $checksumPath = Join-Path $tempDir ([string]$checksumAsset.name)
                    Invoke-WebRequest -Uri ([string]$checksumAsset.browser_download_url) -OutFile $checksumPath -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
                    $expected = $null
                    foreach ($line in @(Get-Content -LiteralPath $checksumPath -ErrorAction Stop)) {
                        if ($line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
                            if ($Matches[2] -eq [string]$releaseInfo.Asset.name) {
                                $expected = $Matches[1].ToLowerInvariant()
                                break
                            }
                        }
                    }
                    if (-not $expected) {
                        throw "Checksum for $($releaseInfo.Asset.name) was not found in $($checksumAsset.name)."
                    }
                    $actual = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256).Hash.ToLowerInvariant()
                    if ($actual -ne $expected) {
                        throw "SHA-256 mismatch for $($releaseInfo.Asset.name)."
                    }
                }
            }

            if ($type -eq "portableZip") {
                Stop-WinUtilGitHubAppProcess
                if (Test-Path -LiteralPath $installDir) {
                    Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction Stop
                }
                $null = New-Item -Path $installDir -ItemType Directory -Force
                Expand-Archive -LiteralPath $downloadPath -DestinationPath $installDir -Force -ErrorAction Stop
                if (-not (Test-Path -LiteralPath $exePath)) {
                    throw "Executable '$executable' was not found after extracting the archive."
                }

                $startMenu = Get-WinUtilGitHubStartMenuPath
                if ($startMenu) {
                    if (-not (Test-Path -LiteralPath $startMenu)) {
                        $null = New-Item -Path $startMenu -ItemType Directory -Force
                    }
                    $shortcutFile = (($name -replace '[\\/:*?"<>|]', '_') + ".lnk")
                    $shortcutPath = Join-Path $startMenu $shortcutFile
                    $shell = New-Object -ComObject WScript.Shell
                    $shortcut = $shell.CreateShortcut($shortcutPath)
                    $shortcut.TargetPath = $exePath
                    $shortcut.WorkingDirectory = $installDir
                    $shortcut.IconLocation = "$exePath,0"
                    $shortcut.Description = $name
                    $shortcut.Save()
                }

                $result.Outcome = "Succeeded"
                $result.ExitCode = 0
                $result.Detail = "installed from GitHub release $($releaseInfo.Release.tag_name) to $installDir"
                return [pscustomobject]$result
            }

            $installArgs = @()
            if ($config.installArgs) { $installArgs = @($config.installArgs | ForEach-Object { [string]$_ }) }
            $process = Start-Process -FilePath $downloadPath -ArgumentList $installArgs -Wait -PassThru -ErrorAction Stop
            $exitCode = $process.ExitCode
            $result.ExitCode = $exitCode
            if ($exitCode -ne 0) {
                $result.Outcome = "Failed"
                $result.Detail = "Installer exited with code $exitCode."
            } elseif (-not (Test-WinUtilGitHubAppInstalled -Package $Package)) {
                $result.Outcome = "Failed"
                $result.Detail = "Installer finished but $name was not detected."
            } else {
                $result.Outcome = "Succeeded"
                $result.Detail = "installed from GitHub release $($releaseInfo.Release.tag_name)"
            }
            return [pscustomobject]$result
        } finally {
            if (Test-Path -LiteralPath $tempDir) {
                Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {
        $result.Outcome = "Failed"
        $result.Detail = $_.Exception.Message
        Write-WinUtilLog -Level "ERROR" -Component "Package" -Message "$Action github package failed: $name ($($_.Exception.Message))"
        return [pscustomobject]$result
    }
}
