function Invoke-WPFUnInstall {
    param(
        [Parameter(Mandatory=$false)]
        [PSObject[]]$PackagesToUninstall = $($sync.selectedApps | Foreach-Object { $sync.configs.applicationsHashtable.$_ })
    )
    <#

    .SYNOPSIS
        Uninstalls the selected programs
    #>

    if ($PackagesToUninstall.Count -eq 0) {
        $WarningMsg = "Please select the program(s) to uninstall"
        Show-WinUtilMessage -Message $WarningMsg -Title "WinUtil" -Button "OK" -Icon "Warning"
        return
    }

    $ButtonType = "YesNo"
    $MessageboxTitle = "Are you sure?"
    $Messageboxbody = Get-WinUtilLocalizedString "This will uninstall the following applications: `n {0}" -Arguments ($PackagesToUninstall | Select-Object Name, Description | Out-String)
    $MessageIcon = "Information"

    $confirm = Show-WinUtilMessage -Message $Messageboxbody -Title $MessageboxTitle -Button $ButtonType -Icon $MessageIcon

    if ($confirm -ne "Yes") { return }

    $ManagerPreference = $sync.preferences.packagemanager
    Write-WinUtilLog -Component "Uninstall" -Message "Uninstall requested for $(@($PackagesToUninstall).Count) selected package(s) using preference: $ManagerPreference"
    $packageSummary = Get-WinUtilPackageLogSummary -Packages $PackagesToUninstall -Preference $ManagerPreference
    Write-WinUtilLog -Component "Uninstall" -Message "Uninstall selected package(s): $($packageSummary -join '; ')"

    Start-WinUtilJob -Name "Uninstall" -Description "Uninstalling apps" -DisableAppList -QueueIfBusy -Parameters @{
        PackagesToUninstall = $PackagesToUninstall
        ManagerPreference = $ManagerPreference
    } -ScriptBlock {
        param($PackagesToUninstall, $ManagerPreference)

        $packagesSorted = Get-WinUtilSelectedPackages -PackageList $PackagesToUninstall -Preference $ManagerPreference -Action Uninstall
        $packagesWinget = $packagesSorted['Winget']
        $packagesChoco = $packagesSorted['Choco']
        $directPackages = @($PackagesToUninstall | Where-Object { $_.github })
        $totalPackages = @($packagesWinget).Count + @($packagesChoco).Count + $directPackages.Count
        $completedPackages = 0
        Write-WinUtilLog -Component "Uninstall" -Message "Uninstall package manager split: winget=$(@($packagesWinget).Count), choco=$(@($packagesChoco).Count), github=$($directPackages.Count)"

        if ($packagesWinget -contains "Microsoft.Edge") {
            New-Item -Path "$Env:SystemRoot\SystemApps\Microsoft.MicrosoftEdge_8wekyb3d8bbwe\MicrosoftEdge.exe" -Force | Out-Null
        }

        $results = @()

        if ($packagesWinget.Count -gt 0) {
            foreach ($program in $packagesWinget) {
                $position = $completedPackages + 1
                Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalling {0} ({1}/{2})" -Arguments $program, $position, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))

                $results += Measure-WinUtilStep -Scope "Uninstall" -Name "winget $program" -ScriptBlock {
                    Install-WinUtilProgramWinget -Action Uninstall -Programs @($program)
                }
                $completedPackages++
                Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalled {0} ({1}/{2})" -Arguments $program, $completedPackages, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))
            }
        }

        if ($packagesChoco.Count -gt 0) {
            $position = $completedPackages + 1
            Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalling Chocolatey packages ({0}/{1})" -Arguments $position, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))

            $chocoBase = [int](($completedPackages / $totalPackages) * 100)
            $chocoSpan = [int]((@($packagesChoco).Count / $totalPackages) * 100)
            $results += Measure-WinUtilStep -Scope "Uninstall" -Name "choco $($packagesChoco -join ', ')" -ScriptBlock {
                Install-WinUtilProgramChoco -Action Uninstall -Programs $packagesChoco -ProgressBase $chocoBase -ProgressSpan $chocoSpan
            }
            $completedPackages += @($packagesChoco).Count
            Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalled Chocolatey packages ({0}/{1})" -Arguments $completedPackages, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))
        }

        foreach ($app in $directPackages) {
            $position = $completedPackages + 1
            $appName = if ($app.content) { [string]$app.content } else { [string]$app.github.repo }
            Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalling {0} ({1}/{2})" -Arguments $appName, $position, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))
            $results += Measure-WinUtilStep -Scope "Uninstall" -Name "github $($app.github.repo)" -ScriptBlock {
                Install-WinUtilGitHubApp -Package $app -Action Uninstall
            }
            $completedPackages++
            Step-WinUtilJob -Status (Get-WinUtilLocalizedString "Uninstalled {0} ({1}/{2})" -Arguments $appName, $completedPackages, $totalPackages) -Percent ([int](($completedPackages / $totalPackages) * 100))
        }

        Complete-WinUtilPackageRun -Action "Uninstall" -Results $results
    }
}
