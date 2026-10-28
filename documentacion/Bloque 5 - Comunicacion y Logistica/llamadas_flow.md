# Sistema de Llamadas 1 a 1

> Tecnología: Agora RTC Engine (SDK directo) + canal WebSocket de señalización por llamada.
> Regla de negocio central: **solo el CLIENTE puede iniciar una llamada**. Los proveedores solo reciben.

---

## Componentes involucrados

| Componente | Rol |
|---|---|
| `CallService` (Flutter) | Estado global de la llamada — ChangeNotifier compartido por toda la app |
| `ActiveCallScreen` | Pantalla de llamada activa (cliente y proveedor la usan igual) |
| `IncomingCallScreen` | Pantalla de timbre para el proveedor |
| `CallIconButton` | Widget reutilizable de llamada — encapsula guard `hasActiveCall`, `initiateCall` y navegación |
| `POST /streaming/call/initiate` | Crea la llamada y notifica al proveedor vía FCM |
| `POST /streaming/call/{id}/accept` | El proveedor acepta, recibe token Agora y notifica al cliente por WS |
| `GET /streaming/call/{id}/token` | El cliente obtiene su token Agora (después de que el proveedor aceptó) |
| `POST /streaming/call/{id}/reject` | El proveedor rechaza — notifica por WS + FCM |
| `POST /streaming/call/{id}/end` | Cualquiera puede terminar — notifica por WS + FCM |
| `WS /streaming/call/{id}/ws` | Canal de señalización de vida corta por llamada (timer, estado, reconexión) |
| `CallConnectionManager` | Singleton del servidor: gestiona conexiones WS activas por llamada |
| Firebase FCM | Transporte de eventos entre dispositivos (sin token Agora) |
| Agora RTC | Canal de video/audio en tiempo real |

---

## Canal WebSocket de señalización

Cada llamada tiene un canal WS propio (`/streaming/call/{id}/ws`). Ambos participantes se conectan a él al iniciar/recibir la llamada y lo usan durante toda su duración.

**El WS resuelve:**
- Sincronización de estado en tiempo real (sin depender de FCM)
- Temporizador autoritativo (el servidor es la fuente de verdad del contador)
- Detección de pérdida de red y reconexión automática con backoff exponencial
- Notificaciones inmediatas de `end_call`, `reject_call` y `accept_call`

**Mensajes Cliente → Servidor:**

| Tipo | Descripción |
|------|-------------|
| `ping` | Keepalive cada **6s** para que el servidor detecte desconexiones en ≤ 10s |
| `request_timer_sync` | Solicita el tiempo transcurrido actual al servidor |
| `request_token_renewal` | Solicita renovación del token Agora |

**Mensajes Servidor → Cliente:**

| Tipo | Campos | Descripción |
|------|--------|-------------|
| `session_state` | `call_id`, `estado`, `elapsed_seconds` | Estado actual al conectar (recuperación desde background) |
| `timer_sync` | `elapsed_seconds` | Sincronización del contador cada 5s |
| `call_ended` | `reason` | Llamada terminada (`ended`, `rejected`, `timeout`, `network_loss`) |
| `call_accepted` | — | El proveedor aceptó (notificación inmediata sin esperar FCM) |
| `peer_connected` | `user_id` | El otro participante se (re)conectó al WS |
| `peer_disconnected` | — | El otro participante perdió el WS |
| `token_renewed` | `token` | Nuevo token Agora tras renovación |
| `pong` | — | Respuesta a ping |

**Códigos de cierre fatales** (Flutter termina la llamada sin reintentar):

| Código | Motivo |
|--------|--------|
| 4003 | No autorizado para esta llamada |
| 4004 | Versión de protocolo incompatible |
| 4010 | Llamada ya finalizada |
| 4029 | Demasiados intentos de reconexión |
| 4040 | Llamada no encontrada |

---

## Flujo 1 — El cliente inicia la llamada

