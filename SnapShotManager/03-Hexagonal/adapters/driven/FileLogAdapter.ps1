$script:DefaultHexLogPath = Join-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -ChildPath (Join-Path -Path 'logs' -ChildPath 'snapshotmanager-hex.log')

class FileLogAdapter : ILogPort {
    [string]$LogPath

    FileLogAdapter() {
        $moduleRootVar = Get-Variable -Name 'ModuleRoot' -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $moduleRootVar -and -not [string]::IsNullOrWhiteSpace([string]$moduleRootVar.Value)) {
            $this.LogPath = Join-Path -Path ([string]$moduleRootVar.Value) -ChildPath (Join-Path -Path 'logs' -ChildPath 'snapshotmanager-hex.log')
        }
        else {
            $this.LogPath = $script:DefaultHexLogPath
        }
    }

    FileLogAdapter([string]$LogPath) {
        $this.LogPath = $LogPath
    }

    [void] WriteLog([string]$Level, [string]$FunctionName, [string]$Message) {
        $line = '{0:o} [{1}] [{2}] {3}' -f (Get-Date).ToUniversalTime(), $Level, $FunctionName, $Message

        try {
            $logDir = Split-Path -Path $this.LogPath -Parent -ErrorAction Stop
            if (-not [string]::IsNullOrWhiteSpace($logDir) -and -not (Test-Path -Path $logDir -ErrorAction Stop)) {
                $null = New-Item -Path $logDir -ItemType Directory -Force -ErrorAction Stop
            }
            Add-Content -Path $this.LogPath -Value $line -Encoding UTF8 -ErrorAction Stop
        }
        catch {
            Write-Warning "FileLogAdapter failed: $($_.Exception.Message)"
        }
    }
}
