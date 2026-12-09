# Cannon Spike for Windows: first-run recompile.
#
# This repository holds no game data. The installer takes your own copy of the disc (a .gdi
# dump of the USA release, T1215N), extracts the game's program from it, translates that program
# from SH-4 machine code into C++ with dream-recomp, and compiles a native Windows executable:
# "Cannon Spike\Cannon Spike.exe". Everything it makes stays inside this folder.
#
# Usage:  install.cmd                       (double-click; finds the .gdi in this folder or asks)
#         install.cmd -Gdi "D:\path\game.gdi"
#         install.cmd -Msys D:\msys64        (if MSYS2 is installed somewhere other than C:\msys64)
#         install.cmd -NoShortcut            (do not offer a desktop shortcut)
param(
    [string]$Gdi = "",
    [string]$Msys = "C:\msys64",
    [switch]$Yes,
    [switch]$NoShortcut
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Recomp = Join-Path $Root "dream-recomp"
$Game = Join-Path $Recomp "games\cannonspike"
$Toml = Join-Path $Game "cannonspike.toml"
$Extracted = Join-Path $Game "extracted"
$Build = Join-Path $Recomp "build"
$Logs = Join-Path $Root "install-logs"
$GameDir = Join-Path $Root "Cannon Spike"
$GameExe = Join-Path $GameDir "Cannon Spike.exe"

# The program on the supported disc. The translation settings in cannonspike.toml (relocations,
# extra functions) are addresses in exactly this file, so any other version is refused.
$ExpectedProduct = "T1215N"
$ExpectedBootSha256 = "1777B7C5F5823EEE0B66FD5B309B675B3BDD4CD69FDB76DE51366F1591F2D525"

$Packages = @(
    "mingw-w64-ucrt-x86_64-gcc",
    "mingw-w64-ucrt-x86_64-cmake",
    "mingw-w64-ucrt-x86_64-ninja",
    "mingw-w64-ucrt-x86_64-pkgconf",
    "mingw-w64-ucrt-x86_64-python",
    "mingw-w64-ucrt-x86_64-sdl3",
    "mingw-w64-ucrt-x86_64-shaderc",
    "mingw-w64-ucrt-x86_64-glslang",
    "mingw-w64-ucrt-x86_64-vulkan-headers",
    "mingw-w64-ucrt-x86_64-vulkan-loader"
)

function Write-Step([string]$text) { Write-Host ""; Write-Host "== $text" -ForegroundColor Cyan }
function Write-Note([string]$text) { Write-Host "   $text" }
function Stop-Install([string]$text) {
    Write-Host ""
    Write-Host "Install stopped: $text" -ForegroundColor Red
    exit 1
}
function Confirm-Choice([string]$question) {
    if ($Yes) { return $true }
    $answer = Read-Host "$question [Y/n]"
    return ($answer -eq "" -or $answer -match "^[Yy]")
}

# Reads a log that another process is still writing.
function Read-SharedText([string]$path) {
    try {
        $fs = [System.IO.File]::Open($path, "Open", "Read", "ReadWrite")
        try { return (New-Object System.IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Close() }
    } catch { return "" }
}

# Runs a long step with its output going to a log, and shows that it is still working: a
# spinner, the elapsed time and, for the compile, the build step and a progress bar.
function Invoke-LongStep {
    param([string]$Activity, [string]$File, [string[]]$Arguments, [string]$Log, [switch]$Ninja)
    $quoted = $Arguments | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }
    $err = "$Log.err"
    $p = Start-Process -FilePath $File -ArgumentList ($quoted -join " ") -NoNewWindow -PassThru `
        -RedirectStandardOutput $Log -RedirectStandardError $err
    $null = $p.Handle  # keeps the exit code readable after the process ends
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $spinner = "|/-\"
    $tick = 0
    $step = ""
    $percent = -1
    while (-not $p.HasExited) {
        Start-Sleep -Milliseconds 250
        $tick++
        if ($Ninja -and ($tick % 8 -eq 0)) {
            $found = [regex]::Matches((Read-SharedText $Log), '\[(\d+)/(\d+)\]')
            if ($found.Count -gt 0) {
                $last = $found[$found.Count - 1]
                $done = [int]$last.Groups[1].Value
                $total = [int]$last.Groups[2].Value
                $percent = [math]::Min(100, [int](100 * $done / [math]::Max(1, $total)))
                $step = "step $done of $total"
            }
        }
        $elapsed = "{0:mm\:ss}" -f $clock.Elapsed
        $status = "Still working... elapsed $elapsed"
        if ($step) { $status += ", $step" }
        Write-Progress -Activity $Activity -Status $status -PercentComplete $percent
        Write-Host -NoNewline ("`r   {0} {1}   " -f $spinner[$tick % 4], $status)
    }
    $p.WaitForExit()
    Write-Progress -Activity $Activity -Completed
    Write-Host ("`r   Done in {0:mm\:ss}.{1}" -f $clock.Elapsed, (" " * 40))
    if ($p.ExitCode -ne 0) {
        Write-Host ""
        Write-Host "   The last lines of the log ($Log):" -ForegroundColor Yellow
        (Read-SharedText $Log) -split "`r?`n" | Select-Object -Last 30 | ForEach-Object { Write-Host "   $_" }
        (Read-SharedText $err) -split "`r?`n" | Select-Object -Last 15 | ForEach-Object { Write-Host "   $_" }
    }
    return $p.ExitCode
}