El cliente presiona llamar. La UI navega a `ActiveCallScreen` de forma inmediata (estado optimista) sin esperar la respuesta del servidor. El backend crea el registro, notifica al proveedor vía FCM y lanza un temporizador de 45 segundos en background.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant Cliente as CallService (cliente)
    participant BE as Backend /initiate
    participant FCM as Firebase FCM
    participant Proveedor as CallService (proveedor)

    Cliente->>Cliente: verifica permisos mic/cámara
    Cliente->>Cliente: estado → calling (optimista)
    Cliente->>Cliente: navega a ActiveCallScreen inmediatamente
    Cliente->>BE: POST /streaming/call/initiate?proveedor_usuario_id=X
    Note over BE: verifica que el usuario sea CLIENTE<br/>403 si es proveedor
    BE->>BE: crea Llamada en BD — estado: calling
    BE->>BE: lanza timeout_watcher 45s en background
    BE-->>Cliente: 201 {call_id}
    Cliente->>Cliente: conecta WS /call/{id}/ws
    BE->>FCM: incoming_call (sin token Agora)
    FCM->>Proveedor: FCM data-only {call_id, caller_name, dispositivo_id}
    Proveedor->>Proveedor: handleIncomingCall()<br/>estado → ringing
    Proveedor->>Proveedor: conecta WS /call/{id}/ws
```

**Qué lleva el FCM:** solo metadatos de la llamada (`call_id`, `caller_name`, `dispositivo_id`). El token de Agora **nunca viaja por FCM**.

**`caller_name`:** generado por `_caller_name(cliente)` en el backend. Devuelve `primer_nombre` si no está vacío (ni solo espacios), o `"Cliente"` como fallback. Flutter también aplica fallback: si el campo llega vacío o nulo, muestra `"Cliente"`.

**Estado optimista:** si la REST falla, `_reset()` vuelve a `idle` y `ActiveCallScreen` se cierra sola (el estado `idle` dispara el pop automático).

---

## Flujo 2 — El proveedor acepta

El proveedor presiona Aceptar. El backend genera el token Agora y notifica al cliente **por WS** de forma inmediata (sin esperar FCM). El FCM actúa como fallback si el WS no está disponible.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant Proveedor as CallService (proveedor)
    participant BE_A as Backend /accept
    participant WS as Canal WS
    participant BE_T as Backend /token
    participant FCM as Firebase FCM
    participant Cliente as CallService (cliente)
    participant Agora

    Proveedor->>BE_A: POST /call/{id}/accept?dispositivo_id=X
    Note over BE_A: UPDATE atómico: ringing → connecting<br/>Si 0 filas → 409 (otro dispositivo ganó)
    BE_A->>BE_A: genera token Agora (primera vez)
    BE_A-->>Proveedor: {channel, token, app_id, uid}
    Proveedor->>Proveedor: estado → connecting
    Proveedor->>Agora: joinChannel(token, channel, uid)
    Agora-->>Proveedor: onJoinChannelSuccess
    Proveedor->>Proveedor: estado → active

    BE_A->>WS: send(cliente_uid) → {type: call_accepted}
    WS->>Cliente: call_accepted
    Cliente->>Cliente: handleCallAccepted()<br/>estado → connecting
    Cliente->>BE_T: GET /call/{id}/token
    BE_T-->>Cliente: {channel, token, app_id, uid}
    Cliente->>Agora: joinChannel(token, channel, uid)
    Agora-->>Cliente: onJoinChannelSuccess
    Cliente->>Cliente: estado → active

    BE_A->>FCM: call_accepted {call_id} (fallback si WS no disponible)
```

**El UPDATE atómico** (`UPDATE ... WHERE estado='ringing' RETURNING id`) evita que dos dispositivos del mismo proveedor acepten al mismo tiempo. Si retorna 0 filas → HTTP 409 → el dispositivo que llegó tarde hace `_reset()`.

---

## Flujo 3 — El proveedor rechaza

