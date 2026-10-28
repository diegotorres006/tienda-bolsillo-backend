-- =============================================================================
-- MIGRACION 068 - RENOMBRAR COOPERATIVA JUVENTUD ECUATORIANA PROGRESISTA A JEP
-- =============================================================================
-- El catalogo v2 (database/seeders/002_populate_banks_table.sql) carga esta
-- cooperativa con su razon social completa, pero la gente la reconoce por
-- su sigla comercial "JEP" (asi aparecia en el seeder v1). Se renombra para
-- que el buscador de banco la encuentre por ese nombre.
-- =============================================================================

BEGIN;

UPDATE public.bancos
SET nombre_banco = 'JEP', updated_at = now()
WHERE nombre_banco = 'COOPERATIVA  JUVENTUD ECUATORIANA PROGRESISTA LTDA.';

COMMIT;
