$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourceDirectory = Join-Path $projectRoot "build\powershell"
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ("gnssagent-powershell-build-" + [guid]::NewGuid().ToString("N"))
$fixtureDirectory = Join-Path $temporaryRoot "project\build\powershell"
$fakeBin = Join-Path $temporaryRoot "fake-bin"
$fakeLog = Join-Path $temporaryRoot "fake-go.log"
$resources = Join-Path $temporaryRoot "project\build\dist\install\CCU"
$package = Join-Path $temporaryRoot "project\bin\linux_x64"
$release = Join-Path $temporaryRoot "project\release"

New-Item -ItemType Directory -Force -Path $fixtureDirectory, $fakeBin, $resources, $package, $release | Out-Null
Copy-Item -LiteralPath (Join-Path $sourceDirectory "build.ps1") -Destination $fixtureDirectory
Copy-Item -LiteralPath (Join-Path $sourceDirectory "build-hf.ps1") -Destination $fixtureDirectory
foreach ($file in "start.sh", "stop.sh", "teds_meta.yaml") {
    Copy-Item -LiteralPath (Join-Path $projectRoot "build\dist\install\CCU\$file") -Destination $resources
}
New-Item -ItemType File -Path (Join-Path $package ".gitkeep"), (Join-Path $release "existing.dat") | Out-Null
New-Item -ItemType Directory -Path (Join-Path $package "previous package") | Out-Null
New-Item -ItemType File -Path (Join-Path $package "previous package\.gitkeep"), (Join-Path $package ".stale") | Out-Null
New-Item -ItemType Junction -Path (Join-Path $package "release-link") -Target $release | Out-Null

@'
@echo off
if "%1"=="version" (
  echo go version %FAKE_GO_VERSION% windows/amd64
  exit /b 0
)
if "%1"=="build" (
  if "%GOARCH%"=="mipsle" (
    echo smallradio:%GOMIPS%>>"%FAKE_GO_LOG%"
  ) else (
    echo build>>"%FAKE_GO_LOG%"
  )
) else (
  echo %1>>"%FAKE_GO_LOG%"
)
if "%FAKE_GO_FAIL%"=="%1" exit /b 1
if "%FAKE_GO_FAIL%"=="smallradio" if "%1"=="build" if "%GOARCH%"=="mipsle" exit /b 1
if "%1"=="build" (
  if not "%5"=="-o" exit /b 2
  echo %GOOS%-%GOARCH%>"%~6"
)
exit /b 0
'@ | Set-Content -LiteralPath (Join-Path $fakeBin "go.cmd") -Encoding ASCII

function Assert-Equal {
    param($Actual, $Expected, [string]$Message)
    if ($Actual -ne $Expected) {
        throw "$Message. Expected '$Expected', got '$Actual'"
    }
}

function Assert-CcuPackage {
    $names = (Get-ChildItem -LiteralPath $package -Force | Sort-Object Name).Name -join ','
    Assert-Equal $names ".gitkeep,GNSSAgent-CCU,start.sh,stop.sh" "Incorrect CCU package contents"
    Assert-Equal (Get-Content -LiteralPath (Join-Path $package "GNSSAgent-CCU")) "linux-amd64" "Incorrect CCU target"
    foreach ($file in "start.sh", "stop.sh") {
        Assert-Equal ([IO.File]::ReadAllText((Join-Path $package $file))) ([IO.File]::ReadAllText((Join-Path $resources $file))) "Wrong $file"
    }
    Assert-Equal (Test-Path -LiteralPath (Join-Path $resources "teds_meta.yaml")) $true "Source metadata removed"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $release "existing.dat")) $true "Other releases removed"
}

function Invoke-ExpectedFailure {
    param([scriptblock]$Action, [string]$ExpectedMessage)
    try {
        & $Action
    } catch {
        if ($_.Exception.Message -notlike "*$ExpectedMessage*") {
            throw "Expected failure containing '$ExpectedMessage', got: $($_.Exception.Message)"
        }
        return
    }
    throw "Expected failure containing '$ExpectedMessage', but the command succeeded"
}

