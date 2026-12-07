# 07 — Capstone Scenario: PowerCLI vCenter Datastore Decommission in 3 Passes

## Everyday Scenario & Why a Plain Script Hurts

Let's put every concept from Chapters `01`–`06` together on one realistic infrastructure scenario.

Suppose the SAN team has migrated workloads off an old storage array (`OLD-SAN-*`) onto a new array, and you need a PowerCLI automation tool to safely decommission the retired datastores:
1. Connect to vCenter (`Connect-VIServer`).
2. Look up candidate datastores (`Get-Datastore`).
3. **Rule 1 (`Core / Policy`):** Verify each datastore is accessible and has **zero workloads** (`0` VMs, `0` templates).
4. Place the datastore into Maintenance Mode (`Set-Datastore -MaintenanceMode $true`).
5. **Rule 2 (`Core / Policy`):** Re-check the datastore state *after* Step 4 to confirm vCenter actually placed it in `Maintenance` state with `0` straggler VMs.
6. Permanently remove the datastore (`Remove-Datastore`).
7. Export a `.csv` audit report (`Export-Csv`).

Why this scenario makes every architectural boundary crystal clear:
- **Step 5 depends on Step 4's live vCenter call.** You cannot check Rule 2 up front before touching vCenter.
- In a single tangled script, you cannot test Rule 1 and Rule 2 offline without VMware PowerCLI installed, and you cannot dry-run the orchestration loop without risking real LUN deletion.

Below is this exact scenario built across **Pass 1 (Pure A-Frame)**, **Pass 2 (Pure Hexagonal)**, and **Pass 3 (Macro A-Frame + Selective Adapter Interface)**.

---

## Visual Mental Models

```text
PASS 1: PURE A-FRAME (Macro = A-Frame, Zero Interfaces)
                 Invoke-Decom.ps1 (Coordinator)
                  /                          \
                 v                            v
        Policy.ps1 (Core / Policy)     Adapters.ps1 (Adapter)
        - Two pure check functions     - Direct PowerCLI + Export-Csv functions
        - Zero interfaces / Zero I/O   - Zero business rules


PASS 2: PURE HEXAGONAL (Core Owns the Sequence & Calls Out Mid-Decision)
              Invoke-Decom.ps1 (Coordinator — 6 lines of startup wiring)
               |                                                |
      creates real Adapters                        hands them into Core / Policy
               v                                                v
       Adapters.ps1 (Adapter) -- fulfills --> [Ports.ps1 (Port / Interface)] <-- calls mid-step -- Policy.ps1 (Core / Policy)
                                              (IVCenterPort + IReportPort)                         (Owns full workflow + rules)


PASS 3: MACRO A-FRAME + SELECTIVE ADAPTER INTERFACE (Pragmatic Enterprise Hybrid)
                         Invoke-Decom.ps1 (Coordinator)
                        /              |               \
                       v               |                v
         Policy.ps1 (Core / Policy)    |     Export-DecommissionCsvAdapter
         - ZERO interfaces here!       |     - NO interface needed! (Fast local file/DB)
         - Two pure check functions    |
                                       v
                         [IVCenterClient (Port / Interface)]
                                  /                \
                                 v                  v
                   PowerCliVCenterClient     FakeVCenterClient
                   (Live vCenter PowerCLI)   (Safe offline dry-run / test fake)
```

---

## How the Boundaries Differ

### Pass 1 — Pure A-Frame (`Coordinator` Runs `Adapter -> Core #1 -> Adapter -> Core #2 -> Adapter`)

In Pure A-Frame, `Core / Policy` **never** triggers external systems mid-decision. Because Maintenance Mode happens between Rule 1 and Rule 2, `Policy.ps1` defines **two pure functions**, and `Coordinator` orchestrates the back-and-forth steps:

