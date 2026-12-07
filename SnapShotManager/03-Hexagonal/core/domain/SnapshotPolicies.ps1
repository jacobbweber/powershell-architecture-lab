function Get-SmsHexAllowedPurposeTags {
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

function ConvertTo-SmsHexDescriptionSlug {
    <#
    .SYNOPSIS
        Converts a human description into a bounded, lowercase alphanumeric slug.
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

function Get-SmsHexSnapshotStatus {
    <#
    .SYNOPSIS
        Classifies snapshot lifecycle status ('active', 'stale', 'ready-to-delete').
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

function New-SmsHexSnapshotName {
    <#
    .SYNOPSIS
        Encodes VMName, PurposeTag, UTC timestamp, and description slug into a standard snapshot name.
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
    $allowedTags = Get-SmsHexAllowedPurposeTags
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

    $slug = ConvertTo-SmsHexDescriptionSlug -Description $trimmedDesc
    if ([string]::IsNullOrWhiteSpace($slug)) {
        throw [System.ArgumentException]::new('Description must contain at least one alphanumeric character.')
    }

    $utcStamp = $Timestamp.ToUniversalTime().ToString('yyyyMMddHHmmss')
    return ('{0}__{1}__{2}Z__{3}' -f $normalizedTag, $trimmedVm, $utcStamp, $slug)
}

function ConvertFrom-SmsHexSnapshotName {
    <#
    .SYNOPSIS
        Decodes a managed snapshot name or returns an unmanaged fallback descriptor.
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
            PSTypeName      = 'SnapShotManager.Hexagonal.ParsedSnapshotName'
            IsManaged       = $true
            PurposeTag      = $Matches[1]
            VMName          = $Matches[2]
            TimestampText   = $Matches[3]
            DescriptionSlug = $Matches[4]
        }
    }

    return [PSCustomObject]@{
        PSTypeName      = 'SnapShotManager.Hexagonal.ParsedSnapshotName'
        IsManaged       = $false
        PurposeTag      = 'unmanaged'
        VMName          = ''
        TimestampText   = ''
        DescriptionSlug = ''
    }
}

function Test-SmsHexCreatePolicy {
    <#
    .SYNOPSIS
        Evaluates all pre-create Core / Policy rules without performing I/O.
    #>
    [CmdletBinding()]
    param(
        [string]$VMName = '',

        [string]$PurposeTag = '',

        [string]$Description = '',

        [object[]]$ExistingSnapshots = @(),

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest

    $violations = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()

    $trimmedVm = if ($null -eq $VMName) { '' } else { $VMName.Trim() }
    $normalizedTag = if ($null -eq $PurposeTag) { '' } else { $PurposeTag.Trim().ToLowerInvariant() }
    $trimmedDesc = if ($null -eq $Description) { '' } else { $Description.Trim() }

    $vmValid = $true
    if ([string]::IsNullOrWhiteSpace($trimmedVm)) {
        $vmValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'MissingVMName'
            Message = 'VMName is required to create a snapshot.'
        })
    }
    elseif ($trimmedVm.Contains('__') -or $trimmedVm -match '[\*\?\[\]`]') {
        $vmValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidVMName'
            Message = "VMName '$trimmedVm' contains disallowed delimiter '__' or wildcard characters."
        })
    }

    $allowedTags = Get-SmsHexAllowedPurposeTags
    $tagValid = $true
    if ([string]::IsNullOrWhiteSpace($normalizedTag) -or $normalizedTag -notin $allowedTags) {
        $tagValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidPurposeTag'
            Message = "PurposeTag '$PurposeTag' is invalid. Approved tags: $($allowedTags -join ', ')."
        })
    }

    $descValid = $true
    if ([string]::IsNullOrWhiteSpace($trimmedDesc) -or $trimmedDesc.Length -lt 5 -or $trimmedDesc.Length -gt 120) {
        $descValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidDescription'
            Message = 'Description must be between 5 and 120 characters.'
        })
    }
    elseif ($trimmedDesc -match '[\x00-\x1F]') {
        $descValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidDescription'
            Message = 'Description cannot contain control characters.'
        })
    }
    elseif ([string]::IsNullOrWhiteSpace((ConvertTo-SmsHexDescriptionSlug -Description $trimmedDesc))) {
        $descValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidDescription'
            Message = 'Description must contain at least one alphanumeric character.'
        })
    }

    $candidateName = ''
    if ($vmValid -and $tagValid -and $descValid) {
        $candidateName = New-SmsHexSnapshotName -VMName $trimmedVm -PurposeTag $normalizedTag -Description $trimmedDesc -Timestamp $Now

        $duplicate = @($ExistingSnapshots | Where-Object { $_.Name -eq $candidateName })
        if ($duplicate.Count -gt 0) {
            $violations.Add([PSCustomObject]@{
                Code    = 'DuplicateSnapshotName'
                Message = "Snapshot '$candidateName' already exists on VM '$trimmedVm'. Duplicate names are rejected."
            })
        }
    }

    $staleCount = 0
    foreach ($snap in @($ExistingSnapshots)) {
        if ($null -eq $snap) { continue }
        $status = Get-SmsHexSnapshotStatus -Created $snap.Created -Now $Now -StaleDays $StaleDays -ReadyToDeleteDays $ReadyToDeleteDays
        if ($status -in @('stale', 'ready-to-delete')) {
            $staleCount++
        }
    }

    if ($staleCount -gt 0) {
        $displayVm = if ([string]::IsNullOrWhiteSpace($trimmedVm)) { '<unknown>' } else { $trimmedVm }
        $warnings.Add("VM '$displayVm' currently has $staleCount stale or ready-to-delete snapshot(s). Review with Get-SmsHexSnapshot.")
    }

    [PSCustomObject]@{
        PSTypeName   = 'SnapShotManager.Hexagonal.CreatePolicyResult'
        Allowed      = ($violations.Count -eq 0)
        SnapshotName = $candidateName
        PurposeTag   = $normalizedTag
        Description  = $trimmedDesc
        Violations   = @($violations)
        Warnings     = @($warnings)
    }
}

