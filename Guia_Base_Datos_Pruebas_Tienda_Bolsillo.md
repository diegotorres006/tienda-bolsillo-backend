# Base local de pruebas de Tienda Bolsillo

Actualización: 20 de noviembre de 2026.

## Qué prepara este procedimiento

Una base PostgreSQL 17 en Docker, accesible únicamente desde `127.0.0.1:5432`. No usa VPN ni producción. No cambia el frontend, `staging.env`, las claves de cifrado ni la base anterior `tb-formulario-pruebas` en el puerto 15432.

Se carga [un SQL base sin datos](docs/base-de-datos/2026-11-20-esquema-base-local.md). El arranque no necesita el respaldo binario. Después se aplican todas las migraciones desde la 034. La preparación exige al menos hasta la 126 y conserva los archivos que comparten número. Se cargan catálogos y dos usuarios ficticios.

## 1. Preparación

Inicia Docker Desktop. El script exige un socket local o un named pipe y detiene la operación si el contexto efectivo usa TCP o SSH. Si `DOCKER_CONTEXT` está definido, prevalece sobre `DOCKER_HOST`. Desde la raíz de tu copia del backend:

```powershell
Set-Location C:\Users\User\Documents\tiendabolsillo\backend
```

No necesitas volver a clonar ni regresar a un commit anterior. El script debe estar junto a `database`, `src` y `test`. Conserva el código actual: incluye las migraciones 114 y 115, necesarias para las suscripciones por local.

## 2. Validar sin crear ni borrar bases

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Levantar-Base-Pruebas.ps1 -ValidateOnly
```

Comprueba archivos y disponibilidad de migraciones, sin conectarse a Docker. No certifica que todos los SQL puedan ejecutarse: eso se comprueba al preparar el entorno.

## 3. Crear la base

Antes de cambiar de base, detén el backend con Ctrl+C en su terminal. Puedes dejar el frontend abierto.

Primera preparación:

```powershell
.\Levantar-Base-Pruebas.ps1
```

Reconstruir un entorno creado previamente por este mismo script:

```powershell
.\Levantar-Base-Pruebas.ps1 -Reset
```

**`-Reset` elimina el contenedor `tienda-bolsillo-postgres-test` y su volumen anónimo, perdiendo sus datos de pruebas.** No elimina `tb-formulario-pruebas`, otros contenedores ni bases remotas. Una etiqueta de propiedad evita eliminar un contenedor homónimo creado por otra herramienta. Si tienes un contenedor antiguo sin esa etiqueta, el script se detendrá: no lo borres sin revisar y respaldar sus datos.

El script comprueba el puerto 5432 y se detiene si está ocupado; no detiene otros servicios. Descarga PostgreSQL antes de eliminar un entorno anterior.

Proceso:

1. Carga el SQL base en una transacción y aborta ante errores.
2. Aplica las migraciones 034–126 de esta versión, y las posteriores presentes en el repositorio. El esquema base todavía requiere reconciliar 034–036.
3. Antes de la 069 carga las ubicaciones iniciales que esa migración necesita.
4. Carga el catálogo bancario depurado, sectores, categorías y parámetros. Omite vínculos del seeder a proveedores históricos inexistentes.
5. Crea cliente y proveedor de prueba, salvo que se indique `-SkipTestUsers`.
6. Prueba INSERT, SELECT, UPDATE y DELETE en una tabla temporal; verifica `suscripciones.local_id` y el plan gratuito de 45 días.

Si falla, conserva el contenedor para diagnosticar. No continúes probando la web como si la preparación hubiera terminado correctamente.

```powershell
docker logs tienda-bolsillo-postgres-test
```

## 4. Conexión local del backend

| Dato | Valor |
|---|---|
| Host | `127.0.0.1` |
| Puerto | `5432` |
| Base | `mi_app_db` |
| Usuario PostgreSQL | `admin` |
| Contraseña local | `PostgresSecure123!` |

Estas credenciales son públicas de desarrollo; no deben utilizarse en producción.

Cuando la preparación termine correctamente, respalda tu `staging.env` fuera de Git y cambia **solo** estas cinco líneas en `src/backend/tdservice/staging.env`:

```dotenv
DB_HOST=127.0.0.1
DB_PORT=5432
DB_NAME=mi_app_db
DB_USER=admin
DB_PASSWORD=PostgresSecure123!
```

Mantén tus valores de JWT, claves de cifrado bancario, Firebase y CORS. No regeneres las claves después de guardar información cifrada. Mantén `CORS_ALLOWED_ORIGINS=http://localhost:3000`.

En una terminal donde ya hayas definido `$env:DB_*`, esas variables pueden prevalecer sobre `--env-file`. Usa una terminal nueva sin esas variables, o actualízalas para que coincidan con el archivo.

