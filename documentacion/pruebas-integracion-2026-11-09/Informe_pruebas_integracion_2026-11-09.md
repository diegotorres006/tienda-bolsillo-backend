# Informe de pruebas: frontend, backend y PostgreSQL

**Fecha:** 9 de noviembre de 2026 (America/Guayaquil). **Proyecto:** `C:\Users\User\Documents\tiendabolsillo`.

## Resultado

La comunicacion local y la persistencia de la solicitud de identidad se comprobaron con datos ficticios. Pasaron 136 pruebas del frontend, la revision de tipos, 56 pruebas existentes del backend (incluidas 5 de PostgreSQL en un esquema aislado), una regresion nueva del seeder y 59 comprobaciones API/PostgreSQL. Estos conteos corresponden a conjuntos distintos, no a 252 escenarios unicos de usuario.

**La Definition of Done completa NO se marca aprobada.** Hay cinco defectos/limitaciones pendientes, uno corregido en el paquete y dependencias externas sin certificar. El alta completa desde navegador con OTP no termino; el expediente persistido se creo mediante API y luego se comprobo en el CPanel.

## Entorno y limites

- Frontend `http://localhost:3000`; API `http://127.0.0.1:8082`; base `mi_app_db` en PostgreSQL 17, `127.0.0.1:5432`, contenedor `tienda-bolsillo-postgres-test`.
- Se verifico la configuracion efectiva local y se respaldo la base antes de escribir datos. Respaldo fuera del material publicable: `backend/.git/codex-backups/antes-pruebas-20261109.dump`.
- No se modifico produccion, HostGator ni GitHub. No se enviaron correos reales, notificaciones push ni pagos. No se cambiaron roles o permisos administrativos.
- Se restauraron los valores originales del nombre comercial, nombre del local y direccion tras probar las actualizaciones.
- Se conservaron una solicitud PENDIENTE, una cuenta PENDIENTE_VERIFICACION y siete documentos ficticios para revisar. No aprobar estos documentos como si fueran reales.
- El intento que se revirtio consumio identificadores: REQ-2 y documentos desde ID 2 son normales; los huecos de secuencia no representan registros huerfanos.

## Comprobaciones principales

| Area | Resultado y alcance |
|---|---|
| Conexion y catalogos | Bancos, categorias, provincias, cantones y parroquias: HTTP 200 con datos. |
| Autenticacion | Cliente/proveedor locales: 200. Clave incorrecta: 401. Campos/correo invalidos: 422. Sin token o token invalido: rechazados. |
| Permisos | Cliente no modifica proveedor/local, no lee direccion privada ni banca ajena; proveedor no lee revisiones administrativas. |
| Persistencia | Dos PUT actualizan la misma fila del proveedor. Direccion y horarios JSON se verifican por SQL y mediante un GET nuevo. |
| Tributarios | RUC invalido e inicio de actividad igual al nacimiento o futuro: rechazados sin crear cuentas, expedientes o documentos. |
| Banca | Banco inexistente rechazado. Numero, titular e identificacion cifrados en reposo; hash de 64 caracteres. La cuenta pendiente no se publica para pagos. |
| Rollback por peticion | Un disparador temporal provoco un error al guardar un documento despues de iniciar el expediente. API respondio 500 y no quedaron cuenta, solicitud ni documentos parciales. Disparador y funcion eliminados al terminar. |
| Doble envio | Dos POST concurrentes: 201 y 409; una sola solicitud, una cuenta y siete documentos. |
| Relaciones | FK bancaria rechaza banco inexistente y mantiene el valor previo. Consulta de documentos sin expediente: cero huerfanos. No constituye auditoria exhaustiva de todas las tablas. |
| Wizard web | Cuatro pasos alcanzados hasta vista previa; validacion de obligatorios, fechas, horarios y banca. Avanzar/retroceder conserva valores y adjuntos en esa sesion. |
| Responsive | Tributarios, locales y banca comprobados a 360 px; vista previa a 390 px; sin desborde horizontal. Capturas de escritorio y movil. No se certifica responsive completo del CPanel. |
| Teclado | Activacion por Enter del boton de editar banca comprobada. La suite incluye pruebas de foco/teclado; no se certifica una auditoria integral con lector de pantalla. |
| CPanel | Login real, contadores y listado recuperan el expediente creado en PostgreSQL; se detectaron fallos de documentos y consulta bancaria pendiente. |

