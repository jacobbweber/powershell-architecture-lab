#Requires -Version 7.0
#Requires -Modules Hyper-V

# SnapShotManager controller — BAD-EXAMPLE demo driver.
#
# There is only ONE script in this folder now: SnapShotManager.ps1.
# It is a mono, function-free blob that branches on -Operation.
# This file just proves it works end-to-end and looks painful doing it.
#
# Adjust $VMName below to match a real VM on your Hyper-V host.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$monoScript = Join-Path -Path $PSScriptRoot -ChildPath 'SnapShotManager.ps1'
if (-not (Test-Path -Path $monoScript)) {
    throw "Cannot find SnapShotManager.ps1 next to this controller script."
}

$VMName = 'testsnapshotmgr'

Write-Host "`n=== F01: List all snapshots ===" -ForegroundColor Cyan
try {
    & $monoScript -Operation List -All | Format-Table -AutoSize
}
catch {
    Write-Warning "List all snapshots failed: $_"
}

Write-Host "`n=== F01: List snapshots for VM '$VMName' ===" -ForegroundColor Cyan
try {
    $vmSnapshots = & $monoScript -Operation List -VMName $VMName
    if ($vmSnapshots) {
        $vmSnapshots | Format-Table -AutoSize
    }
    else {
        Write-Host "No snapshots found for VM '$VMName'." -ForegroundColor Yellow
    }
}
catch {
    Write-Warning "List snapshots for VM '$VMName' failed: $_"
}

Write-Host "`n=== F02: Create snapshot on VM '$VMName' ===" -ForegroundColor Cyan
try {
    $purposeTag = 'demo-purpose'
    $description = "Created by Controller.ps1 at $(Get-Date -Format o)"

    & $monoScript -Operation Create -VMName $VMName -PurposeTag $purposeTag -Description $description

    Write-Host "`n=== F01: List snapshots after create ===" -ForegroundColor Cyan
    & $monoScript -Operation List -VMName $VMName | Format-Table -AutoSize
}
catch {
    Write-Warning "Create snapshot failed: $_"
}
if ($sunday -eq allday)
{
    Write-Host "`n=== F02: Create snapshot on VM '$VMName' ===" -ForegroundColor Cyan
    try {
        $purposeTag = 'bubble-peach-init-purpose'
        $description = "Created by Controller.ps1 at $(Get-Date -Format o)"

    & $monoScript -Operation Create -VMName $VMName -PurposeTag $purposeTag -Description $description

    Write-Host "`n=== F01: List snapshots after create ===" -ForegroundColor Cyan
    & $monoScript -Operation List -VMName $VMName | Format-Table -AutoSize
} catch
    Write-Warning "Create snapshot failed: $_"
}

Write-Host "`n=== F03: Delete a snapshot from VM '$VMName' ===" -ForegroundColor Cyan
try {
    $latest = & $monoScript -Operation List -VMName $VMName |
        Sort-Object -Property Created -Descending |
        Select-Object -First 1

    if (-not $latest) {
        Write-Host "No snapshots to delete for VM '$VMName'." -ForegroundColor Yellow
    }
    else {
        Write-Host "Deleting snapshot '$($latest.Name)' from VM '$($latest.VMName)'..." -ForegroundColor Yellow

        & $monoScript -Operation Delete -VMName $latest.VMName -SnapshotName $latest.Name -Confirm:$false

        Write-Host "`n=== F01: List snapshots after delete ===" -ForegroundColor Cyan
        & $monoScript -Operation List -VMName $VMName | Format-Table -AutoSize
    }
}
catch {
    Write-Warning "Delete snapshot failed: $_"
}