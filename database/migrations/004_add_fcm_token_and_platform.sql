-- =========================================
-- MIGRATION: FCM token y plataforma actual en usuarios
-- =========================================

-- Agregar columnas para push notifications (FCM)
-- Guarda el token FCM vigente y la plataforma reportada por el dispositivo

ALTER TABLE "usuarios"
ADD COLUMN IF NOT EXISTS "fcm_token" TEXT;

ALTER TABLE "usuarios"
ADD COLUMN IF NOT EXISTS "current_platform" TEXT;

COMMENT ON COLUMN "usuarios"."fcm_token" IS 'Token vigente de Firebase Cloud Messaging para el usuario';
COMMENT ON COLUMN "usuarios"."current_platform" IS 'Plataforma reportada (p. ej. android, ios, web)';
