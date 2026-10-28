-- =============================================================================
-- MIGRACION 063 - EL RECHAZO DEL COMPROBANTE DICE POR QUE
-- =============================================================================
-- El proveedor anulaba un pago sin explicar nada, asi que el cliente volvia a
-- subir el mismo comprobante sin saber que corregir -- y el ciclo se repetia.
--
-- El motivo tipificado sirve para dos cosas: decirle al cliente exactamente
-- que arreglar, y poder medir despues al negocio que rechaza de mas.
--
-- Se agrega tambien la nota libre porque "OTRO" sin explicacion no le sirve a
-- nadie, y porque casos como "el monto no coincide" mejoran mucho si el
-- negocio puede decir cuanto esperaba recibir.
-- =============================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'motivo_anulacion_enum') THEN
        CREATE TYPE motivo_anulacion_enum AS ENUM (
            'ILEGIBLE',
            'MONTO_NO_COINCIDE',
            'NO_ACREDITADO',
            'REFERENCIA_DUPLICADA',
            'OTRO'
        );
    END IF;
END $$;

ALTER TABLE transacciones
    ADD COLUMN IF NOT EXISTS motivo_anulacion motivo_anulacion_enum NULL,
    ADD COLUMN IF NOT EXISTS nota_anulacion TEXT NULL;

COMMIT;
