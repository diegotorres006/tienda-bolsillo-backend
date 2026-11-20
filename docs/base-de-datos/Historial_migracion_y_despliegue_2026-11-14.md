# Tienda Bolsillo | Historial de integración y despliegue

**Actualizado el 14 de noviembre de 2026.**

El backend actualizado ya está integrado en `main` de GitLab y la imagen `tdservice:97581490` está construida. Quedan pendientes la inspección de PostgreSQL de producción, la aplicación de las migraciones que falten y el despliegue en Hostinger. El último intento de acceso personal al VPS llegó a SSH a través de `pve`, pero terminó en `Permission denied (publickey)`.

## Entornos

| Entorno | Ubicación | Uso |
|---|---|---|
| Desarrollo local | Frontend en `localhost:3000`, backend en `127.0.0.1:8082` | Pruebas del formulario, API y portal administrativo. |
| PostgreSQL de pruebas | `100.96.1.2:5432`, base `mi_app_db`, por OpenVPN | Base de pruebas remota que se actualizó y verificó. |
| Producción | VPS Hostinger `45.82.73.44` | API y PostgreSQL 17. El último despliegue revisado muestra `postgres-container`, base `mi_app_db` y volumen `postgres_data`. |
| Sitio web | HostGator | El frontend Next.js se publica por separado. GitLab despliega el backend en Hostinger. |

El nombre `mi_app_db` aparece en los dos servidores. Antes de ejecutar SQL, identifica el servidor y el contenedor además del nombre de la base. El archivo `staging.env` del VPS es el que usaba producción en el despliegue revisado.

## Desarrollo, pruebas y correcciones

- PostgreSQL de pruebas respondía localmente en el servidor, pero al principio escuchaba solo en `127.0.0.1:5432`. Windows llegaba a la IP de OpenVPN por ping, pero la conexión TCP era rechazada. Se usó un túnel SSH temporal por el puerto local `15433`; desde Docker Desktop se consultó mediante `host.docker.internal:15433`. La consulta devolvió 401 bancos.
- Posteriormente se recuperó la conexión directa a `100.96.1.2:5432`. El usuario reportó que reiniciar el contenedor después de levantar la VPN ayudó a recuperar el acceso. Se confirmó la conexión al destino mediante `inet_server_addr()` e `inet_server_port()`.
- Abrir `/docs` solo confirmaba que FastAPI estaba levantado. Los registros de la API permitieron distinguir un `401` de autenticación de un `500` al consultar una base cuyo esquema no coincidía con el backend.
- El 13 de noviembre se respaldó la base remota de pruebas, se ensayó la restauración y se aplicaron 19 archivos de migración del bloque 102 a 119, incluidos los dos archivos numerados 112. Se añadieron 11 tablas y se preservaron las cuentas bancarias y sus transferencias al convertir los campos a formato cifrado. La migración 109 eliminó las solicitudes de recuperación de contraseña previas según el informe de esa intervención.
- Se verificó el envío con SMTP2GO usando el dominio remitente verificado. En la prueba local, SMTP2GO aceptó el envío, el endpoint de validación del código devolvió `200` y el registro de Mi Negocio terminó en **Pendiente de revisión**.
- El cierre de QA cubrió el registro completo, documentos, locales y horarios, cuentas bancarias, recuperación ante errores y permisos. Se verificaron 145 comprobaciones HTTP de autorización y ocho perfiles en el navegador. El menú se alineó con los permisos que ya concedía la API. Para un registro sin enviar, se acordó advertir al recargar y reiniciar sin persistir datos sensibles.
- Las pruebas locales y en el entorno de QA corresponden a esos entornos. El cierre incluye el detalle por criterio y las evidencias.

## Integración de GitHub a GitLab

| Paso | Resultado |
|---|---|
| Comparación inicial | ZIP de GitLab en `d122b2a0` y backend de GitHub en `e1f5c31`. |
| Parche | 78 archivos del backend, pruebas, migraciones y script de cifrado. Se aplicó primero sobre una copia del ZIP y se verificó su contenido. |
| Rama publicada | `fix/actualizar-backend-github`, commit `7460652a`. La comparación confirmó que el código del backend y los 123 archivos SQL de migraciones coinciden con GitHub. |
| Merge | Cambio integrado a `main` como `97581490`. |
| Construcción | `build_and_push` terminó con `Job succeeded` y publicó `tdservice:97581490` y `latest` con el mismo digest. |
| Publicación | Queda pendiente `deploy_production` para la imagen nueva. |

