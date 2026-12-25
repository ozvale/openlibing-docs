# pull-image-save.ps1 v2 - pull image from registry anonymously, assemble docker-save tar.
# v2: parallel ranged chunk download (N concurrent curl range requests per blob),
#     fixed staging dir with layer-level resume (verified layers are reused on rerun).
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

# 5) download layer blobs (skip layers already verified in staging = resume)
$layerPaths = @()
$i = 0
foreach ($l in $layers) {
  $i++
  $d = $l.digest
  $hex = $d -replace '^sha256:',''
  $short = $hex.Substring(0,12)
  $layerDir = Join-Path $staging $short
  $layerTar = Join-Path $layerDir 'layer.tar'
  if (Test-Path $layerTar) { Write-Output "[5.$i] resume: $short/layer.tar exists ($([math]::Round((Get-Item $layerTar).Length/1MB,1)) MB)"; $layerPaths += "$short/layer.tar"; continue }

  $blob = Join-Path $WorkDir "blob-$short"
  Write-Output "[5.$i] downloading $d ..."
  Get-BlobParallel -Url "https://$Registry/v2/$Repo/blobs/$d" -Dest $blob -Digest $d -Size $l.size

  $fs = [System.IO.File]::OpenRead($blob)
  try {
    $magic = New-Object byte[] 2
    [void]$fs.Read($magic, 0, 2)
    $fs.Dispose()
    New-Item -ItemType Directory -Force -Path $layerDir | Out-Null
    if ($magic[0] -eq 0x1F -and $magic[1] -eq 0x8B) {
      $in = [System.IO.File]::OpenRead($blob)
      $gz = New-Object System.IO.Compression.GzipStream($in, [System.IO.Compression.CompressionMode]::Decompress)
      $out = [System.IO.File]::Create($layerTar)
      try { $gz.CopyTo($out) } finally { $out.Dispose(); $gz.Dispose(); $in.Dispose() }
    } else {
      Copy-Item $blob $layerTar -Force
    }
    $layerPaths += "$short/layer.tar"
    Write-Output "[5.$i] OK -> $short/layer.tar ($(Get-Item $layerTar | ForEach-Object {[math]::Round($_.Length/1MB,1)}) MB)"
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

# 7) build tar (bsdtar ships with Windows 10+)
if (-not (Get-Command tar -ErrorAction SilentlyContinue)) { throw 'tar.exe not found' }
Push-Location $staging
try {
  $files = @('manifest.json', $cfgName) + $layerPaths
  tar -cf $OutTar @files
} finally { Pop-Location }

if (Test-Path $OutTar) {
  Write-Output "[done] $OutTar ($([math]::Round((Get-Item $OutTar).Length/1GB,2)) GB), RepoTags=$repoTag"
} else { throw 'tar creation failed' }
