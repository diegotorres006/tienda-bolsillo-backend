# Flujo DEUNA para planes y suscripciones

Fecha de auditoría e implementación: 18 de noviembre de 2026.

## Resultado

Se endureció el flujo DEUNA existente sin sustituir su contrato V1 por rutas inventadas. El backend crea y persiste una referencia antes de contactar a la pasarela, la vincula con la suscripción, el local, el proveedor/usuario y el plan, y conserva una bitácora conciliable. La activación o renovación solo ocurre después de una consulta servidor-a-servidor a DEUNA; ni el frontend ni el cuerpo del webhook pueden activar un plan.

## Contrato auditado

La integración encontrada usa `POST /v1/payment/request` y `POST /v1/payment/info`, autenticación `x-api-key` + `x-api-secret`, CAJA (`pointOfSale`) y `internalTransactionReference`. La documentación oficial vigente confirma las credenciales de DEUNA/Banco Pichincha, pero marca el flujo V1 como legado para integraciones nuevas. La API pública vigente usa órdenes/Purchase V2 y la entrega de webhooks se configura por comercio y ambiente.

Por esa diferencia no se migró silenciosamente a V2. Hacerlo exige credenciales sandbox, contrato del comercio, URLs de retorno, método de pago habilitado y certificación de DEUNA.

Fuentes oficiales revisadas:

- https://docs.deuna.com/docs/deuna-app-wallet-configuration/
- https://docs.deuna.com/developer-tools/webhooks/
- https://docs.deuna.com/api/
- https://docs.deuna.com/docs/direct-api-payment-link/

## Cambios de backend

- `POST /api/pagos/checkout` acepta `request_id` UUID estable. Primero registra el intento como `CREATING`; después llama a DEUNA. Un timeout queda como `UNKNOWN` y se recupera sin crear otro cobro.
- Existe un único intento abierto (`CREATING`, `UNKNOWN` o `PENDING`) por suscripción/local. Reintentos con la misma clave o una nueva clave recuperan el intento abierto.
- `POST /api/pagos/verify` consulta directamente a DEUNA, normaliza estados y usa bloqueo de fila para impedir doble activación/bono.
- `POST /api/pagos/webhook` lee el cuerpo sin modificar, exige `X-Signature`, valida HMAC-SHA256/Base64 y registra solo el hash. El evento dispara una consulta autoritativa a DEUNA; el estado enviado por el webhook no activa nada.
- Un worker concilia intentos abiertos. Si DEUNA no responde, reprograma el intento sin generar otro cargo.
- Antes de aprobar se comparan referencia, moneda y monto cuando el contrato los devuelve. Una discrepancia bloquea la activación.
- Los enlaces se restringen a esquemas/hosts DEUNA y el cliente HTTP ignora proxies heredados del ambiente (`trust_env=False`).
- El historial administrativo incorpora local, plan, pasarela, estado interno y estado original del proveedor.

## Estados

| Estado interno | Ejemplos del proveedor | Efecto |
| --- | --- | --- |
| `PENDING` | pending, processing, authorized | No activa; continúa conciliación. |
| `APPROVED` | approved, processed, captured, succeeded | Activa/renueva una sola vez. |
| `REJECTED` | rejected, denied, declined, failed | No activa; cierra el intento. |
| `CANCELLED` | cancelled, canceled, voided, reversed, refunded | No activa; cierra el intento. |
| `EXPIRED` | expired | No activa; cierra el intento. |
| `UNKNOWN` | respuesta no reconocida o creación incierta | No activa ni crea otro cobro; requiere conciliación. |

`AUTHORIZED` se conserva como pendiente: autorización no equivale a captura.

## Persistencia PostgreSQL

La migración `124_deuna_subscription_payments.sql` crea:

