function Get-WinUtilPreferencePath {
    <#
        .SYNOPSIS
            Returns the registry key where WinUtil keeps user preferences between runs
    #>

    return "HKCU:\Software\WinUtil\Preferences"
}

function Get-WinUtilPreferenceValue {
    <#
        .SYNOPSIS
            Reads a persisted preference value, returning the default when it is missing

        .PARAMETER Name
            The registry value name

        .PARAMETER Default
            The value returned when the preference has not been saved yet
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        $Default = $null
    )

    try {
        $path = Get-WinUtilPreferencePath
        if (Test-Path -LiteralPath $path) {
            $item = Get-ItemProperty -LiteralPath $path -ErrorAction Stop
            $property = $item.PSObject.Properties[$Name]
            if ($null -ne $property -and $null -ne $property.Value -and "$($property.Value)" -ne "") {
                return $property.Value
            }
        }
    } catch {
        # A locked or missing key reads as an unset preference
    }

    return $Default
}

function Set-WinUtilPreferenceValue {
    <#
        .SYNOPSIS
            Saves a preference value so it survives a restart of WinUtil

        .PARAMETER Name
            The registry value name

        .PARAMETER Value
            The value to store as a string
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Value
    )

    try {
        $path = Get-WinUtilPreferencePath
        if (-not (Test-Path -LiteralPath $path)) {
            $null = New-Item -Path $path -Force -ErrorAction Stop
        }
        $null = New-ItemProperty -Path $path -Name $Name -Value $Value -PropertyType String -Force -ErrorAction Stop
        return $true
    } catch {
        if (Get-Command Write-WinUtilLog -ErrorAction SilentlyContinue) {
            Write-WinUtilLog -Level "WARN" -Component "Preferences" -Message "Unable to save preference '$Name': $($_.Exception.Message)"
        }
        return $false
    }
}

function Get-WinUtilLanguage {
    <#
        .SYNOPSIS
            Returns the active interface language code (ru or en)
    #>

    if ($null -ne $sync -and $sync -is [System.Collections.IDictionary] -and $sync.Contains("Localization") -and $null -ne $sync.Localization -and $sync.Localization.Language) {
        return [string]$sync.Localization.Language
    }

    return "en"
}

function Get-WinUtilLocalizedString {
    <#
        .SYNOPSIS
            Translates an English UI string into the active language, with English as fallback

        .DESCRIPTION
            The lookup key is the English source text, so an untranslated string still reads
            naturally. Placeholders such as {0} are filled with Arguments after translation.
            Without an initialized localization state the input is returned unchanged, which
            keeps unit tests that load single functions independent of the language setup.

        .PARAMETER Text
            The English source text, also used as the dictionary key

        .PARAMETER Arguments
            Values for the {0}, {1}, ... placeholders of the template
    #>
    param(
        [Parameter(Position = 0)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text,

        [Parameter(Position = 1)]
        [object[]]$Arguments
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return $Text
    }

    $result = $Text
    if ($null -ne $sync -and $sync -is [System.Collections.IDictionary] -and $sync.Contains("Localization") -and $null -ne $sync.Localization) {
        $localization = $sync.Localization
        if ($localization.Language -eq "ru" -and $null -ne $localization.Strings) {
            $normalizedText = $Text -replace "`r`n", "`n" -replace "`r", "`n"
            if ($localization.Strings.ContainsKey($normalizedText)) {
                $translated = $localization.Strings[$normalizedText]
                if ($null -ne $translated -and "$translated" -ne "") {
                    $result = [string]$translated
                }
            }
        }
    }

    if ($null -ne $Arguments -and $Arguments.Count -gt 0) {
        try {
            $result = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, $result, $Arguments)
        } catch {
            # Keep the unformatted text when a template does not match its arguments
        }
    }

    return $result
}

function Get-WinUtilJobDisplayName {
    <#
        .SYNOPSIS
            Returns the translated display name of a job for status text and the job queue

        .PARAMETER Name
            The internal job name
    #>
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Name
    )

    if ([string]::IsNullOrEmpty($Name)) {
        return $Name
    }

    return Get-WinUtilLocalizedString -Text $Name
}

