#Requires -Version 7.0

BeforeAll {
    $moduleRoot = Split-Path -Path $PSScriptRoot -Parent
    $manifestPath = Join-Path -Path $moduleRoot -ChildPath 'SnapShotManager.psd1'
    Import-Module -Name $manifestPath -Force
}

Describe 'Module Export Boundary' {
    It 'exports only the three public Coordinator functions' {
        $module = Get-Module -Name 'SnapShotManager'
        $exported = @($module.ExportedFunctions.Keys | Sort-Object)
        $exported | Should -Be @('Get-SmsSnapshot', 'New-SmsSnapshot', 'Remove-SmsSnapshot')
    }

    It 'does not export Core / Policy or Adapter private functions' {
        $module = Get-Module -Name 'SnapShotManager'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Get-SmsSnapshotStatus'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Get-SmsHyperVSnapshot'
        $module.ExportedFunctions.Keys | Should -Not -Contain 'Write-SmsLog'
    }
}

Describe 'Coordinator: Get-SmsSnapshot (F01)' {
    BeforeEach {
        Mock -ModuleName 'SnapShotManager' Write-SmsLog {}
    }

    It 'enriches managed and unmanaged snapshots, sorts by VMName and Created, and logs INFO' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{
                    VMName             = 'vm-b'
                    Name               = 'backup__vm-b__20261101120000Z__monthly-backup'
                    Created            = $now.AddDays(-35)
                    Id                 = '1'
                    ParentSnapshotId   = ''
                    ParentSnapshotName = ''
                },
                [PSCustomObject]@{
                    VMName             = 'vm-a'
                    Name               = 'Manual Hyper-V Checkpoint'
                    Created            = $now.AddDays(-10)
                    Id                 = '2'
                    ParentSnapshotId   = ''
                    ParentSnapshotName = ''
                },
                [PSCustomObject]@{
                    VMName             = 'vm-a'
                    Name               = 'testing__vm-a__20261206120000Z__smoke-test'
                    Created            = $now.AddDays(-1)
                    Id                 = '3'
                    ParentSnapshotId   = ''
                    ParentSnapshotName = ''
                }
            )
        }

        $results = @(Get-SmsSnapshot)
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

        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Write-SmsLog' -Times 1 -ParameterFilter {
            $Level -eq 'INFO' -and $Function -eq 'Get-SmsSnapshot'
        }
    }

    It 'filters by -Status when provided' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{ VMName = 'vm1'; Name = 'testing__vm1__20261206120000Z__new-one'; Created = $now.AddDays(-1) },
                [PSCustomObject]@{ VMName = 'vm1'; Name = 'backup__vm1__20261125120000Z__old-one'; Created = $now.AddDays(-12) }
            )
        }

        $staleOnly = @(Get-SmsSnapshot -VMName 'vm1' -Status 'stale')
        $staleOnly.Count | Should -Be 1
        $staleOnly[0].PurposeTag | Should -Be 'backup'
    }
}

Describe 'Coordinator: New-SmsSnapshot (F02)' {
    BeforeEach {
        Mock -ModuleName 'SnapShotManager' Write-SmsLog {}
        Mock -ModuleName 'SnapShotManager' New-SmsHyperVSnapshot {
            param($VMName, $SnapshotName)
            [PSCustomObject]@{
                VMName             = $VMName
                Name               = $SnapshotName
                Created            = (Get-Date).ToUniversalTime()
                Id                 = 'new-id'
                ParentSnapshotId   = ''
                ParentSnapshotName = ''
            }
        }
    }

    It 'blocks invalid PurposeTag in Core before calling New-SmsHyperVSnapshot' {
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot { return @() }

        { New-SmsSnapshot -VMName 'db01' -PurposeTag 'random-tag' -Description 'Pre patch backup' } | Should -Throw '*InvalidPurposeTag*'
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'New-SmsHyperVSnapshot' -Times 0
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Write-SmsLog' -Times 1 -ParameterFilter { $Level -eq 'WARN' }
    }

    It 'blocks duplicate snapshot names before calling New-SmsHyperVSnapshot' {
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            param($VMName)
            $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss')
            return @(
                [PSCustomObject]@{
                    VMName  = $VMName
                    Name    = "backup__$VMName`__$($stamp)Z__weekly-backup"
                    Created = (Get-Date).ToUniversalTime()
                }
            )
        }

        { New-SmsSnapshot -VMName 'db01' -PurposeTag 'backup' -Description 'Weekly backup' } | Should -Throw '*DuplicateSnapshotName*'
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'New-SmsHyperVSnapshot' -Times 0
    }

    It 'creates a policy-compliant snapshot, logs INFO, and returns an enriched SnapshotRecord' {
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot { return @() }

        $created = New-SmsSnapshot -VMName 'db01' -PurposeTag 'patching' -Description 'Before SQL CU12 update'
        $created.VMName | Should -Be 'db01'
        $created.PurposeTag | Should -Be 'patching'
        $created.DescriptionSlug | Should -Be 'before-sql-cu12-update'
        $created.IsManaged | Should -BeTrue
        $created.Status | Should -Be 'active'

        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'New-SmsHyperVSnapshot' -Times 1
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Write-SmsLog' -Times 1 -ParameterFilter {
            $Level -eq 'INFO' -and $Function -eq 'New-SmsSnapshot'
        }
    }

    It 'honors -WhatIf without calling New-SmsHyperVSnapshot' {
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot { return @() }

        $null = New-SmsSnapshot -VMName 'db01' -PurposeTag 'testing' -Description 'Dry run check' -WhatIf
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'New-SmsHyperVSnapshot' -Times 0
    }
}

