#Requires -Version 7.0

BeforeAll {
    $coreDir = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'private/core'
    $coreFiles = Get-ChildItem -Path $coreDir -Filter '*.ps1' -File | Sort-Object -Property Name
    foreach ($file in $coreFiles) {
        . $file.FullName
    }
}

Describe 'Core / Policy: Get-SmsSnapshotStatus' {
    BeforeAll {
        $script:FixedNow = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
    }

    It 'classifies 0 days old as active' {
        Get-SmsSnapshotStatus -Created $script:FixedNow -Now $script:FixedNow | Should -Be 'active'
    }

    It 'classifies 6.99 days old as active' {
        $created = $script:FixedNow.AddDays(-6.99)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow | Should -Be 'active'
    }

    It 'classifies exactly 7 days old as stale' {
        $created = $script:FixedNow.AddDays(-7)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow | Should -Be 'stale'
    }

    It 'classifies 29.99 days old as stale' {
        $created = $script:FixedNow.AddDays(-29.99)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow | Should -Be 'stale'
    }

    It 'classifies exactly 30 days old as ready-to-delete' {
        $created = $script:FixedNow.AddDays(-30)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow | Should -Be 'ready-to-delete'
    }

    It 'classifies 60 days old as ready-to-delete' {
        $created = $script:FixedNow.AddDays(-60)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow | Should -Be 'ready-to-delete'
    }

    It 'supports custom StaleDays and ReadyToDeleteDays thresholds' {
        $created = $script:FixedNow.AddDays(-4)
        Get-SmsSnapshotStatus -Created $created -Now $script:FixedNow -StaleDays 3 -ReadyToDeleteDays 10 | Should -Be 'stale'

        $older = $script:FixedNow.AddDays(-10)
        Get-SmsSnapshotStatus -Created $older -Now $script:FixedNow -StaleDays 3 -ReadyToDeleteDays 10 | Should -Be 'ready-to-delete'
    }

    It 'throws when ReadyToDeleteDays is less than or equal to StaleDays' {
        { Get-SmsSnapshotStatus -Created $script:FixedNow -Now $script:FixedNow -StaleDays 7 -ReadyToDeleteDays 7 } | Should -Throw
        { Get-SmsSnapshotStatus -Created $script:FixedNow -Now $script:FixedNow -StaleDays 10 -ReadyToDeleteDays 5 } | Should -Throw
    }

    It 'normalizes mixed Local and UTC datetimes accurately' {
        $utcCreated = [datetime]::new(2026, 11, 30, 12, 0, 0, [DateTimeKind]::Utc)
        $localCreated = $utcCreated.ToLocalTime()
        Get-SmsSnapshotStatus -Created $localCreated -Now $script:FixedNow | Should -Be 'stale'
    }
}

