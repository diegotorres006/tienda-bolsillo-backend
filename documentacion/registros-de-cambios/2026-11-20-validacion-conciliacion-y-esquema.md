# Informe técnico de cambios y validación local — 20 de noviembre de 2026

**Fecha:** 20 de noviembre de 2026 · **Rama:** `rama-pasantes` · **Dictamen:** **NO LISTO PARA PRODUCCIÓN**.

Por indicación del usuario, la app móvil queda fuera del alcance. Se revirtieron los cambios de esta auditoría en Android, el código Flutter compartido y su configuración de compilación. Se conservan los cambios del backend y de la web.

## Cambios verificados

- **DEUNA:** la consulta al proveedor ocurre fuera de la transacción. Al obtener la respuesta, se vuelven a leer el pago y el historial bajo bloqueo; la confirmación y la notificación se guardan juntas y el push queda para después del commit. Dos consultas concurrentes al mismo pago simulado confirmaron la misma fecha de vencimiento y produjeron una sola notificación y un solo correo en cola. No se cambió la política de reversos después de una aprobación.
- **Recordatorios:** `GET /api/health/subscriptions` comprueba el esquema 122/126 y responde `503` si no está listo. El worker usa la misma consulta y no genera avisos en ese caso. `/api/health` conserva su contrato. El [preflight](../../docs/base-de-datos/2026-11-20-preflight-recordatorios.md) explica cómo usar y verificar ambos endpoints.
- No se eliminaron archivos en esta tanda. Los cambios del día anterior y sus eliminaciones de código están en el [informe del 19 de noviembre](2026-11-19-informe-tecnico.md).

## Resultados

| Comprobación | Resultado |
|---|---|
| Backend sin PostgreSQL | 128 aprobadas, 2 omitidas por requerir POSIX; 0 fallidas. |
| Suite de notificaciones, PostgreSQL 17 descartable | 6 de 6 aprobadas, incluida la prueba nueva de concurrencia. Antes del cambio, el pago permanecía bloqueado en esa prueba. |
| Preflight 122/126, PostgreSQL 17 descartable | 10 de 10 casos de catálogo. Pruebas integradas: `503` y cero avisos con esquema anterior; `200` y escrituras confirmadas antes del push simulado tras aplicar las migraciones. |
| Suite histórica de suscripciones locales | **7 de 7** en la reevaluación. Se corrigió una segunda consulta concurrente a CHAS y se ajustaron dos dobles de DEUNA y el fixture de recordatorios. El caso de recordatorios también pasó ejecutado por separado. |

Las pasarelas y los productores externos se sustituyeron por dobles; no hubo correos, push o cobros reales ni acceso a producción. Se retiraron los contenedores descartables propios.

## Segunda tanda del 20 de noviembre

- **CHAS:** la consulta manual y el worker comparten la misma reserva persistida; la ventana de reserva de 30 segundos supera el timeout de consulta de 20 segundos. La prueba concurrente dio rojo con dos consultas al proveedor simulado y verde con una. La suite posterior de notificaciones volvió a pasar 6 de 6.
- **Descarga de documentos:** el fallback de disco solo admite el archivo registrado bajo el directorio del titular. Ya no busca por nombre en otros directorios. Los documentos guardados como binarios conservan su flujo y MIME. Antes de publicar, inventariar formatos heredados en una copia protegida: los que no estén bajo `clientes/<id>` o `proveedores/<id>` necesitarán migración; no se abrieron archivos de clientes en esta revisión.
- **CI:** GitLab no imprime el Compose, pasa la contraseña del registro por stdin, registra el commit en la etiqueta OCI y verifica la clave SSH fijada para producción. Los jobs productivos se serializan y requieren el build. El ZIP web toma una bandera pública de CHAS y la deja en `0` por defecto. Se revisó sintaxis y comportamiento con dobles, no en runners ni en el VPS.

## Bloqueos antes de publicar

