# Esquema base para pruebas locales

**Fecha:** 20 de noviembre de 2026.

Windows y Linux/WSL cargan [el SQL base](../../database/schema/esquema-base-antes-de-037.sql) en una base nueva, en una transacción y con parada ante errores. El SQL contiene la estructura, no usuarios, pagos, documentos ni valores históricos de secuencias.

## Punto de partida

El esquema ya contiene `usuarios_roles`, pero no `ofertas.acepta_pago_local`. La columna `detalles_oferta.nombre_producto` todavía admite 30 caracteres. Por eso ambos lanzadores **aplican la 034, 035 y 036**, además de las migraciones desde 037. Los catálogos y los usuarios ficticios provienen de archivos separados.

## Procedencia y verificación

Se generó en PostgreSQL 17.12 descartable a partir de una restauración que seleccionó solo el esquema. Antes de exportar se confirmó que las 44 tablas de `public` estaban vacías. Se usó `pg_dump --schema-only` sin propietarios, permisos, comentarios, etiquetas de seguridad, tablespaces, publicaciones, suscripciones ni objetos grandes. El SQL se guardó como UTF-8 con finales LF.

**SHA-256:** `71abdf8440787b234d1b6292d77d470f12422c12be425584ca602107c94d047b`.

Si se reemplaza el esquema base, verificar que no incluya filas, secretos, conexiones externas ni valores de secuencias antes de cargarlo. Ensayar la secuencia de migraciones en PostgreSQL descartable y comprobar las migraciones 122, 125 y 126 antes de actualizar esta referencia. No utilizar este SQL para modificar una instalación existente.

El respaldo binario histórico sigue en Git. Ya no se necesita para el arranque normal. En POSIX, `TB_TEST_DUMP` conserva la opción explícita de usar un respaldo autorizado del mismo punto histórico; en ese caso se restaura solo su estructura. Si falta el SQL base, los lanzadores no recurren automáticamente al respaldo.