function Test-SmsHexDeleteSafety {
    <#
    .SYNOPSIS
        Evaluates all pre-delete Core / Policy safety rules without performing I/O.
    #>
    [CmdletBinding()]
    param(
        [string]$VMName = '',

        [string]$SnapshotName = '',

        [object[]]$ExistingSnapshots = @(),

        [switch]$AllowActiveDelete,

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30
    )

    Set-StrictMode -Version Latest

    $violations = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()

    if ([string]::IsNullOrWhiteSpace($VMName)) {
        $violations.Add([PSCustomObject]@{
            Code    = 'MissingVMName'
            Message = 'VMName is required to delete a snapshot.'
        })
    }

    $nameInputMissing = [string]::IsNullOrWhiteSpace($SnapshotName)
    $hasWildcard = (-not $nameInputMissing) -and ($SnapshotName -match '[\*\?\[\]`]')

    if ($nameInputMissing) {
        $violations.Add([PSCustomObject]@{
            Code    = 'MissingSnapshotName'
            Message = 'SnapshotName is required to delete a snapshot.'
        })
    }
    elseif ($hasWildcard) {
        $violations.Add([PSCustomObject]@{
            Code    = 'WildcardNotAllowed'
            Message = "Wildcard characters are not allowed in SnapshotName ('$SnapshotName'). Deletion requires an exact name."
        })
    }

    $target = $null
    $status = ''

    if (-not $nameInputMissing -and -not $hasWildcard) {
        $target = @($ExistingSnapshots | Where-Object { $_.Name -eq $SnapshotName }) | Select-Object -First 1

        if ($null -eq $target) {
            $violations.Add([PSCustomObject]@{
                Code    = 'SnapshotNotFound'
                Message = "Snapshot '$SnapshotName' was not found on VM '$VMName'."
            })
        }
        else {
            $status = Get-SmsHexSnapshotStatus -Created $target.Created -Now $Now -StaleDays $StaleDays -ReadyToDeleteDays $ReadyToDeleteDays
            $ageDays = [math]::Round(($Now.ToUniversalTime() - $target.Created.ToUniversalTime()).TotalDays, 2)

            $targetId = if ($target.PSObject.Properties['Id']) { [string]$target.Id } else { '' }
            $children = @(
                $ExistingSnapshots | Where-Object {
                    $parentName = if ($_.PSObject.Properties['ParentSnapshotName']) { [string]$_.ParentSnapshotName } else { '' }
                    $parentId = if ($_.PSObject.Properties['ParentSnapshotId']) { [string]$_.ParentSnapshotId } else { '' }

                    ($parentName -and $parentName -eq $target.Name) -or
                    ($targetId -and $parentId -and $parentId -eq $targetId)
                }
            )

            if ($children.Count -gt 0) {
                $childNames = ($children | ForEach-Object { $_.Name }) -join ', '
                $violations.Add([PSCustomObject]@{
                    Code    = 'HasChildSnapshots'
                    Message = "Snapshot '$($target.Name)' has $($children.Count) dependent child snapshot(s) ($childNames) and cannot be deleted."
                })
            }

            if ($status -eq 'active') {
                if (-not $AllowActiveDelete) {
                    $violations.Add([PSCustomObject]@{
                        Code    = 'ActiveSnapshotProtected'
                        Message = "Snapshot '$($target.Name)' is 'active' (age $ageDays day(s), stale threshold $StaleDays day(s)). Re-run with -Force to delete an active snapshot."
                    })
                }
                else {
                    $warnings.Add("Deleting active snapshot '$($target.Name)' on VM '$VMName' (age $ageDays day(s)) because -Force was specified.")
                }
            }
        }
    }

    [PSCustomObject]@{
        PSTypeName     = 'SnapShotManager.Hexagonal.DeleteSafetyResult'
        Allowed        = ($violations.Count -eq 0)
        TargetSnapshot = $target
        Status         = $status
        Violations     = @($violations)
        Warnings       = @($warnings)
    }
}
