# Correos de cuenta y registro — avance técnico del 17/11/2026

## Implementado
- Los nuevos avisos de Mi Negocio incluyen una referencia firmada, con vigencia de siete días, en el fragmento de la dirección. La referencia no inicia sesión ni reemplaza un token de acceso.
- POST /api/email-notices/resolve exige una sesión y comprueba firma, expiración, aviso persistido y titular. Una cuenta ajena recibe 403; un enlace vencido 410; uno alterado 400.
- La cuenta correcta abre la solicitud concreta del correo, aunque tenga una solicitud posterior. Otra cuenta no ve sus datos. Con sesión cerrada se conserva el enlace y se indica abrir la aplicación; no se añadió un inicio de sesión web.
- La cola comprueba que el destinatario corresponda a la cuenta y que el backend confirme el estado del evento antes de guardarlo. La aprobación documental se probó desde el endpoint real.
- La cola automática admite creación de cuenta, recepción de solicitud/correcciones, observaciones, rechazo y aprobación documental. Pago, renovación y entrega conservan únicamente sus plantillas y simulaciones previas.
- Se eliminaron destinatarios, códigos y respuestas completas del proveedor de los logs de correo. El historial del usuario no expone notas internas de reintento ni identificadores del operador.

## Verificación
- 17 pruebas de integración con PostgreSQL local: aprobadas. Incluyen las 12 anteriores de observaciones, concurrencia, rollback y versiones.
- 33 pruebas seleccionadas del frontend: aprobadas; TypeScript sin errores.
- 3 pruebas de privacidad y configuración local: aprobadas.
- Regresión de verificación de correo: 9 aprobadas y 1 omitida por otra configuración PostgreSQL. Plantillas: 3 aprobadas.
- Cuatro capturas con navegador, frontend, API y PostgreSQL reales de localhost. SMTP2GO simulado; estas capturas no se presentan como nueva entrega a Gmail.
- No se crearon tablas adicionales en este avance. Se reutiliza la migración 121 aplicada anteriormente a la base de pruebas.

## Pendientes para cerrar el issue 28
- Confirmar con el Product Owner qué significa verificación de credencial y en qué momento se notifica cuenta activa.
- Unificar el historial persistente del código OTP con el de los avisos: el OTP todavía tiene su estado temporal y el mecanismo previo de envío. Por eso no se declara completo el criterio de historial e idempotencia para todos los correos.
- Revisión humana independiente y despliegue coordinado. El frontend que entiende /#aviso debe publicarse antes de activar el backend nuevo en producción. No se hicieron merge a main ni despliegues.
- Los correos enviados anteriormente conservan sus enlaces originales; la protección nueva corresponde a los nuevos avisos procesados por la cola.

## Prueba local
staging.env usa BUSINESS_PORTAL_URL=http://localhost:3000 para que los nuevos correos de prueba apunten al frontend local. HTTP solo se acepta en localhost y en entorno local/test/development. Producción requiere HTTPS.
El código y las pruebas permanecen en rama-pasantes. No se crearon ramas nuevas.

## Actualización del 20 de noviembre: historial de OTP

El candidato local de `rama-pasantes` registra cada emisión en la [migración 125](../../database/migrations/125_business_email_verification_history.sql). El historial guarda correo, huella del reto, fechas y estado; no guarda el código, el reto original, la prueba de registro, la contraseña ni la respuesta del proveedor. Se conserva aunque se reenvíe el código o se complete el registro.

El envío en segundo plano solo puede reclamar una emisión cuyo reto siga vigente. Una emisión vencida o sustituida termina sin fecha de intento; si ya se había reclamado, su respuesta solo modifica su propio historial. En SMTP2GO, un rechazo explícito queda como `failed` y un fallo ambiguo queda como `uncertain`, sin reintento automático. `/status` conserva la respuesta que espera la web. No se cambió el aviso de cuenta activa ni se certificó una entrega real.

Aplicar 125 antes de arrancar el backend que usa este historial. El job de entrega comprueba que pueda leer la tabla antes de reemplazar el contenedor. La revisión del candidato y la aprobación del issue siguen pendientes; esta actualización no cierra el #28.