## Defectos y fichas independientes

| Ficha | Estado | Prioridad | Hallazgo |
|---|---|---|---|
| [QA-001](issues/QA-001.md) | CORREGIDO | P1 | Correos ficticios .local impiden iniciar sesion |
| [QA-002](issues/QA-002.md) | PENDIENTE | P2 | Recargar el formulario pierde el borrador |
| [QA-003](issues/QA-003.md) | PENDIENTE | P2 | Un fallo final conserva cambios de peticiones anteriores |
| [QA-004](issues/QA-004.md) | PENDIENTE | P1 | CPanel abre documentos sin enviar autorizacion |
| [QA-005](issues/QA-005.md) | PENDIENTE | P2 | Mesa de Ayuda indica que no hay cuentas cuando hay una pendiente |
| [QA-006](issues/QA-006.md) | PENDIENTE | P3 | Etiqueta administrativa no distingue los roles del backend |

Los permisos restringidos del Dashboard son coherentes con el rol ADMINISTRADOR. La ficha QA-006 describe la etiqueta incorrecta, no una necesidad de ampliar permisos.

## Cambios realizados en esta ronda

1. Correos ficticios cambiados de `.local` a `example.com` en el seeder, el script y las guias del paquete. En PostgreSQL ya estaban corregidos al comenzar esta ronda.
2. Nueva prueba `test/db-tests/test_correos_seeder.py`, aprobada, para impedir que el paquete vuelva a crear correos rechazados por EmailStr.
3. Nuevo recorrido reproducible `test/db-tests/probar_integracion_local.py`: 59 comprobaciones, sin registrar tokens ni claves; falla con codigo distinto de cero si una comprobacion falla.
4. Informe, registros, resultados JSON y capturas guardados en esta carpeta del backend. No se modifico el codigo de producto del frontend ni sus estilos; los defectos pendientes no se corrigieron en esta ronda de pruebas.

## Pendientes y dependencias externas

- SMTP2GO conserva una clave sin el formato esperado. No se solicitaron OTP nuevos ni se enviaron mensajes. Alta web completa y entrega real del correo: BLOQUEADAS.
- Aprobacion/rechazo documental con documentos validos y sus notificaciones: NO EJECUTADOS. Los documentos usados aqui son ficticios y deben permanecer pendientes.
- Corte real de red durante el envio: NO EJECUTADO. Los casos automatizados con fallos simulados no equivalen a una prueba con desconexion real.
- Registro nuevo con correo ya registrado: la comprobacion real completa esta pendiente junto con el flujo OTP. No se envio un registro ni se alteraron cuentas para simularlo.
- Pagos reales, bancos, renovaciones externas, correo y push: fuera de esta ronda. La suite de suscripciones usa una pasarela falsa y un esquema PostgreSQL aislado.
- Recuperacion tras recarga, transaccion global, documentos del CPanel, consulta bancaria administrativa y etiqueta del rol: fichas QA-002 a QA-006.
- Los Issues estan preparados en archivos separados; NO se publicaron en GitHub. La aceptacion del equipo y el cierre del Issue principal siguen pendientes.

## Criterios de aceptacion

| Criterio | Estado |
|---|---|
| Cuatro pasos en escritorio y movil | COMPROBADO hasta vista previa; envio final web pendiente de OTP. |
| Persistencia y consistencia | COMPROBADAS para el expediente y sus relaciones; limitacion entre peticiones en QA-003. |
| Evidencias y resultados documentados | CUMPLIDO: capturas, JSON, registros y este informe. |
| Cada defecto tiene Issue independiente | FICHAS PREPARADAS; falta publicarlas en el repositorio. |
| No existen bloqueos criticos del flujo principal | NO CUMPLIDO: revision de adjuntos del CPanel y alta web completa pendientes. |
| Automatizacion relevante | CUMPLIDA parcialmente: suites existentes, regresion del seeder y recorrido API local. |
| Definition of Done | PENDIENTE; no cerrar la tarea como terminada. |

## Estado final de los datos locales

Tres usuarios, un proveedor, un local, una cuenta pendiente, una solicitud pendiente y siete documentos ficticios. Los cambios de nombre y direccion usados para probar PUT se restauraron. Cero disparadores QA activos. La prueba PostgreSQL de suscripciones elimino su esquema temporal.

