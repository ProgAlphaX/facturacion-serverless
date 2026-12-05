# 🧾 Plataforma de Facturación Electrónica Serverless y Procesamiento de Comprobantes

**Curso:** Servicios Cloud · **Grupo:** 4 · **Tema:** 10 – Plataforma de Facturación Electrónica Serverless y Procesamiento de Comprobantes · **Proveedor:** AWS

## Descripción

Plataforma para que PYMEs emitan **facturas y boletas electrónicas** según las reglas de la **SUNAT**, con costos proporcionales al uso: si no hay actividad, el costo es cero.
Cada comprobante se valida con las reglas de negocio, se convierte a **XML UBL 2.1**, se **firma digitalmente**, se envía por **SOAP** a la entidad tributaria (simulada), se recibe la constancia (**CDR**) y se genera la representación impresa en **PDF** con código QR.

```mermaid
flowchart LR
    A[Datos de la venta] --> B{Reglas SUNAT}
    B -->|inválido| X[Rechazo con motivo]
    B -->|válido| C[XML UBL 2.1]
    C --> D[Firma digital]
    D --> E[ZIP + SOAP sendBill]
    E --> F{CDR}
    F -->|aceptado| G[PDF con QR]
    F -->|rechazado| H[Estado RECHAZADO]
    G --> I[(S3 + DynamoDB)]
    H --> I
```

## Estructura del repositorio

| Carpeta                  | Contenido                                                                                  |
| ------------------------ | ------------------------------------------------------------------------------------------ |
| `api/`                   | API Express: reglas SUNAT, XML, firma, SOAP, PDF + Dockerfile                              |
| `sunat-mock/`            | Entidad tributaria simulada (servicio SOAP) + Dockerfile                                   |
| `infra/terraform/`       | Infraestructura como código: red, DynamoDB, S3, EC2                                        |
| `postman/`               | Colección de pruebas de la API                                                             |
| `ejemplos/`              | Comprobantes de ejemplo (válidos e inválidos) y catálogos SUNAT                            |
| `scripts/`               | `encender.ps1` / `apagar.ps1` (NAT + EC2 bajo demanda), `probar-api.sh` y `preparar-web.ps1` / `apagar-web.ps1` (backend de la web) |
| `docker-compose.yml`     | Entorno local completo: API, SUNAT simulada, DynamoDB local y S3 local                     |
| `docker-compose.aws.yml` | Versión para la EC2: API y SUNAT simulada con DynamoDB y S3 reales                         |
| `serverless/`            | APF3: Lambdas, Step Functions, API Gateway, Cognito y CloudWatch (Serverless Framework)    |
| `frontend/`              | Web en Angular 22 (login, facturar y consultar); en el PF se publica en S3 + CloudFront    |
| `pruebas-carga/`         | Prueba de carga con k6 (`carga.js`) y resultados medidos (`resultados/`)                   |

## Estado del proyecto

| Fase     | Descripción                                          | Estado |
| -------- | ---------------------------------------------------- | ------ |
| APF2 1–7 | Repositorio, API, SUNAT simulada, Docker, Terraform y pruebas en AWS | ✅ |
| APF3 1   | Base serverless (Serverless Framework + esbuild)     | ✅     |
| APF3 2   | SUNAT simulada como Lambda con URL de función        | ✅     |
| APF3 3   | Siete funciones Lambda del flujo, un rol IAM cada una | ✅    |
| APF3 4   | Máquina de estados Step Functions Express            | ✅     |
| APF3 5   | API Gateway + Cognito (JWT) + API key + límite       | ✅     |
| APF3 6   | Trigger de S3 que genera el PDF                      | ✅     |
| APF3 7   | Panel de CloudWatch y logs a 7 días                  | ✅     |
| APF3 8   | Pruebas de integración (script y Postman)            | ✅     |
| APF3 9–10 | Informe v3.0 y cierre (tag `v0.3-apf3`)             | ✅     |
| Web 1    | Backend encendido y credenciales para la web        | ✅     |
| Web 2    | Proyecto Angular 22 y proxy local                    | ✅     |
| Web 3    | Login con Cognito (renovación de token y rutas protegidas) | ✅ |
| Web 4    | Pantalla Facturar con reglas en vivo y ejemplos      | ✅     |
| Web 5    | Consulta de comprobantes e historial local           | ✅     |
| Web 6    | Listado y descargas desde AWS (2 rutas y 2 Lambdas nuevas) | ✅ |
| Web 7    | Modo demo, scripts de encender/apagar, ensayo y cierre | ✅   |
| PF 1     | Web publicada con S3 privado + CloudFront (OAC) y llave de API en SSM | ✅ |
| PF 2     | Prueba de carga con k6 y prueba medida de tolerancia a fallos | ✅ |
| PF 3     | FinOps (Pricing Calculator, Cost Explorer, TCO), informe 4.0 y tag `v1.0-pf` | ✅ |