Write-Host ""
Write-Host "  Cannon Spike - native Windows recompilation" -ForegroundColor White
Write-Host "  Brought to you by 8bitplus (www.8bitplus.co.uk)" -ForegroundColor Yellow
Write-Host ""
Write-Host "  This builds the game from your own disc image. Only build tools are downloaded."

# ---------------------------------------------------------------------------------------------
Write-Step "1/6  Build tools (MSYS2 UCRT64)"
$Bash = Join-Path $Msys "usr\bin\bash.exe"
$Pacman = Join-Path $Msys "usr\bin\pacman.exe"
$Ucrt = Join-Path $Msys "ucrt64\bin"
if (-not (Test-Path -LiteralPath $Bash)) {
    Write-Note "MSYS2 was not found at $Msys."
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Stop-Install "install MSYS2 from https://www.msys2.org/ and run this again."
    }
    if (-not (Confirm-Choice "   Install MSYS2 with winget now?")) {
        Stop-Install "MSYS2 is needed to compile the game. Install it from https://www.msys2.org/."
    }
    & winget install --id MSYS2.MSYS2 -e --accept-source-agreements --accept-package-agreements
    if (-not (Test-Path -LiteralPath $Bash)) {
        Stop-Install "MSYS2 did not appear at $Msys. If you installed it elsewhere, run: install.cmd -Msys <folder>"
    }
    # A fresh MSYS2 updates its own core first; the second pass updates the rest.
    Write-Note "Updating MSYS2. Please wait, this can take a few minutes..."
    & $Bash -lc "pacman -Syu --noconfirm"
    & $Bash -lc "pacman -Syu --noconfirm"
}
$missing = @()
foreach ($p in $Packages) {
    & $Pacman -Q $p *> $null
    if ($LASTEXITCODE -ne 0) { $missing += $p }
}
if ($missing.Count -gt 0) {
    Write-Note "Missing packages: $($missing -join ', ')"
    if (-not (Confirm-Choice "   Install them with pacman now?")) {
        Stop-Install "these packages are needed: $($missing -join ' ')"
    }
    Write-Note "Downloading and installing. Please wait, this can take a few minutes..."
    & $Bash -lc "pacman -S --needed --noconfirm $($missing -join ' ')"
    if ($LASTEXITCODE -ne 0) {
        Stop-Install "pacman failed. Open 'MSYS2 UCRT64', run 'pacman -Syu' (twice), then run this again."
    }
} else {
    Write-Note "All build tools are present."
}
$env:PATH = "$Ucrt;$env:PATH"
$Python = Join-Path $Ucrt "python.exe"
$CMake = Join-Path $Ucrt "cmake.exe"
New-Item -ItemType Directory -Force $Logs | Out-Null

