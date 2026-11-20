# TiendaBolsillo — Plan de cierre de 12 brechas operativas (orden de implementación)

**Oferta con evidencia flexible (HU-1) · Cuentas de sucursal, notas internas y traspaso de pedidos (HU-2)**
Documento de diagnóstico técnico + plan de implementación — versión Markdown, ordenada por secuencia de implementación no bloqueante (mismo contenido que `plan_matriz_sucursales_oferta.pdf`, reorganizado).

**Cómo leer este documento:** cada brecha se desarrolla con (a) el mecanismo técnico exacto (modelo de datos, endpoints, estados), (b) el *happy path* en formato Gherkin, (c) escenarios alternativos y (d) casos borde. El orden de las 4 fases y de las brechas dentro de cada una respeta las dependencias reales: nada de lo que aparece antes depende de algo que aparece después.

---

## Resumen ejecutivo — las 12 brechas, en orden de implementación

| Fase                   | #  | Brecha detectada                                    | Mecanismo que la cierra                                                                  | Precedente (patrón probado)                              |
| ---------------------- | -- | --------------------------------------------------- | ---------------------------------------------------------------------------------------- | --------------------------------------------------------- |
| **rec1 — HU-1** | 10 | PDF/precio estructurado en conflicto                | Precio estructurado = fuente de verdad; adjunto = respaldo                               | Sourcing events de SAP Ariba/Coupa (RFQ B2B)              |
| **1 — HU-1**    | 11 | PDF sin límite de tamaño                          | Reusar la política de compresión por presupuesto de bytes ya construida para imágenes | Infraestructura propia (`imagen_policy.py`)             |
| **1 — HU-1**    | 12 | Confusión foto vs. PDF como evidencia              | Un solo control "Adjuntar evidencia" con submenú                                        | `document_upload_widget.dart` (ya usado para identidad) |
| **2 — HU-2a**   | 1  | Sin responsable claro por acción de sucursal       | Modelo "dueño + miembros invitados" (no empleados, no RRHH)                             | Google Workspace / Slack                                  |
| **2 — HU-2a**   | 2  | Sin forma de dar de baja una sucursal               | Revocación de un clic, invalida sesión                                                 | Google Workspace / Slack ("remove member")                |
| **2 — HU-2a**   | 3  | Reset de password poco realista (correo compartido) | Reset mediado por el dueño                                                              | Google Workspace admin console / Square Team Management   |
| **2 — HU-2a**   | 4  | Suscripción ambigua entre cuentas                  | Facturación a nivel de organización, cascada automática                               | GitHub Organizations / Slack workspaces                   |
| **2 — HU-2a**   | 5  | Ofertas duplicadas del mismo negocio                | Bandeja compartida por red + "reclamo" (soft lock)                                       | Front / Intercom / Zendesk (shared inbox)                 |
| **3 — HU-2b**   | 6  | Chat sin contexto de a qué pedido se refiere       | Notas internas ancladas a la Solicitud                                                   | Internal notes de Zendesk/Intercom/Freshdesk              |
| **4 — HU-2c**   | 7  | Traslado sin confirmación real del destino         | Traspaso = propuesta con reconocimiento (ack) obligatorio                                | Asignación de tickets con aceptación                    |
| **4 — HU-2c**   | 8  | Pedido huérfano / cadena infinita                  | Cadena de escalamiento fija con auto-escalamiento por timeout                            | Escalation policies de PagerDuty/Opsgenie                 |
| **4 — HU-2c**   | 9  | Traslado ignora locales apagados                    | La cadena salta locales sin recepción activa                                            | On-call schedules (disponibilidad automática)            |

**Por qué este orden:** HU-1 es independiente del resto y la más chica — va primero como victoria rápida. HU-2a es fundacional: sin cuentas propias por sucursal no hay a quién notificar en las notas internas ni a quién trasladarle un pedido, así que bloquea a HU-2b y HU-2c. HU-2b va antes que HU-2c porque el flujo real es "primero preguntan en las notas, después trasladan" — construir el traslado sin las notas dejaría a los operadores coordinando por fuera de la app. HU-2c cierra al final porque es la pieza más compleja y la que más se beneficia de que las otras tres ya estén estables.

---

## Fase 1 — HU-1: Evidencia flexible de oferta

El requisito actual de una foto de evidencia obligatoria (`crear_oferta_screen.dart:813-818`) se reemplaza por tres mecanismos independientes: quién manda a la hora de cobrar, qué tan pesado puede ser un adjunto, y cómo se presenta la opción de adjuntar al proveedor.

