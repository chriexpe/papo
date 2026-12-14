# Only run on a disposable GitHub-hosted runner. Test the real installer in
# both languages without starting the app or publishing an artifact.
param(
    [Parameter(Mandatory)][string]$Installer,
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Stage,
    [Parameter(Mandatory)][string]$Compiler
)
$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows') {
    throw 'This test requires a disposable GitHub-hosted Windows runner'
}
$root = Join-Path $env:LOCALAPPDATA 'Programs\Papo'
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Papo.lnk'
$entry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\io.github.chriexpe.Papo.Desktop_is1'
$exe = Join-Path $root 'bin\Papo.exe'
foreach ($path in $root, $shortcut, $entry) {
    if (Test-Path -LiteralPath $path) { throw "Runner already contains $path" }
}
function Invoke-PapoSetup([string]$File, [string]$Language) {
    $options = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', "/LANG=$Language")
    $result = Start-Process -FilePath $File -ArgumentList $options -WindowStyle Hidden -Wait -PassThru
    if ($result.ExitCode -ne 0) { throw "Setup exited with $($result.ExitCode)" }
}
function Assert-PapoInstall([string]$Expected, [string]$Language, [string]$Payload) {
    if ((Get-ItemPropertyValue -LiteralPath $entry -Name DisplayVersion) -ne $Expected) {
        throw 'Unexpected installed version'
    }
    if ((Get-ItemPropertyValue -LiteralPath $entry -Name 'Inno Setup: Language') -ne $Language) {
        throw 'Unexpected installer language'
    }
    if ((Get-FileHash -LiteralPath $exe).Hash -ne (Get-FileHash -LiteralPath "$Payload\bin\Papo.exe").Hash) {
        throw 'Installed executable differs from the staged app'
    }
    if (!(Test-Path -LiteralPath $shortcut)) { throw 'Missing Start menu shortcut' }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    if ($link.TargetPath -ne $exe) { throw 'Unexpected Start menu target' }
    if (!(Test-Path -LiteralPath "$root\libexec\gstreamer-1.0\gst-plugin-scanner.exe")) {
        throw 'Missing GStreamer scanner'
    }
}
$expectedHash = (Get-Content -LiteralPath "$Installer.sha256" -Raw).Split(' ')[0]
if ((Get-FileHash -LiteralPath $Installer).Hash -ne $expectedHash) { throw 'Wrong installer checksum' }

# Use a distinct, inert executable so changing only the version metadata
# cannot make the upgrade test pass. Keep this fixture outside the upload.
$previous = Join-Path $env:RUNNER_TEMP 'papo-previous'
New-Item -ItemType Directory -Path $previous | Out-Null
$priorStage = Join-Path $previous 'stage'
Copy-Item -LiteralPath $Stage -Destination $priorStage -Recurse
Set-Content -LiteralPath "$previous\stub.rs" -Value 'fn main() {}' -Encoding ascii
rustc "$previous\stub.rs" -o "$priorStage\bin\Papo.exe"
if ($LASTEXITCODE) { throw 'Failed to build test stub' }
& $Compiler /Qp "/DStage=$priorStage" "/DOutput=$previous" /DVersion=0.0.1 "$PSScriptRoot\..\packaging\windows\papo.iss"
if ($LASTEXITCODE) { throw 'Failed to build upgrade fixture' }
Invoke-PapoSetup "$previous\Papo-0.0.1-windows-x86_64.exe" en
Assert-PapoInstall '0.0.1' en $priorStage
Write-Output 'Clean per-user install passed'
Invoke-PapoSetup $Installer ptBR
Assert-PapoInstall $Version ptBR $Stage
Write-Output "In-place upgrade to $Version passed"
$uninstallers = @(Get-ChildItem -LiteralPath $root -Filter 'unins*.exe')
if ($uninstallers.Count -ne 1) { throw 'Expected one uninstaller after upgrade' }
Invoke-PapoSetup $uninstallers[0].FullName ptBR
foreach ($path in $exe, $shortcut, $entry) {
    if (Test-Path -LiteralPath $path) { throw "Uninstall left $path" }
}
Write-Output 'Per-user uninstall passed'
