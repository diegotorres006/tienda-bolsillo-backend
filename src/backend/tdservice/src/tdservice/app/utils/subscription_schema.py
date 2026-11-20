from sqlalchemy import text
from sqlalchemy.orm import Session


_REMINDER_SCHEMA_CHECK = text("""
WITH rel AS (
    SELECT pg_catalog.to_regclass('avisos_suscripcion') AS avisos,
           pg_catalog.to_regclass('business_email_outbox') AS outbox
)
SELECT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = rel.avisos AND c.contype = 'c' AND c.convalidated
      AND c.conname = 'avisos_suscripcion_umbral_check'
      AND pg_catalog.pg_get_expr(c.conbin, c.conrelid) =
          '(umbral = ANY (ARRAY[10, 7, 5, 3, 2, 1, 0]))'
) AND (
    SELECT count(*) = 5 FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = rel.outbox AND a.attnum > 0 AND NOT a.attisdropped
      AND (a.attname::text, pg_catalog.format_type(a.atttypid, a.atttypmod)) IN (
          ('suscripcion_id', 'integer'), ('local_id', 'integer'),
          ('fecha_vencimiento', 'timestamp without time zone'),
          ('umbral', 'integer'), ('periodo', 'character varying(10)')
      )
) AND EXISTS (
    SELECT 1 FROM pg_catalog.pg_index i
    JOIN pg_catalog.pg_class x ON x.oid = i.indexrelid
    WHERE i.indrelid = rel.outbox AND x.relname = 'idx_subscription_email_reminder_unique'
      AND i.indisunique AND i.indisvalid AND i.indisready AND i.indislive AND i.indimmediate
      AND i.indnkeyatts = 4
      AND ARRAY[pg_catalog.pg_get_indexdef(i.indexrelid, 1, false),
                pg_catalog.pg_get_indexdef(i.indexrelid, 2, false),
                pg_catalog.pg_get_indexdef(i.indexrelid, 3, false),
                pg_catalog.pg_get_indexdef(i.indexrelid, 4, false)]
          = ARRAY['suscripcion_id', 'local_id', 'fecha_vencimiento', 'umbral']
      AND pg_catalog.pg_get_expr(i.indpred, i.indrelid) = '(suscripcion_id IS NOT NULL)'
)
FROM rel
""")


def subscription_schema_ready(db: Session) -> bool:
    """Verifica las migraciones 122/126 con el mismo esquema que usa el worker."""
    return db.scalar(_REMINDER_SCHEMA_CHECK) is True