### Brecha 10 — PDF/precio estructurado en conflicto

**Mecanismo técnico**

- `offer_service.py` nunca deriva el monto a cobrar del PDF ni del texto libre — el precio vinculante siempre sale del campo estructurado (modo "Precio total" o "Con desglose", que ya existen hoy sin cambios).
- Es una regla de negocio + un tratamiento de UI, no un cambio de modelo de datos nuevo más allá de lo descrito en la Brecha 12.

**Happy path**

```gherkin
Dado que un proveedor cotiza con Precio total = $45
Y adjunta una proforma en PDF como respaldo
Cuando el cliente ve la oferta
Entonces el monto a pagar mostrado es $45 (el campo estructurado)
Y el PDF aparece como "Ver proforma" sin participar en ningún cálculo
```

**Escenarios alternativos**

- El PDF adjunto muestra un monto distinto al campo estructurado (error humano del proveedor) → el sistema no lo detecta automáticamente (no hay OCR ni se planea agregar), pero la UI deja visualmente inequívoco cuál es el monto vinculante, para minimizar la ambigüedad ante el cliente.

**Casos borde**

- El proveedor edita el precio estructurado después de subir la proforma, antes de que el cliente acepte → aviso al editar ("tu proforma adjunta puede no reflejar este nuevo precio") en vez de borrarla automáticamente.

### Brecha 11 — PDF sin límite de tamaño

**Mecanismo técnico**

- Nueva tabla `ProformaOferta` (`oferta_id` FK, `contenido_pdf` bytea, `mime_type`, `tamano_bytes`) — mismo patrón que `Documento` ya usado para identidad.
- Extensión de `utils/imagen_policy.py` (o un módulo hermano `documento_policy.py` que reutilice su lógica de presupuesto de bytes) aplicada al PDF.
- Validación de firma de archivo real (`%PDF`) reutilizando `validate_pdf_file` ya existente en `utils/files.py`.

> **Archivos:** nuevo `models/ProformaOferta.py`, `utils/imagen_policy.py` o nuevo `utils/documento_policy.py`, migración `089_evidencia_flexible_de_oferta.sql`.

**Happy path**

```gherkin
Dado que el proveedor selecciona un PDF de 2MB
Cuando lo adjunta a la oferta
Entonces se sube sin fricción dentro del presupuesto de bytes definido
```

**Escenarios alternativos**

- El PDF pesa más del límite → a diferencia de una imagen (recomprimible automáticamente), un PDF no siempre es comprimible sin pérdida de legibilidad — se rechaza con mensaje claro ("el archivo supera el tamaño máximo, exporta el PDF en menor resolución"), no se comprime en silencio.

**Casos borde**

- Un archivo con extensión `.pdf` que no es un PDF real (renombrado) → se rechaza por firma de archivo, mismo mecanismo ya usado para documentos de identidad — cero trabajo nuevo en este punto específico.

### Brecha 12 — Confusión foto vs. PDF como evidencia

**Mecanismo técnico**

- Un solo control "Adjuntar evidencia" en `crear_oferta_screen.dart`, con submenú (Tomar foto / Elegir PDF / Escribir descripción), mismo patrón visual que ya usa `document_upload_widget.dart` para documentos de identidad — no se inventa un componente nuevo.
- Los tres son acumulables e independientes: la oferta se puede enviar con cualquier combinación de los tres, siempre que al menos uno tenga contenido.

> **Archivos:** `crear_oferta_screen.dart`, nuevo widget compartido `widgets/oferta_evidencia_section.dart`, `service/oferta_service.dart`.

**Happy path**

```gherkin
Dado que el proveedor toca "Adjuntar evidencia"
Cuando elige "Elegir PDF" del submenú
Entonces se abre el selector de archivos filtrado a PDF
Y al confirmar, la evidencia queda registrada como "Proforma adjunta"
```

**Escenarios alternativos**

- El proveedor no maneja proforma → elige "Escribir descripción" y llena el textarea; el botón de envío se habilita porque ya hay 1 de 3 cargado.
- El proveedor combina foto + descripción sin PDF → válido; el control unificado solo agrupa la UI de entrada, no obliga a elegir uno solo.

**Casos borde**

