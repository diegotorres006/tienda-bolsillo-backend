# Diagnóstico: Registro de Cliente por Niveles (patrón TaskRabbit) — N0 / N1 / N2

> Estado: **diagnóstico con decisiones de la sección 6 ya resueltas** (2026-08-12). Falta elegir el alcance final (sección 7) antes de pasar a plan de implementación.

---

## 1. Qué ya existe planificado (y qué no)

Antes de este documento ya existía trabajo de diagnóstico sobre "registro mínimo + progresivo" en esta misma carpeta:

- **`diagnostico_registro_minimo_progresivo.md`**: investigó el patrón TaskRabbit/Thumbtack en general y APIs ecuatorianas de validación de identidad (CipherByte, ApiConsult). Concluyó que el mayor beneficio del patrón es para **Proveedor** (6 pasos, 3 documentos) y que para **Cliente** "el ahorro real es más chico" porque ya es 1 solo flujo que activa directo (sección 4 de ese documento). Ese diagnóstico **no** definió niveles concretos para Cliente — dejó tres opciones abiertas y no se eligió ninguna todavía.
- **`registro_cliente_proveedor_to_be_taskrabbit_apiconsult.bpmn`**: modela un TO-BE donde el Cliente se registra con datos mínimos + cédula validada por ApiConsult y queda `ACTIVO` **de inmediato, sin PDF y sin aprobación admin** ("Cuenta Cliente ACTIVA — puede publicar solicitudes de inmediato (sin PDF)"). El único perfil que queda con gate de aprobación admin ahí es Proveedor (`PERFIL_INCOMPLETO` → revisión). **Esto es distinto de lo que se pide ahora**: el requerimiento nuevo sí exige que Cliente pase por aprobación admin antes de poder pedir/pagar/recibir. El patrón general (niveles, TaskRabbit) ya estaba explorado; el gate de aprobación para Cliente específicamente es nuevo y no estaba en ese TO-BE.
- **`registro_niveles_stakeholder.html`**: mockup visual comparando registro actual vs. por niveles (con variantes de "2 niveles" y "3 niveles"). Es un artefacto de comunicación con stakeholders del diagnóstico anterior, no una especificación aprobada.
- **Matriz CLAD** (`app/core/permissions.py`): pediste revisarla — aclaro qué es exactamente porque el nombre puede confundir. **No es una matriz de niveles de cliente.** Es la matriz de permisos internos (Crear/Listar/Actualizar/Deshabilitar) que gobierna qué puede hacer cada **rol de staff/admin** (`ADMIN_PLATAFORMA`, `ADMINISTRADOR`, `ADMIN_SEGURIDAD`, `SOPORTE_VENTAS`, `AUDITOR_SEGURIDAD`, `ANALISTA_NEGOCIO`) sobre recursos internos como `mesa_ayuda`, `usuarios_internos`, `configuracion_sistema`, etc. Es relevante para este diagnóstico porque define **quién internamente podría aprobar el alta de Nivel 1** — pero como se detalla en la Brecha G7, la ruta de aprobación de identidad hoy **no usa** esta matriz.

**Conclusión de este punto:** no existe ya una planificación aprobada de niveles de Cliente con las reglas que diste (N0 sin pedir/pagar/recibir, N1 con documentos+fecha nacimiento+aprobación admin, N2 con datos de perfil). Este documento la construye desde cero, contrastada contra el código real.

---

## 2. Especificación pedida, formalizada

| Nivel | Datos que pide | Quién aprueba | Desbloquea | No desbloquea |
|---|---|---|---|---|
| **N0** | Nombre + apellido, email, password, teléfono, aceptar T&C | Nadie (automático) | Navegar catálogo, ver todas las pantallas/funciones, modificar perfil, eliminar cuenta | Pedir, pagar, recibir paquetes |
| **N1** | Documentos habilitantes (cédula, como hoy) + fecha de nacimiento | Administrador (revisa y da el alta) | Pedir, pagar, recibir | — |
| **N2** | Foto de perfil, segundo nombre, apellido materno, sexo, direcciones de entrega | Nadie (automático, es solo completar perfil) | Perfil completo | — (no gatea funcionalidad nueva, según lo descrito) |

Tabla actualizada con las decisiones de la sección 6 (antes tenía dos puntos abiertos, G10 y G11, ya resueltos).

---

## 3. Estado AS-IS confirmado contra el código

### Backend