El [pipeline #3068510803](https://gitlab.com/Leo1690/tiendabolsillo/-/pipelines/3068510803) construyó la imagen en el [trabajo #18033372076](https://gitlab.com/Leo1690/tiendabolsillo/-/jobs/18033372076). El despliegue usa el usuario `paul-dev01`, el puerto SSH 22 y la carpeta `~/tdservice-stack`. Aplica el nuevo tag y arranca los servicios con Docker Compose. El respaldo y las migraciones de PostgreSQL se ejecutan por separado.

El registro del despliegue anterior, para `79231c9b`, confirma que GitLab llegó al VPS por SSH, descargó la imagen y vio PostgreSQL como `healthy`. Es evidencia de esa ejecución. La versión actualmente activa y el esquema actual del VPS siguen pendientes de inspección.

## Acceso a Hostinger

| Evidencia | Resultado |
|---|---|
| Consola web con `root` | Linux devolvió `Login incorrect`. |
| Windows directo al VPS | El ping respondió y `Test-NetConnection` al puerto 22 dio `TcpTestSucceeded: False`. La causa de esa diferencia de acceso sigue sin confirmarse. |
| Desde `pve` y desde Windows mediante `ProxyJump` | El VPS respondió por SSH y rechazó la autenticación con `Permission denied (publickey)`. |
| Clave `tiendabolsillo_hostinger_v2` | La clave pública registrada en Hostinger se cotejó con la de Windows. También se comprobó que el par privado/público local coincide. |

El punto pendiente es confirmar el usuario habilitado y verificar en Linux si la clave pública está autorizada para ese usuario. El registro de SSH del VPS puede indicar si el rechazo se debe a la configuración de `root`, a la autorización de la clave u otra condición de acceso. `user@Daniel-G` es el comentario de la clave. Una vez que el administrador confirme el usuario, desde PowerShell:

```powershell
ssh -J leonardo@186.4.240.226:2222 -o IdentitiesOnly=yes -i "$env:USERPROFILE\.ssh\tiendabolsillo_hostinger_v2" USUARIO_DEL_VPS@45.82.73.44
```

El puente solicita la contraseña de `leonardo` en `pve`. La autenticación del VPS utiliza la clave de Windows.

## Cómo retomar la migración

1. **Confirmar el acceso y el destino.** Solicitar al administrador un usuario autorizado y verificar los permisos sobre el stack y PostgreSQL. Confirmar el contenedor, base y versión de backend activa. Si el acceso personal queda pendiente, el administrador puede obtener el esquema desde su sesión.
2. **Identificar los cambios pendientes.** Obtener el historial de ejecución, si existe, y un export del esquema de producción. Contrastar tablas, columnas, índices y roles con el código integrado. Los archivos 114 a 119 están en GitLab. Su presencia en el repositorio no acredita que se hayan aplicado ni que sean el único tramo pendiente.
3. **Respaldar y ensayar.** Hacer una copia completa de producción, probar la restauración en una instancia aislada y ensayar allí el conjunto exacto de SQL. La base de QA sirve de referencia. El punto de partida de la migración es la base real de Hostinger y sus datos.
4. **Revisar cuentas y suscripciones antes de ejecutar.** Las versiones antiguas de 110 y 111 del ZIP borraban cuentas y transferencias al detectar columnas antiguas. Usar el código integrado y el script de conversión si hay cuentas heredadas. Si faltan 114 y 115, aplicar 114 primero. La 115 transforma suscripciones existentes por local, pide la API detenida durante el cambio y aborta si encuentra una suscripción sin local asignable.
5. **Aplicar y publicar en la ventana acordada.** Detener el backend según el plan ensayado, hacer el respaldo final y ejecutar las migraciones confirmadas en orden con `psql -v ON_ERROR_STOP=1`. Si falla un archivo, revisar qué se confirmó antes de continuar. Tras validar PostgreSQL, ejecutar `deploy_production` para la imagen del pipeline indicado.
6. **Comprobar producción.** Revisar `/api/health`, catálogos, login, verificación por correo, registro de Mi Negocio, documentos y suscripciones. Probar los flujos del móvil que usan la misma API y coordinar por separado la publicación del frontend web. Mantener identificado el tag anterior y el respaldo probado para recuperar el servicio si la actualización falla.

Comando de referencia para entregar únicamente la estructura, desde una sesión autorizada en el VPS:

```bash
docker exec postgres-container pg_dump -U admin -d mi_app_db \
  --schema-only --no-owner --no-privileges > mi_app_db_estructura.sql
```

## Evidencias en el proyecto

- [Actualización de PostgreSQL de pruebas](actualizacion-bd-2026-11-13/Documentacion_actualizacion_BD_remota_2026-11-13.pdf)
- [Estado y prueba de SMTP2GO](actualizacion-bd-2026-11-13/Estado_y_prueba_SMTP2GO.md)
- [Cierre de QA de registro y evidencias](../qa/Cierre_QA_registro_2026-11-14.md)
- [Guía histórica de publicación del backend y la base, en el repositorio frontend](https://github.com/PasanteUno/tiendabolsillo-frontend/blob/06fa876515d5f7eff4219227fd0c4dc03dc18e2f/docs/Guia_publicacion_backend_base_datos_2026-11-14.pdf).
- [Configuración de GitLab CI](../../gitlab-ci/common.yml)
