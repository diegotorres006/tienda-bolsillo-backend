# Guía operativa: Suscripciones web con QR CHAS

CHAS es una opción de cobro por QR dinámico para las suscripciones de comercios en la web de Tienda Bolsillo. Al habilitar CHAS, el comercio selecciona su plan y accede a una pantalla dedicada donde puede elegir **Pagar con QR CHAS** o continuar con el método habitual. La app móvil nativa y los pedidos de clientes finales quedan fuera de esta integración.

---

## 1. Arquitectura y Endpoints

La integración usa [Chas — Red de pagos de Etiko’s](https://www.chas.com.ec/etikos/) para cobrar suscripciones web mediante QR dinámico. El frontend se comunica con el backend de Tienda Bolsillo; solo el backend contacta al proveedor.

### Endpoints locales (`/api/pagos/chas`)

| Método | Endpoint | Descripción |
| --- | --- | --- |
| `GET` | `/api/pagos/chas/disponible` | Indica si los cobros están habilitados y la configuración local está presente. Un resultado positivo no prueba la autenticación con CHAS. |
| `POST` | `/api/pagos/chas/checkout` | Crea la orden, registra el intento en PostgreSQL e interactúa con etikos para devolver el QR dinámico en Base64. |
| `POST` | `/api/pagos/chas/verify` | Permite al comercio consultar y conciliar el estado de su pago mediante polling manual o automático. |
| `POST` | `/api/pagos/chas/webhook` | Receptor de eventos asíncronos de etikos protegido por cabecera `api-key`. Marca el pago para verificación autorizada. |

### Endpoints externos de Red CHAS (etikos v1.0)

| Endpoint | Uso |
| --- | --- |
| `POST /token` | Autenticación con `username` y `password` en las cabeceras HTTP y un cuerpo JSON vacío (`{}`) para obtener JWT. |
| `POST /request` | Solicitud de orden dinámica (`type: "dynamic"`, `mode: "qr"`, `expirationTime: 900`). Devuelve QR Base64. |
| `POST /status` | Consulta autorizada del estado de una orden (`PENDING`, `APPROVED`, `REJECTED`, `REFUNDED`). |

---

## 2. Contratos de Solicitud y Respuesta (JSON)

### `POST /api/pagos/chas/checkout`
**Request:**
```json
{
  "plan_id": 1,
  "local_id": 1,
  "request_id": "327b271a-5e33-4147-92da-b0f62ed90ab6"
}
```
**Response (200):**
```json
{
  "transaction_id": "c3ab0040-df95-45f8-b2e9-902e3316df69",
  "local_id": 1,
  "amount": "5.74",
  "status": "PENDING",
  "qr_base64": "iVBORw0KGgoAAAANSUhEUgAA...",
  "expires_at": "2026-11-16T11:41:09.149022Z",
  "suscripcion_activada": false
}
```

### `POST /api/pagos/chas/verify`
**Request:**
```json
{
  "transaction_ref": "c3ab0040-df95-45f8-b2e9-902e3316df69"
}
```
**Response (200 - Aprobado):**
```json
{
  "transaction_id": "c3ab0040-df95-45f8-b2e9-902e3316df69",
  "local_id": 1,
  "amount": "5.74",
  "status": "APPROVED",
  "qr_base64": null,
  "expires_at": "2026-11-16T11:41:09.149022Z",
  "suscripcion_activada": true
}
```

### `POST /api/pagos/chas/webhook`
**Headers:**
```text
api-key: <CHAS_WEBHOOK_KEY>
Content-Type: application/json
```
**Body:**
```json
{
  "orderId": "local-fixture-c3ab0040-df95-45f8-b2e9-902e3316df69"
}
```
*Responde `202 Accepted`. No confía ciegamente en el payload del webhook: registra `notified_at` y delega la confirmación oficial a una consulta autorizada a `/status`.*

---

## 3. Máquina de Estados y Conciliación Automática

| Estado | Significado y Comportamiento |
| --- | --- |
| `CREATING` | Transacción inicializada en BD local; en espera de respuesta de etikos `/request`. |
| `PENDING` | Orden emitida con QR activo. Si el QR vence, aún se permite conciliar si el pago fue emitido a tiempo. |
| `UNKNOWN` | Fallo de red durante la creación. **No se genera otro QR**: se debe conciliar con etikos usando la referencia interna. |
| `APPROVED` | Pago confirmado con etikos. Se activa la suscripción del negocio en PostgreSQL. |
| `REJECTED` | Pago denegado por la entidad bancaria o vencimiento sin cobro. |
| `REFUNDED` | Pago reversado. Se registra la novedad contable sin retirar automáticamente la suscripción para auditoría. |

### Worker en segundo plano (`chas_reconciliation_worker`)
- Se ejecuta cada **15 segundos** de forma continua.
- Barre órdenes en `PENDING` cuyo `next_check_at <= NOW()`.
- Implementa un reclamo preventivo de **30 segundos** por intento para evitar colisiones entre el webhook, el polling del frontend y el worker.

---

## 4. Base de Datos y Variables de Entorno

### Migración 120 (`database/migrations/120_chas_subscription_payments.sql`)
Crea las tablas:
- `pagos_chas`: Referencia UUID, orden externa (`order_id`), estado, QR en Base64, fechas de vencimiento y próximo chequeo (`next_check_at`).
- `solicitudes_pago_chas`: Garantiza idempotencia asociando la clave de checkout del cliente (`request_id`) a la referencia activa.

### Variables en `staging.env` / Producción
```ini
CHAS_CHECKOUT_ENABLED=0   # Usar 1 en el entorno de pruebas para ejercitar el sandbox; dejar producción en 0
CHAS_BASE_URL=https://pruebas.chas.com.ec/qr
CHAS_USERNAME=            # Usuario entregado por etikos
CHAS_PASSWORD=            # Clave entregada por etikos
CHAS_API_KEY=             # API Key entregada por etikos
CHAS_API_SECRET=          # API Secret entregado por etikos
CHAS_SALE_POINT_ID=       # ID de punto de venta asignado
CHAS_SERVICE_ID=          # ID de servicio asignado
CHAS_WEBHOOK_KEY=         # Secreto compartido para validar el header api-key del webhook
```

---

## 5. Flujo Visual del Comercio (Interfaz Rediseñada)

La interfaz web fue rediseñada para adaptarse a la identidad visual de Tienda Bolsillo (paleta neutra con acentos rojos institucionales, tarjetas de planes independientes y separación del flujo de cobro).

### 1. Planes y Precios
Las tarjetas presentan los precios base (+ IVA) con sus respectivas insignias promocionales y el botón principal rojo «Seleccionar plan».

![Planes y precios](capturas/chas/rediseno/planes-escritorio.png)

### 2. Selección del Método de Pago
Al elegir un plan, el comercio visualiza el resumen con el total calculado con IVA ($5.74) y las opciones disponibles, destacando **Pagar con QR CHAS** en rojo y acciones secundarias neutras.

![Selección de método de pago](capturas/chas/rediseno/metodo-de-pago.png)

### 3. QR Dinámico en Escritorio
Presenta el resumen del importe, la referencia interna y el código QR dinámico listo para ser escaneado con la app bancaria, junto al temporizador de expiración (15 minutos) y el botón de consulta.

![QR CHAS en escritorio](capturas/chas/rediseno/pago-escritorio.png)

### 4. QR Dinámico en Vista Móvil (Responsive)
Diseño a una sola columna optimizado para pantallas de 360–390 px sin desbordamiento horizontal.

![QR CHAS en móvil](capturas/chas/rediseno/pago-movil.png)

### 5. Pago Confirmado en Web
Al detectar la aprobación (vía webhook o botón de consulta), el sistema muestra el aviso verde de confirmación y activa la suscripción del negocio inmediatamente en PostgreSQL.

![Pago confirmado](capturas/chas/rediseno/pago-confirmado.png)

### 6. Comprobante de Transferencia en App Bancaria
Evidencia del débito exitoso por USD 5,74 procesado en la app bancaria móvil conectada a la Red CHAS de pruebas.

![Transferencia bancaria exitosa](capturas/chas/rediseno/transferencia-bancaria-exitosa.jpg)

### 7. Suscripción Activa en el Panel del Comercio
El panel de suscripciones de Tienda Bolsillo refleja de inmediato el plan activo (Premium Mensual) y su vigencia correspondiente.

![Suscripción activa](capturas/chas/rediseno/suscripcion-activa.png)

---

## 6. Procedimiento de Puesta en Marcha

1. **Aplicar la migración 120** en la base de datos PostgreSQL de destino (`database/migrations/120_chas_subscription_payments.sql`).
2. **Configurar las variables de entorno** en el servidor de backend y mantener `CHAS_CHECKOUT_ENABLED=0` mientras se realizan las pruebas de homologación.
3. **Proveer a etikos la URL de Webhook pública** (`https://<dominio>/api/pagos/chas/webhook`) con la cabecera acordada.
4. **Ejecutar una prueba completa en Sandbox**: autenticación, generación de QR, escaneo desde la app bancaria de prueba y verificación de cobro.
5. **Activar en producción**: configurar `CHAS_CHECKOUT_ENABLED=1` en el backend y compilar el frontend con `NEXT_PUBLIC_CHAS_CHECKOUT_ENABLED=1`.

### Estado de la validación

| Entorno | Resultado |
| --- | --- |
| Local con CHAS simulado | La web mostró el QR; FastAPI y PostgreSQL registraron el intento y, tras simular la aprobación, se leyó el plan activo en la base. |
| Sandbox de Etiko’s | **Validado de punta a punta.** Con las credenciales oficiales de pruebas (`CHAS`), `POST /token` emitió el JWT mediante cabeceras. Se generó el QR dinámico por USD 5,74, el usuario ejecutó el pago desde la app bancaria móvil de prueba (transferencia exitosa), y el backend verificó la aprobación activando la suscripción `Premium Mensual` en PostgreSQL. |
| Producción | Pendiente de homologación de webhook en URL pública y despliegue final. |
