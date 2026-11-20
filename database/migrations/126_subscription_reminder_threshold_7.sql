BEGIN;

-- Admite el umbral actual sin invalidar avisos históricos de cinco o dos días.
ALTER TABLE avisos_suscripcion
    DROP CONSTRAINT IF EXISTS avisos_suscripcion_umbral_check,
    ADD CONSTRAINT avisos_suscripcion_umbral_check
        CHECK (umbral IN (10, 7, 5, 3, 2, 1, 0));

COMMIT;
