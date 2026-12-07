function Get-SmsHyperVSnapshot {
    <#
    .SYNOPSIS
        Reads Hyper-V VM snapshots and translates them into plain SnapshotRecord objects.

    .DESCRIPTION
        Adapter boundary for Hyper-V read calls. Uses module-qualified Hyper-V\Get-VM
        to validate and resolve target VMs, and queries CIM Msvm_VirtualSystemSettingData
        directly because Hyper-V\Get-VMSnapshot -VMName caches stale results in-process
        after Checkpoint-VM in PowerShell 7.
    #>
    [CmdletBinding()]
    param(
        [string]$VMName = ''
    )

    Set-StrictMode -Version Latest

    Assert-SmsHyperVModule

    $vms = @()
    if (-not [string]::IsNullOrWhiteSpace($VMName)) {
        try {
            $vms = @(Hyper-V\Get-VM -Name $VMName -ErrorAction Stop)
        }
        catch {
            throw "VM '$VMName' was not found on this Hyper-V host. ($($_.Exception.Message))"
        }
    }
    else {
        $vms = @(Hyper-V\Get-VM -ErrorAction Stop)
    }

    $vmById = @{}
    foreach ($vm in $vms) {
        if ($null -eq $vm -or $null -eq $vm.Id) { continue }
        $vmById[$vm.Id.ToString().ToLowerInvariant()] = [string]$vm.Name
    }

    if ($vmById.Count -eq 0) {
        return @()
    }

    $cimSnapshots = @(
        Get-CimInstance -Namespace 'root\virtualization\v2' `
            -ClassName 'Msvm_VirtualSystemSettingData' `
            -Filter "VirtualSystemType LIKE 'Microsoft:Hyper-V:Snapshot:%'" `
            -ErrorAction Stop
    )

    $matchingCim = @(
        foreach ($cim in $cimSnapshots) {
            if ($null -eq $cim -or $null -eq $cim.VirtualSystemIdentifier) { continue }
            $vmKey = ([string]$cim.VirtualSystemIdentifier).ToLowerInvariant()
            if ($vmById.ContainsKey($vmKey)) {
                $cim
            }
        }
    )

    $nameById = @{}
    foreach ($cim in $matchingCim) {
        $rawId = (([string]$cim.InstanceID) -replace '^Microsoft:', '').Trim()
        if (-not [string]::IsNullOrWhiteSpace($rawId)) {
            $nameById[$rawId.ToLowerInvariant()] = [string]$cim.ElementName
        }
    }

    $records = foreach ($cim in $matchingCim) {
        $vmKey = ([string]$cim.VirtualSystemIdentifier).ToLowerInvariant()
        $resolvedVmName = $vmById[$vmKey]
        $snapId = (([string]$cim.InstanceID) -replace '^Microsoft:', '').Trim()

        $parentId = ''
        $parentName = ''
        if ($null -ne $cim.Parent -and ([string]$cim.Parent) -match 'InstanceID="Microsoft:([^"]+)"') {
            $parentId = $Matches[1]
            $parentKey = $parentId.ToLowerInvariant()
            if ($nameById.ContainsKey($parentKey)) {
                $parentName = $nameById[$parentKey]
            }
        }

        $record = New-SmsSnapshotRecord `
            -VMName $resolvedVmName `
            -Name ([string]$cim.ElementName) `
            -Created ($cim.CreationTime.ToUniversalTime()) `
            -Id $snapId `
            -ParentSnapshotId $parentId `
            -ParentSnapshotName $parentName

        Write-SmsLog -Level 'DEBUG' -Function 'Get-SmsHyperVSnapshot' -Message (
            "Read CIM snapshot VM='{0}' Name='{1}' CreationTime='{2:o}'." -f $record.VMName, $record.Name, $record.Created
        )

        $record
    }

    return @($records)
}
