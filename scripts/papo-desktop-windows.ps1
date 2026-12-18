# Compile an unsigned, per-user installer. Only a disposable CI runner may test installation.
param(
    [string]$Compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    [string]$Runtime = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64,
    [string]$Redist,
    [switch]$TestDebug,
    [switch]$TestInstall
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$version = (Select-String -Path Cargo.toml -Pattern '^version = "([^"]+)"' | Select-Object -First 1).Matches[0].Groups[1].Value
if (!$version -or !$Runtime) { throw 'Missing workspace version or GStreamer SDK' }
if (!$Redist) {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    $Redist = (Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory | Sort-Object FullName -Descending | Select-Object -First 1).FullName
}
if (!$Redist -or !(Test-Path -LiteralPath "$Redist\vcruntime140.dll")) { throw 'Missing x64 VC runtime' }
$output = Join-Path $PWD 'target\windows'
$stage = Join-Path $output ([IO.Path]::GetRandomFileName())
foreach ($dir in 'bin','lib\gstreamer-1.0','libexec\gstreamer-1.0','share') {
    New-Item -ItemType Directory -Path (Join-Path $stage $dir) -Force | Out-Null
}
# ICO embeds the existing PNGs without re-encoding.
$sizes = 16,24,32,48,64,128,256
$icon = [IO.BinaryWriter]::new([IO.File]::Create("$stage\Papo.ico"))
try {
    $icon.Write([uint16]0)
    $icon.Write([uint16]1)
    $icon.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    foreach ($size in $sizes) {
        $length = (Get-Item "assets\icons\$size.png").Length
        $icon.Write([byte]($size % 256))
        $icon.Write([byte]($size % 256))
        $icon.Write([uint16]0)
        $icon.Write([uint16]1)
        $icon.Write([uint16]32)
        $icon.Write([uint32]$length)
        $icon.Write([uint32]$offset)
        $offset += $length
    }
    foreach ($size in $sizes) { $icon.Write([IO.File]::ReadAllBytes("$PWD\assets\icons\$size.png")) }
} finally { $icon.Dispose() }
if ($TestDebug) {
    $exe = 'target\debug\papo-desktop.exe'
} else {
    $env:PAPO_UPDATES_FROM = 'github'
    $rc = (Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\rc.exe" | Sort-Object FullName -Descending | Select-Object -First 1).FullName
    $env:PAPO_WINDOWS_RESOURCE = "$stage\Papo.res"
    Set-Content -LiteralPath "$stage\Papo.rc" -Encoding ascii -Value '1 ICON "Papo.ico"'
    Push-Location $stage
    try {
        & $rc /nologo Papo.rc
        if ($LASTEXITCODE) { throw 'Icon compilation failed' }
    } finally { Pop-Location }
    cargo build --locked --release -p papo-desktop
    if ($LASTEXITCODE) { throw 'Windows desktop build failed' }
    $exe = 'target\release\papo-desktop.exe'
}
Copy-Item -LiteralPath $exe -Destination "$stage\bin\Papo.exe"
foreach ($dir in 'bin','lib\gstreamer-1.0') {
    Get-ChildItem -LiteralPath "$Runtime\$dir" -Filter '*.dll' | Where-Object Name -ne 'gstpython.dll' | Copy-Item -Destination "$stage\$dir"
}
Get-ChildItem -LiteralPath $Redist -Filter '*.dll' | Copy-Item -Destination "$stage\bin"
Copy-Item -LiteralPath "$Runtime\libexec\gstreamer-1.0\gst-plugin-scanner.exe" -Destination "$stage\libexec\gstreamer-1.0"
Copy-Item -LiteralPath "$Runtime\share\licenses" -Destination "$stage\share" -Recurse
Copy-Item -LiteralPath 'crates\papo-call\notices\licenses\camera-effects' -Destination "$stage\share\licenses" -Recurse
# Exercise the staged libraries with an empty registry, independent of the SDK.
$probe = "$stage\bin\gst-inspect-1.0.exe"
Copy-Item -LiteralPath "$Runtime\bin\gst-inspect-1.0.exe" -Destination $probe
# Run as the installed app would, without the developer's plugins or PATH.
$original = @{}
foreach ($name in 'PATH','GST_REGISTRY','GST_PLUGIN_PATH','GST_PLUGIN_PATH_1_0',
                   'GST_PLUGIN_SYSTEM_PATH','GST_PLUGIN_SYSTEM_PATH_1_0',
                   'GST_PLUGIN_SCANNER','GST_PLUGIN_SCANNER_1_0','GSTREAMER_1_0_ROOT_MSVC_X86_64') {
    $original[$name] = [Environment]::GetEnvironmentVariable($name)
}
try {
    foreach ($name in $original.Keys) { [Environment]::SetEnvironmentVariable($name, $null) }
    $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
    $env:GST_REGISTRY = "$stage\registry.bin"
    foreach ($element in 'wasapi2src','wasapi2sink','mfvideosrc','webrtcdsp','webrtcechoprobe','opusenc','opusdec','vp8enc','vp8dec','avdec_h264','h264parse','qtdemux','playbin3') {
        & $probe $element | Out-Null
        if ($LASTEXITCODE) { throw "Missing GStreamer element $element" }
    }
    # Probe the actual staged plugins. A successful manual rehearsal with an
    # older development kit must still call out a blocked publication.
    foreach ($parser in 'qtdemux','h264parse') {
        & $probe --exists --atleast-version=1.28.10 $parser
        if ($LASTEXITCODE) {
            $reason = "Staged $parser is older than 1.28.10. Windows publication is blocked."
            if ($env:GITHUB_REF_TYPE -eq 'tag') { throw $reason }
            Write-Warning $reason
            if ($env:GITHUB_ACTIONS -eq 'true') { Write-Output "::warning::$reason" }
        }
    }
} finally {
    foreach ($name in $original.Keys) { [Environment]::SetEnvironmentVariable($name, $original[$name]) }
}
& $Compiler /Qp "/DStage=$stage" "/DOutput=$output" "/DVersion=$version" packaging\windows\papo.iss
if ($LASTEXITCODE) { throw 'Windows installer compilation failed' }
$name = "Papo-$version-windows-x86_64.exe"
$hash = (Get-FileHash -LiteralPath "$output\$name" -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -LiteralPath "$output\$name.sha256" -Encoding ascii -Value "$hash  $name"
if ($TestInstall) {
    & "$PSScriptRoot\papo-desktop-install-test.ps1" -Installer "$output\$name" -Version $version -Stage $stage -Compiler $Compiler
}