- El proveedor adjunta los tres (PDF + foto + texto) → válido, sin restricción de máximo; la UI debe mostrarlos de forma compacta para no saturar la pantalla del cliente al ver la oferta.
- El proveedor intenta enviar sin haber cargado ninguno de los tres → bloqueado en el cliente Flutter y revalidado en el servidor (nunca confiar solo en la validación del lado del cliente).

---

## Fase 2 — HU-2a: Cuentas de organización por sucursal

Reencuadre de fondo: esto **no es un sistema de gestión de empleados**. Es "gestión de miembros de una organización" — el mismo concepto que separa la cuenta de facturación/identidad legal (la matriz, dueña del RUC) de las credenciales operativas delegadas (cada sucursal), sin modelar nómina, horarios ni datos laborales. Arquitectura: `LocalProveedor` ya existe con jerarquía matriz/sucursal vía `matriz_id` — se le agrega la posibilidad de tener un `Usuario` propio.

### Brecha 1 — Sin responsable claro por acción de sucursal

**Mecanismo** Modelo "dueño + miembros invitados". El dueño (Usuario con `proveedor_id`) invita explícitamente a cada sucursal; el miembro nunca se autoregistra libremente.

**Mecanismo técnico**

- `Usuario` gana `local_operado_id` (FK nullable a `locales_proveedor.id`), con constraint de que un Usuario tiene `proveedor_id` XOR `local_operado_id` — nunca ambos, nunca ninguno.
- `Usuario.estado_miembro`: `PENDIENTE` → `ACTIVO` → `SUSPENDIDO` (nuevo enum de contexto, ej. `EstadoMiembroLocalEnum`, siguiendo la convención ya usada de un enum propio por bounded context).
- Token de invitación con expiración de 72h, reutilizando el mecanismo ya existente de verificación de email (`verify-and-register`).

> **Archivos:** `models/Usuario.py`, `models/enums.py`, nuevo `services/store_member_service.py`, migración `090_cuenta_delegada_por_local.sql`.

**Happy path**

```gherkin
Dado que soy el dueño de la cuenta matriz "Botica Olmedo"
Y ya registré la sucursal "Botica Olmedo - Norte"
Cuando invito a esa sucursal con el correo "sucursalnorte@boticaolmedo.com"
Entonces el sistema crea un Usuario en estado PENDIENTE asociado a ese local
Y se envía un correo con un link de activación válido por 72 horas
Cuando el operador de la sucursal abre el link y define su contraseña
Entonces el Usuario pasa a estado ACTIVO
Y puede iniciar sesión viendo solo los pedidos y ofertas de "Botica Olmedo - Norte"
```

**Escenarios alternativos**

- El dueño reenvía la invitación antes de que se acepte → el link anterior se invalida, se genera uno nuevo (nunca dos links simultáneamente válidos).
- El link expira sin uso → el dueño ve "Invitación expirada" en su panel y puede reenviar con un clic.
- El dueño invita un correo que ya es miembro de OTRA red (otro proveedor) → **decisión de alcance pendiente**: bloquear (un correo pertenece a una sola red a la vez) o permitir multi-red con un selector, como ya existe en `cuentas_usuario_screen.dart` para cuentas guardadas. Recomendado para el primer alcance: bloquear, es la regla más simple y evita ambigüedad de a qué red pertenece cada sesión.

**Casos borde**

- Doble clic o doble pestaña sobre el mismo link de activación → debe ser idempotente: la segunda activación no crea un segundo Usuario ni produce error visible.
- El dueño invita dos veces al mismo local antes de que la primera invitación se active → un local admite un solo miembro activo a la vez (el "artefacto" es un celular, una sesión). Reemplazo de operador = revocar + reinvitar, nunca cuentas simultáneas sobre el mismo local.
- El dueño intenta revocarse a sí mismo por error de UI → su propio Usuario (con `proveedor_id`, sin `local_operado_id`) nunca debe aparecer en la lista de "miembros revocables".

### Brecha 2 — Sin forma de dar de baja una sucursal

**Mecanismo** "Remove member" como acción de primera clase: revocación de un clic que invalida la sesión de inmediato, no al vencer el token.

**Mecanismo técnico**

- `Usuario.estado_miembro = SUSPENDIDO`, verificado en cada request autenticado (no solo al emitir el JWT) — porque el JWT es stateless, hace falta chequear el estado actual en base de datos en el middleware de autorización, no confiar solo en el contenido firmado del token.
- Desregistro del `DispositivoUsuario` asociado (borra o marca inválido el token FCM) para que no sigan llegando pushes de pedidos que ya no puede atender.

