#Requires -Version 7.0

BeforeAll {
    $moduleRoot = Split-Path -Path $PSScriptRoot -Parent
    $manifestPath = Join-Path -Path $moduleRoot -ChildPath 'SnapShotManager.Hexagonal.psd1'
    Import-Module -Name $manifestPath -Force
}

Describe 'Hexagonal Module Export Boundary' {
    It 'exports only the Driving Adapter cmdlets and Port Adapter factories' {
        $module = Get-Module -Name 'SnapShotManager.Hexagonal'
        $exported = @($module.ExportedFunctions.Keys | Sort-Object)
        $exported | Should -Be @(
            'Get-SmsHexSnapshot',
            'New-SmsHexFileLogAdapter',
            'New-SmsHexHyperVSnapshotAdapter',
            'New-SmsHexInMemoryLogAdapter',
            'New-SmsHexInMemorySnapshotAdapter',
            'New-SmsHexSnapshot',
            'Remove-SmsHexSnapshot'
        )
    }

    It 'keeps Core UseCases and Policy internals private' {
        $module = Get-Module -Name 'SnapShotManager.Hexagonal'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Invoke-SmsHexListSnapshots'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Invoke-SmsHexCreateSnapshot'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Invoke-SmsHexRemoveSnapshot'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Test-SmsHexDeleteSafety'
    }
}

Describe 'Hexagonal F01: List Snapshots (Zero-Mock In-Memory Adapters)' {
    BeforeEach {
        $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
        $script:LogPort = New-SmsHexInMemoryLogAdapter
        $script:SnapshotPort = New-SmsHexInMemorySnapshotAdapter -VMNames @('vm-a', 'vm-b') -FixedClockUtc $script:Now -SeedSnapshots @(
            [PSCustomObject]@{
                VMName = 'vm-b'; Name = 'backup__vm-b__20261101120000Z__monthly-backup'; Created = $script:Now.AddDays(-35); Id = '1'; ParentSnapshotId = ''; ParentSnapshotName = ''
            },
            [PSCustomObject]@{
                VMName = 'vm-a'; Name = 'Manual Hyper-V Checkpoint'; Created = $script:Now.AddDays(-10); Id = '2'; ParentSnapshotId = ''; ParentSnapshotName = ''
            },
            [PSCustomObject]@{
                VMName = 'vm-a'; Name = 'testing__vm-a__20261206120000Z__smoke-test'; Created = $script:Now.AddDays(-1); Id = '3'; ParentSnapshotId = ''; ParentSnapshotName = ''
            }
        )
    }

    It 'decodes managed vs unmanaged names, classifies active/stale/ready-to-delete, sorts by VMName and Created, and logs INFO' {
        $results = @(Get-SmsHexSnapshot -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now)
        $results.Count | Should -Be 3

        $results[0].VMName | Should -Be 'vm-a'
        $results[0].IsManaged | Should -BeFalse
        $results[0].PurposeTag | Should -Be 'unmanaged'
        $results[0].Status | Should -Be 'stale'

        $results[1].VMName | Should -Be 'vm-a'
        $results[1].IsManaged | Should -BeTrue
        $results[1].PurposeTag | Should -Be 'testing'
        $results[1].DescriptionSlug | Should -Be 'smoke-test'
        $results[1].Status | Should -Be 'active'

        $results[2].VMName | Should -Be 'vm-b'
        $results[2].Status | Should -Be 'ready-to-delete'

        @($script:LogPort.Entries | Where-Object { $_.Level -eq 'INFO' }).Count | Should -Be 1
    }

    It 'filters by -Status' {
        $staleOnly = @(Get-SmsHexSnapshot -VMName 'vm-a' -Status 'stale' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now)
        $staleOnly.Count | Should -Be 1
        $staleOnly[0].Name | Should -Be 'Manual Hyper-V Checkpoint'
    }

    It 'throws a terminating error when the target VM does not exist' {
        { Get-SmsHexSnapshot -VMName 'missing-vm' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now } | Should -Throw '*was not found*'
    }
}

