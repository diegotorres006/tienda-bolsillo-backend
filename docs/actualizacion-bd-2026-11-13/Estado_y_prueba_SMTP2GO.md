# Actualización aplicada a mi_app_db y prueba local de SMTP2GO

Fecha: 13/11/2026. Proyecto: C:/Users/User/Documents/tiendabolsillo.

## Resultado final

Se actualizó la base ORIGINAL mi_app_db del servidor 100.96.1.2:5432, como precisó el usuario. La copia mi_app_db_pruebas_actualizadas también existe en ese servidor como ensayo auxiliar, pero NO es el destino final del backend local.

La configuración final de backend/src/backend/tdservice/staging.env es:

```env
DB_HOST=100.96.1.2
DB_PORT=5432
DB_NAME=mi_app_db
```

El frontend local conserva NEXT_PUBLIC_API_URL=http://127.0.0.1:8082. No se cambiaron sus componentes ni se publicó nada en HostGator o GitHub.

## Ejecución y conservación de datos

- Respaldo completo de la original creado antes de actualizar y restauración de ensayo local comprobada.
- 19 archivos de migración aplicados (102 a 119, incluidos los dos 112), después de ensayarlos en una copia.
- Se incorporaron las 11 tablas faltantes: la base tiene ahora 67 tablas.
- Se añadieron los campos de sesiones, contraseña, cifrado bancario, seguimiento del correo y suscripciones por local.
- Las 4 cuentas bancarias se convirtieron conservando sus IDs, verificando en memoria descifrado y hash sin exportar valores personales al informe.
- Se conservaron 31 usuarios, 23 clientes, 7 proveedores, 7 locales, 4 cuentas, 25 transferencias, 29 documentos, 24 solicitudes de actualización y 7 suscripciones.
- Las 5 solicitudes anteriores de recuperación de contraseña se eliminaron como parte de la migración 109. No se cambiaron las contraseñas de acceso de los usuarios.
- FREEMIUM tiene 45 días y se registraron los 7 bonos históricos. Los plazos ya concedidos a las suscripciones se conservaron.
- Se incorporaron el vínculo y la unicidad de suscripción por local, los avisos y el seguimiento del primer bono Premium.
- Los 60 modelos pasan sus selecciones de columnas. Usuarios, cuentas y suscripciones también se leyeron con SQLAlchemy y sus tipos reales.

## Comprobaciones del backend actual contra la original migrada

Se utilizó el cliente de pruebas de FastAPI contra la base remota a través de SSH. Se bloquearon correos, pagos y otras solicitudes externas, y se desactivaron semilla de administrador y trabajos automáticos.

| Comprobación | Resultado |
|---|---|
| GET /api/bancos/ | 200; 401 bancos |
| GET /api/categorias | 200 |
| GET /api/ubicaciones/provincias | 200; 24 provincias |
| CORS para http://localhost:3000 | Permitido en las respuestas comprobadas |
| Login con correo inexistente de prueba | 404 controlado; ya no hay error por columna faltante |
| Rutas business-email y business-register | Presentes en el backend actual; no se solicitó correo real |

El login exitoso de una cuenta existente y el registro completo con correo real no se acreditaron en esta intervención. No se creó ninguna cuenta real ni se realizaron pagos.

## Pruebas automatizadas

44 pruebas de correo, bono, alertas, cobro simulado e integración local pasaron con solicitudes externas bloqueadas. Las trazas smtp down pertenecen a fallos simulados esperados.

Un caso adicional de concurrencia PostgreSQL falló por su fixture: crea business_email_verifications usando 116, pero omite delivery_status y delivery_error de 119. No se modificó ese test ni se cuenta como aprobado. En la base migrada sí existen esos campos.

## OpenVPN y API publicada

En el servidor OpenVPN estaba conectado y PostgreSQL ya escuchaba en 127.0.0.1:5432 y 100.96.1.2:5432. No fue necesario reiniciar PostgreSQL ni el contenedor.

La API pública sigue usando una imagen antigua del backend. No se desplegó el backend nuevo ni se cambió el frontend publicado. Su modelo bancario aún consulta los campos antiguos que esta migración sustituye; esas funciones quedan incompatibles hasta actualizar esa API. Esto se advirtió antes de aplicar la actualización de la original. Las pruebas de este documento corresponden al backend actual de la carpeta local.

## Respaldo y recuperación

El respaldo actualizado de la original se conserva en Descargas/Respaldo_BD_pruebas_2026-11-13/mi_app_db_original_antes_actualizar_20261113.dump. El archivo respaldo_original.json contiene tamaño y SHA-256. No se guardó el dump en Git ni en public_html.

Las claves ACCOUNTS_ENCRYPTION_KEY y ACCOUNTS_HMAC_KEY existentes en staging.env se mantuvieron. Deben conservarse y utilizarse iguales si se despliega el backend en otro servidor para que las cuentas puedan descifrarse. No se incluyeron en esta documentación.

