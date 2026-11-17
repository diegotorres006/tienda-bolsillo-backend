# tienda bolsillo - Acceso al VPS Hostinger
Actualizado: 17/11/2026 (America/Guayaquil).

## Estado confirmado
Acceso SSH directo logrado desde PowerShell de Windows al VPS 45.82.73.44, usuario root, servidor identificado en las capturas como srv1944540. La evidencia final muestra el prompt root@srv1944540:~# tras conectar con la clave privada local id_ed25519.

La validación de este informe se basa en las capturas proporcionadas por el usuario. No se realizó otra conexión al VPS ni una auditoría del servidor para elaborar la documentación.

## Preparación necesaria: clave SSH y contraseña root
### Registro de la clave pública
Se agregó al panel de Hostinger la clave pública ED25519 del equipo local, identificada como user@Daniel-G. En VPS > Ajustes > Claves SSH se abrió el formulario Añadir clave SSH, se pegó el contenido completo de id_ed25519.pub y se guardó. La captura de la lista confirma que la clave quedó registrada.

El formulario vacío documenta dónde se realiza el registro, no demuestra por sí solo que se haya guardado. La confirmación está en la captura 07 y en la coincidencia posterior de huellas en el VPS. La clave privada id_ed25519 permanece en Windows y se usa con ssh -i; no se carga al panel. No fue necesario generar otra clave después de verificar las huellas.

### Cambio de contraseña root
Fue necesario cambiar la contraseña de root desde VPS > Ajustes > Ajustes principales > Cambia la contraseña root, usando Actualizar contraseña. Se realizó para poder iniciar sesión como root en la consola web del VPS. El panel confirmó el cambio y después se obtuvo una sesión root en la consola.

La captura 08 muestra el formulario utilizado con la contraseña oculta. Este documento no registra el valor anterior ni el nuevo. La contraseña de la cuenta Hostinger y la contraseña de root del sistema operativo son distintas. Cambiar root afecta a quienes usan esa contraseña; debe comunicarse por el canal autorizado del equipo.

Este cambio permitió entrar por consola web, pero no solucionó por sí solo SSH: la configuración PermitRootLogin no seguía bloqueándolo. El acceso SSH final utiliza la clave privada y mantiene deshabilitada la autenticación por contraseña.

## Qué sucedió y qué se resolvió
1. En los intentos anteriores hubo timeout por conexión directa al puerto 22. También se utilizó un servidor puente en otra etapa; no es necesario en la conexión final documentada.
2. En la sesión del 17/11 el servidor respondió por SSH, pero devolvió Permission denied (publickey). Esto ya era un problema de autenticación, no un timeout.
3. Se registró id_ed25519.pub en el panel. Para conectar se usa la pareja privada id_ed25519, sin .pub. El intento con -i id_ed25519.pub produjo un error de permisos al tratar la clave pública como identidad privada; cambiar sus permisos no solucionaba el rechazo original.
4. La consola web exigía credenciales del sistema operativo. Las credenciales de la cuenta Hostinger no equivalen a las del usuario root del VPS. Se cambió la contraseña root desde el panel y se inició sesión en la consola web.
5. Las huellas ED25519 del archivo público local y de /root/.ssh/authorized_keys coincidían. El archivo de claves ya contenía la clave; no fue necesario generar otra.
6. sshd -T mostró pubkeyauthentication yes, pero permitrootlogin no. El archivo principal tenía PermitRootLogin yes en la línea 124; el Include de la línea 12 cargaba antes /etc/ssh/sshd_config.d/50-cloud-init.conf, que tenía PermitRootLogin no en su línea 2.
7. Se cambió esa directiva a PermitRootLogin prohibit-password. La validación final devolvió permitrootlogin without-password, nombre equivalente aceptado por OpenSSH. Se recargó el servicio y la conexión directa funcionó.

## Configuración resultante
Archivo: /etc/ssh/sshd_config.d/50-cloud-init.conf

```text
PasswordAuthentication no
PermitRootLogin prohibit-password
```

La salida efectiva confirmada para root es without-password. Se permite su autenticación mediante clave pública, manteniendo deshabilitada la autenticación por contraseña. El yes del archivo principal no prevalecía sobre el valor leído antes desde el archivo incluido.

