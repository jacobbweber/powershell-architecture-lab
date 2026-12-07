@{
    RootModule        = 'SnapShotManager.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '7f4e9b28-3c6d-4b2a-9e81-1d5a6c7b8e90'
    Author            = 'Jacob'
    Description       = 'A-Frame architecture PowerShell practice module for policy-governed Hyper-V snapshot management.'
    PowerShellVersion = '7.0'
    FunctionsToExport = @(
        'Get-SmsSnapshot',
        'New-SmsSnapshot',
        'Remove-SmsSnapshot'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags = @('Hyper-V', 'Snapshot', 'A-Frame', 'Architecture')
        }
    }
}
