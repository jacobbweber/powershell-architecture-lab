function Assert-SmsHyperVModule {
    <#
    .SYNOPSIS
        Ensures the Hyper-V PowerShell module is available and loaded.

    .DESCRIPTION
        Adapter guard so Hyper-V adapters fail with an actionable error message
        when the Hyper-V module is missing, instead of an unclear command lookup error.
    #>
    [CmdletBinding()]
    param()

    Set-StrictMode -Version Latest

    if (-not (Get-Module -Name 'Hyper-V')) {
        $available = Get-Module -ListAvailable -Name 'Hyper-V'
        if (-not $available) {
            throw "Hyper-V PowerShell module is not available on this machine. Install/enable the Hyper-V management tools and run 'Import-Module Hyper-V'."
        }

        Import-Module -Name 'Hyper-V' -ErrorAction Stop
    }
}
