function New-SmsHyperVSnapshot {
    <#
    .SYNOPSIS
        Creates a Hyper-V checkpoint and returns a plain SnapshotRecord.

    .DESCRIPTION
        Adapter boundary for Hyper-V Checkpoint-VM. Translates the returned
        vendor VMSnapshot object into a SnapShotManager.SnapshotRecord.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$VMName,

        [Parameter(Mandatory)]
        [string]$SnapshotName
    )

    Set-StrictMode -Version Latest

    Assert-SmsHyperVModule

    $raw = Hyper-V\Checkpoint-VM -Name $VMName -SnapshotName $SnapshotName -Passthru -ErrorAction Stop
    if ($null -eq $raw) {
        $raw = Hyper-V\Get-VMSnapshot -VMName $VMName -Name $SnapshotName -ErrorAction Stop | Select-Object -First 1
    }

    if ($null -eq $raw) {
        throw "Hyper-V Checkpoint-VM did not return the created snapshot '$SnapshotName' on VM '$VMName'."
    }

    $record = New-SmsSnapshotRecord `
        -VMName ([string]$raw.VMName) `
        -Name ([string]$raw.Name) `
        -Created ($raw.CreationTime.ToUniversalTime()) `
        -Id ($(if ($null -ne $raw.Id) { $raw.Id.ToString() } else { '' })) `
        -ParentSnapshotId ($(if ($null -ne $raw.ParentSnapshotId) { $raw.ParentSnapshotId.ToString() } else { '' })) `
        -ParentSnapshotName ($(if ($null -ne $raw.ParentSnapshotName) { [string]$raw.ParentSnapshotName } else { '' }))

    Write-SmsLog -Level 'DEBUG' -Function 'New-SmsHyperVSnapshot' -Message (
        "Created vendor checkpoint VM='{0}' Name='{1}' CreationTime='{2:o}'." -f $record.VMName, $record.Name, $record.Created
    )

    return $record
}