El backend notifica por WS **primero** (inmediato) y por FCM (fallback). El cliente sale en < 1s.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant Proveedor as CallService (proveedor)
    participant BE as Backend /reject
    participant WS as Canal WS
    participant FCM as Firebase FCM
    participant Cliente as CallService (cliente)

    Proveedor->>Proveedor: rejectCall() — _reset() local primero
    Proveedor->>BE: POST /call/{id}/reject
    BE->>BE: BD → rejected
    BE->>WS: broadcast {type: call_ended, reason: rejected}
    BE->>WS: close_call (cierra conexiones)
    WS->>Cliente: call_ended (reason=rejected)
    Cliente->>Cliente: estado → rejected → idle (3s)
    BE->>FCM: call_rejected (fallback)
```

El cliente recibe `call_ended` con `reason='rejected'` → `CallState.rejected`. El FCM actúa de fallback si el cliente no estaba conectado al WS en ese momento.

---

## Flujo 4 — Timeout (sin respuesta en 45 segundos)

Si el proveedor no responde en 45 segundos, el backend cancela la llamada, notifica por WS a los conectados y por FCM como fallback.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant BE as Backend timeout_watcher
    participant WS as Canal WS
    participant FCM as Firebase FCM
    participant Cliente as CallService (cliente)
    participant Proveedor as CallService (proveedor)

    Note over BE: 45 segundos sin aceptar
    BE->>BE: BD → timeout
    BE->>WS: broadcast {type: call_ended, reason: timeout}
    BE->>WS: close_call (cierra conexiones)
    WS->>Cliente: call_ended (reason=timeout)
    WS->>Proveedor: call_ended (reason=timeout)
    Cliente->>Cliente: estado → timeout → idle (3s)
    Proveedor->>Proveedor: estado → timeout → idle (3s)
    BE->>FCM: call_timeout al cliente y al proveedor (fallback)
```

---

## Flujo 5 — Colgar durante llamada activa

El que cuelga notifica al servidor vía HTTP. El servidor broadcast `call_ended` por WS **antes** de cerrar las conexiones, garantizando que el otro salga en < 1s sin depender de FCM.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant Quien as CallService (quien cuelga)
    participant BE as Backend /end
    participant WS as Canal WS
    participant FCM as Firebase FCM
    participant Otro as CallService (el otro)
    participant Agora

    Quien->>BE: POST /call/{id}/end
    BE->>BE: BD → ended
    BE->>WS: broadcast {type: call_ended, reason: ended}
    BE->>WS: close_call (cierra conexiones)
    WS->>Otro: call_ended
    Otro->>Agora: leaveChannel() + release()
    Otro->>Otro: estado → ended → idle (3s)
    WS->>Quien: call_ended (propio WS cerrado)
    Quien->>Agora: leaveChannel() + release()
    Quien->>Quien: estado → ended → idle (3s)
    BE->>FCM: call_ended (fallback)
```

---

## Flujo 6 — Pérdida de red durante llamada activa

Si un participante pierde internet, el WS se desconecta. El servidor espera un grace period de **20s** antes de terminar la llamada para el otro; el dispositivo sin internet espera **30s** localmente antes de salir. Esto da margen para dos intentos completos de reconexión con el mecanismo de detección de TCP stall.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant B as Dispositivo B (sin internet)
    participant WS_B as WS de B (servidor)
    participant WS_A as WS de A (servidor)
    participant A as Dispositivo A (con internet)
    participant Agora

    Note over B: pierde internet
    WS_B->>WS_B: WS de B se cierra (o timeout 10s sin ping)
    B->>B: _hasConnectionIssue=true<br/>timer 30s (fijo, no se resetea)<br/>intento 1: backoff 2s + connectAttemptTimer 8s

    WS_A->>A: peer_disconnected
    A->>A: banner "El otro participante perdió la conexión"

    Note over WS_B: grace period 20s

    alt B reconecta (internet vuelve)
        B->>WS_B: WS reconecta → session_state
        B->>B: timer cancelado, banner apagado, _hasConnectionIssue=false
        WS_A->>A: peer_connected
        A->>A: banner apagado
        Note over B,A: Llamada continúa ✓
    else B no reconecta en 20s (grace expirado)
        WS_B->>WS_B: end_call → broadcast call_ended(network_loss)
        WS_A->>A: call_ended
        A->>Agora: leaveChannel() + release()
        A->>A: estado → ended → idle (3s)
        Note over B: timer 30s sigue corriendo (B sin internet)
        B->>B: timer dispara a t=30s
        B->>Agora: leaveChannel() + release()
        B->>B: estado → ended → idle (3s)
    end
```

