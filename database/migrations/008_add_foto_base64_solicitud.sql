-- Migration 008: Add foto_base64 column and remove foto_url from solicitudes table
-- Description: Replace foto_url varchar(500) with foto_base64 TEXT for direct base64 image storage
-- Date: 2026-01-13

-- Remove old foto_url column if it exists
ALTER TABLE solicitudes
DROP COLUMN IF EXISTS foto_url;

-- Add new foto_base64 column for storing images as base64 strings
ALTER TABLE solicitudes
ADD COLUMN foto_base64 TEXT;

COMMENT ON COLUMN solicitudes.foto_base64 IS 'Image of the request list stored as base64 encoded string';
