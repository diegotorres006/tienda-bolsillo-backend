# Registro integral en una base descartable

**Fecha:** 20 de noviembre de 2026.

El [runner de registro](../../src/backend/tdservice/tests/run_fullstack_e2e.py) conecta el formulario de Mi Negocio en JSDOM con FastAPI y PostgreSQL por loopback. Captura el OTP en un sumidero HTTP local; no usa SMTP, pasarelas, workers de correo ni Firebase reales.

## Preparar la prueba

1. Crear una base PostgreSQL 17 **nueva y descartable**, con nombre `tb_e2e_*` y un puerto publicado solo en `127.0.0.1`. Cargar el [esquema base y las migraciones](../base-de-datos/2026-11-20-esquema-base-local.md), además de los catálogos. No cargar usuarios, respaldos con filas ni credenciales reales.
2. Crear un token aleatorio de 32 caracteres hexadecimales y registrar el comentario de esa base como `tb-e2e:<token>`. Pasar ese token al runner en `E2E_DB_TOKEN`. El runner no crea el marcador ni acepta un valor diferente.
3. Definir `DB_HOST=127.0.0.1`, `DB_PORT`, `DB_NAME`, `DB_USER` y `DB_PASSWORD` con los valores de la base ficticia. Si el frontend no está en la carpeta hermana `tiendabolsillo-frontend`, indicar su ruta local con `E2E_FRONTEND_DIR`. Deben estar disponibles las dependencias del backend y Node.js 24 con las del frontend.
4. Ejecutar desde el backend, con su entorno Python local:

   ```powershell
   python src/backend/tdservice/tests/run_fullstack_e2e.py
   ```

El runner comprueba el marcador antes de iniciar la API y antes de limpiar. La API y el frontend reciben configuración sintética, no la configuración heredada de otras cuentas. El test web solo permite las operaciones de escritura del registro y el inicio de sesión en la API local; no sigue redirecciones.

La API hija reserva y conserva su propio socket de loopback. El runner consulta salud solo cuando el hijo publica ese puerto en el directorio temporal y confirma que el proceso sigue vivo antes de iniciar la prueba web.

El identificador de la cuenta se deriva del correo ficticio que genera el runner, no de los IDs devueltos por el frontend. Tras la prueba, descartar la base incluso si el runner falla. Este procedimiento no es una herramienta de limpieza de bases compartidas.

## Resultado del 20 de noviembre

El recorrido pasó con la API y PostgreSQL reales en loopback. El formulario recibió un OTP capturado localmente, mantuvo su prueba al volver un paso y completó los cuatro pasos de registro. Se guardaron los siete documentos ficticios, el negocio quedó pendiente de revisión y el usuario inició sesión. La suscripción inicial fue **FREEMIUM, 45 días**. Reutilizar la prueba de verificación devolvió `400`.

Se comprobó que la limpieza dejó en cero las filas de usuarios, proveedores, documentos, cuentas, verificación OTP e historial OTP. Las tres tablas de pagos de pasarela también quedaron vacías. Se retiró el contenedor. Una segunda ejecución extendió este mismo runner con una prueba temporal de [CPanel, aviso de aprobación y apertura del pago sobre el mismo expediente](2026-11-20-aprobacion-a-pago.md#ensayo-integrado-del-mismo-expediente). El comando publicado arriba sigue ejecutando solo el registro en JSDOM. La [apertura del aviso en Edge](2026-11-20-aprobacion-a-pago.md#comprobación-con-edge-sobre-la-exportación-web) se verificó por separado; ninguna ejecución usó staging.
