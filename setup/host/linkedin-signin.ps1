# Sign in to LinkedIn in the WORKER's browser (Windows host).
#
# The worker drives its own Chrome profile (~/.linkedin-operator/browser-profile),
# not your everyday Chrome. Signing in anywhere else does nothing for the
# workflow. This script asks the running worker (localhost-only, token-gated
# POST /open-linkedin) to open that window on linkedin.com/login, or on the
# feed if it is already signed in, then brings the window to the front.
#
# Run it from the "Sign in to LinkedIn (worker)" desktop shortcut.

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$envFile = Join-Path $root 'apps\worker\.env'

function Show-Note([string]$text, [int]$icon = 64) {
  # 64 = information, 48 = warning. Closes on its own after 20 seconds.
  (New-Object -ComObject WScript.Shell).Popup($text, 20, 'LinkedIn Operator', $icon) | Out-Null
}

$vars = @{}
foreach ($line in Get-Content $envFile) {
  if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
    $vars[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
  }
}
$port = if ($vars['WORKER_INGEST_PORT']) { $vars['WORKER_INGEST_PORT'] } else { '8787' }
$token = $vars['WORKER_INGEST_TOKEN']
if (-not $token) { Show-Note "WORKER_INGEST_TOKEN is missing from $envFile." 48; exit 1 }

try {
  $r = Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:$port/open-linkedin" `
    -Headers @{ 'x-ingest-token' = $token } -TimeoutSec 90
} catch {
  Show-Note "The worker did not answer on port $port. Is the LO-Worker task running?`n`n$($_.Exception.Message)" 48
  exit 1
}

# Bring the worker's Chrome window (the one using its profile) to the front.
Add-Type -Namespace LO -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
'@
$profileDir = 'linkedin-operator\browser-profile'
$chrome = Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" |
  Where-Object { $_.CommandLine -like "*$profileDir*" -and $_.CommandLine -notmatch '--type=' } |
  ForEach-Object { Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue } |
  Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if ($chrome) {
  [LO.Win]::ShowWindow($chrome.MainWindowHandle, 9) | Out-Null # 9 = restore if minimized
  [LO.Win]::SetForegroundWindow($chrome.MainWindowHandle) | Out-Null
}

if ($r.linkedin -eq 'signed_in') {
  Show-Note "The worker's browser is already signed in to LinkedIn. Campaigns can run.`n`nLeave that Chrome window open (minimizing is fine)."
} else {
  Show-Note ("Sign in to LinkedIn in the Chrome window that just came to the front " +
    "(the worker's own browser), finish any verification, and wait for your feed.`n`n" +
    "Then leave that window open (minimizing is fine). The panel badge turns green within ~20 seconds.")
}
