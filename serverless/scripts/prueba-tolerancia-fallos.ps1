#Requires -Version 7
<#
Prueba de tolerancia a fallos MEDIDA (capítulo 10.4 del informe), sin pausas manuales:
  1. Corta SUNAT (enviar-sunat apunta a una dirección que no existe).
  2. Emite una factura: el flujo reintenta 3 veces (2, 4 y 8 s) y responde 502 con ERROR_ENVIO.
  3. Espera a que la alarma fe-<etapa>-error-envio-sunat pase a ALARM (detección) y envíe el correo.
  4. Restaura SUNAT y emite otra factura: debe salir ACEPTADA (recuperación).
  5. Espera a que la alarma vuelva a OK (correo de "resuelto").
Imprime la línea de tiempo y la guarda en pruebas-carga/resultados/<fecha>/tolerancia-fallos.json.

Uso (desde serverless/):  ./scripts/prueba-tolerancia-fallos.ps1
La contraseña se toma de FE_PASSWORD o se pide por pantalla; no se guarda.
#>
param(
  [string]$Perfil = 'fe-dev',
  [string]$Region = 'us-east-1',
  [string]$Etapa = 'dev',
  [string]$Usuario = 'tester'
)

$ErrorActionPreference = 'Stop'
$funcion = "fe-serverless-$Etapa-enviar-sunat"
$alarma = "fe-$Etapa-error-envio-sunat"
$raiz = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

function Invoke-Aws {
  $salida = & aws @args --profile $Perfil --region $Region
  if ($LASTEXITCODE -ne 0) { throw "Falló: aws $($args -join ' ')" }
  ($salida -join "`n").Trim()
}

function Get-SalidaPila($clave) {
  Invoke-Aws cloudformation describe-stacks --stack-name "fe-serverless-$Etapa" `
    --query "Stacks[0].Outputs[?OutputKey=='$clave'].OutputValue" --output text
}

function Set-Variables($variables) {
  $archivo = New-TemporaryFile
  try {
    @{ Variables = $variables } | ConvertTo-Json | Set-Content $archivo
    Invoke-Aws lambda update-function-configuration --function-name $funcion --environment "file://$archivo" | Out-Null
    Invoke-Aws lambda wait function-updated --function-name $funcion | Out-Null
  } finally { Remove-Item $archivo }
}

function Get-EstadoAlarma { Invoke-Aws cloudwatch describe-alarms --alarm-names $alarma --query 'MetricAlarms[0].StateValue' --output text }

function Wait-Alarma($estado, $maxSegundos) {
  $limite = [DateTime]::UtcNow.AddSeconds($maxSegundos)
  while ([DateTime]::UtcNow -lt $limite) {
    if ((Get-EstadoAlarma) -eq $estado) { return [DateTime]::UtcNow }
    Start-Sleep -Seconds 10
  }
  return $null
}

$eventos = [System.Collections.Generic.List[object]]::new()
$t0 = [DateTime]::UtcNow
function Add-Evento($texto) {
  $ahora = [DateTime]::UtcNow
  $eventos.Add([pscustomobject]@{ Hora = $ahora.ToLocalTime().ToString('HH:mm:ss'); Segundos = [int]($ahora - $t0).TotalSeconds; Evento = $texto })
  Write-Host ("[{0}] +{1,4} s  {2}" -f $ahora.ToLocalTime().ToString('HH:mm:ss'), [int]($ahora - $t0).TotalSeconds, $texto) -ForegroundColor Cyan
}

# ── Preparación: token, factura y configuración correcta de SUNAT ───────────
$clave = $env:FE_PASSWORD
if (-not $clave) {
  $segura = Read-Host "Contraseña de Cognito para '$Usuario'" -AsSecureString
  $clave = [System.Net.NetworkCredential]::new('', $segura).Password
}
$url = Get-SalidaPila 'UrlApi'
$llave = Invoke-Aws apigateway get-api-key --api-key (Get-SalidaPila 'LlaveApiId') --include-value --query value --output text
$jwt = Invoke-Aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH --client-id (Get-SalidaPila 'ClienteApiId') `
  --auth-parameters "USERNAME=$Usuario,PASSWORD=$clave" --query AuthenticationResult.IdToken --output text
$factura = Get-Content (Join-Path $raiz 'ejemplos/factura-valida.json') -Raw | ConvertFrom-Json
$zonaLima = [TimeZoneInfo]::FindSystemTimeZoneById('SA Pacific Standard Time')
$factura.fechaEmision = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $zonaLima).ToString('yyyy-MM-dd')

