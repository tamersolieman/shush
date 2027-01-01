@echo off
rem Reads information about this PC and Shush, and changes nothing. Shows the result in Notepad.
set "SHUSH_CHECK=%~f0"
echo Checking, this takes up to a minute...
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ((Get-Content -Raw -LiteralPath $env:SHUSH_CHECK) -split '#PS#')[-1]"
echo.
pause
exit /b
#PS#
$ErrorActionPreference = 'SilentlyContinue'
$r = @()
$r += (Get-CimInstance Win32_Processor).Name
$r += "RAM GB: " + [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$r += (Get-CimInstance Win32_VideoController).Name
$r += (Get-CimInstance Win32_OperatingSystem).Caption
$r += "Smart App Control: " + (Get-MpComputerStatus).SmartAppControlState
$r += "VC++ found: " + (Test-Path "$env:windir\System32\vcruntime140.dll")
$r += "Running: " + (Get-Process Shush*).ProcessName
$r += "--- Shush log ---"
$r += Get-Content "$env:LOCALAPPDATA\Shush\logs\shush.log" -Tail 20
$r += "--- Windows events ---"
$r += (Get-WinEvent -FilterHashtable @{LogName = 'Application'; StartTime = (Get-Date).AddHours(-2) } | Where-Object Message -match 'Shush' | Select-Object -First 4).Message
$r += "--- Blocked by Windows ---"
$r += (Get-WinEvent -LogName 'Microsoft-Windows-CodeIntegrity/Operational' -MaxEvents 50 | Where-Object Message -match 'Shush' | Select-Object -First 2).Message
$file = Join-Path ([Environment]::GetFolderPath('Desktop')) 'shush-check.txt'
$r | Out-String -Width 200 | Set-Content -LiteralPath $file
Get-Content -Raw -LiteralPath $file | Set-Clipboard
Write-Output "Saved to $file and copied. Send its text back."
Start-Process notepad.exe -ArgumentList "`"$file`""
