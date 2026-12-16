#===========================================================================
# Tests - Russian localization and font scale preferences
#===========================================================================

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
    . (Join-Path $script:repoRoot "functions\private\WinUtilLocalization.ps1")

    function Write-WinUtilLog {
        param($Level, $Component, $Message)
    }

    function script:Get-RuString {
        param([string]$Key)
        return [string]$script:ruStrings.PSObject.Properties[$Key].Value
    }

    $script:ruRoot = Join-Path $script:repoRoot "localization\ru"
    $script:ruStrings = Get-Content -Path (Join-Path $script:ruRoot "strings.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:ruApplications = Get-Content -Path (Join-Path $script:ruRoot "applications.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:ruTweaks = Get-Content -Path (Join-Path $script:ruRoot "tweaks.json") -Raw -Encoding UTF8 | ConvertFrom-Json
}

Describe "Russian localization assets" {
    It "parses every Russian config and the string dictionary" {
        foreach ($name in @("applications.json", "appnavigation.json", "appx.json", "feature.json", "tweaks.json", "strings.json")) {
            $path = Join-Path $script:ruRoot $name
            Test-Path -LiteralPath $path | Should -BeTrue
            { Get-Content -Path $path -Raw -Encoding UTF8 | ConvertFrom-Json } | Should -Not -Throw
        }
    }

    It "keeps application categories aligned with the chip translations" {
        $categories = @($script:ruApplications.PSObject.Properties | ForEach-Object { $_.Value.Category } | Sort-Object -Unique)
        $categories.Count | Should -BeGreaterThan 0
        foreach ($category in @("Browsers", "Communications", "Development", "Document", "Games", "Microsoft Tools", "Multimedia Tools", "Pro Tools", "Selfhosted Tools", "Utilities")) {
            $translated = Get-RuString "AppCategory.$category"
            $translated | Should -Not -BeNullOrEmpty
            # Every chip translation must match an actual category in the Russian applications config
            $categories | Should -Contain $translated
        }
    }

    It "separates Russian DNS combo items explicitly so multi-word labels survive" {
        $items = @($script:ruTweaks.WPFchangedns.ComboItems -split "\|")
        $items | Should -Contain (Get-RuString "Default")
        $items | Should -Contain (Get-RuString "Fastest")
        $items | Should -Contain "DHCP"
        $items | Should -Contain "Google"
        $items.Count | Should -Be 11
        # The default label contains a space, which only survives because the list is pipe separated
        (Get-RuString "Default") | Should -Match "\s"
    }

    It "provides the localized labels the PowerShell code maps back to canonical values" {
        $tweakCategories = @($script:ruTweaks.PSObject.Properties | ForEach-Object { $_.Value.category } | Sort-Object -Unique)
        foreach ($category in @("Essential Tweaks", "Customize Preferences", "z__Advanced Tweaks - CAUTION", "Performance Plans - NOT FOR LAPTOPS")) {
            $translated = Get-RuString $category
            $translated | Should -Not -BeNullOrEmpty
            $translated | Should -Not -Be $category
            $tweakCategories | Should -Contain $translated
        }
        (Get-RuString "Installing {0} ({1}/{2})") | Should -Not -Be "Installing {0} ({1}/{2})"
        $script:ruStrings.PSObject.Properties["Selected Apps: {0}"].Value | Should -Not -Be $null
        $script:ruStrings.PSObject.Properties["Preset key: {0}"].Value | Should -Not -Be $null
    }

    It "defines the language menu and the extended font slider in both XAML files" {
        foreach ($xamlFile in @("xaml\inputXML.xaml", "localization\ru\inputXML.xaml")) {
            [xml]$xaml = Get-Content -Path (Join-Path $script:repoRoot $xamlFile) -Raw -Encoding UTF8
            @($xaml.SelectNodes('//*[@Name="LanguageRuMenuItem"]')).Count | Should -Be 1
            @($xaml.SelectNodes('//*[@Name="LanguageEnMenuItem"]')).Count | Should -Be 1

            $slider = $xaml.SelectSingleNode('//*[@Name="FontScalingSlider"]')
            $slider | Should -Not -BeNullOrEmpty
            $slider.GetAttribute("Minimum") | Should -Be "0.75"
            $slider.GetAttribute("Maximum") | Should -Be "2.5"
            $slider.GetAttribute("TickFrequency") | Should -Be "0.05"
            $slider.GetAttribute("SmallChange") | Should -Be "0.05"
            $slider.GetAttribute("IsSnapToTickEnabled") | Should -Be "True"
        }
    }
}