Describe 'Core / Policy: New-SmsSnapshotName and ConvertFrom-SmsSnapshotName' {
    BeforeAll {
        $script:FixedStamp = [datetime]::new(2026, 12, 7, 15, 30, 45, [DateTimeKind]::Utc)
    }

    It 'encodes all 6 approved purpose tags' {
        $tags = @('backup', 'patching', 'testing', 'migration', 'rollback', 'incident')
        foreach ($tag in $tags) {
            $name = New-SmsSnapshotName -VMName 'db01' -PurposeTag $tag -Description 'Weekly SQL check' -Timestamp $script:FixedStamp
            $name | Should -Be "$tag`__db01__20261207153045Z__weekly-sql-check"
        }
    }

    It 'normalizes purpose tag case and whitespace and preserves hyphenated VM names' {
        $name = New-SmsSnapshotName -VMName 'sql-prod-01' -PurposeTag ' Patching ' -Description 'Before CU12 SQL Server patch!' -Timestamp $script:FixedStamp
        $name | Should -Be 'patching__sql-prod-01__20261207153045Z__before-cu12-sql-server-patch'

        $parsed = ConvertFrom-SmsSnapshotName -SnapshotName $name
        $parsed.IsManaged | Should -BeTrue
        $parsed.PurposeTag | Should -Be 'patching'
        $parsed.VMName | Should -Be 'sql-prod-01'
        $parsed.TimestampText | Should -Be '20261207153045Z'
        $parsed.DescriptionSlug | Should -Be 'before-cu12-sql-server-patch'
    }

    It 'truncates description slugs cleanly to 40 characters without trailing hyphens' {
        $desc = 'Applying critical cumulative security update across primary production database node'
        $name = New-SmsSnapshotName -VMName 'db01' -PurposeTag 'patching' -Description $desc -Timestamp $script:FixedStamp
        $parsed = ConvertFrom-SmsSnapshotName -SnapshotName $name
        $parsed.IsManaged | Should -BeTrue
        $parsed.DescriptionSlug.Length | Should -BeLessOrEqual 40
        $parsed.DescriptionSlug | Should -Not -Match '-$'
    }

    It 'rejects invalid purpose tags, short/overlong descriptions, and reserved delimiters in VMName' {
        { New-SmsSnapshotName -VMName 'db01' -PurposeTag 'demo-purpose' -Description 'Valid description' } | Should -Throw
        { New-SmsSnapshotName -VMName 'db01' -PurposeTag 'backup' -Description 'tiny' } | Should -Throw
        { New-SmsSnapshotName -VMName 'db01' -PurposeTag 'backup' -Description '   ' } | Should -Throw
        { New-SmsSnapshotName -VMName 'db01' -PurposeTag 'backup' -Description ('a' * 121) } | Should -Throw
        { New-SmsSnapshotName -VMName 'db__01' -PurposeTag 'backup' -Description 'Valid description' } | Should -Throw
    }

    It 'returns unmanaged fallback metadata for legacy or manual Hyper-V checkpoints' {
        $parsed = ConvertFrom-SmsSnapshotName -SnapshotName 'Manual Checkpoint (12/7/2026)'
        $parsed.IsManaged | Should -BeFalse
        $parsed.PurposeTag | Should -Be 'unmanaged'
        $parsed.VMName | Should -Be ''
        $parsed.DescriptionSlug | Should -Be ''
    }
}

Describe 'Core / Policy: Test-SmsCreatePolicy' {
    BeforeAll {
        $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
    }

    It 'allows a valid create request with no existing snapshots' {
        $result = Test-SmsCreatePolicy -VMName 'testsnapshotmgr' -PurposeTag 'testing' -Description 'Pre-upgrade baseline' -ExistingSnapshots @() -Now $script:Now
        $result.Allowed | Should -BeTrue
        $result.Violations.Count | Should -Be 0
        $result.Warnings.Count | Should -Be 0
        $result.SnapshotName | Should -Be 'testing__testsnapshotmgr__20261207120000Z__pre-upgrade-baseline'
    }

    It 'collects invalid tag and invalid description violations together' {
        $result = Test-SmsCreatePolicy -VMName 'testsnapshotmgr' -PurposeTag 'ad-hoc' -Description 'bad' -ExistingSnapshots @() -Now $script:Now
        $result.Allowed | Should -BeFalse
        ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'InvalidPurposeTag'
        ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'InvalidDescription'
    }

    It 'rejects duplicate snapshot names loudly' {
        $expectedName = New-SmsSnapshotName -VMName 'testsnapshotmgr' -PurposeTag 'backup' -Description 'Weekly backup' -Timestamp $script:Now
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'testsnapshotmgr' -Name $expectedName -Created $script:Now)
        )

        $result = Test-SmsCreatePolicy -VMName 'testsnapshotmgr' -PurposeTag 'backup' -Description 'Weekly backup' -ExistingSnapshots $existing -Now $script:Now
        $result.Allowed | Should -BeFalse
        ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'DuplicateSnapshotName'
    }

    It 'emits an advisory warning without blocking when stale snapshots exist' {
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'testsnapshotmgr' -Name 'old-manual-snap' -Created $script:Now.AddDays(-10)),
            (New-SmsSnapshotRecord -VMName 'testsnapshotmgr' -Name 'ancient-snap' -Created $script:Now.AddDays(-40))
        )

        $result = Test-SmsCreatePolicy -VMName 'testsnapshotmgr' -PurposeTag 'patching' -Description 'Monthly patch cycle' -ExistingSnapshots $existing -Now $script:Now
        $result.Allowed | Should -BeTrue
        $result.Warnings.Count | Should -Be 1
        $result.Warnings[0] | Should -Match '2 stale or ready-to-delete'
    }
}

