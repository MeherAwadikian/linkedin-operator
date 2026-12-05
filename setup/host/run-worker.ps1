# Runs the LinkedIn Operator worker in the foreground and restarts it if it exits.
# Meant for the "LO-Worker" scheduled task (At log on, run only when user is logged on),
# because the worker drives a visible Chrome window and needs the interactive desktop.
$ErrorActionPreference = 'Continue'
$repo   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$worker = Join-Path $repo 'apps\worker'
$logs   = Join-Path $repo 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')

function Write-Log($m) { "$(Get-Date -Format s) $m" | Add-Content (Join-Path $logs 'run-worker.log') }
function Limit-Log($p) { if ((Test-Path $p) -and (Get-Item $p).Length -gt 20MB) { Move-Item $p "$p.1" -Force } }

if (-not (Test-Path (Join-Path $worker '.env'))) { Write-Log 'apps\worker\.env missing, exiting'; exit 1 }

$backoff = 5
while ($true) {
  Limit-Log (Join-Path $logs 'worker.out'); Limit-Log (Join-Path $logs 'worker.err')
  Write-Log 'starting worker'
  $started = Get-Date
  $p = Start-Process -PassThru -NoNewWindow -WorkingDirectory $worker -FilePath 'node' `
    -ArgumentList '--env-file=.env','--import','tsx','src/index.ts' `
    -RedirectStandardOutput (Join-Path $logs 'worker.out') -RedirectStandardError (Join-Path $logs 'worker.err')
  $p.Id | Set-Content (Join-Path $logs 'worker.pid')
  $p.WaitForExit()
  Write-Log "worker exited with code $($p.ExitCode)"
  # Reset the backoff after a healthy run; otherwise grow it up to 5 minutes.
  if (((Get-Date) - $started).TotalMinutes -gt 10) { $backoff = 5 } else { $backoff = [Math]::Min($backoff * 2, 300) }
  Start-Sleep -Seconds $backoff
}
