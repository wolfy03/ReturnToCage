param(
    [Parameter(Mandatory)][string]$Python,
    [string]$OutputRoot = (Join-Path $PSScriptRoot "../../build/python-monster-editor")
)

$ErrorActionPreference = "Stop"
$pythonExe = (Resolve-Path -LiteralPath $Python).Path
$version = & $pythonExe -c "import platform, struct; print(platform.python_version(), struct.calcsize('P') * 8, platform.machine())"
if ($LASTEXITCODE -ne 0 -or $version -ne "3.14.5 64 AMD64") {
    throw "The Windows build requires Python 3.14.5 x64. Found: $version"
}

$output = New-Item -ItemType Directory -Force -Path $OutputRoot
$ignore = Join-Path $output.FullName ".gdignore"
if (-not (Test-Path -LiteralPath $ignore)) { New-Item -ItemType File -Path $ignore -Force | Out-Null }
$root = Join-Path $output.FullName ([guid]::NewGuid().ToString("N").Substring(0, 12))
New-Item -ItemType Directory -Path $root | Out-Null

# PyInstaller also emits an EXE without its DLLs in the work directory.
# Keep that intermediate copy out of the build output.
$tempRoot = (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName.TrimEnd('\')
$work = New-Item -ItemType Directory -Path (Join-Path $tempRoot ("rtc-monster-build-" + [guid]::NewGuid().ToString("N")))
$originalPath = $env:PATH
try {
    # Restrict DLL discovery to Windows and the selected Python environment.
    $env:PATH = Join-Path $env:SystemRoot "System32"
    & $pythonExe -m PyInstaller --noconfirm --clean --workpath $work.FullName --distpath "$root/dist" "$PSScriptRoot/ReturnToCageMonsterEditor.spec"
    if ($LASTEXITCODE -ne 0) {
        throw "PyInstaller failed with exit code $LASTEXITCODE"
    }
} finally {
    $env:PATH = $originalPath
    $workItem = Get-Item -LiteralPath $work.FullName -ErrorAction SilentlyContinue
    if ($workItem -and $workItem.FullName -eq $work.FullName -and $workItem.Parent.FullName -eq $tempRoot -and
        -not ($workItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $workItem.FullName -Recurse -Force
    }
}

$distribution = Join-Path $root "dist/ReturnToCageMonsterEditor"
$exe = Join-Path $distribution "ReturnToCageMonsterEditor.exe"
$zip = Join-Path $root "ReturnToCageMonsterEditor-win-x64.zip"
$runtimeFiles = @(
    "ReturnToCageMonsterEditor.exe",
    "_internal/python314.dll",
    "_internal/VCRUNTIME140.dll",
    "_internal/VCRUNTIME140_1.dll",
    "_internal/PySide6/Qt6Core.dll",
    "_internal/PySide6/Qt6Gui.dll",
    "_internal/PySide6/Qt6Widgets.dll",
    "_internal/PySide6/plugins/platforms/qwindows.dll"
)
foreach ($file in $runtimeFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $distribution $file) -PathType Leaf)) {
        throw "The Monster Editor package is missing $file"
    }
}
Copy-Item -LiteralPath "$PSScriptRoot/README.txt" -Destination $distribution
& $pythonExe "$PSScriptRoot/copy_windows_notices.py" "$distribution/licenses"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to copy third-party license notices"
}
Compress-Archive -LiteralPath $distribution -DestinationPath $zip
Write-Output "EXE $exe"
Write-Output "ZIP $zip"
