#===========================================================================
# Tests - Applications installed straight from GitHub releases
#===========================================================================

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
    . (Join-Path $script:repoRoot "functions\private\WinUtilLocalization.ps1")
    . (Join-Path $script:repoRoot "functions\private\WinUtilGitHubApps.ps1")

    function Write-WinUtilLog {
        param($Level, $Component, $Message)
    }
}

Describe "Get-WinUtilGitHubAppRelease" {
    It "picks the asset matching the application pattern from the latest release" {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                tag_name = "v1.2.3"
                assets = @(
                    [pscustomobject]@{ name = "App_1.2.3_arm64-setup.exe"; browser_download_url = "https://example.test/arm64"; size = 1 }
                    [pscustomobject]@{ name = "App_1.2.3_x64-setup.exe"; browser_download_url = "https://example.test/x64"; size = 2 }
                    [pscustomobject]@{ name = "SHA256SUMS.txt"; browser_download_url = "https://example.test/sums"; size = 3 }
                )
            }
        }

        $release = Get-WinUtilGitHubAppRelease -Repo "owner/app" -AssetPattern "App_*_x64-setup.exe"

        $release.Release.tag_name | Should -Be "v1.2.3"
        $release.Asset.name | Should -Be "App_1.2.3_x64-setup.exe"
        $release.Asset.browser_download_url | Should -Be "https://example.test/x64"
        @($release.Assets).Count | Should -Be 3
    }

    It "throws a descriptive error when the release has no matching asset" {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                tag_name = "v1.0.0"
                assets = @([pscustomobject]@{ name = "other.zip"; browser_download_url = "https://example.test/other"; size = 1 })
            }
        }

        { Get-WinUtilGitHubAppRelease -Repo "owner/app" -AssetPattern "missing-*.exe" } |
            Should -Throw "*no asset matching*Available: other.zip*"
    }
}