Describe 'Hexagonal F02: Create Snapshot (Zero-Mock In-Memory Adapters)' {
    BeforeEach {
        $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
        $script:LogPort = New-SmsHexInMemoryLogAdapter
        $script:SnapshotPort = New-SmsHexInMemorySnapshotAdapter -VMNames @('db01') -FixedClockUtc $script:Now
    }

    It 'persists a policy-compliant snapshot into the port and records an INFO log' {
        $created = New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'patching' -Description 'Before SQL CU12 update' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now

        $created.VMName | Should -Be 'db01'
        $created.PurposeTag | Should -Be 'patching'
        $created.DescriptionSlug | Should -Be 'before-sql-cu12-update'
        $created.IsManaged | Should -BeTrue
        $created.Status | Should -Be 'active'

        $script:SnapshotPort.Snapshots.Count | Should -Be 1
        @($script:LogPort.Entries | Where-Object { $_.Level -eq 'INFO' }).Count | Should -Be 1
    }

    It 'blocks invalid PurposeTag, logs WARN, and persists nothing' {
        { New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'random-tag' -Description 'Valid description' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now } | Should -Throw '*InvalidPurposeTag*'

        $script:SnapshotPort.Snapshots.Count | Should -Be 0
        @($script:LogPort.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 1
    }

    It 'blocks duplicate snapshot names loudly' {
        $null = New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'backup' -Description 'Weekly backup' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now

        { New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'backup' -Description 'Weekly backup' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now } | Should -Throw '*DuplicateSnapshotName*'
        $script:SnapshotPort.Snapshots.Count | Should -Be 1
    }

    It 'emits a stale advisory warning while allowing creation' {
        $script:SnapshotPort.SeedSnapshot([PSCustomObject]@{
            VMName = 'db01'; Name = 'backup__db01__20261120120000Z__old'; Created = $script:Now.AddDays(-17); Id = 'old1'; ParentSnapshotId = ''; ParentSnapshotName = ''
        })

        $created = New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'testing' -Description 'Smoke test run' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -WarningVariable warnings -WarningAction SilentlyContinue
        $created.IsManaged | Should -BeTrue
        $warnings.Count | Should -Be 1
        $warnings[0] | Should -Match '1 stale or ready-to-delete'
    }

    It 'honors -WhatIf without mutating InMemorySnapshotAdapter' {
        $null = New-SmsHexSnapshot -VMName 'db01' -PurposeTag 'testing' -Description 'Dry run test' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -WhatIf
        $script:SnapshotPort.Snapshots.Count | Should -Be 0
    }
}

Describe 'Hexagonal F03: Delete Snapshot (Zero-Mock In-Memory Adapters)' {
    BeforeEach {
        $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
        $script:LogPort = New-SmsHexInMemoryLogAdapter
        $script:SnapshotPort = New-SmsHexInMemorySnapshotAdapter -VMNames @('db01') -FixedClockUtc $script:Now -SeedSnapshots @(
            [PSCustomObject]@{
                VMName = 'db01'; Name = 'testing__db01__20261207100000Z__fresh'; Created = $script:Now.AddHours(-2); Id = 'a1'; ParentSnapshotId = ''; ParentSnapshotName = ''
            },
            [PSCustomObject]@{
                VMName = 'db01'; Name = 'backup__db01__20261120100000Z__stale-snap'; Created = $script:Now.AddDays(-17); Id = 's1'; ParentSnapshotId = ''; ParentSnapshotName = ''
            },
            [PSCustomObject]@{
                VMName = 'db01'; Name = 'patching__db01__20261122100000Z__parent'; Created = $script:Now.AddDays(-15); Id = 'p1'; ParentSnapshotId = ''; ParentSnapshotName = ''
            },
            [PSCustomObject]@{
                VMName = 'db01'; Name = 'patching__db01__20261123100000Z__child'; Created = $script:Now.AddDays(-14); Id = 'c1'; ParentSnapshotId = 'p1'; ParentSnapshotName = 'patching__db01__20261122100000Z__parent'
            }
        )
    }

    It 'blocks wildcard deletion and logs WARN' {
        { Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'backup*' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false } | Should -Throw '*WildcardNotAllowed*'
        $script:SnapshotPort.Snapshots.Count | Should -Be 4
        @($script:LogPort.Entries | Where-Object { $_.Level -eq 'WARN' }).Count | Should -Be 1
    }

    It 'blocks missing snapshot deletion with SnapshotNotFound' {
        { Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'does-not-exist' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false } | Should -Throw '*SnapshotNotFound*'
    }

    It 'blocks deleting a parent snapshot with child checkpoints' {
        { Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'patching__db01__20261122100000Z__parent' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false } | Should -Throw '*HasChildSnapshots*'
        $script:SnapshotPort.Snapshots.Count | Should -Be 4
    }

    It 'blocks deleting an active snapshot unless -Force is passed' {
        { Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'testing__db01__20261207100000Z__fresh' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false } | Should -Throw '*ActiveSnapshotProtected*'
        $script:SnapshotPort.Snapshots.Count | Should -Be 4
    }

    It 'removes an active snapshot when -Force is passed and logs INFO' {
        $res = Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'testing__db01__20261207100000Z__fresh' -Force -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false -WarningAction SilentlyContinue
        $res.Removed | Should -BeTrue
        $res.PreviousStatus | Should -Be 'active'
        $res.Forced | Should -BeTrue
        $script:SnapshotPort.Snapshots.Count | Should -Be 3
        @($script:LogPort.Entries | Where-Object { $_.Level -eq 'INFO' }).Count | Should -Be 1
    }

    It 'removes a stale snapshot without -Force' {
        $res = Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'backup__db01__20261120100000Z__stale-snap' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -Confirm:$false
        $res.Removed | Should -BeTrue
        $res.PreviousStatus | Should -Be 'stale'
        $res.Forced | Should -BeFalse
        $script:SnapshotPort.Snapshots.Count | Should -Be 3
    }

    It 'honors -WhatIf without removing from InMemorySnapshotAdapter' {
        $null = Remove-SmsHexSnapshot -VMName 'db01' -SnapshotName 'backup__db01__20261120100000Z__stale-snap' -SnapshotPort $script:SnapshotPort -LogPort $script:LogPort -Now $script:Now -WhatIf
        $script:SnapshotPort.Snapshots.Count | Should -Be 4
    }
}

Describe 'Hexagonal Driven Adapter: FileLogAdapter' {
    It 'writes structured UTC log lines to disk' {
        $logFile = Join-Path -Path $TestDrive -ChildPath 'hex/test-hex.log'
        $adapter = New-SmsHexFileLogAdapter -LogPath $logFile
        $adapter.WriteLog('INFO', 'Hex-Test', 'Structured line test')

        Test-Path -Path $logFile | Should -BeTrue
        Get-Content -Path $logFile -Raw | Should -Match '\[INFO\] \[Hex-Test\] Structured line test'
    }

    It 'warns and never throws when the log path is invalid' {
        $badPath = Join-Path -Path $TestDrive -ChildPath "invalid`0path/hex.log"
        $adapter = New-SmsHexFileLogAdapter -LogPath $badPath
        $capturedWarnings = @()
        {
            $script:warnOut = @(& { $WarningPreference = 'Continue'; $adapter.WriteLog('INFO', 'Hex-Test', 'Should warn only') } 3>&1)
        } | Should -Not -Throw
        $script:warnOut.Count | Should -BeGreaterThan 0
    }
}
