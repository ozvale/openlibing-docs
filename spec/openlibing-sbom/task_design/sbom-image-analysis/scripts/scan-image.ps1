# scan-image.ps1 - run trivy + syft baseline image scans on a docker-save tar.
# Tool-selection pipeline evidence script (P0 round-1 / R2 round-2 / R3 round-3).
# ASCII-only comments per P0 lesson: UTF-8 no-BOM Chinese comments get GBK-misparsed
# by PowerShell 5 when the script is executed from an agent shell.
#
# Usage:
#   .\scan-image.ps1 -Tar .\images\mindie-3.1.0-...-arm64.tar -Name mindie-3.1.0-arm64 -P0Dir .\sbom-image-analysis-p0
#
# Outputs (under P0 dir):
#   sbom-output\<Name>-trivy.spdx.json
#   sbom-output\<Name>-syft.spdx.json
#   logs\scan-<Name>-trivy.log
#   logs\scan-<Name>-syft.log
#
# Baseline commands (P0-1 verified, design.md 2.1):
#   trivy image --input <tar> --format spdx-json -o <out> --offline-scan --timeout 30m
#     (--timeout 30m was added after the 2026-12-24 13GB-devel finding: trivy's default
#      5m deadline truncates the scan. An explicit flag would override the env in trivy,
#      so the flag is only injected when the caller did not set TRIVY_TIMEOUT - same
#      precedence rule as the plugin: user TRIVY_TIMEOUT env wins.)
#     (fresh EMPTY TRIVY_CACHE_DIR per sample keeps the verified offline semantics;
#      NEVER add --scanners vuln: offline scan then always fails, see P0 Test C)
#   syft <tar> -o spdx-json=<out>
param(
  [Parameter(Mandatory=$true)][string]$Tar,
  [Parameter(Mandatory=$true)][string]$Name,
  [string]$P0Dir = '.\sbom-image-analysis-p0',
  [switch]$SkipTrivy,
  [switch]$SkipSyft
)
# EAP=Continue is REQUIRED: PS5 turns native stderr lines (trivy INFO banners)
# into ErrorRecords, and EAP=Stop would abort the script at scan start (observed 2026-12-21).
# Success is judged by $LASTEXITCODE + output file existence instead.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
if (-not (Test-Path $Tar)) { throw "tar not found: $Tar" }
$outDir = Join-Path $P0Dir 'sbom-output'
$logDir = Join-Path $P0Dir 'logs'
New-Item -ItemType Directory -Force -Path $outDir, $logDir | Out-Null
$trivy = Join-Path $P0Dir 'trivy\trivy-win.exe'
$syft = Join-Path $P0Dir 'syft\syft.exe'
$tarFull = (Resolve-Path $Tar).Path

if (-not $SkipTrivy) {
  if (-not (Test-Path $trivy)) { throw "trivy not found: $trivy" }
  $cache = Join-Path $P0Dir ('trivy-cache-' + $Name)
  if (Test-Path $cache) { Remove-Item $cache -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $cache | Out-Null
  $env:TRIVY_CACHE_DIR = $cache
  # Inject --timeout 30m only when the caller did not set TRIVY_TIMEOUT (see header).
  $timeoutArgs = @()
  if (-not $env:TRIVY_TIMEOUT) { $timeoutArgs = @('--timeout', '30m') }
  $out = Join-Path $outDir ($Name + '-trivy.spdx.json')
  $log = Join-Path $logDir ('scan-' + $Name + '-trivy.log')
  $t = Get-Date
  & $trivy image --input $tarFull --format spdx-json -o $out --offline-scan @timeoutArgs *>> $log
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out)) { throw "trivy failed (exit=$LASTEXITCODE), see $log" }
  $d = ((Get-Date) - $t).TotalSeconds
  Write-Output ("R trivy {0}: {1:N1}s -> {2} ({3:N0} bytes)" -f $Name, $d, $out, (Get-Item $out).Length)
}

if (-not $SkipSyft) {
  if (-not (Test-Path $syft)) { throw "syft not found: $syft" }
  $out = Join-Path $outDir ($Name + '-syft.spdx.json')
  $log = Join-Path $logDir ('scan-' + $Name + '-syft.log')
  $t = Get-Date
  & $syft $tarFull -o ("spdx-json=" + $out) *>> $log
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out)) { throw "syft failed (exit=$LASTEXITCODE), see $log" }
  $d = ((Get-Date) - $t).TotalSeconds
  Write-Output ("R syft {0}: {1:N1}s -> {2} ({3:N0} bytes)" -f $Name, $d, $out, (Get-Item $out).Length)
}