> **Archivos:** middleware de autorización (dependencia `current_user`), `api/v1/stores.py` (endpoint `DELETE /stores/{id}/members/{usuario_id}`), `models/DispositivoUsuario.py`.

**Happy path**

```gherkin
Dado que el operador de "Sucursal Norte" está con sesión activa en su celular
Cuando el dueño revoca su acceso desde el panel de la matriz
Entonces el operador, en su próxima acción dentro de la app, recibe error de sesión inválida
Y es redirigido al login
Y no puede volver a entrar hasta que el dueño lo reactive o cree una nueva invitación
```

**Escenarios alternativos**

- El operador tiene un formulario de oferta abierto sin enviar al momento de la revocación → al intentar enviarlo, falla con un mensaje claro y específico ("tu acceso a este local fue revocado"), no un error genérico de red. El contenido del formulario se pierde — aceptable, es responsabilidad del dueño coordinar el momento.
- El dueño revoca y luego reinvita al mismo correo → se genera un Usuario/activación nuevos; nunca se reactiva el Usuario suspendido con su password anterior (higiene de seguridad).

**Casos borde**

- Revocación mientras el operador tiene un pedido en estado `RESERVADA`/`ACEPTADA` a su cargo (no solo un formulario sin enviar) → esa transacción no puede quedar huérfana. El dueño necesita una vista consolidada de TODO lo de su red (aunque cada miembro solo vea lo suyo) para poder tomar el pedido en curso.
- El operador revocado tiene push notifications ya entregadas al sistema operativo antes de la revocación (en la bandeja de notificaciones del celular) → tocar esa notificación después de revocado debe llevar a un error controlado, no a una pantalla con datos que ya no debería ver.

### Brecha 3 — Reset de password poco realista (correo compartido)

**Mecanismo** Reset mediado por el dueño, sin depender de que el operador tenga acceso a un correo personal que revise activamente — muy común en tiendas de barrio donde el correo del negocio es compartido o inexistente en la práctica.

**Mecanismo técnico**

- Endpoint `POST /stores/{id}/members/{usuario_id}/reset-password`, restringido server-side (no solo oculto en UI) al rol dueño del `Proveedor` correspondiente.
- Genera un nuevo token de activación (reusa el mismo mecanismo de la Brecha 1) que el dueño comparte por el canal que prefiera (WhatsApp, en persona) — no depende del correo del operador.
- Invalida cualquier sesión activa de ese Usuario, igual que la revocación (Brecha 2).

> **Archivos:** `api/v1/stores.py`, `services/store_member_service.py`.

**Happy path**

```gherkin
Dado que el operador de "Sucursal Norte" olvidó su contraseña y no tiene acceso a su correo
Cuando el dueño entra a gestión de miembros y selecciona "Restablecer contraseña" para esa sucursal
Entonces el sistema genera un nuevo código de activación
Y el dueño se lo comparte al operador por el medio que prefiera
Cuando el operador usa ese código para definir una nueva contraseña
Entonces puede volver a iniciar sesión normalmente
```

**Escenarios alternativos**

- El operador SÍ tiene acceso a su correo y prefiere el flujo normal de "olvidé mi contraseña" → debe seguir funcionando en paralelo, sin conflicto con el reset mediado por el dueño.

**Casos borde**

- El dueño resetea la contraseña mientras el operador tiene sesión activa → debe invalidar esa sesión también (mismo mecanismo que la Brecha 2); si no, la sesión vieja sigue viva hasta que el token expire por su cuenta.
- Un miembro con acceso físico al dispositivo del dueño intenta resetear el password de otro local → restricción estrictamente server-side por rol, verificada en cada llamada, no solo un botón oculto en la UI del dueño.

### Brecha 4 — Suscripción ambigua entre cuentas

**Mecanismo** Facturación a nivel de organización con cascada automática — un solo dueño de billing, todos los miembros dependen de ese estado, sin suscripciones independientes por sucursal.

**Mecanismo técnico**

- El gate de "cuenta activa/suscripción vigente" se resuelve siempre contra el `Proveedor`/Usuario dueño, nunca contra el Usuario delegado — el miembro de sucursal no tiene estado de suscripción propio.
- Paso previo obligatorio antes de construir esto: **verificar** dónde vive hoy ese chequeo en el backend (hay evidencia de un flujo de suscripción en `subscripcion_proovider.dart` del lado Flutter, pero el servicio backend correspondiente no fue confirmado en el diagnóstico — no asumir su nombre de archivo sin verificar primero).

