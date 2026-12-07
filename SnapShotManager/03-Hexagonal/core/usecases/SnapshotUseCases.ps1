function Invoke-SmsHexListSnapshots {
    <#
    .SYNOPSIS
        Pure Hexagonal UseCase (F01): lists snapshots via IHyperVSnapshotPort and logs via ILogPort.

    .DESCRIPTION
        Unlike A-Frame (where Coordinator orchestrates between Core and Adapters),
        in Pure Hexagonal Core owns the workflow and calls out exclusively through
        Port / Interface contracts.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [IHyperVSnapshotPort]$SnapshotPort,

        [Parameter(Mandatory)]
        [ILogPort]$LogPort,

        [string]$VMName = '',

        [ValidateSet('', 'active', 'stale', 'ready-to-delete')]
        [string]$Status = '',

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [datetime]$Now = (Get-Date).ToUniversalTime()
    )

    Set-StrictMode -Version Latest

    if ($ReadyToDeleteDays -le $StaleDays) {
        throw [System.ArgumentException]::new(
            "ReadyToDeleteDays ($ReadyToDeleteDays) must be greater than StaleDays ($StaleDays)."
        )
    }

    $rawRecords = @($SnapshotPort.GetSnapshots($VMName))

    $enriched = @(
        foreach ($record in $rawRecords) {
            if ($null -eq $record) { continue }
            ConvertTo-SmsHexEnrichedSnapshotRecord `
                -Record $record `
                -Now $Now `
                -StaleDays $StaleDays `
                -ReadyToDeleteDays $ReadyToDeleteDays
        }
    )

    if (-not [string]::IsNullOrWhiteSpace($Status)) {
        $enriched = @($enriched | Where-Object { $_.Status -eq $Status })
    }

    $sorted = @($enriched | Sort-Object -Property VMName, Created)

    $scopeLabel = if ([string]::IsNullOrWhiteSpace($VMName)) { 'ALL_VMS' } else { "VM='$VMName'" }
    $statusLabel = if ([string]::IsNullOrWhiteSpace($Status)) { 'ALL' } else { $Status }
    $LogPort.WriteLog('INFO', 'Invoke-SmsHexListSnapshots', (
        "Listed {0} snapshot(s) ({1}, StatusFilter={2})." -f $sorted.Count, $scopeLabel, $statusLabel
    ))

    return $sorted
}

function Invoke-SmsHexCreateSnapshot {
    <#
    .SYNOPSIS
        Pure Hexagonal UseCase (F02): validates create policy and creates via IHyperVSnapshotPort mid-workflow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [IHyperVSnapshotPort]$SnapshotPort,

        [Parameter(Mandatory)]
        [ILogPort]$LogPort,

        [Parameter(Mandatory)]
        [string]$VMName,

        [Parameter(Mandatory)]
        [string]$PurposeTag,

        [Parameter(Mandatory)]
        [string]$Description,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [scriptblock]$ConfirmAction = { param($Target, $Action) $true },

        [scriptblock]$OnWarning = { param($Message) Write-Warning $Message }
    )

    Set-StrictMode -Version Latest

    $existing = @($SnapshotPort.GetSnapshots($VMName))

    $decision = Test-SmsHexCreatePolicy `
        -VMName $VMName `
        -PurposeTag $PurposeTag `
        -Description $Description `
        -ExistingSnapshots $existing `
        -Now $Now `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays

    if (-not $decision.Allowed) {
        $reasonText = ($decision.Violations | ForEach-Object { "[$($_.Code)] $($_.Message)" }) -join ' '
        $LogPort.WriteLog('WARN', 'Invoke-SmsHexCreateSnapshot', (
            "Blocked snapshot creation on VM '{0}': {1}" -f $VMName, $reasonText
        ))
        throw $reasonText
    }

    foreach ($warning in $decision.Warnings) {
        $LogPort.WriteLog('WARN', 'Invoke-SmsHexCreateSnapshot', $warning)
        & $OnWarning $warning
    }

    if (& $ConfirmAction "$VMName/$($decision.SnapshotName)" 'Create Hyper-V snapshot') {
        $created = $SnapshotPort.CreateSnapshot($VMName, $decision.SnapshotName)
        $enriched = ConvertTo-SmsHexEnrichedSnapshotRecord `
            -Record $created `
            -Now $Now `
            -StaleDays $StaleDays `
            -ReadyToDeleteDays $ReadyToDeleteDays

        $LogPort.WriteLog('INFO', 'Invoke-SmsHexCreateSnapshot', (
            "Created snapshot '{0}' on VM '{1}' (PurposeTag='{2}', Description='{3}')." -f `
                $enriched.Name, $enriched.VMName, $decision.PurposeTag, $decision.Description
        ))

        return $enriched
    }
}

function Invoke-SmsHexRemoveSnapshot {
    <#
    .SYNOPSIS
        Pure Hexagonal UseCase (F03): enforces safety gates and deletes via IHyperVSnapshotPort mid-workflow.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [IHyperVSnapshotPort]$SnapshotPort,

        [Parameter(Mandatory)]
        [ILogPort]$LogPort,

        [Parameter(Mandatory)]
        [string]$VMName,

        [Parameter(Mandatory)]
        [string]$SnapshotName,

        [switch]$Force,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [datetime]$Now = (Get-Date).ToUniversalTime(),

        [scriptblock]$ConfirmAction = { param($Target, $Action) $true },

        [scriptblock]$OnWarning = { param($Message) Write-Warning $Message }
    )

    Set-StrictMode -Version Latest

    $existing = @($SnapshotPort.GetSnapshots($VMName))

    $safety = Test-SmsHexDeleteSafety `
        -VMName $VMName `
        -SnapshotName $SnapshotName `
        -ExistingSnapshots $existing `
        -AllowActiveDelete:$Force `
        -Now $Now `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays

    if (-not $safety.Allowed) {
        $reasonText = ($safety.Violations | ForEach-Object { "[$($_.Code)] $($_.Message)" }) -join ' '
        $LogPort.WriteLog('WARN', 'Invoke-SmsHexRemoveSnapshot', (
            "Blocked snapshot deletion '{0}' on VM '{1}': {2}" -f $SnapshotName, $VMName, $reasonText
        ))
        throw $reasonText
    }

    foreach ($warning in $safety.Warnings) {
        $LogPort.WriteLog('WARN', 'Invoke-SmsHexRemoveSnapshot', $warning)
        & $OnWarning $warning
    }

    if (& $ConfirmAction "$VMName/$SnapshotName" 'Remove Hyper-V snapshot') {
        $SnapshotPort.RemoveSnapshot($VMName, $SnapshotName)

        $LogPort.WriteLog('INFO', 'Invoke-SmsHexRemoveSnapshot', (
            "Removed snapshot '{0}' from VM '{1}' (PreviousStatus='{2}', Forced={3})." -f `
                $SnapshotName, $VMName, $safety.Status, [bool]$Force
        ))

        return [PSCustomObject]@{
            PSTypeName     = 'SnapShotManager.Hexagonal.DeleteResult'
            VMName         = $VMName
            SnapshotName   = $SnapshotName
            Removed        = $true
            PreviousStatus = $safety.Status
            Forced         = [bool]$Force
        }
    }
}
