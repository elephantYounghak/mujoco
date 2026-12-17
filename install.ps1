$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$manifest = Join-Path $repoRoot 'vcpkg.json'
if (-not (Test-Path -LiteralPath $manifest)) {
    throw "vcpkg.json 이 없습니다: $manifest"
}

$download = Get-Content -LiteralPath (Join-Path $repoRoot 'download.ps1') -Raw
if ($download -notmatch '\$CudaVersion\s*=\s*''([^'']+)''') {
    throw 'download.ps1 에서 CudaVersion 을 읽지 못했습니다.'
}
$cudaVersion = $Matches[1]

$vcpkgRoot = if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' }
$vcpkg = Join-Path $vcpkgRoot 'vcpkg.exe'
if (-not (Test-Path -LiteralPath $vcpkg)) {
    throw "vcpkg 가 없습니다. download.ps1 을 먼저 실행하세요: $vcpkg"
}

$cudaRoot = "C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v$cudaVersion"
$cudnnInclude = "C:\Program Files\NVIDIA\CUDNN\v9.24\include\$cudaVersion"
if (-not (Test-Path -LiteralPath (Join-Path $cudaRoot 'bin\nvcc.exe'))) {
    throw "CUDA $cudaVersion 이 없습니다. download.ps1 을 먼저 실행하세요."
}
if (-not (Test-Path -LiteralPath (Join-Path $cudnnInclude 'cudnn_version.h'))) {
    throw "CUDA $cudaVersion 용 cuDNN 이 없습니다. download.ps1 을 먼저 실행하세요."
}

$env:CUDA_PATH = $cudaRoot
$env:CUDA_TOOLKIT_ROOT_DIR = $cudaRoot
$env:CUDNN_ROOT_DIR = $cudnnInclude
$env:Path = "$(Join-Path $cudaRoot 'bin');$env:Path"

Push-Location $repoRoot
try {
    & $vcpkg install --triplet x64-windows
    if ($LASTEXITCODE -ne 0) { throw "vcpkg install 실패 (exit $LASTEXITCODE)" }
}
finally {
    Pop-Location
}