# ---------------------------------------------------------------------------------------------
Write-Step "2/6  Your disc image"
if ($Gdi -eq "") {
    $here = @(Get-ChildItem -LiteralPath $Root -Filter "*.gdi" -File)
    if ($here.Count -eq 1) {
        $Gdi = $here[0].FullName
        Write-Note "Found $($here[0].Name) in this folder."
    } else {
        if ($here.Count -gt 1) { Write-Note "There are several .gdi files in this folder; choose one." }
        else { Write-Note "No .gdi file in this folder. Choose your Cannon Spike disc image (USA, T1215N)." }
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Title = "Choose your Cannon Spike disc image (.gdi)"
        $dialog.Filter = "GD-ROM image (*.gdi)|*.gdi"
        $dialog.InitialDirectory = $Root
        if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
            Stop-Install "no disc image was chosen."
        }
        $Gdi = $dialog.FileName
    }
}
# -LiteralPath throughout: names such as "Cannon Spike v1.001 (2000)(Capcom)(US)[!].gdi" contain
# brackets, which PowerShell would otherwise read as a wildcard pattern.
if (-not (Test-Path -LiteralPath $Gdi -PathType Leaf)) { Stop-Install "$Gdi does not exist." }
$Gdi = (Get-Item -LiteralPath $Gdi).FullName
Write-Note "Disc image: $Gdi"

$env:PYTHONPATH = Join-Path $Recomp "tools\dcdisc"
$info = & $Python -m dcdisc info $Gdi 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    Write-Host $info
    Stop-Install "that disc image could not be read. Check that the track files it lists (.bin/.raw) are in the same folder as the .gdi."
}
if ($info -notmatch "Product:\s+$ExpectedProduct") {
    Write-Host $info
    Stop-Install "this is not the USA release of Cannon Spike ($ExpectedProduct)."
}
Write-Note "Found Cannon Spike ($ExpectedProduct)."

# ---------------------------------------------------------------------------------------------
Write-Step "3/6  Extracting the game files"
Write-Note "Please wait, this can take a minute."
if (Test-Path -LiteralPath $Extracted) { Remove-Item -LiteralPath $Extracted -Recurse -Force }
$rc = Invoke-LongStep -Activity "Extracting the game files" -File $Python `
    -Arguments @("-m", "dcdisc", "extract", $Gdi, $Extracted) -Log (Join-Path $Logs "extract.log")
if ($rc -ne 0) { Stop-Install "extraction failed." }
$boot = Join-Path $Extracted "fs\1ST_READ.BIN"
if (-not (Test-Path -LiteralPath $boot)) { Stop-Install "the disc has no 1ST_READ.BIN." }
$sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $boot).Hash
if ($sha -ne $ExpectedBootSha256) {
    Stop-Install "the game program on this disc differs from the supported version (SHA-256 $sha). A modified or different release cannot use this translation."
}
Write-Note "Game program verified."

# The build's own copy of the configuration points at the disc by its full path.
$utf8 = New-Object System.Text.UTF8Encoding($false)
$gdiForward = $Gdi -replace "\\", "/"
$text = [System.IO.File]::ReadAllText($Toml)
$text = [regex]::Replace($text, '(?m)^image = ".*"$', "image = `"$gdiForward`"")
[System.IO.File]::WriteAllText($Toml, $text, $utf8)

