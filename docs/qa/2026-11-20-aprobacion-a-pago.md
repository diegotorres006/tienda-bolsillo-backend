# Prueba local: aprobación y pantalla de pago

**Fecha:** 20 de noviembre de 2026 · **Resultado:** recorrido aprobado en local, sin envíos ni cobros reales.

Se usó una base PostgreSQL 17 descartable, creada con el [esquema SQL de pruebas](../base-de-datos/2026-11-20-esquema-base-local.md) y las migraciones vigentes. El expediente, el administrador y la cuenta del negocio fueron ficticios. No se usó una base de staging ni una copia de sus datos.

| Paso | Resultado observado |
|---|---|
| Revisión administrativa | El backend registró una observación, recibió la corrección y aprobó el expediente. |
| Aviso de aprobación | El outbox generó el HTML y su referencia firmada. Un doble de SMTP2GO capturó un único enlace «Ver planes y precios» para esa cuenta. |
| Permiso del aviso | Resolver el mismo enlace sin autenticación o con otra cuenta devuelve `403`. No se revelaron datos del expediente. |
| Inicio de sesión | Al abrir el enlace en un DOM sin sesión, la web mostró el formulario. El login del dueño y la resolución del aviso devolvieron `200` en la API local. |
| Planes y pantalla de pago | La web abrió Suscripciones, mostró **Anual → Semestral → Mensual** y la selección de Anual abrió la pantalla con cuatro métodos. |
| Ausencia de cobros | El ensayo permitió únicamente los POST de inicio de sesión y resolución del aviso desde la web. No se registraron solicitudes ni filas de pago ni avisos de confirmación de pago. |

La prueba usó JSDOM con HTTP real hacia FastAPI y la base descartable. Se bloquearon las conexiones externas y no se llamaron pasarelas. El contenedor de la prueba se retiró al terminar.

## Ensayo integrado del mismo expediente

La segunda ejecución empezó desde una base nueva. Reutilizó el [runner de registro](2026-11-20-registro-integral-local.md) y añadió una comprobación temporal antes de la limpieza. El alta por OTP dejó el expediente pendiente, con siete documentos y una prueba FREEMIUM de 45 días. En ese mismo expediente, CPanel observó el RUC, el propietario corrigió el archivo y CPanel aprobó documentalmente la solicitud. Se comprobó `APROBADA_DOCUMENTAL` en CRM y `ACTIVO` en el proveedor.

El outbox entregó los cinco avisos esperados a un sumidero local: creación de cuenta, recepción de solicitud, observación, recepción de corrección y aprobación. El único enlace de aprobación no se resolvió sin sesión ni con otra cuenta. En un DOM nuevo, el inicio de sesión del dueño llevó a Planes y precios. **Anual → Semestral → Mensual**, en ese orden; cada plan abrió la pantalla con cuatro métodos. Desde esa pantalla no se llamó a ningún método de pago. Las nueve tablas de pagos y transferencias quedaron vacías y no se generó ningún aviso `payment_confirmed`. Se eliminó el contenedor del ensayo.

La extensión temporal de QA no se incorporó a los runners del repositorio. El ensayo con JSDOM no verifica CORS ni la interacción real con el navegador; esas comprobaciones se hicieron por separado.

## Comprobación con Edge sobre la exportación web

El primer ensayo en Edge detectó un fallo que no aparecía al simular clics: después de navegar a Planes y precios, la consulta del expediente abría otro diálogo de aprobación. El navegador bloqueaba los clics en las tarjetas. El frontend conserva la consulta de aprobación, pero ya no abre ese diálogo durante la actualización de sesión si el usuario está en Avisos o en Planes. En las demás pantallas se mantiene.

- Se generó una exportación local con Next.js 14.2.35: 16 archivos HTML. Huella SHA-256 del árbol servido: `9a06af496437ec4f752042e93bbd5322ff7f1174049ec9e05f623b6a61a1d999`.
- Con portal y API en dos orígenes locales, Edge completó los preflight CORS y los POST de login y resolución (`200`). El preflight desde un origen que no estaba en la lista recibió `400` sin permiso CORS.
- Las tarjetas aparecieron en orden **Anual → Semestral → Mensual**: tres columnas en escritorio (1240 px) y una en móvil emulado (390 px), sin desborde horizontal. Se abrió el pago del plan anual en escritorio y el de los planes semestral y mensual en móvil. La sección de transferencia se abrió con teclado y mostró «No transfieras por ahora». Solo se permitieron los POST de inicio de sesión y resolución del aviso; las nueve tablas de pagos y transferencias quedaron vacías.

**Límites:** el entorno fue local, con correo capturado y sin pasarelas. No se probaron TLS, hosting, staging, entregabilidad ni webhooks. La exportación de diagnóstico tampoco valida una actualización de Next.js ni un artefacto de release.
