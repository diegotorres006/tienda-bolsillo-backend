# Backend de Tienda Bolsillo: operación y pruebas

Esta carpeta reúne procedimientos de operación y resultados de pruebas. Para arquitectura, flujos funcionales e informes de cambios, consulta el [índice de documentación técnica](../documentacion/README.md).

## Índice por tema

| Tema | Contenido |
|---|---|
| [Base de datos](base-de-datos/README.md) | [Entorno de pruebas](../documentacion/Desarrollo/base-de-pruebas/Preparacion_base_pruebas.md) y [preflight de recordatorios](base-de-datos/2026-11-20-preflight-recordatorios.md). |
| [Correos](correos/README.md) | SMTP2GO, correos de cuenta (#28) y recordatorios de suscripción (#29). |
| [Pagos y suscripciones](pagos/README.md) | Guía de CHAS, conciliación con DEUNA y prueba de selección de plan sin cobro. |
| [QA y entrega](qa/README.md) | Validaciones de registro y suscripción, [configuración del servicio](qa/2026-11-20-configuracion-runtime.md) y [entrega y reversión](qa/2026-11-20-entrega-y-reversion.md). |
| [Entorno local y TLS pruebas](Desarrollo/backend-local-web.md) | [Arranque en 1 comando para web (3.9)](Desarrollo/backend-local-web.md) y [proxy Caddy HTTPS de pruebas (3.7)](../infra/staging-https/README.md). |

## Última revisión

[Informe del 20 de noviembre de 2026](../documentacion/registros-de-cambios/2026-11-20-validacion-conciliacion-y-esquema.md): cambios verificados, ensayos locales y bloqueos antes de producción.

Los informes históricos conservan sus nombres y fechas. Documentan lo observado en esa prueba y no certifican el estado actual de producción.