## Repetir las pruebas

Frontend, desde `frontend`:

```powershell
pnpm.cmd test
pnpm.cmd run typecheck
```

Regresion del seeder, desde `backend`:

```powershell
.\src\backend\tdservice\.venv\Scripts\python.exe -m unittest discover -s test/db-tests -p test_correos_seeder.py -v
```

Recorrido API, con backend iniciado y conectado a una base local recien preparada, sin solicitudes previas:

```powershell
.\src\backend\tdservice\.venv\Scripts\python.exe .\test\db-tests\probar_integracion_local.py
```

El recorrido conserva un expediente de evidencia y se niega a ejecutarse otra vez si ya hay solicitudes: no borra datos automaticamente. Para repetirlo, usar otro entorno local limpio o reconstruir conscientemente el contenedor de pruebas despues de respaldarlo. `-Reset` elimina sus datos. No ejecutar contra produccion.

## Evidencias visuales seleccionadas

### Registro vacio: errores por campo

![Registro vacio: errores por campo](capturas/01-registro-vacio-escritorio.jpg)

### Inicio igual al nacimiento: bloqueo

![Inicio igual al nacimiento: bloqueo](capturas/04-fecha-inicio-igual-nacimiento.jpg)

### Horario invalido: bloqueo

![Horario invalido: bloqueo](capturas/06-horario-invalido.jpg)

### Vista previa en escritorio

![Vista previa en escritorio](capturas/08-vista-previa-escritorio.jpg)

### Vista previa en movil de 390 px

![Vista previa en movil de 390 px](capturas/09-vista-previa-movil-390.jpg)

### Locales en movil de 360 px

![Locales en movil de 360 px](capturas/10-locales-movil-360.jpg)

### Banca en movil de 360 px

![Banca en movil de 360 px](capturas/12-banca-movil-360.jpg)

### Tributarios en movil de 360 px

![Tributarios en movil de 360 px](capturas/13-tributarios-movil-360.jpg)

### Tras recarga: acceso desde la aplicacion

![Tras recarga: acceso desde la aplicacion](capturas/14-recarga-pierde-borrador.jpg)

### Dashboard: un expediente pendiente

![Dashboard: un expediente pendiente](capturas/15-dashboard-expediente-pendiente.jpg)

### Listado del CPanel: una solicitud y siete adjuntos

![Listado del CPanel: una solicitud y siete adjuntos](capturas/16-cpanel-solicitud-visible.jpg)

### Documento abierto sin autorizacion

![Documento abierto sin autorizacion](capturas/18-documento-sin-autorizacion.jpg)

### Mesa de Ayuda: estado vacio pese a cuenta pendiente

![Mesa de Ayuda: estado vacio pese a cuenta pendiente](capturas/19-banca-pendiente-cpanel.jpg)

## Detalle de las 59 comprobaciones API/PostgreSQL

