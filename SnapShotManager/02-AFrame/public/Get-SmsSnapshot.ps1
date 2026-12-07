function Get-SmsSnapshot {
    <#
    .SYNOPSIS
        Lists Hyper-V snapshots enriched with Core / Policy status and decoded metadata.

    .DESCRIPTION
        Coordinator for F01 (List Snapshots). Reads plain SnapshotRecords from the
        Hyper-V Adapter, applies Core / Policy name decoding and lifecycle status
        classification, filters/sorts output, and logs an INFO audit entry.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$VMName = '',

        [ValidateSet('active', 'stale', 'ready-to-delete')]
        [string]$Status = '',

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ($ReadyToDeleteDays -le $StaleDays) {
        throw [System.ArgumentException]::new(
            "ReadyToDeleteDays ($ReadyToDeleteDays) must be greater than StaleDays ($StaleDays)."
        )
    }

    $now = (Get-Date).ToUniversalTime()
    $rawRecords = @(Get-SmsHyperVSnapshot -VMName $VMName)

    $enriched = @(
        foreach ($record in $rawRecords) {
            if ($null -eq $record) { continue }
            ConvertTo-SmsEnrichedSnapshotRecord `
                -Record $record `
                -Now $now `
                -StaleDays $StaleDays `
                -ReadyToDeleteDays $ReadyToDeleteDays
        }
    )

    if (-not [string]::IsNullOrWhiteSpace($Status)) {
        $enriched = @($enriched | Where-Object { $_.Status -eq $Status })
    }

    $sorted = @($enriched | Sort-Object -Property VMName, Created)

    $scopeLabel = if ([string]::IsNullOrWhiteSpace($VMName)) { 'ALL_VMS' } else { "VM='$VMName'" }
    $statusLabel = if ([string]::IsNullOrWhiteSpace($Status)) { 'ALL' } else { $Status }
    Write-SmsLog -Level 'INFO' -Function 'Get-SmsSnapshot' -Message (
        "Listed {0} snapshot(s) ({1}, StatusFilter={2})." -f $sorted.Count, $scopeLabel, $statusLabel
    )

    return $sorted
}
