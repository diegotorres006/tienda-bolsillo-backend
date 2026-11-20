# Preflight de recordatorios de suscripción

**Fecha:** 20 de noviembre de 2026 · **Alcance:** migraciones 122 y 126, antes del arranque de los recordatorios.

1. En la instancia aislada que ejecuta el candidato, aplicar [122](../../database/migrations/122_subscription_email_reminders.sql) y [126](../../database/migrations/126_subscription_reminder_threshold_7.sql) en ese orden, con parada en el primer error. Confirmar antes las migraciones previas requeridas. El backend no ejecuta migraciones automáticamente.
2. Consultar `GET /api/health/subscriptions` usando una instancia cuya conexión tenga el mismo rol y `search_path` que el worker. **200** con `{"ok": true}` confirma el `CHECK` de umbrales, las cinco columnas de la cola y el índice de deduplicación. **503** señala que no se deben habilitar los recordatorios todavía. No reemplaza `/api/health`, que comprueba conectividad y disponibilidad general.
3. Si devuelve 503, revisar esas dos migraciones y el esquema efectivo. El worker comprueba lo mismo antes de cada ciclo: no encola avisos ni despacha push en ese ciclo si el esquema no está listo. Tras corregir el esquema, comprobar el endpoint otra vez y verificar un ciclo antes de habilitar el despacho.

La comprobación no escribe datos ni valida todo el esquema, los permisos de escritura o la entrega de correos. Compara las definiciones de las migraciones vigentes; si el `CHECK` o el índice cambian legítimamente en una futura migración, actualizar el preflight y las pruebas juntos.

El [job de entrega](../qa/2026-11-20-entrega-y-reversion.md) comprueba el mismo esquema antes de reemplazar el contenedor y verifica este endpoint después. **Pendiente de salida:** ensayar esos pasos y la reversión sobre el artefacto exacto en un entorno autorizado.

El job manual de producción exige ahora `PROD_SSH_KNOWN_HOSTS` como variable de CI de tipo archivo. El responsable debe verificar la clave del host por un canal confiable antes de configurar el archivo. Si falta o está vacío, el job se detiene antes de abrir SSH. Esta comprobación de identidad no valida ni reemplaza el Compose remoto.