- **`Cliente`** (`app/models/Cliente.py`): ya tiene `fecha_nacimiento` (línea 41), `segundo_nombre` (línea 38) y `foto_perfil_id` (línea 62-64, FK a `Imagen`, alimentado hoy por `foto_perfil_base64` en el signup). **No tiene** un campo "segundo apellido" — usa la convención ecuatoriana `apellido_paterno`/`apellido_materno` (líneas 39-40). `numero_identificacion` es `NOT NULL` y único (línea 33-35).
- **`EstadoClienteEnum`** (`app/models/enums.py:41-43`, creado en migración 043): solo tiene `ACTIVO` e `INACTIVO`. **No existe un estado intermedio tipo `PENDIENTE`** para Cliente (sí existe para `Usuario` y para `Proveedor`, ver Brecha G1).
- **`Usuario`** (`app/models/Usuario.py`): ya tiene `acepta_terminos`, `acepta_uso_datos`, `fecha_aceptacion_terminos`, `fecha_aceptacion_datos` (líneas 26-29), obligatorios en el signup actual. El requerimiento de N0 "aceptar términos" ya está resuelto a este nivel.
- **Flujo de signup real usado hoy** (`SignupService.register_customer`, `signup_service.py:246-566`, invocado vía `POST /auth/verify-and-register`): exige el documento de identidad (`COPIA_CEDULA`) **en el mismo request atómico** que crea `Usuario`+`Cliente`, después de un OTP de correo previo (`POST /auth/request-verification`). El `Cliente` nace directo en `estado=ACTIVO` (línea 422). Existe también `POST /signup/customer` (sin OTP, `signup.py:113-132`) pero el método Flutter que lo llama (`registerCustomerAsync` en `signup_service.dart`) no está conectado a ninguna pantalla — parece código muerto.
- **Aprobación de identidad ya existe y es reutilizable**: `SolicitudActualizacionIdentidad` (`app/models/SolicitudActualizacion.py`) + `IdentityUpdateService` (`identity_update_service.py`) ya implementan exactamente el patrón "staging + admin aprueba/rechaza" que N1 necesita, incluyendo el flag `es_registro_inicial`. Los 6 endpoints admin (`identity_updates.py`, prefijo `/admin/`) ya existen y funcionan (documentados con ejemplos cURL en `validacion_identidad_flow.md`). **Esta es la mejor noticia del diagnóstico: no hay que construir el mecanismo de aprobación desde cero**, solo adaptarlo.
- **Patrón DIP ya consistente**: `ISignupService`/`SignupService` e `IIdentityUpdateService`/`IdentityUpdateService` (interfaz en `services/interfaces/`, implementación en `services/`, factory `get_*_service()` inyectada con `Depends()`) son la plantilla a seguir para cualquier interfaz nueva. `DeunaService` es la excepción que rompe el patrón (no tiene interfaz) — no usarla de referencia.
- **Ningún gate de nivel/estado de Cliente protege pedir/pagar/recibir hoy.** `get_current_user` (`security.py:338-343`) solo bloquea `Usuario.estado == INACTIVO`. `get_client` (`security.py:365-374`) solo verifica que exista un `Cliente`, sin mirar `cliente.estado`. Búsqueda exhaustiva en `requests.py`, `offers.py`, `pagos.py` no encontró ningún chequeo de `EstadoClienteEnum` fuera de donde se asigna.

### Frontend (Flutter)

- **`RegistroClienteScreen`** (`registro_cliente_screen.dart`): wizard de 3 pasos (acceso → datos personales, incluida fecha de nacimiento y teléfono → documento de identidad + T&C) que hoy termina en OTP + creación atómica de la cuenta. No hay hoy forma de crear cuenta sin documento.
- **No existe ningún concepto de nivel/tier/onboarding progresivo en el código Flutter** (búsqueda exhaustiva sin resultados). Es terreno nuevo.
- **Único uso de estado de cliente en UI es cosmético**: `isActivo` en `request_detail_screen.dart:670` solo pinta un ícono de "verificado", no bloquea ningún botón de pedir/pagar/recibir.
- **Widgets reutilizables que ya calzan con N1/N2**: `DocumentUploadWidget` (subida de PDF/fotos, ya usado 3 veces), `IdentityUpdateWidget` (banner "en revisión" + formulario, ya usado en editar perfil de cliente y proveedor), `ProfileAvatarEditor` (foto de perfil, ya usado en ambos perfiles). No hay que diseñar UI nueva de cero para estas partes.
- **`EditarPerfilScreen`** (cliente): en la práctica hoy solo **género y foto** son editables — nombre completo y fecha de nacimiento se muestran en `StrictReadOnlyField` aunque el backend ya soporta guardarlos. Para N2 hay que desbloquear campos en la UI, no solo confiar en que el backend los acepta.
- **No existe pantalla admin en la app para revisar `solicitudes_actualizacion_identidad`.** El único screen de soporte (`mesa_ayuda_screen.dart`) solo maneja reclamos/devoluciones de transacciones — y su propio comentario en código admite que ese mismo problema ya ocurrió una vez ahí: *"Los reclamos y las devoluciones se venían registrando sin que existiera pantalla para atenderlos — solo se resolvían llamando la API a mano."* Hoy la aprobación de identidad tiene el mismo problema: solo se opera con cURL directo.

