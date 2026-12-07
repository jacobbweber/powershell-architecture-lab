function Test-SmsCreatePolicy {
    <#
    .SYNOPSIS
        Evaluates all pre-create Core / Policy rules without performing I/O.

    .DESCRIPTION
        Checks VMName validity, PurposeTag taxonomy, Description bounds, duplicate
        snapshot names, and emits an advisory warning when stale snapshots exist.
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

    $allowedTags = Get-SmsAllowedPurposeTags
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
    elseif ([string]::IsNullOrWhiteSpace((ConvertTo-SmsDescriptionSlug -Description $trimmedDesc))) {
        $descValid = $false
        $violations.Add([PSCustomObject]@{
            Code    = 'InvalidDescription'
            Message = 'Description must contain at least one alphanumeric character.'
        })
    }

    $candidateName = ''
    if ($vmValid -and $tagValid -and $descValid) {
        $candidateName = New-SmsSnapshotName -VMName $trimmedVm -PurposeTag $normalizedTag -Description $trimmedDesc -Timestamp $Now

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
        $status = Get-SmsSnapshotStatus -Created $snap.Created -Now $Now -StaleDays $StaleDays -ReadyToDeleteDays $ReadyToDeleteDays
        if ($status -in @('stale', 'ready-to-delete')) {
            $staleCount++
        }
    }

    if ($staleCount -gt 0) {
        $displayVm = if ([string]::IsNullOrWhiteSpace($trimmedVm)) { '<unknown>' } else { $trimmedVm }
        $warnings.Add("VM '$displayVm' currently has $staleCount stale or ready-to-delete snapshot(s). Review with Get-SmsSnapshot.")
    }

    [PSCustomObject]@{
        PSTypeName  = 'SnapShotManager.CreatePolicyResult'
        Allowed     = ($violations.Count -eq 0)
        SnapshotName = $candidateName
        PurposeTag  = $normalizedTag
        Description = $trimmedDesc
        Violations  = @($violations)
        Warnings    = @($warnings)
    }
}
