$ErrorActionPreference = 'Stop'
$studio = Join-Path $env:ProgramFiles 'Android/Android Studio/jbr'
if (-not (Test-Path (Join-Path $studio 'bin/java.exe'))) { throw 'Android Studio aún no está instalado.' }
$env:JAVA_HOME = $studio
$sdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk'
$manager = Join-Path $sdk 'cmdline-tools/latest/bin/android.exe'
if (-not (Test-Path -LiteralPath $manager)) {
  $base = 'https://dl.google.com/android/repository/'
  [xml]$repo = (Invoke-WebRequest -UseBasicParsing "${base}repository2-1.xml").Content
  $paquete = $repo.SelectSingleNode("//*[local-name()='remotePackage'][@path='cmdline-tools;latest']")
  $archivo = $paquete.SelectSingleNode("archives/archive[host-os='windows']/complete")
  if (-not $archivo) { throw 'No se encontró el paquete oficial de Windows.' }
  $checksum = $archivo.SelectSingleNode('checksum').InnerText.Trim()
  $zip = Join-Path $env:TEMP ('restaurante-android-' + [guid]::NewGuid() + '.zip')
  Invoke-WebRequest -UseBasicParsing ($base + $archivo.url) -OutFile $zip
  $algoritmo = if ($checksum.Length -eq 64) { 'SHA256' } else { 'SHA1' }
  if ((Get-FileHash -LiteralPath $zip -Algorithm $algoritmo).Hash -ne $checksum) {
    throw 'La suma del paquete de Google no coincide.'
  }
  $temporal = [System.IO.Path]::ChangeExtension($zip, '.extraido')
  Expand-Archive -LiteralPath $zip -DestinationPath $temporal
  $origen = (Resolve-Path -LiteralPath (Join-Path $temporal 'cmdline-tools')).Path
  $destino = New-Item -ItemType Directory -Force (Join-Path $sdk 'cmdline-tools')
  if ($origen -ne (Join-Path $temporal 'cmdline-tools') -or $destino.FullName -ne (Join-Path $sdk 'cmdline-tools')) {
    throw 'La ruta del SDK no coincide con la ruta esperada.'
  }
  Move-Item -LiteralPath $origen -Destination (Join-Path $destino.FullName 'latest')
  Remove-Item -LiteralPath $zip
}
$paquetes = @{
  'platforms/android-36' = 'platforms/android-36/android.jar'
  'build-tools/36.0.0' = 'build-tools/36.0.0/aapt2.exe'
  'platform-tools' = 'platform-tools/adb.exe'
}
foreach ($paquete in $paquetes.Keys) {
  $archivoEsperado = Join-Path $sdk $paquetes[$paquete]
  if (Test-Path -LiteralPath $archivoEsperado) { continue }
  & $manager sdk install "--sdk=$sdk" $paquete
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $archivoEsperado)) {
    throw "No se pudo instalar $paquete."
  }
}