---

## 4. Brechas de operación detectadas

Numeradas por severidad/orden de bloqueo, no por el orden en que se mencionaron arriba.

### G1 — No existe un eje de "nivel de registro" en el modelo de datos
`EstadoClienteEnum` (ACTIVO/INACTIVO) es un eje distinto ("cuenta habilitada/deshabilitada por soporte"), no "en qué nivel de onboarding está". Hay que decidir cómo modelar N0/N1/N2: ¿un campo nuevo `nivel_registro`? ¿derivarlo de señales existentes (`fecha_nacimiento IS NULL` + `SolicitudActualizacionIdentidad.estado`)? Esto es una decisión de modelado que condiciona todo lo demás.

### G2 — `numero_identificacion` es obligatorio y único en `Cliente` hoy, pero N0 no lo pide
Hoy `Usuario` y `Cliente` se crean **juntos**, en el mismo INSERT, y `Cliente.numero_identificacion` es `NOT NULL` (`Cliente.py:33-35`). Tu N0 no incluye número de cédula. Dos caminos, ninguno trivial:
- **(a)** Crear `Cliente` recién en N1, dejando N0 como un `Usuario` sin `Cliente` asociado todavía. Rompe el supuesto 1:1 que usa `get_client()` (`security.py:365-374`, hoy devuelve 404 si no hay `Cliente`) — cualquier pantalla que dependa de "soy cliente" fallaría en N0 tal como está el código hoy.
- **(b)** Crear `Cliente` en N0 con `numero_identificacion` nullable temporalmente. Relaja una constraint de unicidad que hoy protege contra duplicados de cédula.

### G3 — Ningún gate de pedir/pagar/recibir existe, ni backend ni frontend
Habría que construirlo desde cero en los tres flujos (solicitudes, ofertas/pagos, entregas), en `requests.py`/`offers.py`/`pagos.py` y en las pantallas correspondientes de Flutter.

### G3-bis — Precedente sin resolver: el mismo patrón ya está roto para Proveedor
`EstadoProveedorEnum.PENDIENTE` se asigna al crear un proveedor (`signup_service.py:715`, `proveedor_service.py:207`) y la documentación existente asume que bloquea el envío de ofertas. Pero no encontré **ningún** chequeo de `proveedor.estado` en `offer_service.py` ni en `offers.py` antes de crear una oferta (`offers.py:84-100` solo valida que el proveedor tenga locales configurados). Si esto se confirma, **un proveedor en `PENDIENTE` ya puede enviar ofertas hoy**, pese a la regla de negocio documentada. Antes de construir el mismo patrón para Cliente, vale la pena confirmar y corregir este caso — si no, el gate nuevo de Cliente puede tener el mismo agujero por el mismo motivo (se guarda el estado pero nadie lo consulta).

### G4 — El flujo de registro real hoy es atómico: documento obligatorio en el mismo request que crea la cuenta
Hay que partir `verify-and-register`/`register_customer` en dos momentos reales: uno sin documento (N0) y otro que lo pide después con la cuenta ya existente (N1). Nota aparte: `POST /signup/customer` (el otro endpoint que si acepta esto sin OTP) tiene su contraparte Flutter (`registerCustomerAsync`) sin usar en ninguna pantalla — confirmar si se reutiliza o se retira antes de construir sobre él, para no mantener dos flujos de signup vivos sin necesidad.

### G5 — No está definido si N0 mantiene la verificación de correo (OTP)
El flujo real hoy pasa por OTP de email antes de crear la cuenta. Tu descripción de N0 no lo menciona. Cambia qué endpoint conviene reusar/adaptar.

