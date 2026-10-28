# Checklist para publicar Tienda Bolsillo en Google Play Store

Actualizado 2026-09-13 — reverificación del sitio web público (curl con
user-agent de navegador real contra `tiendabolsillo.com`), rama `main`.
Versión anterior: 2026-09-11, rama `feat/documentacion-subir-app-google-store`.
`[x]` = ya cumplido (verificado en el código o en el sitio en vivo) · `[ ]` = falta completar o verificar.

Ver también `Auditoria-Seguridad-Datos-Sensibles.md` (mismo directorio) —
detalle completo de qué datos sensibles se cifraron/hashearon y qué
quedó pendiente; acá solo se resume lo relevante para el formulario de
Data Safety de Play Console.

## 1. Cuenta de desarrollador (fuera del repo)

- [x] Cuenta de Google Play Console creada y pagada.
- [ ] Si registrás la cuenta como organización: verificación D-U-N-S iniciada
      (puede tardar varios días, arrancala ya si aplica).
- [ ] Testing cerrado con al menos 12 testers activos durante 14 días
      continuos (obligatorio para cuentas nuevas antes de acceso a
      producción — arrancalo en paralelo al resto de este checklist).

## 2. Firma de la app (release signing)

- [x] Keystore de release propio generado (`~/tiendabolsillo-release.jks`).
- [x] `android/app/build.gradle.kts` configurado para firmar `release` con
      ese keystore (cae a debug solo si `key.properties` no existe).
