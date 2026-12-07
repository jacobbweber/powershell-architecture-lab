function New-SmsHexFileLogAdapter {
    <#
    .SYNOPSIS
        Factory creating a FileLogAdapter implementing ILogPort.
    #>
    [CmdletBinding()]
    param(
        [string]$LogPath = ''
    )

    Set-StrictMode -Version Latest

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        return [FileLogAdapter]::new()
    }

    return [FileLogAdapter]::new($LogPath)
}

function New-SmsHexHyperVSnapshotAdapter {
    <#
    .SYNOPSIS
        Factory creating a live HyperVSnapshotAdapter implementing IHyperVSnapshotPort.
    #>
    [CmdletBinding()]
    param(
        [ILogPort]$LogPort
    )

    Set-StrictMode -Version Latest

    if ($null -ne $LogPort) {
        return [HyperVSnapshotAdapter]::new($LogPort)
    }

    return [HyperVSnapshotAdapter]::new()
}

function New-SmsHexInMemorySnapshotAdapter {
    <#
    .SYNOPSIS
        Factory creating an offline InMemorySnapshotAdapter implementing IHyperVSnapshotPort.
    #>
    [CmdletBinding()]
    param(
        [string[]]$VMNames = @(),

        [object[]]$SeedSnapshots = @(),

        [Nullable[datetime]]$FixedClockUtc = $null
    )

    Set-StrictMode -Version Latest

    $adapter = [InMemorySnapshotAdapter]::new()
    $adapter.FixedClockUtc = $FixedClockUtc

    foreach ($vm in $VMNames) {
        $adapter.AddVM($vm)
    }

    foreach ($snap in $SeedSnapshots) {
        $adapter.SeedSnapshot($snap)
    }

    return $adapter
}

function New-SmsHexInMemoryLogAdapter {
    <#
    .SYNOPSIS
        Factory creating an offline InMemoryLogAdapter implementing ILogPort.
    #>
    [CmdletBinding()]
    param()

    Set-StrictMode -Version Latest

    return [InMemoryLogAdapter]::new()
}

function Get-SmsHexSnapshot {
    <#
    .SYNOPSIS
        Driving Adapter (F01): delegates snapshot listing to Core Invoke-SmsHexListSnapshots.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$VMName = '',

        [ValidateSet('active', 'stale', 'ready-to-delete')]
        [string]$Status = '',

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [IHyperVSnapshotPort]$SnapshotPort,

        [ILogPort]$LogPort,

        [datetime]$Now = (Get-Date).ToUniversalTime()
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ($null -eq $LogPort) { $LogPort = [FileLogAdapter]::new() }
    if ($null -eq $SnapshotPort) { $SnapshotPort = [HyperVSnapshotAdapter]::new($LogPort) }

    return @(
        Invoke-SmsHexListSnapshots `
            -SnapshotPort $SnapshotPort `
            -LogPort $LogPort `
            -VMName $VMName `
            -Status $Status `
            -StaleDays $StaleDays `
            -ReadyToDeleteDays $ReadyToDeleteDays `
            -Now $Now
    )
}

function New-SmsHexSnapshot {
    <#
    .SYNOPSIS
        Driving Adapter (F02): delegates snapshot creation to Core Invoke-SmsHexCreateSnapshot.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$VMName,

        [Parameter(Mandatory, Position = 1)]
        [string]$PurposeTag,

        [Parameter(Mandatory, Position = 2)]
        [string]$Description,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [IHyperVSnapshotPort]$SnapshotPort,

        [ILogPort]$LogPort,

        [datetime]$Now = (Get-Date).ToUniversalTime()
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ($null -eq $LogPort) { $LogPort = [FileLogAdapter]::new() }
    if ($null -eq $SnapshotPort) { $SnapshotPort = [HyperVSnapshotAdapter]::new($LogPort) }

    $callerCmdlet = $PSCmdlet
    $confirmAction = { param($target, $action) $callerCmdlet.ShouldProcess($target, $action) }.GetNewClosure()
    $onWarning = { param($message) $callerCmdlet.WriteWarning($message) }.GetNewClosure()

    return Invoke-SmsHexCreateSnapshot `
        -SnapshotPort $SnapshotPort `
        -LogPort $LogPort `
        -VMName $VMName `
        -PurposeTag $PurposeTag `
        -Description $Description `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays `
        -Now $Now `
        -ConfirmAction $confirmAction `
        -OnWarning $onWarning
}

function Remove-SmsHexSnapshot {
    <#
    .SYNOPSIS
        Driving Adapter (F03): delegates safe snapshot removal to Core Invoke-SmsHexRemoveSnapshot.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$VMName,

        [Parameter(Mandatory, Position = 1)]
        [string]$SnapshotName,

        [switch]$Force,

        [ValidateRange(1, 3650)]
        [int]$StaleDays = 7,

        [ValidateRange(2, 3650)]
        [int]$ReadyToDeleteDays = 30,

        [IHyperVSnapshotPort]$SnapshotPort,

        [ILogPort]$LogPort,

        [datetime]$Now = (Get-Date).ToUniversalTime()
    )

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    if ($null -eq $LogPort) { $LogPort = [FileLogAdapter]::new() }
    if ($null -eq $SnapshotPort) { $SnapshotPort = [HyperVSnapshotAdapter]::new($LogPort) }

    $callerCmdlet = $PSCmdlet
    $confirmAction = { param($target, $action) $callerCmdlet.ShouldProcess($target, $action) }.GetNewClosure()
    $onWarning = { param($message) $callerCmdlet.WriteWarning($message) }.GetNewClosure()

    return Invoke-SmsHexRemoveSnapshot `
        -SnapshotPort $SnapshotPort `
        -LogPort $LogPort `
        -VMName $VMName `
        -SnapshotName $SnapshotName `
        -Force:$Force `
        -StaleDays $StaleDays `
        -ReadyToDeleteDays $ReadyToDeleteDays `
        -Now $Now `
        -ConfirmAction $confirmAction `
        -OnWarning $onWarning
}
