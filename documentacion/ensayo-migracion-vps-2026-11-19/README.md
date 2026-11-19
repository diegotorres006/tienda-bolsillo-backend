# Ensayo de migración de la base real del VPS

**Fecha:** 19/11/2026, America/Guayaquil.
**Código revisado:** backend en rama-pasantes, base 55e5d9f9c95f8a975f8a062849efc0004155c4db.
**Resultado:** ensayo de migraciones 114 a 124 aprobado sobre una restauración aislada del respaldo real, después de corregir la repetición de la migración 117. No se aplicaron migraciones en producción.

## Copia y aislamiento

Se creó un respaldo consistente con pg_dump en formato custom desde mi_app_db del contenedor postgres-container. La operación lee la base original y permite que la aplicación siga trabajando; el respaldo representa el estado del snapshot, no los cambios posteriores.

El respaldo tiene 89.064.059 bytes y SHA-256 `abd38bd40be5122b8bc5a0a7ba3117dc6754f3b05b20e63381147e0a3c13601f`. Permanece en el directorio privado `/root/tb-migration-rehearsal-20261119/production-before.dump`, con permisos 600. El directorio tiene permisos 700. No se descargó el dump al repositorio ni se incluyeron registros personales en las evidencias.

Se restauró en PostgreSQL 17 dentro de tb-migration-rehearsal-20261119, un contenedor separado con red deshabilitada, sin puertos publicados, límite de un CPU y 1 GB de memoria. No se ejecutaron la API, workers, correos, pagos ni notificaciones sobre la copia. Al terminar, el contenedor quedó detenido; se conservan sus datos y el respaldo para diagnóstico.

## Qué se comprobó

| Comprobación | Resultado |
|---|---|
| Restauración desde el respaldo | Correcta, con parada ante error y en una transacción |
| Tablas originales | 62 |
| Filas originales contadas | 6.581 |
| Migraciones del lote | 11, desde 114 hasta 124 |
| Tablas después de migrar | 76; 14 nuevas |
| Tablas con reducción del número de filas | Ninguna |
| Relaciones con claves foráneas | 156 comprobadas; cero filas huérfanas |
| Índices inválidos / constraints sin validar | Ninguno |
| Columnas de modelos ORM revisadas | 734 en 68 clases; ninguna ausente |
| Secuencias revisadas | 56; ninguna por detrás del identificador máximo |
| Regresión de migración 117 | Aprobada en UTC y America/Guayaquil |
| Repetición de 117 sobre la copia ya migrada | No cambió los registros |

La comprobación ORM analiza la presencia de columnas declaradas en las clases; no demuestra por sí sola equivalencia completa de tipos, defaults, relaciones de la aplicación o funcionamiento de sus endpoints.

## Conservación de datos

Se compararon huellas de cada fila proyectada sobre sus columnas originales antes y después. Así, las columnas añadidas no producen un falso aviso de modificación. La verificación no se limitó a comparar cantidades.

Clientes (43), usuarios (71), proveedores (27), cuentas (19), documentos (71), solicitudes (123), ofertas (137), transacciones (93), transferencias (70), entregas (92) y las 27 suscripciones conservaron sus filas y el contenido de sus columnas originales. No se alteraron las fechas históricas de vencimiento de las suscripciones.

El historial de pagos de suscripción estaba vacío en el snapshot. Por ello, este ensayo no acredita el backfill DEUNA con pagos históricos ni detecta todos los posibles conflictos que podrían aparecer si se crean pagos después de este respaldo.

Hubo dos transformaciones previstas:

- Planes: la migración 114 ajustó un plan FREEMIUM a 45 días. Se conservaron sus cuatro filas y se comprobaron sin cambios ID, tipo, nombre, precio, duración, estado y fecha de creación. Este cambio configura el plan; no reinició los vencimientos de las suscripciones existentes.
- Recuperación de contraseña: la migración 117 convirtió las fechas a TIMESTAMPTZ y contempla invalidar códigos antiguos activos no utilizados. Se conservaron las 41 filas, ID, usuario, correo, intentos y hash del código. Se comprobó por separado que expires_at, used_at y created_at conservaran el instante que representaban al interpretar la fecha heredada como America/Guayaquil. El estado y updated_at pueden cambiar por la invalidación prevista.

Estas transformaciones deben explicarse en el despliegue: conservar los datos no significa que todas las columnas deban permanecer iguales cuando la migración cambia su representación o aplica una regla explícita.

