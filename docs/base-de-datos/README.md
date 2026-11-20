# Base de datos

[Volver al índice técnico](../README.md)

## Procedimientos

- [Preparar una base de pruebas](../../documentacion/Desarrollo/base-de-pruebas/Preparacion_base_pruebas.md).
- [Arranque local en Windows con PowerShell](../../Guia_Base_Datos_Pruebas_Tienda_Bolsillo.md).
- [Esquema base sin datos: procedencia y validación](2026-11-20-esquema-base-local.md).
- [Verificar las migraciones de recordatorios 122 y 126](2026-11-20-preflight-recordatorios.md).

### Entorno descartable en Linux o WSL

El [arranque POSIX](../../test/localserver.sh) requiere un motor Docker local y la imagen `postgres:17` ya disponible. Carga [el esquema base SQL](2026-11-20-esquema-base-local.md), aplica las migraciones pendientes y carga catálogos y usuarios ficticios. No reutiliza ni borra contenedores de otras ejecuciones; si el nombre o el puerto 5432 está ocupado, hay que resolver el conflicto antes de iniciar.

Los dos arranques aplican el tramo 034–126 en esta versión y cargan los mismos catálogos. Los prefijos de migración duplicados corresponden a archivos distintos: se ejecutan todos en orden. Si falta un prefijo, el arranque se detiene antes de invocar Docker.

No hace falta el respaldo binario. Si necesitas usar uno autorizado del mismo punto histórico, indícalo explícitamente con `TB_TEST_DUMP`; solo se restaurará su estructura. PostgreSQL y el Orchestrator opcional publican sus puertos solo en `127.0.0.1`. El script no descarga imágenes ni accede al registro privado.

## Historial

| Fecha | Evidencia |
|---|---|
| 2026-11-14 | [Historial de migración y despliegue](Historial_migracion_y_despliegue_2026-11-14.md). |
| 2026-11-13 | [Informe de actualización (PDF)](actualizacion-bd-2026-11-13/Documentacion_actualizacion_BD_remota_2026-11-13.pdf) y [comprobaciones registradas](actualizacion-bd-2026-11-13/Estado_y_prueba_SMTP2GO.md). |
| 2026-11-12 | [Auditoría de compatibilidad con el backend (PDF)](auditoria-2026-11-12/Informe_compatibilidad_BD_backend_2026-11-12.pdf). |