**Tiempos de referencia:**

| Constante | Valor | Descripción |
|-----------|-------|-------------|
| `CALL_WS_PING_TIMEOUT` | 10s | Servidor espera máx. 10s sin ping antes de declarar desconexión |
| `CALL_WS_GRACE_SECONDS` | 20s | Servidor espera 20s para que B reconecte antes de terminar la llamada |
| `_connectionIssueTimeoutSeconds` | 30s | Flutter: ventana local máxima para reconectar antes de salir |
| `_connectAttemptTimeoutSeconds` | 8s | Flutter: timeout por intento — detecta TCP stalled y fuerza el siguiente backoff |
| Flutter ping interval | 6s | Garantiza que el servidor detecte caídas en ≤ 10s |

**Mecanismo de detección de TCP stall:**

Cuando no hay internet, `IOWebSocketChannel.connect()` crea un socket TCP que queda en estado *stalled* (el OS no reporta error inmediatamente, puede tardar minutos). Sin el timeout por intento, `_callChannel != null` bloquearía todos los reintentos.

Cada vez que `_connectCallWs` crea un canal, arranca `_connectAttemptTimer` (8s). Si el canal no produce ningún mensaje en esos 8s, se asume TCP stall: se limpia el canal manualmente y se agenda el siguiente backoff. Al recibir `session_state` (conexión exitosa), el timer se cancela.

**Timeline con internet cortado permanentemente:**
```
t=0   WiFi cae → timer=30s, backoff 2s
t=2   intento 1 → TCP stall → connectAttemptTimer=8s
t=10  stall timeout → intento 2 programado (4s delay)
t=14  intento 2 → TCP stall → connectAttemptTimer=8s
t=22  stall timeout → intento 3 programado (8s delay)
t=26  intento 3 → TCP stall → connectAttemptTimer=8s
t=30  _connectionIssueTimer → B sale

Servidor (detecta B ~t=4–10) → grace 20s → A sale ~t=24–30
```

**El timer de 30s empieza en la primera desconexión y no se reinicia en intentos fallidos posteriores.**

---

## Flujo 7 — Multi-dispositivo: proveedor con más de un dispositivo

Si el proveedor tiene la app abierta en dos dispositivos, ambos reciben el FCM `incoming_call`. El primero que acepta gana; el segundo recibe HTTP 409 y vuelve a idle. Los demás reciben FCM `call_accepted_elsewhere`.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
flowchart TD
    A([FCM incoming_call a ambos dispositivos]) --> B[Dispositivo A acepta primero]
    A --> C[Dispositivo B acepta después]
    B --> D[POST /accept → 200 OK]
    C --> E[POST /accept → 409 Conflict]
    D --> F[Dispositivo A entra a Agora]
    E --> G[Dispositivo B hace _reset → idle]
    F --> H([Llamada activa solo en dispositivo A])
