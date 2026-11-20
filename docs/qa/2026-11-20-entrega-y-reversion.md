# Preparación de entrega y reversión del backend

**Fecha:** 20 de noviembre de 2026 · **Estado:** ensayado en local con Docker Compose y un servicio de prueba; no ejecutado en staging ni en el VPS.

## Requisitos para el responsable de la entrega

- Configurar `PROD_SSH_KNOWN_HOSTS` como variable protegida de tipo archivo, con la clave del host verificada por otro canal. La CI no obtiene claves del host por su cuenta y se detiene si falta la configuración.
- Declarar `PROD_COMPOSE_PROJECT`, `PROD_COMPOSE_SERVICE` y `PROD_COMPOSE_FILES` a partir del Compose **que está ejecutándose**. Los archivos deben indicarse con rutas absolutas y en el orden real, separados por `:`. No incluir la sobreescritura que crea el script (`compose.tdservice-release.json`). El procedimiento exige un solo contenedor activo para ese servicio y no gestiona despliegues iniciales o múltiples réplicas.
- Disponer de Python 3 y Docker Compose con `config --hash`, `config --format json`, `run --pull never` y `up --no-build`. El job usa la configuración activa del servicio; si no coincide el hash de Compose, se detiene en lugar de adoptar otra configuración.
- Proveer [la configuración de tdservice en tiempo de ejecución](2026-11-20-configuracion-runtime.md). La imagen ya no incluye los JSON locales de configuración y Firebase.
- Aplicar y verificar las migraciones pertinentes con el procedimiento autorizado. Además del [preflight 122/126](../base-de-datos/2026-11-20-preflight-recordatorios.md), el candidato comprueba que puede leer las columnas del historial OTP de la [migración 125](../../database/migrations/125_business_email_verification_history.sql). Son consultas de solo lectura; no sustituyen una prueba de restauración de PostgreSQL.

## Qué comprueba el job manual

1. El [pipeline](../../gitlab-ci/common.yml) ejecuta las pruebas de la herramienta de entrega antes del build. El build publica la referencia por digest y la imagen lleva la revisión exacta del commit. El job requiere ese artefacto del mismo pipeline.
2. El [script de entrega](../../scripts/release_tdservice.py) comprueba que la instancia anterior está sana, que coincide el Compose declarado y que la imagen candidata corresponde a la revisión. Luego consulta el esquema, en una transacción de solo lectura y con la configuración del servicio candidato, **antes** de reemplazar el contenedor activo.
3. Conserva el ID anterior bajo una etiqueta local. Solo recrea el servicio seleccionado, sin iniciar dependencias. Comprueba que el contenedor usa la nueva imagen, el hash y la lista ordenada de archivos Compose esperados, y que responden `/api/health` y `/api/health/subscriptions`.
4. Si la comprobación falla, intenta recuperar la imagen anterior, verifica su ID, los archivos Compose, el hash y `/api/health`, y deja la entrega como fallida. Si la etiqueta anterior se movió, usa la etiqueta local preservada. No hace `down`, no borra volúmenes y no revierte ni aplica migraciones.

## Configuración del job de staging

El job manual de staging está disponible en `development` y `main`. Toma `release-image.txt` del build del mismo pipeline. Las ejecuciones sobre este servicio se serializan por entorno. Staging y producción comparten el procedimiento de activación y reversión, pero no el archivo de confianza SSH, las credenciales ni los valores de Compose. El responsable debe comprobar que el entorno protegido de staging admite el job manual de `main`.

| Variable | Valor requerido en staging |
|---|---|
| `STAGING_SSH_KNOWN_HOSTS` | Variable protegida de tipo **archivo** con las claves del salto y del destino, verificadas por otro canal. Usa `[host]:puerto` para el salto si no escucha en 22. |
| `STAGING_SSH_PRIVATE_KEY` | Identidad autorizada para los dos saltos, como variable protegida. No se usa ningún agente SSH. |
| `STAGING_JUMP_HOST`, `STAGING_JUMP_PORT`, `STAGING_JUMP_USER`, `STAGING_INTERNAL_HOST` | Datos de conexión del entorno. Se conserva el mismo usuario para el salto y el destino; el destino escucha en 22. |
| `STAGING_COMPOSE_PROJECT`, `STAGING_COMPOSE_SERVICE`, `STAGING_COMPOSE_FILES` | Identidad del servicio **activo** y archivos absolutos en su orden real, separados por `:`. No incluir la sobreescritura del procedimiento. |

