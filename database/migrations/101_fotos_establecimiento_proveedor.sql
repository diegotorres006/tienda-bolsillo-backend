-- ============================================================
-- MIGRACIÓN 101 - Fotos del establecimiento físico (Proveedor)
-- ============================================================
-- La app apunta a negocios con local físico (no a domicilio), así que
-- Nivel 1 pasa a exigir 4 fotos del establecimiento junto con el resto de
-- documentos de identidad -- mismo patrón de staging/aprobación que ya
-- usan RUC/cédula/certificado bancario (ver
-- utils/proveedor_documents.py::required_documents_for_provider), sin
-- infraestructura nueva. Aplica igual a Natural y Jurídica.
--
-- No es retroactivo: solo se exige en solicitudes de Nivel 1 nuevas, un
-- proveedor ya ACTIVO no queda bloqueado por esto.
-- ============================================================

BEGIN;

ALTER TYPE tipo_documento_enum ADD VALUE IF NOT EXISTS 'FOTOS_ESTABLECIMIENTO';

COMMIT;