```powershell
# 1. Models.ps1 — DATA MODEL
function New-DatastoreSnapshot ([string]$Name, [string]$Id, [string]$State, [int]$VmCount, [int]$TemplateCount) {
    [PSCustomObject]@{ Name = $Name; Id = $Id; State = $State; VmCount = $VmCount; TemplateCount = $TemplateCount }
}
function New-PolicyDecision ([bool]$Allowed, [string]$Status, [string]$Reason) {
    [PSCustomObject]@{ Allowed = $Allowed; Status = $Status; Reason = $Reason }
}
function New-DecommissionReportRow ([string]$DatastoreName, [string]$FinalAction, [string]$Reason, [datetime]$TimestampUtc) {
    [PSCustomObject]@{ DatastoreName = $DatastoreName; FinalAction = $FinalAction; Reason = $Reason; TimestampUtc = $TimestampUtc.ToString('o') }
}

# 2. Policy.ps1 — CORE / POLICY (Zero PowerCLI, zero Export-Csv, zero interfaces)
function Test-DatastoreSafeForMaintenance ([PSCustomObject]$Snapshot) {
    if ($Snapshot.State -eq 'Unavailable') {
        return New-PolicyDecision $false 'Skipped' 'Datastore is Unavailable'
    }
    if ($Snapshot.VmCount -gt 0 -or $Snapshot.TemplateCount -gt 0) {
        return New-PolicyDecision $false 'Skipped' "Contains $($Snapshot.VmCount) VM(s) and $($Snapshot.TemplateCount) template(s)"
    }
    return New-PolicyDecision $true 'SafeForMaintenance' 'Zero workloads detected'
}

function Test-DatastoreConfirmedInMaintenance ([PSCustomObject]$UpdatedSnapshot) {
    if ($UpdatedSnapshot.State -ne 'Maintenance') {
        return New-PolicyDecision $false 'Aborted' "Expected 'Maintenance', got '$($UpdatedSnapshot.State)'"
    }
    if ($UpdatedSnapshot.VmCount -gt 0) {
        return New-PolicyDecision $false 'Aborted' 'New VM appeared during transition'
    }
    return New-PolicyDecision $true 'ReadyForRemoval' 'Confirmed in Maintenance Mode'
}

# 3. Adapters.ps1 — ADAPTER (Thin PowerCLI + CSV wrappers; zero safety rules)
function Get-CandidateDatastoreSnapshots ([string]$NamePrefix) {
    foreach ($ds in (Get-Datastore -Name "$NamePrefix*")) {
        New-DatastoreSnapshot $ds.Name $ds.Id ([string]$ds.State) @(Get-VM -Datastore $ds).Count @(Get-Template -Datastore $ds).Count
    }
}
function Set-DatastoreMaintenanceAdapter ([string]$DatastoreName) {
    $u = Set-Datastore -Datastore $DatastoreName -MaintenanceMode $true -Confirm:$false -ErrorAction Stop
    New-DatastoreSnapshot $u.Name $u.Id ([string]$u.State) @(Get-VM -Datastore $u).Count @(Get-Template -Datastore $u).Count
}
function Remove-DatastoreAdapter ([string]$DatastoreName, [string]$VMHostName) {
    Remove-Datastore -Datastore $DatastoreName -VMHost $VMHostName -Confirm:$false -ErrorAction Stop
}
function Export-DecommissionCsvAdapter ([PSCustomObject[]]$Rows, [string]$CsvPath) {
    $Rows | Export-Csv -Path $CsvPath -NoTypeInformation
}

# 4. Invoke-Decom.ps1 — COORDINATOR
function Invoke-OldSanDecommission ([string]$OldArrayPrefix, [string]$ReferenceHostName, [string]$ReportCsvPath) {
    $candidates = @(Get-CandidateDatastoreSnapshots -NamePrefix $OldArrayPrefix)
    $rows = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($ds in $candidates) {
        $now = (Get-Date).ToUniversalTime()
        $d1 = Test-DatastoreSafeForMaintenance $ds
        if (-not $d1.Allowed) { $rows.Add((New-DecommissionReportRow $ds.Name $d1.Status $d1.Reason $now)); continue }

        $afterMaint = Set-DatastoreMaintenanceAdapter $ds.Name
        $d2 = Test-DatastoreConfirmedInMaintenance $afterMaint
        if (-not $d2.Allowed) { $rows.Add((New-DecommissionReportRow $ds.Name $d2.Status $d2.Reason $now)); continue }

        Remove-DatastoreAdapter $ds.Name $ReferenceHostName
        $rows.Add((New-DecommissionReportRow $ds.Name 'Removed' $d2.Reason $now))
    }
    Export-DecommissionCsvAdapter $rows $ReportCsvPath
}
```

