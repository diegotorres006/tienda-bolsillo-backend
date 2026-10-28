# Diagnóstico: Registro mínimo + progresivo, y validación de identidad/negocio en Ecuador

> Estado: **diagnóstico**, no implementación. Ninguna decisión de aquí ha sido aprobada todavía — al final se listan opciones para elegir.

---

## 1. Por qué este diagnóstico

Hoy el registro de Tienda Bolsillo (ver `registro_cliente_proveedor_as_is.bpmn` en esta misma carpeta) exige **todo por adelantado antes de crear la cuenta**:

- **Cliente**: 3 pasos (acceso, datos personales, documento de identidad en PDF) → OTP → cuenta `ACTIVO`.
- **Proveedor / Mi Negocio**: 6 pasos (acceso, negocio, local con GPS, representante legal, datos bancarios, 3 documentos PDF) → OTP → cuenta `PENDIENTE`.

Es un registro largo — especialmente el de proveedor — antes de que la persona vea cualquier valor de la app. La pregunta que se investiga: ¿conviene reducir el registro inicial a lo mínimo indispensable y dejar que el resto se complete mientras la persona ya usa la app? Y si es así, ¿hay una API ecuatoriana que permita validar identidad/RUC en tiempo real para sostener esa reducción sin perder verificación?

---

## 2. Patrones de registro mínimo/progresivo en apps similares

### 2.1 El patrón general: "progressive profiling" / "progressive disclosure"

Es un patrón de UX bien documentado: se pide sólo lo mínimo para dejar entrar al usuario (a menudo solo email), y se le pide más información **en el momento en que la necesita** ("trigger moments") — por ejemplo, no se pide dirección de facturación hasta que el usuario hace clic en "Actualizar plan". La idea central es que cada campo adicional en el formulario inicial reduce la conversión, así que el dato se recolecta en el punto donde el usuario ya está motivado a darlo porque desbloquea algo que quiere hacer en ese instante.

### 2.2 Patrón "KYC por niveles" (fintech LatAm)

Es el patrón más directamente aplicable a un flujo con identidad/dinero de por medio. Se documenta comúnmente como 3-4 niveles:

- **Nivel 1 — Simplificado**: apertura sin entrevista presencial ni remota, requisitos de identificación mínimos, cuenta con límites bajos de transacción. Se completa en minutos.
- **Nivel 2 — Estándar**: captura de identificación oficial y validación de datos, sube el límite de operación.
- **Niveles 3-4 — Reforzado**: identificación presencial u otros métodos regulados, sin límite de depósito, aplicado a clientes de mayor riesgo.

La lógica: **el nivel de fricción de verificación es proporcional al riesgo/monto de lo que la cuenta puede hacer**, no un requisito plano para todos desde el día uno.

### 2.3 Patrón "regístrate rápido, pero no eres visible hasta completar el perfil" (marketplaces de servicios tipo Thumbtack / TaskRabbit)

Este es el más cercano al modelo de Tienda Bolsillo (marketplace inverso: cliente publica solicitud, proveedor oferta):

- En **Thumbtack**, para aparecer en resultados de búsqueda de clientes el profesional debe *terminar* de configurar su cuenta: completar perfil, preferencias de trabajo y método de pago. El registro en sí es rápido; lo que se gatea es la **visibilidad** ante clientes, no la creación de la cuenta.
- En **TaskRabbit**, el alta también avanza por pasos (cuenta → selección de servicios y zona → perfil → verificación de identidad) y el "tasker" no aparece en búsquedas hasta mapear su zona de trabajo y marcar disponibilidad. TaskRabbit además cobra una tarifa de registro que cubre el chequeo de antecedentes — un costo explícito que financia la verificación pesada, en vez de pedir todos los documentos gratis por adelantado.

**Conclusión del patrón**: estas plataformas no eliminan la verificación fuerte para proveedores — la **desacoplan del alta** y la usan como condición para la parte de la app que importa (aparecer ante clientes / cobrar), permitiendo que el usuario explore, configure y aprenda la app mientras tanto.

### 2.4 Cómo mapea esto a Tienda Bolsillo

| Nivel propuesto | Qué desbloquea | Dato mínimo requerido |
|---|---|---|
| **N0 – Cuenta creada** | Navegar catálogo, ver cómo funciona la app | email + contraseña + teléfono (sin OTP inmediato, o con OTP simple, sin documentos) |
| **N1 – Identidad validada** | Cliente: publicar una solicitud. Proveedor: completar perfil de negocio y enviar ofertas | número de cédula/RUC validado **en tiempo real contra una API** (sin subir PDF todavía) |
| **N2 – Verificación documental completa** | Cliente: sin cambio funcional relevante (ya opera desde N1). Proveedor: recibir pagos / que sus ofertas sean visibles para el cliente final | subir PDFs (cédula, RUC, certificado bancario) + revisión — lo que hoy ya existe como estado `PENDIENTE` |