Describe "Initialize-WinUtilLocalization" {
    BeforeEach {
        $script:savedLanguage = "ru"
        $script:savedFontScale = "1.5"
        $script:englishApplications = [pscustomobject]@{ WPFInstallApp = [pscustomobject]@{ Content = "English app" } }
        $script:russianApplications = [pscustomobject]@{ WPFInstallApp = [pscustomobject]@{ Content = (Get-RuString "AppCategory.Browsers") } }
        $script:sync = [Hashtable]::Synchronized(@{
            preferences = @{}
            configs = @{
                applications = $script:englishApplications
                appx = [pscustomobject]@{}
            }
            configsRu = @{
                applications = $script:russianApplications
                appnavigation = [pscustomobject]@{}
                appx = [pscustomobject]@{}
                feature = [pscustomobject]@{}
                tweaks = [pscustomobject]@{}
                strings = $script:ruStrings
            }
        })
        $global:sync = $script:sync

        Mock Get-WinUtilPreferenceValue {
            param($Name, $Default)
            if ($Name -eq "Language") { return $script:savedLanguage }
            if ($Name -eq "FontScaleFactor") { return $script:savedFontScale }
            return $Default
        }
    }

    AfterEach {
        Remove-Variable -Name sync -Scope Global -ErrorAction SilentlyContinue
    }

    It "defaults to Russian and activates the Russian configs and strings" {
        Initialize-WinUtilLocalization | Should -Be "ru"

        $script:sync.Localization.Language | Should -Be "ru"
        $script:sync.configs.applications.WPFInstallApp.Content | Should -Be $script:russianApplications.WPFInstallApp.Content
        $script:sync.preferences.fontscale | Should -Be 1.5
        $expectedSelected = [string]::Format((Get-RuString "Selected Apps: {0}"), 2)
        Get-WinUtilLocalizedString "Selected Apps: {0}" -Arguments 2 | Should -Be $expectedSelected
        Get-WinUtilLocalizedString "No translation for this" | Should -Be "No translation for this"
        Get-WinUtilJobDisplayName -Name "Install" | Should -Be (Get-RuString "Install")
        Get-WinUtilAppCategoryName -Category "Browsers" | Should -Be (Get-RuString "AppCategory.Browsers")
    }

    It "keeps English configs and source strings when English is saved" {
        $script:savedLanguage = "en"
        Initialize-WinUtilLocalization | Should -Be "en"

        $script:sync.Localization.Language | Should -Be "en"
        $script:sync.configs.applications.WPFInstallApp.Content | Should -Be "English app"
        Get-WinUtilLocalizedString "Selected Apps: {0}" -Arguments 2 | Should -Be "Selected Apps: 2"
        Get-WinUtilLocalizedString "No translation for this" | Should -Be "No translation for this"
        Get-WinUtilAppCategoryName -Category "Browsers" | Should -Be "Browsers"
        Get-WinUtilJobDisplayName -Name "Install" | Should -Be "Install"
    }

    It "falls back to Russian for an unknown saved language" {
        $script:savedLanguage = "de"
        Initialize-WinUtilLocalization | Should -Be "ru"
        $script:sync.Localization.Language | Should -Be "ru"
    }

    It "formats templates with invariant culture and leaves unknown strings alone" {
        Initialize-WinUtilLocalization | Should -Be "ru"
        $expected = [string]::Format((Get-RuString "Installing {0} ({1}/{2})"), "7zip", 1, 3)
        Get-WinUtilLocalizedString "Installing {0} ({1}/{2})" -Arguments "7zip", 1, 3 | Should -Be $expected
        Get-WinUtilLocalizedString "Plain text" | Should -Be "Plain text"
    }
}

Describe "Font scale preference" {
    BeforeEach {
        $script:sync = [Hashtable]::Synchronized(@{ preferences = @{} })
        $global:sync = $script:sync
        $script:savedPreferences = @{}
        Mock Set-WinUtilPreferenceValue {
            param($Name, $Value)
            $script:savedPreferences[$Name] = $Value
            return $true
        }
    }

    AfterEach {
        Remove-Variable -Name sync -Scope Global -ErrorAction SilentlyContinue
    }

    It "clamps and rounds the scale to the supported range" {
        Get-WinUtilValidFontScale -ScaleFactor 0.1 | Should -Be 0.75
        Get-WinUtilValidFontScale -ScaleFactor 9 | Should -Be 2.5
        Get-WinUtilValidFontScale -ScaleFactor 1.337 | Should -Be 1.34
        Get-WinUtilFontScaleLimit -Bound "Minimum" | Should -Be 0.75
        Get-WinUtilFontScaleLimit -Bound "Maximum" | Should -Be 2.5
    }

    It "saves the chosen factor in memory and in the registry as invariant text" {
        Save-WinUtilFontScalePreference -ScaleFactor 1.5

        $script:sync.preferences.fontscale | Should -Be 1.5
        $script:savedPreferences["FontScaleFactor"] | Should -Be "1.5"
    }

    It "normalizes out-of-range values before saving" {
        Save-WinUtilFontScalePreference -ScaleFactor 4

        $script:sync.preferences.fontscale | Should -Be 2.5
        $script:savedPreferences["FontScaleFactor"] | Should -Be "2.5"
    }

    It "reads the saved factor and clamps corrupted values" {
        $script:prefValue = "4.0"
        Mock Get-WinUtilPreferenceValue { param($Name, $Default) return $script:prefValue }
        Get-WinUtilSavedFontScale | Should -Be 2.5

        $script:prefValue = "not-a-number"
        Get-WinUtilSavedFontScale | Should -Be 1.0
    }
}
