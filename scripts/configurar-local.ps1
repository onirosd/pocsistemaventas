$ErrorActionPreference = 'Stop'
$status = pnpm exec supabase status -o json
if ($LASTEXITCODE -ne 0) { throw 'Supabase local debe estar activo.' }
$config = ($status -join [Environment]::NewLine) | ConvertFrom-Json
$apiUrl = if ($config.API_URL) { $config.API_URL } else { $config.PROJECT_URL }
$publica = if ($config.PUBLISHABLE_KEY) { $config.PUBLISHABLE_KEY } else { $config.ANON_KEY }
if (-not $apiUrl -or -not $publica) { throw 'No se encontró la configuración pública de Supabase.' }

$ruta = Join-Path $PSScriptRoot '../.env'
if (Test-Path -LiteralPath $ruta) { throw 'El archivo .env ya existe.' }
@("VITE_SUPABASE_URL=$apiUrl", "VITE_SUPABASE_PUBLISHABLE_KEY=$publica") |
  Set-Content -LiteralPath $ruta -Encoding utf8
