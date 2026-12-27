# Load the variables from .env into this PowerShell window (for dbt).
Get-Content .env | Where-Object { $_ -match '^\s*[^#].*=' } | ForEach-Object { $k, $v = $_ -split '=', 2; Set-Item -Path "env:$($k.Trim())" -Value $v.Trim() }
Write-Host "Loaded .env into this window"