**Happy path**

```gherkin
Dado que la suscripción de "Botica Olmedo" (matriz) está vigente
Entonces tanto el dueño como todos sus miembros de sucursal pueden operar con normalidad
```

**Escenarios alternativos**

- La suscripción vence a mitad de una jornada con pedidos en curso → los pedidos YA aceptados/en proceso deben poder completarse; solo se bloquea la creación de ofertas NUEVAS desde cualquier local hasta regularizar el pago.

**Casos borde**

- Un miembro de sucursal intenta operar justo en el instante en que la suscripción vence (condición de carrera) → el chequeo debe ser server-side en cada creación de oferta, nunca un flag cacheado del lado del cliente.
- El dueño paga y reactiva la suscripción → todos los miembros recuperan acceso automáticamente sin necesitar relogin ni reinvitación — el estado se resuelve en cada request, no queda "grabado" de forma desactualizada en el JWT.

### Brecha 5 — Ofertas duplicadas del mismo negocio

**Mecanismo** Bandeja compartida por red + "reclamo" (soft lock) — cuando varios locales del mismo proveedor están en rango de una misma Solicitud, el primero que empieza a trabajarla la bloquea temporalmente para los demás, evitando que el mismo negocio compita consigo mismo.

**Mecanismo técnico**

- `Solicitud` gana `reclamada_por_local_id` (FK nullable) y `reclamada_expira_en` (timestamp, TTL corto, ej. 15 min).
- El reclamo se setea con una operación atómica condicional (`UPDATE ... WHERE reclamada_por_local_id IS NULL OR reclamada_expira_en < now()`) para resolver condiciones de carrera sin lock de base de datos duro.

> **Archivos:** `models/Solicitud.py`, `services/request_service.py`, `crear_oferta_screen.dart` (aviso de colisión).

**Happy path**

```gherkin
Dado que "Sucursal Norte" y "Sucursal Sur" están ambas en rango de una Solicitud
Cuando el operador de "Sucursal Norte" abre el formulario de oferta para esa Solicitud
Entonces queda marcada como reclamada por "Sucursal Norte"
Y si el operador de "Sucursal Sur" intenta abrir el mismo formulario
Entonces ve un aviso: "Sucursal Norte ya está respondiendo este pedido" en vez del formulario de oferta
```

**Escenarios alternativos**

- "Sucursal Norte" reclama pero cierra la app sin enviar y sin volver → el reclamo expira solo por TTL, liberando el pedido para "Sucursal Sur".
- "Sucursal Norte" decide que no puede atenderlo y usa la acción de Traslado (Brecha 7) en vez de abandonar → el reclamo se libera explícitamente al iniciar el traslado, sin esperar el TTL.

**Casos borde**

- Dos locales abren el formulario en el mismo instante (condición de carrera real) → resolverla con la operación atómica descrita arriba; el que pierde la carrera recibe el aviso de colisión en la misma respuesta del servidor.
- El reclamo expira mientras el operador seguía escribiendo la oferta (se demoró llenando campos) → revalidar el reclamo también en el submit, no solo al abrir el formulario; si expiró, ofrecer "reclamar de nuevo" en vez de perder el trabajo silenciosamente.

---

## Fase 3 — HU-2b: Notas internas ancladas a la Solicitud

### Brecha 6 — Chat sin contexto de a qué pedido se refiere

**Mecanismo** En vez de un "chat grupal" permanente y desconectado de los pedidos, cada Solicitud tiene su propio hilo de notas internas, visible solo para los Usuarios de la misma red (dueño + todos los miembros de sus locales) — el mismo patrón de "notas internas" que separan la conversación de equipo de la conversación con el cliente en cualquier herramienta de atención.

**Mecanismo técnico**

- Nueva tabla `NotaInternaSolicitud` (`solicitud_id` FK, `usuario_id` FK, `local_id` opcional, `mensaje`, `creado_en`).
- Visibilidad: todos los Usuario cuyo `proveedor_id` (dueño) o `local_operado_id → proveedor_id` (miembro) coincide con el `Proveedor` dueño de la Solicitud en cuestión — no depende de si esa Solicitud llegó a su bandeja por matching de radio.
- Nuevo tipo de notificación `INTERNAL_NOTE_ADDED` en `utils/mensajes_fcm.py`.

