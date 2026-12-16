function Get-WinUtilEntryToolTip {
    <#
        .SYNOPSIS
            Builds the tooltip string for an app/tweak/feature entry: its description plus its preset JSON key

        .PARAMETER Description
            The entry's description from the config JSON. May be null or empty.

        .PARAMETER Key
            The entry's JSON key as used in preset files (e.g. WPFInstallbrave, WPFTweaksTele).
    #>
    param(
        [Parameter(Mandatory = $false)]
        [string]$Description,

        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $presetKeyLabel = Get-WinUtilLocalizedString "Preset key: {0}" -Arguments $Key

    if ([string]::IsNullOrWhiteSpace($Description)) {
        return $presetKeyLabel
    }

    return "$Description`n`n$presetKeyLabel"
}
