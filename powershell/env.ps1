$repoRoot = Split-Path -Parent $PSScriptRoot
$privateEnvPaths = @(
    (Join-Path $repoRoot ".private.ps1"),
    (Join-Path $HOME ".private.ps1")
)

foreach ($privateEnvPath in $privateEnvPaths) {
    if (Test-Path $privateEnvPath) {
        . $privateEnvPath
    }
}
