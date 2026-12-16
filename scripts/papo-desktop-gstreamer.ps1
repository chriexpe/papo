# Install the same MSVC runtime and headers for the Windows check and release jobs.
# The development installation includes the runtime, plugins and pkg-config.
$ErrorActionPreference = 'Stop'
$version = '1.28.9'
$sha256 = 'ce4008705e8c6fe92803535b82fb3d6551e183f438e6ef26682ac4d0aca61076'
# Do not publish an installer carrying the pre-fix MP4 and H.264 parsers.
if ($env:GITHUB_REF_TYPE -eq 'tag' -and [version]$version -lt [version]'1.28.10') {
    throw 'A verified GStreamer MSVC 1.28.10 or newer kit is required for publication'
}
$name = "gstreamer-1.0-msvc-x86_64-$version.exe"
$setup = Join-Path $env:RUNNER_TEMP $name
$root = Join-Path $env:RUNNER_TEMP 'gstreamer'
$url = "https://gstreamer.freedesktop.org/data/pkg/windows/$version/msvc/$name"
curl.exe --fail --location --silent --show-error --retry 3 $url --output $setup
if ($LASTEXITCODE -ne 0 -or (Get-FileHash $setup -Algorithm SHA256).Hash -ne $sha256) {
    throw 'GStreamer download or checksum failed'
}
$argsList = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER',
              '/TYPE=devel', ('/DIR="{0}"' -f $root))
$install = Start-Process -FilePath $setup -ArgumentList $argsList -Wait -PassThru -WindowStyle Hidden
if ($install.ExitCode -ne 0) { throw "GStreamer setup failed ($($install.ExitCode))" }

$env:PKG_CONFIG_PATH = "$root\lib\pkgconfig"
$env:PATH = "$root\bin;$env:PATH"
$found = & "$root\bin\pkg-config.exe" --modversion gstreamer-1.0
if ($LASTEXITCODE -ne 0 -or $found -ne $version) { throw 'GStreamer headers not found' }
"$root\bin" >> $env:GITHUB_PATH
"GSTREAMER_1_0_ROOT_MSVC_X86_64=$root" >> $env:GITHUB_ENV
"PKG_CONFIG_PATH=$env:PKG_CONFIG_PATH" >> $env:GITHUB_ENV