function Get-WinUtilAppCategoryName {
    <#
        .SYNOPSIS
            Returns the application category name used by the active language config

        .PARAMETER Category
            The English application category name
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Category
    )

    if ($null -ne $sync -and $sync -is [System.Collections.IDictionary] -and $sync.Contains("Localization") -and $null -ne $sync.Localization -and $sync.Localization.Language -eq "ru") {
        return Get-WinUtilLocalizedString -Text "AppCategory.$Category"
    }

    return $Category
}

function Get-WinUtilFontScaleLimit {
    <#
        .SYNOPSIS
            Returns the minimum or maximum supported font scale factor

        .PARAMETER Bound
            Minimum or Maximum
    #>
    param(
        [Parameter(Mandatory)]
        [ValidateSet("Minimum", "Maximum")]
        [string]$Bound
    )

    if ($Bound -eq "Minimum") {
        return 0.75
    }

    return 2.5
}

function Get-WinUtilValidFontScale {
    <#
        .SYNOPSIS
            Clamps and rounds a font scale factor to the supported range

        .PARAMETER ScaleFactor
            The requested scale factor
    #>
    param(
        [double]$ScaleFactor = 1.0
    )

    if ([double]::IsNaN($ScaleFactor) -or [double]::IsInfinity($ScaleFactor)) {
        return 1.0
    }

    $minimum = Get-WinUtilFontScaleLimit -Bound "Minimum"
    $maximum = Get-WinUtilFontScaleLimit -Bound "Maximum"
    if ($ScaleFactor -lt $minimum) { $ScaleFactor = $minimum }
    if ($ScaleFactor -gt $maximum) { $ScaleFactor = $maximum }
    return [math]::Round($ScaleFactor, 2)
}

function Get-WinUtilSavedFontScale {
    <#
        .SYNOPSIS
            Reads the saved font scale factor, falling back to 100 percent
    #>

    $raw = Get-WinUtilPreferenceValue -Name "FontScaleFactor" -Default "1.0"
    $scaleFactor = 1.0
    try {
        $scaleFactor = [double]::Parse([string]$raw, [System.Globalization.CultureInfo]::InvariantCulture)
    } catch {
        $scaleFactor = 1.0
    }

    return Get-WinUtilValidFontScale -ScaleFactor $scaleFactor
}

function Save-WinUtilFontScalePreference {
    <#
        .SYNOPSIS
            Stores the chosen font scale factor for the next start

        .PARAMETER ScaleFactor
            The scale factor to persist
    #>
    param(
        [Parameter(Mandatory)]
        [double]$ScaleFactor
    )

    $limited = Get-WinUtilValidFontScale -ScaleFactor $ScaleFactor
    if ($null -ne $sync -and $sync -is [System.Collections.IDictionary] -and $sync.Contains("preferences") -and $null -ne $sync.preferences) {
        $sync.preferences.fontscale = $limited
    }
    $text = $limited.ToString("0.##", [System.Globalization.CultureInfo]::InvariantCulture)
    $null = Set-WinUtilPreferenceValue -Name "FontScaleFactor" -Value $text
}

function Initialize-WinUtilLocalization {
    <#
        .SYNOPSIS
            Loads the saved language, picks the matching configs and builds the string dictionary

        .DESCRIPTION
            Called once from main.ps1 before the config hashtables are built and before any
            session state is created, so every runspace sees the same active language.
    #>

    $language = "ru"
    $savedLanguage = [string](Get-WinUtilPreferenceValue -Name "Language" -Default "ru")
    if ($savedLanguage -in @("ru", "en")) {
        $language = $savedLanguage.ToLowerInvariant()
    }

    $strings = @{}
    $hasRussianConfigs = $sync.ContainsKey("configsRu") -and $null -ne $sync.configsRu
    if ($hasRussianConfigs -and $sync.configsRu.ContainsKey("strings") -and $null -ne $sync.configsRu.strings) {
        foreach ($property in $sync.configsRu.strings.PSObject.Properties) {
            if ($null -ne $property.Value) {
                $strings[$property.Name] = [string]$property.Value
            }
        }
    }

    if ($language -eq "ru" -and $hasRussianConfigs) {
        foreach ($configName in @("applications", "appnavigation", "appx", "feature", "tweaks")) {
            if ($sync.configsRu.ContainsKey($configName) -and $null -ne $sync.configsRu[$configName]) {
                $sync.configs[$configName] = $sync.configsRu[$configName]
            }
        }
    }

    if ($null -eq $sync.preferences) {
        $sync.preferences = @{}
    }
    $sync.preferences.language = $language
    $sync.preferences.fontscale = Get-WinUtilSavedFontScale

    $sync.Localization = @{
        Language = $language
        Strings  = $strings
    }

    return $language
}