---

### Pass 2 — Pure Hexagonal (`Core / Policy` Owns the Workflow via `Ports.ps1`)

In Pure Hexagonal, the loop moves **out of `Coordinator`** and **into `Policy.ps1`**. Because `Policy.ps1` triggers Maintenance Mode and Remove Datastore **right then and there mid-decision**, every external boundary must be wrapped in a `Port / Interface` (`IVCenterPort` and `IReportPort`):

```powershell
# Ports.ps1 — PORT / INTERFACE (Mandatory for EVERY external dependency in Pure Hexagonal)
class IVCenterPort {
    [PSCustomObject[]] GetCandidateSnapshots([string]$NamePrefix)        { throw 'Must be implemented by an Adapter' }
    [PSCustomObject]   EnterMaintenanceMode([string]$DatastoreName)      { throw 'Must be implemented by an Adapter' }
    [void]             RemoveDatastore([string]$Name, [string]$HostName) { throw 'Must be implemented by an Adapter' }
}
class IReportPort {
    [void] WriteReport([PSCustomObject[]]$Rows, [string]$Destination)    { throw 'Must be implemented by an Adapter' }
}

# Policy.ps1 — CORE / POLICY (Triggers external calls mid-decision through Ports)
function Invoke-DatastoreDecommissionPolicy (
    [IVCenterPort]$VCenterPort,
    [IReportPort]$ReportPort,
    [string]$OldArrayPrefix,
    [string]$ReferenceHostName,
    [string]$ReportDestination
) {
    $rows = [System.Collections.Generic.List[PSCustomObject]]::new()
    foreach ($ds in @($VCenterPort.GetCandidateSnapshots($OldArrayPrefix))) {
        $now = (Get-Date).ToUniversalTime()
        if ($ds.State -eq 'Unavailable' -or $ds.VmCount -gt 0 -or $ds.TemplateCount -gt 0) {
            $rows.Add((New-DecommissionReportRow $ds.Name 'Skipped' 'Unavailable or contains workloads' $now))
            continue
        }
        $afterMaint = $VCenterPort.EnterMaintenanceMode($ds.Name)   # <-- Called mid-decision inside Core!
        if ($afterMaint.State -ne 'Maintenance' -or $afterMaint.VmCount -gt 0) {
            $rows.Add((New-DecommissionReportRow $ds.Name 'Aborted' 'Maintenance state not confirmed' $now))
            continue
        }
        $VCenterPort.RemoveDatastore($ds.Name, $ReferenceHostName)
        $rows.Add((New-DecommissionReportRow $ds.Name 'Removed' 'Confirmed in Maintenance Mode' $now))
    }
    $ReportPort.WriteReport($rows.ToArray(), $ReportDestination)
}
```
- **Gain:** Impossible for any caller to reach `RemoveDatastore` without passing both rules inside `Policy.ps1`.
- **Cost:** Even testing a 2-line `VmCount -gt 0` rule now requires constructing `FakeVCenterAdapter` and `FakeReportAdapter` classes.

---

### Pass 3 — Macro A-Frame + Selective Adapter Interface (The Pragmatic Hybrid)

Pass 3 combines the best of Pass 1 and Pass 2:
- **Macro = Pass 1 A-Frame:** `Models.ps1` and `Policy.ps1` remain **100% unchanged from Pass 1** (zero interfaces in `Core / Policy`; zero-fake rule tests!).
- **Micro = Selective Interface ONLY where needed:** External vCenter gets `IVCenterClient` + `FakeVCenterClient` so `Coordinator` can be tested offline, while local `Export-DecommissionCsvAdapter` uses **no interface** because writing to a temp `.csv` file (or local test database) already works offline:

```powershell
# Adapters.ps1 — Selective IVCenterClient ONLY for risky external vCenter; plain function for local CSV
class IVCenterClient {
    [PSCustomObject[]] GetCandidateSnapshots([string]$NamePrefix)        { throw 'Not implemented' }
    [PSCustomObject]   EnterMaintenanceMode([string]$DatastoreName)      { throw 'Not implemented' }
    [void]             RemoveDatastore([string]$Name, [string]$HostName) { throw 'Not implemented' }
}

class PowerCliVCenterClient : IVCenterClient {
    # ... wraps live Get-Datastore / Set-Datastore / Remove-Datastore ...
}

class FakeVCenterClient : IVCenterClient {
    [hashtable]$Datastores = @{}
    [System.Collections.Generic.List[string]]$RemovedNames = [System.Collections.Generic.List[string]]::new()

    FakeVCenterClient([PSCustomObject[]]$SeedSnapshots) {
        foreach ($s in $SeedSnapshots) { $this.Datastores[$s.Name] = $s }
    }
    [PSCustomObject[]] GetCandidateSnapshots([string]$NamePrefix) {
        return @($this.Datastores.Values | Where-Object Name -like "$NamePrefix*")
    }
    [PSCustomObject] EnterMaintenanceMode([string]$DatastoreName) {
        $ds = $this.Datastores[$DatastoreName]; $ds.State = 'Maintenance'; return $ds
    }
    [void] RemoveDatastore([string]$Name, [string]$HostName) {
        $this.RemovedNames.Add($Name)
    }
}

# Invoke-Decom.ps1 — COORDINATOR (Macro A-Frame loop + injected IVCenterClient + direct CSV call)
function Invoke-OldSanDecommission (
    [IVCenterClient]$VCenterClient,
    [string]$OldArrayPrefix,
    [string]$ReferenceHostName,
    [string]$ReportCsvPath
) {
    $candidates = @($VCenterClient.GetCandidateSnapshots($OldArrayPrefix))
    $rows = [System.Collections.Generic.List[PSCustomObject]]::new()

    foreach ($ds in $candidates) {
        $now = (Get-Date).ToUniversalTime()
        $d1 = Test-DatastoreSafeForMaintenance $ds                   # Pure Core / Policy #1 (0 interfaces!)
        if (-not $d1.Allowed) { $rows.Add((New-DecommissionReportRow $ds.Name $d1.Status $d1.Reason $now)); continue }

        $afterMaint = $VCenterClient.EnterMaintenanceMode($ds.Name)  # Adapter via IVCenterClient
        $d2 = Test-DatastoreConfirmedInMaintenance $afterMaint       # Pure Core / Policy #2 (0 interfaces!)
        if (-not $d2.Allowed) { $rows.Add((New-DecommissionReportRow $ds.Name $d2.Status $d2.Reason $now)); continue }

        $VCenterClient.RemoveDatastore($ds.Name, $ReferenceHostName)
        $rows.Add((New-DecommissionReportRow $ds.Name 'Removed' $d2.Reason $now))
    }

    Export-DecommissionCsvAdapter -Rows $rows -CsvPath $ReportCsvPath # Direct Adapter (0 interface ceremony!)
}
```

---

## Quick Takeaway & Related Notes

- **5-Second Anchor:** Keep **Macro A-Frame** (`Policy.ps1` 100% pure with zero interfaces) and place **Micro Selective Interfaces** (`IVCenterClient`) **only** in front of slow or dangerous external `Adapters` that need offline `Fake` stand-ins—skipping interfaces completely on local persistence like CSV or `DbContext`.
- **Reading Path:** **Previous:** [Chapter 06: Blank-Screen Inside-Out Thinking Order](./06-blank-screen-inside-out-thinking-order.md) | **Index:** [Curriculum Reference Map](./README.md)