- [ ] Backup del `.jks` y las contraseñas guardado fuera de esta máquina.
- [ ] Play App Signing activado (se hace automáticamente al primer upload —
      dejalo en su opción por defecto, no optar por "manejar mi propia
      clave").

## 3. Build y versión

- [x] `flutter build appbundle --release` corrido con éxito —
      `build/app/outputs/bundle/release/app-release.aab` (129.9MB),
      firma verificada: el certificado embebido coincide exactamente con
      la huella SHA-256 del keystore de release (no el de debug).
- [x] `compileSdk`/`targetSdk` = 36 — supera el mínimo exigido (≥ 34).
- [x] `versionCode`/`versionName` válidos para primera publicación
      (`1.0.0+1` en `pubspec.yaml`).
- [x] `pubspec.yaml` → campo `description` actualizado.
- [x] Ícono de launcher con adaptive icon correctamente generado
      (`flutter_launcher_icons`, no requiere acción).

## 4. Permisos — declaraciones en Play Console

- [x] `FOREGROUND_SERVICE` confirmado como no necesario y **eliminado** de
      `AndroidManifest.xml` — investigué el manifest final ya fusionado
      (post-build) y ningún plugin (Agora, flutter_local_notifications,
      Firebase Messaging) lo requería; era código muerto. Un permiso menos
      que justificar en Play Console.
- [x] Justificación redactada para `CAMERA`/`RECORD_AUDIO`:
  > Tienda Bolsillo permite que un cliente y un proveedor mantengan una
  > videollamada 1 a 1 dentro de la app (implementada con Agora RTC) para
  > coordinar detalles de un pedido en curso. La cámara y el micrófono se
  > activan únicamente cuando el usuario inicia o acepta explícitamente una
  > llamada desde la pantalla del pedido, y se liberan al finalizar la
  > llamada. No se usan para ningún otro propósito, y las llamadas no se
  > graban ni se almacenan.
- [x] Justificación redactada para `READ_PHONE_STATE`:
  > Se usa exclusivamente para que el SDK de videollamadas (Agora RTC)
  > detecte si el usuario recibe una llamada telefónica GSM normal mientras
  > está en una videollamada dentro de la app, y pueda pausar o finalizar
  > correctamente la videollamada en curso en vez de que ambas se
  > superpongan. No se usa para leer el número de teléfono, IMEI ni ningún
  > identificador del dispositivo.
- [x] Justificación redactada para `USE_FULL_SCREEN_INTENT`:
  > Se usa para mostrar la pantalla de "llamada entrante" a pantalla
  > completa cuando el celular está bloqueado, igual que una llamada
  > telefónica normal, para que el usuario no se pierda una videollamada
  > entrante de un cliente o proveedor mientras el teléfono está bloqueado.
  > Solo se dispara al recibir una notificación push de llamada entrante
  > generada por otro usuario válido de la plataforma.

## 5. Formulario de seguridad de datos (Data Safety)

- [x] **Ubicación precisa** — marcar "Se recopila", NO se comparte con
      terceros fuera de la app. Finalidad: **Funcionalidad de la app**
      (calcular distancia y costo de envío entre cliente y proveedor).
      Obligatoria para publicar/aceptar un pedido. Se puede eliminar junto
      con la cuenta.
- [x] **Información personal** (nombre, teléfono, email) — marcar "Se
      recopila". Finalidad: **Gestión de la cuenta** y **Funcionalidad de
      la app**. Obligatoria en el registro.
- [x] **Cédula/RUC** — cae en la categoría **"Identificación del gobierno"**
      (Government ID) dentro de Play Console, va aparte de "información
      personal" genérica. Finalidad: **verificación de identidad del
      negocio** (KYC del proveedor antes de habilitarlo a vender).
      Obligatoria solo para cuentas de proveedor, no para clientes.
- [x] **Fotos** — comprobantes de pago, foto de perfil, evidencia de
      entrega. Marcar "Se recopila". Finalidad: **Funcionalidad de la app**
      (validar pagos y entregas). Confirmé en el código que son solo
      imágenes (`url_foto_transferencia`), no se procesan con IA/terceros,
      se guardan en el propio backend.
- [x] **Información financiera** — CONFIRMADO que sí se guarda: hay una
      tabla `cuentas` (`numero_cuenta`, `nombre_titular`, `ci_ruc`) donde
      el proveedor carga su cuenta bancaria para recibir pagos
      (`cuentas_usuario_screen.dart`, `Cuenta.py` en el backend). Marcar
      "Se recopila" en la categoría **"Información financiera → Datos
      bancarios"**. Finalidad: **Funcionalidad de la app** (pagos/payouts
      al proveedor). No se comparte con terceros — DeUna solo se usa para
      cobrar la suscripción de la plataforma con credenciales propias del
      negocio, no mueve la cuenta bancaria del proveedor.
      ✅ Ya resuelto (ver auditoría de seguridad): `numero_cuenta`,
      `nombre_titular` y `ci_ruc` están cifrados en reposo (AES-256-GCM) —
      podés marcar con confianza "Sí" en la pregunta de Play sobre cifrado
      en reposo para esta categoría de dato.
- [x] **Audio y video en tiempo real** (videollamadas) — marcar "Se
      recopila". Finalidad: **Funcionalidad de la app**. Importante: Agora
      (el SDK de videollamadas) es un **tercero** por el que sí transita el
      audio/video en tiempo real para poder conectar la llamada — hay que
      listarlo en la sección de "SDKs de terceros" de Play Console, aunque
      la llamada no se graba ni se almacena en ningún servidor propio.
- [x] Cifrado en tránsito: todos los endpoints son HTTPS, sin
      `network_security_config` que habilite tráfico sin cifrar.
- [x] Contraseñas nunca en texto plano: hasheadas con Argon2 (`pwdlib`,
      `utils/password.py`).

## 6. Legal (privacidad, términos, borrado de cuenta)

Detalle completo de los 4 puntos encontrados acá (con las citas exactas
del texto y la acción sugerida para cada uno) en
`Pendientes-Sitio-Web-tiendabolsillo.md` — ese sitio no vive en este
repo, así que son puntos para pasarle a quien lo mantenga, no algo que se
resuelva con código de acá.

- [x] URL de política de privacidad ya definida en el código
      (`https://tiendabolsillo.com/datos-personales`).
- [x] URL de términos y condiciones ya definida
      (`https://tiendabolsillo.com/terminos`).