## Conflicto encontrado y corrección

El primer ensayo aplicó cada archivo dos veces inmediatamente, antes de avanzar al siguiente. La versión original de 117 volvió a cambiar password_resets al repetirse: utilizaba AT TIME ZONE sobre columnas ya convertidas y volvía a ejecutar la invalidación de códigos.

Se corrigió database/migrations/117_password_resets_timestamptz.sql en rama-pasantes:

1. Detecta las columnas que aún son TIMESTAMP WITHOUT TIME ZONE en el esquema actual.
2. Convierte únicamente esas columnas, interpretándolas como America/Guayaquil.
3. Invalida los códigos antiguos solo si hubo una conversión; actualiza updated_at después de convertir los tipos.
4. Si ya está migrada, conserva las fechas y los códigos nuevos activos.

La prueba src/backend/tdservice/tests/test_password_reset_migration_postgres.py utiliza registros ficticios en esquemas temporales de un contenedor de ensayo identificado y sin red. Comprueba ambas zonas horarias, conversión, conservación de fechas, invalidación inicial y que repetir el SQL conserve también un código activo creado después de la primera ejecución.

Tras corregirlo, se restauró otra vez el mismo respaldo y se aplicó el lote completo. Los resultados de esta segunda secuencia y la comparación detallada terminaron aprobados. La repetición de 114 actualiza updated_at del plan; no debe describirse todo el lote como estrictamente inmutable o recomendarse ejecutar todas las migraciones a ciegas sobre un esquema ya actualizado.

## Evidencias

- primer-ensayo.json: respaldo, huellas de los SQL originales, resultado de cada repetición y comparación de tablas.
- ensayo-corregido.json: lote con el SQL corregido, conservación de filas, tablas nuevas, columnas esperadas y relaciones.
- conservacion-y-secuencias.json: campos preservados de planes y recuperación de contraseña, comparación de instantes y secuencias.
- prueba-fechas.txt: resultado de la regresión con registros ficticios.

Los scripts utilizados para el ensayo se conservan en el directorio privado del VPS junto al respaldo. Los resultados contienen cantidades y metadatos, no correos, documentos, hashes de contraseñas ni valores bancarios individuales. Las huellas de filas se usaron dentro del ensayo y no se exportaron.

## Estado de producción al finalizar

La comprobación final confirmó 62 tablas en mi_app_db, sin business_email_outbox y sin suscripciones.local_id: el esquema productivo no recibió el lote. El contenedor PostgreSQL original seguía healthy y el backend original continuaba en ejecución, sin reiniciarlos. El contenedor de ensayo figuraba exited, con network=none y sin puertos publicados.

La corrección y las evidencias son archivos locales de rama-pasantes. Main no cambió. Este informe no autoriza ni acredita un despliegue posterior.

## Antes de migrar la base utilizada por la app

1. Revisar y aprobar la corrección de 117 y la lista exacta de SQL. Conservar el orden de dependencias y registrar archivos, checksums y resultado para no repetir lotes ya aplicados.
2. Probar el backend actual y el nuevo contra la copia actualizada, así como cliente y Mi Negocio de la app móvil. La integridad de PostgreSQL y la presencia de columnas no sustituyen estas pruebas funcionales.
3. Confirmar compatibilidad de las fechas con zona y el efecto previsto sobre códigos de recuperación. Conservar las claves de cifrado existentes; no regenerarlas.
4. Coordinar la ventana de mantenimiento que requiere 115. Obtener un respaldo nuevo y verificarlo antes de operar: este respaldo no incluye modificaciones de usuarios posteriores al snapshot.
5. Detener escritores/worker según el plan aprobado, aplicar solo las migraciones pendientes con parada ante error y comprobar de nuevo datos, relaciones y secuencias antes de reactivar el servicio.
6. Probar con servicios externos simulados o deshabilitados. Los pagos y correos reales requieren una validación controlada aparte.
7. Definir la reversión junto con la versión del backend. No restaurar un respaldo antiguo sobre una base que ya recibió nuevas operaciones sin conciliar primero esos cambios; una reversión no debe perder operaciones posteriores.

El resultado reduce el riesgo del lote sobre los datos del snapshot. No garantiza ausencia de conflictos con datos futuros ni certifica la app móvil, pagos, correo o compatibilidad del backend desplegado, que no se sustituyó durante el ensayo.
