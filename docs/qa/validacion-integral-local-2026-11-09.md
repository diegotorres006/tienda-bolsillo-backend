# Arranque seguro para validación local

Fecha: 9 de noviembre de 2026. Base inspeccionada: `rama-pasantes`, commit `9b0c5a8`.

## Defectos corregidos

La importación de `notification/push.py` inicializaba Firebase siempre. Una instancia local sin credenciales no podía importar la API, aunque el envío real de notificaciones estuviera fuera de la validación. `FIREBASE_ENABLED=false` ahora evita leer credenciales e inicializar el SDK en un entorno local explícito.

El `lifespan` ejecutaba el seed de administración y arrancaba diez tareas de vencimientos, limpieza y recordatorios sin opción de excluirlos. Ahora la inicialización funcional del chat y el registro de eventos se mantienen separados de esas tareas mutantes. La validación local puede conservar los datos restaurados sin que el arranque cree una cuenta administrativa ni ejecute procesos periódicos.

## Configuración local

Configurar estas variables exclusivamente en la instancia QA aislada:

```dotenv
ENVIRONMENT=test
FIREBASE_ENABLED=false
SEED_ADMIN_ENABLED=false
BACKGROUND_WORKERS_ENABLED=false
```

| Variable | Valor predeterminado | Efecto de `false` |
| --- | --- | --- |
| `FIREBASE_ENABLED` | `true` | Omite la inicialización de Firebase. Los envíos web, móvil, llamada y batch no vacío lanzan `FirebaseDisabledError`; no devuelven una entrega ficticia. Un batch vacío conserva `[]`. |
| `SEED_ADMIN_ENABLED` | `false` (desde la revisión de salida) | No importa ni ejecuta el seed administrativo. Solo puede activarse en `dev`, `development`, `local` o `test` con `SEED_ADMIN_EMAIL` y `SEED_ADMIN_PASSWORD` provistos por el entorno. |
| `BACKGROUND_WORKERS_ENABLED` | `true` | No inicia ninguna de las diez tareas periódicas. |

Los valores booleanos aceptados, sin distinguir mayúsculas y espacios exteriores, son `true`, `1`, `yes`, `on`, `false`, `0`, `no` y `off`. Un valor inválido impide el arranque. Cualquier desactivación exige `ENVIRONMENT=dev`, `development`, `local` o `test`; `ENV` sirve como alternativa únicamente si `ENVIRONMENT` no está definido o está vacío. Producción, staging, un entorno desconocido o la ausencia de un entorno explícito rechazan la desactivación.

Sin estas variables, el comportamiento permanece habilitado: se exigen credenciales Firebase, se ejecuta el seed y se inician las diez tareas originales, con su cancelación al detenerse. Las flags no modifican autenticación, roles ni permisos. Tampoco vuelven de solo lectura la API: las solicitudes que escriben datos siguen necesitando una base QA independiente.

La configuración se lee desde las variables del proceso; no se cargaron archivos `.env` ni credenciales reales durante las pruebas. `.dockerignore` excluye `.env`, `.env.*` y cualquier `firebase.json`; para producción, las credenciales deben suministrarse mediante las variables ya admitidas o un montaje de runtime, sin incorporarlas a la imagen.

## Comprobaciones observadas

Python 3.13.5, entorno virtual existente y código del worktree aislado en `PYTHONPATH`. Los temporales y logs se mantuvieron fuera de ambos repositorios.

| Comprobación | Resultado |
| --- | --- |
| Pruebas nuevas antes de corregir `push.py` | RED: 8 pruebas, con 11 fallos y 4 errores entre subcasos. |
| Pruebas nuevas antes de corregir `api.py` | RED: 6 pruebas, con 14 fallos entre subcasos. |
| `test_push_configuration.py` después de corregir | 8 aprobadas. Incluye ausencia de credenciales en opt-out local, protección de producción, cuatro vías de envío bloqueadas y comportamiento habilitado previo. |
| `test_qa_runtime.py` después de corregir | 6 aprobadas. Incluye chat/eventos activos, opt-outs independientes, diez workers por defecto y cancelación al cerrar. |
| Descubrimiento completo de `unittest` | 70 pruebas: 65 aprobadas y 5 omitidas. Las cinco requieren `TEST_POSTGRES_URL`, no configurado en esta ejecución sin conexión a PostgreSQL. |
| Comparación diferencial con `9b0c5a8` | Idénticos status, cuerpo y cabeceras en seis solicitudes HTTP, seed, registro de eventos y diez workers por defecto; dos pruebas de envío habilitado pasan en ambas versiones. |
| Arranque real de la API con flags QA | `/test` respondió `200` y `{"result":"pong"}`; loop de chat activo y cuatro handlers registrados. Toda conexión por socket estaba bloqueada por el smoke test. |
| Revisión de whitespace | `git diff --check` sin errores. |