Para **cliente**, el ahorro real es más chico (ya es 1 solo endpoint con 3 pasos y activa directo); el mayor beneficio de "mínimo + progresivo" está en **proveedor**, donde hoy son 6 pasos y 3 documentos antes de crear la cuenta. Ahí es donde el patrón Thumbtack/TaskRabbit aplica mejor: dejar que el negocio se dé de alta con lo esencial (nombre, categoría, RUC validado por API) y complete local/banco/documentos **después**, con su primera oferta bloqueada hasta llegar a N2 si se quiere mantener el mismo nivel de control que hoy.

---

## 3. APIs de validación de identidad/negocio en Ecuador

Se confirmó que **CipherByte existe** (`cipherbyte.ec`) y es un proveedor ecuatoriano real de estos servicios. Se investigaron también las alternativas que aparecieron junto a ella.

| Proveedor | Qué ofrece | Precio / modelo | Cobertura | Nivel de confianza de esta info |
|---|---|---|---|---|
| **CipherByte** (`cipherbyte.ec`) | API de Cédula (nombres + fecha nacimiento, Registro Civil), API de RUC (SRI en tiempo real), **CipherID**: verificación biométrica — captura la cédula, lee los datos y confirma con prueba de vida que quien la presenta es el titular real. También licencia de conducir y facturación electrónica. | No publican tarifa; funciona por "tokens"/recargas y acceso bajo aprobación según caso de uso y volumen. Sin contacto comercial no se sabe el costo real. | Ecuador nacional (fuentes oficiales SRI + Registro Civil); no hay restricción ni ventaja específica para Cuenca — es la misma base de datos nacional. | Alto (contenido de su propio sitio, dos páginas revisadas) |
| **ApiConsult** (`apiconsult.zampisoft.com`) | Cédula (básica y completa), RUC, firma/envío SRI, validación de teléfono (gratis) | **Pago por uso, sin suscripción**: cédula básica $0.02, cédula completa $0.05, RUC $0.02. Registro y API key gratis. | Ecuador nacional | Alto (contenido propio del sitio) |
| **WebServices.ec** | Consulta de cédula y RUC, "datos demográficos de cualquier cédula del Registro Civil" | No verificado en detalle (no se llegó a revisar la página a fondo) | Ecuador nacional (según snippet) | Bajo — solo snippet de búsqueda, no visita directa |
| **Datacil** (`datacil.com`) | Consulta de RUC, validación previa a facturación electrónica | No verificado en detalle | Ecuador nacional (snippet) | Bajo |
| **Who Ecuador** (`whoecuador.com`) | Se presenta como API rápida para identidad y datos tributarios | No verificado en detalle | Ecuador nacional (snippet) | Bajo |
| **Truora / MetaMap** (regionales LatAm) | KYC/biometría robusta, verificación de antecedentes, listas de riesgo (AML) — más "enterprise" que las anteriores | Truora publica que tiene prueba gratuita y precios flexibles, pero no se obtuvo el número. Cobertura confirmada: México, Colombia, Brasil, Chile, Perú, Costa Rica, El Salvador — **Ecuador no aparece en la lista confirmada** de Truora en la fuente revisada. MetaMap se presenta genérico "para LatAm" sin lista de países confirmada. | **No confirmado para Ecuador** | Medio — falta confirmar cobertura EC directamente con ventas |

### 3.1 Lectura del diagnóstico

- Para **validar que una cédula/RUC existe y sus datos coinciden** (lo mínimo necesario para un registro N1 tipo "identidad validada, sin PDF todavía"), **CipherByte** y **ApiConsult** son ambas viables y ecuatorianas. ApiConsult tiene la ventaja de precio transparente y auto-servicio (bueno para probar rápido sin pasar por ventas); CipherByte tiene la ventaja de sumar **biometría (CipherID)**, que es lo que permitiría además confirmar que quien se registra es el dueño real del documento — algo que hoy la app no hace en absoluto (hoy solo se confía en el PDF adjunto, nadie valida que la foto/cédula corresponda a la persona registrándose).
- Ninguna de las opciones ecuatorianas revisadas expone precio de la parte biométrica sin contactar ventas — es el mayor vacío de información para decidir viabilidad de costo.
- Los proveedores regionales grandes (Truora/MetaMap) no tienen cobertura confirmada en Ecuador con la información disponible en esta búsqueda; no se recomienda asumir que sirven sin confirmar directamente.
- Ninguna de estas APIs sustituye la revisión de negocio real de un proveedor (RUC vigente pero negocio inexistente, cuenta bancaria de tercero, etc.). Son un filtro de **existencia y coincidencia de datos**, no de legitimidad del negocio — el estado `PENDIENTE` con revisión humana seguiría teniendo sentido para proveedores aunque se use una de estas APIs.

---

## 4. Cómo encajaría con el registro AS-IS actual

El punto de integración natural es `POST /auth/request-verification` (`email_pre_verification_service.py`), que hoy ya valida formato y duplicados de cédula/RUC **antes** de mandar el OTP. Ahí es donde hoy se podría insertar una llamada a la API externa (CipherByte o ApiConsult) para:

