param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('discovery-server', 'api-gateway', 'auth-service', 'book-service', 'borrow-service', 'fine-service')]
    [string]$Module
)

$ErrorActionPreference = 'Stop'
$projectRoot = $PSScriptRoot
$jdkPath = $env:JAVA_HOME
if (-not $jdkPath -or -not (Test-Path (Join-Path $jdkPath 'bin\javac.exe'))) {
    $jdkPath = Join-Path $env:LOCALAPPDATA 'Programs\Java25Upgrade\jdk'
}

$javaPath = Join-Path $jdkPath 'bin\java.exe'
$releaseFile = Join-Path $jdkPath 'release'
if (-not (Test-Path $javaPath) -or -not (Test-Path $releaseFile) -or
    (Get-Content $releaseFile -Raw) -notmatch 'JAVA_VERSION="25\.') {
    throw "JDK 25 was not found. Set JAVA_HOME to a JDK 25 installation. Checked: $jdkPath"
}

$mavenPath = Join-Path $env:LOCALAPPDATA 'Programs\Java25Upgrade\maven\bin\mvn.cmd'
if (-not (Test-Path $mavenPath)) {
    $mavenCommand = Get-Command mvn.cmd -ErrorAction SilentlyContinue
    if (-not $mavenCommand) {
        throw 'Maven was not found. Install Maven 3.9+ or install it under %LOCALAPPDATA%\Programs\Java25Upgrade\maven.'
    }
    $mavenPath = $mavenCommand.Source
}

$jarPath = Join-Path $projectRoot "$Module\target\$Module-1.0.0.jar"
if ($Module -eq 'auth-service' -and -not $env:DB_URL) {
    $authDataDirectory = Join-Path $projectRoot 'auth-service\data'
    if (-not (Test-Path $authDataDirectory)) {
        New-Item -ItemType Directory -Path $authDataDirectory | Out-Null
    }
}
$portByModule = @{
    'discovery-server' = 8761
    'api-gateway' = 8080
    'auth-service' = 8081
    'book-service' = 8082
    'borrow-service' = 8083
    'fine-service' = 8084
}
$listener = Get-NetTCPConnection -LocalPort $portByModule[$Module] -State Listen -ErrorAction SilentlyContinue
if ($listener) {
    throw "Port $($portByModule[$Module]) for $Module is already in use by PID $($listener[0].OwningProcess)."
}

$env:JAVA_HOME = $jdkPath
$env:PATH = "$(Join-Path $jdkPath 'bin');$(Split-Path $mavenPath);$env:PATH"

Push-Location $projectRoot
try {
    & $mavenPath -B -pl $Module -am package -DskipTests
    if ($LASTEXITCODE -ne 0) {
        throw "Maven package for $Module failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}

if (-not (Test-Path $jarPath)) {
    throw "The executable JAR for $Module was not created: $jarPath"
}

Write-Output "Starting $Module on port $($portByModule[$Module]) with Java 25."
Push-Location $projectRoot
$previousErrorActionPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    & $javaPath '-XX:MaxRAMPercentage=50.0' '-jar' $jarPath
}
finally {
    $javaExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    Pop-Location
}
if ($javaExitCode -ne 0) {
    throw "$Module stopped with exit code $javaExitCode."
}
