param(
  # Re-download upstream data. Off by default so the frozen, hash-verified snapshot is reused.
  [switch]$Download
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

function Find-RBin {
  if (Get-Command Rscript -ErrorAction SilentlyContinue) { return $null }
  $candidates = @()
  if ($env:R_HOME) { $candidates += (Join-Path $env:R_HOME "bin") }
  foreach ($key in "HKLM:\SOFTWARE\R-core\R", "HKCU:\SOFTWARE\R-core\R") {
    $install = (Get-ItemProperty $key -ErrorAction SilentlyContinue).InstallPath
    if ($install) { $candidates += (Join-Path $install "bin") }
  }
  $candidates += Get-ChildItem "C:\Program Files\R" -Directory -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName "bin" }
  foreach ($c in $candidates) { if (Test-Path (Join-Path $c "Rscript.exe")) { return $c } }
  throw "Rscript not found. Install R >= 4.3 or set R_HOME."
}

$rbin = Find-RBin
if ($rbin) { $env:PATH = "$rbin;$env:PATH" }
if (-not (Get-Command make -ErrorAction SilentlyContinue)) {
  $rtools = if ($env:RTOOLS45_HOME) { $env:RTOOLS45_HOME } else { "C:\rtools45" }
  if (Test-Path (Join-Path $rtools "usr\bin\make.exe")) {
    $env:PATH = "$(Join-Path $rtools 'usr\bin');$env:PATH"
  } else {
    throw "make not found. Install Rtools 4.5 (https://cran.r-project.org/bin/windows/Rtools/)."
  }
}

function Invoke-Step([string]$exe, [string[]]$arguments) {
  Write-Host ">> $exe $($arguments -join ' ')"
  & $exe @arguments
  if ($LASTEXITCODE -ne 0) { throw "Step failed ($LASTEXITCODE): $exe $($arguments -join ' ')" }
}

Push-Location $root
try {
  Invoke-Step "R.exe" @("CMD", "INSTALL", ".")
  if ($Download -or -not (Test-Path "data/interim/real_energy_daily.csv")) {
    Invoke-Step "Rscript.exe" @("scripts/download_real_data.R")
  } else {
    Write-Host ">> Reusing frozen snapshot in data/raw/real (pass -Download to refresh)"
  }
  Invoke-Step "Rscript.exe" @("scripts/reproduce_real.R")
  Invoke-Step "Rscript.exe" @("scripts/holdout_significance.R")
  Invoke-Step "Rscript.exe" @("scripts/energy_robustness.R")
  Invoke-Step "Rscript.exe" @("scripts/energy_peak_day_power.R")
  Invoke-Step "Rscript.exe" @("scripts/energy_probabilistic_dev.R")
  Invoke-Step "Rscript.exe" @("scripts/research_tests.R")
  # The fresh 2026 test needs the local 2026 snapshot (download_real_data.R --tag 2026); it reuses the one-shot score.
  if (Test-Path "data/interim/real_2026_energy_daily.csv") { Invoke-Step "Rscript.exe" @("scripts/energy_fresh_2026.R") }
  Invoke-Step "Rscript.exe" @("scripts/run_real_eda.R")
  Invoke-Step "Rscript.exe" @("tests/run_all.R")
  Invoke-Step "Rscript.exe" @("tests/real_acceptance.R")
  Invoke-Step "Rscript.exe" @("scripts/build_real_charts.R")
  Invoke-Step "python" @("-m", "pip", "install", "--quiet", "-r", "requirements-report.txt")
  Invoke-Step "python" @("scripts/build_real_research_paper.py")
} finally {
  Pop-Location
}