1. Confirmar que la cédula/RUC existe y sus nombres coinciden con lo tecleado — **sin pedir el PDF todavía**.
2. Dejar la subida de PDFs (`documento_identificacion`, `documento_ruc`, `documento_cedula_representante`, `documento_cert_bancario`) como un paso **posterior**, ya con la cuenta creada, en vez de bloquear `verify-and-register` hasta tenerlos todos.

Esto es un cambio de flujo, no solo de UI: hoy `verify_and_complete_registration` exige los documentos en el mismo request atómico que crea el Usuario. Separar "crear cuenta" de "subir documentos" implica tocar ese servicio y decidir qué puede hacer un proveedor en estado intermedio (¿puede enviar ofertas sin cert bancario? ¿puede el cliente publicar solicitudes sin PDF de cédula?).

---

## 5. Riesgos / cosas a resolver antes de decidir

- **Costo a escala**: con ApiConsult a $0.02–0.05 por consulta es barato incluso a miles de registros/mes; con CipherByte no se sabe hasta hablar con ventas.
- **Cumplimiento de datos personales**: estas APIs devuelven datos del Registro Civil (nombres, fecha de nacimiento) de terceros — antes de integrarlas conviene revisar que su manejo de datos sea compatible con la Ley Orgánica de Protección de Datos Personales (LOPDP) de Ecuador, algo que no se investigó en este diagnóstico.
- **Dependencia de un proveedor privado no oficial**: ni CipherByte ni ApiConsult son el SRI o el Registro Civil directamente — son intermediarios. Vale confirmar SLA/disponibilidad antes de depender de ellos en el flujo crítico de registro.
- **Registro progresivo = más estados intermedios que mantener**: hoy el modelo es simple (`ACTIVO` / `PENDIENTE`). Un registro por niveles añade un estado más granular a Usuario/Proveedor/Cliente y probablemente a la UI (qué puede y no puede hacer alguien en N0/N1 antes de llegar a N2), lo cual es trabajo real de backend + frontend, no solo de la pantalla de registro.

---

## 6. Opciones para decidir

No se ha implementado nada. Los caminos posibles, de menor a mayor alcance:

1. **Solo agregar validación de identidad por API**, manteniendo el registro tan largo como hoy (mismos 3/6 pasos, mismos documentos obligatorios) — se gana verificación de cédula/RUC en tiempo real (menos fraude en el dato tecleado) pero no se reduce fricción de onboarding.
2. **Registro mínimo + progresivo solo para Proveedor** (el que más pasos tiene), dejando Cliente como está — usar la API para validar identidad en el alta rápida y diferir local/banco/documentos a un flujo de "completar perfil" post-registro, con las ofertas bloqueadas hasta completar.
3. **Registro mínimo + progresivo para ambos** (Cliente y Proveedor) con niveles N0/N1/N2 — el cambio más grande, toca estados de cuenta, permisos por nivel, y UI en varias pantallas además del registro.

¿Cuál de estas tres quieres explorar primero, o prefieres que arme un plan más detallado para alguna combinación distinta?

---

## Fuentes consultadas

- [Progressive Profiling 101: Right User Info at the Right Time](https://www.descope.com/learn/post/progressive-profiling)
- [Progressive Onboarding: Learning the App as You Use It](https://medium.com/@blessingokpala/progressive-onboarding-learning-the-app-as-you-use-itprogressive-onboarding-learning-the-app-as-1ba3c8a65e81)
- [Regístrate como tasker - TaskRabbit](https://www.taskrabbit.es/hazte-tasker)
- [Cómo funciona Thumbtack – Thumbtack Help](https://help.thumbtack.com/article/como-funciona-thumbtack)
- [API Ecuador: Consulta de RUC y Cédula en Tiempo Real | CipherByte](https://cipherbyte.ec/apis/)
- [Verificación de cédula e identidad en Ecuador | CipherByte](https://cipherbyte.ec/cipherid/verificacion-de-documento/)
- [ApiConsult | API de Cédula, RUC, SRI y WhatsApp en Ecuador](https://apiconsult.zampisoft.com/)
- [WebServices Ecuador | Consultas de RUC y Cédula para Developers](https://webservices.ec/)
- [Consultar RUC Ecuador online | Datacil](https://datacil.com/validar/ec/consultar-ruc)
- [Who Ecuador — API de Cédulas y RUCs del Ecuador](https://www.whoecuador.com/)
- [Validación de identidad digital | Truora](https://www.truora.com/en/pricing/digital-identity)
- [Verificación de Identidad y KYC • MetaMap](https://www.metamap.com/es/verificacion-de-identidad-y-kyc/)
- [Ley Fintech México: Guía de Regulación para Neobancos | Veridas](https://veridas.com/es/ley-fintech-neobancos-mexico/) — fuente del patrón de niveles KYC 1-4 (regulación mexicana, citada como referencia de patrón de industria, no como norma aplicable en Ecuador)