El [script de staging](../../scripts/deploy_staging.sh) exige ambas entradas de confianza antes de abrir SSH y usa la misma configuración estricta para salto y destino. Pasa el digest y la revisión completos al script compartido. Ya no edita el Compose base, no reinicia sus dependencias y no se basa en un directorio o etiqueta implícitos. La preparación del esquema, el acceso al registro desde staging y la salud de la instancia anterior siguen siendo requisitos.

## Promoción de la misma imagen a producción

| Paso en `main` | Evidencia requerida |
|---|---|
| Compilar una vez | El build emite `release-image.txt` con el digest. La imagen identifica el commit completo mediante su etiqueta OCI. |
| Validar en staging | Solo una entrega exitosa emite `staging-release.txt` con ID del pipeline, SHA y digest. Un fallo, incluso con reversión verificada, no genera constancia. |
| Autorizar la entrega | El responsable aprueba por separado la prueba funcional del mismo digest, el respaldo y la ventana de cambio. |
| Promover manualmente | Producción exige ambos artefactos del mismo pipeline. Si faltan o no coinciden exactamente, no abre SSH. No recompila ni usa `latest` como alternativa. |

Un ensayo en `development` no habilita producción. La caducidad de ambos archivos se configura en siete días; si ya no están disponibles, no copiarlos de otro pipeline. La constancia depende de los controles de acceso de GitLab: indica que la validación técnica terminó correctamente, no es una firma ni demuestra que ese contenedor siga activo en staging.

## Si no se confirma la recuperación

No repetir el job. La carpeta `compose.tdservice-release.lock` conserva `recovery.json`: proyecto, servicio, IDs, referencia local anterior y estado previo de la sobreescritura propia. Si aparece un contenedor ajeno durante el arranque, el script no lo sobrescribe con una reversión. Estas comprobaciones no sustituyen la coordinación: no ejecutar cambios manuales de Compose mientras está en curso una entrega.

El registro no contiene el Compose base ni variables de entorno. Un apagado forzoso no permite ejecutar la reversión automática. El operador debe reconciliar el contenedor y el archivo propio con ese registro, comprobar la salud y solo entonces liberar el bloqueo. Si se pierde el host, este registro local no reemplaza una copia externa del procedimiento ni un respaldo de datos.

## Evidencia y límites

Pasaron las 12 [pruebas de entrega](../../test/test_release_tdservice.py) con dobles, incluidas las regresiones de contenedores ajenos y recuperación con archivos Compose distintos.

Pasaron también las 5 [pruebas del job y el transporte de staging](../../test/test_staging_delivery.py), junto con las 12 de activación, en WSL y en un contenedor Alpine local sin red. Comprueban el digest y la revisión, las dos entradas SSH, el rechazo previo de argumentos inválidos y que un fallo remoto se propaga sin reintento. Una comprobación independiente con `ssh -G` confirmó que `ProxyJump` hereda el archivo de configuración estricto. No se validó el cliente del runner ni se usaron hosts o claves reales.

Con el control de promoción posterior pasaron 21 pruebas en WSL con dobles locales. Se rechazaron antes de SSH constancias ausentes, incompletas o de otro pipeline, SHA o digest. La prueba positiva comprobó que el mismo digest y SHA llegaron al transporte simulado de ambos entornos. En esta pasada el motor Docker local no estaba disponible, por lo que no se repitió la prueba en Alpine.

Se descargó una imagen sintética por digest desde un registro local y se ejecutaron cuatro escenarios con Docker Compose real:

| Escenario | Resultado |
|---|---|
| Candidato sano | Se activó la nueva imagen y respondieron ambos endpoints de salud. |
| Preflight de esquema rechazado | Se conservó el contenedor anterior. |
| Salud del candidato con respuesta `503` | Se recuperó la instancia anterior y se confirmó su salud. |
| Contenedor reemplazado por otro operador | No se sobrescribió el contenedor ajeno; quedó `recovery.json` para reconciliación. |

Ningún escenario inició el servicio dependiente. La salud se comprobó por HTTP; se simuló la consulta del esquema. No se probó la autenticación del registro, SSH, GitLab ni el Compose real de staging o producción. Antes de autorizar la publicación, ensayar la entrega y la reversión con el artefacto exacto en staging aislado.
