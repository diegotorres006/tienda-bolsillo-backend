# Guía operativa: Suscripciones web con QR CHAS

CHAS es una opción de cobro por QR dinámico para las suscripciones de comercios en la web de Tienda Bolsillo. Al habilitar CHAS, el comercio selecciona su plan y accede a una pantalla dedicada donde puede elegir **Pagar con QR CHAS** o continuar con el método habitual. La app móvil nativa y los pedidos de clientes finales quedan fuera de esta integración.

**Estado de entrega:** el checkout y la conciliación por consulta se validaron en el sandbox de Etiko’s. Falta verificar la entrega del webhook del proveedor en un entorno público de pruebas antes de habilitar cobros en producción.

---

## 1. Arquitectura y Endpoints

La integración usa [Chas — Red de pagos de Etiko’s](https://www.chas.com.ec/etikos/) para cobrar suscripciones web mediante QR dinámico. El frontend se comunica con el backend de Tienda Bolsillo; solo el backend contacta al proveedor.

### Endpoints locales (`/api/pagos/chas`)

| Método | Endpoint | Descripción |
| --- | --- | --- |
| `GET` | `/api/pagos/chas/disponible` | Indica si los cobros están habilitados y la configuración local está presente. Un resultado positivo no prueba la autenticación con CHAS. |
| `POST` | `/api/pagos/chas/checkout` | Crea o recupera la orden del local. Registra el intento en PostgreSQL y devuelve el QR dinámico de Etiko’s cuando está disponible. |
| `POST` | `/api/pagos/chas/verify` | Verifica los permisos sobre el local y concilia el pago. La web usa esta ruta para la consulta periódica y para el botón de consulta. |
| `POST` | `/api/pagos/chas/webhook` | Recibe eventos de Etiko’s, valida la cabecera `api-key` y marca la orden para verificación. |

### Endpoints de la API de Red CHAS (v1.0)

| Endpoint | Uso |
| --- | --- |
| `POST /token` | Autenticación con `username` y `password` en las cabeceras HTTP y un cuerpo JSON vacío (`{}`) para obtener JWT. |
| `POST /request` | Solicitud de orden dinámica (`type: "dynamic"`, `mode: "qr"`, `expirationTime: 900`). Devuelve QR Base64. |
| `POST /status` | Consulta el estado de la orden. El backend normaliza `REFUND` como `REFUNDED`. Para aprobar comprueba que coincidan la orden, la referencia interna y el monto. |

`/request` y `/status` usan el JWT, `api-key` y `api-secret`. El usuario y la contraseña técnicos se envían solo a `/token`.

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
| `PENDING` | Orden emitida, aún sin confirmación. Si vence el QR, se oculta y la orden sigue pendiente hasta consultar su resultado; el vencimiento por sí solo no descarta un pago. |
| `UNKNOWN` | Fallo de red durante la creación. **No se genera otro QR**: se debe conciliar con etikos usando la referencia interna. |
| `APPROVED` | Pago confirmado con etikos. Se activa la suscripción del negocio en PostgreSQL. |
| `REJECTED` | CHAS confirmó el rechazo. |
| `REFUNDED` | Pago reversado. Se registra la novedad contable sin retirar automáticamente la suscripción para auditoría. |

### Worker en segundo plano (`chas_reconciliation_worker`)
- Con los procesos en segundo plano habilitados, el worker revisa cada **15 segundos** las órdenes elegibles cuyo `next_check_at` ya pasó. También revisa órdenes aprobadas cuando reciben una notificación.
- El worker programa la siguiente consulta antes de llamar a Etiko’s. El endpoint autenticado `/verify` fuerza una consulta sin esperar esa programación; lo usan tanto el botón manual como la consulta periódica de la web. Antes de producción, verifica concurrencia y límites del proveedor con ambos canales activos.
- El simulador y el sandbox deben usar bases separadas. En una prueba, el worker del simulador tomó órdenes del sandbox cuando ambos compartían PostgreSQL; al detener el simulador, la misma orden se concilió sin otro cobro.

---

## 4. Base de Datos y Variables de Entorno

### Migración 120 (`database/migrations/120_chas_subscription_payments.sql`)
Crea las tablas:
- `pagos_chas`: Referencia UUID, orden externa (`order_id`), estado, QR en Base64, fechas de vencimiento y próximo chequeo (`next_check_at`).
- `solicitudes_pago_chas`: Garantiza idempotencia asociando la clave de checkout del cliente (`request_id`) a la referencia activa.

### Variables del backend

Usa `src/backend/tdservice/staging.example.env` como plantilla. Este ejemplo es **solo para sandbox**:

```ini
CHAS_CHECKOUT_ENABLED=0
CHAS_BASE_URL=https://pruebas.chas.com.ec/qr
CHAS_USERNAME=
CHAS_PASSWORD=
CHAS_API_KEY=
CHAS_API_SECRET=
CHAS_SALE_POINT_ID=
CHAS_SERVICE_ID=
CHAS_WEBHOOK_KEY=
```

Completa los valores en el servidor o gestor de secretos, nunca en Git ni en variables públicas del frontend. `CHAS_SALE_POINT_ID` y `CHAS_SERVICE_ID` son los identificadores del comercio asignados para ese entorno. `CHAS_WEBHOOK_KEY` es un secreto acordado para la notificación y no debe reutilizar el secreto de la API. Habilita `CHAS_CHECKOUT_ENABLED=1` solo en el entorno que estés validando. Para producción, usa la URL, los identificadores y las credenciales que Etiko’s confirme para producción.

---

## 5. Evidencia de una sola orden

**Sandbox de Etiko’s · 17 de noviembre de 2026 · Premium mensual · USD 5,74 con IVA.**

La base de pruebas partió sin órdenes. La referencia interna del checkout fue `f5959601…`. El comprobante de la app y la confirmación de Etiko’s coinciden en monto y hora: **11:19:06 de Ecuador**. La web recibió el resultado por consulta y mostró la confirmación. PostgreSQL registró **una sola orden**, con pago e historial en `APPROVED` y Premium mensual en `ACTIVA` hasta el **17/03/2027**.

1. Selección de Premium mensual y del método CHAS.

   ![Selección de Premium mensual y opción Pagar con QR CHAS](../capturas/chas/validacion-una-orden-2026-11-17/01-seleccion-del-metodo.jpg)

2. QR dinámico de la misma orden, capturado antes del pago. La orden ya se aprobó; no uses la captura para pagar.

   ![QR CHAS de sandbox por USD 5,74, antes de pagar](../capturas/chas/validacion-una-orden-2026-11-17/02-qr-chas.jpg)

3. Comprobante de la transferencia en la app de pruebas.

   ![Transferencia de prueba exitosa por USD 5,74](../capturas/chas/validacion-una-orden-2026-11-17/03-comprobante-app.png)

4. Confirmación del mismo pago en el checkout.

   ![Pago confirmado en la web por USD 5,74](../capturas/chas/validacion-una-orden-2026-11-17/04-pago-confirmado.jpg)

5. Premium mensual activo en Suscripciones.

   ![Premium mensual activo hasta el 17 de marzo de 2027](../capturas/chas/validacion-una-orden-2026-11-17/05-suscripcion-activa.jpg)

Esta prueba no demuestra la entrega del webhook.

### Incidencias observadas antes de la validación

| Incidencia | Resultado y acción |
| --- | --- |
| HTTP `401` al autenticar | Enviar el usuario y la contraseña en el cuerpo JSON falló. En las cabeceras de `/token` con cuerpo `{}` se obtuvo el JWT. |
| Código `-1` al escanear un QR vigente | La app de pruebas no pudo consultar la orden en la institución propietaria. Etiko’s pidió repetir la validación y un pago posterior se aprobó; el proveedor no confirmó la causa del error inicial. |
| Orden aprobada en Etiko’s y pendiente localmente | El simulador y el sandbox compartían la base de pruebas. Después de detener el simulador, se concilió la orden original sin volver a pagar. La validación documentada arriba usó una base separada. |

---

## 6. Procedimiento de Puesta en Marcha

1. **Preparar el ambiente de pruebas.** Aplica `database/migrations/120_chas_subscription_payments.sql` a la base de destino y separa esa base de la del simulador. Mantén desactivados los cobros en producción durante la homologación.
2. **Registrar un webhook HTTPS de pruebas.** Entrega a Etiko’s la URL pública `https://<dominio-de-pruebas>/api/pagos/chas/webhook` y acuerda la cabecera `api-key` por un canal seguro. Deja activos los procesos de conciliación.
3. **Probar la notificación real.** Genera y paga una orden de sandbox, sin pulsar **Consultar estado del pago**. Comprueba la recepción del aviso en el backend y que, tras consultar `/status`, la orden y el historial pasan a `APPROVED` y la suscripción se activa una sola vez. La consulta periódica de la web también puede conciliar: verifica la recepción del webhook por separado.
4. **Preparar y habilitar producción solo tras la validación.** Configura la migración, las credenciales e identificadores de producción, el webhook registrado y los IDs Premium de la base de destino. Después de aprobar el despliegue, activa `CHAS_CHECKOUT_ENABLED=1` en el backend y compila el frontend de destino con `NEXT_PUBLIC_CHAS_CHECKOUT_ENABLED=1`.
5. **Pausar cobros nuevos si hay una incidencia.** Desactiva ambos indicadores. Conserva la migración, el webhook y los procesos de conciliación mientras existan órdenes pendientes.

### Estado de la validación

| Entorno | Resultado |
| --- | --- |
| Local con CHAS simulado | La web mostró el QR; FastAPI y PostgreSQL registraron el intento y, tras simular la aprobación, se leyó el plan activo en la base. |
| Sandbox de Etiko’s — 17/11/2026 | Se repitió la prueba con una base aislada: una orden mensual por USD 5,74, aprobada en Etiko’s, confirmada en la web y con Premium activo en PostgreSQL. Véase la evidencia de la sección 5. |
| Webhook público | Pendiente de verificar una entrega real de Etiko’s y su conciliación sin depender del navegador. |
| Producción | No habilitada en estas pruebas. Requiere homologación del webhook, configuración propia y aprobación del despliegue. |
