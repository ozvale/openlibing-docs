# pull-image-save.ps1 v2 - pull image from registry anonymously, assemble docker-save tar.
# v2: parallel ranged chunk download (N concurrent curl range requests per blob),
#     fixed staging dir with layer-level resume. A layer is reused on rerun ONLY when
#     layer.tar exists AND its SHA256 matches the layer.tar.sha256 sidecar that was
#     written after a completed decompression; otherwise (no sidecar = residue from an
#     older run / no verification basis, or digest mismatch = truncated or corrupt) the
#     layer is discarded and re-fetched. Each layer is extracted into a .part temp file
#     and renamed to layer.tar only after the extract completed, so an interrupted run
#     never leaves a half-written layer behind.
#     -OutTar (relative or absolute) is resolved against the CALLER's current location
#     before any directory change, so the usage example below works as-is.
# Usage:
#   .\pull-image-save.ps1 -Registry swr.cn-south-1.myhuaweicloud.com -Repo ascendhub/cann -Tag 9.3.0-beta.2-310p-ubuntu22.04-py3.12 -WorkDir .\cann-work -OutTar .\images\cann.tar
param(
  [Parameter(Mandatory=$true)][string]$Registry,
  [Parameter(Mandatory=$true)][string]$Repo,
  [Parameter(Mandatory=$true)][string]$Tag,
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [Parameter(Mandatory=$true)][string]$OutTar,
  [string]$Architecture = 'amd64'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Resolve -OutTar against the caller's current location BEFORE any Push-Location: step 7
# runs tar from inside $staging, so a relative -OutTar would otherwise be created under
# the staging dir (or fail when its parent dir does not exist there). The PS provider
# path API follows Get-Location; [IO.Path]::GetFullPath would use the .NET process
# CurrentDirectory, which can differ from the PowerShell location.
$OutTar = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutTar)

New-Item -ItemType Directory -Force -Path $WorkDir, (Split-Path $OutTar -Parent) | Out-Null
$staging = Join-Path $WorkDir 'docker-save-staging'
New-Item -ItemType Directory -Force -Path $staging | Out-Null

$accept = 'application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.docker.distribution.manifest.v2+json,application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json'

# 1) discover auth realm/service from WWW-Authenticate
$probe = curl.exe -sS -D - -o NUL "https://$Registry/v2/" 2>&1 | Out-String
$realm = [regex]::Match($probe, 'realm="([^"]+)"').Groups[1].Value
$service = [regex]::Match($probe, 'service="([^"]+)"').Groups[1].Value
if (-not $realm) { throw "cannot discover auth realm from https://$Registry/v2/" }
Write-Output "[1] auth realm=$realm service=$service"

# 2) anonymous token
$tokenUrl = "$realm`?service=$service&scope=repository:$($Repo):pull"
$token = (curl.exe -sS --fail --retry 3 $tokenUrl | ConvertFrom-Json).token
if (-not $token) { throw "anonymous token failed: $tokenUrl" }
Write-Output "[2] anonymous token OK (len=$($token.Length))"
$authHeader = "Authorization: Bearer $token"