## Requisitos

- Git
- Docker Desktop
- Node.js 22 o superior
- Terraform 1.10 o superior
- AWS CLI v2 + Session Manager plugin

## API (carpeta `api/`)

| Método y ruta           | Descripción                                                                                 |
| ----------------------- | ------------------------------------------------------------------------------------------- |
| `GET /health`           | Estado de la API                                                                            |
| `POST /comprobantes`    | Emite una factura (01) o boleta (03): reglas SUNAT → XML UBL 2.1 → firma → SOAP → CDR → PDF |
| `GET /comprobantes/:id` | Consulta un comprobante (`RUC-TIPO-SERIE-NUMERO`)                                           |

Pruebas automáticas:

```bash
cd api
npm install
npm run certificado   # certificado de prueba en api/certs/ (no se sube)
npm test
```

## SUNAT simulada (carpeta `sunat-mock/`)

Servicio SOAP que imita la ventanilla `sendBill` de SUNAT y responde con un CDR. Así la demo no depende del entorno beta de SUNAT.

| Respuesta                               | Cuándo                                                           |
| --------------------------------------- | ---------------------------------------------------------------- |
| CDR `0` – aceptado                      | Comprobante firmado correctamente                                |
| CDR `2335` – rechazado                  | El XML fue modificado después de firmar (firma inválida)         |
| CDR `2017` – rechazado                  | Factura a un RUC inactivo del padrón simulado (`RUCS_INACTIVOS`) |
| Falla `0102`                            | Usuario o clave SOL incorrectos                                  |
| Falla `0151` / `0154` / `0155` / `0161` | Nombre del ZIP incorrecto, de otro RUC, ZIP dañado o sin el XML  |

```bash
cd sunat-mock
npm install
npm test
npm start            # http://localhost:4000/health
```

## Ejecutar todo con Docker

```mermaid
flowchart LR
    P[Postman] -->|:3000| API[api]
    API -->|SOAP| SM[sunat-mock]
    API --> DDB[(dynamodb-local)]
    API --> S3[(s3-local)]
    INIT[dynamodb-init] -.crea la tabla.-> DDB
```

```bash
cp .env.example .env
cd api && npm install && npm run certificado && cd ..   # certificado de prueba (solo la primera vez)
docker compose up -d --build
docker compose ps        # api, sunat-mock y s3-local "healthy"; dynamodb-init "Exited (0)"
```

| Contenedor       | Imagen                                                                   | Puerto |
| ---------------- | ------------------------------------------------------------------------ | ------ |
| `api`            | `api/Dockerfile` (multi-stage, `node:22-alpine`, usuario no-root)        | 3000   |
| `sunat-mock`     | `sunat-mock/Dockerfile` (multi-stage, `node:22-alpine`, usuario no-root) | 4000   |
| `dynamodb-local` | `amazon/dynamodb-local`                                                  | 8000   |
| `s3-local`       | `adobe/s3mock` (crea el bucket al iniciar)                               | 9090   |
| `dynamodb-init`  | misma imagen de `api`: crea la tabla y termina                           | —      |