### G6 — No existe pantalla admin para aprobar identidad; hoy es 100% manual con cURL
Si N1 depende de que "el administrador revise los datos y dé el alta", y no se construye una pantalla para eso, la aprobación seguirá siendo trabajo manual con cURL — mismo problema que ya se vivió una vez con reclamos (`mesa_ayuda_screen.dart`), documentado en su propio comentario de código.

### G7 — La aprobación de identidad no usa la matriz CLAD; usa un rol hardcodeado
`identity_updates.py:58-65` (`_require_admin`) exige literalmente `RolUsuarioEnum.ADMINISTRADOR`, no la matriz CLAD (`require_permission`) que sí usan `soporte.py`, `banners.py`, `parametros_sistema.py`, `metrics.py`. `permissions.py:5-6` documenta esto explícitamente como *"migración pendiente"*. Esto importa directamente para tu requerimiento: el rol `SOPORTE_VENTAS` ya tiene el permiso `mesa_ayuda: LISTAR/ACTUALIZAR` en la matriz CLAD (`permissions.py:66-73`) — el mismo recurso que usa la mesa de ayuda de reclamos — **pero no puede aprobar solicitudes de identidad hoy**, porque `identity_updates.py` no consulta esa matriz. Si "el admin de soporte" al que te refieres es el rol `SOPORTE_VENTAS`, hay que migrar `identity_updates.py` a `require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)`. Si es literalmente el rol `ADMINISTRADOR`, no hay problema — pero hay que decidirlo explícitamente antes de construir la pantalla de G6 apuntando al rol equivocado.

### G8 — La UI de editar perfil bloquea campos que el backend ya acepta
Solo género y foto son editables hoy en `EditarPerfilScreen`; nombre completo y fecha de nacimiento están en modo solo-lectura aunque `_save()` ya sabe enviarlos. N2 requiere desbloquear estos campos en la UI, no solo en el backend.

### G9 — "Segundo apellido" no existe como campo
El modelo usa `apellido_paterno`/`apellido_materno`. Asumo que tu pedido de N2 mapea a completar `apellido_materno`, pero no lo doy por hecho — confírmalo para no crear un campo redundante.

### G10 — Ambigüedad: ¿qué datos de "Nivel 2" viajan al admin junto con Nivel 1?
Dijiste: *"cuando el usuario envíe los documentos y la fecha de nacimiento se le envían los datos de usuario del nivel uno y nivel dos al administrador"* — pero también describiste Nivel 2 (foto, segundo nombre/apellido) como algo que el cliente hace **después** de que el admin ya dio el alta. Esto es contradictorio tal como está escrito: ¿Nivel 2 debe estar disponible para llenar **antes** del alta (y por eso se manda junto a Nivel 1 a revisión), o es estrictamente posterior y la frase solo agrupó ambos niveles por error? Necesito que aclares el orden real antes de diseñar el flujo de aprobación.

### G11 — "El resto de los datos que se necesitan para completar el registro" (N2) no está enumerado
El modelo `Cliente` tiene además `sexo`, `direcciones` (relación `clientes_direcciones`), y para persona jurídica todo el bloque de representante legal. No sé cuáles de estos cuentan como "completar el registro" en N2 sin que me lo confirmes — prefiero preguntar antes que inventar el alcance.

### G12 — El DIP para validación externa es terreno nuevo, sin código previo
No existe ningún cliente HTTP ni interfaz esbozada hacia ApiConsult/CipherByte — solo el dígito verificador local (`utils/identification.py:25,67`). El patrón DIP del resto del backend sirve de plantilla directa (ver sección 3). Aparte: el diagnóstico anterior ya señaló que sigue sin resolverse el cumplimiento LOPDP y el precio real de estos proveedores (`diagnostico_registro_minimo_progresivo.md`, sección 5) — no bloquea construir la interfaz hoy (con una única implementación "manual"), pero sí bloqueará activar la implementación externa el día que se firme el convenio.

---

## 5. Propuesta de diseño DIP (alto nivel, sin código todavía)

Siguiendo el patrón ya establecido (`ISignupService`/`SignupService`):

