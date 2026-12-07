#Requires -Version 7.0

<#
.SYNOPSIS
    Pure Hexagonal (Ports & Adapters) demo driver — supports both -Offline and live Hyper-V.

.DESCRIPTION
    With -Offline, wires InMemorySnapshotAdapter + InMemoryLogAdapter to run the
    entire workflow without Hyper-V or disk writes. Without -Offline, wires live
    HyperVSnapshotAdapter + FileLogAdapter against 'testsnapshotmgr'.
#>

[CmdletBinding()]
param(
    [switch]$Offline
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$manifestPath = Join-Path -Path $PSScriptRoot -ChildPath 'SnapShotManager.Hexagonal.psd1'
Import-Module -Name $manifestPath -Force

$VMName = 'testsnapshotmgr'

if ($Offline) {
    Write-Host "`n=== HEXAGONAL OFFLINE MODE (In-Memory Adapters, Zero Hyper-V) ===" -ForegroundColor Magenta

    $now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
    $logPort = New-SmsHexInMemoryLogAdapter
    $snapshotPort = New-SmsHexInMemorySnapshotAdapter -VMNames @($VMName, 'sql-prod-01') -FixedClockUtc $now

    # Seed an unmanaged checkpoint, a stale checkpoint, and a parent-child chain
    $snapshotPort.SeedSnapshot([PSCustomObject]@{
        VMName = 'sql-prod-01'; Name = 'Manual Hyper-V Checkpoint'; Created = $now.AddDays(-12); Id = 'u1'; ParentSnapshotId = ''; ParentSnapshotName = ''
    })
    $snapshotPort.SeedSnapshot([PSCustomObject]@{
        VMName = $VMName; Name = "backup__${VMName}__20261120120000Z__weekly-stale"; Created = $now.AddDays(-17); Id = 's1'; ParentSnapshotId = ''; ParentSnapshotName = ''
    })
    $snapshotPort.SeedSnapshot([PSCustomObject]@{
        VMName = $VMName; Name = "patching__${VMName}__20261125120000Z__parent-node"; Created = $now.AddDays(-12); Id = 'p1'; ParentSnapshotId = ''; ParentSnapshotName = ''
    })
    $snapshotPort.SeedSnapshot([PSCustomObject]@{
        VMName = $VMName; Name = "patching__${VMName}__20261126120000Z__child-node"; Created = $now.AddDays(-11); Id = 'c1'; ParentSnapshotId = 'p1'; ParentSnapshotName = "patching__${VMName}__20261125120000Z__parent-node"
    })

    Write-Host "`n=== F01: List all snapshots (grouped by VMName) ===" -ForegroundColor Cyan
    Get-SmsHexSnapshot -SnapshotPort $snapshotPort -LogPort $logPort -Now $now |
        Format-Table -Property Name, PurposeTag, Status, AgeDays, IsManaged -GroupBy VMName -AutoSize

    Write-Host "`n=== F01: Filter stale snapshots on '$VMName' ===" -ForegroundColor Cyan
    Get-SmsHexSnapshot -VMName $VMName -Status 'stale' -SnapshotPort $snapshotPort -LogPort $logPort -Now $now |
        Format-Table -Property VMName, Name, Status, AgeDays -AutoSize

    Write-Host "`n=== F02 Policy Demo: Reject unapproved PurposeTag ===" -ForegroundColor Cyan
    try {
        New-SmsHexSnapshot -VMName $VMName -PurposeTag 'demo-purpose' -Description 'Blocked off-taxonomy tag' -SnapshotPort $snapshotPort -LogPort $logPort -Now $now
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F02 Happy Path: Create snapshot (surfaces stale advisory warning) ===" -ForegroundColor Cyan
    $created = New-SmsHexSnapshot -VMName $VMName -PurposeTag 'testing' -Description 'Hexagonal offline verification' -SnapshotPort $snapshotPort -LogPort $logPort -Now $now
    $created | Format-Table -Property VMName, Name, PurposeTag, DescriptionSlug, Status -AutoSize

    Write-Host "`n=== F03 Policy Demo 1: Reject wildcard deletion ===" -ForegroundColor Cyan
    try {
        Remove-SmsHexSnapshot -VMName $VMName -SnapshotName '*' -SnapshotPort $snapshotPort -LogPort $logPort -Now $now -Confirm:$false
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F03 Policy Demo 2: Reject parent snapshot with child checkpoint ===" -ForegroundColor Cyan
    try {
        Remove-SmsHexSnapshot -VMName $VMName -SnapshotName "patching__${VMName}__20261125120000Z__parent-node" -SnapshotPort $snapshotPort -LogPort $logPort -Now $now -Confirm:$false
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F03 Policy Demo 3: Reject deleting active snapshot without -Force ===" -ForegroundColor Cyan
    try {
        Remove-SmsHexSnapshot -VMName $VMName -SnapshotName $created.Name -SnapshotPort $snapshotPort -LogPort $logPort -Now $now -Confirm:$false
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F03 Happy Path 1: Delete stale snapshot without -Force ===" -ForegroundColor Cyan
    Remove-SmsHexSnapshot -VMName $VMName -SnapshotName "backup__${VMName}__20261120120000Z__weekly-stale" -SnapshotPort $snapshotPort -LogPort $logPort -Now $now -Confirm:$false |
        Format-Table -AutoSize

    Write-Host "`n=== F03 Happy Path 2: Delete active snapshot explicitly with -Force ===" -ForegroundColor Cyan
    Remove-SmsHexSnapshot -VMName $VMName -SnapshotName $created.Name -Force -SnapshotPort $snapshotPort -LogPort $logPort -Now $now -Confirm:$false |
        Format-Table -AutoSize

    Write-Host "`n=== Captured In-Memory Audit Log Entries ($($logPort.Entries.Count)) ===" -ForegroundColor Cyan
    $logPort.Entries | Format-Table -Property Level, FunctionName, Message -AutoSize
}
else {
    Write-Host "`n=== HEXAGONAL LIVE MODE (Hyper-V + FileLog Adapters) ===" -ForegroundColor Cyan
    if (-not (Get-Module -Name 'Hyper-V' -ListAvailable)) {
        throw "Hyper-V module is not available. Re-run with -Offline to test in-memory adapters."
    }

    $logPort = New-SmsHexFileLogAdapter
    $snapshotPort = New-SmsHexHyperVSnapshotAdapter -LogPort $logPort

    Write-Host "`n=== F01: List all snapshots across host ===" -ForegroundColor Cyan
    $allSnapshots = @(Get-SmsHexSnapshot -SnapshotPort $snapshotPort -LogPort $logPort)
    if ($allSnapshots.Count -gt 0) {
        $allSnapshots | Format-Table -Property Name, PurposeTag, Status, AgeDays, IsManaged, Created -GroupBy VMName -AutoSize
    }
    else {
        Write-Host 'No snapshots found on host.' -ForegroundColor Yellow
    }

    Write-Host "`n=== F02 Policy Demo: Reject unapproved PurposeTag ===" -ForegroundColor Cyan
    try {
        New-SmsHexSnapshot -VMName $VMName -PurposeTag 'demo-purpose' -Description 'Should be blocked by Core policy' -SnapshotPort $snapshotPort -LogPort $logPort
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F02 Happy Path: Create policy-compliant snapshot ===" -ForegroundColor Cyan
    $created = New-SmsHexSnapshot -VMName $VMName -PurposeTag 'testing' -Description 'Hexagonal lab verification snapshot' -SnapshotPort $snapshotPort -LogPort $logPort
    $created | Format-Table -Property VMName, Name, PurposeTag, DescriptionSlug, IsManaged, Status, Created -AutoSize

    Write-Host "`n=== F01: List snapshots after create ===" -ForegroundColor Cyan
    Get-SmsHexSnapshot -VMName $VMName -SnapshotPort $snapshotPort -LogPort $logPort |
        Format-Table -Property VMName, Name, PurposeTag, DescriptionSlug, IsManaged, Status, AgeDays -AutoSize

    Write-Host "`n=== F03 Policy Demo 1: Reject wildcard deletion ===" -ForegroundColor Cyan
    try {
        Remove-SmsHexSnapshot -VMName $VMName -SnapshotName '*' -SnapshotPort $snapshotPort -LogPort $logPort -Confirm:$false
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F03 Policy Demo 2: Reject deleting active snapshot without -Force ===" -ForegroundColor Cyan
    try {
        Remove-SmsHexSnapshot -VMName $VMName -SnapshotName $created.Name -SnapshotPort $snapshotPort -LogPort $logPort -Confirm:$false
    }
    catch {
        Write-Host "Blocked as expected: $($_.Exception.Message)" -ForegroundColor Green
    }

    Write-Host "`n=== F03 Happy Path: Delete active snapshot explicitly with -Force ===" -ForegroundColor Cyan
    $deleted = Remove-SmsHexSnapshot -VMName $VMName -SnapshotName $created.Name -Force -SnapshotPort $snapshotPort -LogPort $logPort -Confirm:$false
    $deleted | Format-Table -AutoSize

    Write-Host "`n=== F01: List snapshots after delete (verify clean state) ===" -ForegroundColor Cyan
    $remaining = @(Get-SmsHexSnapshot -VMName $VMName -SnapshotPort $snapshotPort -LogPort $logPort)
    if ($remaining.Count -eq 0) {
        Write-Host "Clean state verified: 0 snapshots remain on VM '$VMName'." -ForegroundColor Green
    }
    else {
        $remaining | Format-Table -AutoSize
    }
}
