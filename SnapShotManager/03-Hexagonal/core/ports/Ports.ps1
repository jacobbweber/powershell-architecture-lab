# Core Port / Interface contracts for Pure Hexagonal SnapShotManager.
# Zero Hyper-V cmdlets, zero file paths, zero concrete Adapter dependencies.

class IHyperVSnapshotPort {
    [object[]] GetSnapshots([string]$VMName) {
        throw [System.NotImplementedException]::new('IHyperVSnapshotPort.GetSnapshots must be implemented by a Driven Adapter.')
    }

    [object] CreateSnapshot([string]$VMName, [string]$SnapshotName) {
        throw [System.NotImplementedException]::new('IHyperVSnapshotPort.CreateSnapshot must be implemented by a Driven Adapter.')
    }

    [void] RemoveSnapshot([string]$VMName, [string]$SnapshotName) {
        throw [System.NotImplementedException]::new('IHyperVSnapshotPort.RemoveSnapshot must be implemented by a Driven Adapter.')
    }
}

class ILogPort {
    [void] WriteLog([string]$Level, [string]$FunctionName, [string]$Message) {
        throw [System.NotImplementedException]::new('ILogPort.WriteLog must be implemented by a Driven Adapter.')
    }
}