# ---------------------------------------------------------------------------------------------
Write-Step "4/6  Preparing the build"
$rc = Invoke-LongStep -Activity "Preparing the build" -File $CMake -Log (Join-Path $Logs "configure.log") `
    -Arguments @("-S", $Recomp, "-B", $Build, "-G", "Ninja", "-DCMAKE_BUILD_TYPE=RelWithDebInfo",
                 "-DDREAM_DEV_INTERPRETER=ON", "-DDREAM_BUILD_TESTS=OFF", "-DDREAM_WERROR=OFF")
if ($rc -ne 0) { Stop-Install "CMake could not configure the build." }

# ---------------------------------------------------------------------------------------------
Write-Step "5/6  Recompiling the game"
Write-Note "Please wait, this part takes several minutes."
Write-Note "Near the end the step counter stops for a few minutes while the translated game"
Write-Note "(one very large file) compiles. That is normal."
$rc = Invoke-LongStep -Activity "Recompiling Cannon Spike" -File $CMake -Ninja `
    -Arguments @("--build", $Build, "--target", "cannonspike_boot", "-j") -Log (Join-Path $Logs "build.log")
if ($rc -ne 0) { Stop-Install "the build failed. The full log is in $Logs\build.log." }
$Exe = Join-Path $Build "games\cannonspike\cannonspike_boot.exe"
if (-not (Test-Path -LiteralPath $Exe)) { Stop-Install "the build finished but $Exe is missing." }

# ---------------------------------------------------------------------------------------------
Write-Step "6/6  Making Cannon Spike.exe"
New-Item -ItemType Directory -Force $GameDir | Out-Null
Copy-Item -LiteralPath $Exe -Destination $GameExe -Force
# The MSYS2 libraries the game uses go beside it, so it runs without MSYS2.
$dlls = & (Join-Path $Msys "usr\bin\ldd.exe") $Exe 2>$null |
    ForEach-Object { if ($_ -match "=>\s+(/ucrt64/bin/\S+\.dll)") { $matches[1] } }
foreach ($d in $dlls) { Copy-Item -LiteralPath (Join-Path $Msys ($d -replace "/", "\")) -Destination $GameDir -Force }
Copy-Item -LiteralPath $boot -Destination (Join-Path $GameDir "1ST_READ.BIN") -Force

# The game's own configuration. A disc inside this folder is referred to relatively, so the
# whole folder can be moved; one elsewhere by its full path.
$gdiRef = $gdiForward
if ($Gdi.StartsWith($Root + "\", [System.StringComparison]::OrdinalIgnoreCase)) {
    $gdiRef = "../" + ($Gdi.Substring($Root.Length + 1) -replace "\\", "/")
}
$text = [System.IO.File]::ReadAllText($Toml)
$text = [regex]::Replace($text, '(?m)^image = ".*"$', "image = `"$gdiRef`"")
$text = [regex]::Replace($text, '(?m)^path = ".*"', 'path = "1ST_READ.BIN"')
[System.IO.File]::WriteAllText((Join-Path $GameDir "cannonspike.toml"), $text, $utf8)

# Saves from the earlier "Play Cannon Spike.cmd" launcher move with the game.
$oldCard = Join-Path $Root "saves\vmu.bin"
$newSaves = Join-Path $GameDir "saves"
if ((Test-Path -LiteralPath $oldCard) -and -not (Test-Path -LiteralPath (Join-Path $newSaves "vmu.bin"))) {
    New-Item -ItemType Directory -Force $newSaves | Out-Null
    Copy-Item -LiteralPath $oldCard -Destination $newSaves
    Write-Note "Moved your memory card from saves\ to Cannon Spike\saves\."
}
Write-Note "Made $GameExe ($(@($dlls).Count) libraries beside it)."

if (-not $NoShortcut -and (Confirm-Choice "   Put a Cannon Spike shortcut on the desktop?")) {
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "Cannon Spike.lnk"))
    $link.TargetPath = $GameExe
    $link.WorkingDirectory = $GameDir
    $link.Save()
    Write-Note "Shortcut created."
}

Write-Host ""
Write-Host "Done. Start the game with 'Cannon Spike\Cannon Spike.exe'." -ForegroundColor Green
Write-Host "Saves go to 'Cannon Spike\saves'. Keep the disc image where it is: the game reads it while it runs."
