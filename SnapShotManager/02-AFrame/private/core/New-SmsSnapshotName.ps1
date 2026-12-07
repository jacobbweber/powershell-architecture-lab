function Get-SmsAllowedPurposeTags {
    <#
    .SYNOPSIS
        Returns the approved Core / Policy purpose tag taxonomy.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    Set-StrictMode -Version Latest

    return @('backup', 'patching', 'testing', 'migration', 'rollback', 'incident')
}

function ConvertTo-SmsDescriptionSlug {
    <#
    .SYNOPSIS
        Converts a human description into a bounded, filesystem-safe slug.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Description
    )

    Set-StrictMode -Version Latest

    $trimmed = $Description.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        return ''
    }

    $slug = ($trimmed.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($slug.Length -gt 40) {
        $slug = $slug.Substring(0, 40).Trim('-')
    }

    return $slug
}

function New-SmsSnapshotName {
    <#
    .SYNOPSIS
        Encodes VMName, PurposeTag, UTC timestamp, and description slug into a standard snapshot name.

    .DESCRIPTION
        Pure Core / Policy rule. Because Hyper-V Checkpoint-VM has no native
        PurposeTag or Description fields, Core encodes traceability into the name:
        {PurposeTag}__{VMName}__{yyyyMMddHHmmss}Z__{DescriptionSlug}
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$VMName,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$PurposeTag,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Description,

        [datetime]$Timestamp = (Get-Date).ToUniversalTime()
    )

    Set-StrictMode -Version Latest

    $trimmedVm = $VMName.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedVm)) {
        throw [System.ArgumentException]::new('VMName cannot be empty.')
    }
    if ($trimmedVm.Contains('__')) {
        throw [System.ArgumentException]::new("VMName '$trimmedVm' cannot contain the reserved '__' delimiter.")
    }
    if ($trimmedVm -match '[\*\?\[\]`]') {
        throw [System.ArgumentException]::new("VMName '$trimmedVm' cannot contain wildcard characters.")
    }

    $normalizedTag = $PurposeTag.Trim().ToLowerInvariant()
    $allowedTags = Get-SmsAllowedPurposeTags
    if ($normalizedTag -notin $allowedTags) {
        throw [System.ArgumentException]::new(
            "PurposeTag '$PurposeTag' is not allowed. Approved tags: $($allowedTags -join ', ')."
        )
    }

    $trimmedDesc = $Description.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedDesc) -or $trimmedDesc.Length -lt 5 -or $trimmedDesc.Length -gt 120) {
        throw [System.ArgumentException]::new('Description must be between 5 and 120 characters after trimming.')
    }
    if ($trimmedDesc -match '[\x00-\x1F]') {
        throw [System.ArgumentException]::new('Description cannot contain control characters.')
    }

    $slug = ConvertTo-SmsDescriptionSlug -Description $trimmedDesc
    if ([string]::IsNullOrWhiteSpace($slug)) {
        throw [System.ArgumentException]::new('Description must contain at least one alphanumeric character.')
    }

    $utcStamp = $Timestamp.ToUniversalTime().ToString('yyyyMMddHHmmss')
    return ('{0}__{1}__{2}Z__{3}' -f $normalizedTag, $trimmedVm, $utcStamp, $slug)
}
