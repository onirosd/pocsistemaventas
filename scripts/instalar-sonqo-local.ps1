param(
  [ValidatePattern('^emulator-\d+$')]
  [string]$Emulador = 'emulator-5562'
)

$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..')
try {
  if (-not $env:JAVA_HOME) {
    $env:JAVA_HOME = (Get-ChildItem "$env:ProgramFiles/Microsoft" -Directory -Filter 'jdk-21*' |
      Sort-Object Name -Descending | Select-Object -First 1).FullName
  }
  if (-not $env:ANDROID_HOME) { $env:ANDROID_HOME = "$env:LOCALAPPDATA/Android/Sdk" }
  $adb = Join-Path $env:ANDROID_HOME 'platform-tools/adb.exe'
  if ((& $adb -s $Emulador get-state) -ne 'device') { throw "El emulador $Emulador debe estar activo." }

  $dockerDir = "$env:ProgramFiles/Docker/Docker/resources/bin"
  if (-not (Get-Command docker -ErrorAction SilentlyContinue) -and (Test-Path "$dockerDir/docker.exe")) {
    $env:PATH = "$dockerDir;$env:PATH"
  }
  $salida = pnpm exec supabase status -o json
  if ($LASTEXITCODE -ne 0) { throw 'Supabase local debe estar activo.' }
  $estado = ($salida -join [Environment]::NewLine) | ConvertFrom-Json
  $url = if ($estado.API_URL) { $estado.API_URL } else { $estado.PROJECT_URL }
  $local = [uri]$url
  if ($local.Scheme -ne 'http' -or $local.Host -notin @('localhost', '127.0.0.1')) {
    throw 'El APK de desarrollo requiere una instancia HTTP local.'
  }
  $clave = if ($estado.PUBLISHABLE_KEY) { $estado.PUBLISHABLE_KEY } else { $estado.ANON_KEY }
  if (-not $clave) { throw 'Falta la clave publicable de Supabase local.' }

  $urlAnterior = $env:VITE_SUPABASE_URL
  $claveAnterior = $env:VITE_SUPABASE_PUBLISHABLE_KEY
  try {
    $env:VITE_SUPABASE_URL = "http://127.0.0.1:$($local.Port)"
    $env:VITE_SUPABASE_PUBLISHABLE_KEY = $clave
    pnpm --filter sonqo-pos build --outDir '../ventas/android/app/build/sonqo-local-assets/public' --emptyOutDir
    if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación del POS de desarrollo.' }
  } finally {
    $env:VITE_SUPABASE_URL = $urlAnterior
    $env:VITE_SUPABASE_PUBLISHABLE_KEY = $claveAnterior
  }

  Push-Location apps/ventas/android
  try {
    .\gradlew.bat assembleLocal --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación del APK de desarrollo.' }
  } finally { Pop-Location }

  & $adb -s $Emulador reverse "tcp:$($local.Port)" "tcp:$($local.Port)"
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo conectar el emulador con Supabase local.' }
  $apk = (Resolve-Path 'apps/ventas/android/app/build/outputs/apk/local/app-local.apk').Path
  & $adb -s $Emulador install -r $apk
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo instalar el APK de desarrollo.' }
  & $adb -s $Emulador shell am start -W -n 'pe.restaurante.poc.ventas.dev/pe.restaurante.poc.ventas.MainActivity'
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo abrir Sonqo POS Dev.' }
} finally { Pop-Location }
