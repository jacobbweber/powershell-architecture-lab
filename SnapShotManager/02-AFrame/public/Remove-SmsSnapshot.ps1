function Remove-SmsSnapshot {
    <#
    .SYNOPSIS
        Safely removes an explicitly named Hyper-V snapshot after Core / Policy checks.

    .DESCRIPTION
        Coordinator for F03 (Delete Snapshot). Refuses wildcards, missing names,
        snapshots with dependent child checkpoints, and active snapshots unless
        -Force is supplied.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$VMName,

        [Parameter(Mandatory, Position = 1)]
        [string]$SnapshotName,

        [switch]$Force,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $now = (Get-Date).ToUniversalTime()
    $existing = @(Get-SmsHyperVSnapshot -VMName $VMName)

    $safety = Test-SmsDeleteSafety `
        -VMName $VMName `
        -SnapshotName $SnapshotName `
        -ExistingSnapshots $existing `
        -AllowActiveDelete:$Force `
        -Now $now `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays

    if (-not $safety.Allowed) {
        $reasonText = ($safety.Violations | ForEach-Object { "[$($_.Code)] $($_.Message)" }) -join ' '
        Write-SmsLog -Level 'WARN' -Function 'Remove-SmsSnapshot' -Message (
            "Blocked snapshot deletion '{0}' on VM '{1}': {2}" -f $SnapshotName, $VMName, $reasonText
        )
        throw $reasonText
    }

    foreach ($warning in $safety.Warnings) {
        Write-SmsLog -Level 'WARN' -Function 'Remove-SmsSnapshot' -Message $warning
        Write-Warning $warning
    }

    if ($PSCmdlet.ShouldProcess("$VMName/$SnapshotName", 'Remove Hyper-V snapshot')) {
        Remove-SmsHyperVSnapshot -VMName $VMName -SnapshotName $SnapshotName

        Write-SmsLog -Level 'INFO' -Function 'Remove-SmsSnapshot' -Message (
            "Removed snapshot '{0}' from VM '{1}' (PreviousStatus='{2}', Forced={3})." -f `
                $SnapshotName, $VMName, $safety.Status, [bool]$Force
        )

        [PSCustomObject]@{
            PSTypeName     = 'SnapShotManager.DeleteResult'
            VMName         = $VMName
            SnapshotName   = $SnapshotName
            Removed        = $true
            PreviousStatus = $safety.Status
            Forced         = [bool]$Force
        }
    }
}
