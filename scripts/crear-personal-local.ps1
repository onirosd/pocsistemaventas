param(
  [Parameter(Mandatory)][string]$Email,
  [Parameter(Mandatory)][securestring]$Password
)

$ErrorActionPreference = 'Stop'
$status = pnpm exec supabase status -o json
if ($LASTEXITCODE -ne 0) { throw 'Supabase local debe estar activo.' }
$config = ($status -join [Environment]::NewLine) | ConvertFrom-Json
$apiUrl = if ($config.API_URL) { $config.API_URL } else { $config.PROJECT_URL }
if (([uri]$apiUrl).Host -notin @('localhost', '127.0.0.1')) { throw 'Se requiere una instancia local.' }
$admin = $config.SERVICE_ROLE_KEY
if (-not $admin) { throw 'No se encontró la clave administrativa local.' }
$dockerLocal = Get-Command docker -ErrorAction SilentlyContinue
$dockerBin = if ($dockerLocal) { $dockerLocal.Source } else { "$env:ProgramFiles/Docker/Docker/resources/bin/docker.exe" }
$body = @{
  email = $Email
  password = [System.Net.NetworkCredential]::new('', $Password).Password
  email_confirm = $true
} | ConvertTo-Json
try {
  $user = Invoke-RestMethod -Method Post -Uri "$apiUrl/auth/v1/admin/users" -Headers @{
    apikey = $admin
    Authorization = "Bearer $admin"
  } -ContentType 'application/json' -Body $body
  $id = [guid]$user.id
  & $dockerBin exec supabase_db_poc-restaurante psql -v ON_ERROR_STOP=1 -U postgres -d postgres -c "insert into private.personal (id) values ('$id') on conflict do nothing"
  if ($LASTEXITCODE -ne 0) {
    Invoke-RestMethod -Method Delete -Uri "$apiUrl/auth/v1/admin/users/$id" -Headers @{
      apikey = $admin
      Authorization = "Bearer $admin"
    } | Out-Null
    throw 'No se pudo habilitar la cuenta de personal.'
  }
} finally {
  Remove-Variable body, admin -ErrorAction SilentlyContinue
}
