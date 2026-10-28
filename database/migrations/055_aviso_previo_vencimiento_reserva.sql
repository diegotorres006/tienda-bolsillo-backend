-- =============================================================================
-- MIGRACION 055 - AVISO PREVIO AL VENCIMIENTO DE LA RESERVA
-- =============================================================================
-- Antes de que la ventana de pago venza, el cliente recibe un aviso para que
-- pueda reaccionar. Sin esto, la reserva se libera sin que haya tenido
-- oportunidad de evitarlo: el unico mensaje que recibia era el de que ya la
-- habia perdido.
--
-- La bandera evita que el job -- que corre cada minuto -- reenvie el mismo
-- aviso en cada pasada. Se limpia cada vez que el reloj se fija o se
-- reinicia, para que un pago reenviado vuelva a tener su propio aviso.
-- =============================================================================

BEGIN;

ALTER TABLE ofertas
    ADD COLUMN IF NOT EXISTS recordatorio_pago_enviado BOOLEAN NOT NULL DEFAULT FALSE;

INSERT INTO parametros_sistema (clave, valor, descripcion) VALUES
    (
        'reserva_aviso_previo_minutos',
        '15'::jsonb,
        'Minutos antes de que venza la ventana de pago en que se avisa al cliente para que alcance a reaccionar'
    )
ON CONFLICT (clave) DO NOTHING;

COMMIT;
