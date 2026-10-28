# Flujo de Registro de Proveedor

> Regla de negocio central: **Registro en 2 pasos con validación Pydantic preventiva**. El sistema debe asegurar que los datos del proveedor (incluyendo cédula/RUC) sean válidos *antes* de enviar el correo de verificación.

---

## Componentes involucrados

| Componente | Rol |
|---|---|
| `UserRegistrationScreen` / `crear_proveedor` | Frontend (Flutter) — Recibe datos y coordina el flujo de pantallas. |
| `SignupService` (Flutter) | Cliente HTTP que habla con el API de registro. |
| `POST /api/v1/signup/provider/pre-verify` | Backend — (Pydantic) Valida la cédula, correo y datos, y dispara el código por email si es válido. |
| `email_pre_verification_service` | Backend — Genera token temporal y usa SMTP2GO para enviar correo al proveedor. |
| `POST /api/v1/signup/provider/confirm` | Backend — Toma el código OTP, lo consolida y guarda finalmente en la BD (PostgreSQL). |

---

## Flujo Principal — Registro Exitoso

El proveedor ingresa sus datos. La validación estricta de formato e integridad ocurre *primero* para asegurar la veracidad de la información antes de generar el código OTP y evitar el envío de correos si la cédula es inválida.

```mermaid
%%{init: {'theme': 'base', 'themeVariables': {'primaryColor': '#ffffff', 'primaryTextColor': '#000000', 'primaryBorderColor': '#000000', 'lineColor': '#000000', 'secondaryColor': '#eeeeee'}}}%%
sequenceDiagram
    participant App as App (Flutter)
    participant BE_Pre as Backend /pre-verify
    participant Correo as SMTP2GO (Email)
    participant BE_Conf as Backend /confirm
    participant BD as PostgreSQL

    App->>App: Proveedor llena formulario
    App->>BE_Pre: POST /signup/provider/pre-verify (JSON datos completos)
    
    Note over BE_Pre: Validación estricta Pydantic<br/>(Cédula/RUC, formato de correo)
    
    alt Datos Inválidos o Duplicados
        BE_Pre-->>App: 422 Unprocessable Entity o 400 Bad Request
        App->>App: Muestra alerta roja en formulario
    else Datos Válidos
        BE_Pre->>BE_Pre: Genera Token OTP (ej. 123456)
        BE_Pre->>Correo: Envía código de 6 dígitos
        BE_Pre-->>App: 200 OK (Email enviado)
        App->>App: Navega a pantalla OTP
        
        Correo->>App: (El usuario lee el correo)
        App->>BE_Conf: POST /signup/provider/confirm {otp, correo, datos...}
        
        Note over BE_Conf: Verifica token en la caché temporal
        
        alt Token Incorrecto/Expirado
            BE_Conf-->>App: 400 Bad Request (Token inválido)
        else Token Correcto
            BE_Conf->>BD: INSERT INTO proveedor...
            BE_Conf-->>App: 201 Created (Éxito + JWT Token)
            App->>App: Redirige a Home de Proveedor
        end
    end
```

---

## Observaciones Técnicas

**Validación Preventiva (Pydantic / BD)**
El flujo está diseñado para enviar el correo de verificación *únicamente* después de validar fuertemente los datos a nivel de lógica profunda (Pydantic) y restricciones de base de datos. Esto evita que un usuario avance a la verificación por correo si, por ejemplo, proporciona una cédula inválida que eventualmente detendría el proceso. La validación funge como una barrera inicial garantizando consistencia.

**OTP en Memoria / Caché**
Los códigos OTP tienen un tiempo de vida útil corto (por defecto definido en las variables de entorno `RESET_TOKEN_EXPIRE_MINUTES` aunque para verificación de registro sigue la misma filosofía).
