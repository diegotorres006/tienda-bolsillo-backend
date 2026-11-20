# Informe técnico de cambios y validación

- **Producto:** Tienda Bolsillo.
- **Fecha:** 19 de noviembre de 2026, Ecuador (America/Guayaquil).
- **Rama de trabajo:** `rama-pasantes` en backend y frontend.
- **Resultado de salida:** no autorizar todavía el paso a producción.

## 1. Cambios del día

| Área | Cambio | Estado al cierre |
|---|---|---|
| Formulario y pago web | Las tarjetas se muestran en orden Anual → Semestral → Mensual. Los métodos usan acciones breves; la transferencia informa que no se debe transferir mientras no se puedan adjuntar comprobantes. Elegir plan abre la pantalla de pago, sin iniciar un cargo. | Cambios locales del frontend; no publicados. |
| Acceso desde el correo de aprobación | El aviso pide iniciar sesión si no hay sesión activa. La web solo guarda la sesión si el servidor confirma que el aviso pertenece a esa cuenta. Tras validar el aviso, abre Planes y precios sin pedir que se vuelva a abrir el correo. | Probado en staging local; disponible como cambio local del frontend. |
| Notificaciones (#28) | Se conserva el historial de cada emisión del código de verificación (OTP), incluso después de regenerarlo o completar el registro. La emisión se reclama antes del despacho para no repetirlo; un resultado tardío no cambia el estado del código nuevo. No se persisten códigos, retos ni contraseñas en claro en el historial. | Commit local `da6d3dc`, fuera de `rama-pasantes`. La revisión pide una corrección y aún no hay un plan vinculado que permita aplicarla. No cambia la regla de cuándo se avisa que una cuenta está activa. |
| Suscripciones (#29) | Un solo generador de correos de vencimiento; se conservan avisos internos y push. Se descartan avisos cancelados y filas heredadas que no pueden verificarse, sin borrar su historial. PostgreSQL admite el umbral de 7 días sin invalidar avisos históricos. | Commits locales `bf26b4d` y `ff17dfb` en `rama-pasantes`; pendiente de revisión e integración. |
| CPanel (#10) | Se verificó el estado del rediseño existente. No se modificó su código en este cierre. | El tablero ya lo mostraba en **Done**. |

**Última consulta del tablero:** #10 **Done**, #28 **In Progress**, #29 **Code Review**. El estado de una tarjeta no implica que su código esté desplegado.

## 2. Pruebas y evidencia

| Comprobación | Resultado | Alcance |
|---|---|---|
| Staging local aislado | Flujo integrado aprobado | Frontend, API y PostgreSQL 17: registro con OTP, historial persistente, aprobación, aviso capturado, inicio de sesión desde el enlace, selección de plan y pantalla de pago. |
| Proceso de recordatorios en staging | Aprobado | Dos ejecuciones, un aviso de 10 días en el receptor simulado, persistencia del umbral de 7 días y cancelación antes del despacho sin envío. |
| Suite de backend para #28/#29 | 63 pruebas aprobadas, más 4 comprobaciones independientes | Validación local con PostgreSQL/SQLite descartables y transportes simulados. Las migraciones 125 y 126 se aplicaron dos veces en pruebas. |
| Última regresión de backend en `rama-pasantes` | 50 pruebas aprobadas: 17 unitarias y 33 con PostgreSQL descartable | Incluye plantillas originales, umbrales, cancelación, concurrencia y regresión de pagos. Una comprobación HTTP adicional confirmó que un aviso heredado recibe 409 sin cambiar su estado y que un aviso apto para reenvío conserva el 204 y registra el intento. |
| Última regresión de frontend y TypeScript | 256 aprobadas, 1 prueba de punta a punta omitida en la suite ordinaria; TypeScript sin errores con comprobación estricta de elementos sin uso | La prueba omitida no recibió `E2E_API_URL` en esa ejecución. El recorrido integrado se había ejecutado por separado en staging local. |

El receptor de correo fue local y simulado. No se contactó una pasarela de pago ni se verificó la entrega a un buzón real. No hubo despliegue, publicación, push ni envío real.

## 3. Revisión de código

- No se encontró código muerto nuevo en los cambios revisados de backend o frontend.
- Se conservaron los [mensajes originales de renovación](../../src/backend/tdservice/src/tdservice/app/services/business_registration_email.py) de 10, 5 y 1 día. El generador completa las plantillas faltantes sin sobrescribir esos textos. El mensaje de 5 días sigue disponible para avisos históricos; el calendario de envíos sigue en 10, 7, 3 y 1 días.
- El [reintento administrativo](../../src/backend/tdservice/src/tdservice/app/api/v1/email_notices.py) rechaza con HTTP 409 los recordatorios heredados cuyo vencimiento no se puede verificar, sin reencolarlos ni alterar su historial. El despachador usa la misma comprobación.
- Se retiró el parámetro sin uso `providerId` de `checkoutData` (`src/storefront/features/payments/model.ts` en el frontend). No cambió el aislamiento del almacenamiento por proveedor.
- En el frontend, si falla la consulta de la suscripción asociada al aviso, el flujo puede mostrar datos anteriores sin avisar. Es un comportamiento previo; no se modificó durante la revisión.

## 4. Antes de producción

1. Resolver y validar la corrección pendiente del #28; confirmar con el Product Owner la regla del aviso de cuenta activa.
2. Completar la revisión del #29, integrarlo junto con el frontend compatible y verificar el artefacto exacto que se publicará.
3. Confirmar que la [migración 122](../../database/migrations/122_subscription_email_reminders.sql) esté aplicada. Si la entrega incluye #28, aplicar la 125. Aplicar la [migración 126](../../database/migrations/126_subscription_reminder_threshold_7.sql) antes de habilitar el proceso de recordatorios.
4. Coordinar la activación para que no coincidan procesos nuevos y antiguos contra la misma cola. Mantener detenido el despacho hasta verificar el frontend compatible y el resultado de las migraciones.

## 5. Documentos de referencia

- [Validación de correos de cuenta y registro](../validacion-correos-2026-11-17/README.md)
- [Validación de recordatorios de suscripción](../validacion-recordatorios-2026-11-17/README.md)
- En el repositorio frontend: `docs/suscripciones/guia-pago-web-chas.md`, `docs/suscripciones/verificacion-formulario-suscripciones.md` y `docs/ingenieria/implementacion.md`.

## 6. Organización de documentación

- Se trasladaron físicamente 27 archivos de `docs` del frontend a seis áreas temáticas y 10 archivos de `documentacion` del backend a sus áreas correspondientes. Se ajustaron las referencias relativas y se conservaron los 11 PDF y DOCX trasladados sin cambios de contenido.
- Se mantuvieron las rutas de carpetas de evidencias que usan los scripts. La guía PDF de publicación del frontend conserva su ruta histórica.
- La verificación independiente del código registró 256 pruebas aprobadas y 1 omitida en el frontend, con TypeScript estricto sin diagnósticos. El #29 pasó 17 pruebas unitarias y 16 de integración en PostgreSQL descartable, sin correo ni pagos reales. No se hizo push.

## 7. Auditoría de producción en curso

**Dictamen vigente: NO LISTO PARA PRODUCCIÓN.** Estas comprobaciones posteriores amplían la validación local; no equivalen a probar el despliegue.

| Área | Cambio y resultado |
|---|---|
| Arranque y tarjetas | Se retiró la credencial fija del inicializador. El administrador de prueba solo se crea por configuración explícita en local. La web no solicita datos de tarjeta sin confirmación del simulador por el backend. Ninguna de estas pruebas hizo un cobro. |
| CPanel | La pantalla inicia sin sesión si no puede leer el almacenamiento. El filtro «Solo Pendientes» descarta resultados y errores de consultas anteriores. Se quitó un carrusel sin referencias y el CRM simulado sin consumidores; las operaciones activas siguen usando la API. |
| DEUNA | La confirmación valida referencia, moneda e importe en los campos que devuelve el proveedor. El contrato se probó con un proveedor simulado; persiste un riesgo de bloqueo durante la conciliación. |
| PostgreSQL 17 | Se reaplicaron 122 y 126 dos veces en una base descartable. El umbral de 7 días funciona y los avisos históricos se conservan. 33 pruebas de integración aprobaron. El runner actualizado se reprodujo con 28 pruebas aprobadas de esa cobertura y eliminó solo su clon. |
| Frontend | 261 pruebas aprobadas, 0 fallidas y 1 E2E omitida; TypeScript estricto y compilación web de 21 páginas, sin credenciales ni tráfico externo. La compilación se hizo con Next.js 14, [fuera de soporte](https://nextjs.org/support-policy). |

No habilitar producción hasta verificar el esquema antes de arrancar los recordatorios, ensayar la reversión del despliegue, resolver el #28 y la concurrencia de DEUNA, actualizar Next.js y validar Flutter. La credencial previa sigue en el historial: su comprobación y rotación corresponden al operador autorizado. No se verificaron cobros, correo real ni infraestructura productiva.
