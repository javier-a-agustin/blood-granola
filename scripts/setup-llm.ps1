# Download the Windows CPU llama-server build and the two local Qwen GGUF models.
# Safe to re-run. Models are large: about 2.1 GB for Qwen 3B and 2.5 GB for Qwen 4B.
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root

$LlamaTag = "b13858"
$ZipName = "llama-$LlamaTag-bin-win-cpu-x64.zip"
$ZipUrl = "https://github.com/ggml-org/llama.cpp/releases/download/$LlamaTag/$ZipName"
$LlamaDir = Join-Path $Root "tools\llama"
$ZipPath = Join-Path $env:TEMP $ZipName

New-Item -ItemType Directory -Force -Path $LlamaDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $Root "models") | Out-Null

$Server = Join-Path $LlamaDir "llama-server.exe"
if (-not (Test-Path $Server)) {
  Write-Output "Downloading llama.cpp $LlamaTag ..."
  Invoke-WebRequest -Uri $ZipUrl -OutFile $ZipPath
  $Extract = Join-Path $env:TEMP "musli-llama-$LlamaTag"
  if (Test-Path $Extract) { Remove-Item -Recurse -Force $Extract }
  Expand-Archive -Path $ZipPath -DestinationPath $Extract -Force
  $Found = Get-ChildItem -Path $Extract -Recurse -Filter "llama-server.exe" | Select-Object -First 1
  if (-not $Found) { throw "llama-server.exe was not in $ZipName" }
  Copy-Item -Path (Join-Path $Found.Directory.FullName "*") -Destination $LlamaDir -Recurse -Force
}

function Get-Model($Url, $Dest, $MinBytes) {
  if ((Test-Path $Dest) -and ((Get-Item $Dest).Length -ge $MinBytes)) {
    Write-Output "Already present: $Dest"
    return
  }
  Write-Output "Downloading $Dest ..."
  $Curl = Get-Command curl.exe -ErrorAction SilentlyContinue
  if ($Curl) {
    & curl.exe -L --retry 8 --retry-all-errors --retry-delay 3 -C - -o $Dest $Url
    if ($LASTEXITCODE -ne 0) { throw "Download failed: $Dest" }
  } else {
    Invoke-WebRequest -Uri $Url -OutFile $Dest
  }
  if (-not (Test-Path $Dest) -or ((Get-Item $Dest).Length -lt $MinBytes)) {
    throw "Download was too small: $Dest"
  }
}

Get-Model `
  "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf" `
  (Join-Path $Root "models\qwen2.5-3b-instruct-q4_k_m.gguf") `
  2000000000

Get-Model `
  "https://huggingface.co/bartowski/Qwen_Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen_Qwen3-4B-Instruct-2507-Q4_K_M.gguf" `
  (Join-Path $Root "models\qwen3-4b-instruct-q4_k_m.gguf") `
  2000000000

Write-Output "Ready: $Server and the Qwen 3B / 4B models"
