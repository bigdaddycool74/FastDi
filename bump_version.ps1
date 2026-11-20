param(
    [string]$NewVersion = ""
)

$ErrorActionPreference = "Stop"
$appBuildInfoPath = Join-Path $PSScriptRoot "Managers/AppBuildInfo.swift"
$projectYmlPath = Join-Path $PSScriptRoot "project.yml"

$content = Get-Content $appBuildInfoPath -Raw

# Extract current version (e.g. 0.0.1) and buildNumber
if ($content -match 'static let version:\s*String\s*=\s*"(\d+)\.(\d+)\.(\d+)"') {
    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    $patch = [int]$Matches[3]
    if ([string]::IsNullOrWhiteSpace($NewVersion)) {
        $patch += 1
        $NewVersion = "$major.$minor.$patch"
    }
} elseif ([string]::IsNullOrWhiteSpace($NewVersion)) {
    $NewVersion = "0.0.1"
}

$buildNum = 1
if ($content -match 'static let buildNumber:\s*String\s*=\s*"(\d+)"') {
    $buildNum = [int]$Matches[1] + 1
}

$now = Get-Date
$prettyTimestamp = $now.ToString("MMM dd, yyyy HH:mm") + " EST"
$isoTimestamp = $now.ToString("yyyy-MM-dd HH:mm") + " EST"

# Update Managers/AppBuildInfo.swift
$content = $content -replace 'static let version:\s*String\s*=\s*"[^"]+"', "static let version: String = `"$NewVersion`""
$content = $content -replace 'static let buildNumber:\s*String\s*=\s*"[^"]+"', "static let buildNumber: String = `"$buildNum`""
$content = $content -replace 'static let buildTimestamp:\s*String\s*=\s*"[^"]+"', "static let buildTimestamp: String = `"$prettyTimestamp`""
$content = $content -replace 'static let buildTimestampISO:\s*String\s*=\s*"[^"]+"', "static let buildTimestampISO: String = `"$isoTimestamp`""
Set-Content -Path $appBuildInfoPath -Value $content -NoNewline

# Update project.yml MARKETING_VERSION and CURRENT_PROJECT_VERSION
if (Test-Path $projectYmlPath) {
    $yml = Get-Content $projectYmlPath -Raw
    $yml = $yml -replace 'MARKETING_VERSION:\s*"[^"]+"', "MARKETING_VERSION: `"$NewVersion`""
    $yml = $yml -replace 'CURRENT_PROJECT_VERSION:\s*"[^"]+"', "CURRENT_PROJECT_VERSION: `"$buildNum`""
    Set-Content -Path $projectYmlPath -Value $yml -NoNewline
}

Write-Host "Updated FastDi to Version $NewVersion (Build $buildNum) • Built $prettyTimestamp" -ForegroundColor Green
