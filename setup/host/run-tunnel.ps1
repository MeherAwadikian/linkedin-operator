# Runs a Cloudflare quick tunnel to the worker's ingest port and publishes the
# trycloudflare URL to app.worker_endpoints every time it changes.
# Meant for the "LO-Tunnel" scheduled task.
$ErrorActionPreference = 'Continue'
$repo   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$worker = Join-Path $repo 'apps\worker'
$logs   = Join-Path $repo 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null
$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
$cloudflared = (Get-Command cloudflared -ErrorAction SilentlyContinue).Source
if (-not $cloudflared) { $cloudflared = 'C:\Users\Administrator\dev\lo-tools\bin\cloudflared.exe' }

function Write-Log($m) { "$(Get-Date -Format s) $m" | Add-Content (Join-Path $logs 'run-tunnel.log') }

while ($true) {
  $err = Join-Path $logs 'tunnel.err'
  Remove-Item $err -ErrorAction SilentlyContinue
  Write-Log 'starting tunnel'
  $p = Start-Process -PassThru -NoNewWindow -FilePath $cloudflared `
    -ArgumentList 'tunnel','--no-autoupdate','--url','http://127.0.0.1:8787' `
    -RedirectStandardOutput (Join-Path $logs 'tunnel.out') -RedirectStandardError $err
  $p.Id | Set-Content (Join-Path $logs 'tunnel.pid')

  $published = $null
  while (-not $p.HasExited) {
    $m = Select-String -Path $err -Pattern 'https://[a-z0-9-]+\.trycloudflare\.com' -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($m -and $m.Matches[0].Value -ne $published) {
      $url = $m.Matches[0].Value
      Push-Location $worker
      $out = node --env-file=.env publish-endpoint.mjs $url 2>&1
      $ok = $LASTEXITCODE -eq 0
      Pop-Location
      Write-Log "publish $url ok=$ok $out"
      if ($ok) { $published = $url; $url | Set-Content (Join-Path $logs 'tunnel.url') }
    }
    Start-Sleep -Seconds 5
  }
  Write-Log "tunnel exited with code $($p.ExitCode)"
  Start-Sleep -Seconds 10
}