```

---

## Máquina de estados — CallService

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000'}}}%%
stateDiagram-v2
    [*] --> idle
    idle --> calling : cliente inicia llamada
    idle --> ringing : proveedor recibe FCM incoming_call
    calling --> connecting : WS call_accepted / FCM call_accepted
    calling --> rejected : FCM call_rejected / WS call_ended(rejected)
    calling --> timeout : WS call_ended(timeout)
    ringing --> connecting : proveedor acepta
    ringing --> rejected : proveedor rechaza
    ringing --> timeout : 45s sin respuesta
    connecting --> active : Agora onJoinChannelSuccess
    active --> ended : WS call_ended(ended) / FCM call_ended / colgar
    active --> ended : WS call_ended(network_loss) — grace period expirado
    ended --> idle : 3 segundos (scheduleReset)
    rejected --> idle : 3 segundos (scheduleReset)
    timeout --> idle : 3 segundos (scheduleReset)
```

`_scheduleReset()` espera 3 segundos antes de volver a `idle` para que la pantalla muestre el resultado final antes de cerrarse.

---

## Banners de conexión en ActiveCallScreen

La pantalla de llamada muestra banners diferenciados según el tipo de problema de red:

| Situación | Banner |
|-----------|--------|
| Nuestro WS se desconectó | "Reconectando..." + spinner (ámbar) |
| El otro participante perdió el WS | "El otro participante perdió la conexión" (ámbar oscuro) |
| WS reconectado | Banner desaparece |

Los banners son mutuamente excluyentes: si ambos tienen problemas, se prioriza el propio.

---

## Pantalla IncomingCallScreen — Timbre del proveedor

Se muestra cuando llega el FCM `incoming_call`. Reproduce el tono del sistema en loop (`FlutterRingtonePlayer`). Muestra el nombre del cliente obtenido del campo `caller_name` del FCM (fallback: `"Cliente"`).

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
flowchart TD
    A([FCM incoming_call]) --> B[handleIncomingCall\nestado → ringing\nconecta WS]
    B --> C[IncomingCallScreen se muestra]
    C --> D[Reproduce tono en loop]
    D --> E{Acción del proveedor}
    E -->|Presiona Aceptar| F[acceptCall\nestado → connecting]
    E -->|Presiona Rechazar| G[rejectCall\nestado → idle]
    E -->|Notificación contestar| H[auto-accept\naceptación automática]
    F --> I[Para tono]
    G --> I
    H --> F
    I --> J{Estado final}
    J -->|connecting o active| K([Navega a ActiveCallScreen\npushReplacement])
    J -->|rejected / timeout / ended| L([Muestra pantalla resultado\nluego pop])
```

El botón "Contestar" en la notificación del sistema activa `requestAutoAccept()` en `CallService`. Cuando `IncomingCallScreen` se monta, consume ese flag y acepta automáticamente.

---

## Pantalla ActiveCallScreen — Llamada en curso

Usada por el **cliente y el proveedor** después de que la llamada está conectada. Muestra video de Agora en pantalla completa con overlay local en esquina superior derecha.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
flowchart LR
    A([Estado: connecting]) --> B[ActiveCallScreen\nmuestra Conectando...]
    B --> C([Agora onJoinChannelSuccess])
    C --> D[Estado: active\nCronómetro arranca]
    D --> E{Cámara remota}
    E -->|encendida| F[Video remoto fullscreen\nAvatar detrás deslizado]
    E -->|apagada| G[Avatar con iniciales\nvisible]
    D --> H[Controles activos:\nMic · Cámara · Colgar · Altavoz · Girar]
```

**Comportamiento de video:**
- La cámara local **arranca apagada** al entrar. El usuario la enciende manualmente.
- Si la cámara remota se apaga, el video remoto se desliza fuera de pantalla y queda visible el avatar con iniciales.
- El avatar muestra las iniciales del `remoteName`. Si el nombre está vacío, muestra `"?"` — esto no debería ocurrir si el backend aplica el fallback `"Cliente"`.
- El cronómetro usa `callStartTime` del servicio. El servidor es la fuente de verdad: sincroniza el valor cada 5s vía `timer_sync` y corrige el valor local al reconectar.

---

## Widget reutilizable — `CallIconButton`