Describe 'Coordinator: Remove-SmsSnapshot (F03)' {
    BeforeEach {
        Mock -ModuleName 'SnapShotManager' Write-SmsLog {}
        Mock -ModuleName 'SnapShotManager' Remove-SmsHyperVSnapshot {}
    }

    It 'blocks wildcard deletion before calling Remove-SmsHyperVSnapshot' {
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot { return @() }

        { Remove-SmsSnapshot -VMName 'db01' -SnapshotName 'backup*' -Confirm:$false } | Should -Throw '*WildcardNotAllowed*'
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Remove-SmsHyperVSnapshot' -Times 0
    }

    It 'blocks deleting an active snapshot unless -Force is passed' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{
                    VMName  = 'db01'
                    Name    = 'testing__db01__20261207100000Z__fresh'
                    Created = $now.AddHours(-2)
                }
            )
        }

        { Remove-SmsSnapshot -VMName 'db01' -SnapshotName 'testing__db01__20261207100000Z__fresh' -Confirm:$false } | Should -Throw '*ActiveSnapshotProtected*'
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Remove-SmsHyperVSnapshot' -Times 0
    }

    It 'removes an active snapshot when -Force is passed and logs INFO' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{
                    VMName  = 'db01'
                    Name    = 'testing__db01__20261207100000Z__fresh'
                    Created = $now.AddHours(-2)
                }
            )
        }

        $res = Remove-SmsSnapshot -VMName 'db01' -SnapshotName 'testing__db01__20261207100000Z__fresh' -Force -Confirm:$false -WarningAction SilentlyContinue
        $res.Removed | Should -BeTrue
        $res.PreviousStatus | Should -Be 'active'
        $res.Forced | Should -BeTrue

        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Remove-SmsHyperVSnapshot' -Times 1
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Write-SmsLog' -Times 1 -ParameterFilter {
            $Level -eq 'INFO' -and $Function -eq 'Remove-SmsSnapshot'
        }
    }

    It 'removes a stale snapshot without -Force' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{
                    VMName  = 'db01'
                    Name    = 'backup__db01__20261120100000Z__old-backup'
                    Created = $now.AddDays(-17)
                }
            )
        }

        $res = Remove-SmsSnapshot -VMName 'db01' -SnapshotName 'backup__db01__20261120100000Z__old-backup' -Confirm:$false
        $res.Removed | Should -BeTrue
        $res.PreviousStatus | Should -Be 'stale'
        $res.Forced | Should -BeFalse

        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Remove-SmsHyperVSnapshot' -Times 1
    }

    It 'honors -WhatIf without calling Remove-SmsHyperVSnapshot' {
        $now = (Get-Date).ToUniversalTime()
        Mock -ModuleName 'SnapShotManager' Get-SmsHyperVSnapshot {
            return @(
                [PSCustomObject]@{
                    VMName  = 'db01'
                    Name    = 'backup__db01__20261120100000Z__old-backup'
                    Created = $now.AddDays(-17)
                }
            )
        }

        $null = Remove-SmsSnapshot -VMName 'db01' -SnapshotName 'backup__db01__20261120100000Z__old-backup' -WhatIf
        Should -Invoke -ModuleName 'SnapShotManager' -CommandName 'Remove-SmsHyperVSnapshot' -Times 0
    }
}

Describe 'Adapter: Write-SmsLog isolation' {
    It 'writes structured log lines to a file' {
        $logFile = Join-Path -Path $TestDrive -ChildPath 'sub/test.log'
        InModuleScope 'SnapShotManager' -Parameters @{ LogFile = $logFile } {
            param($LogFile)
            Write-SmsLog -Level 'INFO' -Function 'Test-Runner' -Message 'Log entry check' -LogPath $LogFile
        }

        Test-Path -Path $logFile | Should -BeTrue
        $content = Get-Content -Path $logFile -Raw
        $content | Should -Match '\[INFO\] \[Test-Runner\] Log entry check'
    }

    It 'warns and never throws when the log path is invalid' {
        $badPath = Join-Path -Path $TestDrive -ChildPath "invalid`0path/test.log"
        {
            InModuleScope 'SnapShotManager' -Parameters @{ BadPath = $badPath } {
                param($BadPath)
                Write-SmsLog -Level 'INFO' -Function 'Test-Runner' -Message 'Should warn only' -LogPath $BadPath -WarningVariable warnings -WarningAction SilentlyContinue
                $warnings.Count | Should -BeGreaterThan 0
            }
        } | Should -Not -Throw
    }
}
