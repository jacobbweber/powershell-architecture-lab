function Write-SmsLog {
    <#
    .SYNOPSIS
        Writes a structured log entry for SnapShotManager.

    .DESCRIPTION
        Adapter responsible for structured file I/O logging. Logging failures
        emit a Write-Warning and never throw so telemetry never breaks callers.
    #>
    [CmdletBinding()]
    param(
        [ValidateSet('ERROR', 'WARN', 'INFO', 'DEBUG')]
        [string]$Level = 'INFO',

        [Parameter(Mandatory)]
        [string]$Message,

        [string]$Function = '',

        [string]$LogPath = ''
    )

    Set-StrictMode -Version Latest

    if ([string]::IsNullOrWhiteSpace($Function)) {
        $stack = Get-PSCallStack
        if ($stack.Count -gt 1 -and -not [string]::IsNullOrWhiteSpace($stack[1].Command)) {
            $Function = $stack[1].Command
        }
        else {
            $Function = 'SnapShotManager'
        }
    }

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $moduleRootVar = Get-Variable -Name 'ModuleRoot' -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $moduleRootVar -and -not [string]::IsNullOrWhiteSpace([string]$moduleRootVar.Value)) {
            $moduleRoot = [string]$moduleRootVar.Value
        }
        else {
            $moduleRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
        }
        $LogPath = Join-Path -Path $moduleRoot -ChildPath (Join-Path -Path 'logs' -ChildPath 'snapshotmanager.log')
    }

    $line = '{0:o} [{1}] [{2}] {3}' -f (Get-Date).ToUniversalTime(), $Level, $Function, $Message

    try {
        $logDir = Split-Path -Path $LogPath -Parent -ErrorAction Stop
        if (-not [string]::IsNullOrWhiteSpace($logDir) -and -not (Test-Path -Path $logDir -ErrorAction Stop)) {
            New-Item -Path $logDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }
        Add-Content -Path $LogPath -Value $line -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        Write-Warning "Write-SmsLog failed: $($_.Exception.Message)"
    }
}