1. Confirmar la topología Compose y ensayar el [job de entrega y reversión](../../docs/qa/2026-11-20-entrega-y-reversion.md) con el artefacto exacto. El preflight ya es obligatorio en el código, pero no se ejecutó contra el VPS.
2. Revisar y aprobar el candidato local de historial OTP del #28 en `rama-pasantes` y aplicar la migración 125 antes de su entrega. No se incorporó el commit de la rama anterior ni se dio por aprobada su revisión.
3. DEUNA y las demás integraciones externas pendientes quedan fuera de las nuevas pruebas y activaciones, por indicación del usuario. La evidencia histórica con dobles no valida la operación real de las pasarelas ni sus reversos.
4. Actualizar a una versión mantenida y corregida de Next.js, comprobar el lockfile en una instalación limpia y repetir build y pruebas. La caché solo permitió recuperar Next 15.5.28, que no es candidato de entrega: [Vercel publicó correcciones posteriores en 15.5.29](https://github.com/vercel/next.js/releases/tag/v15.5.29). No se encontraron 15.5.29 ni 16.4.5 o posteriores en las cachés inspeccionadas.
5. Confirmar la revocación de credenciales históricas y el origen del respaldo versionado antes de publicar. Ninguna de estas acciones se ejecutó en un entorno real.

## Entrega y SDK móvil

- La entrega de backend quedó vinculada al digest del artefacto que construye el pipeline. El [ensayo local de entrega y reversión](#ensayo-local-de-entrega-y-reversión) verifica el comportamiento con datos ficticios. Falta probar compatibilidad con el runner, el registro y el Compose real.
- Los ajustes de FVM y Codemagic se revirtieron. No se instaló el SDK ni se compiló o publicó la aplicación móvil.

## Candidato de historial OTP (#28)

El [historial de verificación](../validacion-correos-2026-11-17/README.md#actualización-del-20-de-noviembre-historial-de-otp) ya tiene implementación local y requiere la migración 125. Un solo callback reclama cada emisión; un reto vencido o sustituido no envía, y un resultado tardío no cambia el reto nuevo. La prueba de registro sigue siendo de un solo uso y consumirla no elimina el historial.

Se verificaron 3 pruebas de concurrencia PostgreSQL 17, incluidas dos aplicaciones de la migración, y 16 pruebas independientes de OTP/privacidad sin red. La suite offline del backend registró 132 aprobadas y 2 omitidas por POSIX. No se probó correo real ni se cambió la regla de aviso de cuenta activa.

## Autenticación y preparación del cliente móvil

- `/api/auth/refresh` mantiene la renovación con el mismo token. Una credencial inválida devuelve `401`; si la base de datos no está disponible o la fila está ocupada, responde `503` con `Retry-After`, sin presentar el caso como revocación. Errores inesperados siguen siendo `500`. Se confirmó el conflicto `55P03` y la recuperación de la fila en PostgreSQL 17 descartable, y la respuesta HTTP con dobles ASGI. La app móvil publicada todavía debe distinguir estos casos y protegerse de respuestas tardías de otra sesión.
- Se revirtió el envío explícito del correo en el POST final del cliente Flutter. El backend conserva el correo como opcional: si lo recibe, busca el código vigente más reciente de esa cuenta; si no, acepta el cuerpo de la app publicada. Hacer obligatorio el correo requeriría coordinar una actualización del cliente.
- El backend guarda la contraseña, el consumo del código y la invalidación de los otros códigos en una transacción. Se retiraron dos helpers sin llamadas que antes hacían commits por separado. Las dos rutas de recuperación ya ejecutan el trabajo síncrono fuera del bucle ASGI, sin cambiar los cuerpos ni las respuestas. Pasaron las cinco pruebas enfocadas y la prueba independiente de concurrencia en PostgreSQL 17: una sola confirmación escribe, incluso al competir un cliente actualizado y otro anterior. La suite backend sin PostgreSQL pasó 139 pruebas; las cinco pruebas POSIX que Windows omitió pasaron en WSL.
- Los tests de CPanel y widgets dejaron de usar `Simulate` de ReactDOM y usan eventos DOM. Pasaron 26 de 26 con React 18 y los mismos 26 de 26 con React 19 aislado y cacheado. La suite web actual pasó 261 pruebas, con 1 E2E omitida. Esto prepara la actualización, pero no cambia las dependencias ni acredita una compilación con Next LTS.

## Arranque local de PostgreSQL en Linux y WSL

El [bootstrap POSIX](../../docs/base-de-datos/README.md#entorno-descartable-en-linux-o-wsl) usa PostgreSQL 17 y restaura solo el esquema en una transacción. Si falla la restauración, no ejecuta migraciones. Carga el catálogo geográfico antes de la 069 y las categorías antes de los usuarios de prueba. Ya no intenta restaurar filas del respaldo ni borrar recursos por nombre. Pasaron las cinco pruebas POSIX con dobles en WSL Debian. Una prueba independiente verificó el transporte por entrada estándar en PostgreSQL 17: se restauró la tabla, el destino quedó sin filas y el origen ficticio quedó intacto.

El archivo `.dockerignore` excluye el respaldo del contexto de compilación desde la raíz. En dos builds Docker locales de prueba, la exclusión omitió el archivo ficticio con la misma ruta y conservó el otro archivo del contexto. **El respaldo sigue versionado**; no se confirmó su procedencia ni se alteró el historial.

## Paridad de las bases locales y compilación del backend

- **Antes:** PowerShell se detenía en 116 y dejaba inoperante el preflight de recordatorios; POSIX omitía la 034 y dejaba `detalles_oferta.nombre_producto` con 30 caracteres en lugar de 100. **Ahora:** los dos arranques incluyen las 95 migraciones del tramo 034–126 (contando los prefijos repetidos), los mismos catálogos y un control de continuidad anterior a Docker.
- **PostgreSQL 17 descartable:** se restauró solo el esquema y se ejecutaron las secuencias SQL de ambos arranques en dos bases aisladas. Ambas llegaron a 126, ampliaron la columna a 100, pasaron la consulta real de preparación de recordatorios, tenían las seis columnas de 125 y generaron dos usuarios ficticios, cero cuentas bancarias y 401 bancos de catálogo. No se ejecutó ninguno de los lanzadores completos contra el motor real ni se comprobó el rol de producción.
- **Pruebas:** 141 aprobadas en Windows y seis POSIX aprobadas por separado en WSL. El plan rechaza explícitamente la ausencia de 125 o 126 antes de contactar Docker.
- **Paquetes Python:** se construyeron y comprobaron los wheels de `tdservice` y `orchestrator` fuera del repositorio. El primero excluye los archivos de configuración privada; el segundo incluye el `config.json` que espera su cargador, probado con un fichero sintético. No se construyeron sus imágenes Docker ni se verificó el arranque con configuración de producción.
- **Frontend:** la prueba offline con la versión de diagnóstico 15.5.28 no completó la instalación desde el store aislado y no llegó a build. No se modificó el manifiesto ni el lockfile del frontend.

## Configuración de ejecución y protección del arranque local

- **Empaquetado de tdservice:** el wheel, la distribución de fuentes y el contexto Docker omiten `config.json` y `firebase.json`; conservan sus plantillas. El control con JSON ficticios confirmó la inclusión anterior y la exclusión con el candidato. [Configuración de ejecución](../../docs/qa/2026-11-20-configuracion-runtime.md) documenta entorno y montajes opcionales. El alias SMTP y la prioridad de las variables se conservan. Pasaron 14 pruebas de configuración con dobles. No se examinó ningún artefacto publicado ni se modificó Orchestrator.
- **PowerShell:** las operaciones de Docker fijan un socket o named pipe local. Se rechazan destinos TCP/SSH antes de consultar el motor o actuar sobre contenedores, incluso en `-Stop`. El sondeo de disponibilidad mantiene sus reintentos y restaura el entorno del llamador. Pasaron 149 pruebas de backend en Windows y seis de POSIX en WSL; no se ejecutaron `-Reset` ni `-Stop` contra Docker real.
- **Configuración web:** quedó documentada la bandera de CHAS y la necesidad de fijar URL e IDs del mismo entorno al compilar. En la tanda posterior se retiró el destino productivo por omisión.

## Separación de entornos en la web

- Mi Negocio y CPanel comparten la normalización de la URL de la API. En desarrollo, sin configuración, ambos usan loopback. Para compilar, Next y el workflow requieren una URL explícita; `/` expresa el uso intencional de un proxy en el mismo dominio.
- Se verificó que el build sin URL fracasa antes de crear artefactos. Con una URL ficticia, lint, tipos y compilación pasaron sin red. La exportación conservó los mismos 16 HTML y los paquetes JavaScript no incluyeron el destino productivo anterior. Pasaron 266 pruebas y se omitió una E2E que requiere el entorno completo. Las llamadas simuladas de CPanel, Mi Negocio, contacto y documentos conservaron sus destinos y su tratamiento de sesión.
- El exportador HTML de revisión ya no fuerza producción; conserva los planes sin ID y CHAS apagado. No se ejecutó la exportación completa porque esbuild no estaba disponible. La compilación de la web se hizo con el Next 14 instalado: no acredita la actualización de la dependencia ni el despliegue.

## Base local independiente del respaldo binario

- Los lanzadores de Windows y Linux/WSL cargan por defecto [un esquema SQL sin filas](../../docs/base-de-datos/2026-11-20-esquema-base-local.md), con transacción única y parada ante errores. Si falta el SQL, ninguno recurre automáticamente al respaldo. Se conserva `TB_TEST_DUMP` como opción explícita de compatibilidad en POSIX.
- En PostgreSQL 17 descartable se reprodujeron las secuencias SQL de ambas plataformas: **44 tablas iniciales vacías**, los 95 archivos de migración hasta 126 y los catálogos y usuarios ficticios esperados. Pasaron el preflight de recordatorios y la comprobación de columnas OTP. Un fallo sintético al final del SQL base revirtió también tablas, secuencias, funciones y vistas materializadas. Los lanzadores se verificaron por separado con dobles; no se ejecutaron sus operaciones de Docker contra infraestructura existente.
- Suite de backend: **150 pruebas aprobadas en Windows**, más **8 POSIX aprobadas en WSL**. El archivo binario original sigue en Git, intacto y sin análisis de sus filas. El cambio elimina la dependencia para pruebas, no resuelve la exposición histórica ni reemplaza el ensayo autorizado en staging.

## Validación de aprobación y selección de plan

- Pasó la [prueba local con PostgreSQL y API real](../../docs/qa/2026-11-20-aprobacion-a-pago.md): el aviso aprobado generado por el backend pidió iniciar sesión, llevó al dueño a Suscripciones y abrió la pantalla de pago sin registrar cobros. El enlace no se resolvió sin autenticación ni con una cuenta ajena. El correo se capturó con un doble.
- El ensayo evidenció que se descartaba una corrutina de notificación sin cerrarla al faltar el bucle. El cambio la cierra también si el bucle se cierra al encolarla; el envío con un bucle activo conserva su comportamiento. Se verificaron los caminos de concurrencia con pruebas enfocadas e independientes. La suite local posterior registró **153 aprobadas y 8 POSIX omitidas** en Windows, sin fallos.

## Registro integral con datos ficticios

- Se retiraron los valores de conexión por omisión del runner. Ahora exige loopback y una base `tb_e2e_*` con un marcador explícito, que verifica antes de iniciar la API y antes de limpiar. No hereda las credenciales de integraciones. El test web acepta solo destinos locales y escrituras del registro y login.
- Pasó el [registro de punta a punta en local](../../docs/qa/2026-11-20-registro-integral-local.md): OTP capturado, cuatro pasos, siete documentos, cuenta pendiente, sesión iniciada, FREEMIUM de 45 días y rechazo de reutilización de la prueba OTP. Se confirmó limpieza de datos ficticios y cero pagos de pasarela. No se probaron CORS, navegador real ni staging.
- Suite convencional: **156 aprobadas y 8 POSIX omitidas en Windows**, y **266 aprobadas y una E2E omitida en la suite web ordinaria**. Esa E2E pasó por separado con PostgreSQL descartable.

## Ensayo local de entrega y reversión

- Para atribuir un contenedor a la entrega, el script comprueba el hash de Compose y la lista ordenada de archivos. Si no puede atribuirlo al candidato ni reconocer la instancia anterior, no lo sobrescribe durante la reversión. Tampoco certifica una recuperación con archivos distintos, aun si coinciden la imagen y el hash.
- Pasaron **12 pruebas** con dobles y los **4 escenarios** del [ensayo con Docker Compose local](../../docs/qa/2026-11-20-entrega-y-reversion.md#evidencia-y-límites): activación por digest, rechazo previo por esquema, reversión por fallo de salud y preservación de un contenedor ajeno. Se usaron un registro local, imágenes sintéticas y un doble para la consulta de esquema. No hubo cambios en staging ni en producción.
- Queda pendiente el ensayo sobre el artefacto exacto en el entorno de entrega. La comprobación local no sustituye la coordinación entre operadores ni impide por sí sola un cambio manual simultáneo.

## Alta, aprobación y selección de plan en el mismo expediente

- Pasó el [ensayo integrado](../../docs/qa/2026-11-20-aprobacion-a-pago.md#ensayo-integrado-del-mismo-expediente) con una sola base PostgreSQL 17 descartable. Registro desde OTP con siete documentos, observación y corrección del RUC, aprobación de CPanel, un enlace de aprobación firmado y login obligatorio del dueño. Los tres planes abrieron la pantalla de pago. No se confirmó ni se creó ningún cobro; nueve tablas de pagos y transferencias quedaron vacías. No se modificó el código de producción para ejecutar la prueba.
- Los ajustes del mínimo de Dart y de la firma de Android se revirtieron. Las comprobaciones anteriores con tareas Gradle sintéticas correspondían al cambio retirado; no se generaron ni firmaron artefactos móviles.

### Reevaluación de las suites

| Suite | Resultado observado |
|---|---|
| Backend, primera pasada en Windows sin servicios ni red | 168 aprobadas, 52 omitidas por entorno, 0 fallidas. Incluye las pruebas del script de entrega. |
| Arranque POSIX en WSL Debian | 8 de 8 aprobadas con dobles. Corresponden a las ocho omitidas en Windows. |
| PostgreSQL 17 local | Las otras 44 omitidas se ejecutaron en bases descartables separadas: 17 de revisión, 11 de recordatorios, 6 de notificaciones, 7 de suscripciones y 3 de concurrencia OTP. Todas aprobaron; no se contactaron pasarelas ni servicios de correo. |
| Suite web ordinaria | 266 aprobadas, 1 E2E omitida, 0 fallidas. Esa E2E aprobó por separado en el ensayo integrado, junto con la prueba adicional del enlace de aprobación. |

Los resultados de las suites no cambian el dictamen: falta probar en staging el artefacto exacto y validar la actualización de Next.js con una versión corregida. La prueba de contacto PHP no se ejecutó en esta tanda; no se encontró PHP en el `PATH` de Windows.

## Corrección del diálogo duplicado y validación en Edge

- **Fallo corregido:** al abrir un aviso aprobado sin sesión, la consulta del expediente podía terminar después de llegar a Planes y precios. El segundo diálogo de aprobación interceptaba el clic aunque las tarjetas se vieran habilitadas. El frontend sigue esperando la confirmación del expediente desde la API y mantiene el diálogo fuera de Avisos y Planes. No se modificaron permisos, rutas de pago ni notificaciones del backend.
- Pasaron la regresión con respuesta de revisión demorada, la comprobación de que se conserva el diálogo ordinario y el [ensayo en Edge](../../docs/qa/2026-11-20-aprobacion-a-pago.md#comprobación-con-edge-sobre-la-exportación-web) sobre el HTML de la compilación local. Se verificaron el origen CORS permitido y el rechazo de otro origen, la selección de los tres planes y la advertencia de transferencia por teclado, sin iniciar pagos.
- En la suite web final pasaron 267 pruebas y TypeScript sin errores. La prueba optativa de registro quedó omitida en esa suite y pasó por separado en el ensayo con la base descartable. La verificación independiente aprobó 29 pruebas focales de avisos, registro y observaciones.
- Se documentó la coordinación de `NEXT_PUBLIC_API_URL`, `CORS_ALLOWED_ORIGINS` y `BUSINESS_PORTAL_URL`. La página y la API se sirvieron en dos orígenes de loopback; no se probaron el proxy del hosting ni TLS. PHP tampoco estaba disponible en WSL ni en las imágenes locales revisadas.

## Contextos Docker y dependencias de entrega

- Los contextos de tdservice y Orchestrator ya admiten solo sus [insumos de empaquetado](../../docs/qa/2026-11-20-configuracion-runtime.md#archivos-que-recibe-docker). La prueba local e independiente con BuildKit conservó 376 archivos en tdservice y 10 en Orchestrator, sin incluir los testigos de `.env`, llaves, respaldos, pruebas ni logs. También se generaron los dos wheels desde los contextos filtrados. No se eliminaron archivos del repositorio ni se ejecutaron los Dockerfiles completos.
- Los 15 requisitos directos de tdservice coinciden con `uv.lock`, que fija la resolución de ejecución. No garantiza una reconstrucción idéntica: las bases Docker se referencian por etiquetas y `hatchling` no está fijado. Orchestrator tampoco tiene lock de dependencias transitivas. No se encontró una base offline de avisos utilizable en el entorno revisado; falta escanear las dependencias y las bases de las imágenes exactas antes de publicar.
- **Control de Orchestrator:** mantenerlo fuera de la ruta pública del portal. Iniciar y detener comprueban autenticación en GitLab, pero la implementación no exige autorización sobre el proyecto para esas dos operaciones. Antes de exponerlo, el responsable debe decidir y verificar qué identidades operadoras tienen permiso sobre ese proyecto. No se invocaron comandos del servicio ni se inspeccionó su configuración desplegada.
- **Staging, hallazgo de la auditoría:** el job anterior usaba una etiqueta de commit, desactivaba la comprobación estricta de SSH y reiniciaba todo el proyecto Compose. El cambio local descrito abajo sustituye ese procedimiento; el entorno real no fue modificado.

## Staging vinculado al artefacto y con verificación SSH

- El job manual ahora exige el artefacto del build del mismo pipeline, valida digest y revisión completos y reutiliza la herramienta de entrega probada para un solo servicio. Ya no edita `compose.yaml` ni ejecuta `docker compose down`. El job de producción no se modificó en esta tanda.
- El salto y el destino comparten configuración SSH estricta, sin `ssh-keyscan`, agentes ni multiplexación ambiental. El job se detiene si falta alguna entrada del archivo de confianza. Pasaron las 17 pruebas en WSL y Alpine local sin red. OpenSSH confirmó en modo de inspección que el salto hereda el archivo estricto. No se ejecutó GitLab ni se abrió una conexión SSH.
- Antes del ensayo pendiente, el responsable debe preparar [las variables protegidas y el Compose de staging](../../docs/qa/2026-11-20-entrega-y-reversion.md#configuración-del-job-de-staging). Falta comprobar las claves reales, la autenticación del registro, la topología Compose y el artefacto exacto en ese entorno.

## Respuestas tardías al cambiar de sesión web

- Al cambiar de cuenta, una respuesta de la sesión anterior podía cerrar la nueva por un `401`, restaurar la identidad anterior, abrir un aviso de aprobación o cargar locales fuera de la cuenta vigente. El frontend comprueba que el estado, el usuario y el token siguen siendo los mismos antes de aplicar esos resultados y antes de pedir datos relacionados. Un `401` de la sesión vigente sigue cerrándola.
- Se reprodujeron los fallos con datos ficticios y peticiones simuladas. Pasaron 35 pruebas enfocadas de sesión, avisos, registro y observaciones sin casos de checkout, y TypeScript sin errores. La verificación independiente repitió 12 pruebas de sesión y añadió seis comprobaciones de cambio o aborto, rotación y revocación del token. La compilación local generó 16 HTML sin red con el Next.js 14.2.35 instalado; no valida la actualización pendiente de Next.js.
- No se modificaron ni activaron las pasarelas. DEUNA y los demás proveedores pendientes no se contactaron, ni siquiera en sandbox. El alcance aprobado no incluye cobros, devoluciones, webhooks ni envío de correos reales.

## Aislamiento de sesión de CPanel

- Un intento de inicio de sesión que termine fuera de orden ya no reemplaza el intento más reciente ni vuelve a autenticar a la persona después de cerrar sesión o salir del proveedor de autenticación. El formulario recibe el intento cancelado como tal, no como éxito.
- Las listas de solicitudes y usuarios internos ya no encadenan una página con el token de otra sesión. Se comprueba el token que inició la consulta antes de seguir y antes de devolver el resultado. La paginación, los filtros y la gestión de errores de la sesión vigente se conservaron.
- Pasaron 63 pruebas enfocadas de CPanel y TypeScript sin errores. La verificación independiente repitió 11 pruebas y añadió cuatro comprobaciones de paginación, contrato HTTP y transición de React. La compilación local con Next.js 14.2.35 generó 16 HTML, incluidos login y dashboard. Se usaron datos ficticios y red bloqueada. No se comprobó la sincronización completa del panel entre pestañas, ni se ejecutaron pasarelas o servicios externos.

## Promoción del mismo artefacto a producción

- Antes, el job de staging solo corría en `development` y producción podía consumir una imagen de `main` que no se había ensayado. El candidato local permite staging manual también en `main`, sin reconstruir entre entornos, y [exige ID de pipeline, SHA y digest exactos](../../docs/qa/2026-11-20-entrega-y-reversion.md#promoción-de-la-misma-imagen-a-producción) antes de abrir SSH productivo. Un fallo en staging no emite la constancia.
- Pasaron 21 pruebas locales en WSL, incluidas las negativas con artefactos incompletos o de otro pipeline y el caso positivo con el mismo digest. La aprobación funcional sigue siendo manual y separada de la salud técnica. No se verificaron la recepción de artefactos, los permisos de GitLab ni los hosts reales. El dictamen continúa **NO LISTO PARA PRODUCCIÓN**.

## Sesión de CPanel entre pestañas

- Antes, una pestaña que mostraba la cuenta anterior podía enviar la credencial escrita por otra pestaña antes de recibir el evento del navegador. Ahora cada pestaña comprueba su token antes de enviar una solicitud y antes de devolver la respuesta. Un cierre de sesión desde una pestaña antigua no borra la credencial que ya pertenece a otra.
- Al restaurar la sesión, el perfil debe corresponder al identificador del JWT. Un par incoherente se deja sin autenticar, sin borrar los registros compartidos. Si la cuenta cambia mientras se lee un documento, la vista previa se cierra sin mostrarlo.
- Pasaron 70 pruebas enfocadas de CPanel y TypeScript. Las regresiones de almacenamiento y vista previa se reprodujeron con JSDOM y datos ficticios. La comprobación de propiedad no convierte las escrituras de `localStorage` en una transacción atómica.
- **Reverificación en Edge con dos pestañas y API ficticia de bucle local: 2 de 2 escenarios aprobados.** Con el evento de almacenamiento normal, la pestaña anterior volvió al inicio de sesión y la nueva conservó acceso a Clientes. Al retrasar el evento en la pestaña anterior, pulsar **Actualizar** mostró el aviso sin enviar ninguna solicitud. La vista previa se verificó con JSDOM, no en este ensayo de Edge.

## Cierre de la compilación web local y de la documentación

- **Compilación web:** Next.js 14.2.35, API en el mismo origen y sin salida de red. Compilación, lint y tipos pasaron; se exportaron 16 archivos HTML, incluidos el inicio de sesión y Clientes. Este mismo export se usó en Edge. No acredita una instalación limpia de la dependencia corregida ni una entrega en staging.
- **Regresión web:** 227 pruebas aprobadas en 34 archivos, sin fallos. Se omitió el escenario de pila completa y tres archivos que incluían pruebas de métodos de pago. No se activaron, consultaron ni eliminaron las integraciones pendientes.
- **Documentación:** se comprobaron 480 destinos de enlaces Markdown relativos en ambas carpetas de documentación y los README raíz (143 en backend y 337 en frontend), sin rutas faltantes. Los 50 archivos con ruta anterior ausente siguen presentes con el mismo nombre; los binarios desplazados coinciden byte a byte con Git. La comprobación no valida anclas ni enlaces externos.

## Separación entre pruebas de CI y compilación del ZIP web

- Con `/` como URL pública, las pruebas de paginación de CPanel recibían rutas relativas y fallaban antes de compilar, aunque esa configuración es válida para un proxy del mismo dominio. El paso de pruebas usa ahora una URL de bucle local para los dobles. Solo el paso de compilación recibe la URL, los IDs de planes y la bandera de pago elegidos para el artefacto.
- Antes del cambio fallaron dos pruebas de paginación y la nueva comprobación de aislamiento. Después, el YAML se analizó localmente y se ejecutaron 227 pruebas de 34 archivos usando la URL del paso de pruebas, con la red bloqueada. No se ejecutaron GitHub Actions ni el ZIP en Apache o HostGator. El paquete de Actions y el empaquetado manual para HostGator siguen siendo distintos.

## Requisitos de cierre e integración

| Área | Evidencia local | Falta antes de publicar |
|---|---|---|
| **Historial OTP (#28)** | Tres pruebas con PostgreSQL descartable aprobaron el reclamo único, la caducidad bajo bloqueo y el consumo de un solo uso. La migración 125 existe en el directorio de trabajo, pero aún no está versionada. | Aprobar el candidato y los criterios del aviso de cuenta activa y del historial. Aplicar 125 antes de activar el backend. Verificar lectura, inserción y actualización con el rol y `search_path` de la aplicación. |
| **Recordatorios (#29)** | Once pruebas con PostgreSQL descartable cubrieron deduplicación, reinicios, reintentos y cancelación antes del despacho. Se conservaron los mensajes aprobados. | Revisar e integrar los commits locales. Confirmar 122 y 126, comprobar que `/api/health/subscriptions` devuelve `200` con la configuración del worker y probar un ciclo con transporte simulado. El preflight no comprueba escrituras y no se puede retirar un mensaje ya aceptado. |
| **Export web para el hosting** | El empaquetador manual recibió los 116 archivos de la exportación local y produjo un ZIP íntegro de 130 archivos. Añadió 14 índices por carpeta y sustituyó `.htaccess` para revalidar HTML y `.txt`; conservó el resto. | Elegir el ZIP según el destino. El de Actions comprime `out/` sin esos ajustes. Todavía falta verificar las rutas y la caché en el hosting autorizado, con el artefacto exacto. |
| **Credenciales y respaldos** | Un barrido por formatos conocidos revisó 1.186 archivos de código y configuración actuales. Las coincidencias correspondieron a un ejemplo de clave sin material PEM válido y a URL de pruebas con credenciales de fixture. | No equivale a un escaneo de historial, archivos ignorados o binarios. Sigue pendiente confirmar la revocación de credenciales históricas y clasificar el respaldo versionado sin copiarlo ni abrir sus filas. |

El recorrido histórico `test/db-tests/probar_integracion_local.py` quedó retirado de la ejecución activa. Antes comprobaba loopback y el nombre de la base con `assert`, pero no comprobaba que las escrituras de la API y las de SQL llegaran a la misma base descartable. El comando antiguo ahora termina con un aviso antes de importar clientes de red. Se conservan el [informe y las evidencias](../pruebas-integracion-2026-11-09/Informe_pruebas_integracion_2026-11-09.md) y el código original en Git. El [runner de registro integral](../../docs/qa/2026-11-20-registro-integral-local.md) usa un marcador explícito en una base aislada; no sustituye todos los casos históricos.

### Arranque aislado del runner de registro

El padre ya no reserva y libera el puerto antes de iniciar Uvicorn. El hijo valida primero el marcador de la base, reserva su socket de loopback y lo conserva al servir. El padre usa solo el puerto publicado por ese hijo y comprueba que siga vivo al recibir el `200` de salud. Así se evita que otro proceso ocupe el puerto entre la reserva y el arranque.

Pasaron cinco pruebas enfocadas en Windows y WSL. La verificación independiente en Windows arrancó Uvicorn 0.38.0 con una API ficticia; la respuesta confirmó el PID del hijo, y el proceso y el directorio temporal se limpiaron. Esta tanda no repitió el registro con PostgreSQL ni verificó solicitudes posteriores a una caída del hijo.
