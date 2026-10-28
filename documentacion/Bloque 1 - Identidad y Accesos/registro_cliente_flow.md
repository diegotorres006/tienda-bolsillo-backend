# Flujo de Registro de Cliente

> Regla de negocio central: **Registro en 1 paso con captura de adjuntos.** El cliente provee sus datos y el PDF de su documento de identidad directamente. No se requiere verificación OTP previa por correo, el usuario nace en estado ACTIVO directamente en la BD.

---

## Componentes involucrados

| Componente | Rol |
|---|---|
| `UserRegistrationScreen` / `registro_cliente` | Frontend (Flutter) — Captura el formulario de onboarding y el archivo PDF. |
| `SignupService` (Flutter) | Cliente HTTP. Empaqueta el request como `multipart/form-data`. |
| `POST /api/v1/signup/customer` | Backend — Recibe el JSON (validado por Pydantic) y procesa físicamente el archivo PDF. |
| Base de Datos (PostgreSQL) | Persiste el `Usuario` (con JWT) y el `Cliente`. |

---

## Flujo Principal — Registro Exitoso

El cliente anexa su documento e ingresa sus datos sensibles. Todo el request se tramita bajo integridad transaccional de Base de Datos.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant App as App (Flutter)
    participant BE as Backend /signup/customer
    participant BD as PostgreSQL

    App->>App: Cliente llena datos y adjunta PDF Cédula
    App->>BE: POST /signup/customer (Multipart Form + Archivo)
    
    Note over BE: Validación Pydantic (ClienteSignupRequest)
    
    alt Datos incompletos o Correo existente
        BE-->>App: 422 Unprocessable Entity o 400 Bad Request
        App->>App: Muestra alerta de error en pantalla
    else Payload y PDF Correctos
        BE->>BE: Hashea contraseña de usuario
        BE->>BD: Inicia Transacción SQL
        BD-->>BE: Almacena PDF y Asigna código único
        BE->>BD: INSERT Usuario y Perfil Cliente (Estado: ACTIVO)
        BD-->>BE: Transacción exitosa
        BE-->>App: 201 Created (Token JWT devuelto al cliente)
        App->>App: Remueve formulario e ingresa al Home
    end
```

---

## Observaciones Técnicas

**Integridad Multipart**
Para subir el PDF de la cédula en conjunto con los datos estructurados, el backend FastAPI usa `Form(...)` para capturar el JSON serializado dentro de un payload con cabecera `multipart/form-data`, permitiendo que el objeto Pydantic valide todo y reciba el binario simultáneamente sin perder la tipificación estricta.

**Activación Directa**
A diferencia de los proveedores que inician en estado `PENDIENTE` para revisión humana posterior (o verificación de correo), la arquitectura dictamina que los clientes asumen el estado `ACTIVO` post-registro, pudiendo operar en el catálogo de ofertas inmediatamente.