> **Archivos:** nuevo `models/NotaInternaSolicitud.py`, nuevo `services/nota_interna_service.py`, `api/v1/requests.py` o nuevo `internal_notes.py`, migración `091_notas_internas_de_solicitud.sql`.

**Happy path**

```gherkin
Dado que "Sucursal Norte" reclamó una Solicitud pero no tiene el producto
Cuando escribe en las notas internas de esa Solicitud "¿alguien tiene detergente en polvo 4kg?"
Entonces el dueño y todos los miembros de la red reciben una notificación push
Cuando "Sucursal Sur" responde en el mismo hilo "yo tengo, te la traslado"
Entonces ambos ven la conversación completa anclada a esa Solicitud específica
```

**Escenarios alternativos**

- Nadie responde en un tiempo razonable → el operador de "Sucursal Norte" puede igual iniciar el Traslado (Brecha 7) sin haber recibido respuesta; las notas ayudan a coordinar, no son un prerequisito técnico obligatorio del traslado.

**Casos borde**

- Un local fuera del rango de descubrimiento de esa Solicitud específica (nunca la vio en su bandeja porque el matching por radio no lo alcanzó) igual puede ver y escribir en sus notas internas, porque la visibilidad es por pertenencia a la red, no por matching geográfico.
- Redes con muchas sucursales y muchos pedidos simultáneos generan alto volumen de notificaciones de "nueva nota" → el push debe resumir sin interrumpir/abrir automáticamente el hilo si el operador está activo en otra pantalla.

---

## Fase 4 — HU-2c: Traslado de pedidos con reconocimiento y escalamiento

Esta fase agrupa tres brechas que se resuelven con un único mecanismo integral, inspirado en las políticas de escalamiento de guardias de incidentes (PagerDuty/Opsgenie): un traslado nunca es "avisar y ya" — es una propuesta con ventana de tiempo, que si nadie confirma, avanza sola por una cadena predefinida hasta llegar a un destino final garantizado.

### Brecha 7 — Traslado sin confirmación real del destino

**Mecanismo técnico**

- Nueva tabla `TraspasoSolicitud` (`solicitud_id` u `oferta_id`, `origen_local_id`, `destino_local_id`, `estado`: `PROPUESTO` / `ACEPTADO` / `DECLINADO` / `EXPIRADO` / `SIN_ATENDER`, `expira_en`, `creado_en`).
- `POST /requests/{id}/transfer` crea el registro en `PROPUESTO` — la Solicitud NO aparece todavía como "propia" en la bandeja del destino.
- `POST /transfers/{id}/ack` lo confirma → recién ahí pasa a la bandeja normal del destino.

> **Archivos:** nuevo `models/TraspasoSolicitud.py`, `api/v1/requests.py`, `services/request_service.py`, migración `093_traspaso_de_solicitudes.sql`.

**Happy path**

```gherkin
Dado que "Sucursal Norte" no tiene el producto pedido
Cuando traslada la Solicitud a "Sucursal Sur"
Entonces "Sucursal Sur" recibe una propuesta de traslado con una ventana de 10 minutos para confirmar
Cuando "Sucursal Sur" confirma (ack) dentro de ese tiempo
Entonces la Solicitud aparece en su bandeja normal de pendientes
Y "Sucursal Norte" ve que el traslado fue aceptado
```

**Escenarios alternativos**

- "Sucursal Sur" declina explícitamente (no solo deja pasar el tiempo) → el sistema escala de inmediato al siguiente eslabón (ver Brecha 8), sin esperar el timeout completo.
- El operador de "Sucursal Norte" elige un destino que NO es el siguiente en la cadena por defecto (salta directo a la matriz) → debe permitirse; ese traslado manual no altera el orden configurado de la cadena para futuros traspasos.
- Se permite trasladar tanto una Solicitud sin ofertar como una Oferta ya activa, siempre que siga antes de `ACEPTADA`/`RESERVADA` — mismo criterio de "modificable solo antes de aceptar" ya usado en el ciclo de compra-venta actual.

**Casos borde**

- La Solicitud expira por su propio reloj de vida mientras el traspaso sigue `PROPUESTO` → el traspaso se cancela automáticamente junto con ella; nunca se confirma un traslado sobre un pedido que el cliente ya vio expirar.
- El cliente acepta la oferta justo mientras el traspaso está `PROPUESTO` (condición de carrera entre la decisión del cliente y la coordinación interna) → el traspaso se bloquea/cancela; el estado real del pedido prioriza sobre la coordinación interna.

