# .\sync.ps1 install  puts this mod's files into VODKA (old ones are backed up first).
# .\sync.ps1 collect  copies your edited files from VODKA back into this repo.
param([Parameter(Mandatory)][ValidateSet('install','collect')][string]$Do,
      [string]$Vodka = "$env:LOCALAPPDATA\AmericasLauncher\releases\custom")
$ErrorActionPreference = 'Stop'
if (Get-Process vodka, victory, game_scarlett_master -ErrorAction SilentlyContinue) { throw 'Close the game first.' }
if (-not (Test-Path $Vodka)) { throw "VODKA folder not found: $Vodka (pass -Vodka <path>)" }
$backup = Join-Path $Vodka ('mods-backup\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$n = 0
foreach ($f in Get-ChildItem "$PSScriptRoot\scripts", "$PSScriptRoot\plugins" -Recurse -File -ErrorAction SilentlyContinue) {
    $rel = $f.FullName.Substring($PSScriptRoot.Length + 1)
    $live = Join-Path $Vodka $rel
    if ($Do -eq 'collect') { if (Test-Path -LiteralPath $live) { Copy-Item -LiteralPath $live $f.FullName -Force; $n++ } else { "missing in VODKA: $rel" }; continue }
    if (Test-Path -LiteralPath $live) {
        $b = Join-Path $backup $rel; New-Item -ItemType Directory -Force (Split-Path $b) | Out-Null
        Copy-Item -LiteralPath $live $b
    }
    New-Item -ItemType Directory -Force (Split-Path $live) | Out-Null
    Copy-Item -LiteralPath $f.FullName $live -Force; $n++
}
"$Do : $n files (version $(Get-Content "$PSScriptRoot\VERSION.txt"))"