## Comando de conexión actual (Windows PowerShell)
```powershell
ssh -o IdentitiesOnly=yes -i "$env:USERPROFILE\.ssh\id_ed25519" root@45.82.73.44
```

Archivo público que se registra en el servidor: C:\Users\User\.ssh\id_ed25519.pub.
Archivo privado que permanece en la computadora: C:\Users\User\.ssh\id_ed25519.
No adjuntar ni compartir la clave privada. Este informe no contiene contraseñas, claves privadas ni tokens.

## Procedimiento de diagnóstico y cambio aplicado
En PowerShell:
```powershell
ssh-keygen -lf "$env:USERPROFILE\.ssh\id_ed25519.pub"
```

En la consola web del VPS, con sesión root:
```bash
sshd -T | grep -E 'permitrootlogin|pubkeyauthentication|authorizedkeysfile'
ssh-keygen -lf /root/.ssh/authorized_keys
grep -nEi '^[[:space:]]*(Include|PermitRootLogin|Match)' /etc/ssh/sshd_config
grep -RnEi '^[[:space:]]*(PermitRootLogin|Match)' /etc/ssh/sshd_config.d/
```

Para una intervención futura, guardar una copia fechada del archivo antes de editarlo, sin sobrescribir copias anteriores. La copia de respaldo fue indicada durante la resolución, pero no hay una captura que confirme su existencia.
```bash
cp -p /etc/ssh/sshd_config.d/50-cloud-init.conf "/etc/ssh/sshd_config.d/50-cloud-init.conf.bak.$(date +%Y%m%d%H%M%S)"
nano /etc/ssh/sshd_config.d/50-cloud-init.conf
```

Cambiar únicamente PermitRootLogin no por PermitRootLogin prohibit-password. Conservar PasswordAuthentication no. No borrar las claves existentes de authorized_keys.

Validar antes de recargar:
```bash
sshd -t && sshd -T | grep permitrootlogin
```
Si no hay errores y aparece prohibit-password o without-password:
```bash
systemctl reload ssh
```
Mantener la consola web abierta hasta confirmar una nueva sesión desde PowerShell. No reiniciar el VPS ni restablecer el firewall para resolver este caso.

## Evidencias
- 01-diagnostico-servidor.png: autenticación por clave habilitada, root bloqueado y huella del servidor.
- 02-clave-local.png: huella del archivo público de Windows coincidente con la del servidor.
- 03-archivo-responsable.png: Include y directivas que identifican la restricción en 50-cloud-init.conf.
- 04-validacion-y-recarga.png: without-password y recarga del servicio sin error visible.
- 05-conexion-confirmada.png: conexión directa y prompt root del VPS.
- 06-formulario-clave-ssh.png: formulario usado para añadir la clave pública.
- 07-clave-ssh-registrada.png: clave ED25519 user@Daniel-G registrada en el panel.
- 08-cambio-contrasena-root.png: formulario del cambio de contraseña root, con el valor oculto.
Las capturas se conservan completas y sin alteración. Los mensajes UFW BLOCK son registros de conexiones bloqueadas por el firewall; su aparición en consola no invalida el inicio de sesión mostrado.

## Alcance y pendientes
- Resuelto: acceso directo por SSH al VPS con la clave local indicada.
- No se realizó despliegue, actualización del backend, migración de PostgreSQL ni cambio de datos como parte de esta resolución de acceso.
- El acceso conseguido no demuestra por sí solo que el backend remoto tenga los últimos cambios ni que sus migraciones estén aplicadas. Verificar esos puntos por separado antes de desplegar.
- La configuración la administra un archivo de cloud-init. Si se reinstala o reprovisiona el VPS, volver a comprobar la configuración efectiva; no se verificó aquí su persistencia frente a esos procesos.
- Los cambios de código anteriores siguen el flujo rama-pasantes; cualquier merge a main requiere la indicación del usuario. Este informe no acredita un commit ni un despliegue nuevo.

PDF: [Acceso_VPS_Hostinger_actualizado_2026-11-17.pdf](Acceso_VPS_Hostinger_actualizado_2026-11-17.pdf).