Con el entorno Python del proyecto ya instalado:

```powershell
Set-Location C:\Users\User\Documents\tiendabolsillo\backend\src\backend\tdservice
.\.venv\Scripts\python.exe -m uvicorn tdservice:app --app-dir src --env-file staging.env --host 127.0.0.1 --port 8082
```

Abre `http://127.0.0.1:8082/docs`. Una respuesta 405 en `/` no significa que el backend esté apagado.

La API actual requiere credenciales válidas de Firebase al importar el servicio. Esta preparación de PostgreSQL no sustituye esa configuración. Para registrar cuentas nuevas con entrega real del código también necesitas configurar SMTP2GO y un remitente autorizado.

## 5. Usuarios funcionales

| Correo | Contraseña | Rol |
|---|---|---|
| `cliente@example.com` | `Test1234!` | Cliente final N1 aprobado |
| `proveedor@example.com` | `Test1234!` | Proveedor con matriz en Cuenca |

Tienen correo verificado. Su acceso no demuestra que funcione el envío de correo. **No son usuarios administrativos ni sirven para entrar al CPanel**; el usuario PostgreSQL `admin` tampoco es una cuenta web. Para CPanel usa una cuenta interna con el rol correspondiente.

El seeder crea el proveedor y su local directamente: no reproduce el registro completo ni garantiza una suscripción activa para ese proveedor. Los casos de suscripciones deben preparar sus propias condiciones o usar la prueba aislada indicada abajo.

## 6. Comprobaciones manuales

```powershell
docker ps --filter "name=tienda-bolsillo-postgres-test"
docker exec tienda-bolsillo-postgres-test psql -U admin -d mi_app_db -c "SELECT id,email,estado FROM usuarios WHERE email LIKE '%@example.com';"
docker exec tienda-bolsillo-postgres-test psql -U admin -d mi_app_db -c "SELECT column_name FROM information_schema.columns WHERE table_schema='public' AND table_name='suscripciones' AND column_name='local_id';"
```

Desde la carpeta del servicio, una prueba adicional de suscripciones usa un esquema aislado y lo elimina al terminar:

```powershell
$env:TEST_POSTGRES_URL = 'postgresql+psycopg://admin:PostgresSecure123!@127.0.0.1:5432/mi_app_db'
.\.venv\Scripts\python.exe -m unittest discover -s tests -p test_local_subscriptions_postgres.py -v
```

Para comprobar frontend → backend → base, conserva `NEXT_PUBLIC_API_URL=http://localhost:8082` en el frontend y abre `http://localhost:3000`. Comprueba las solicitudes en F12 → Red y contrasta los datos guardados con SQL. Una prueba CRUD básica no certifica los cuatro pasos, permisos entre negocios, doble envío, rollback, correo ni pagos reales.

## 7. Detener, eliminar o volver a la base anterior

Solo detener, conservando los datos:

```powershell
docker stop tienda-bolsillo-postgres-test
```

Volver a encender:

```powershell
docker start tienda-bolsillo-postgres-test
```

Eliminar el entorno y sus datos:

```powershell
.\Levantar-Base-Pruebas.ps1 -Stop
```

El nombre `-Stop` se conserva por compatibilidad, pero **elimina**, no solo detiene. La red Docker queda disponible para reutilizarla.

Para volver a la base anterior, detén la API, restaura los cinco valores DB_* de tu respaldo de `staging.env` y reinicia. La base anterior utiliza el puerto 15432 y no se modifica mediante este script. No ejecutes migraciones completas de nuevo sobre esa base existente.

## Cambios y estado de verificación

- Corregida la interpolación de `${LASTEXITCODE}` en PowerShell.
- PostgreSQL 17, carga transaccional del SQL base sin datos y migraciones 034–126 en la versión actual.
- Catálogos ordenados, prueba CRUD con UPDATE y verificaciones de suscripciones.
- Comprobación previa del puerto y protección del contenedor por etiqueta.
- Añadida validación sin Docker y aclarados borrado, CPanel, correo y Firebase.
- La corrección del paquete no modifica la configuración activa ni ejecuta `-Reset`. La restauración completa debe registrarse con su resultado cuando se ejecute; no se considera aprobada por validar la sintaxis.
- Verificación del 09/11/2026: analizador de sintaxis aprobado; simulación con Docker sustituido por una función de prueba aprobada para el recorrido completo, ubicación del seeder geográfico antes de 069, parada ante fallo de restauración/migración y rechazo a eliminar un contenedor ajeno. Estas pruebas no ejecutaron PostgreSQL ni certifican la restauración real.
