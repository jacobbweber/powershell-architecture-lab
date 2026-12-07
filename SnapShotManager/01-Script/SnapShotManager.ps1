#Requires -Version 7.0
#Requires -Modules Hyper-V

<#
.SYNOPSIS
    SnapShotManager — MONO SCRIPT / BAD EXAMPLE.

.DESCRIPTION
    This script is intentionally written as a single, flat, function-free
    blob of procedural code. It exists purely as a "what NOT to do"
    comparison against the 02-AFrame module version.

    It implements the same three features as the A-Frame version:
      - Operation = List    (F01)
      - Operation = Create  (F02)
      - Operation = Delete  (F03)

    Known "bad" qualities (this is the point of the file):
      - No functions at all; every bit of logic is duplicated inline.
      - Orchestration is a single giant if/elseif chain.
      - Policy rules (stale days, wildcard ban, duplicate check) are
        hardcoded in multiple places instead of living in one core layer.
      - Logging, policy, Hyper-V calls, and UI output all share one file.
      - No error taxonomy, no pipeline output contract.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('List', 'Create', 'Delete')]
    [string]$Operation,

    [Parameter(Mandatory = $false)]
    [string]$VMName,

    [Parameter(Mandatory = $false)]
    [string]$PurposeTag,

    [Parameter(Mandatory = $false)]
    [string]$Description,

    [Parameter(Mandatory = $false)]
    [string]$SnapshotName,

    [Parameter(Mandatory = $false)]
    [switch]$All
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# --- hardcoded config, no way to override except editing the file -----------
$StaleDays = 7

$LogDir = Join-Path -Path $PSScriptRoot -ChildPath 'logs'
$LogFile = Join-Path -Path $LogDir -ChildPath 'snapshotmanager.log'

# --- logging, copy-pasted as inline if-blocks everywhere -------------------
# (in the mono version there is no Write-SmsLog function, so every place
# that wants to log does the Test-Path / Add-Content dance again)

if ($Operation -eq 'List') {

    if (-not (Test-Path -Path $LogDir)) {
        New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
    }
    Add-Content -Path $LogFile -Value ('{0:o} [INFO] [List] Listing requested (VMName=''{0}'', All={1}).' -f $VMName, $All) -Encoding UTF8

    if ($All) {
        # list everything
        Get-VM | ForEach-Object {
            $vm = $_
            Get-VMSnapshot -VMName $vm.Name | ForEach-Object {
                $age = (Get-Date) - $_.CreateTime
                if ($age.TotalDays -ge $StaleDays) { $status = 'stale' } else { $status = 'active' }
                [PSCustomObject]@{
                    VMName  = $_.VMName
                    Name    = $_.Name
                    Created = $_.CreateTime
                    Status  = $status
                }
            }
        }
    }
    else {
        # list one VM
        if (-not $VMName) {
            throw "Operation 'List' requires -VMName (or use -All)."
        }
        if (-not (Get-VM -Name $VMName -ErrorAction SilentlyContinue)) {
            throw "VM '$VMName' was not found."
        }
        Get-VMSnapshot -VMName $VMName | ForEach-Object {
            $age = (Get-Date) - $_.CreateTime
            if ($age.TotalDays -ge $StaleDays) { $status = 'stale' } else { $status = 'active' }
            [PSCustomObject]@{
                VMName  = $_.VMName
                Name    = $_.Name
                Created = $_.CreateTime
                Status  = $status
            }
        }
    }
}
elseif ($Operation -eq 'Create') {

    if (-not (Test-Path -Path $LogDir)) {
        New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
    }
    Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Create] Create requested for VM ''{1}''.' -f (Get-Date), $VMName) -Encoding UTF8

    # --- inline validation: duplicated here, duplicated again in Delete -----
    if (-not $VMName) {
        throw "Operation 'Create' requires -VMName."
    }
    if ([string]::IsNullOrWhiteSpace($PurposeTag)) {
        throw "Operation 'Create' requires -PurposeTag."
    }
    if (-not (Get-VM -Name $VMName -ErrorAction SilentlyContinue)) {
        throw "VM '$VMName' was not found."
    }

    # --- name generation: inline, no shared function -------------------------
    $timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss')
    $snapshotName = "$PurposeTag-$VMName-$timestamp"

    # --- duplicate check: inline again --------------------------------------
    $existing = Get-VMSnapshot -VMName $VMName -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq $snapshotName }
    if ($existing) {
        throw "A snapshot named '$snapshotName' already exists on VM '$VMName'."
    }

    Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Create] Creating ''{1}'' on ''{2}''.' -f (Get-Date), $snapshotName, $VMName) -Encoding UTF8
    Checkpoint-VM -VMName $VMName -SnapshotName $snapshotName -ErrorAction Stop
    if ($Description) {
        Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Create] Description: {1}' -f (Get-Date), $Description) -Encoding UTF8
    }
    Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Create] Done.' -f (Get-Date)) -Encoding UTF8
    Write-Host "Created snapshot '$snapshotName' on VM '$VMName'." -ForegroundColor Green
}
elseif ($Operation -eq 'Delete') {

    if (-not (Test-Path -Path $LogDir)) {
        New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
    }
    Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Delete] Delete requested.' -f (Get-Date)) -Encoding UTF8

    # --- inline validation: wildcard ban copy-pasted from Create -------------
    if (-not $VMName) {
        throw "Operation 'Delete' requires -VMName."
    }
    if ([string]::IsNullOrWhiteSpace($SnapshotName)) {
        throw "Operation 'Delete' requires -SnapshotName."
    }
    if ($SnapshotName -match '[\*\?\[\]`]') {
        throw "Wildcard characters are not allowed in a snapshot name. Deletion requires an exact name."
    }
    if (-not (Get-VM -Name $VMName -ErrorAction SilentlyContinue)) {
        throw "VM '$VMName' was not found."
    }

    $snapshot = Get-VMSnapshot -VMName $VMName -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq $SnapshotName }
    if (-not $snapshot) {
        throw "Snapshot '$SnapshotName' was not found on VM '$VMName'."
    }

    if ($PSCmdlet.ShouldProcess("$VMName/$SnapshotName", 'Remove snapshot')) {
        Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Delete] Removing ''{1}'' from ''{2}''.' -f (Get-Date), $SnapshotName, $VMName) -Encoding UTF8
        Remove-VMSnapshot -VMName $VMName -Name $SnapshotName -ErrorAction Stop
        Add-Content -Path $LogFile -Value ('{0:o} [INFO] [Delete] Removed.' -f (Get-Date)) -Encoding UTF8
        Write-Host "Removed snapshot '$SnapshotName' from VM '$VMName'." -ForegroundColor Yellow
    }
}
else {
    # unreachable given the ValidateSet, but the mono script keeps the guard anyway
    throw "Unknown operation '$Operation'."
}

