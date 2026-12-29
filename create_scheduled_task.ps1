<#
.SYNOPSIS
    Creates or updates the Duck DNS Updater scheduled task without prompting for options.
.DESCRIPTION
    Registers a task that runs update_duck_dns.ps1 periodically (every hour by default).
    Requests administrator rights (UAC) if needed.

    Credentials are resolved in this order:
      1. -ConfigPath, if provided
      2. The arguments of the existing task, if it already runs this script
      3. DUCKDNS_DOMAINS and DUCKDNS_TOKEN persistent environment variables
      4. config.json in the script folder
.PARAMETER TaskName
    Name of the scheduled task.
.PARAMETER IntervalMinutes
    Minutes between runs (5 to 1440).
.PARAMETER ConfigPath
    Path to a config.json file with domains and token.
.PARAMETER UserId
    Account that runs the task. Defaults to the current user.
.EXAMPLE
    .\create_scheduled_task.ps1
.EXAMPLE
    .\create_scheduled_task.ps1 -IntervalMinutes 30
.EXAMPLE
    .\create_scheduled_task.ps1 -WhatIf
#>

[CmdletBinding(SupportsShouldProcess=$true)]
Param (
    [ValidatePattern('^[\w .-]+$')]
    [string]$TaskName = "DuckDnsUpdater",

    [ValidateRange(5, 1440)]
    [int]$IntervalMinutes = 60,

    [string]$ConfigPath,

    [string]$UserId = [Security.Principal.WindowsIdentity]::GetCurrent().Name
)

$ErrorActionPreference = "Stop"
$UpdaterScript = Join-Path $PSScriptRoot "update_duck_dns.ps1"

function Test-Administrator {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Returns the arguments for powershell.exe and a description of the credential source
function Get-TaskArguments {
    $baseArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$UpdaterScript`""

    if ($ConfigPath) {
        if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
            throw "Config file not found: $ConfigPath"
        }
        $fullPath = (Resolve-Path -LiteralPath $ConfigPath).ProviderPath
        return @{ Arguments = "$baseArguments -ConfigPath `"$fullPath`""; Source = $fullPath }
    }

    $existingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath "\" -ErrorAction SilentlyContinue
    if ($existingTask) {
        $existingArguments = [string]$existingTask.Actions[0].Arguments
        if ($existingArguments.IndexOf($UpdaterScript, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            return @{ Arguments = $existingArguments; Source = "existing task" }
        }
    }

    $hasVariables = $true
    foreach ($name in "DUCKDNS_DOMAINS", "DUCKDNS_TOKEN") {
        if (-not ([Environment]::GetEnvironmentVariable($name, "User") -or
                  [Environment]::GetEnvironmentVariable($name, "Machine"))) {
            $hasVariables = $false
        }
    }
    if ($hasVariables) {
        return @{ Arguments = $baseArguments; Source = "environment variables" }
    }

    $defaultConfig = Join-Path $PSScriptRoot "config.json"
    if (Test-Path -LiteralPath $defaultConfig -PathType Leaf) {
        return @{ Arguments = "$baseArguments -ConfigPath `"$defaultConfig`""; Source = $defaultConfig }
    }

    throw "No credentials found. Create config.json from config.json.example or set DUCKDNS_DOMAINS and DUCKDNS_TOKEN."
}

try {
    if (-not (Test-Path -LiteralPath $UpdaterScript -PathType Leaf)) {
        throw "update_duck_dns.ps1 not found in $PSScriptRoot"
    }

    $taskArguments = Get-TaskArguments
    Write-Host "Task: $TaskName | Every $IntervalMinutes minutes | User: $UserId | Credentials: $($taskArguments.Source)"

    if (-not $PSCmdlet.ShouldProcess($TaskName, "Create or update scheduled task")) {
        exit 0
    }

    if (-not (Test-Administrator)) {
        Write-Host "Requesting administrator rights..." -ForegroundColor Yellow
        $elevatedArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" +
            " -TaskName `"$TaskName`" -IntervalMinutes $IntervalMinutes -UserId `"$UserId`""
        if ($ConfigPath) {
            $elevatedArguments += " -ConfigPath `"$((Resolve-Path -LiteralPath $ConfigPath).ProviderPath)`""
        }
        $process = Start-Process powershell.exe -Verb RunAs -ArgumentList $elevatedArguments -WindowStyle Hidden -Wait -PassThru
        if ($process.ExitCode -ne 0) {
            throw "The elevated process failed (exit code $($process.ExitCode)). Run this script from an administrator console to see the error."
        }
    }
    else {
        $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $taskArguments.Arguments
        $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
        $principal = New-ScheduledTaskPrincipal -UserId $UserId -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)

        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal `
            -Settings $settings -Description "Update Duck DNS domains every $IntervalMinutes minutes" -Force | Out-Null
    }

    $nextRun = (Get-ScheduledTask -TaskName $TaskName -TaskPath "\" | Get-ScheduledTaskInfo).NextRunTime
    Write-Host "Task '$TaskName' is ready. Next run: $nextRun" -ForegroundColor Green
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
