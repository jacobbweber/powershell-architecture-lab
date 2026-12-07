function ConvertFrom-SmsSnapshotName {
    <#
    .SYNOPSIS
        Decodes a SnapShotManager-encoded snapshot name into structured metadata.

    .DESCRIPTION
        Pure Core / Policy rule. Parses names matching
        {PurposeTag}__{VMName}__{yyyyMMddHHmmss}Z__{DescriptionSlug}.
        Legacy or manually created Hyper-V checkpoints return IsManaged = $false
        with PurposeTag = 'unmanaged'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$SnapshotName
    )

    Set-StrictMode -Version Latest

    if ($SnapshotName -match '^([a-z0-9-]+)__(.+?)__(\d{14}Z)__([a-z0-9-]+)$') {
        return [PSCustomObject]@{
            PSTypeName      = 'SnapShotManager.ParsedSnapshotName'
            IsManaged       = $true
            PurposeTag      = $Matches[1]
            VMName          = $Matches[2]
            TimestampText   = $Matches[3]
            DescriptionSlug = $Matches[4]
        }
    }

    return [PSCustomObject]@{
        PSTypeName      = 'SnapShotManager.ParsedSnapshotName'
        IsManaged       = $false
        PurposeTag      = 'unmanaged'
        VMName          = ''
        TimestampText   = ''
        DescriptionSlug = ''
    }
}