### Brecha 8 — Pedido huérfano / cadena infinita

**Mecanismo técnico**

- Nueva tabla `CadenaEscalamiento` (`proveedor_id`, lista ordenada de `local_id`), editable por el dueño; por defecto, orden de alta de las sucursales + matriz al final.
- Job periódico `escalamiento_traspaso_job.py` (mismo patrón que `expired_requests_job.py` ya existente): revisa traspasos `PROPUESTO` con `expira_en` vencido, los marca `EXPIRADO` y crea automáticamente el siguiente `TraspasoSolicitud PROPUESTO` al próximo eslabón de la cadena.
- Si se agota la cadena completa sin ningún ack, el estado final es `SIN_ATENDER`, con notificación explícita a la matriz de que requiere intervención manual directa.

> **Archivos:** nuevo `models/CadenaEscalamiento.py`, nuevo `jobs/escalamiento_traspaso_job.py`, `api/v1/stores.py` (endpoint para editar el orden), migración `092_cadena_de_escalamiento.sql`.

**Happy path**

```gherkin
Dado que la cadena de escalamiento de "Botica Olmedo" es: Sucursal Norte → Sucursal Sur → Matriz
Cuando "Sucursal Norte" traslada la Solicitud y "Sucursal Sur" no confirma en 10 minutos
Entonces el sistema propone automáticamente el traslado a "Matriz"
Sin que "Sucursal Norte" tenga que volver a intervenir
```

**Escenarios alternativos**

- La cadena completa se agota sin ningún ack (incluida la matriz) → estado `SIN_ATENDER` con notificación clara; nunca queda en limbo silencioso.

**Casos borde**

- Traspasos que exceden el largo de la cadena configurada (ej. A→B→C→D con una cadena de solo 3 eslabones) → al llegar al final definido, cae directamente en `SIN_ATENDER`; nunca vuelve a A ni forma un ciclo.
- Dos escalamientos automáticos podrían dispararse para la misma Solicitud si el job corre en paralelo en dos instancias → el job debe ser idempotente (verificar el estado actual antes de crear el siguiente `TraspasoSolicitud`, con la misma técnica de operación atómica condicional de la Brecha 5).

### Brecha 9 — Traslado ignora locales apagados

**Mecanismo técnico**

- Al calcular el siguiente eslabón de la `CadenaEscalamiento`, el job filtra automáticamente los locales con `activo_recibir_solicitudes = false`, igual que ya hace el matching por radio para las notificaciones normales (`proveedor_cercania_repository.py::_locales_que_reciben`) — se reutiliza el mismo criterio, no se inventa uno nuevo.

**Happy path**

```gherkin
Dado que "Sucursal Sur" tiene apagada la recepción de solicitudes (activo_recibir_solicitudes = false)
Cuando el traspaso de "Sucursal Norte" expira sin ack
Entonces el sistema salta automáticamente a "Sucursal Sur" en la cadena
Y propone el traslado directamente al siguiente eslabón disponible
```

**Escenarios alternativos**

- El operador de "Sucursal Norte" elige manualmente a "Sucursal Sur" como destino aunque esté apagada → el sistema debe advertir explícitamente ("esta sucursal tiene la recepción apagada") pero puede permitirse igual si es una elección manual explícita, a diferencia del escalamiento automático que sí la salta sin preguntar.

**Casos borde**

- Un local saltado por tener la recepción apagada la reactiva justo durante la ventana de escalamiento de OTRO local → no se retrocede a ofrecérselo; el escalamiento avanza, nunca vuelve atrás. Solo se lo considera la próxima vez que le corresponda en el orden.

---

## Plan de implementación consolidado (17 pasos)

### Fase 1 — HU-1: Evidencia flexible de oferta

| Paso | Objetivo                                                                              | Brecha(s) | Migración |
| ---- | ------------------------------------------------------------------------------------- | --------- | ---------- |
| 1    | Modelo de datos:`descripcion_evidencia` en Oferta + tabla `ProformaOferta`        | 11        | 089        |
| 2    | Política de tamaño/compresión para PDF (extensión de`imagen_policy.py`)         | 11        | —         |
| 3    | Regla de fuente de verdad + validación "al menos 1 de 3" en`offer_service.py`      | 10        | —         |
| 4    | Control unificado "Adjuntar evidencia" en Flutter                                     | 12        | —         |
| 5    | Vista de proforma/descripción del lado cliente + actualizar documentación del ciclo | 10, 12    | —         |

