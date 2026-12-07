@{
    RootModule        = 'SnapShotManager.Hexagonal.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = 'a9c3e412-8b7f-4a1d-9c52-2e6f1d4a8b30'
    Author            = 'Jacob'
    Description       = 'Pure Hexagonal (Ports & Adapters) PowerShell practice module for policy-governed Hyper-V snapshot management.'
    PowerShellVersion = '7.0'
    FunctionsToExport = @(
        'Get-SmsHexSnapshot',
        'New-SmsHexSnapshot',
        'Remove-SmsHexSnapshot',
        'New-SmsHexHyperVSnapshotAdapter',
        'New-SmsHexFileLogAdapter',
        'New-SmsHexInMemorySnapshotAdapter',
        'New-SmsHexInMemoryLogAdapter'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags = @('Hyper-V', 'Snapshot', 'Hexagonal', 'PortsAndAdapters', 'Architecture')
        }
    }
}
