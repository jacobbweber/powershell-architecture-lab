function New-SmsHexSnapshotRecord {
    <#
    .SYNOPSIS
        Creates a plain Data Model record for the Hexagonal SnapShotManager module.

    .DESCRIPTION
        Pure Data Model contract shared across Core domain rules, UseCases,
        Ports, and Driven/Driving Adapters. Normalizes Created to UTC.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$VMName,

        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [datetime]$Created,

        [string]$Id = '',

        [string]$ParentSnapshotId = '',

        [string]$ParentSnapshotName = '',

        [Nullable[double]]$AgeDays = $null,

        [string]$PurposeTag = '',

        [string]$DescriptionSlug = '',

        [Nullable[bool]]$IsManaged = $null,

        [string]$Status = ''
    )

    Set-StrictMode -Version Latest

    [PSCustomObject]@{
        PSTypeName         = 'SnapShotManager.Hexagonal.SnapshotRecord'
        VMName             = $VMName
        Name               = $Name
        Created            = $Created.ToUniversalTime()
        Id                 = $Id
        ParentSnapshotId   = $ParentSnapshotId
        ParentSnapshotName = $ParentSnapshotName
        AgeDays            = $AgeDays
        PurposeTag         = $PurposeTag
        DescriptionSlug    = $DescriptionSlug
        IsManaged          = $IsManaged
        Status             = $Status
    }
}

function ConvertTo-SmsHexEnrichedSnapshotRecord {
    <#
    .SYNOPSIS
        Enriches a raw SnapshotRecord with decoded tag metadata and lifecycle status.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Record,

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest

    $parsed = ConvertFrom-SmsHexSnapshotName -SnapshotName ([string]$Record.Name)
    $status = Get-SmsHexSnapshotStatus -Created $Record.Created -Now $Now -StaleDays $StaleDays -ReadyToDeleteDays $ReadyToDeleteDays
    $ageDays = [math]::Max(0, [math]::Round(($Now.ToUniversalTime() - $Record.Created.ToUniversalTime()).TotalDays, 2))

    $id = if ($Record.PSObject.Properties['Id']) { [string]$Record.Id } else { '' }
    $parentId = if ($Record.PSObject.Properties['ParentSnapshotId']) { [string]$Record.ParentSnapshotId } else { '' }
    $parentName = if ($Record.PSObject.Properties['ParentSnapshotName']) { [string]$Record.ParentSnapshotName } else { '' }

    New-SmsHexSnapshotRecord `
        -VMName ([string]$Record.VMName) `
        -Name ([string]$Record.Name) `
        -Created $Record.Created `
        -Id $id `
        -ParentSnapshotId $parentId `
        -ParentSnapshotName $parentName `
        -AgeDays $ageDays `
        -PurposeTag $parsed.PurposeTag `
        -DescriptionSlug $parsed.DescriptionSlug `
        -IsManaged $parsed.IsManaged `
        -Status $status
}