`CallIconButton` (`lib/widgets/calls/call_icon_button.dart`) es el botón estándar de llamada para incrustar en cualquier pantalla.

**Parámetros:**

| Parámetro | Tipo | Descripción |
|-----------|------|-------------|
| `proveedorUsuarioId` | `int` | `usuario_id` del proveedor (no `proveedor.id`) |
| `proveedorName` | `String` | Nombre a mostrar en la pantalla de llamada |
| `conversacionId` | `int?` | Vincula la llamada al chat (opcional) |

**Comportamiento:**
- Se deshabilita automáticamente cuando `CallService.hasActiveCall` es `true`
- Usa `onReady: goToActiveCallScreen` — navega a `ActiveCallScreen` de forma inmediata antes de que la REST complete
- Si `proveedorUsuarioId` no está disponible de forma síncrona (carga lazy), usar `_CallButtonWrapper` que llama `ensureCallContext()` en el primer tap y luego delega en `CallIconButton`

**Uso en pantallas donde `proveedorUsuarioId` se carga de forma diferida:**

```dart
// En la pantalla, pasar callWidget al header:
callWidget: isProveedor
    ? null
    : _CallButtonWrapper(controller: _controller),

// _CallButtonWrapper: primer tap → ensureCallContext() → initiateCall con onReady
// taps siguientes → CallIconButton directo (userId ya en caché)
```

---

## Observaciones técnicas

**El token Agora nunca viaja por FCM.**
FCM solo transporta el `call_id` y metadatos. El token Agora se genera en el backend únicamente cuando el proveedor acepta (`POST /accept`), y cada participante lo obtiene por HTTP autenticado. Esto evita que el token quede expuesto en logs de notificaciones.

**FCM como fallback, WS como canal primario.**
Todos los eventos críticos (`call_ended`, `call_accepted`, `call_rejected`) se envían primero por WS y luego por FCM. Si el WS no está disponible, el FCM garantiza la entrega eventual. Si el FCM llega cuando el estado ya es terminal (procesado por WS), los handlers FCM tienen un guard `!_isTerminalState(_state)` que lo ignora.

**El temporizador es autoritativo en el servidor.**
`_broadcast_timer` emite `timer_sync` cada 5 segundos con el tiempo transcurrido calculado desde `aceptada_at` en BD. El cliente ajusta `_callStartTime` en cada sync para corregir desvíos de reloj locales o gaps por reconexión.

**Reconexión WS con backoff exponencial y detección de TCP stall.**
Al perder el WS, Flutter reintenta en `[2, 4, 8, 16, 30]` segundos. Cada intento lanza un `_connectAttemptTimer` de 8s: si el canal no produce mensajes en ese tiempo, se asume que el socket TCP quedó *stalled* y se fuerza la limpieza para habilitar el siguiente backoff. El `_connectionIssueTimer` de 30s es la ventana total máxima y no se reinicia en intentos fallidos.

**Keepalive agresivo para detección rápida de caídas.**
Flutter envía pings cada 6s. El servidor tiene `CALL_WS_PING_TIMEOUT = 10s`. Esto garantiza que el servidor detecte una desconexión en ≤ 10s (en vez de los 45s anteriores), reduciendo el tiempo que A espera a que B reconecte.

**La generación del token Agora es única.**
Solo existe en `LlamadaService.accept_call()`. El cliente obtiene el mismo canal y su token vía `GET /token`. La renovación de token está implementada vía `request_token_renewal` → `token_renewed` en el canal WS.

**`ProviderCallScreen` no está conectada al sistema.**
Usa el paquete `camera` para mostrar un preview local. El chat es una lista en memoria. Colgar hace `Navigator.pop()` sin llamar al backend. Es un prototipo visual y **no debe usarse en producción**.

**Cámara local apagada por defecto al entrar a la llamada.**
`publishCameraTrack: false` en `ChannelMediaOptions`. El micrófono sí está activo desde el inicio. El usuario activa la cámara manualmente.
