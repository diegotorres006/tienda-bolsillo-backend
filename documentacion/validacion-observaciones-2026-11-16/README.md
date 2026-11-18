# Validación de observaciones y correos — 16/11/2026

El PDF contiene alcance, matriz de casos, resultados y siete capturas del frontend conectado a API/PostgreSQL reales de localhost. SMTP2GO se simuló en los ensayos de fallo; no se efectuaron nuevos envíos externos.

## Qué se completó
- Se recuperó el flujo de corrección de campos/documentos observados en frontend y backend.
- Las observaciones y avisos se guardan en una misma transacción.
- Los avisos tienen clave única, historial de intentos y recuperación de pendientes tras reinicio.
- Los resultados inciertos requieren comprobar SMTP2GO antes de reintentar. Los avisos aceptados no admiten reenvío.
- Se conserva el documento anterior y la evidencia SHA-256 de cada reemplazo.
- Las correcciones vuelven a revisión; no aprueban ni activan la cuenta.
- Se comprobaron permisos, datos ajenos, concurrencia, recarga, rollback y protección de los datos aprobados.

## Resultados
- 12 pruebas de integración PostgreSQL aprobadas, sin omisiones.
- 29 pruebas seleccionadas del frontend aprobadas; comprobación de tipos aprobada.
- Regresión de verificación: 10 casos, 9 aprobados y 1 omitido por requerir otra configuración PostgreSQL. Las 12 pruebas nuevas sí usan PostgreSQL real.
- Arranque del backend: 7 pruebas aprobadas. Plantillas de correo: 3 pruebas aprobadas.
- Migración 121 comprobada dos veces en una copia local y aplicada en la base de pruebas 100.96.1.2:5432/mi_app_db. No reemplaza ni copia datos de prueba hacia producción.

## Repetir la integración
Desde backend, con Docker local disponible y un catálogo local de QA restaurado:

```powershell
$env:QA_SOURCE_DATABASE='tb_qa_corregida_20261114_1794637704'
.\src\backend\tdservice\.venv\Scripts\python.exe scripts/run_observations_qa.py
```

El ejecutor crea y elimina una base aleatoria tb_observations_* exclusivamente en localhost. Lee las credenciales locales de staging.env sin escribirlas en el informe.

## Configuración y revisión pendiente
Reiniciar el backend local para cargar el cambio. BUSINESS_EMAIL_WORKER_ENABLED=true permite procesar correos sin activar los otros trabajadores de negocio.
No se implementó automatización de renovación por vencimiento. No se publicó a producción. La navegación desde sesión cerrada continúa remitiendo a la aplicación; no se añadió un inicio de sesión web nuevo.
Los criterios funcionales de observaciones tienen pruebas. El punto de PR/revisión humana se completa únicamente cuando otra persona revise y apruebe los cambios. La nueva aceptación del proveedor se validó con simulación; la entrega real anterior consta en el PDF de correos del frontend.

## Pull Requests preparados
- Backend (integrado en rama-pasantes): https://github.com/PasanteUno/tienda-bolsillo-backend/pull/10
- Frontend (integrado en rama-pasantes): https://github.com/PasanteUno/tiendabolsillo-frontend/pull/34

El backend local actualizado se inició y respondió HTTP 200 en /api/health, puerto 8082. Ambos PR se integraron en rama-pasantes por solicitud del usuario. La revisión humana sigue pendiente; no se publicó a producción.
Si un registro antiguo no tiene los bytes del documento original, la corrección devuelve 409 para evitar reemplazarlo sin conservar evidencia; soporte debe recuperar primero ese original.