### Fase 2 — HU-2a: Cuentas de organización por sucursal

| Paso | Objetivo                                                                                       | Brecha(s)  | Migración                                |
| ---- | ---------------------------------------------------------------------------------------------- | ---------- | ----------------------------------------- |
| 6    | Modelo de miembro delegado (`local_operado_id`, estado, JWT con `local_id`)                | 1          | 090                                       |
| 7    | Invitar / revocar / resetear password (mediado por el dueño)                                  | 1, 2, 3    | —                                        |
| 8    | Verificar y, si hace falta, ajustar el gate de suscripción para que resuelva contra el dueño | 4          | —                                        |
| 9    | Bandeja compartida + reclamo (`reclamada_por_local_id`)                                      | 5          | 090 (misma migración, columna adicional) |
| 10   | Pantalla de gestión de miembros en Flutter +`Oferta.local_id` deja de hardcodearse          | 1, 2, 3, 5 | —                                        |
| 11   | Actualizar documentación del ciclo + cerrar memoria de HU-7                                   | —         | —                                        |

### Fase 3 — HU-2b: Notas internas por Solicitud

| Paso | Objetivo                                                          | Brecha(s) | Migración |
| ---- | ----------------------------------------------------------------- | --------- | ---------- |
| 12   | Modelo`NotaInternaSolicitud` + tipo FCM `INTERNAL_NOTE_ADDED` | 6         | 091        |
| 13   | Panel de notas internas en`solicitud_detalle_screen.dart`       | 6         | —         |

### Fase 4 — HU-2c: Traslado con reconocimiento y escalamiento

| Paso | Objetivo                                                                            | Brecha(s) | Migración |
| ---- | ----------------------------------------------------------------------------------- | --------- | ---------- |
| 14   | `CadenaEscalamiento` configurable por el dueño                                   | 8         | 092        |
| 15   | `TraspasoSolicitud` con ack + job de auto-escalamiento (respeta locales apagados) | 7, 8, 9   | 093        |
| 16   | Acción "Trasladar" + bandeja de propuestas pendientes en Flutter                   | 7, 8, 9   | —         |
| 17   | Actualizar documentación del ciclo de compra-venta con el flujo de escalamiento    | —        | —         |

**Precondición transversal:** las migraciones 084-088 (política de imágenes) siguen sin correr en el entorno local a la fecha de este documento — deben aplicarse antes de sumar la 089 en adelante. Cada migración nueva debe validarse contra una copia real de la base de datos en Docker antes de mergear, siguiendo la convención ya usada en el split de `EstadoEnum`. Todo tipo de notificación push nuevo (`INTERNAL_NOTE_ADDED`, `REQUEST_TRANSFER_PROPOSED`, etc.) debe engancharse a `_syncSignalsForType` en Flutter, no solo al handler de foreground, para no reintroducir el gap de sincronización en background ya corregido antes para Oferta/Cobra/Entrega.

---

## Anexo — Precedentes citados

| App / patrón                                     | Qué aporta a este plan                                                                                                                                                   |
| ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Google Workspace / Slack (organizaciones)         | Separación dueño de facturación vs. miembros delegados, invitación explícita, revocación de un clic, reset mediado por admin                                        |
| Square Team Management / Shopify multi-location   | Múltiples ubicaciones bajo una sola identidad legal/RUC, sin duplicar KYC por sucursal                                                                                   |
| GitHub Organizations / Slack workspaces (billing) | Un solo dueño de facturación, cascada automática de suspensión a todos los miembros                                                                                   |
| Front / Intercom / Zendesk (shared inbox)         | Cola compartida entre varios agentes con "reclamo" para evitar respuestas duplicadas                                                                                      |
| Zendesk / Intercom / Freshdesk (internal notes)   | Notas de equipo ancladas a un ticket específico, invisibles al cliente                                                                                                   |
| PagerDuty / Opsgenie (escalation policies)        | Propuesta con reconocimiento obligatorio, auto-escalamiento por timeout, cadena con destino final garantizado, respeto automático de disponibilidad ("on-call schedule") |
| SAP Ariba / Coupa (sourcing events, RFQ B2B)      | El campo de precio estructurado es la fuente de verdad vinculante; los adjuntos son respaldo documental, no fuente de cálculo                                            |
| `document_upload_widget.dart` (interno)         | El propio patrón de adjuntar documentos ya usado para verificación de identidad, extendido a evidencia de oferta                                                        |
