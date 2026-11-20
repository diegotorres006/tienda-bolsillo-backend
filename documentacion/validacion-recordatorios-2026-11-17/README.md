# Recordatorios de vencimiento — tienda bolsillo

Implementación del issue 29, 17/11/2026. Rama de trabajo: `rama-pasantes`.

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

### Corrección de integración del issue 29

El worker conserva los avisos internos y push, y solo el generador de fechas calendario encola correos de vencimiento. Las filas de correo heredadas sin metadatos verificables se marcan `failed` con un intento `obsolete` si llegan a despacho. No se envían, no se borran y no se modifica el historial previo.

Aplicar también la migración **126_subscription_reminder_threshold_7.sql** antes de habilitar el worker. La restricción histórica de PostgreSQL rechazaba un aviso interno de 7 días y revertía todo el ciclo. La migración acepta el valor nuevo y conserva los avisos históricos y sus umbrales.

## Persistencia y entorno

La migración **122_subscription_email_reminders.sql** añade cinco columnas y un índice único a `business_email_outbox`; no crea otra tabla ni modifica las fechas de las suscripciones. Se aplicó dos veces en la copia local descartable para comprobar idempotencia y una vez en la base de pruebas habitual de la VPN. Se verificó que la cantidad de suscripciones y el rango de vencimientos se conservaron.

No se desplegó a producción ni se hizo merge a main durante esta validación. En el entorno local se conservó `BACKGROUND_WORKERS_ENABLED=false` y no se activó el generador horario. `BUSINESS_EMAIL_WORKER_ENABLED` conservó su valor anterior. Para un despliegue posterior: confirmar la migración 122, aplicar la 126 y publicar el frontend que entiende el local del aviso antes de habilitar los procesos nuevos.

## Resultados

- **28 pruebas de integración PostgreSQL aprobadas**, sin omisiones: 17 de regresión de observaciones/correos y 11 de recordatorios. Se verifican los cuatro umbrales en ambos períodos, lectura posterior en otra sesión, varios locales/fechas, reinicios, concurrencia, renovaciones, cancelaciones, cambios de correo, reintentos seguros, resultados inciertos, enlaces de otra cuenta y fecha UTC diferente de la fecha de Ecuador.
- **7 pruebas del frontend aprobadas**: sesión cerrada, cuenta correcta, acceso ajeno, vencimiento del enlace, local correcto, respuesta tardía y solicitud de renovación del local indicado.
- **10 pruebas adicionales aprobadas**: 4 de avisos internos, 3 de plantillas y 3 de privacidad/configuración.
- TypeScript sin errores; revisión `git diff --check` sin errores.

Evidencias: `backend-tests.txt`, `frontend-tests.txt` y `resultados.json`. La base de integración se creó desde una plantilla local y se eliminó al terminar. Frontend, persistencia y lógica son reales; **SMTP2GO y la pasarela están simulados**. No se enviaron correos nuevos ni se generaron pagos, cargos o renovaciones reales.

Para repetir el backend con [el runner de recordatorios](../../scripts/run_subscription_reminders_qa.py), usa una plantilla PostgreSQL descartable (`QA_SOURCE_DATABASE=tb_qa_*` o `tb_test_*`), un puerto publicado solo en loopback (`QA_DB_PORT`) y un usuario y contraseña exclusivos de esa instancia (`QA_DB_USER`, `QA_DB_PASSWORD`). El runner no carga `staging.env`; aplica dos veces las migraciones 122 y 126 al clon. Escribe el resultado en un directorio temporal, o en `QA_REPORT_DIR` si lo especificas, sin sobrescribir las evidencias históricas por defecto.

## Fallos encontrados y corregidos

La primera ejecución detectó que los avisos anteriores recibían un campo nuevo `local_id` nulo en la respuesta. Se conservó el contrato previo omitiéndolo cuando no aplica. Una prueba del frontend utilizó inicialmente un dominio ficticio no permitido para pagos; se corrigió la URL de la simulación manteniendo la validación de dominios. Los resultados finales registrados están aprobados.

## Pendientes externos

La recepción real de estas nuevas variantes de correo no está acreditada por esta prueba. Debe realizarse un envío controlado autorizado para comprobarla. La revisión independiente y el Pull Request siguen pendientes; esta documentación no permite marcar esos puntos como completos.
