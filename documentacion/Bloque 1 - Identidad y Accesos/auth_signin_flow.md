# Flujo de Autenticación — Sign In

> Regla de negocio central: **Autenticación con Validación de Versión y FCM**. El proceso no solo valida credenciales (Argon2), sino que obliga a verificar la compatibilidad de la versión del Backend mediante JWT, registra el dispositivo en Firebase para notificaciones, y enruta dinámicamente según el rol.

---

## Componentes involucrados

| Capa | Componente | Rol |
|---|---|---|
| Frontend (Flutter) | `LoginScreen` & `LoginController` | Captura entrada, valida reglas locales y gobierna el estado (Loading/Error/Success). |
| Core (Flutter) | `AuthServiceImpl` & `SessionService`| Transmisión HTTP, persistencia en SQLite/Memoria y decodificación JWT local. |
| Integración | `FcmService` (Firebase) | Obtiene el token de notificaciones push del hardware actual. |
| Backend (FastAPI) | `POST /auth/login` | Cómputo de seguridad criptográfica y emisión del token HS256. |
| Backend (FastAPI) | `GET /auth/decode-token` | Compara la versión de la app cliente vs el servidor (`BACKEND_TOKEN_VERSION`). |

---

## Flujo Maestro Estructural

Todo el ciclo de vida, desde que el usuario ingresa sus datos hasta que se le rutea a su pantalla de inicio, sigue esta secuencia ininterrumpida. Si un eslabón falla, la cadena térmica corta la navegación y devuelve un error visual.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant App as App (Flutter)
    participant BE as Backend
    participant DB as PostgreSQL
    participant FCM as Firebase / Push

    App->>App: Valida campos en blanco / formato
    App->>BE: POST /auth/login {email, password}
    
    BE->>DB: Busca email
    DB-->>BE: Retorna usuario
    BE->>BE: Verifica hash (Argon2)
    
    alt Credenciales Inválidas
        BE-->>App: 401 Unauthorized / 404 Not Found
        App->>App: Muestra alerta de credenciales
    else Contraseña Correcta
        BE->>BE: Genera JWT (Válido: 2 años)
        BE-->>App: 200 OK {access_token, user_id}
        
        App->>BE: GET /auth/decode-token (Header: Bearer)
        Note over BE: Valida BACKEND_TOKEN_VERSION
        
        alt Versión Incompatible
            BE-->>App: 426 Upgrade Required
            App->>App: clearSession() + Fuerza pantalla de Update
        else Versión Correcta
            BE-->>App: 200 OK
            App->>App: Guarda token en SharedPreferences
            
            App->>FCM: requestPermission() & getToken()
            FCM-->>App: device_fcm_token
            App->>BE: POST /fcm/token {fcm_token}
            BE-->>App: 200 (Registra dispositivo, max 5)
            
            App->>App: Decodifica Rol desde JWT
            alt Rol == CLIENTE_FINAL
                App->>BE: loadClienteId()
                BE-->>App: cliente_id
                App->>App: Navega a ClienteShellScreen
            else Rol == PROVEEDOR
                App->>App: Navega a ProviderLayout
            end
        end
    end
```

---

## Observaciones Técnicas Críticas

**Estrategia de Decodificación del JWT:**
El Frontend decodifica el token en vivo usando librerías de Dart (split base64) para leer el arreglo `roles[]` y saber a dónde navegar sin necesidad de pegarle a la Base de Datos nuevamente, ahorrando latencia vital en el arranque.

**Protección contra App Obsoletas (Bloqueo 426):**
La app tiene un control férreo sobre el versionamiento mediante `GET /auth/decode-token`. Incluso si la contraseña es correcta, si el backend determina que el JWT porta una firma de versión inferior a la variable de entorno `BACKEND_TOKEN_VERSION`, la app se auto-bloquea y purga el almacenamiento obligando al usuario a actualizar en la Store.

**Gestión de Dispositivos (Límite Firebase):**
El orquestador de API en el Backend desecha tokens huérfanos transparentemente; acepta un máximo de 5 dispositivos activos para `POST /fcm/token` y, de superarlo, elimina matemáticamente el registro más antiguo (cola FIFO).
