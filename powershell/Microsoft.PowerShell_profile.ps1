# Resolve powershell directory cleanly even when $PROFILE is a symlink
$profileItem = Get-Item -Path $PSCommandPath -ErrorAction SilentlyContinue
if ($null -ne $profileItem -and $profileItem.LinkType -eq "SymbolicLink" -and $profileItem.Target) {
    $resolvedTarget = ($profileItem.Target | Select-Object -First 1)
    $psDir = Split-Path -Parent $resolvedTarget
} elseif ($PSScriptRoot) {
    $psDir = $PSScriptRoot
} else {
    $psDir = Join-Path $HOME "wp\dotfiles\powershell"
}

foreach ($scriptName in @("aliases.ps1", "env.ps1", "functions\git.ps1")) {
    $scriptPath = Join-Path $psDir $scriptName
    if (Test-Path $scriptPath) {
        . $scriptPath
    }
}

# Load PSReadLine safely
if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine
    Set-PSReadLineOption -EditMode Emacs
}

# Initialize oh-my-posh only if binary and theme exist
$ompTheme = Join-Path $HOME "the-unnamed.omp.json"
if ((Get-Command oh-my-posh -ErrorAction SilentlyContinue) -and (Test-Path $ompTheme)) {
    oh-my-posh init pwsh --config $ompTheme | Invoke-Expression
}