Comandos de las pruebas focalizadas, desde la raíz del repositorio y con el Python del entorno virtual existente:

```bash
PYTHONPATH=src/backend/tdservice/src PYTHONDONTWRITEBYTECODE=1 \
  python -m unittest discover -s src/backend/tdservice/tests -p test_push_configuration.py -v
PYTHONPATH=src/backend/tdservice/src PYTHONDONTWRITEBYTECODE=1 \
  python -m unittest discover -s src/backend/tdservice/tests -p test_qa_runtime.py -v
```

El descubrimiento completo utilizó `ENVIRONMENT=test`, las tres flags en `false`, valores sintéticos de JWT/base y `DB_HOST=127.0.0.1`, sin `TEST_POSTGRES_URL`. Los dobles de las pruebas sustituyen las operaciones externas; no prueban una entrega real.

## Pendiente y límites

- Entrega real de correo/Gmail y Firebase: omitida por instrucción expresa. Quedan pendientes configuración del proveedor, credenciales, envío, recepción y verificación en dispositivos/clientes reales.
- Integración con PostgreSQL: las cinco pruebas opt-in no se ejecutaron en esta unidad. La conexión del frontend y la persistencia sobre la copia QA requieren comprobación adicional.
- Con workers desactivados no se validan vencimientos, limpieza, recordatorios ni sus efectos periódicos. Con seed desactivado no se crea una cuenta administrativa automáticamente.
- No se ejecutaron Docker, migraciones ni servicios externos. Esta evidencia cubre arranque y regresiones unitarias, no todos los flujos de negocio.

Riesgo: configuración de seguridad y entorno. Las desactivaciones quedan restringidas a entornos locales explícitos y requieren revisión independiente antes de integrar.

## Correcciones funcionales posteriores

- `CuentaCreateRequest.tipo_cuenta` usa `TipoCuentaEnum`: POST y PATCH rechazan valores fuera de `AHORROS`/`CORRIENTE` con 422, antes de persistir. Dos regresiones con el router real y dependencias simuladas comprobaron el fallo inicial y el resultado corregido.
- El desglose por categoría fija `Oferta` como FROM explícito. La consulta anterior producía `InvalidRequestError` incluso sin ventas. Dos pruebas compilan SQL con el dialecto PostgreSQL, conservando fechas, filtros de entrega completada, agrupación, orden y formato de respuesta.
- El bootstrap local reconcilia 035/036 antes de 037 y del seed. Dos pruebas ejecutan el CLI shell completo con servicios simulados y verifican orden y aborto ante error; no arrancan Docker ni escriben en una base real.

Suite final: 76 tests, 71 aprobados y 5 PostgreSQL omitidos por falta de URL en esa corrida. Las cinco integraciones PostgreSQL se ejecutaron por separado y aprobaron con esquema temporal y pasarela de pagos simulada. Python del runner: 3.13.5; contenedor: 3.12. No se presentan como el mismo entorno.

Build final correcto, imagen `sha256:27aa3c80a77522eae9ef942ae3d7972e2b7ca069e9f25afbf2e1eb596abaa7b9`. Se recreó únicamente el servicio backend; la base y el relay se conservaron. Lifespan iniciado y OpenAPI disponible con HTTP 200. Una petición sin token a `/api/app-config` devolvió 403 por ser un endpoint protegido; no se clasificó como fallo de arranque.

La matriz HTTP inicial conserva 190 comprobaciones: 186 aprobadas y cuatro fallidas. La repetición posterior aprobó 25/25, incluidos los cuatro fallos originales: tipos bancarios inválidos y categorías de dos proveedores. La prueba de categorías comprobó una venta por 57,25 y una lista vacía para el segundo proveedor. CRUD válido, cifrado y rechazos de otros propietarios también aprobaron. Se verificó la conservación de 2006 filas ajenas a las fixtures en 64 tablas.

El flujo comercial completo no se ejecutó: crear solicitudes agenda geocodificación inversa de Nominatim, independiente de la opción Google Maps. El preflight se detuvo sin solicitudes HTTP comerciales ni escrituras; no se aplicó un bypass ni se presentaron semillas como un recorrido E2E. Entrega real de correo, Firebase, OTP y pagos externos sigue sin certificar.

El informe integrado y las evidencias públicas están en el repositorio frontend, `docs/informes/validacion-integral-local-2026-11-09/`. Contraseñas, respuestas privadas y archivos de entorno no forman parte de Git. Estos resultados no son una aprobación de producción.
