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
| `SEED_ADMIN_ENABLED` | `true` | No importa ni ejecuta el seed administrativo. |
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
