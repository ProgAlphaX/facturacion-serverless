#Requires -Version 7
<#
Prueba de carga con k6 (pruebas-carga/carga.js) contra la API desplegada. Obtiene la URL, la llave de API y un token
de Cognito y guarda el resultado en pruebas-carga/resultados/<fecha>/.

Uso (desde la raíz del repositorio):  ./scripts/prueba-carga-k6.ps1
La contraseña se toma de FE_PASSWORD o se pide por pantalla; no se guarda.
Emite unas 600 facturas de prueba reales (consume parte de la cuota de 1 000 peticiones por día) y dura ~4 minutos.
#>
param(
  [string]$Perfil = 'fe-dev',
  [string]$Region = 'us-east-1',
  [string]$Etapa = 'dev',
  [string]$Usuario = 'tester'
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path $PSScriptRoot -Parent

function Invoke-Aws {
  $salida = & aws @args --profile $Perfil --region $Region
  if ($LASTEXITCODE -ne 0) { throw "Falló: aws $($args -join ' ')" }
  ($salida -join "`n").Trim()
}

function Get-SalidaPila($clave) {
  Invoke-Aws cloudformation describe-stacks --stack-name "fe-serverless-$Etapa" `
    --query "Stacks[0].Outputs[?OutputKey=='$clave'].OutputValue" --output text
}

if (-not (Get-Command k6 -ErrorAction SilentlyContinue)) { throw 'Falta k6: winget install GrafanaLabs.k6' }

$clave = $env:FE_PASSWORD
if (-not $clave) {
  $segura = Read-Host "Contraseña de Cognito para '$Usuario'" -AsSecureString
  $clave = [System.Net.NetworkCredential]::new('', $segura).Password
}

$clienteId = Get-SalidaPila 'ClienteApiId'
$zonaLima = [TimeZoneInfo]::FindSystemTimeZoneById('SA Pacific Standard Time')
$salida = Join-Path $raiz ('pruebas-carga/resultados/' + (Get-Date -Format 'yyyy-MM-dd_HHmm'))
New-Item -ItemType Directory -Force $salida | Out-Null

$env:API_URL = Get-SalidaPila 'UrlApi'
$env:API_KEY = Invoke-Aws apigateway get-api-key --api-key (Get-SalidaPila 'LlaveApiId') --include-value --query value --output text
$env:JWT = Invoke-Aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH --client-id $clienteId `
  --auth-parameters "USERNAME=$Usuario,PASSWORD=$clave" --query AuthenticationResult.IdToken --output text
$env:FECHA = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $zonaLima).ToString('yyyy-MM-dd')
$env:PRIMER_NUMERO = [string](Get-Random -Minimum 10000000 -Maximum 40000000)
$env:SALIDA = $salida

Write-Host "Hora de inicio (para el panel de CloudWatch): $(Get-Date -Format 'HH:mm:ss')" -ForegroundColor Cyan
Push-Location (Join-Path $raiz 'pruebas-carga')
try {
  k6 run carga.js
} finally {
  Pop-Location
  Remove-Item Env:JWT, Env:API_KEY -ErrorAction SilentlyContinue
}
Write-Host "Hora de fin: $(Get-Date -Format 'HH:mm:ss') · Resultado en $salida" -ForegroundColor Green
