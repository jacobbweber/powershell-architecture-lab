Set-StrictMode -Version Latest

$script:ModuleRoot = $PSScriptRoot

# Strict dependency order: Domain -> Ports -> UseCases -> Driven Adapters -> Driving Adapters
$loadOrder = @(
    'core/domain/SnapshotRecord.ps1',
    'core/domain/SnapshotPolicies.ps1',
    'core/ports/Ports.ps1',
    'core/usecases/SnapshotUseCases.ps1',
    'adapters/driven/FileLogAdapter.ps1',
    'adapters/driven/HyperVSnapshotAdapter.ps1',
    'adapters/driven/InMemoryAdapters.ps1',
    'adapters/driving/PublicCommands.ps1'
)

foreach ($relPath in $loadOrder) {
    $fullPath = Join-Path -Path $PSScriptRoot -ChildPath $relPath
    . $fullPath
}

$exportedFunctions = @(
    'Get-SmsHexSnapshot',
    'New-SmsHexSnapshot',
    'Remove-SmsHexSnapshot',
    'New-SmsHexHyperVSnapshotAdapter',
    'New-SmsHexFileLogAdapter',
    'New-SmsHexInMemorySnapshotAdapter',
    'New-SmsHexInMemoryLogAdapter'
)

Export-ModuleMember -Function $exportedFunctions
