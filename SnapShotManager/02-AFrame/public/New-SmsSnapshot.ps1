function New-SmsSnapshot {
    <#
    .SYNOPSIS
        Creates a policy-compliant Hyper-V VM snapshot with a required purpose tag and description.

    .DESCRIPTION
        Coordinator for F02 (Create Snapshot). Reads current VM snapshots via the
        Adapter, evaluates Core / Policy pre-create rules, executes Checkpoint-VM
        through the Adapter, and logs an INFO audit record.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$VMName,

        [Parameter(Mandatory, Position = 1)]
        [string]$PurposeTag,

        [Parameter(Mandatory, Position = 2)]
        [string]$Description,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $now = (Get-Date).ToUniversalTime()
    $existing = @(Get-SmsHyperVSnapshot -VMName $VMName)

    $decision = Test-SmsCreatePolicy `
        -VMName $VMName `
        -PurposeTag $PurposeTag `
        -Description $Description `
        -ExistingSnapshots $existing `
        -Now $now `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays

    if (-not $decision.Allowed) {
        $reasonText = ($decision.Violations | ForEach-Object { "[$($_.Code)] $($_.Message)" }) -join ' '
        Write-SmsLog -Level 'WARN' -Function 'New-SmsSnapshot' -Message (
            "Blocked snapshot creation on VM '{0}': {1}" -f $VMName, $reasonText
        )
        throw $reasonText
    }

    foreach ($warning in $decision.Warnings) {
        Write-SmsLog -Level 'WARN' -Function 'New-SmsSnapshot' -Message $warning
        Write-Warning $warning
    }

    if ($PSCmdlet.ShouldProcess("$VMName/$($decision.SnapshotName)", 'Create Hyper-V snapshot')) {
        $created = New-SmsHyperVSnapshot -VMName $VMName -SnapshotName $decision.SnapshotName
        $enriched = ConvertTo-SmsEnrichedSnapshotRecord `
            -Record $created `
            -Now $now `
            -StaleDays $StaleDays `
            -ReadyToDeleteDays $ReadyToDeleteDays

        Write-SmsLog -Level 'INFO' -Function 'New-SmsSnapshot' -Message (
            "Created snapshot '{0}' on VM '{1}' (PurposeTag='{2}', Description='{3}')." -f `
                $enriched.Name, $enriched.VMName, $decision.PurposeTag, $decision.Description
        )

        return $enriched
    }
}
