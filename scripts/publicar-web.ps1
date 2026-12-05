#Requires -Version 7
<#
Compila la web (Angular) y la sube al bucket privado que sirve CloudFront. Necesita la pila desplegada y
frontend/.env.local (los dos los deja listos ./scripts/preparar-web.ps1, que ya llama a este script).

Uso (desde la raíz del repositorio):  ./scripts/publicar-web.ps1
#>
param(
  [string]$Perfil = 'fe-dev',
  [string]$Region = 'us-east-1',
  [string]$Etapa = 'dev'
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

$bucket = Get-SalidaPila 'BucketWebNombre'
$distribucion = Get-SalidaPila 'DistribucionWebId'
$url = Get-SalidaPila 'UrlWeb'
if (-not $bucket -or -not $distribucion) { throw 'La pila no tiene la web (BucketWebNombre / DistribucionWebId).' }

Write-Host 'Compilando la web...' -ForegroundColor Cyan
Push-Location (Join-Path $raiz 'frontend')
try {
  npm run build
  if ($LASTEXITCODE -ne 0) { throw 'npm run build falló.' }
} finally { Pop-Location }

$dist = Join-Path $raiz 'frontend/dist/facturanube-web/browser'
Write-Host "Subiendo a s3://$bucket ..." -ForegroundColor Cyan
# Los archivos con hash en el nombre se guardan en caché un año; index.html nunca, para que un cambio se vea al instante.
Invoke-Aws s3 sync $dist "s3://$bucket" --delete --exclude index.html --cache-control 'public,max-age=31536000,immutable' | Out-Null
Invoke-Aws s3 cp (Join-Path $dist 'index.html') "s3://$bucket/index.html" --cache-control 'no-cache' | Out-Null
Invoke-Aws cloudfront create-invalidation --distribution-id $distribucion --paths '/index.html' | Out-Null

Write-Host ''
Write-Host "Web publicada: $url" -ForegroundColor Green
