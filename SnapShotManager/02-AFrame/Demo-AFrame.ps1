#Requires -Version 7.0
#Requires -Modules Hyper-V

<#
.SYNOPSIS
    A-Frame architecture demo driver against a live Hyper-V VM.

.DESCRIPTION
    Mirrors 01-Script/Controller.ps1 against 'testsnapshotmgr' and demonstrates
    how Core / Policy rules block unsafe operations before Adapters touch Hyper-V.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$manifestPath = Join-Path -Path $PSScriptRoot -ChildPath 'SnapShotManager.psd1'
Import-Module -Name $manifestPath -Force

$VMName = 'testsnapshotmgr'

Write-Host "`n=== F01: List all snapshots across host (grouped by VMName) ===" -ForegroundColor Cyan
$allSnapshots = @(Get-SmsSnapshot)
if ($allSnapshots.Count -gt 0) {
    $allSnapshots | Format-Table -Property Name, PurposeTag, Status, AgeDays, IsManaged, Created -GroupBy VMName -AutoSize
}
else {
    Write-Host 'No snapshots found on host.' -ForegroundColor Yellow
}

Write-Host "`n=== F01: List snapshots for VM '$VMName' ===" -ForegroundColor Cyan
$vmSnapshots = @(Get-SmsSnapshot -VMName $VMName)
if ($vmSnapshots.Count -gt 0) {
    $vmSnapshots | Format-Table -Property VMName, Name, PurposeTag, Status, AgeDays, Created -AutoSize
}
else {
    Write-Host "No snapshots found for VM '$VMName'." -ForegroundColor Yellow
}

Write-Host "`n=== F02 Policy Demo: Reject unapproved PurposeTag ===" -ForegroundColor Cyan
try {
    New-SmsSnapshot -VMName $VMName -PurposeTag 'demo-purpose' -Description 'Should be blocked by Core policy'
}
catch {
    Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
}

Write-Host "`n=== F02 Happy Path: Create policy-compliant snapshot ===" -ForegroundColor Cyan
$created = New-SmsSnapshot -VMName $VMName -PurposeTag 'testing' -Description 'A-Frame lab verification snapshot'
$created | Format-Table -Property VMName, Name, PurposeTag, DescriptionSlug, IsManaged, Status, Created -AutoSize

Write-Host "`n=== F01: List snapshots after create ===" -ForegroundColor Cyan
Get-SmsSnapshot -VMName $VMName |
    Format-Table -Property VMName, Name, PurposeTag, DescriptionSlug, IsManaged, Status, AgeDays -AutoSize

Write-Host "`n=== F03 Policy Demo 1: Reject wildcard deletion ===" -ForegroundColor Cyan
try {
    Remove-SmsSnapshot -VMName $VMName -SnapshotName '*' -Confirm:$false
}
catch {
    Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
}

Write-Host "`n=== F03 Policy Demo 2: Reject deleting active snapshot without -Force ===" -ForegroundColor Cyan
try {
    Remove-SmsSnapshot -VMName $VMName -SnapshotName $created.Name -Confirm:$false
}
catch {
    Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
}

Write-Host "`n=== F03 Happy Path: Delete active snapshot explicitly with -Force ===" -ForegroundColor Cyan
$deleted = Remove-SmsSnapshot -VMName $VMName -SnapshotName $created.Name -Force -Confirm:$false
$deleted | Format-Table -AutoSize

Write-Host "`n=== F01: List snapshots after delete (verify clean state) ===" -ForegroundColor Cyan
$remaining = @(Get-SmsSnapshot -VMName $VMName)
if ($remaining.Count -eq 0) {
    Write-Host "Clean state verified: 0 snapshots remain on VM '$VMName'." -ForegroundColor Green
}
else {
    $remaining | Format-Table -AutoSize
}