Describe 'Core / Policy: Test-SmsDeleteSafety' {
    BeforeAll {
        $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [DateTimeKind]::Utc)
    }

    It 'allows deleting a stale snapshot without AllowActiveDelete' {
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'db01' -Name 'backup__db01__20261125120000Z__weekly' -Created $script:Now.AddDays(-12))
        )

        $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'backup__db01__20261125120000Z__weekly' -ExistingSnapshots $existing -Now $script:Now
        $result.Allowed | Should -BeTrue
        $result.Status | Should -Be 'stale'
        $result.Violations.Count | Should -Be 0
    }

    It 'allows deleting a ready-to-delete snapshot without AllowActiveDelete' {
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'db01' -Name 'backup__db01__20261001120000Z__old' -Created $script:Now.AddDays(-35))
        )

        $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'backup__db01__20261001120000Z__old' -ExistingSnapshots $existing -Now $script:Now
        $result.Allowed | Should -BeTrue
        $result.Status | Should -Be 'ready-to-delete'
    }

    It 'blocks deleting an active snapshot when AllowActiveDelete is false' {
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'db01' -Name 'testing__db01__20261206120000Z__fresh' -Created $script:Now.AddDays(-1))
        )

        $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'testing__db01__20261206120000Z__fresh' -ExistingSnapshots $existing -Now $script:Now
        $result.Allowed | Should -BeFalse
        $result.Status | Should -Be 'active'
        ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'ActiveSnapshotProtected'
    }

    It 'allows deleting an active snapshot with a warning when AllowActiveDelete is true' {
        $existing = @(
            (New-SmsSnapshotRecord -VMName 'db01' -Name 'testing__db01__20261206120000Z__fresh' -Created $script:Now.AddDays(-1))
        )

        $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'testing__db01__20261206120000Z__fresh' -ExistingSnapshots $existing -AllowActiveDelete -Now $script:Now
        $result.Allowed | Should -BeTrue
        $result.Warnings.Count | Should -Be 1
        $result.Warnings[0] | Should -Match '-Force'
    }

    It 'rejects wildcard characters even when ExistingSnapshots is empty' {
        foreach ($badName in @('*', 'backup*', 'snap-?', 'snap-[0-9]', 'snap`test')) {
            $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName $badName -ExistingSnapshots @() -Now $script:Now
            $result.Allowed | Should -BeFalse
            ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'WildcardNotAllowed'
        }
    }

    It 'rejects when the exact snapshot name does not exist' {
        $result = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'missing-snap' -ExistingSnapshots @() -Now $script:Now
        $result.Allowed | Should -BeFalse
        ($result.Violations | ForEach-Object { $_.Code }) | Should -Contain 'SnapshotNotFound'
    }

    It 'blocks deletion when another snapshot depends on it via ParentSnapshotName or ParentSnapshotId' {
        $parentByName = New-SmsSnapshotRecord -VMName 'db01' -Name 'parent-snap' -Id '11111111-1111-1111-1111-111111111111' -Created $script:Now.AddDays(-20)
        $childByName = New-SmsSnapshotRecord -VMName 'db01' -Name 'child-snap' -ParentSnapshotName 'parent-snap' -Created $script:Now.AddDays(-10)

        $res1 = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'parent-snap' -ExistingSnapshots @($parentByName, $childByName) -Now $script:Now
        $res1.Allowed | Should -BeFalse
        ($res1.Violations | ForEach-Object { $_.Code }) | Should -Contain 'HasChildSnapshots'

        $parentById = New-SmsSnapshotRecord -VMName 'db01' -Name 'parent-id-snap' -Id '22222222-2222-2222-2222-222222222222' -Created $script:Now.AddDays(-20)
        $childById = New-SmsSnapshotRecord -VMName 'db01' -Name 'child-id-snap' -ParentSnapshotId '22222222-2222-2222-2222-222222222222' -Created $script:Now.AddDays(-10)

        $res2 = Test-SmsDeleteSafety -VMName 'db01' -SnapshotName 'parent-id-snap' -ExistingSnapshots @($parentById, $childById) -Now $script:Now
        $res2.Allowed | Should -BeFalse
        ($res2.Violations | ForEach-Object { $_.Code }) | Should -Contain 'HasChildSnapshots'
    }
}
