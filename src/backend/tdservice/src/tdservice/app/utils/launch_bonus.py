from datetime import datetime, timedelta

from sqlalchemy import DateTime, text

LAUNCH_BONUS_DAYS = 45


def launch_bonus_expiration(start: datetime) -> datetime:
    return start + timedelta(days=LAUNCH_BONUS_DAYS)


def resolve_subscription_local(db, proveedor_id, requested=None, delegated_local=None):
    if delegated_local is not None and requested not in (None, delegated_local):
        raise PermissionError("Solo puedes operar la suscripción de tu local")
    selected = delegated_local if delegated_local is not None else requested
    sql = "SELECT id FROM locales_proveedor WHERE proveedor_id=:provider AND estado='ACTIVO'"
    if selected is not None:
        sql += " AND id=:local"
    sql += " ORDER BY CASE WHEN tipo_local='MATRIZ' THEN 0 ELSE 1 END, id LIMIT 1"
    result = db.execute(text(sql), {'provider':proveedor_id, 'local':selected}).scalar_one_or_none()
    if result is None:
        raise PermissionError("Local no disponible o ajeno al proveedor")
    return result


def record_local_activation(db, local_id: int, proveedor_id: int, now=None) -> bool:
    """Crea la prueba independiente una vez; el caller confirma la transacción."""
    now = now or datetime.now()
    result = db.execute(text("""
        INSERT INTO bonos_lanzamiento_local
            (local_id, proveedor_id, fecha_inicio, fecha_vencimiento)
        SELECT id, proveedor_id, :start, :expiration FROM locales_proveedor
        WHERE id=:local AND proveedor_id=:provider AND estado='ACTIVO'
        ON CONFLICT (local_id) DO NOTHING RETURNING local_id
    """), {'local':local_id,'provider':proveedor_id,'start':now,'expiration':launch_bonus_expiration(now)})
    inserted = result.scalar_one_or_none() is not None
    db.execute(text("""
        INSERT INTO suscripciones
            (local_id, proveedor_id, plan_id, estado, fecha_inicio, fecha_vencimiento)
        SELECT l.id, l.proveedor_id, p.id, 'ACTIVA', b.fecha_inicio, b.fecha_vencimiento
        FROM locales_proveedor l JOIN bonos_lanzamiento_local b ON b.local_id=l.id
        JOIN planes p ON p.tipo='FREEMIUM'
        WHERE l.id=:local AND l.proveedor_id=:provider AND l.estado='ACTIVO'
        ON CONFLICT (local_id) DO NOTHING
    """), {'local':local_id,'provider':proveedor_id})
    return inserted


def confirm_local_payment(db, payment_id: int, proveedor_id: int, now=None):
    """Confirma un pago verificado por la pasarela, con bloqueo por suscripción.

    La función no llama a la pasarela ni hace commit. Nunca usar con un estado
    aportado por el cliente: solo después de APPROVED confirmado por la pasarela.
    """
    now = now or datetime.now()
    payment = db.execute(text("""
        SELECT h.suscripcion_id FROM historial_pagos h
        JOIN suscripciones s ON s.id=h.suscripcion_id
        JOIN locales_proveedor l ON l.id=s.local_id
        WHERE h.id=:payment AND l.proveedor_id=:provider AND l.estado='ACTIVO'
    """), {'payment':payment_id,'provider':proveedor_id}).scalar_one_or_none()
    if payment is None:
        raise PermissionError("El pago no pertenece a un local disponible del proveedor")
    # El UPDATE sin cambio de valor bloquea la fila también en SQLite de prueba.
    db.execute(text("UPDATE suscripciones SET updated_at=updated_at WHERE id=:id"), {'id':payment})
    row = db.execute(text("""
        SELECT h.estado_pago, h.plan_id, h.duracion_dias, h.bono_dias,
               h.fecha_inicio_periodo_pagado, h.fecha_fin_cobertura,
               s.id AS subscription_id, s.local_id, s.fecha_vencimiento,
               s.estado AS subscription_state, p.tipo AS current_plan
        FROM historial_pagos h JOIN suscripciones s ON s.id=h.suscripcion_id
        JOIN planes p ON p.id=s.plan_id WHERE h.id=:payment
    """).columns(fecha_inicio_periodo_pagado=DateTime(),fecha_fin_cobertura=DateTime(),fecha_vencimiento=DateTime()), {'payment':payment_id}).mappings().one()
    if row['estado_pago']=='APPROVED':
        return dict(local_id=row['local_id'], bono_dias=row['bono_dias'] or 0,
                    fecha_inicio_periodo_pagado=row['fecha_inicio_periodo_pagado'],
                    fecha_vencimiento=row['fecha_fin_cobertura'] or row['fecha_vencimiento'])
    if row['plan_id'] is None or not row['duracion_dias'] or row['duracion_dias']<=0:
        raise ValueError("El pago no conserva un plan y duración verificables")
    prior_paid = db.execute(text("SELECT id FROM historial_pagos WHERE suscripcion_id=:id AND estado_pago='APPROVED' LIMIT 1"), {'id':row['subscription_id']}).first()
    eligible = (not prior_paid and row['current_plan']=='FREEMIUM'
                and row['subscription_state'] in ('ACTIVA','PERIODO_GRACIA','PENDIENTE_PAGO')
                and row['fecha_vencimiento'] is not None and row['fecha_vencimiento']>now)
    claimed = db.execute(text("""
        UPDATE bonos_lanzamiento_local SET premium_bono_aplicado_at=:now
        WHERE local_id=:local AND premium_bono_aplicado_at IS NULL RETURNING local_id
    """), {'now':now,'local':row['local_id']}).scalar_one_or_none()
    bonus = LAUNCH_BONUS_DAYS if eligible and claimed is not None else 0
    base = max(now, row['fecha_vencimiento']) if row['fecha_vencimiento'] else now
    paid_start = base + timedelta(days=bonus)
    expiration = paid_start + timedelta(days=row['duracion_dias'])
    db.execute(text("""
        UPDATE suscripciones SET plan_id=:plan, estado='ACTIVA',
            fecha_vencimiento=:expiration, updated_at=:now WHERE id=:id
    """), {'plan':row['plan_id'],'expiration':expiration,'now':now,'id':row['subscription_id']})
    db.execute(text("""
        UPDATE historial_pagos SET estado_pago='APPROVED', bono_dias=:bonus,
            fecha_inicio_periodo_pagado=:start, fecha_fin_cobertura=:expiration,
            updated_at=:now WHERE id=:payment
    """), {'bonus':bonus,'start':paid_start,'expiration':expiration,'now':now,'payment':payment_id})
    return dict(local_id=row['local_id'],bono_dias=bonus,fecha_inicio_periodo_pagado=paid_start,fecha_vencimiento=expiration)
