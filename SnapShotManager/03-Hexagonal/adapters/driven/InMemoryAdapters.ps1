class InMemorySnapshotAdapter : IHyperVSnapshotPort {
    [System.Collections.Generic.HashSet[string]]$KnownVMs
    [System.Collections.Generic.List[object]]$Snapshots
    [Nullable[datetime]]$FixedClockUtc

    InMemorySnapshotAdapter() {
        $this.KnownVMs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $this.Snapshots = [System.Collections.Generic.List[object]]::new()
        $this.FixedClockUtc = $null
    }

    [void] AddVM([string]$VMName) {
        if (-not [string]::IsNullOrWhiteSpace($VMName)) {
            $null = $this.KnownVMs.Add($VMName.Trim())
        }
    }

    [void] SeedSnapshot([object]$Record) {
        if ($null -eq $Record) { return }
        $this.AddVM([string]$Record.VMName)
        $this.Snapshots.Add($Record)
    }

    [object[]] GetSnapshots([string]$VMName) {
        if (-not [string]::IsNullOrWhiteSpace($VMName)) {
            if (-not $this.KnownVMs.Contains($VMName)) {
                throw "VM '$VMName' was not found on this Hyper-V host."
            }
            $filtered = @($this.Snapshots | Where-Object { $_.VMName -eq $VMName })
            return $filtered
        }

        return $this.Snapshots.ToArray()
    }

    [object] CreateSnapshot([string]$VMName, [string]$SnapshotName) {
        if (-not $this.KnownVMs.Contains($VMName)) {
            throw "VM '$VMName' was not found on this Hyper-V host."
        }

        $createdAt = if ($null -ne $this.FixedClockUtc) {
            ([datetime]$this.FixedClockUtc).ToUniversalTime()
        }
        else {
            (Get-Date).ToUniversalTime()
        }

        $record = New-SmsHexSnapshotRecord `
            -VMName $VMName `
            -Name $SnapshotName `
            -Created $createdAt `
            -Id ([guid]::NewGuid().ToString())

        $this.Snapshots.Add($record)
        return $record
    }

    [void] RemoveSnapshot([string]$VMName, [string]$SnapshotName) {
        $idx = -1
        for ($i = 0; $i -lt $this.Snapshots.Count; $i++) {
            $item = $this.Snapshots[$i]
            if ($item.VMName -eq $VMName -and $item.Name -eq $SnapshotName) {
                $idx = $i
                break
            }
        }

        if ($idx -lt 0) {
            throw "Snapshot '$SnapshotName' was not found on VM '$VMName'."
        }

        $this.Snapshots.RemoveAt($idx)
    }
}

class InMemoryLogAdapter : ILogPort {
    [System.Collections.Generic.List[object]]$Entries

    InMemoryLogAdapter() {
        $this.Entries = [System.Collections.Generic.List[object]]::new()
    }

    [void] WriteLog([string]$Level, [string]$FunctionName, [string]$Message) {
        $this.Entries.Add([PSCustomObject]@{
            TimestampUtc = (Get-Date).ToUniversalTime()
            Level        = $Level
            FunctionName = $FunctionName
            Message      = $Message
        })
    }
}
