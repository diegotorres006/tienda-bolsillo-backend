-- Agrega relación de documentos con clientes para soportar verificación en el registro de clientes
ALTER TABLE documentos
ADD COLUMN IF NOT EXISTS cliente_id INTEGER;

DO $$
BEGIN
	IF NOT EXISTS (
		SELECT 1
		FROM information_schema.table_constraints tc
		WHERE tc.constraint_name = 'fk_documentos_cliente'
		  AND tc.table_name = 'documentos'
		  AND tc.constraint_type = 'FOREIGN KEY'
	) THEN
		ALTER TABLE documentos
		ADD CONSTRAINT fk_documentos_cliente
		FOREIGN KEY (cliente_id) REFERENCES clientes(id);
	END IF;
END $$;
