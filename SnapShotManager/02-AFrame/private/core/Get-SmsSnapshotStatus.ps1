function Get-SmsSnapshotStatus {
    <#
    .SYNOPSIS
        Classifies a snapshot lifecycle status from its creation timestamp.

    .DESCRIPTION
        Pure Core / Policy rule. Returns 'active', 'stale', or 'ready-to-delete'
        based on UTC elapsed age relative to StaleDays and ReadyToDeleteDays.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [datetime]$Created,

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest

    if ($ReadyToDeleteDays -le $StaleDays) {
        throw [System.ArgumentException]::new(
            "ReadyToDeleteDays ($ReadyToDeleteDays) must be greater than StaleDays ($StaleDays)."
        )
    }

    $ageDays = ($Now.ToUniversalTime() - $Created.ToUniversalTime()).TotalDays

    if ($ageDays -ge $ReadyToDeleteDays) {
        return 'ready-to-delete'
    }

    if ($ageDays -ge $StaleDays) {
        return 'stale'
    }

    return 'active'
}
