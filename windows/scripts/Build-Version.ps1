<#
.SYNOPSIS
Publishes Shush.App as a standalone single-file exe and archives it into versions/ —
the one-line way to "cut a version" per the project's own convention (see
Shush.App.csproj's PostPublishArchive target for what actually does the archiving; this
script is just the trigger).

Not the same as `dotnet build` — a plain build (Debug or Release) produces the normal
~150 MB / 360-file output under bin/, unarchived, for fast day-to-day iteration.
This script always publishes Release, since PublishSingleFile is Release-only in this project.
#>
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$dotnet = "C:\Program Files\dotnet\dotnet.exe"
if (-not (Test-Path $dotnet)) { $dotnet = "dotnet" }

& $dotnet publish (Join-Path $repoRoot "Shush.App\Shush.App.csproj") -c Release -r win-x64 --self-contained true
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }

Write-Output ""
Write-Output "Done. Latest: $repoRoot\versions\Shush.App.exe"
