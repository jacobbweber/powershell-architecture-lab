function Test-SmsDeleteSafety {
    <#
    .SYNOPSIS
        Evaluates all pre-delete Core / Policy safety rules without performing I/O.

    .DESCRIPTION
        Enforces exact snapshot naming (no wildcards), existence check, parent-child
        checkpoint chain protection, and active-snapshot protection unless overridden
        with -AllowActiveDelete.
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
            $status = Get-SmsSnapshotStatus -Created $target.Created -Now $Now -StaleDays $StaleDays -ReadyToDeleteDays $ReadyToDeleteDays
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
        PSTypeName     = 'SnapShotManager.DeleteSafetyResult'
        Allowed        = ($violations.Count -eq 0)
        TargetSnapshot = $target
        Status         = $status
        Violations     = @($violations)
        Warnings       = @($warnings)
    }
}