function Invoke-WinUtilLanguageChange {
    <#
        .SYNOPSIS
            Saves a new interface language and offers to restart WinUtil to apply it

        .DESCRIPTION
            Language affects the loaded XAML and configs, so a change takes effect on the next
            start. The preference is stored immediately and the user is offered an automatic
            relaunch when WinUtil runs from a script file. A running or queued job blocks the
            restart until it has finished.

        .PARAMETER Language
            The target language code (ru or en)
    #>
    param(
        [Parameter(Mandatory)]
        [ValidateSet("ru", "en")]
        [string]$Language
    )

    $currentLanguage = Get-WinUtilLanguage
    $updateChecks = {
        if ($sync.ContainsKey("LanguageRuMenuItem") -and $null -ne $sync["LanguageRuMenuItem"]) {
            $sync["LanguageRuMenuItem"].IsChecked = ($Language -eq "ru")
        }
        if ($sync.ContainsKey("LanguageEnMenuItem") -and $null -ne $sync["LanguageEnMenuItem"]) {
            $sync["LanguageEnMenuItem"].IsChecked = ($Language -eq "en")
        }
    }

    if ($currentLanguage -eq $Language) {
        & $updateChecks
        return
    }

    $null = Set-WinUtilPreferenceValue -Name "Language" -Value $Language
    if ($sync.ContainsKey("preferences") -and $null -ne $sync.preferences) {
        $sync.preferences.language = $Language
    }
    & $updateChecks

    $hasActiveWork = $sync.ActiveJob -or ($sync.JobQueue -and $sync.JobQueue.Count -gt 0)
    if ($hasActiveWork) {
        Show-WinUtilMessage -Title (Get-WinUtilLocalizedString "Language") -Message (Get-WinUtilLocalizedString "The new interface language will be applied after WinUtil restarts. Finish or cancel the running operations first, then restart WinUtil.") -Button "OK" -Icon "Information" | Out-Null
        return
    }

    $scriptPath = $PSCommandPath
    if ([string]::IsNullOrWhiteSpace($scriptPath) -or -not (Test-Path -LiteralPath $scriptPath)) {
        Show-WinUtilMessage -Title (Get-WinUtilLocalizedString "Language") -Message (Get-WinUtilLocalizedString "The interface language has been changed. Close this window and start WinUtil again to apply it.") -Button "OK" -Icon "Information" | Out-Null
        return
    }

    $restart = Show-WinUtilMessage -Title (Get-WinUtilLocalizedString "Restart WinUtil?") -Message (Get-WinUtilLocalizedString "The interface language has been changed. Restart WinUtil now to apply it?") -Button "YesNo" -Icon "Question"
    if ("$restart" -ne "Yes") {
        return
    }

    try {
        $shellPath = (Get-Process -Id $PID).Path
        if ([string]::IsNullOrWhiteSpace($shellPath)) { $shellPath = "powershell.exe" }
        $escapedPath = $scriptPath.Replace("'", "''")
        $relaunchCommand = "& '$escapedPath'"
        $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($relaunchCommand))
        Start-Process -FilePath $shellPath -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encodedCommand) | Out-Null
    } catch {
        Show-WinUtilMessage -Title (Get-WinUtilLocalizedString "Language") -Message ((Get-WinUtilLocalizedString "WinUtil could not restart automatically. Close this window and start WinUtil again to apply the change.") + "`n`n" + $_.Exception.Message) -Button "OK" -Icon "Warning" | Out-Null
        return
    }

    $sync.ForceClose = $true
    if ($sync.ContainsKey("Form") -and $null -ne $sync.Form) {
        $sync.Form.Close()
    }
}
