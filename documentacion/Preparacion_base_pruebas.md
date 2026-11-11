# Preparación de la base local de pruebas - 06/11/2026

Destino verificado: contenedor `tb-formulario-pruebas`, PostgreSQL 17, puerto publicado únicamente en `127.0.0.1:15432`, base `tiendabolsillo_pruebas`.

## Trabajo completado

- El usuario restauró solo la estructura del respaldo y aplicó las migraciones 034 a 079.
- Se verificó que el bloque 080 a 113 no había empezado, y que no había cuentas bancarias ni transferencias.
- Se guardó el respaldo `antes-migraciones-080.dump` y se aplicaron las 35 migraciones pendientes en orden. Registro: `migraciones.log`.
- Se cargó el catálogo depurado de 401 bancos, sustituyendo la mezcla anterior de 389 nombres, sin cuentas que dependieran de ellos.
- Se cargaron dos sectores y 19 categorías. Se omitieron los enlaces del seeder a proveedores de ejemplo inexistentes; no se crearon negocios de muestra.
- Se completaron parámetros faltantes y se activaron las categorías de productos.
- Catálogos finales: 24 provincias, 222 cantones, 1.254 parroquias, 401 bancos, dos sectores y 19 categorías. Sin nombres bancarios duplicados ni categorías huérfanas.
- Se compararon las 55 tablas de los modelos actuales: sin tablas ni columnas faltantes y sin valores enum requeridos ausentes.
- `staging.env` apunta al destino local de pruebas. Se sustituyeron valores de plantilla de JWT y de las dos claves bancarias por claves nuevas exclusivas para pruebas. No se incluyen sus valores en esta documentación.
- Se comprobó el formato de claves, que las claves bancarias son distintas, el cifrado/descifrado de un texto ficticio, nonce aleatorio y hash de búsqueda. No se insertaron cuentas para estas comprobaciones.
- Archivo Firebase presente en la ubicación esperada. Su envío de notificaciones no se probó.

## Estado y límites

El backend NO se inició durante esta preparación. La base está preparada para que el usuario intente arrancarlo y compruebe la API.

Falta configurar `SMTP_EMAIL_API_KEY` con una clave válida del servicio de correo. El registro completo con OTP no puede aprobarse mientras no se pruebe el envío y recepción del código.

La compatibilidad se comprobó con los archivos que existen actualmente en la carpeta del proyecto. En esa copia, las migraciones disponibles terminan en 113 y el modelo de suscripción sigue asociado al proveedor; no aparecen las migraciones 114/115 de suscripciones por local descritas en la entrega anterior. No se reintrodujeron ni se cambiaron esas reglas durante la preparación de la base del formulario.

No se modificó el código fuente del backend o del frontend. Las pruebas pendientes son arranque completo, validaciones HTTP, registro e identidad con los cuatro pasos, persistencia, permisos, errores y transacciones en el recorrido real.

## Arranque a cargo del usuario

```powershell
Set-Location "C:\Users\User\Documents\tiendabolsillo\backend\src\backend\tdservice"
.\.venv\Scripts\python.exe -m uvicorn tdservice:app --app-dir src --env-file staging.env --host 127.0.0.1 --port 8082
```

Después comprobar `http://127.0.0.1:8082/docs` y una consulta real de catálogo. Que la documentación abra no acredita por sí sola la persistencia del formulario.
