# Health check for the LO-Watchdog scheduled task (every 5 minutes).
# Restarts LO-Worker if port 8787 is not listening, and LO-Tunnel if the
# published tunnel URL no longer reaches the worker.
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$logs = Join-Path $repo 'logs'
function Write-Log($m) { "$(Get-Date -Format s) $m" | Add-Content (Join-Path $logs 'watchdog.log') }
function Restart-LoTask($name) {
  Write-Log "RESTART $name"
  Stop-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
  Start-ScheduledTask -TaskName $name
}

$listening = Get-NetTCPConnection -LocalPort 8787 -State Listen -ErrorAction SilentlyContinue
if (-not $listening) {
  # Give a just-started worker time to boot before acting.
  $pidFile = Join-Path $logs 'worker.pid'
  $age = if (Test-Path $pidFile) { ((Get-Date) - (Get-Item $pidFile).LastWriteTime).TotalMinutes } else { 99 }
  if ($age -gt 3) { Restart-LoTask 'LO-Worker' } else { Write-Log 'worker starting, skip' }
  exit 0
}

$urlFile = Join-Path $logs 'tunnel.url'
if (-not (Test-Path $urlFile)) { Write-Log 'no tunnel.url yet'; exit 0 }
$url = (Get-Content $urlFile -Raw).Trim()
try {
  # The worker answers unknown routes with 404, so any 4xx means the tunnel reached it.
  Invoke-WebRequest -Uri "$url/healthz" -UseBasicParsing -TimeoutSec 15 | Out-Null
  Write-Log "ok $url"
} catch {
  $code = $_.Exception.Response.StatusCode.value__
  if ($code -and $code -lt 500) { Write-Log "ok $url ($code)" } else { Restart-LoTask 'LO-Tunnel' }
}