| Caso | Estado | Evidencia |
|---|---|---|
| Login proveedor@example.com | APROBADO | HTTP 200; esperado [200] |
| Login cliente@example.com | APROBADO | HTTP 200; esperado [200] |
| Catalogo /api/bancos/ | APROBADO | HTTP 200; esperado [200] |
| Catalogo no vacio /api/bancos/ | APROBADO | Elementos=401 |
| Catalogo /api/categorias | APROBADO | HTTP 200; esperado [200] |
| Catalogo no vacio /api/categorias | APROBADO | Elementos=19 |
| Catalogo /api/ubicaciones/provincias | APROBADO | HTTP 200; esperado [200] |
| Catalogo no vacio /api/ubicaciones/provincias | APROBADO | Elementos=24 |
| Catalogo /api/ubicaciones/provincias/1/cantones | APROBADO | HTTP 200; esperado [200] |
| Catalogo no vacio /api/ubicaciones/provincias/1/cantones | APROBADO | Elementos=15 |
| Catalogo /api/ubicaciones/cantones/1/parroquias | APROBADO | HTTP 200; esperado [200] |
| Catalogo no vacio /api/ubicaciones/cantones/1/parroquias | APROBADO | Elementos=36 |
| Login con clave incorrecta | APROBADO | HTTP 401; esperado [401] |
| Login sin campos | APROBADO | HTTP 422; esperado [422] |
| Login correo invalido | APROBADO | HTTP 422; esperado [422] |
| Dominio .local rechazado | APROBADO | HTTP 422; esperado [422] |
| Sin token no leer proveedor | APROBADO | HTTP 403; esperado [401, 403] |
| Token invalido rechazado | APROBADO | HTTP 401; esperado [401, 403] |
| Consultar perfil propio | APROBADO | HTTP 200; esperado [200] |
| Cliente no modifica proveedor | APROBADO | HTTP 403; esperado [403] |
| Cliente no modifica local | APROBADO | HTTP 403; esperado [403] |
| Cliente no consulta direccion ajena | APROBADO | HTTP 403; esperado [403] |
| Cliente no consulta banca privada ajena | APROBADO | HTTP 403; esperado [403] |
| Proveedor no accede a revisiones admin | APROBADO | HTTP 403; esperado [403] |
| CORS permite frontend local | APROBADO | HTTP 200 |
| CORS rechaza origen no permitido | APROBADO | HTTP 400 |
| Actualizar nombre comercial A | APROBADO | HTTP 200; esperado [200] |
| Actualizar nombre comercial B | APROBADO | HTTP 200; esperado [200] |
| Nombre persistido sin duplicar proveedor | APROBADO | Dos PUT, una fila de proveedor |
| Actualizar categorias validas | APROBADO | HTTP 200; esperado [200] |
| Categoria inexistente rechazada | APROBADO | HTTP 400; esperado [400, 404, 422] |
| Fallo de categorias conserva relaciones | APROBADO | Conteo antes/despues |
| Actualizar local existente | APROBADO | HTTP 200; esperado [200] |
| Guardar direccion y horario JSON | APROBADO | HTTP 200; esperado [200] |
| SQL confirma direccion y horario | APROBADO | Lectura independiente desde PostgreSQL |
| GET nuevo recupera horario guardado | APROBADO | HTTP 200 |
| Geografia invalida rechazada | APROBADO | HTTP 404; esperado [400, 404, 422] |
| Direccion conserva referencia tras error | APROBADO | Sin cambio tras rechazo |
| Identidad vacia rechazada | APROBADO | HTTP 400; esperado [400, 422] |
| Inicio igual al nacimiento rechazado | APROBADO | HTTP 400; esperado [400, 422] |
| Inicio futuro rechazado | APROBADO | HTTP 400; esperado [400, 422] |
| RUC invalido rechazado | APROBADO | HTTP 422; esperado [400, 422] |
| Banco inexistente rechazado | APROBADO | HTTP 404; esperado [400, 404, 422] |
| Documentacion faltante rechazada | APROBADO | HTTP 422; esperado [400, 422] |
| Archivo no permitido rechazado | APROBADO | HTTP 422; esperado [400, 422] |
| Cliente no envia identidad de proveedor | APROBADO | HTTP 403; esperado [403] |
| Validaciones fallidas no crean filas | APROBADO | Sin cuentas, solicitudes o documentos nuevos |
| Fallo SQL inducido en documento | APROBADO | HTTP 500; esperado [500] |
| Rollback API elimina escritura parcial | APROBADO | Cuenta, solicitud y documentos mantienen el conteo anterior |
| Doble envio concurrente no duplica | APROBADO | HTTP [201, 409] |
| Un solo expediente y una cuenta | APROBADO | {'solicitudes_actualizacion_identidad': 1, 'cuentas': 1, 'documentos': 7} |
| Solicitud propia recuperable | APROBADO | HTTP 200; esperado [200] |
| Cuenta propia recuperable | APROBADO | HTTP 200; esperado [200] |
| Cuenta pendiente de revision | APROBADO | PENDIENTE_VERIFICACION |
| Datos bancarios cifrados en reposo | APROBADO | Comparacion sin mostrar datos ni claves; HMAC de 64 caracteres |
| Cliente no obtiene cuenta privada del proveedor | APROBADO | HTTP 403; esperado [403] |
| Cuenta pendiente no se publica para pagos | APROBADO | Cuenta aun no aprobada |
| FK bancaria y rollback SQL | APROBADO | Banco inexistente rechazado sin alterar cuenta |
| No hay registros huerfanos de documentos | APROBADO | Consulta LEFT JOIN |
