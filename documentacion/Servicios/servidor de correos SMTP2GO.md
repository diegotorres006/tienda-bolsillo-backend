# Documentación: Cambios en Sistema de Correos Transaccionales con SMTP2GO

## Resumen Ejecutivo

Se ha refactorizado completamente el sistema de envío de correos transaccionales de Tienda Bolsillo, incluyendo:
- Nueva cuenta en SMTP2GO
- Correo remitente unificado
- Diseño visual mejorado y consistente
- Redacción clara y profesional en todas las plantillas

---

## Credenciales SMTP2GO

### Cuenta Nueva
- **Email de la cuenta:** `no-responder@tiendabolsillo.com`
- **API Key:** `api-C1CFCB0A610A49178F9871EB51F5E05A`
- **Proveedor de email:** SMTP2GO
- **API Endpoint:** `https://api.smtp2go.com/v3/email/send`

### Configuración del Dominio
- **Dominio verificado:** `tiendabolsillo.com`
- **Registros DNS configurados:**
  - `em1111051` → `return.smtp2go.net` (CNAME para devoluciones)
  - `s1111051._domainkey` → `dkim.smtp2go.net` (CNAME para DKIM)
  - `link` → `track.smtp2go.net` (CNAME para seguimiento de clics)

---

## Cambios en Configuración

### Archivo: `src/backend/tdservice/src/tdservice/config.json`

```json
{
  "smtp_email_api_key": "api-C1CFCB0A610A49178F9871EB51F5E05A",
  "smtp_email_api_url": "https://api.smtp2go.com/v3/email/send",
  "smtp_email_from": "no-responder@tiendabolsillo.com",
  "smtp_email_from_name": "Tienda Bolsillo"
}


## Cambios en Email Service

### Archivo: `src/backend/tdservice/src/tdservice/app/services/email_service.py`

#### 1. **Correo de Verificación de Cuenta**
**Método:** `_build_verification_email_body()` y `_build_verification_text_body()`

**Cambios:**
- ✅ Asunto actualizado: `"Tienda Bolsillo VERIFICA TU CUENTA"`
- ✅ Diseño visual mejorado con logo de Tienda Bolsillo (150px)
- ✅ Título "¡Ya falta poco!" en negrita centrado
- ✅ Código de verificación en caja destacada con:
  - Fondo gris claro (#f8f9fa)
  - Borde azul (2px, #3498db)
  - Esquinas redondeadas (border-radius: 5px)
  - Fuente monoespaciada, tamaño 28px
- ✅ Redacción clara y directa:
  - "¡Gracias por registrarte en Tienda Bolsillo!"
  - "Para completar tu registro, por favor ingresa el siguiente código..."
  - "Por tu seguridad, este código expirará en X horas."
- ✅ Incluye sección de "Confidencialidad y Cumplimiento Legal"

**Estructura del correo:**
```
[Logo Tienda Bolsillo 150px]
¡Ya falta poco!
---
¡Gracias por registrarte en Tienda Bolsillo!
Para completar tu registro, ingresa el código:
[CÓDIGO EN CAJA DESTACADA]
Por tu seguridad, expira en X horas.
---
Bienvenido/a, a la experiencia de comercio digital en venta social.
---
Confidencialidad y Cumplimiento Legal
© 2026 Tienda Bolsillo
```

#### 2. **Correo de Restablecimiento de Contraseña**
**Método:** `_build_email_body()` y `_build_text_body()`

**Cambios:**
- ✅ Asunto: `"Restablecer contraseña - Tienda Bolsillo"`
- ✅ Diseño visual consistente con el de verificación:
  - Logo de Tienda Bolsillo (150px)
  - Título "Tienda Bolsillo" en negrita centrado
  - Título "Restablecer contraseña" en tamaño 24px
- ✅ Código de verificación en la misma caja destacada
- ✅ Redacción clara:
  - "¡Hola!"
  - "Recibimos una solicitud para restablecer la contraseña..."
  - "Por favor ingresa el siguiente código para crear una nueva contraseña"
  - "Por tu seguridad, este código expirará en 60 minutos"
- ✅ Instrucción clara: "Si no solicitaste este cambio, puedes ignorar este correo"

**Estructura del correo:**
```
Tienda Bolsillo
[Logo 150px]
Restablecer contraseña
---
¡Hola!
Recibimos una solicitud para restablecer la contraseña...
[CÓDIGO EN CAJA DESTACADA]
Por tu seguridad, expira en 60 minutos.
Si no solicitaste, ignora este correo.
---
Si necesitas ayuda, contacta a soporte
© 2026 Tienda Bolsillo
```

---

## Características Técnicas

### Logo
- **URL:** `https://i.imgur.com/blW5LaQ.png`
- **Hosting:** Imgur (servicio público y confiable)
- **Tamaño en correos:** 150px de ancho

### Estilos Visuales Consistentes
- **Font:** Arial, sans-serif
- **Código destacado:**
  - Font-size: 28px
  - Font-family: monospace
  - Letter-spacing: 3px
  - Font-weight: bold
  - Color: #333
  - Fondo: #f8f9fa
  - Borde: 2px solid #3498db
  - Border-radius: 5px

### Expiración de Códigos
- **Verificación:** Configurable en `config.json` (por defecto 6 horas)
- **Restablecimiento:** Fijo en 60 minutos

---

## Variables de Entorno Recomendadas

```bash
# Opcional (si se usan las configuradas en config.json):
SMTP_EMAIL_API_KEY=api-C1CFCB0A610A49178F9871EB51F5E05A
SMTP_EMAIL_FROM=no-responder@tiendabolsillo.com
SMTP_EMAIL_FROM_NAME=Tienda Bolsillo
```

---

## Verificación Post-Implementación

Checklist para verificar que los cambios funcionan correctamente:

- [ ] Los correos se envían desde `no-responder@tiendabolsillo.com`
- [ ] El logo de Tienda Bolsillo se muestra correctamente en ambos correos
- [ ] El código de verificación aparece en una caja destacada azul
- [ ] El texto del correo de verificación es claro y fácil de entender
- [ ] El correo de restablecimiento sigue el mismo diseño que el de verificación
- [ ] Los correos no llegan a la carpeta de spam
- [ ] La expiración de códigos funciona correctamente

---

## Archivos Modificados

| Archivo | Cambios |
|---------|---------|
| `src/backend/tdservice/src/tdservice/config.json` | API Key y correo remitente actualizados |
| `src/backend/tdservice/src/tdservice/app/services/email_service.py` | Plantillas de correo rediseñadas y mejoradas |

---

## Notas Importantes

1. **Dominio verificado:** El dominio `tiendabolsillo.com` está verificado en SMTP2GO con los registros DNS configurados.

2. **Sin respuesta:** El correo `no-responder@tiendabolsillo.com` está configurado como "no-reply", lo que indica a los clientes de correo que no esperen respuestas automáticas.

3. **Consistencia visual:** Ambos tipos de correos (verificación y restablecimiento) comparten el mismo diseño visual para mantener una identidad de marca consistente.

4. **Cumplimiento legal:** El correo de verificación incluye una sección de "Confidencialidad y Cumplimiento Legal" de acuerdo con regulaciones ecuatorianas.

5. **Reintentos automáticos:** El sistema implementa reintentos automáticos (hasta 3 intentos) con backoff exponencial en caso de fallos en la conexión con SMTP2GO.

---

## Historial de Cambios

| Versión | Fecha | Descripción |
|---------|-------|-------------|
| 1.0 | 2026-05-11 | Implementación inicial con nueva cuenta SMTP2GO y rediseño de plantillas |