- Las pruebas de la API están en `postman/` (importar en Postman y ejecutar con el Runner).
- Los datos se guardan en volúmenes: sobreviven a `docker compose down`. Para borrarlos: `docker compose down -v`.
- `docker-compose.aws.yml` es la versión para la EC2: solo `api` y `sunat-mock`, con DynamoDB y S3 reales y el rol IAM de la instancia.

## Infraestructura en AWS (carpeta `infra/terraform/`)

```mermaid
flowchart TB
    subgraph VPC["VPC 10.0.0.0/16 · us-east-1"]
        subgraph A["us-east-1a"]
            PA["public-a 10.0.1.0/24<br/>NAT Gateway ⏻"]
            PRA["private-a 10.0.11.0/24<br/>EC2 t3.micro ⏻ sin IP pública"]
        end
        subgraph B["us-east-1b"]
            PB["public-b 10.0.2.0/24"]
            PRB["private-b 10.0.12.0/24"]
        end
        IGW[Internet Gateway]
        EP[Gateway Endpoints S3 + DynamoDB]
    end
    PA --> IGW
    PRA -->|0.0.0.0/0| PA
    PRA --> EP
    EP --> DDB[(DynamoDB on-demand)]
    EP --> S3[(S3 privado y cifrado)]
    PRA -.certificado.-> SSM[SSM Parameter Store]
```

⏻ Recursos que cobran por hora: se crean solo para pruebas y demo.

| Archivo        | Recursos                                                                                                                      |
| -------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `bootstrap/`   | Bucket S3 del state (versionado, cifrado, privado)                                                                            |
| `red.tf`       | VPC, 2 subredes públicas y 2 privadas en 2 zonas, Internet Gateway, NAT (opcional), tablas de rutas, Gateway Endpoints        |
| `seguridad.tf` | Security Group sin reglas de entrada, rol IAM de mínimo privilegio                                                            |
| `datos.tf`     | DynamoDB `PAY_PER_REQUEST` con PITR, bucket S3 (bloqueo público, cifrado, versionado, ciclo de vida, solo TLS)                |
| `secretos.tf`  | Certificado de firma en SSM Parameter Store (llave como `SecureString`)                                                       |
| `computo.tf`   | EC2 t3.micro en subred privada, IMDSv2, disco cifrado; `user-data.sh.tftpl` instala Docker y levanta `docker-compose.aws.yml` |
| `costos.tf`    | AWS Budget mensual con alertas por correo                                                                                     |

```powershell
cd infra/terraform
copy backend.hcl.example backend.hcl            # completar el ID de la cuenta
copy terraform.tfvars.example terraform.tfvars  # completar el correo
terraform init -backend-config="backend.hcl"
terraform apply                                  # capa permanente: costo ~0
```

| Acción                            | Comando                               | Costo       |
| --------------------------------- | ------------------------------------- | ----------- |
| Encender NAT + EC2                | `.\scripts\encender.ps1`              | ~0.06 USD/h |
| Apagar NAT + EC2 (conserva datos) | `.\scripts\apagar.ps1`                | 0           |
| Entrar a la EC2 (sin SSH)         | `aws ssm start-session --target <id>` | —           |
| Borrar todo al terminar el curso  | `terraform destroy`                   | —           |

### Probar en AWS

La EC2 no tiene IP pública ni puertos abiertos: las pruebas se ejecutan **desde dentro** con Session Manager.

```powershell
.\scripts\encender.ps1                              # NAT + EC2; esperar ~5 min al arranque
aws ssm start-session --target <id-de-la-ec2>       # o Consola EC2 → Conectar → Administrador de sesiones
```

```bash
cd /opt/facturacion
sudo docker compose -f docker-compose.aws.yml ps    # api y sunat-mock "healthy"
bash scripts/probar-api.sh                          # 8 casos: aceptado, rechazado, R08, R10, R12, consulta
sudo reboot                                         # persistencia: los contenedores vuelven solos (restart: always)
```

