# Recordatorios de vencimiento de tienda bolsillo

**Implementación:** issue 29, 17/11/2026.

**Rama de trabajo:** `rama-pasantes`.

**Edición PDF:** 19/11/2026. Este informe reproduce la implementación y las evidencias históricas registradas; la conversión no implica una nueva ejecución de pruebas ni un despliegue.

## Commits registrados

| Repositorio | Commit | Contenido |
|---|---|---|
| Backend | [0b6c63b](https://github.com/Pasante1177/tienda-bolsillo-backend/commit/0b6c63b) | Recordatorios y persistencia |
| Frontend | [1c58ba1](https://github.com/PasanteUno/tiendabolsillo-frontend/commit/1c58ba1) | Abrir la suscripción del local indicado |
| Frontend | [f5023f2](https://github.com/PasanteUno/tiendabolsillo-frontend/commit/f5023f2) | Integración con las mejoras recientes de pagos |
| Backend | [358664f](https://github.com/Pasante1177/tienda-bolsillo-backend/commit/358664f) | Evidencias verificadas tras la integración |

Estos son los commits indicados en el registro de la implementación. La incorporación posterior de reglas de trabajo al main del frontend es una tarea separada.

## Alcance confirmado

El usuario confirmó **ambos**: período de prueba y suscripción pagada. Los correos se generan exclusivamente a **10, 7, 3 y 1 días calendario** de la fecha real `suscripciones.fecha_vencimiento`, en `America/Guayaquil`. Las fechas sin zona de la base existente se interpretan como hora local de Ecuador. No se conceden días de prueba, no se recalcula un bono de 45 días y no se cambian vencimientos.

Se reutiliza `subscription_reminders_worker`: primera revisión a los 12 segundos y luego cada hora. La cola de correo existente procesa los pendientes. No hay un scheduler nuevo ni avisos adicionales por correo de 5, 2, 0 días o vencidos. Los umbrales del aviso interno existente también se ajustaron a 10, 7, 3 y 1; su aviso de vencimiento ya existente se conserva. Las plantillas históricas usadas en simulaciones anteriores no implican programación de envíos.

## Comportamiento

- El destinatario es el titular del negocio, con correo verificado, negocio/local y cuenta activos. Se comprueba la relación entre suscripción, proveedor y local.
- Cada mensaje muestra negocio, local, período, fecha y hora de vencimiento, zona horaria y botón para suscribirse o renovar. Conserva el logo y el botón centrados.
- El enlace protegido exige la cuenta destinataria, conserva su expiración y abre la suscripción del local correspondiente. Actualizar estado y comenzar la renovación conservan ese local; una respuesta tardía con la matriz no reemplaza la selección.
- La cola guarda suscripción, local, vencimiento, umbral, período, estado e intentos. La restricción única impide duplicar el mismo aviso incluso con procesos concurrentes o reinicios.
- Antes de enviar o reintentar se vuelven a comprobar fecha, estado, período, destinatario y día del umbral. Se mantienen bloqueadas las filas de suscripción/local/titular durante la transacción de entrega para coordinar cambios concurrentes.
- Si se renueva, cancela, desactiva o cambia el destinatario, el aviso anterior se descarta con un intento `obsolete` y estado `failed`; se conserva el historial. Una nueva fecha genera sus propios avisos cuando corresponda.
- Se reutiliza la política existente: reintento automático solo cuando es seguro que el proveedor no aceptó el mensaje; resultado incierto requiere comprobación antes de un reenvío manual. No se promete entrega exactamente una vez si el proveedor no ofrece idempotencia.
- Si el servicio estuvo apagado todo el día de un umbral, no se envía al día siguiente un mensaje atrasado ni se acumulan varios avisos. Se retoman los siguientes umbrales exactos.

## Persistencia y entorno

La migración **122_subscription_email_reminders.sql** añade cinco columnas y un índice único a `business_email_outbox`; no crea otra tabla ni modifica las fechas de las suscripciones. Se aplicó dos veces en la copia local descartable para comprobar idempotencia y una vez en la base de pruebas habitual de la VPN. Se verificó que la cantidad de suscripciones y el rango de vencimientos se conservaron.

No se desplegó a producción ni se hizo merge a main. En el entorno local se conservó `BACKGROUND_WORKERS_ENABLED=false`: no se activó el generador horario. `BUSINESS_EMAIL_WORKER_ENABLED` conserva su valor anterior; no se arrancaron servidores o workers durante esta validación. Para desplegar: aplicar primero migración 122, publicar frontend que entiende el local del aviso y luego habilitar los workers existentes en el entorno autorizado.

## Resultados

- **28 pruebas de integración PostgreSQL aprobadas**, sin omisiones: 17 de regresión de observaciones/correos y 11 de recordatorios. Se verifican los cuatro umbrales en ambos períodos, lectura posterior en otra sesión, varios locales/fechas, reinicios, concurrencia, renovaciones, cancelaciones, cambios de correo, reintentos seguros, resultados inciertos, enlaces de otra cuenta y fecha UTC diferente de la fecha de Ecuador.
- **7 pruebas del frontend aprobadas**: sesión cerrada, cuenta correcta, acceso ajeno, vencimiento del enlace, local correcto, respuesta tardía y solicitud de renovación del local indicado.
- **10 pruebas adicionales aprobadas**: 4 de avisos internos, 3 de plantillas y 3 de privacidad/configuración.
- TypeScript sin errores; revisión `git diff --check` sin errores.

Evidencias: `backend-tests.txt`, `frontend-tests.txt` y `resultados.json`. La base de integración se creó desde una plantilla local y se eliminó al terminar. Frontend, persistencia y lógica son reales; **SMTP2GO y la pasarela están simulados**. No se enviaron correos nuevos ni se generaron pagos, cargos o renovaciones reales.

## Fallos encontrados y corregidos

La primera ejecución detectó que los avisos anteriores recibían un campo nuevo `local_id` nulo en la respuesta. Se conservó el contrato previo omitiéndolo cuando no aplica. Una prueba del frontend utilizó inicialmente un dominio ficticio no permitido para pagos; se corrigió la URL de la simulación manteniendo la validación de dominios. Los resultados finales registrados están aprobados.

## Pendientes externos

La recepción real de estas nuevas variantes de correo no está acreditada por esta prueba. Debe realizarse un envío controlado autorizado para comprobarla. La revisión independiente y el Pull Request siguen pendientes; esta documentación no permite marcar esos puntos como completos.

## Documentación de origen

[Guía, comportamiento, migración, resultados y limitaciones](https://github.com/Pasante1177/tienda-bolsillo-backend/blob/358664f/documentacion/validacion-recordatorios-2026-11-17/README.md).

[Resultados de integración PostgreSQL](https://github.com/Pasante1177/tienda-bolsillo-backend/blob/358664f/documentacion/validacion-recordatorios-2026-11-17/backend-tests.txt).

[Resultados del frontend](https://github.com/Pasante1177/tienda-bolsillo-backend/blob/358664f/documentacion/validacion-recordatorios-2026-11-17/frontend-tests.txt).

[Resumen de ejecución](https://github.com/Pasante1177/tienda-bolsillo-backend/blob/358664f/documentacion/validacion-recordatorios-2026-11-17/resultados.json).