function Send-Factura {
  $factura.numero = Get-Random -Minimum 60000000 -Maximum 69000000
  $reloj = [Diagnostics.Stopwatch]::StartNew()
  $r = Invoke-WebRequest -Uri "$url/comprobantes" -Method Post -ContentType 'application/json' -SkipHttpErrorCheck `
    -Headers @{ Authorization = $jwt; 'x-api-key' = $llave } -Body ($factura | ConvertTo-Json -Depth 10)
  $cuerpo = $r.Content | ConvertFrom-Json -ErrorAction SilentlyContinue
  [pscustomobject]@{ Codigo = [int]$r.StatusCode; Estado = $cuerpo.estado; Segundos = [math]::Round($reloj.Elapsed.TotalSeconds, 1) }
}

$variables = Invoke-Aws lambda get-function-configuration --function-name $funcion --query Environment.Variables --output json |
  ConvertFrom-Json -AsHashtable
$sunat = Invoke-Aws lambda get-function-url-config --function-name "fe-serverless-$Etapa-sunat-mock" --query FunctionUrl --output text
$correctas = $variables.Clone()
$correctas['SUNAT_URL'] = "${sunat}billService"
if ((Get-EstadoAlarma) -ne 'OK') { Write-Host 'La alarma no está en OK; se espera hasta 5 min a que se normalice...'; Wait-Alarma 'OK' 300 | Out-Null }

$t0 = [DateTime]::UtcNow
$resultado = [ordered]@{}
try {
  # ── 1. Falla ──────────────────────────────────────────────────────────────
  $rotas = $correctas.Clone()
  $rotas['SUNAT_URL'] = 'https://sunat-caida.invalid/billService'
  Set-Variables $rotas
  Add-Evento 'SUNAT caída (enviar-sunat apunta a una dirección inexistente)'

  $r = Send-Factura
  Add-Evento "Emisión durante la caída: HTTP $($r.Codigo) · $($r.Estado) · $($r.Segundos) s (incluye 3 reintentos)"
  $resultado.emisionDuranteFalla = $r

  # ── 2. Detección ──────────────────────────────────────────────────────────
  $detectada = Wait-Alarma 'ALARM' 420
  if ($detectada) { Add-Evento "Alarma $alarma en ALARM: correo enviado por SNS (detección)" } else { Add-Evento 'La alarma NO pasó a ALARM en 7 min' }
} finally {
  # ── 3. Recuperación ───────────────────────────────────────────────────────
  Set-Variables $correctas
  Add-Evento 'SUNAT restaurada'
}

$r = Send-Factura
Add-Evento "Primera emisión tras restaurar: HTTP $($r.Codigo) · $($r.Estado) · $($r.Segundos) s (servicio recuperado)"
$resultado.emisionTrasRecuperar = $r

$normal = Wait-Alarma 'OK' 420
if ($normal) { Add-Evento "Alarma $alarma de vuelta en OK: correo de resuelto" } else { Add-Evento 'La alarma no volvió a OK en 7 min' }

$resultado.eventos = $eventos
$carpeta = Join-Path $raiz ('pruebas-carga/resultados/' + (Get-Date -Format 'yyyy-MM-dd_HHmm'))
New-Item -ItemType Directory -Force $carpeta | Out-Null
$resultado | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $carpeta 'tolerancia-fallos.json') -Encoding utf8
Write-Host ''
$eventos | Format-Table -AutoSize
Write-Host "Guardado en $carpeta" -ForegroundColor Green
