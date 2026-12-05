# Certificado autofirmado de prueba (en producción lo emite una entidad autorizada).
# La llave queda también en el state: por eso el state vive en un bucket privado y cifrado.
resource "tls_private_key" "firma" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "firma" {
  private_key_pem       = tls_private_key.firma.private_key_pem
  validity_period_hours = 8760
  allowed_uses          = ["digital_signature", "content_commitment"]

  subject {
    common_name   = var.emisor_razon_social
    organization  = var.emisor_razon_social
    serial_number = var.emisor_ruc
    country       = "PE"
  }
}

resource "aws_ssm_parameter" "certificado" {
  name  = "/facturacion/${var.entorno}/certificado"
  type  = "String"
  tier  = "Standard"
  value = tls_self_signed_cert.firma.cert_pem
}

resource "aws_ssm_parameter" "llave_privada" {
  name  = "/facturacion/${var.entorno}/llave-privada"
  type  = "SecureString"
  tier  = "Standard"
  value = tls_private_key.firma.private_key_pem_pkcs8
}

# Valor fijo de la llave de API: CloudFront la agrega como cabecera al reenviar /api/* hacia API Gateway,
# así la llave nunca llega al navegador. Serverless la lee de aquí al desplegar.
resource "random_password" "llave_api" {
  length  = 40
  special = false
}

resource "aws_ssm_parameter" "llave_api" {
  name  = "/facturacion/${var.entorno}/llave-api"
  type  = "SecureString"
  tier  = "Standard"
  value = random_password.llave_api.result
}