# parallel ranged blob download: each chunk follows its OWN SWR 302 to get its OWN
# OBS presigned URL (presigned URLs are single-connection - sharing one across
# concurrent range GETs gets 403). Stagger spawns to avoid TLS handshake storms.
function Get-BlobParallel {
  param([string]$Url, [string]$Dest, [string]$Digest, [long]$Size)
  for ($blobAttempt = 1; $blobAttempt -le 3; $blobAttempt++) {
    if ($blobAttempt -gt 1) { Write-Output "    blob attempt $blobAttempt" }
    if ($Size -lt 1) { Write-Output "    no size given"; continue }

    # NOTE: concurrency is throttled server-side (Huawei OBS ingress parks concurrent
    # TLS sessions from this client, empirically verified). Sequential is reliable.
    $chunks = 1
    $chunkSize = [long][math]::Ceiling($Size / $chunks)
    Write-Output ("    size={0}MB chunks={1} parallel download ..." -f [math]::Round($Size/1MB,1), $chunks)

    $parts = @()
    $procs = @()
    for ($i = 0; $i -lt $chunks; $i++) {
      $start = [long]($i * $chunkSize)
      $end = [long][math]::Min($start + $chunkSize - 1, $Size - 1)
      $expect = $end - $start + 1
      $cf = "$Dest.part$i"
      $clog = "$Dest.part$i.err"
      if (Test-Path $cf) { Remove-Item $cf -Force }
      $argsStr = "-sS --fail --retry 3 --retry-all-errors --connect-timeout 30 --speed-limit 10240 --speed-time 60 --max-time 7200 -r $start-$end -H `"$authHeader`" -L -o `"$cf`" `"$Url`""
      $p = Start-Process curl.exe -ArgumentList $argsStr -PassThru -WindowStyle Hidden -RedirectStandardError $clog
      $null = $p.Handle  # cache handle so ExitCode is readable after fast exit
      $procs += ,@($p, $cf, $clog, $expect, $i)
      $parts += $cf
      Start-Sleep -Milliseconds 400
    }
    $chunkOk = $true
    foreach ($e in $procs) {
      $p = $e[0]; $cf = $e[1]; $clog = $e[2]; $expect = $e[3]; $idx = $e[4]
      $p.WaitForExit()
      $actual = (Get-Item $cf -ErrorAction SilentlyContinue).Length
      if ($actual -eq $expect) { continue }  # size match = success (authoritative; ExitCode can race to null on fast exits)
      $code = $null
      try { $code = $p.ExitCode } catch { $code = $null }
      Write-Output "    chunk $idx size mismatch: got $actual expect $expect (curl exit=$code): $((Get-Content $clog -ErrorAction SilentlyContinue | Select-Object -First 2) -join ' ')"
      $chunkOk = $false
    }
    if (-not $chunkOk) { continue }  # retry whole blob

    # concatenate chunks
    if ($chunks -eq 1) { Move-Item $parts[0] $Dest -Force }
    else {
      $list = ($parts | ForEach-Object { "`"$_`"" }) -join '+'
      cmd /c copy /b $list "`"$Dest`"" /y | Out-Null
      if ((Get-Item $Dest).Length -ne $Size) { Write-Output "    concat size mismatch"; continue }
      $parts | ForEach-Object { Remove-Item $_ -Force }
    }
    $actualDigest = 'sha256:' + (Get-FileHash $Dest -Algorithm SHA256).Hash.ToLower()
    if ($actualDigest -eq $Digest) { return }
    Write-Output "    digest mismatch: expected $Digest got $actualDigest"
  }
  throw "blob download failed after retries: $Digest"
}

# 3) fetch manifest (pick linux/amd64 child if list/index)
$ref = "https://$Registry/v2/$Repo/manifests/$Tag"
Write-Output "[3] manifest url: $ref"
$raw = curl.exe -sS --fail --retry 3 -H $authHeader -H "Accept: $accept" $ref
if (-not $raw) { throw "manifest fetch failed: $ref" }
$manifest = $raw -join "`n" | ConvertFrom-Json

if ($manifest.mediaType -match 'list|index') {
  $entry = $manifest.manifests | Where-Object { $_.platform.architecture -eq $Architecture -and $_.platform.os -eq 'linux' } | Select-Object -First 1
  if (-not $entry) { throw "no linux/$Architecture manifest in list for $Tag" }
  $digest = $entry.digest
  Write-Output "[3] manifest list -> linux/$Architecture digest=$digest"
  $raw = curl.exe -sS --fail --retry 3 -H $authHeader -H "Accept: $accept" "https://$Registry/v2/$Repo/manifests/$digest"
  $manifest = $raw -join "`n" | ConvertFrom-Json
} else {
  Write-Output "[3] single-arch manifest directly"
}

$cfgDigest = $manifest.config.digest
$cfgSize = [long]$manifest.config.size
$layers = @($manifest.layers | ForEach-Object { @{ digest = $_.digest; size = [long]$_.size } })
Write-Output "[4] config=$cfgDigest layers=$($layers.Count) ($([math]::Round((($manifest.layers | Measure-Object size -Sum).Sum)/1MB,1)) MB compressed)"

# 4) download config blob (small, serial path with size known via HEAD)
$cfgName = ($cfgDigest -replace '^sha256:','') + '.json'
$cfgFile = Join-Path $staging $cfgName
if (-not (Test-Path $cfgFile)) {
  Get-BlobParallel -Url "https://$Registry/v2/$Repo/blobs/$cfgDigest" -Dest $cfgFile -Digest $cfgDigest -Size $cfgSize
} else { Write-Output "[4] config cached" }

# 5) download layer blobs. Resume rule: a staged layer is reused only when layer.tar
#    exists AND its recomputed SHA256 matches the layer.tar.sha256 sidecar written after
#    a completed decompression. Anything else (legacy half-written layer.tar without a
#    sidecar, missing sidecar, digest mismatch) has no verification basis and is discarded,
#    then the blob is downloaded, digest-checked and extracted again.
$layerPaths = @()
$i = 0
foreach ($l in $layers) {
  $i++
  $d = $l.digest
  $hex = $d -replace '^sha256:',''
  $short = $hex.Substring(0,12)
  $layerDir = Join-Path $staging $short
  $layerTar = Join-Path $layerDir 'layer.tar'
  $layerSha = "$layerTar.sha256"
  if (Test-Path $layerTar) {
    $verified = $false
    if (Test-Path $layerSha) {
      $expected = ([System.IO.File]::ReadAllText($layerSha)).Trim().ToLower()
      $actual = (Get-FileHash $layerTar -Algorithm SHA256).Hash.ToLower()
      $verified = ($expected -eq $actual)
    }
    if ($verified) {
      Write-Output "[5.$i] resume: $short/layer.tar exists and SHA256 matches sidecar ($([math]::Round((Get-Item $layerTar).Length/1MB,1)) MB)"
      $layerPaths += "$short/layer.tar"
      continue
    }
    Write-Output "[5.$i] staged layer has no verification basis or failed SHA256 check -> discarding and re-fetching: $short"
    Remove-Item $layerTar -Force
    if (Test-Path $layerSha) { Remove-Item $layerSha -Force }
  }

  $blob = Join-Path $WorkDir "blob-$short"
  Write-Output "[5.$i] downloading $d ..."
  Get-BlobParallel -Url "https://$Registry/v2/$Repo/blobs/$d" -Dest $blob -Digest $d -Size $l.size

  # Extract into a .part temp file and rename to layer.tar only after the extract has
  # completed (Move-Item on the same volume is an atomic rename). The resume check above
  # keys on layer.tar + its SHA256 sidecar, so a .part left by an interrupted run is
  # never reused: it is removed here (stale) and in the finally block (fresh failure).
  $layerPart = "$layerTar.part"
  $fs = [System.IO.File]::OpenRead($blob)
  try {
    $magic = New-Object byte[] 2
    [void]$fs.Read($magic, 0, 2)
    $fs.Dispose()
    New-Item -ItemType Directory -Force -Path $layerDir | Out-Null
    if (Test-Path $layerPart) { Remove-Item $layerPart -Force }
    try {
      if ($magic[0] -eq 0x1F -and $magic[1] -eq 0x8B) {
        $in = [System.IO.File]::OpenRead($blob)
        $gz = New-Object System.IO.Compression.GzipStream($in, [System.IO.Compression.CompressionMode]::Decompress)
        $out = [System.IO.File]::Create($layerPart)
        try { $gz.CopyTo($out) } finally { $out.Dispose(); $gz.Dispose(); $in.Dispose() }
      } else {
        Copy-Item $blob $layerPart -Force
      }
      Move-Item $layerPart $layerTar -Force
    } finally {
      if (Test-Path $layerPart) { Remove-Item $layerPart -Force }
    }
    # Persist the integrity info the resume check relies on: SHA256 of the fully extracted
    # layer.tar, written to the sidecar through a temp file + rename so a partial sidecar
    # is never left behind. layer.tar without a matching sidecar is never reused.
    $layerHash = (Get-FileHash $layerTar -Algorithm SHA256).Hash.ToLower()
    $shaPart = "$layerSha.part"
    [System.IO.File]::WriteAllText($shaPart, $layerHash, [System.Text.Encoding]::ASCII)
    Move-Item $shaPart $layerSha -Force
    $layerPaths += "$short/layer.tar"
    Write-Output "[5.$i] OK -> $short/layer.tar ($([math]::Round((Get-Item $layerTar).Length/1MB,1)) MB)"
    Remove-Item $blob -Force
  } catch { throw }
}

# 6) write manifest.json (minimal docker save layout)
$repoTag = if ($Repo -match '^library/(.+)$') { "$($Matches[1]):$Tag" } else { "$($Repo):$Tag" }
$mfEntry = [ordered]@{
  Config   = ($cfgDigest -replace '^sha256:','') + '.json'
  RepoTags = @($repoTag)
  Layers   = $layerPaths
}
$mf = ConvertTo-Json -InputObject @($mfEntry) -Depth 5
$mfPath = Join-Path $staging 'manifest.json'
[System.IO.File]::WriteAllText($mfPath, $mf)

# 7) build tar (bsdtar ships with Windows 10+). The file list is explicit (manifest.json,
#    config json, one layer.tar per layer) so the *.sha256 sidecars in the layer dirs are
#    never packed into the image tar.
if (-not (Get-Command tar -ErrorAction SilentlyContinue)) { throw 'tar.exe not found' }
Push-Location $staging
try {
  $files = @('manifest.json', $cfgName) + $layerPaths
  tar -cf $OutTar @files
} finally { Pop-Location }

if (Test-Path $OutTar) {
  Write-Output "[done] $OutTar ($([math]::Round((Get-Item $OutTar).Length/1GB,2)) GB), RepoTags=$repoTag"
} else { throw 'tar creation failed' }
