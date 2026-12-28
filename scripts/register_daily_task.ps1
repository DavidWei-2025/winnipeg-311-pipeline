# Register a Windows scheduled task that runs the pipeline once a day.
#
# Run once from the project root:
#   .\scripts\register_daily_task.ps1              # every day at 08:00
#   .\scripts\register_daily_task.ps1 -At 06:30   # another time
#
# The task runs scripts\run_pipeline.bat as you, while you are signed in.
# If the computer is off or asleep at that time, the task runs as soon as it is back.
# To remove it:  Unregister-ScheduledTask -TaskName "Winnipeg 311 pipeline"

param(
    [string]$At = "08:00",
    [string]$TaskName = "Winnipeg 311 pipeline"
)

$projectDir = Split-Path -Parent $PSScriptRoot
$batchFile = Join-Path $PSScriptRoot "run_pipeline.bat"

$action = New-ScheduledTaskAction -Execute $batchFile -WorkingDirectory $projectDir
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 2)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
    -Description "Load the latest 311 data into Bronze, then build and test Silver and Gold with dbt." `
    -Force | Out-Null

Write-Host "Scheduled task '$TaskName' runs every day at $At."
Write-Host "Run it now with:  Start-ScheduledTask -TaskName '$TaskName'"
