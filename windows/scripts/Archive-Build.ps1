<#
.SYNOPSIS
Archives a single-file Shush.App.exe publish into versions/, keeping the most recent exe
directly under versions/ and moving the prior one into
versions/previous versions/<timestamp>/Shush.App.exe.

Invoked automatically by Shush.App.csproj's PostPublishArchive target after
`dotnet publish -c Release` (see scripts/Build-Version.ps1 for the one-line way to trigger
this) — not after a plain `dotnet build`, since single-file bundling only happens during
publish.

.PARAMETER PublishExePath
Path to the freshly published Shush.App.exe (MSBuild passes $(PublishDir)Shush.App.exe).
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$PublishExePath
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$versionsDir = Join-Path $repoRoot "versions"
$previousDir = Join-Path $versionsDir "previous versions"
$latestExe = Join-Path $versionsDir "Shush.App.exe"

if (-not (Test-Path $PublishExePath)) {
    throw "Archive-Build.ps1: published exe not found: $PublishExePath"
}

New-Item -ItemType Directory -Force -Path $versionsDir | Out-Null
New-Item -ItemType Directory -Force -Path $previousDir | Out-Null

# Archive whatever is currently the "latest" exe before it gets overwritten below.
if (Test-Path $latestExe) {
    $archiveStamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    $archiveTarget = Join-Path $previousDir $archiveStamp
    New-Item -ItemType Directory -Force -Path $archiveTarget | Out-Null
    Move-Item -Path $latestExe -Destination (Join-Path $archiveTarget "Shush.App.exe") -Force
    Write-Output "Archived previous exe to: $archiveTarget\Shush.App.exe"
}

Copy-Item -Path $PublishExePath -Destination $latestExe -Force
Write-Output "Copied new standalone exe to: $latestExe"
