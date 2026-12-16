[CmdletBinding()]
param(
    [switch]$LinksOnly,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$RepoDir = $PSScriptRoot
$BackupDir = Join-Path $HOME ("dotfiles_backup_" + (Get-Date -Format "yyyyMMdd_HHmmss"))
$BackupCreated = $false

$LinkSpecs = @(
    @{ Source = (Join-Path $RepoDir ".config\nvim"); Target = (Join-Path $env:LOCALAPPDATA "nvim") },
    @{ Source = (Join-Path $RepoDir "powershell\Microsoft.PowerShell_profile.ps1"); Target = $PROFILE },
    @{ Source = (Join-Path $RepoDir ".wezterm.lua"); Target = (Join-Path $HOME ".wezterm.lua") }
)

function Set-DotfileSymlink {
    param(
        [string]$Source,
        [string]$Target
    )

    if (-not (Test-Path $Source)) {
        throw "Source path does not exist: $Source"
    }

    $parentDir = Split-Path -Parent $Target
    if (-not (Test-Path $parentDir)) {
        if ($DryRun) {
            Write-Host "[DryRun] mkdir $parentDir"
        } else {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
    }

    $existingItem = Get-Item -Path $Target -Force -ErrorAction SilentlyContinue
    if ($null -ne $existingItem) {
        if ($existingItem.LinkType -eq "SymbolicLink") {
            $currentTarget = ($existingItem.Target | Select-Object -First 1)
            if ($currentTarget -eq $Source) {
                Write-Host "OK: Already linked $Target -> $Source"
                return
            }
            if ($DryRun) {
                Write-Host "[DryRun] Remove outdated symlink $Target"
            } else {
                Remove-Item -Path $Target -Force
            }
        } else {
            if (-not $script:BackupCreated) {
                if ($DryRun) {
                    Write-Host "[DryRun] Create backup dir $BackupDir"
                } else {
                    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
                }
                $script:BackupCreated = $true
            }
            $leaf = Split-Path -Leaf $Target
            $backupTarget = Join-Path $BackupDir $leaf
            if ($DryRun) {
                Write-Host "[DryRun] Move $Target -> $backupTarget"
            } else {
                Move-Item -Path $Target -Destination $backupTarget -Force
            }
        }
    }

    if ($DryRun) {
        Write-Host "[DryRun] New-Item -ItemType SymbolicLink -Path '$Target' -Target '$Source'"
    } else {
        New-Item -ItemType SymbolicLink -Path $Target -Target $Source -Force | Out-Null
        Write-Host "Linked: $Target -> $Source"
    }
}

foreach ($spec in $LinkSpecs) {
    Set-DotfileSymlink -Source $spec.Source -Target $spec.Target
}

if (-not $LinksOnly) {
    if (-not (Get-Module -ListAvailable -Name PSReadLine)) {
        if ($DryRun) {
            Write-Host "[DryRun] Install-Module PSReadLine -Scope CurrentUser -Force"
        } else {
            Install-Module PSReadLine -Scope CurrentUser -Force
        }
    } else {
        Write-Host "OK: PSReadLine already available."
    }
}
