# ---------------------------------------------------------------------------
#  Aim360 - installer / launcher
#
#  Usage:
#      irm https://raw.githubusercontent.com/saraza0054-00/aim360-script/main/run.ps1 | iex
#
#  REDESIGN (UI pass):
#    * Big logo + friendly, non-technical install steps (progress bar, ticks).
#    * Sirf do files download hoti hain - Launcher.exe + image.png. Payload
#      (Aim360.exe) image.png ke andar ChaCha8-encrypted hai.
#    * Staging folder: %TEMP%\<guid>\. _sys_sdir / dropped.txt concept khatam.
#    * Ek hidden watcher chhoda jata hai jo app exit hote hi <random>.bin aur
#      poora folder uda deta hai (running exe khud ko delete nahi kar sakta).
#    * Install khatam hote hi yeh visible window khud band ho jati hai.
#
#  NOTE: file UTF-8 BOM ke saath save hai — PowerShell 5.1 ko block/box glyphs
#        ke liye chahiye.
# ---------------------------------------------------------------------------

$ErrorActionPreference = "Stop"
$ProgressPreference    = "SilentlyContinue"

$repo = "saraza0054-00/aim360-exe"
$base = "https://raw.githubusercontent.com/$repo/main"

$script:BarW = 32

# ── tiny UI helpers ─────────────────────────────────────────────────────────
function Draw-Bar([int]$pct, [string]$text)
{
    if ($pct -lt 0)   { $pct = 0 }
    if ($pct -gt 100) { $pct = 100 }
    $filled = [int][Math]::Floor($script:BarW * $pct / 100)
    $empty  = $script:BarW - $filled
    if ($text.Length -gt 38) { $text = $text.Substring(0, 38) }

    Write-Host "`r   [" -NoNewline -ForegroundColor DarkGray
    Write-Host ("█" * $filled) -NoNewline -ForegroundColor Cyan
    Write-Host ("░" * $empty) -NoNewline -ForegroundColor DarkGray
    Write-Host ("] {0,3}%  " -f $pct) -NoNewline -ForegroundColor DarkGray
    Write-Host $text.PadRight(40) -NoNewline -ForegroundColor Gray
}

function Clear-Line
{
    Write-Host ("`r" + (" " * 96) + "`r") -NoNewline
}

# Ek step ko animate karta hai; beech me $work (agar diya ho) ek baar chalta hai.
function Step-Show([string]$text, [int]$from, [int]$to, [int]$ms, [scriptblock]$work)
{
    $frames = [int]($ms / 45)
    if ($frames -lt 2) { $frames = 2 }
    $half   = [int]($frames / 2)
    $did    = $false

    for ($f = 1; $f -le $frames; $f++) {
        $p = $from + [int](($to - $from) * $f / $frames)
        Draw-Bar $p $text
        if (-not $did -and $f -ge $half) {
            $did = $true
            if ($work) { & $work }
        }
        Start-Sleep -Milliseconds 45
    }

    Clear-Line
    Write-Host "   ✔  " -NoNewline -ForegroundColor Green
    Write-Host $text -ForegroundColor Gray
}

# ── banner ──────────────────────────────────────────────────────────────────
try {
    try { $Host.UI.RawUI.WindowTitle = "Aim360 Setup" } catch { }
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        [Console]::InputEncoding  = [System.Text.Encoding]::UTF8
    } catch { }
    Clear-Host
} catch { }

$logo = @(
    '   █████╗ ██╗███╗   ███╗██████╗  ██████╗  ██████╗ ',
    '  ██╔══██╗██║████╗ ████║╚════██╗██╔═████╗██╔═████╗',
    '  ███████║██║██╔████╔██║ █████╔╝██║██╔██║██║██╔██║',
    '  ██╔══██║██║██║╚██╔╝██║ ╚═══██╗████╔╝██║████╔╝██║',
    '  ██║  ██║██║██║ ╚═╝ ██║██████╔╝╚██████╔╝╚██████╔╝',
    '  ╚═╝  ╚═╝╚═╝╚═╝     ╚═╝╚═════╝  ╚═════╝  ╚═════╝ '
)

Write-Host ""
foreach ($l in $logo) { Write-Host $l -ForegroundColor Cyan }
Write-Host ("   " + ("─" * 52)) -ForegroundColor DarkCyan
Write-Host "   setting things up for you" -ForegroundColor DarkGray
Write-Host ""

$guid = [System.Guid]::NewGuid().ToString("N")
$dir  = Join-Path $env:TEMP $guid
$ldr  = Join-Path $dir "Launcher.exe"
$img  = Join-Path $dir "image.png"

try {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null

    Step-Show "Preparing your workspace" 0 18 800

    Step-Show "Fetching your Aim360 build" 18 60 1400 {
        # Payload image.png ke andar hai, is liye Aim360.exe download nahi hota.
        Invoke-WebRequest "$base/Launcher.exe" -OutFile $ldr -UseBasicParsing
        Invoke-WebRequest "$base/image.png"    -OutFile $img -UseBasicParsing
    }

    Step-Show "Checking the package" 60 76 700 {
        $seen = (Get-Item -LiteralPath $img -ErrorAction Stop).Length
        if ($seen -lt 1048576) { throw "package looks incomplete" }
        if (-not (Test-Path -LiteralPath $ldr)) { throw "launcher missing" }
    }

    Step-Show "Getting everything ready" 76 90 700 {
        $env:AIM_GUID_DIR = $dir + "\"
    }

    Step-Show "Starting Aim360" 90 100 900 {
        Start-Process -FilePath $ldr -WorkingDirectory $dir -WindowStyle Hidden
    }

    # Hidden watcher: app exit hote hi <random>.bin unlock hota hai, phir folder
    # gone. Launcher bhi apna watcher chhodta hai — dono idempotent hain.
    # (Locked .bin Remove-Item ko fail karta hai; 500ms baad phir try.)
    $watch = @"
`$d = '$dir'
for (`$i = 0; `$i -lt 3600; `$i++) {
    if (-not (Test-Path -LiteralPath `$d)) { break }
    try { Remove-Item -LiteralPath `$d -Recurse -Force -ErrorAction Stop; break } catch { }
    Start-Sleep -Milliseconds 500
}
"@
    try {
        $enc = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($watch))
        Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
                      -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", `
                                    "-WindowStyle", "Hidden", "-NonInteractive", `
                                    "-EncodedCommand", $enc `
                      -WindowStyle Hidden
    } catch { }

    Write-Host ""
    Start-Sleep -Milliseconds 400
    Write-Host "   ✔  " -NoNewline -ForegroundColor Green
    Write-Host "Done. Aim360 is live." -ForegroundColor White
    Write-Host "      This window closes itself — enjoy your session." -ForegroundColor DarkGray
    Write-Host ""

    # Visible window apna kaam kar chuki: band. Watcher alag process hai,
    # is liye yeh gayab hone ke baad bhi cleanup chalta rahega.
    Start-Sleep -Milliseconds 1500
    if ($Host.Name -eq 'ConsoleHost') {
        try { Stop-Process -Id $PID -Force } catch { }
    }
}
catch {
    Write-Host ""
    Write-Host "   !  Setup could not finish." -ForegroundColor Red
    Write-Host "      Check your connection and run the command once more." -ForegroundColor DarkGray
    Write-Host ""
    Start-Sleep -Seconds 5
    if ($Host.Name -eq 'ConsoleHost') {
        try { Stop-Process -Id $PID -Force } catch { }
    }
}
