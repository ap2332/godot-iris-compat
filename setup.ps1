$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'IrisCompat'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
try {
    Invoke-WebRequest -UseBasicParsing 'https://github.com/KhronosGroup/glslang/releases/download/16.7.0/glslang-16.7.0-windows-x86_64-release.zip' -OutFile "$tmp.zip"
    if ((Get-FileHash "$tmp.zip").Hash -ne '33ac52645145fe2f31f4d7bd451d9b5b8843a38d43efb8945aab49cc9fe28ae1') { throw 'glslang archive checksum mismatch' }
    Expand-Archive "$tmp.zip" $tmp
    Copy-Item "$tmp/bin/glslang.exe" $dir -Force
} finally {
    Remove-Item "$tmp.zip",$tmp -Force -Recurse -ErrorAction SilentlyContinue
}
