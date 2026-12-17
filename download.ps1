$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot

# 툴만 설치한다. 라이브러리는 별도 스크립트에서 받는다.
# CUDA 와 cuDNN 은 이 짝으로 고정한다. CMakeLists.txt 가 같은 값을 읽는다.
$CudaVersion = '13.3'
$CudnnVersion = '9.24.0'
$CudnnUrl = 'https://developer.download.nvidia.com/compute/cudnn/redist/cudnn/windows-x86_64/cudnn-windows-x86_64-9.24.0.43_cuda13-archive.zip'
$CudnnSha256 = '88f72bd1ce384197cedbc68496c6052d7ff0bd9fd0b3c74470402cf737507e06'

$tools = @(
    @{ Id = 'Git.Git'; Command = 'git' },
    @{ Id = 'Kitware.CMake'; Command = 'cmake' },
    @{ Id = 'Ninja-build.Ninja'; Command = 'ninja' }
)

function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$machine;$user"
}

function Install-WingetPackage {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$Version
    )
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'winget 이 없습니다. Microsoft Store의 App Installer를 설치하세요.'
    }
    $wingetArgs = @(
        'install', '--id', $Id, '--exact',
        '--accept-package-agreements', '--accept-source-agreements'
    )
    if ($Version) { $wingetArgs += @('--version', $Version) }
    & winget @wingetArgs
    # -1978335189: 이미 설치되어 있음
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne -1978335189) {
        throw "winget install $Id 실패 (exit $LASTEXITCODE)"
    }
}

function Get-CudnnVersionFromHeader {
    param([Parameter(Mandatory)][string]$Header)
    $text = Get-Content -LiteralPath $Header -Raw
    if ($text -notmatch '#define\s+CUDNN_MAJOR\s+(\d+)') { throw "CUDNN_MAJOR 없음: $Header" }
    $major = $Matches[1]
    if ($text -notmatch '#define\s+CUDNN_MINOR\s+(\d+)') { throw "CUDNN_MINOR 없음: $Header" }
    $minor = $Matches[1]
    if ($text -notmatch '#define\s+CUDNN_PATCHLEVEL\s+(\d+)') { throw "CUDNN_PATCHLEVEL 없음: $Header" }
    $patch = $Matches[1]
    return "$major.$minor.$patch"
}

Update-SessionPath

foreach ($tool in $tools) {
    if (-not (Get-Command $tool.Command -ErrorAction SilentlyContinue)) {
        Install-WingetPackage $tool.Id
        Update-SessionPath
    }
}

$vcpkgRoot = if ($env:VCPKG_ROOT) { $env:VCPKG_ROOT } else { 'C:\vcpkg' }
if (-not (Test-Path (Join-Path $vcpkgRoot '.git'))) {
    git clone https://github.com/microsoft/vcpkg.git $vcpkgRoot
    if ($LASTEXITCODE -ne 0) { throw 'vcpkg clone 실패' }
}

& (Join-Path $vcpkgRoot 'bootstrap-vcpkg.bat') -disableMetrics
if ($LASTEXITCODE -ne 0) { throw 'vcpkg bootstrap 실패' }

$cudaRoot = "C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v$CudaVersion"
$cudaNvcc = Join-Path $cudaRoot 'bin\nvcc.exe'
if (-not (Test-Path -LiteralPath $cudaNvcc)) {
    Install-WingetPackage -Id 'Nvidia.CUDA' -Version $CudaVersion
}
if (-not (Test-Path -LiteralPath $cudaNvcc)) {
    throw "CUDA $CudaVersion 설치 후에도 nvcc 가 없습니다: $cudaNvcc"
}

$cudnnHeaderName = 'cudnn_version.h'
$systemCudnnHeader = "C:\Program Files\NVIDIA\CUDNN\v9.24\include\$CudaVersion\$cudnnHeaderName"
$localCudnnHeader = Join-Path $repoRoot "third_party\cudnn\include\$CudaVersion\$cudnnHeaderName"
$cudnnReady = $false
foreach ($header in @($systemCudnnHeader, $localCudnnHeader)) {
    if (Test-Path -LiteralPath $header) {
        $found = Get-CudnnVersionFromHeader $header
        if ($found -eq $CudnnVersion) { $cudnnReady = $true; break }
    }
}
if (-not $cudnnReady) {
    $cacheDir = Join-Path $repoRoot '.cache'
    New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
    $zipPath = Join-Path $cacheDir 'cudnn-cuda13.zip'
    Write-Host "cuDNN $CudnnVersion (CUDA $CudaVersion) 다운로드"
    & curl.exe -L --fail --output $zipPath $CudnnUrl
    if ($LASTEXITCODE -ne 0) { throw 'cuDNN 다운로드 실패' }
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
    if ($hash.ToLowerInvariant() -ne $CudnnSha256) {
        throw "cuDNN 해시가 다릅니다: $hash"
    }
    $extractRoot = Join-Path $cacheDir 'cudnn-extract'
    if (Test-Path $extractRoot) { Remove-Item $extractRoot -Recurse -Force }
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractRoot
    $extractedHeader = Get-ChildItem -LiteralPath $extractRoot -Recurse -Filter $cudnnHeaderName |
        Select-Object -First 1
    if (-not $extractedHeader) { throw '압축 안에서 cudnn_version.h 를 찾지 못했습니다.' }
    $found = Get-CudnnVersionFromHeader $extractedHeader.FullName
    if ($found -ne $CudnnVersion) {
        throw "받은 cuDNN 은 $found 입니다. $CudnnVersion 이 필요합니다."
    }
    $destDir = Split-Path -Parent $localCudnnHeader
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    Copy-Item -Path (Join-Path $extractedHeader.DirectoryName '*') -Destination $destDir -Force
}

Write-Host "git:   $((Get-Command git).Source)"
Write-Host "cmake: $((Get-Command cmake).Source)"
Write-Host "ninja: $((Get-Command ninja).Source)"
Write-Host "vcpkg: $vcpkgRoot"
Write-Host "cuda:  $CudaVersion ($cudaNvcc)"
Write-Host "cudnn: $CudnnVersion"
