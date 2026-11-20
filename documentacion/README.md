# Índice de documentación técnica

## Registros de cambios y validación

| Fecha | Documento | Alcance |
|---|---|---|
| 20 de noviembre de 2026 | [Informe de cambios y validación local](registros-de-cambios/2026-11-20-validacion-conciliacion-y-esquema.md) | OTP, base de datos, registro, CPanel, suscripciones, reversión y bloqueos de producción. Las pruebas nuevas excluyen las integraciones externas pendientes. |
| 19 de noviembre de 2026 | [Informe técnico de cambios y validación](registros-de-cambios/2026-11-19-informe-tecnico.md) | Formulario, pagos, notificaciones, recordatorios y estado previo a producción. |

## Guías por módulo

| Módulo | Contenido |
|---|---|
| [Arquitectura](Arquitectura/) | [Reporte técnico](Arquitectura/Reporte-Tecnico-Stack-y-Arquitectura.md) y diagramas del sistema. |
| [Identidad y accesos](Bloque%201%20-%20Identidad%20y%20Accesos/) | Registro, inicio de sesión, validación de identidad y estados de cuenta. |
| [Solicitudes y ofertas](Bloque%202%20-%20Solicitudes%20y%20Ofertas/) | Flujos de solicitudes, cobertura y matriz de sucursales. |
| [Pagos y transacciones](Bloque%203%20-%20Pagos%20y%20Transacciones/) | Flujos de transacciones, bono de suscripción y [guía de CHAS](Bloque%203%20-%20Pagos%20y%20Transacciones/guia-operativa-chas.md). |
| [Comunicación y logística](Bloque%205%20-%20Comunicacion%20y%20Logistica/) | Llamadas, notificaciones push y bloqueo durante transacciones activas. |
| [Ciclo de compra y venta](Ciclo%20de%20Compra%20y%20Venta/) | Recorrido de compra y venta. |
| [CPanel](CPANEL/) | Diagramas del panel administrativo. |
| [Servicios](Servicios/) | Integraciones de Google y SMTP2GO; métricas de negocio. |
| [Desarrollo](Desarrollo/) | Guías de contribución y [preparación del entorno de pruebas](Desarrollo/base-de-pruebas/Preparacion_base_pruebas.md). |

## Evidencias de pruebas

Las pruebas técnicas y los procedimientos operativos están en el [índice de `docs`](../docs/README.md).

| Tema | Referencia |
|---|---|
| Correos de cuenta y registro (#28) | [Validación de correos del 17 de noviembre](validacion-correos-2026-11-17/README.md) |
| Observaciones de CPanel | [Evidencias de revisión documental del 16 de noviembre](validacion-observaciones-2026-11-16/) |
| Recordatorios de suscripción (#29) | [Validación de recordatorios y orden de migración](validacion-recordatorios-2026-11-17/README.md) |

Los informes fechados conservan el resultado observado en su momento. Para el estado de integración y los pendientes, consulta el informe más reciente. Los registros nuevos se nombran `AAAA-MM-DD-tema.md`. Los archivos trasladados conservan su nombre y las carpetas que reciben evidencias de pruebas conservan sus rutas.
