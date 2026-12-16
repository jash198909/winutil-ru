param (
    [switch]$Run
)

$ErrorActionPreference = "Stop"

function Read-WinUtilBuildFile {
    param([Parameter(Mandatory)][string]$Path)

    $fullPath = if ([System.IO.Path]::IsPathRooted($Path)) { $Path } else { Join-Path (Get-Location) $Path }
    return [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
}

function Convert-WinUtilConfigForEmbedding {
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$PrefixApplications
    )

    $obj = (Read-WinUtilBuildFile $Path) | ConvertFrom-Json
    if ($PrefixApplications) {
        $fixed = [ordered]@{}
        foreach ($p in $obj.PSObject.Properties) {
            $fixed["WPFInstall$($p.Name)"] = $p.Value
        }
        $obj = [pscustomobject]$fixed
    }

    return ($obj | ConvertTo-Json -Depth 10)
}

# Variable to sync between runspaces
$sync = [Hashtable]::Synchronized(@{})
$sync.configs = @{}

$chunks = New-Object 'System.Collections.Generic.List[string]'

$startScript = (Read-WinUtilBuildFile "scripts\start.ps1") -replace '#{replaceme}', (Get-Date -Format 'yy.MM.dd')
$isLocalCompile = -not [string]::Equals($env:GITHUB_ACTIONS, "true", [StringComparison]::OrdinalIgnoreCase)
$startScript = $startScript -replace '#{islocalcompile}', $isLocalCompile.ToString().ToLowerInvariant()
$chunks.Add($startScript)

Get-ChildItem -Path functions -Recurse -File -Filter *.ps1 | Sort-Object FullName | ForEach-Object {
    $chunks.Add((Read-WinUtilBuildFile $_.FullName))
}

# English configs stay the base so the interface can always fall back to them. They are read and
# written as UTF-8 explicitly: Windows PowerShell would otherwise treat BOM-less sources as ANSI.
Get-ChildItem config -File -Filter *.json | Sort-Object Name | ForEach-Object {
    $json = Convert-WinUtilConfigForEmbedding -Path $_.FullName -PrefixApplications:($_.Name -eq "applications.json")
    $obj = $json | ConvertFrom-Json

    $sync.configs[$_.BaseName] = $obj
    $chunks.Add("`$sync.configs.$($_.BaseName) = @'`r`n$json`r`n'@ | ConvertFrom-Json")
}

# Russian localization data is embedded next to the English base. main.ps1 selects the active
# language configs and XAML before any runspace is created, and string lookups fall back to the
# English source text when a key is missing.
$chunks.Add("`$sync.configsRu = @{}")
Get-ChildItem localization\ru -File -Filter *.json | Sort-Object Name | ForEach-Object {
    $isApplications = $_.Name -eq "applications.json"
    $json = Convert-WinUtilConfigForEmbedding -Path $_.FullName -PrefixApplications:$isApplications
    $chunks.Add("`$sync.configsRu.$($_.BaseName) = @'`r`n$json`r`n'@ | ConvertFrom-Json")
}

# Icons are one PNG per app in config\icons\<key>.png, named after the key in applications.json.
# They ship as a single key -> base64 map, which the Install tab reads from $sync.configs.icons.
$icons = [ordered]@{}
Get-ChildItem config\icons -File -Filter *.png | ForEach-Object {
    $icons[$_.BaseName] = [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName))
}
$iconsObject = [pscustomobject]$icons
$sync.configs["icons"] = $iconsObject
$chunks.Add("`$sync.configs.icons = @'`r`n$($iconsObject | ConvertTo-Json)`r`n'@ | ConvertFrom-Json")

$xaml = Read-WinUtilBuildFile "xaml\inputXML.xaml"
$chunks.Add("`$inputXML = @'`r`n$xaml`r`n'@")

$xamlRu = Read-WinUtilBuildFile "localization\ru\inputXML.xaml"
$chunks.Add("`$inputXMLRu = @'`r`n$xamlRu`r`n'@")

$autounattendXml = Read-WinUtilBuildFile "tools\autounattend.xml"
$chunks.Add("`$WinUtilAutounattendXml = @'`r`n$autounattendXml`r`n'@")

$chunks.Add((Read-WinUtilBuildFile "scripts\main.ps1"))

$content = [string]::Join("`r`n", $chunks)

# Windows PowerShell 5.1 reads BOM-less scripts as ANSI, so the compiled script with Cyrillic
# strings must be written as UTF-8 with a byte order mark.
$outputPath = Join-Path (Get-Location) "winutil.ps1"
$encoding = New-Object System.Text.UTF8Encoding -ArgumentList $true
[System.IO.File]::WriteAllText($outputPath, $content, $encoding)

if ($Run) {
    .\Winutil.ps1
}