function Restore-ProcessEnvironment {
    param([string]$Name, [AllowNull()][string]$Value)
    [Environment]::SetEnvironmentVariable($Name, $Value, [EnvironmentVariableTarget]::Process)
}

$previousPath = $env:PATH
$previousLog = $env:FAKE_GO_LOG
$previousVersion = $env:FAKE_GO_VERSION
$previousFailure = $env:FAKE_GO_FAIL
$previousGomips = $env:GOMIPS

try {
    $env:PATH = "$fakeBin;$previousPath"
    $env:FAKE_GO_LOG = $fakeLog

    $env:FAKE_GO_VERSION = "go9.9.9"
    $env:FAKE_GO_FAIL = ""
    $env:GOMIPS = "caller-sentinel"
    & (Join-Path $fixtureDirectory "build.ps1")
    Assert-CcuPackage
    foreach ($device in "MultibandRadio", "MultibandHandheld", "SmallRadio") {
        Assert-Equal (Test-Path -LiteralPath (Join-Path $release "GNSSAgent-$device")) $true "Missing $device in release"
    }
    Assert-Equal (Test-Path -LiteralPath (Join-Path $release "GNSSAgent-CCU")) $false "CCU leaked into release"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $temporaryRoot "project\build\dist\GNSSAgent-CCU")) $false "Build used the legacy output directory"
    $calls = @(Get-Content -LiteralPath $fakeLog)
    Assert-Equal $calls.Count 5 "Ordinary system Go did not run test plus four builds exactly once"
    Assert-Equal (@($calls | Where-Object { $_ -eq "test" }).Count) 1 "Ordinary tests were not run once"
    Assert-Equal (@($calls | Where-Object { $_ -eq "build" }).Count) 3 "Ordinary builds were not run once each"
    Assert-Equal (@($calls | Where-Object { $_ -eq "smallradio:hardfloat" }).Count) 1 "SmallRadio did not build once with hard-float MIPS"
    Assert-Equal $env:GOMIPS "caller-sentinel" "Ordinary build did not restore the caller GOMIPS value"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_FAIL = "build"
    Invoke-ExpectedFailure {
        & (Join-Path $fixtureDirectory "build.ps1") -CcuOnly
    } "GNSSAgent-CCU cross-compilation failed"
    Assert-Equal ((Get-ChildItem -LiteralPath $package -Force).Name -join ',') ".gitkeep" "Stale CCU output survived failed compilation"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_FAIL = ""
    $batch = Join-Path $temporaryRoot "project\build\build_linux.bat"
    Copy-Item -LiteralPath (Join-Path $projectRoot "build\build_linux.bat") -Destination $batch
    & $batch
    Assert-Equal $LASTEXITCODE 0 "CCU batch failed"
    Assert-Equal ((Get-Content -LiteralPath $fakeLog) -join ',') "test,build" "CCU batch built other targets"
    Assert-CcuPackage

    $custom = Join-Path $temporaryRoot "custom output"
    New-Item -ItemType Directory -Path $custom | Out-Null
    New-Item -ItemType File -Path (Join-Path $custom "existing.dat"), (Join-Path $package "existing.dat") | Out-Null
    & (Join-Path $fixtureDirectory "build.ps1") -OutputDirectory $custom
    Assert-Equal (Test-Path -LiteralPath (Join-Path $custom "existing.dat")) $true "Custom directory was cleared"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $custom "GNSSAgent-CCU")) $true "Custom CCU destination changed"
    Assert-Equal (Test-Path -LiteralPath (Join-Path $package "existing.dat")) $true "Custom build touched default CCU directory"

    foreach ($alias in "bin", "bin\linux_x64") {
        Clear-Content -LiteralPath $fakeLog
        $probe = Join-Path $temporaryRoot ("linked-" + $alias.Replace('\','-'))
        Copy-Item -LiteralPath (Join-Path $temporaryRoot "project\build") -Destination (Join-Path $probe "build") -Recurse
        $link = Join-Path $probe $alias
        New-Item -ItemType Directory -Path (Split-Path $link -Parent) -Force | Out-Null
        New-Item -ItemType Junction -Path $link -Target $release | Out-Null
        Invoke-ExpectedFailure {
            & (Join-Path $probe "build\powershell\build.ps1") -CcuOnly
        } "Refusing to clean a linked output path"
        Assert-Equal (Get-Item -LiteralPath $fakeLog).Length 0 "Linked output triggered tests or compilation"
        Assert-Equal (Test-Path -LiteralPath (Join-Path $release "existing.dat")) $true "Linked output changed another release"
    }

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_FAIL = "build"
    Invoke-ExpectedFailure {
        & (Join-Path $fixtureDirectory "build.ps1") -OutputDirectory (Join-Path $temporaryRoot "ordinary-failure")
    } "GNSSAgent-CCU cross-compilation failed"
    $calls = @(Get-Content -LiteralPath $fakeLog)
    Assert-Equal $calls.Count 2 "Ordinary failure retried or continued after the first failed build"
    Assert-Equal $calls[0] "test" "Ordinary failure did not test first"
    Assert-Equal $calls[1] "build" "Ordinary failure did not stop on the first build"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_FAIL = "smallradio"
    $env:GOMIPS = "failure-sentinel"
    Invoke-ExpectedFailure {
        & (Join-Path $fixtureDirectory "build.ps1") -OutputDirectory (Join-Path $temporaryRoot "smallradio-failure")
    } "GNSSAgent-SmallRadio cross-compilation failed"
    $calls = @(Get-Content -LiteralPath $fakeLog)
    Assert-Equal $calls.Count 5 "SmallRadio failure did not reach the fourth build exactly once"
    Assert-Equal (@($calls | Where-Object { $_ -eq "smallradio:hardfloat" }).Count) 1 "SmallRadio failure did not use hard-float MIPS"
    Assert-Equal $env:GOMIPS "failure-sentinel" "SmallRadio failure did not restore the caller GOMIPS value"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_VERSION = "go1.23.12"
    $env:FAKE_GO_FAIL = ""
    & (Join-Path $fixtureDirectory "build-hf.ps1") -OutputDirectory (Join-Path $temporaryRoot "hf-success")
    $calls = @(Get-Content -LiteralPath $fakeLog)
    Assert-Equal $calls.Count 1 "HF exact system Go did not build exactly once"
    Assert-Equal $calls[0] "build" "HF exact system Go did not run build"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_FAIL = "build"
    Invoke-ExpectedFailure {
        & (Join-Path $fixtureDirectory "build-hf.ps1") -OutputDirectory (Join-Path $temporaryRoot "hf-failure")
    } "GNSSAgent-HF cross-compilation failed"
    $calls = @(Get-Content -LiteralPath $fakeLog)
    Assert-Equal $calls.Count 1 "HF retried after an exact system Go build failed"

    Clear-Content -LiteralPath $fakeLog
    $env:FAKE_GO_VERSION = "go9.9.9"
    $env:FAKE_GO_FAIL = ""
    $fixtureCompiler = Join-Path $temporaryRoot "project\res"
    New-Item -ItemType Directory -Force -Path $fixtureCompiler | Out-Null
    Set-Content -LiteralPath (Join-Path $fixtureCompiler "go1.23.12.windows-amd64.zip") `
        -Value "invalid archive" -Encoding ASCII
    function Get-FileHash { throw "Get-FileHash is unavailable" }
    Invoke-ExpectedFailure {
        & (Join-Path $fixtureDirectory "build-hf.ps1") -OutputDirectory (Join-Path $temporaryRoot "hf-wrong-version")
    } "Go 1.23.12 archive checksum mismatch"
    Assert-Equal (Get-Item -LiteralPath $fakeLog).Length 0 "HF built with a wrong system Go version"
} finally {
    Restore-ProcessEnvironment "PATH" $previousPath
    Restore-ProcessEnvironment "FAKE_GO_LOG" $previousLog
    Restore-ProcessEnvironment "FAKE_GO_VERSION" $previousVersion
    Restore-ProcessEnvironment "FAKE_GO_FAIL" $previousFailure
    Restore-ProcessEnvironment "GOMIPS" $previousGomips
}

Write-Host "GNSSAgent PowerShell build behavior passed."
