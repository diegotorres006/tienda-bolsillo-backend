-- ============================================================
-- MIGRACIÓN 051 - Fijar zona horaria de la base de datos a Ecuador
-- ============================================================
-- Todas las columnas de fecha son TIMESTAMP WITHOUT TIME ZONE (valores
-- "naive"). now()/CURRENT_TIMESTAMP en SQL devuelven la hora en la zona
-- horaria de la SESIÓN, que por defecto es la del servidor (UTC en la
-- imagen oficial de Postgres). Mientras tanto, el backend usa
-- datetime.now() de Python (hora local del proceso) para la misma
-- lógica de negocio (vencimiento de suscripción, expiración de
-- solicitudes, etc.) -- si ambos lados no coinciden en zona horaria,
-- los cálculos de fecha quedan desalineados hasta varias horas.
--
-- Ecuador continental no usa horario de verano (UTC-5 fijo todo el
-- año), así que "America/Guayaquil" es una zona horaria estable sin el
-- riesgo de saltos de reloj que tendría una zona con DST.
--
-- El backend ya fuerza esto mismo por conexión (ver connect_args en
-- core/database.py) — esta migración lo fija también a nivel de base de
-- datos, para que scripts SQL sueltos (otras migraciones, sesiones
-- manuales de psql) también vean now() en hora de Ecuador por defecto.
-- ============================================================

DO $$
BEGIN
    EXECUTE format('ALTER DATABASE %I SET timezone TO %L', current_database(), 'America/Guayaquil');
END
$$;

-- El cambio de default de sesion aplica a conexiones NUEVAS; esta sesion
-- de migracion tambien lo adopta para que quede documentado el efecto.
SET timezone TO 'America/Guayaquil';
