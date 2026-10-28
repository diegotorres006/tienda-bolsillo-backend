# Suspensión voluntaria de cuenta

> Implementado el 2026-08-13 en la rama `feat/suspender-cuenta-hu`.
> Estrategia elegida: **reactivación automática al iniciar sesión** ("hibernar").

## Por qué existe

La única salida que tenía un usuario era `DELETE /profile/account`, irreversible por diseño:
reescribe el email y reemplaza el password por un hash aleatorio. Quien solo quería una pausa
tenía que destruir su cuenta.

## Historia de Usuario

**Como** cliente o proveedor, **quiero** suspender temporalmente mi cuenta en lugar de
eliminarla, **para** dejar de recibir actividad sin perder mi identidad, mi historial ni mi
nivel de registro, y poder retomarla cuando quiera.

```gherkin
Escenario: Suspender la cuenta sin actividad viva
  Dado que soy un usuario ACTIVO sin transacciones pendientes,
        sin entregas en curso y sin solicitudes/ofertas activas
  Cuando confirmo "Suspender mi cuenta"
  Entonces mi estado pasa a SUSPENDIDO_VOLUNTARIO
  Y se revocan mis sesiones y se borran mis dispositivos FCM
  Y mis nombres, email, cédula, teléfonos y direcciones quedan INTACTOS
  Y dejo de aparecer en listados públicos

Escenario: Suspensión bloqueada por actividad viva
  Dado que tengo una transacción PENDIENTE o una entrega en curso
  Cuando intento suspender mi cuenta
  Entonces recibo 409 con el motivo concreto
  Y mi estado sigue siendo ACTIVO

Escenario: Retomar la cuenta
  Dado que mi cuenta está SUSPENDIDA
  Cuando me autentico con mis credenciales de siempre
  Entonces mi cuenta vuelve a ACTIVO
  Y la app me avisa que fue reactivada
  Y conservo mi nivel de registro (N0/N1) y todo mi historial

Escenario: Suspender NO es eliminar
  Dado que mi cuenta está SUSPENDIDA
  Entonces sigo pudiendo eliminarla definitivamente
  Y una cuenta ya eliminada NUNCA puede pasar a SUSPENDIDA
```

## Decisiones de diseño

**Un valor de enum nuevo, no `INACTIVO` reutilizado.** `INACTIVO` ya significa dos cosas
distintas y no distinguibles en BD: cuenta eliminada+anonimizada (`account_deletion_service`) y
staff interno deshabilitado por un admin (`admin_usuario_service`). Un tercer significado
encima haría imposible saber si una cuenta se puede retomar.

**El sufijo `_VOLUNTARIO`** deja espacio a un `SUSPENDIDO_ADMIN` futuro (suspensión punitiva,
donde el usuario no puede auto-reactivarse) sin volver a tocar el tipo Postgres.

**La reactivación vive en el login, no en `get_current_user`.** Ese último corre en cada
request y no debe tener efectos de escritura. Además `get_current_user` **rechaza** el estado
suspendido: la suspensión revoca los refresh tokens, pero un access token ya emitido sigue
siendo criptográficamente válido hasta que expira, y sin ese chequeo se podría seguir operando
con él.

**Se reusan las condiciones de bloqueo de la eliminación.** Pausar la cuenta a mitad de una
entrega deja a la contraparte igual de bloqueada que borrarla. `check_blocking_conditions`
recibió un parámetro `accion` para que el mensaje diga "suspender" o "eliminar" según el caso,
en vez de duplicar las seis consultas.

**Los listados filtran por el estado del usuario, no apagando sus locales.** Si se mutara
`LocalProveedor.estado`, al reactivar no se sabría cuáles estaban apagados por decisión del
propio proveedor. Filtrar en la consulta es inherentemente reversible.

## Cambios

| Archivo | Qué cambió |
|---|---|
| `app/models/enums.py` | `EstadoUsuarioEnum` += `SUSPENDIDO_VOLUNTARIO` |
| `app/models/Usuario.py` | columna `fecha_suspension` |
| `database/migrations/073_suspension_voluntaria_de_cuenta.sql` | valor de enum + columna |
| `app/services/account_suspension_service.py` | servicio nuevo (suspender / reactivar) |
| `app/services/interfaces/account_suspension_service.py` | interfaz, siguiendo el patrón DIP |
| `app/services/account_deletion_service.py` | `check_blocking_conditions(..., accion=)` |
| `app/core/exceptions.py` | `AccountSuspensionBlockedError` |
| `app/core/exception_handlers.py` | mapeo a 409 |
| `app/api/v1/profile.py` | `POST /profile/account/suspend` |
| `app/services/login_service.py` | reactiva y reporta `cuenta_reactivada` |
| `app/core/security.py` | `get_current_user` rechaza el estado suspendido |
| `app/repository/store_repository.py` | excluye locales de proveedores suspendidos |
| `lib/screens/suspend_account_screen.dart` | pantalla nueva |
| `lib/service/auth_service.dart` | `suspendAccount()` + `cuentaReactivada` |
| `lib/app/routes.dart` | ruta `/account/suspend` |
| `lib/screens/edit_{customer,provider}_profile_screen.dart` | entrada, **antes** de "Eliminar cuenta" |
| `lib/screens/login_screen.dart` | aviso al reactivar |

La tarjeta de suspender se ubicó deliberadamente **antes** que la de eliminar: la salida
reversible debe leerse primero que la irreversible.

## Validaciones hechas

- Backend levanta: 194 rutas, `POST /api/profile/account/suspend` registrado.
- `AccountSuspensionBlockedError` mapeado a 409; `LoginResponse` expone `cuenta_reactivada`.
- `flutter analyze` limpio sobre los 6 archivos Dart tocados.

## Pendiente / riesgos

- **Sin prueba funcional contra base de datos.** El backend no tiene tests (0 archivos
  `test_*.py`), así que el ciclo suspender → login → reactivar no se ejecutó de punta a punta.
- **Migración 073 sin correr** contra el dump real. Salta el número 072 a propósito: lo ocupa
  la rama `feat/suspender-cuenta` (anonimización), todavía sin mergear. Un hueco es inofensivo;
  una colisión de número no.
- El filtro de listados se aplicó a `get_stores_with_filters`. Si aparecen otros listados
  públicos de proveedores, necesitarán el mismo filtro.
- No existe suspensión administrativa (`SUSPENDIDO_ADMIN`); el enum ya deja el espacio.
