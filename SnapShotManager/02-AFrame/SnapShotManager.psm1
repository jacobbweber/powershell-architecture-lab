Set-StrictMode -Version Latest

$script:ModuleRoot = $PSScriptRoot

$layerPaths = @(
    (Join-Path -Path $PSScriptRoot -ChildPath 'private/core'),
    (Join-Path -Path $PSScriptRoot -ChildPath 'private/adapters'),
    (Join-Path -Path $PSScriptRoot -ChildPath 'public')
)

foreach ($layerPath in $layerPaths) {
    if (-not (Test-Path -Path $layerPath)) { continue }

    $files = Get-ChildItem -Path $layerPath -Filter '*.ps1' -File | Sort-Object -Property Name
    foreach ($file in $files) {
        . $file.FullName
    }
}

$publicFunctions = @(
    'Get-SmsSnapshot',
    'New-SmsSnapshot',
    'Remove-SmsSnapshot'
)

Export-ModuleMember -Function $publicFunctions