Describe "GitHub applications" {
    BeforeEach {
        $script:oldProgramFiles = $env:ProgramFiles
        $script:oldProgramData = $env:ProgramData
        $script:tempProgramFiles = Join-Path $TestDrive "ProgramFiles"
        $script:tempProgramData = Join-Path $TestDrive "ProgramData"
        $null = New-Item -Path $script:tempProgramFiles -ItemType Directory -Force
        $null = New-Item -Path $script:tempProgramData -ItemType Directory -Force
        $env:ProgramFiles = $script:tempProgramFiles
        $env:ProgramData = $script:tempProgramData

        $script:portablePackage = [pscustomobject]@{
            content = "Test Portable App"
            github = [pscustomobject]@{
                repo = "owner/test-portable"
                asset = "Test-Portable-*.zip"
                type = "portableZip"
                folder = "Test Portable App"
                executable = "app.exe"
                processName = "test-portable-not-running"
            }
        }
        $script:installerPackage = [pscustomobject]@{
            content = "Test Installer App"
            github = [pscustomobject]@{
                repo = "owner/test-installer"
                asset = "Test-Installer-*-setup.exe"
                type = "installer"
                installArgs = @("/S")
            }
        }
    }

    AfterEach {
        $env:ProgramFiles = $script:oldProgramFiles
        $env:ProgramData = $script:oldProgramData
    }

    It "reports portable and installer apps as installed from their install markers" {
        Test-WinUtilGitHubAppInstalled -Package $script:portablePackage | Should -BeFalse
        $portableDir = Join-Path $script:tempProgramFiles "Test Portable App"
        $null = New-Item -Path $portableDir -ItemType Directory -Force
        Set-Content -Path (Join-Path $portableDir "app.exe") -Value "dummy"
        Test-WinUtilGitHubAppInstalled -Package $script:portablePackage | Should -BeTrue

        $installerKey = "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TestInstallerApp"
        $script:installerPackage.github | Add-Member -NotePropertyName uninstallKey -NotePropertyValue $installerKey
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $installerKey }
        Test-WinUtilGitHubAppInstalled -Package $script:installerPackage | Should -BeTrue
    }

    It "extracts a portable zip, creates a Start Menu shortcut, and removes both on uninstall" {
        $sourceDir = Join-Path $TestDrive "portable-source"
        $null = New-Item -Path $sourceDir -ItemType Directory -Force
        Set-Content -Path (Join-Path $sourceDir "app.exe") -Value "dummy"
        Set-Content -Path (Join-Path $sourceDir "library.dll") -Value "dummy"
        $script:fakeZip = Join-Path $TestDrive "Test-Portable-1.0.0.zip"
        Compress-Archive -Path (Join-Path $sourceDir "*") -DestinationPath $script:fakeZip -Force

        Mock Get-WinUtilGitHubAppRelease {
            [pscustomobject]@{
                Release = [pscustomobject]@{ tag_name = "v1.0.0" }
                Asset = [pscustomobject]@{ name = "Test-Portable-1.0.0.zip"; browser_download_url = "https://example.test/portable.zip"; size = 1 }
                Assets = @()
            }
        }
        Mock Invoke-WebRequest { param($Uri, $OutFile) Copy-Item -LiteralPath $script:fakeZip -Destination $OutFile -Force }

        $result = Install-WinUtilGitHubApp -Package $script:portablePackage -Action Install
        $result.Outcome | Should -Be "Succeeded"
        $result.Detail | Should -Match "v1.0.0"

        $installDir = Join-Path $script:tempProgramFiles "Test Portable App"
        Test-Path -LiteralPath (Join-Path $installDir "app.exe") | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $installDir "library.dll") | Should -BeTrue
        $shortcutPath = Join-Path $script:tempProgramData "Microsoft\Windows\Start Menu\Programs\Test Portable App.lnk"
        Test-Path -LiteralPath $shortcutPath | Should -BeTrue
        Test-WinUtilGitHubAppInstalled -Package $script:portablePackage | Should -BeTrue

        $uninstall = Install-WinUtilGitHubApp -Package $script:portablePackage -Action Uninstall
        $uninstall.Outcome | Should -Be "Succeeded"
        Test-Path -LiteralPath $installDir | Should -BeFalse
        Test-Path -LiteralPath $shortcutPath | Should -BeFalse
        Test-WinUtilGitHubAppInstalled -Package $script:portablePackage | Should -BeFalse

        $again = Install-WinUtilGitHubApp -Package $script:portablePackage -Action Uninstall
        $again.Outcome | Should -Be "Skipped"
    }

    It "runs an installer release with its silent arguments and reports a failing exit code" {
        $script:fakeInstaller = Join-Path $TestDrive "Test-Installer-1.0.0-setup.exe"
        Set-Content -Path $script:fakeInstaller -Value "dummy"
        Mock Get-WinUtilGitHubAppRelease {
            [pscustomobject]@{
                Release = [pscustomobject]@{ tag_name = "v1.0.0" }
                Asset = [pscustomobject]@{ name = "Test-Installer-1.0.0-setup.exe"; browser_download_url = "https://example.test/setup.exe"; size = 1 }
                Assets = @()
            }
        }
        Mock Invoke-WebRequest { param($Uri, $OutFile) Copy-Item -LiteralPath $script:fakeInstaller -Destination $OutFile -Force }
        $script:startedArguments = $null
        Mock Start-Process {
            param($FilePath, $ArgumentList)
            $script:startedArguments = @($ArgumentList)
            return [pscustomobject]@{ ExitCode = 137 }
        }

        $result = Install-WinUtilGitHubApp -Package $script:installerPackage -Action Install

        $result.Outcome | Should -Be "Failed"
        $result.ExitCode | Should -Be 137
        $result.Detail | Should -Match "exited with code 137"
        $script:startedArguments | Should -Be @("/S")
    }

    It "includes the two bundled GitHub applications in both application configs" {
        foreach ($relative in @("config\applications.json", "localization\ru\applications.json")) {
            $apps = Get-Content -Path (Join-Path $script:repoRoot $relative) -Raw -Encoding UTF8 | ConvertFrom-Json
            $apps.argus.github.repo | Should -Be "Ray-lea/Argus"
            $apps.argus.github.asset | Should -Be "Argus_*_x64-setup.exe"
            $apps.argus.github.installArgs | Should -Contain "/S"
            $apps.k2fpsmonitor.github.repo | Should -Be "jash198909/K2-FPS-System-Monitor"
            $apps.k2fpsmonitor.github.asset | Should -Be "K2-FPS-System-Monitor-*-portable.zip"
            $apps.k2fpsmonitor.github.executable | Should -Be "K2.exe"
        }
        Test-Path -LiteralPath (Join-Path $script:repoRoot "config\icons\argus.png") | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:repoRoot "config\icons\k2fpsmonitor.png") | Should -BeTrue
    }
}
