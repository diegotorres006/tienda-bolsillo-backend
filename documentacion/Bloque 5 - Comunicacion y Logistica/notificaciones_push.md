# Notificaciones Push — Sistema Completo

> **Bloque 5 · Comunicación y Logística**
> Proyecto: Tienda Bolsillo · Fecha: 2026-04-23

---

## Tabla de contenidos

1. [Visión general](#visión-general)
2. [Arquitectura del sistema](#arquitectura-del-sistema)
3. [Backend — Capas y componentes](#backend--capas-y-componentes)
   - [Modelo de base de datos](#modelo-de-base-de-datos-notificacionpy)
   - [Capa de envío FCM](#capa-de-envío-fcm-pushpy)
   - [Servicio de persistencia](#servicio-de-persistencia-notificacion_servicepy)
   - [Servicio de negocio](#servicio-de-negocio-notification_fcm_servicepy)
   - [Plantillas de mensajes](#plantillas-de-mensajes-mensajes_fcmpy)
   - [API REST](#api-rest-notificationspy)
4. [Frontend Flutter — Capas y componentes](#frontend-flutter--capas-y-componentes)
   - [Configuración Firebase](#configuración-firebase-firebase_optionsdart)
   - [Registro de token FCM](#registro-de-token-fcm-fcm_servicedart)
   - [Inicialización de notificaciones](#inicialización-de-notificaciones-inicializar_app_notificacionesdart)
   - [Servicio de notificaciones Flutter](#servicio-de-notificaciones-flutter-notification_servicedart)
   - [Bootstrap de la app](#bootstrap-de-la-app-app_bootstrapdart)
5. [Tipos de notificaciones](#tipos-de-notificaciones)
6. [Flujos end-to-end](#flujos-end-to-end)
7. [Canales Android](#canales-android)
8. [Preferencias de usuario](#preferencias-de-usuario)
9. [Navegación automática por tipo](#navegación-automática-por-tipo)
10. [Reglas de resiliencia](#reglas-de-resiliencia)

---

## Visión general

El sistema de notificaciones de Tienda Bolsillo usa **Firebase Cloud Messaging (FCM)** como transporte y una capa propia de persistencia en PostgreSQL para el historial en app. Cada evento del dominio (nueva oferta, oferta aceptada, cambio de estado de entrega, etc.) genera:

1. Un **mensaje FCM** enviado al dispositivo o dispositivos del usuario destinatario.
2. Una **notificación persistida** en la tabla `notificaciones` de la base de datos, visible desde la bandeja in-app.

```
┌──────────────┐   evento   ┌─────────────────────┐   FCM API   ┌───────────┐
│  Endpoint /  │──────────► │ NotificationService  │────────────► │  Firebase │
│  servicio    │            │ (FCM + negocio)       │             │  FCM      │
└──────────────┘            └──────────┬──────────┘             └─────┬─────┘
                                       │ save_safe()                   │ push
                            ┌──────────▼──────────┐             ┌─────▼─────┐
                            │ NotificacionService  │             │ Dispositivo│
                            │ (persistencia BD)    │             │ (Flutter)  │
                            └──────────────────────┘             └───────────┘
```

---

## Arquitectura del sistema

```mermaid
graph TD
    subgraph Backend["Backend (FastAPI)"]
        EP[Endpoint / Servicio de dominio]
        NS[NotificationService<br/>notification_fcm_service.py]
        PS[NotificacionService<br/>notificacion_service.py]
        PY[push.py<br/>firebase_admin]
        DB[(PostgreSQL<br/>tabla notificaciones)]
        BT[BackgroundTasks]
    end

    subgraph Firebase["Firebase"]
        FCM[FCM Cloud]
    end

    subgraph Flutter["Frontend Flutter"]
        FS[FcmService<br/>registro de token]
        IS[inicializar_app_notificaciones.dart<br/>handlers FCM]
        FNS[NotificationService Flutter<br/>estado + paginación]
        LP[flutter_local_notifications<br/>notif locales]
        UI[Pantalla de notificaciones]
    end

    EP -->|registra tarea| BT
    BT -->|task async| NS
    NS -->|send_*_push_notification| PY
    NS -->|save_safe| PS
    PS -->|INSERT| DB
    PY -->|HTTP a FCM| FCM
    FCM -->|push| IS

    IS -->|foreground| LP
    IS -->|background| LP
    IS -->|addLocalNotification| FNS
    FNS -->|GET /notifications| DB
    FNS -->|notifyListeners| UI

    FS -->|POST /fcm/token| Backend
```

---

## Backend — Capas y componentes

### Modelo de base de datos (`Notificacion.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/app/models/Notificacion.py`

#### Tabla `notificaciones`

| Columna | Tipo | Descripción |
|---|---|---|
| `id` | `int` PK | Identificador autoincremental |
| `usuario_id` | `int` FK → `usuarios.id` | Destinatario (CASCADE delete) |
| `title` | `varchar(255)` | Título visible en la notificación |
| `body` | `text` | Cuerpo del mensaje |
| `type` | `varchar(50)` | Tipo (ver enum `TipoNotificacion`) |
| `data` | `jsonb` | Payload extra para navegación |
| `target_route` | `varchar(500)` | Ruta destino opcional |
| `is_read` | `boolean` | Leída por el usuario (default `false`) |
| `es_finalizada` | `boolean` | Oferta/solicitud ya cerrada (default `false`) |
| `created_at` | `timestamp` | Fecha de creación |

#### Enum `TipoNotificacion`

```python
CALL_INCOMING | CALL_MISSED | CALL_REJECTED
NEW_OFFER | OFFER_UPDATED | OFFER_ACCEPTED
NEW_REQUEST | REQUEST_UPDATED
TRANSACTION_VALIDATED
DELIVERY_CONFIRMED | DELIVERY_STATUS_UPDATED
DELIVERY_CONFIRMATION_REMINDER_CLIENT
DELIVERY_PREPARATION_REMINDER_PROVIDER
NEW_PAYMENT_VOUCHER
GENERAL
```

> El campo `type` se almacena como `varchar` (no como ENUM Postgres) para evitar migraciones costosas al agregar nuevos tipos.

---

### Capa de envío FCM (`push.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/notification/push.py`

Inicializa el SDK de Firebase usando el archivo de credenciales `firebase.json` empaquetado junto al módulo.

#### Funciones expuestas

| Función | Descripción |
|---|---|
| `send_mobile_push_notification(fcm_token, title, body, data)` | Envía notificación visual a dispositivos iOS/Android con `notification` payload y configuración APNS/Android |
| `send_web_push_notification(fcm_token, title, body, data)` | Envía notificación al cliente web con urgencia `high` via `WebpushConfig` |
| `send_call_notification(fcm_token, data)` | Mensaje **data-only** para eventos de llamada. Sin `notification` payload → el app controla la presentación. Alta prioridad Android (Doze mode), silent push iOS |

```mermaid
flowchart LR
    NS[NotificationService] -->|plataforma == web| SW[send_web_push_notification]
    NS -->|plataforma != web| SM[send_mobile_push_notification]
    CallService -->|eventos de llamada| SC[send_call_notification]
    SW & SM & SC --> FCM_API[Firebase Admin SDK\nfirebase_admin.messaging.send]
```

---

### Servicio de persistencia (`notificacion_service.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/app/services/notificacion_service.py`

Clase estática `NotificacionService`. **Regla fundamental:** si falla el guardado en BD, **no debe interrumpir** el flujo principal (envío FCM).

#### Métodos

| Método | Parámetros | Descripción |
|---|---|---|
| `save(db, usuario_id, title, body, notif_type, data?, target_route?, es_finalizada?)` | sesión compartida | Guarda en BD. Puede lanzar excepciones → usar dentro de `try/except` |
| `save_safe(usuario_id, title, body, notif_type, data?, target_route?, es_finalizada?)` | sin sesión | Abre su propia `SessionLocal`. **Nunca lanza excepciones**. Usar cuando el fallo no debe afectar la sesión del llamador |
| `marcar_finalizadas_por_oferta(oferta_id)` | — | Marca `es_finalizada=True` en todas las notificaciones cuyo `data->>'offer_id'` coincida |
| `count_unread(db, usuario_id)` | — | Cuenta notificaciones no leídas |
| `list_for_user(db, usuario_id, page, limit, unread_only, types?, excluir_finalizadas)` | — | Paginado con filtros. Retorna `(items, total, total_pages)` |
| `mark_read(db, notificacion_id, usuario_id)` | — | Marca una notificación como leída |
| `mark_all_read(db, usuario_id)` | — | Marca todas las notificaciones del usuario como leídas |
| `delete_old(db, dias=14, segundos_test?)` | — | Limpieza periódica. Elimina notificaciones más antiguas que `dias` días |

```mermaid
sequenceDiagram
    participant S as Servicio llamador
    participant NS as NotificacionService
    participant BD as PostgreSQL

    S->>NS: save_safe(usuario_id, title, body, type, data)
    NS->>BD: SessionLocal().open()
    NS->>BD: INSERT INTO notificaciones
    BD-->>NS: OK / Error
    NS->>BD: session.close()
    Note over NS: Excepciones capturadas internamente
    NS-->>S: None (silencioso)
```

---

### Servicio de negocio (`notification_fcm_service.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/app/services/notification_fcm_service.py`

Clase estática `NotificationService`. Coordina:
- Resolución de destinatario (consultas a BD)
- Generación del mensaje con `parse_message`
- Envío FCM via `push.py`
- Persistencia via `NotificacionService.save_safe`

Todos los métodos **públicos** registran una tarea en `BackgroundTasks` de FastAPI. Las tareas crean su propia `SessionLocal` (la sesión del request ya está cerrada cuando se ejecutan).

#### Métodos públicos

| Método | Destinatario | Evento |
|---|---|---|
| `new_offer_to_client_notify` | Cliente de la solicitud | Proveedor creó nueva oferta |
| `offer_updated_to_client_notify` | Cliente de la solicitud | Proveedor actualizó su oferta |
| `request_updated_to_providers_notify` | Proveedores con oferta activa | Cliente editó la solicitud |
| `new_request_to_matching_providers_notify` | Proveedores con categorías compatibles | Cliente publicó nueva solicitud |
| `offer_accepted_to_provider_notify` | Proveedor ganador | Cliente aceptó la oferta |
| `transaction_validated_to_client_notify` | Cliente | Pago confirmado por proveedor |
| `delivery_confirmed_to_provider_notify` | Proveedor | Cliente confirmó recepción |
| `delivery_status_updated_to_client_notify` | Cliente | Cambio de estado de entrega |
| `new_payment_voucher_to_provider_notify` | Proveedor | Cliente subió comprobante de pago |
| `delivery_confirmation_reminder_to_client` | Cliente | Recordatorio de confirmación (síncrono, llamado desde worker) |
| `delivery_preparation_reminder_to_provider` | Proveedor | Recordatorio de preparación/despacho (síncrono, desde worker) |

#### Flujo interno de cada task

```mermaid
flowchart TD
    T[Task async] --> Q[Consulta BD\nresolver destinatario]
    Q --> P[parse_message\nplantilla + variables]
    P --> E[_send_to_user\nrecorrer dispositivos]
    E --> D{plataforma}
    D -->|web| SW[send_web_push_notification]
    D -->|mobile| SM[send_mobile_push_notification]
    P --> SS[NotificacionService.save_safe\npersistir en BD]
```

#### `_send_to_user` — multi-device

El sistema soporta múltiples dispositivos por usuario (`DispositivoUsuario`). El método `_send_to_user` itera todos los dispositivos del usuario y envía el mensaje a cada uno. Los errores por dispositivo son silenciados individualmente (un token inválido no bloquea el envío a los demás).

---

### Plantillas de mensajes (`mensajes_fcm.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/app/utils/mensajes_fcm.py`

Diccionario `MESSAGES` con plantillas para cada `NotificationTypeEnum`. Las variables se interpolan con el prefijo `:` (ej. `:provider_name`, `:total`).

#### Catálogo de plantillas

| Tipo | Título | Cuerpo | Variables |
|---|---|---|---|
| `NEW_REQUEST` | `Nueva solicitud: :titulo` | `Un cliente publicó: :descripcion` | `titulo`, `descripcion`, `solicitud_id` |
| `NEW_OFFER` | `Nueva oferta de :provider_name` | `:items_count producto(s) · $:total` | `provider_name`, `items_count`, `total`, `solicitud_id`, `offer_id` |
| `OFFER_UPDATED` | `:provider_name actualizó su oferta` | `Revisa los nuevos precios · $:total` | `provider_name`, `total`, `solicitud_id`, `offer_id` |
| `REQUEST_UPDATED` | `Solicitud actualizada` | `El cliente actualizó ':titulo'` | `titulo`, `solicitud_id` |
| `OFFER_ACCEPTED` | `¡Oferta aceptada: ':titulo'` | `El cliente aceptó tu oferta de $:total` | `titulo`, `total`, `solicitud_id`, `offer_id` |
| `TRANSACTION_VALIDATED` | `Pago confirmado: ':titulo'` | `$:total confirmado por :provider_name` | `titulo`, `total`, `provider_name`, `transaccion_id`, `solicitud_id`, `offer_id` |
| `DELIVERY_CONFIRMED` | `Entrega confirmada: :titulo` | `El cliente confirmó la recepción.` | `titulo`, `transaccion_id`, `offer_id` |
| `DELIVERY_STATUS_UPDATED` | `Actualización de entrega: :titulo` | `:estado_mensaje` | `titulo`, `estado_mensaje`, `transaccion_id`, `offer_id` |
| `DELIVERY_CONFIRMATION_REMINDER_CLIENT` | `Confirma la recepción de tu pedido` | `Tu entrega ':titulo' ya puede ser confirmada.` | `titulo`, `transaccion_id`, `estado_entrega` |
| `DELIVERY_PREPARATION_REMINDER_PROVIDER` | `Recordatorio de preparación y despacho` | `La entrega ':titulo' sigue en :estado_entrega.` | `titulo`, `transaccion_id`, `estado_entrega` |
| `CHAT_MESSAGE` | `Nuevo mensaje de :sender_name` | `:preview` | `sender_name`, `preview`, `conversacion_id` |
| `NEW_PAYMENT_VOUCHER` | `Solicitud de pago: :titulo` | `:cliente_name ha subido un comprobante por $:total.` | `titulo`, `cliente_name`, `total`, `transaccion_id` |

#### Función `parse_message`

```python
def parse_message(template_key: NotificationTypeEnum, data: dict) -> dict:
    # Copia profunda del template (no muta el original)
    # Reemplaza :variable en title, body y data
```

---

### API REST (`notifications.py`)

**Archivo:** `src/backend/tdservice/src/tdservice/app/api/v1/notifications.py`  
**Prefijo:** `/notifications`  
**Auth:** JWT requerido en todos los endpoints

#### Endpoints

```
GET    /notifications/unread-count         → { "unread_count": int }
GET    /notifications/preferences          → ReminderPreferencesResponse
PATCH  /notifications/preferences          → ReminderPreferencesResponse
GET    /notifications                      → PaginatedNotificationsResponse
PATCH  /notifications/read-all             → { "status": "ok", "updated": int }
PATCH  /notifications/{notificacion_id}/read → { "status": "ok" }
```

#### Parámetros de listado (`GET /notifications`)

| Parámetro | Tipo | Default | Descripción |
|---|---|---|---|
| `page` | `int ≥ 1` | `1` | Página actual |
| `limit` | `int 1–100` | `20` | Elementos por página |
| `unread_only` | `bool` | `false` | Solo no leídas |
| `types` | `List[str]` | `[]` | Filtrar por tipo(s) |
| `excluir_finalizadas` | `bool` | `false` | Excluir notificaciones de ofertas/solicitudes finalizadas |

#### Schema `NotificacionSchema`

```json
{
  "id": 123,
  "title": "Nueva oferta de Proveedor X",
  "body": "3 producto(s) · $150.00",
  "type": "NEW_OFFER",
  "data": { "offer_id": "45", "solicitud_id": "12" },
  "target_route": null,
  "is_read": false,
  "created_at": "2026-04-23T10:30:00"
}
```

---

## Frontend Flutter — Capas y componentes

### Configuración Firebase (`firebase_options.dart`)

**Archivo:** `src/tienda_bolsillo/lib/firebase_options.dart`

Generado por FlutterFire CLI. Contiene las `FirebaseOptions` por plataforma.

| Plataforma | Project ID | App ID |
|---|---|---|
| Android | `tiendabolsillo-be5ed` | `1:111879413420:android:a5f8c3132b91b37d178909` |
| iOS / macOS | `tiendabolsillo-be5ed` | `1:111879413420:ios:199a7dec32efe3bd178909` |
| Web / Windows | `tiendabolsillo-be5ed` | `1:111879413420:web:39086e84f0b72246178909` |

Se usa en `main.dart`:
```dart
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
```

---

### Registro de token FCM (`fcm_service.dart`)

**Archivo:** `src/tienda_bolsillo/lib/service/fcm_service.dart`

Responsabilidades:
- Solicitar permiso de notificaciones según plataforma (Web, iOS, Android)
- Obtener el token FCM del dispositivo
- Registrar el token en el backend: `POST /fcm/token?fcm_token=...&current_platform=...`
- Al hacer logout: eliminar del backend + invalidar en Firebase (`deleteToken`)

```mermaid
sequenceDiagram
    participant App
    participant FcmService
    participant Firebase
    participant Backend

    App->>FcmService: registerToken()
    FcmService->>Firebase: requestPermission()
    Firebase-->>FcmService: AuthorizationStatus
    FcmService->>Firebase: getToken()
    Firebase-->>FcmService: fcmToken
    FcmService->>Backend: POST /fcm/token?fcm_token=...&current_platform=...
    Backend-->>FcmService: { "status": "ok" }

    Note over App,Backend: Al hacer logout
    App->>FcmService: unregisterToken()
    FcmService->>Backend: DELETE /fcm/token?fcm_token=...
    FcmService->>Firebase: deleteToken()
```

---

### Inicialización de notificaciones (`inicializar_app_notificaciones.dart`)

**Archivo:** `src/tienda_bolsillo/lib/service/inicializar_app_notificaciones.dart`

Módulo central que configura el pipeline completo de FCM y notificaciones locales.

#### Canales Android definidos

| Canal ID | Nombre | Importancia | Uso |
|---|---|---|---|
| `incoming_calls_v2` | Llamadas entrantes | MAX | Llamada entrante con full-screen intent, sonido del sistema y botón "Contestar" |
| `incoming_calls_foreground` | Llamada entrante (bandeja) | LOW | Llamada cuando la app está en foreground (sin sonido/banner, solo bandeja) |
| `chat_channel` | Chat | HIGH | Mensajes de chat en tiempo real |
| `offers` | Ofertas | HIGH | Nuevas ofertas, con botón "Ver oferta" |
| `default` | Notificaciones | HIGH | Canal por defecto para el resto de eventos |
| `ongoing_call` | Llamada en progreso | LOW | Notificación persistente de llamada activa en barra de estado |

#### Función `initializeNotificationFCMServices`

1. Inicializa `FlutterLocalNotificationsPlugin` con ícono `@mipmap/ic_launcher`
2. Solicita permisos de notificación
3. Configura opciones de presentación en foreground (alert, badge, sound)
4. Registra listeners:
   - `FirebaseMessaging.onMessage` → `_handleForegroundMessage`
   - `FirebaseMessaging.onMessageOpenedApp` → `_handleMessageOpenedApp`

#### Handler de background (`firebaseMessagingBackgroundHandler`)

Marcado con `@pragma('vm:entry-point')`. Corre en **isolate separado**. Solo muestra notificaciones locales (no accede a servicios de la app). Maneja: `incoming_call`, `call_accepted`, `call_timeout`, `call_rejected`, `call_ended`, `CHAT_MESSAGE`.

#### Estados del ciclo de vida y comportamiento

```mermaid
stateDiagram-v2
    [*] --> Terminada : App cerrada
    [*] --> Background : App minimizada
    [*] --> Foreground : App activa

    Terminada --> Terminada : FCM llega\n(background handler)
    Terminada --> Foreground : Usuario toca notificación\n(getInitialMessage)

    Background --> Background : FCM llega\n(background handler)
    Background --> Foreground : Usuario toca notificación\n(onMessageOpenedApp)

    Foreground --> Foreground : FCM llega\n(onMessage listener)
```

#### Navegación automática al tocar notificación

| Tipo | Pantalla destino |
|---|---|
| `NEW_REQUEST` | `RequestDetailScreen(solicitud)` |
| `NEW_OFFER`, `OFFER_UPDATED` | `OfertaDetalleScreen(solicitudId, ofertaId)` |
| `TRANSACTION_VALIDATED` | `EntregaDetalleScreen(transaccionId)` |
| `DELIVERY_CONFIRMED` | `CalificacionScreen(transaccionId)` |
| `DELIVERY_STATUS_UPDATED`, `*_REMINDER_*` | `EntregaDetalleScreen(transaccionId)` |
| `NEW_PAYMENT_VOUCHER` | `PagosProveedorScreen` |
| `CHAT_MESSAGE` | `ConversacionScreen` o `ChatListScreen` |

---

### Servicio de notificaciones Flutter (`notification_service.dart`)

**Archivo:** `src/tienda_bolsillo/lib/service/notification_service.dart`

`ChangeNotifier` registrado globalmente via `MultiProvider`. Centraliza el estado de la bandeja de notificaciones in-app.

#### Estado expuesto

| Propiedad | Tipo | Descripción |
|---|---|---|
| `items` | `List<NotificationModel>` | Lista actual (inmutable) |
| `unreadCount` | `int` | Contador real desde backend |
| `loading` | `bool` | Carga inicial en progreso |
| `isLoadingMore` | `bool` | Paginación en progreso |
| `hasMore` | `bool` | Hay más páginas disponibles |
| `activeFilter` | `NotificationFilter` | Filtro activo actual |
| `excluirFinalizadas` | `bool` | Sub-filtro activo |
| `deliveryClientRemindersEnabled` | `bool` | Recordatorios de cliente activos |
| `deliveryProviderRemindersEnabled` | `bool` | Recordatorios de proveedor activos |

#### Enum `NotificationFilter`

| Filtro | Tipos de backend |
|---|---|
| `todas` | (sin filtro) |
| `llamadas` | `CALL_INCOMING`, `CALL_MISSED`, `CALL_REJECTED`, `CALL_ACCEPTED` |
| `ofertas` | `NEW_OFFER`, `OFFER_UPDATED`, `OFFER_ACCEPTED`, `DELIVERY_CONFIRMED`, `DELIVERY_STATUS_UPDATED`, `DELIVERY_CONFIRMATION_REMINDER_CLIENT`, `DELIVERY_PREPARATION_REMINDER_PROVIDER`, `NEW_PAYMENT_VOUCHER` |
| `solicitudes` | `NEW_REQUEST`, `REQUEST_UPDATED` |
| `chat` | `CHAT_MESSAGE` |

#### Métodos principales

| Método | Descripción |
|---|---|
| `fetchNotifications({loadMore})` | Carga desde backend con filtro y paginación activos |
| `fetchUnreadCount()` | Obtiene contador real del backend |
| `addLocalNotification(...)` | Inserta en memoria sin round-trip (FCM en foreground). ID negativo para distinguirla |
| `markRead(id)` | Actualización optimista + `PATCH /notifications/{id}/read` |
| `markAllRead()` | Actualización optimista + `PATCH /notifications/read-all` |
| `setFilter(filter)` | Cambia filtro activo y recarga |
| `setExcluirFinalizadas(value)` | Cambia sub-filtro y recarga |
| `fetchReminderPreferences()` | Carga preferencias desde backend |
| `updateReminderPreferences(...)` | Actualiza con rollback automático si falla |

```mermaid
flowchart TD
    FCM_FG[FCM Foreground] -->|addLocalNotification| MEM[Lista en memoria]
    TAP[Usuario toca notif] -->|markRead| OPT[Optimistic update]
    OPT --> HTTP[PATCH /notifications/id/read]
    LOAD[fetchNotifications] -->|GET /notifications| BACK[Backend]
    BACK --> PARSE[NotificationModel.fromJson]
    PARSE --> MEM
    MEM -->|notifyListeners| UI[Widget reconstruye]
```

---

### Bootstrap de la app (`app_bootstrap.dart`)

**Archivo:** `src/tienda_bolsillo/lib/app_bootstrap.dart`

Función `buildApp()` que inicializa todos los servicios antes del primer frame:

```
CacheService.init()
  └─ CallService()
  └─ NotificationService()
  └─ ChatService()
  └─ setCallServiceRef / setNotificationServiceRef / setChatServiceRef
  └─ initializeNotificationFCMServices()
  └─ chatService.setShowNotificationFn(showChatLocalNotification)
  └─ MultiProvider( providers: [...] )
```

Función `schedulePostFrameTasks()` — ejecutada en el primer frame:

1. `FirebaseMessaging.instance.getInitialMessage()` — maneja el mensaje que abrió la app desde estado terminado
2. Si hay llamada pendiente, reintenta navegación
3. Carga filtro por defecto según rol (`solicitudes` para proveedor, `ofertas` para cliente)
4. `fetchReminderPreferences()` + `fetchNotifications()`
5. Conecta WebSocket del chat si está autenticado

---

## Tipos de notificaciones

Catálogo completo con destinatario y origen del evento:

| Tipo | Destinatario | Origen del evento | Persistida en BD |
|---|---|---|---|
| `NEW_OFFER` | Cliente | Proveedor crea oferta | ✅ |
| `OFFER_UPDATED` | Cliente | Proveedor actualiza oferta | ✅ |
| `OFFER_ACCEPTED` | Proveedor | Cliente acepta oferta | ✅ |
| `NEW_REQUEST` | Proveedores con categoría compatible | Cliente publica solicitud | ✅ |
| `REQUEST_UPDATED` | Proveedores con oferta activa | Cliente edita solicitud | ✅ |
| `TRANSACTION_VALIDATED` | Cliente | Proveedor valida pago | ✅ |
| `DELIVERY_CONFIRMED` | Proveedor | Cliente confirma recepción | ✅ |
| `DELIVERY_STATUS_UPDATED` | Cliente | Proveedor cambia estado de entrega | ✅ |
| `DELIVERY_CONFIRMATION_REMINDER_CLIENT` | Cliente | Worker periódico | ✅ |
| `DELIVERY_PREPARATION_REMINDER_PROVIDER` | Proveedor | Worker periódico | ✅ |
| `NEW_PAYMENT_VOUCHER` | Proveedor | Cliente sube comprobante de pago | ✅ |
| `CHAT_MESSAGE` | Usuario destinatario | Nuevo mensaje de chat | ❌ (solo FCM) |
| `CALL_INCOMING` | Usuario llamado | Inicio de llamada | ❌ (solo FCM data-only) |
| `CALL_MISSED` | Llamante | Timeout sin respuesta | ✅ (local) |
| `CALL_REJECTED` | Llamante | Receptor rechaza llamada | ✅ (local) |
| `GENERAL` | Cualquier usuario | Uso manual/admin | ✅ |

---

## Flujos end-to-end

### Flujo: Cliente recibe nueva oferta

```mermaid
sequenceDiagram
    participant P as Proveedor
    participant API as API /ofertas
    participant BT as BackgroundTasks
    participant NS as NotificationService
    participant BD as PostgreSQL
    participant FCM as Firebase FCM
    participant App as App Cliente

    P->>API: POST /ofertas
    API->>BT: new_offer_to_client_notify(...)
    API-->>P: 201 Created

    BT->>NS: _task_new_offer_to_client(oferta_id, ...)
    NS->>BD: Consultar cliente dueño de la solicitud
    NS->>BD: Consultar nombre_comercial del proveedor
    NS->>NS: parse_message(NEW_OFFER, {...})
    NS->>FCM: send_mobile_push_notification(token, ...)
    FCM-->>App: Push notification
    NS->>BD: NotificacionService.save_safe(...)
    BD-->>NS: OK

    App->>App: _handleForegroundMessage (si foreground)
    App->>App: addLocalNotification()
    App->>App: Muestra notif local canal 'offers'
```

### Flujo: Recordatorio periódico de entrega

```mermaid
sequenceDiagram
    participant W as Worker (Scheduler)
    participant NS as NotificationService
    participant BD as PostgreSQL
    participant FCM as Firebase FCM
    participant App as App Usuario

    W->>BD: Consultar entregas pendientes de confirmación
    BD-->>W: Lista de transacciones
    W->>BD: Verificar preferencias usuario (recordatorios activos)
    W->>NS: delivery_confirmation_reminder_to_client(db, usuario_id, ...)
    NS->>NS: parse_message(DELIVERY_CONFIRMATION_REMINDER_CLIENT, {...})
    NS->>FCM: send_mobile_push_notification(token, ...)
    FCM-->>App: Push notification
    NS->>BD: NotificacionService.save_safe(...)
```

---

## Canales Android

Los canales se definen en `inicializar_app_notificaciones.dart` y se crean automáticamente al inicializar el plugin:

```
incoming_calls_v2       ← Llamadas (MAX + full-screen + sonido sistema + vibracion)
incoming_calls_foreground ← Llamadas en foreground (LOW, solo bandeja)
ongoing_call            ← Llamada activa persistente (LOW, ongoing=true)
chat_channel            ← Chat (HIGH)
offers                  ← Ofertas con botón "Ver oferta" (HIGH)
default                 ← General (HIGH)
```

> **Nota:** El canal `incoming_calls_v2` reemplazó a `incoming_calls` (v1). Si el dispositivo ya tenía el canal anterior sin sonido, el usuario debe limpiar los datos de la app una vez para que aplique el tono del sistema.

La configuración nativa en Android (`AndroidManifest.xml`) debe declarar los permisos de notificación y el `FOREGROUND_SERVICE` para notificaciones de llamada.

---

## Preferencias de usuario

Los usuarios pueden desactivar los recordatorios logísticos automáticos. Las preferencias se almacenan en la tabla `usuarios`:

| Campo | Default | Descripción |
|---|---|---|
| `recordatorios_cliente_activos` | `true` | El worker enviará recordatorios de confirmación de entrega |
| `recordatorios_proveedor_activos` | `true` | El worker enviará recordatorios de preparación/despacho |

**API:**
```
GET  /notifications/preferences → estado actual
PATCH /notifications/preferences → { "recordatorios_cliente_activos": bool, "recordatorios_proveedor_activos": bool }
```

**Flutter:** El `NotificationService` carga y actualiza estas preferencias. En caso de fallo del PATCH, se hace rollback optimista.

---

## Navegación automática por tipo

Mapa completo de tipo → pantalla en la app Flutter:

```mermaid
graph LR
    NR[NEW_REQUEST] --> RDS[RequestDetailScreen]
    NO[NEW_OFFER\nOFFER_UPDATED] --> ODS[OfertaDetalleScreen]
    TV[TRANSACTION_VALIDATED\nDELIVERY_STATUS_UPDATED\n*_REMINDER_*] --> EDS[EntregaDetalleScreen]
    DC[DELIVERY_CONFIRMED] --> CS[CalificacionScreen]
    NPV[NEW_PAYMENT_VOUCHER] --> PPS[PagosProveedorScreen]
    CM[CHAT_MESSAGE] --> CVS[ConversacionScreen / ChatListScreen]
    IC[incoming_call] --> ICS[IncomingCallScreen]
    CA[call_accepted] --> ACS[ActiveCallScreen]
```

---

## Reglas de resiliencia

1. **Nunca bloquear el flujo principal por un fallo de notificación.** Usar siempre `save_safe` y `BackgroundTasks`.
2. **Errores por dispositivo son silenciosos.** Un token FCM inválido no detiene el envío a otros dispositivos del mismo usuario.
3. **El frontend usa actualización optimista** para marcar como leída. Si el servidor falla, la UI ya reflejó el cambio (sin rollback en este caso).
4. **Notificaciones con ID negativo** en Flutter son locales (solo en memoria), no se persisten en backend.
5. **El contador `unread_count`** se sincroniza desde el backend en cada carga inicial, no solo a partir de conteo local.
6. **Tokens FCM se eliminan al hacer logout** (del backend y de Firebase) para evitar notificaciones a sesiones cerradas.
7. **Preferencias de recordatorio**: si el PATCH falla, se hace rollback del estado en `NotificationService` para no mostrar UI desincronizada.