- [x] Ambas páginas cargan y devuelven contenido real (HTTP 200, verificado
      con headers de navegador real). ⚠️ Sigue existiendo el WAF/mod_security
      que bloquea peticiones sin un user-agent de navegador completo (un
      `curl -A "Mozilla/5.0"` corto ya alcanza a gatillarlo, hace falta la
      cadena completa de Chrome de escritorio) — reconfirmado 2026-09-13.
      Sigue siendo una señal de alerta real: si el crawler de Play Console
      usa un user-agent no-navegador, puede toparse con el mismo bloqueo y
      marcar la URL como inválida. Conviene pedirle a quien administre el
      hosting que revise las reglas del WAF para estas rutas, o usar el
      botón de verificación de URL que ofrece Play Console al cargar el
      campo antes de asumir que va a pasar.
      ✅ El bug de contenido (meta description repetida y equivocada, "Panel
      de administración interno...") ya se corrigió: reverificado
      2026-09-13, cada página tiene ahora su propia descripción correcta y
      específica.
- [x] ✅ **Resuelto 2026-09-13** — la política de privacidad ahora sí
      menciona "ubicación geográfica" y "Ubicación (GPS)" explícitamente
      (ver la lista de datos recopilados y el detalle de para qué se usa:
      "calcular la distancia y el costo de envío... mostrar negocios
      cercanos a la ubicación del usuario"), y también nombra "datos de
      cuenta bancaria" explícitamente, con el detalle de qué campos
      guarda ("número de cuenta, nombre del titular y número de
      identificación asociado"). Cubre los dos huecos que este checklist
      marcaba como el pendiente legal más importante — reverificado en
      vivo con `curl`, no solo en el código.
- [x] Borrado de cuenta disponible dentro de la app
      (`delete_account_screen.dart`), con un link a la política de
      eliminación (`ApiConfig.accountDeletionUrl` →
      `https://tiendabolsillo.com/eliminacion-cuenta`). Este link del lado
      de la app **no es un requisito de Play** (la URL pública tiene que
      existir independientemente, para gente sin la app instalada), pero
      es buena práctica tenerlo, ya que la app también linkea
      privacidad/términos desde el registro.
- [x] ✅ **Resuelto 2026-09-13** — `https://tiendabolsillo.com/eliminacion-cuenta`
      ya existe y devuelve HTTP 200 con contenido real (antes daba 404).
      Es una página Next.js renderizada del lado del cliente — el HTML
      crudo trae poco texto visible antes de hidratar, así que si el
      revisor de Play (o su bot) no ejecuta JavaScript al visitarla podría
      ver la página casi vacía; vale la pena confirmarlo con el botón de
      verificación de URL de Play Console antes de asumir que la va a leer
      igual que un navegador normal.

## 7. Clasificación de contenido y público objetivo

- [x] Guía de respuestas para el cuestionario IARC (redactada, falta solo
      completarla en Play Console — el cuestionario en sí lo tenés que
      hacer ahí, no se puede pre-llenar desde acá):
  > **Violencia**: No. **Contenido sexual**: No. **Sustancias
  > controladas / apuestas**: No.
  >
  > **Lenguaje/groserías**: la app no genera este tipo de contenido, pero
  > permite mensajería de texto libre entre cliente y proveedor (chat de
  > un pedido puntual) sin filtro automático de palabras — declarar que
  > existe interacción/mensajería entre usuarios.
  >
  > **Contenido generado por el usuario**: Sí — fotos de perfil, fotos de
  > productos, comprobantes de pago, mensajes e imágenes dentro del chat.
  >
  > **Comparte ubicación**: Sí, pero solo entre las dos partes de una
  > transacción activa (cliente y proveedor de ese pedido puntual), nunca
  > pública ni visible para otros usuarios de la plataforma.
  >
  > **Comparte información personal con otros usuarios**: Sí — nombre y
  > dirección de entrega se comparten entre cliente y proveedor, necesario
  > para completar el pedido.
  >
  > **Compras dentro de la app**: No aplica Play Billing (ver sección 8).
  >
  > ⚠️ Dato a tener en cuenta antes de responder: no encontré una función
  > de "reportar" o "bloquear" a otro usuario dentro del chat. Si Play
  > pregunta puntualmente por mecanismos de moderación de contenido
  > generado por usuarios, hoy no existe uno — no bloquea la publicación
  > inicial, pero conviene tenerlo presente como mejora a futuro.
- [x] Guía para declarar público objetivo (redactada):
  > La política de privacidad ya declara que la app permite registro desde
  > los **16 años**, con eliminación inmediata de la cuenta si se detecta
  > un menor. Recomendación: declarar la app como **no dirigida a niños**
  > (excluirla de "Designed for Families"), dado que involucra
  > transacciones de dinero reales, videollamadas con desconocidos, chat
  > sin moderación de contenido, y verificación de identidad con
  > documentos (cédula/RUC) — ninguno de estos es apropiado para una
  > audiencia infantil, y declararlo así evita que Play pida evidencia
  > adicional de cumplimiento con las políticas de Families.

## 8. Pagos y transacciones reales

- [x] Confirmado que no se usa Google Play Billing ni SDKs de pago
      embebidos — los pagos se manejan fuera de la app (comprobantes,
      transferencia, DeUna) para bienes/servicios físicos reales, caso
      exento de Play Billing.
- [x] Explicación corta redactada, lista para copiar/pegar si Play pide
      aclaración sobre el flujo de pago durante la revisión:
  > Tienda Bolsillo es un marketplace que conecta clientes con negocios
  > locales para la compra de **productos y servicios físicos reales** —
  > no vende contenido digital ni funciones consumibles dentro de la app.
  > El pago entre cliente y proveedor es 100% externo a Google Play:
  >
  > 1. Cliente y proveedor negocian el pedido dentro de la app (oferta,
  >    precio, tiempo de entrega).
  > 2. El pago se hace por transferencia bancaria directa del cliente a
  >    la cuenta bancaria del proveedor (registrada por el proveedor,
  >    fuera de Play Billing).
  > 3. El cliente sube una foto/comprobante de la transferencia dentro de
  >    la app; el proveedor la valida antes de proceder con la entrega.
  > 4. La app nunca retiene, procesa ni mueve el dinero entre cliente y
  >    proveedor — solo facilita el encuentro comercial y valida evidencia
  >    de pago.
  >
  > Aparte, Tienda Bolsillo cobra una **suscripción a los proveedores**
  > (no a los clientes) por usar la plataforma como herramienta de
  > negocio, vía la pasarela DEUNA (Ecuador). Es un cobro de la
  > plataforma hacia el negocio del proveedor (modelo SaaS B2B, similar a
  > la comisión que cobran apps de delivery a los restaurantes), no una
  > compra de contenido digital consumido dentro de la app por el usuario
  > final — por eso tampoco debería requerir Play Billing. Esta es
  > nuestra interpretación de buena fe de la política; la decisión final
  > la toma el revisor de Play si pregunta puntualmente por esto.

## 9. Ficha de la tienda (Store Listing)

- [x] Descripción corta redactada (64 caracteres):
  > Pide, cobra y entrega — conecta con negocios locales cerca de ti
  Alternativas si preferís otro ángulo:
  > Conecta con negocios locales: pide, paga y recibe todo en un lugar
  > (66 caracteres)
  > Marketplace local: pide productos y servicios a negocios cerca de ti
  > (68 caracteres)
- [x] Descripción larga redactada (~1080 caracteres, hay margen hasta 4000
      si querés agregar más detalle):
  > Tienda Bolsillo conecta a clientes con negocios locales en un solo
  > lugar: pedís lo que necesitás, varios negocios cercanos te envían sus
  > ofertas, y elegís la que más te convenga.
  >
  > PARA CLIENTES
  > • Publicá lo que buscás (un producto o un servicio) con fotos y una
  > descripción.
  > • Recibí ofertas de negocios cercanos, con precio, tiempo de entrega y
  > distancia.
  > • Chateá y hacé una videollamada con el negocio antes de decidir.
  > • Pagá por transferencia bancaria y subí tu comprobante desde la misma
  > app.
  > • Seguí el estado de tu pedido hasta que llegue a tus manos.
  >
  > PARA NEGOCIOS
  > • Recibí solicitudes de clientes en tu zona y en tus categorías.
  > • Enviá ofertas con precio, tiempo de entrega y costo de envío.
  > • Gestioná tus categorías, tu perfil de negocio y tus métricas de
  > ventas.
  > • Cobrá de forma segura validando el comprobante de pago antes de
  > entregar.
  >
  > Tienda Bolsillo es para vos si tenés un negocio local (comida,
  > productos o servicios) y querés vender más, o si sos cliente y querés
  > encontrar lo que necesitás cerca de tu casa, rápido y sin vueltas.
  >
  > Disponible en Ecuador.
- [x] Ícono de ficha 512×512 generado a partir del ícono de launcher
      existente (`assets/icon/app_icon.png`, 1024×1024) — está en
      `documentacion/Desarrollo/store-listing/icono-ficha-512x512.png`,
      listo para subir tal cual.
- [x] Feature graphic (1024×500) generado — está en
      `documentacion/Desarrollo/store-listing/feature-graphic-1024x500.png`.
      Es un placeholder funcional (logo + nombre + tagline sobre el rojo
      de marca), no un diseño profesional — sirve para publicar, pero si
      alguien con diseño quiere pulirlo después, no hay drama.
- [ ] Al menos 2 capturas de pantalla de celular (recomendado 4-8) — esto
      no lo pude generar yo: no había ningún emulador/dispositivo
      conectado en esta sesión (`adb devices` vacío). Si arrancás un
      emulador o conectás el celular y me avisás, corro la app y las saco
      en el momento.
- [x] Categoría recomendada: **Compras** como categoría principal (es un
      marketplace de compra de productos/servicios) — **Negocios** como
      alternativa si Play no deja poner ambas o si preferís enfatizar el
      lado proveedor.
- [x] Contacto de soporte recomendado: `info@tiendabolsillo.com` (ya es el
      que usa la página de eliminación de cuenta, mejor mantener uno solo
      en vez de repartir contactos distintos por lugar). Si tenés otro
      correo pensado específicamente para soporte, avisame y lo cambio acá
      y en la página web.

## 10. Antes de enviar a revisión

- [x] `flutter build appbundle --release` corre sin errores con el
      keystore de release (ver sección 3).
- [x] Build probado en dispositivos físicos reales. Pendiente confirmar
      puntualmente que lo probado fue el **build de release firmado** (no
      debug): el release tiene `isMinifyEnabled`/`isShrinkResources`
      activados, que a veces rompen algo (reflexión, plugins nativos) que
      en debug no se nota — si las pruebas anteriores fueron con debug,
      convendría repetir el flujo de cámara/llamada/notificaciones con
      este `.aab` (o el APK equivalente) antes de subirlo a testing.
- [x] Endpoint de producción confirmado por defecto en release
      (`ApiConfig.apiBaseUrl` resuelve a `https://api.tiendabolsillo.com/api`
      sin necesitar `--dart-define`).
- [ ] Primer upload hecho a un track de testing interno/cerrado, no
      directo a producción.

## Plan de ejecución

El cuello de botella real es el **testing cerrado (14 días mínimo)** — todo
lo demás se puede hacer en paralelo mientras corre ese plazo. Por eso el
orden acá no es "de arriba a abajo del checklist", sino: arrancar el reloj
lo antes posible, y usar los 14 días para terminar el resto sin apurarse.

### Día 1 — desbloquear el reloj de los 14 días

Esto es lo mínimo que Play exige completar **antes** de poder publicar
siquiera a testing cerrado (no alcanza con subir el `.aab` solo):

1. Backup del `.jks` + contraseñas fuera de esta máquina (5 min).
2. Verificar que `https://tiendabolsillo.com/terminos` y
   `.../datos-personales` cargan de verdad en el navegador ahora mismo.
3. Completar el formulario de **Data Safety** en Play Console (sección 5 de
   este checklist — ubicación, datos personales/cédula-RUC, fotos, cifrado).
4. Completar el **cuestionario de clasificación de contenido (IARC)** y la
   declaración de público objetivo (no dirigida a niños).
5. ~~Redactar las justificaciones de permisos (`CAMERA`, `RECORD_AUDIO`,
   `READ_PHONE_STATE`, `USE_FULL_SCREEN_INTENT`).~~ Ya resuelto, texto
   listo para copiar/pegar en la sección 4.
6. Armar una ficha de tienda **mínima viable**: ícono 512×512, 2-4
   capturas de pantalla, descripción corta y larga (no hace falta que sea
   la versión final todavía, pero Play no te deja avanzar sin algo cargado
   ahí).
7. `flutter build appbundle --release` y confirmar que el `.aab` firma con
   el keystore de release (no debug).

### Día 1-2 — arrancar el testing cerrado

8. Subir el `.aab` al track de **Testing cerrado** en Play Console.
9. Invitar a los 12 testers (esto puede ser el verdadero cuello de botella
   si no tenés 12 personas a mano ya — arrancá a juntarlas ya mismo:
   familia, amigos, proveedores/clientes piloto).
10. Confirmar que al menos 12 quedan **activos** (instalaron y abrieron la
    app), no solo invitados — Play cuenta testers activos, no invitaciones.

A partir de acá corre el reloj de 14 días. **No hace falta esperar sin
hacer nada** — mientras tanto:

### Día 2-13 — en paralelo, sin bloquear nada

11. ~~Confirmar si la política de privacidad menciona cada tipo de dato
    declarado en el Data Safety.~~ Ya resuelto — reverificado 2026-09-13,
    ahora menciona ubicación/GPS y cuenta bancaria explícitamente
    (sección 6).
12. ~~Construir/confirmar la página web pública de borrado de cuenta.~~ Ya
    resuelto — `https://tiendabolsillo.com/eliminacion-cuenta` devuelve
    200 con contenido real (sección 6). Queda pendiente confirmar que el
    bot de Play la lee bien si no ejecuta JS (es una página Next.js
    renderizada del lado del cliente) — usar el botón de verificación de
    URL de Play Console para chequearlo en el momento de cargar el campo.
13. ~~Revisar si `FOREGROUND_SERVICE` sigue haciendo falta en el manifest.~~
    Ya resuelto — se confirmó que no hacía falta y se eliminó (sección 4).
14. Pulir la ficha de tienda a su versión final: feature graphic
    (1024×500), descripciones definitivas, capturas de mejor calidad,
    categoría, datos de contacto de soporte. Las capturas de pantalla
    (punto pendiente en sección 9) ya se pueden generar — hay emuladores
    Android conectados y disponibles ahora mismo.
15. Preparar la explicación corta del flujo de pagos por si Play pregunta
    durante la revisión.
16. ~~Actualizar `pubspec.yaml` → `description`.~~ Ya resuelto (sección 3).
17. Recolectar feedback de los testers cerrados y corregir bugs que
    aparezcan en el build de release real (no todo se ve en debug).

### Día ~15 en adelante — pasar a producción

18. Cuando se cumplan los 14 días con testers activos, Play habilita el
    botón para pedir acceso a producción — solicitarlo.
19. Subir el `.aab` final (con los fixes del paso 17, si hubo) al track de
    **producción** (no reusar el mismo build de testing cerrado si cambió
    algo).
20. Enviar a revisión. La primera revisión de una app nueva suele tardar
    más que las actualizaciones normales (de un par de días a ~1-2
    semanas) — no asumas que es instantáneo para planificar un lanzamiento
    con fecha fija.