- `pagos_deuna`: referencia, vínculo a historial/suscripción, referencia y estado del proveedor, expiración y agenda de conciliación.
- `solicitudes_pago_deuna`: idempotencia de checkout por UUID.
- `eventos_pago_deuna`: origen, estados, hash SHA-256 y evidencia de firma verificada, sin guardar secretos ni el payload completo.
- Índice único parcial para impedir más de un intento abierto por suscripción.

También migra intentos DEUNA históricos, excluyendo CHAS y tarjeta. Si detecta varios intentos abiertos para una suscripción, aborta para exigir conciliación manual en lugar de escoger uno arbitrariamente.

## Cambios web y CPanel

- La web genera y conserva una clave idempotente por proveedor/local/plan.
- El checkout guarda `local_id` explícito; ya no confunde el identificador del local con el del proveedor.
- La vista admite `CREATING`/`UNKNOWN` aunque todavía no exista enlace, continúa consultando y nunca muestra activación basada en almacenamiento local.
- Se aceptan únicamente enlaces `deuna:`, `deuna.ec`, `deunaapp.com` y `deuna.io` sobre HTTPS.
- CPanel muestra negocio, local, plan, pasarela, referencia, monto y estado conciliado/proveedor.

## Pruebas ejecutadas

- Frontend focalizado: 17/17 pruebas aprobadas. Incluye URL segura, request UUID, persistencia tras recarga, no duplicación, estados no aprobados y activación solo tras confirmación backend.
- Archivos Python modificados: compilación sintáctica aprobada.
- `git diff --check` del backend: aprobado.
- Escaneo del diff: no se añadieron credenciales ni valores secretos.

## Resultados fallidos y limitaciones reales

No se ejecutó un cobro, ni siquiera sandbox, porque el ambiente no contiene credenciales DEUNA autorizadas. Tampoco se simuló como si fuera una prueba real.

La suite integral de ambos repositorios ya estaba bloqueada antes de este cambio por marcadores de conflicto versionados en módulos de identidad/registro. Backend: `identity_updates.py`, `identity_update.py` e `identity_update_service.py`. Frontend: `domain/types.ts`, `identity/views.ts` y `registration/service.ts`. Los archivos DEUNA modificados sí compilan y la suite focalizada web sí pasa.

No se pudo instalar el entorno Python faltante: el contenedor no tenía SQLAlchemy/FastAPI instalados y la red restringida impidió descargar `uvloop`. Por ello la integración PostgreSQL actualizada queda preparada, pero su ejecución real está pendiente en un ambiente con dependencias y PostgreSQL local.

No se creó Pull Request: no hay acceso autenticado al proveedor Git remoto desde este entorno. Los cambios están separados en los dos repositorios para revisión y PR.

## Pendiente antes de producción

1. Resolver los conflictos versionados y recuperar las suites integrales verdes.
2. Recibir credenciales sandbox autorizadas, CAJA y URL base exacta del comercio.
3. Confirmar con DEUNA el contrato V1 real de respuesta: nombres y obligatoriedad de referencia, monto, moneda, expiración y referencia del proveedor.
4. Confirmar el input exacto firmado, derivación/rotación del secreto, eventos suscritos, payload, orden y política de reintentos del webhook. `DEUNA_WEBHOOK_SECRET` no debe asumir que es igual a `DEUNA_API_SECRET`.
5. Aplicar la migración 124 en una copia de PostgreSQL y demostrar INSERT, lectura, transición, relectura tras reinicio e idempotencia concurrente.
6. Ejecutar en sandbox: pendiente, aprobado, rechazado, cancelado, expirado, timeout después de creación, webhook duplicado/fuera de orden y monto/referencia incorrectos.
7. Configurar un endpoint HTTPS de webhook por ambiente y verificar la firma con muestras entregadas por DEUNA.
8. Decidir con el proveedor si se certifica el contrato legado o se migra a Orders/Payment Link V2.
9. Crear PRs vinculados (backend y frontend), revisión independiente y aprobación. Solo después solicitar credenciales de producción y completar certificación; nunca reutilizar las de sandbox.
