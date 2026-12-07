class HyperVSnapshotAdapter : IHyperVSnapshotPort {
    [ILogPort]$LogPort

    HyperVSnapshotAdapter() {
        $this.LogPort = $null
    }

    HyperVSnapshotAdapter([ILogPort]$LogPort) {
        $this.LogPort = $LogPort
    }

    hidden [void] AssertHyperVModule() {
        if (-not (Get-Module -Name 'Hyper-V')) {
            $available = Get-Module -ListAvailable -Name 'Hyper-V'
            if (-not $available) {
                throw "Hyper-V PowerShell module is not available on this machine. Install/enable the Hyper-V management tools and run 'Import-Module Hyper-V'."
            }
            Import-Module -Name 'Hyper-V' -ErrorAction Stop
        }
    }

    hidden [void] DebugLog([string]$FunctionName, [string]$Message) {
        if ($null -ne $this.LogPort) {
            $this.LogPort.WriteLog('DEBUG', $FunctionName, $Message)
        }
    }

    [object[]] GetSnapshots([string]$VMName) {
        $this.AssertHyperVModule()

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

        $matchingCim = [System.Collections.Generic.List[object]]::new()
        foreach ($cim in $cimSnapshots) {
            if ($null -eq $cim -or $null -eq $cim.VirtualSystemIdentifier) { continue }
            $vmKey = ([string]$cim.VirtualSystemIdentifier).ToLowerInvariant()
            if ($vmById.ContainsKey($vmKey)) {
                $matchingCim.Add($cim)
            }
        }

        $nameById = @{}
        foreach ($cim in $matchingCim) {
            $rawId = (([string]$cim.InstanceID) -replace '^Microsoft:', '').Trim()
            if (-not [string]::IsNullOrWhiteSpace($rawId)) {
                $nameById[$rawId.ToLowerInvariant()] = [string]$cim.ElementName
            }
        }

        $records = [System.Collections.Generic.List[object]]::new()
        foreach ($cim in $matchingCim) {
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

            $record = New-SmsHexSnapshotRecord `
                -VMName $resolvedVmName `
                -Name ([string]$cim.ElementName) `
                -Created ($cim.CreationTime.ToUniversalTime()) `
                -Id $snapId `
                -ParentSnapshotId $parentId `
                -ParentSnapshotName $parentName

            $this.DebugLog('HyperVSnapshotAdapter.GetSnapshots', (
                "Read CIM snapshot VM='{0}' Name='{1}' CreationTime='{2:o}'." -f $record.VMName, $record.Name, $record.Created
            ))

            $records.Add($record)
        }

        return $records.ToArray()
    }

    [object] CreateSnapshot([string]$VMName, [string]$SnapshotName) {
        $this.AssertHyperVModule()

        $raw = Hyper-V\Checkpoint-VM -Name $VMName -SnapshotName $SnapshotName -Passthru -ErrorAction Stop
        if ($null -eq $raw) {
            $raw = Hyper-V\Get-VMSnapshot -VMName $VMName -Name $SnapshotName -ErrorAction Stop | Select-Object -First 1
        }
        if ($null -eq $raw) {
            throw "Hyper-V Checkpoint-VM did not return the created snapshot '$SnapshotName' on VM '$VMName'."
        }

        $record = New-SmsHexSnapshotRecord `
            -VMName ([string]$raw.VMName) `
            -Name ([string]$raw.Name) `
            -Created ($raw.CreationTime.ToUniversalTime()) `
            -Id ($(if ($null -ne $raw.Id) { $raw.Id.ToString() } else { '' })) `
            -ParentSnapshotId ($(if ($null -ne $raw.ParentSnapshotId) { $raw.ParentSnapshotId.ToString() } else { '' })) `
            -ParentSnapshotName ($(if ($null -ne $raw.ParentSnapshotName) { [string]$raw.ParentSnapshotName } else { '' }))

        $this.DebugLog('HyperVSnapshotAdapter.CreateSnapshot', (
            "Created vendor checkpoint VM='{0}' Name='{1}' CreationTime='{2:o}'." -f $record.VMName, $record.Name, $record.Created
        ))

        return $record
    }

    [void] RemoveSnapshot([string]$VMName, [string]$SnapshotName) {
        $this.AssertHyperVModule()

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

        $this.DebugLog('HyperVSnapshotAdapter.RemoveSnapshot', (
            "Removed vendor checkpoint VM='{0}' Name='{1}'." -f $VMName, $SnapshotName
        ))
    }
}
