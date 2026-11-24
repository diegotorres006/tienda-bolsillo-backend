# Estado de Integración: API de Tarjetas de Crédito y Débito (Issue #31)

**Fecha:** 23 de noviembre de 2026  
**Responsable:** Juan Diego  
**Módulo:** Pagos y Suscripciones (`tdservice` / `tiendabolsillo-web`)

---

## 1. Resumen Ejecutivo
Se implementó la arquitectura completa para el cobro con tarjetas de crédito y débito tanto en backend como en frontend (`rama-pasantes`), cumpliendo con los estándares de seguridad **PCI-DSS** (sin persistencia de PAN completo ni CVV) y la vinculación automática con la activación de suscripciones y notificaciones por correo.

Actualmente, el flujo se encuentra operando sobre un **adaptador Sandbox desacoplado**. Para la salida a producción y pruebas con transacciones reales, se requiere la definición del contrato comercial con la pasarela adquirente y sus credenciales de integración.

---

## 2. Lo que ya está desarrollado y probado (100%)

### Backend (`tdservice`)
- **Modelos y Base de Datos:**
  - Migración `123_card_subscription_payments.sql` aplicada.
  - Tabla `pagos_tarjeta` y `solicitudes_pago_tarjeta` con llaves de idempotencia (`checkout_key`).
- **Seguridad y Validación:**
  - Validación local mediante algoritmo de **Luhn**.
  - Detección automática de franquicia (Visa, MasterCard, Amex, Diners, Discover).
  - Almacenamiento seguro únicamente de los últimos 4 dígitos y código de autorización.
- **Endpoints Expuestos (`/api/pagos/tarjeta`):**
  - `POST /checkout`: Generación o recuperación idempotente de sesión de cobro por local y plan.
  - `POST /process`: Procesamiento del cargo y activación inmediata de suscripción (`confirm_local_payment`).
  - `POST /verify`: Consulta de estado de transacción.
  - `POST /webhook`: Receptor asíncrono con firma HMAC.
- **Notificaciones y CPanel:**
  - Despacho automático de correo de confirmación de pago (`business_email_outbox`).
  - Trazabilidad en historial contable con identificadores `CARD-<uuid>`.

### Frontend (`tiendabolsillo-web`)
- Opción *"Pagar con tarjeta de débito o crédito"* incorporada en la vista de checkout.
- Formulario seguro con validación de expiración, CVV y formato de tarjeta.
- Redirección y activación reactiva con feedback al usuario.
- **Batería de pruebas:** 234 pruebas unitarias/e2e aprobadas, compilación estática Next.js exitosa.

---

## 3. Dificultad Técnica / Punto Pendiente

En la pregunta sobre *«cuál es la pasarela de pagos»* y el bloqueo en la verificación con transacciones reales:

1. **Ausencia de Proveedor Adquirente Definido:**
   - Como estipula el **Issue #31** (*"Pendiente de definición: Seleccionar o confirmar el proveedor y su contrato, documentación, costos y credenciales de sandbox"*), el sistema no puede enviar cobros a una cuenta bancaria directa sin un contrato de pasarela adquirente intermediaria (ej. **Datafast / Dataweb**, **Kushki**, **Payphone Developer** o **Placetopay**).
2. **Requerimiento de Credenciales Comerciales:**
   - Para que el método `/process` o `/verify` consulte el estado real con el banco emisor y se acredite en la cuenta de Tienda Bolsillo, necesitamos inyectar en las variables de entorno del servidor:
     - `CARD_GATEWAY_URL` (Endpoint del procesador)
     - `CARD_GATEWAY_MERCHANT_ID` (Código de comercio asignado)
     - `CARD_GATEWAY_API_KEY` / `API_SECRET`
     - Llave secreta para validación de Webhooks / 3D Secure.

---

## 4. Próximo Paso Inmediato

Una vez que administración confirme cuál de las pasarelas (Datafast, Kushki, Payphone o Placetopay) fue contratada y nos facilite las credenciales de sandbox/producción:
1. Conectamos el cliente HTTP final al adaptador ya estructurado en `tarjeta_service.py`.
2. Ejecutamos la prueba de transacción real con tarjeta de prueba y confirmamos el depósito y correo respectivo.
