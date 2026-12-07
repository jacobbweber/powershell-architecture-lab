function Remove-SmsHyperVSnapshot {
    <#
    .SYNOPSIS
        Removes a named Hyper-V checkpoint from a VM.

    .DESCRIPTION
        Adapter boundary for Hyper-V Remove-VMSnapshot. Resolves the live snapshot
        GUID via CIM and Hyper-V\Get-VMSnapshot -Id so newly created checkpoints in
        the same PowerShell session are removed reliably despite -VMName caching.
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

    $vm = Hyper-V\Get-VM -Name $VMName -ErrorAction Stop | Select-Object -First 1
    $targetId = ''

    if ($null -ne $vm -and $null -ne $vm.Id) {
        $vmIdKey = $vm.Id.ToString().ToLowerInvariant()
        $cimMatches = @(
            Get-CimInstance -Namespace 'root\virtualization\v2' `
                -ClassName 'Msvm_VirtualSystemSettingData' `
                -Filter "VirtualSystemType LIKE 'Microsoft:Hyper-V:Snapshot:%'" `
                -ErrorAction Stop |
                Where-Object {
                    $null -ne $_.VirtualSystemIdentifier -and
                    ([string]$_.VirtualSystemIdentifier).ToLowerInvariant() -eq $vmIdKey -and
                    [string]$_.ElementName -eq $SnapshotName
                }
        )

        if ($cimMatches.Count -gt 0) {
            $targetId = (([string]$cimMatches[0].InstanceID) -replace '^Microsoft:', '').Trim()
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($targetId)) {
        $snapObj = Hyper-V\Get-VMSnapshot -Id ([guid]$targetId) -ErrorAction Stop
        Hyper-V\Remove-VMSnapshot -VMSnapshot $snapObj -Confirm:$false -ErrorAction Stop
    }
    else {
        Hyper-V\Remove-VMSnapshot -VMName $VMName -Name $SnapshotName -Confirm:$false -ErrorAction Stop
    }

    Write-SmsLog -Level 'DEBUG' -Function 'Remove-SmsHyperVSnapshot' -Message (
        "Removed vendor checkpoint VM='{0}' Name='{1}'." -f $VMName, $SnapshotName
    )
}