```powershell
.\scripts\apagar.ps1                                # borra NAT + EC2; DynamoDB y S3 se conservan
```

Resultado de la prueba del 17/10/2026: 8/8 casos correctos en AWS, persistencia verificada tras reinicio, ~41 min encendido (≈ 0.04 USD).

## Configuración

```bash
cp .env.example .env   # luego completa tus valores
```

## Reglas del repositorio

- Se trabaja en la rama **`dev`**; `main` contiene solo lo entregado.
- Mensajes de commit con [Conventional Commits](https://www.conventionalcommits.org/es/): `feat:`, `fix:`, `docs:`, `chore:`.
- **Nunca** se suben: `.env`, llaves de AWS, certificados (`.pem`, `.pfx`, `.key`), archivos `.tfstate` ni `.tfvars`.

## Arquitectura APF3 (serverless)

En el APF3 cada paso del flujo pasa a ser una función **AWS Lambda**, ordenada por **Step Functions** y expuesta por **API Gateway** (API key, JWT y límite de peticiones).

```mermaid
flowchart LR
    C[Cliente] -->|JWT + API key| G[API Gateway]
    G --> SF[Step Functions]
    SF --> L1[Lambda validar]
    L1 --> L2[Lambda generar XML]
    L2 --> L3[Lambda firmar]
    L3 --> L4[Lambda enviar a SUNAT]
    L4 --> M[sunat-mock]
    L3 --> S3[(S3)]
    S3 -->|trigger| L5[Lambda generar PDF]
    L5 --> S3
    L4 --> D[(DynamoDB)]
```

| Componente   | APF2                   | APF3                                         |
| ------------ | ---------------------- | -------------------------------------------- |
| Cómputo      | Contenedores en EC2    | Funciones AWS Lambda (Serverless Framework)  |
| Orquestación | Pasos dentro de la API | Step Functions                               |
| Exposición   | Solo red privada       | API Gateway con JWT, API key y rate limiting |
| Eventos      | —                      | Trigger de S3 que genera el PDF              |
| Monitoreo    | Logs de contenedores   | CloudWatch                                   |

Los handlers de las Lambdas están en `api/src/lambdas/` y sus pruebas en `api/tests/`.

### Rutas de la API desplegada

Todas exigen el JWT de Cognito (`Authorization`) y la llave de API (`x-api-key`), y comparten el límite de 5 peticiones por segundo.

| Ruta | Lambda | Qué hace |
| ---- | ------ | -------- |
| `POST /comprobantes` | Step Functions (integración directa) | Emite una factura o boleta: 201 `ACEPTADO` o `RECHAZADO`, 400 `INVALIDO`, 409 `DUPLICADO`, 502 `ERROR_ENVIO` |
| `GET /comprobantes/{id}` | `consultar-comprobante` | Devuelve el registro completo (`RUC-TIPO-SERIE-NUMERO`) |
| `GET /comprobantes?estado=&limite=&desde=` | `listar-comprobantes` | Lista paginada del emisor, del más nuevo al más antiguo (límite por defecto 50, máximo 100), con el conteo por estado |
| `GET /comprobantes/{id}/archivos/{xml\|cdr\|pdf}` | `descargar-archivo` | Devuelve una URL de S3 que vence a los 5 minutos; la clave del archivo sale de DynamoDB, no de lo que envíe quien llama |

Cada Lambda tiene su propio rol IAM de mínimo privilegio (`dynamodb:Query` para listar; `GetItem` y `s3:GetObject` solo sobre `firmados/`, `cdr/` y `pdf/` para descargar).

### Desplegar, probar y destruir el APF3

Requisitos: AWS CLI con el perfil `fe-dev`, Node.js 22 o superior, PowerShell 7 y la capa permanente de Terraform ya creada (`terraform apply` en `infra/terraform/`).

```powershell
# 1. Desplegar (1 a 4 minutos). Muestra UrlApi, GrupoUsuariosId, ClienteApiId y LlaveApiId
cd serverless
npm ci
npx serverless deploy

# 2. Crear el usuario de prueba de Cognito (una sola vez; elija su propia contraseña de 12 o más caracteres)
aws cognito-idp admin-create-user --user-pool-id <GrupoUsuariosId> --username tester --message-action SUPPRESS --profile fe-dev --region us-east-1
aws cognito-idp admin-set-user-password --user-pool-id <GrupoUsuariosId> --username tester --password "<clave>" --permanent --profile fe-dev --region us-east-1

# 3. Probar la API desplegada (15 casos; pide la contraseña, no se guarda)
./scripts/probar-api.ps1
```

Para no generar costos al terminar: `npx serverless remove` en `serverless/` y después `terraform destroy` en `infra/terraform/`. El NAT Gateway y la EC2 del APF2 siguen apagados por defecto (`enable_nat` y `enable_ec2` en `false`). La API key y el JWT nunca se suben al repositorio: se obtienen con `aws apigateway get-api-key` y `aws cognito-idp initiate-auth`.

## Monitoreo, alerta y escalabilidad

| Qué | Detalle |
| --- | --- |
| Panel `fe-dev-facturacion` | Negocio (comprobantes por estado y monto), flujo, API y Lambdas (incluye memoria, CPU y red con Lambda Insights) y estado de las alarmas |
| Alarmas | `fe-dev-error-envio-sunat` y `fe-dev-errores-lambda`, con aviso por correo (SNS) |
| Correo de aviso | Variable `correo_operacion` de Terraform; se confirma una sola vez desde la bandeja |
| Escalado | Lambda crea una instancia por petición concurrente (mín. 0, máx. 10 por la cuenta); API Gateway limita a 5 req/s |

```powershell
cd serverless
./scripts/simular-sunat-caida.ps1   # apaga SUNAT hasta pulsar Enter; emite desde la web para disparar la alarma
./scripts/prueba-carga.ps1          # 2 emisiones/s durante 45 s; crea comprobantes de prueba
```

## Web local (carpeta `frontend/`)

Interfaz en **Angular 22** para usar la API del APF3 sin Postman: iniciar sesión con Cognito, emitir facturas y boletas, y consultar cada comprobante. Corre en local y, desde el Proyecto Final, también publicada en CloudFront (ver la sección siguiente). Usa la misma API del APF3, más dos rutas para listar y descargar: el servidor de desarrollo reenvía `/api` a API Gateway agregando la llave de API, así el navegador no necesita CORS ni conoce la llave.

```mermaid
flowchart LR
    N["Navegador<br/>localhost:4200"] -->|"/api + ID token"| P["Proxy de ng serve<br/>+ x-api-key"]
    P --> G[API Gateway]
    N -->|login| C[Cognito]
    G --> S[Step Functions + Lambdas]
```

| Pantalla | Qué hace |
| --- | --- |
| Iniciar sesión | Cognito con usuario y contraseña; el token se renueva solo |
| Inicio | Resumen de lo emitido desde la web |
| Facturar | Formulario con totales automáticos, reglas R01–R11 en vivo, 9 ejemplos y el resultado de cada caso |
| Comprobantes | Listado desde AWS (todo lo emitido, también desde Postman), filtro por estado, «Cargar más», consulta por número y descarga del PDF |
| Detalle | Datos, respuesta de SUNAT y descarga del XML, el CDR y el PDF (enlace temporal de S3) |

```powershell
# Con AWS: un solo comando despliega la pila, crea el usuario de Cognito y escribe frontend/.env.local
./scripts/preparar-web.ps1          # pide la contraseña del usuario (no se guarda)
cd frontend
npm ci
npm start                           # http://localhost:4200

# Sin AWS (datos simulados, sirve para mostrar la web con todo apagado)
npm run start:demo                  # entra con cualquier usuario y contraseña

# Al terminar: elimina la pila y comprueba que no quede nada que cobre por hora
cd ..; ./scripts/apagar-web.ps1
```

El **modo demo** muestra una etiqueta «MODO DEMO», trae 12 comprobantes de muestra y responde igual que el backend real (mismas reglas, estados y errores). Dos ejemplos solo de demo provocan una caída de SUNAT y un 429, que con AWS no se pueden pedir a voluntad.

Calidad: TypeScript estricto y ESLint sin `any` (`npm run typecheck`, `npm run lint`), más 95 pruebas (`npm test -- --watch=false`); el backend tiene 119 (`npm test` en `api/`). El detalle de arquitectura, estructura y límites conocidos está en [`frontend/README.md`](frontend/README.md).

## Proyecto Final: web publicada, carga, fallos y costos

`./scripts/preparar-web.ps1` despliega todo y publica la web: un bucket S3 **privado** que solo CloudFront puede leer (Origin Access Control) y una distribución que sirve la web por HTTPS y reenvía `/api/*` a API Gateway agregando la llave de API (el navegador solo maneja el JWT). La llave la genera Terraform y queda en SSM (`/facturacion/dev/llave-api`). La URL sale al final del script (salida `UrlWeb` de la pila); cambia si la pila se elimina y se vuelve a crear.

```powershell
./scripts/preparar-web.ps1                         # despliega y publica (≈ 8 min); muestra la URL de CloudFront
./scripts/publicar-web.ps1                         # solo vuelve a compilar y subir la web
./scripts/prueba-carga-k6.ps1                      # k6: 1, 2, 3, 4 y 6 emisiones/s (requiere k6)
cd serverless; ./scripts/prueba-tolerancia-fallos.ps1   # corta SUNAT, mide alarma y recuperación
cd ..; ./scripts/apagar-web.ps1                    # vacía el bucket web y elimina la pila (5–15 min por CloudFront)
```

Resultados medidos el 05/12/2026 (detalle en `pruebas-carga/resultados/`):

| Prueba | Resultado |
| --- | --- |
| Carga con k6 (618 emisiones) | Hasta 4/s sin errores, p95 0,82 s; a 6/s, 19 respuestas 429 por el plan de uso y 0 errores 5xx |
| Escalado | Lambda subió de 6 a 10 ejecuciones simultáneas (límite de la cuenta) y volvió a 0 |
| Caída de SUNAT | 502 · ERROR_ENVIO tras 3 reintentos, alarma 17 s después, recuperación a los 66 s (meta RTO 30 min) |
| Costo estimado (AWS Pricing Calculator) | 32,69 USD/mes para 25 000 comprobantes (0,0013 USD c/u); TCO a 3 años 77 % menor que el servidor propio |
| Costo real del proyecto | 7,81 USD de 160 USD de créditos (Cost Explorer) |

## Integrantes

| Integrante                     | Rol                                         | GitHub                                               |
| ------------------------------ | ------------------------------------------- | ---------------------------------------------------- |
| Julio César Julca Gonzales     | Arquitecto cloud                            | [@ProgAlphaX](https://github.com/ProgAlphaX)         |
| Sergio Cristofer Davila Naves  | Pruebas de la API (Postman)                 | [@cristofer-s-dn](https://github.com/cristofer-s-dn) |
| Romina Ariadna Romero Rivas    | Extensiones recomendadas de VS Code         | [@Ariadna019](https://github.com/Ariadna019)         |
| Camila Alesandra Borja Zegarra | Casos de prueba de validación (`ejemplos/`) | [@Camibz29](https://github.com/Camibz29)             |
| Rony Laura Luna                | Guía de contribución (`CONTRIBUTING.md`)    | [@ronylaural-ux](https://github.com/ronylaural-ux)   |
| Jose Jhonatan Santamaria Damian | Reglas de negocio SUNAT y catálogos        | —                                                    |