- Nueva interfaz, p.ej. `IIdentityValidationProvider`, con un método del tipo `validar(tipo_identificacion, numero_identificacion) -> ResultadoValidacion` (existe / coincide con el nombre / fuente de la validación).
- Implementación concreta **hoy**: `ManualIdentityValidationProvider` — no llama a ningún servicio externo; simplemente deja constancia de que ese dato queda pendiente de revisión humana, delegando en el flujo ya existente de `SolicitudActualizacionIdentidad` + aprobación admin (sin cambios a ese mecanismo).
- **El día que exista convenio**: `ApiConsultIdentityValidationProvider` (o `CipherByteIdentityValidationProvider`) implementando la misma interfaz, inyectada vía `Depends()` igual que `get_signup_service()`, sin tocar el resto del flujo de niveles ni la UI.
- Importante (ya lo señaló el diagnóstico anterior): esto **no reemplaza** la revisión humana del admin/soporte para dar el alta — ninguna API valida legitimidad de negocio o coincidencia biométrica sin costo adicional. El DIP resuelve solo el paso de "¿esta cédula/RUC existe y sus datos coinciden?", que hoy no existe en absoluto (ni manual ni automático, solo el dígito verificador).

---

## 6. Preguntas que bloqueaban el plan — RESUELTAS (2026-08-12)

| # | Pregunta | Decisión |
|---|---|---|
| **G2** | ¿`Cliente` se crea en N0 o recién en N1? | **`Cliente` se crea en N0**, con `numero_identificacion` nullable temporalmente hasta que llegue en N1. Mantiene el 1:1 Usuario-Cliente que asume `get_client()` en todo el backend. |
| **G5** | ¿N0 mantiene el OTP de correo? | **Sí, se mantiene.** Ya existe y funciona; evita cuentas con emails falsos desde el día 0. |
| **G7** | ¿"admin de soporte" = `SOPORTE_VENTAS` o `ADMINISTRADOR`? | **`SOPORTE_VENTAS` vía matriz CLAD.** Hay que migrar `identity_updates.py` de su chequeo hardcodeado (`_require_admin`) a `require_permission("mesa_ayuda", AccionCLAD.ACTUALIZAR)`, cerrando la "migración pendiente" que el propio código documenta. |
| **G10** | ¿N2 se llena antes o después del alta? | **Solo después del alta.** El payload que revisa el admin en N1 es solo N0+N1; N2 es una mejora de perfil que el cliente completa cuando quiera, una vez ya puede pedir/pagar/recibir. |
| **G9** | ¿"segundo apellido" = `apellido_materno`? | **Sí.** Reusa el campo existente en `Cliente` (`apellido_paterno`/`apellido_materno`), sin crear campo nuevo. |
| **G11** | ¿Qué campos exactos completan N2? | **Foto de perfil + segundo nombre + apellido materno + sexo + direcciones de entrega.** (Nota: `sexo` hoy ya se captura en el Paso 2 del wizard vigente — al mover su captura a N2 hay que confirmar si se sigue pidiendo en el registro de N0/N1 o se retira de ahí, para no duplicar el dato en dos momentos del flujo. Punto a resolver en el plan de implementación, no bloquea el diagnóstico.) |
| **G3-bis** | ¿Corregimos también el bug de `Proveedor.estado` sin gate en ofertas? | **No, queda fuera de este esfuerzo.** Se documenta como hallazgo independiente (sección 4, G3-bis) para atenderlo en otra tarea aparte — no se resuelve como parte de este trabajo de Cliente. |

---

## 7. Opciones de alcance

Con las decisiones de la sección 6 ya tomadas, el trabajo real que falta definir es solo **cuánto entra en el primer plan de implementación**:

1. **N0 + N1 completos en un solo plan** (creación de `Cliente` en N0 con cédula nullable, OTP mantenido, split del signup atómico en dos pasos, reutilización de `SolicitudActualizacionIdentidad`, migración de `identity_updates.py` a CLAD/`SOPORTE_VENTAS`, pantalla admin nueva para aprobar, gate real de pedir/pagar/recibir en backend y frontend). **N2 se deja para un plan/HU separado inmediatamente después** — coherente con que N2 ya quedó desacoplado en el tiempo (G10) y con la regla del proyecto de no mezclar varias historias de usuario en una sola implementación.
2. **N0 + N1 + N2 en un solo plan**, sin separarlo en dos entregas.

**Recomiendo la opción 1**: N1 (documentos + aprobación + desbloqueo de pedir/pagar/recibir) es la parte de mayor riesgo técnico (toca signup atómico, permisos, y un gate nuevo en 3 flujos críticos) y merece su propio plan y validación antes de sumarle N2, que es aditivo y de bajo riesgo (solo campos de perfil opcionales, sin tocar flujos de dinero/pedidos).