Para una recuperación, restaurar el respaldo en una base separada, verificarla y coordinar el cambio de conexión; no ejecutar una restauración destructiva a ciegas sobre la original. Las copias de ensayo se conservaron y no se borró ninguna base anterior.

## Cómo probar SMTP2GO localmente

El envío del código lo hace el backend por HTTPS hacia SMTP2GO. No necesita PHP ni subir el frontend a HostGator. La configuración local actual tiene SMTP_EMAIL_API_KEY con un valor de ejemplo; por eso todavía no se puede acreditar una entrega real.

1. En SMTP2GO, abre Sending > API Keys y obtén una clave para pruebas. Usa los permisos y límites adecuados; no la pegues en Git ni en el frontend.
2. En Sending > Verified Senders, confirma el remitente o el dominio que se usará en SMTP_EMAIL_FROM. SMTP2GO rechaza envíos desde remitentes no verificados.
3. En backend/src/backend/tdservice/staging.env configura el proveedor, la clave real y un remitente verificado:

```env
EMAIL_PROVIDER=smtp2go
SMTP_EMAIL_API_URL=https://api.smtp2go.com/v3/email/send
SMTP_EMAIL_API_KEY=REEMPLAZAR_POR_LA_CLAVE_REAL
SMTP_EMAIL_FROM=no-responder@tiendabolsillo.com
SMTP_EMAIL_FROM_NAME=tienda bolsillo
```

El remitente anterior es utilizable únicamente si está autorizado en tu cuenta SMTP2GO.

4. Para probar sobre la base remota ya actualizada, usa DB_HOST=100.96.1.2, DB_PORT=5432 y DB_NAME=mi_app_db. Mantén OpenVPN conectado en tu PC. En esta intervención se validó el servidor por SSH porque tu PC no tenía una dirección VPN activa. La copia local tb_ensayo_20261113 queda solo como ensayo auxiliar.
5. Mantén SEED_ADMIN_ENABLED=false, FIREBASE_ENABLED=false y BACKGROUND_WORKERS_ENABLED=false para evitar inicializaciones o trabajos ajenos a la prueba. El nombre de la variable de workers es plural: BACKGROUND_WORKERS_ENABLED.
6. En frontend/.env.local usa NEXT_PUBLIC_API_URL=http://127.0.0.1:8082. No coloques la API key en variables NEXT_PUBLIC.
7. Inicia el backend en PowerShell dentro de backend/src/backend/tdservice:

```powershell
.\.venv\Scripts\python.exe -m uvicorn tdservice:app --app-dir src --env-file staging.env --host 127.0.0.1 --port 8082
```

8. En otra terminal, dentro de frontend, ejecuta pnpm run dev. Reinicia ambos procesos si cambias sus archivos de entorno.
9. Con un correo propio autorizado para recibir la prueba, abre Crear cuenta Mi Negocio, completa sus datos y solicita el código una sola vez. Este paso sí envía un correo real; no se ejecutó durante esta intervención.
10. Comprueba la petición POST /api/auth/business-email/request y su respuesta con email y challenge. La respuesta inicial no demuestra que el correo ya se entregó: el envío ocurre en segundo plano.
11. Comprueba /api/auth/business-email/status para ese email y challenge. sent significa aceptación por el proveedor, no confirmación de llegada al buzón. failed debe mostrar el error correspondiente y permitir reintento. No compartas los tokens de challenge ni los códigos en capturas públicas.
12. Revisa Activity en SMTP2GO y el buzón de entrada/spam del destinatario. Introduce el código recibido y confirma que el backend lo valida. Si solo quieres comprobar el correo, puedes detenerte antes del envío final del formulario de negocio.
13. Prueba también código incorrecto, código vencido, reenvío y fallo del proveedor, evitando envíos masivos. Nunca habilites un código universal como 1234 para esta prueba.

Para una comprobación sin entrega a buzones puedes usar Sandbox Mode en una API key de pruebas. Ese modo permite revisar la solicitud al proveedor, pero no sustituye la comprobación real de recepción.

## Fuentes oficiales del proveedor

- API y remitentes verificados: https://developers.smtp2go.com/docs/getting-started
- Creación y uso de API keys: https://developers.smtp2go.com/reference/authentication
- Endpoint de envío: https://developers.smtp2go.com/docs/send-an-email

## Pendientes finales

- Conectar OpenVPN en el PC e iniciar/reiniciar el backend para que cargue la configuración final.
- Configurar una API key real y un remitente autorizado de SMTP2GO; actualmente la clave local es un valor de ejemplo.
- Comprobar una entrega real autorizada y el flujo completo de verificación/registro. No se envió ningún correo real.
- Actualizar la API pública antigua si se quiere que use el esquema actual.
- Actualizar el fixture del caso adicional de concurrencia y repetir ese caso.
