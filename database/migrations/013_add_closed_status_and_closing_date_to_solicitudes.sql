-- 1. Agregar el nuevo estado al ENUM existente
ALTER TYPE "estado_enum" ADD VALUE 'CERRADO';

-- 2. Agregar el campo de fecha de cierre a la tabla de solicitudes
-- (Requerido por los puntos 4, 8 y 10 del ticket)
ALTER TABLE "solicitudes"
ADD COLUMN "fecha_cierre" TIMESTAMP;
