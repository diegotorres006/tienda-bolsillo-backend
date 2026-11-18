import json
from uuid import uuid4
import logging
from tdservice.app.services.business_email_outbox import enqueue_business_email
from datetime import datetime
from typing import Any

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.orm import Session, joinedload

from tdservice.app.core.database import get_db
from tdservice.app.core.exceptions import (
    DatabaseError,
    InvalidSolicitudStateError,
    SolicitudNotFoundError,
)
from tdservice.app.core.permissions import AccionCLAD
from tdservice.app.core.security import require_permission
from tdservice.app.models import (
    Proveedor,
    SolicitudActualizacionIdentidad,
    Usuario,
)
from tdservice.app.models.enums import EstadoSolicitudActualizacionEnum, TipoPersonaEnum
from tdservice.app.models.Suscripcion import HistorialPago, SuscripcionNegocio
from tdservice.app.services.business_registration_email import (
    correction_email_label,
)
from tdservice.app.services.identity_update_service import (
    IIdentityUpdateService,
    get_identity_update_service,
)
from tdservice.app.services.notificacion_service import NotificacionService
from tdservice.app.utils.audit_log import record_audit_log
from tdservice.app.services.subscription_notifications import (
    dispatch_post_commit_push,
    queue_payment_confirmed_notification,
    queue_payment_status_notification,
)
from tdservice.app.utils.launch_bonus import confirm_local_payment

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/admin/crm", tags=["CRM y Validación Administrativa"])


class FieldReviewItem(BaseModel):
    estado: str = Field(..., pattern="^(APROBADO|OBSERVADO)$")
    motivo: str = ""


class CrmReviewFieldsRequest(BaseModel):
    campos: dict[str, FieldReviewItem]


class CrmPaymentApproveRequest(BaseModel):
    transaccion_confirmada: str = Field(..., min_length=3, max_length=120)


class CrmPaymentRejectRequest(BaseModel):
    motivo: str = Field(..., min_length=5, max_length=500)


def _derive_base_campos(sol: SolicitudActualizacionIdentidad) -> list[dict[str, Any]]:
    prov = sol.proveedor
    cli = sol.cliente
    campos: list[dict[str, Any]] = []

    if prov is not None:
        campos.append(
            {
                "id": "ruc",
                "etiqueta": "RUC",
                "tipo": "campo",
                "estado": "APROBADO" if sol.estado == EstadoSolicitudActualizacionEnum.APROBADO else "PENDIENTE",
                "valorActual": sol.pre_ruc or prov.ruc or "No registrado",
                "permitirEdicion": sol.estado != EstadoSolicitudActualizacionEnum.APROBADO,
            }
        )
        campos.append(
            {
                "id": "razon_social",
                "etiqueta": "Razón Social / Nombre Comercial",
                "tipo": "campo",
                "estado": "APROBADO" if sol.estado == EstadoSolicitudActualizacionEnum.APROBADO else "PENDIENTE",
                "valorActual": sol.pre_razon_social or prov.razon_social or prov.nombre_comercial or "No registrado",
                "permitirEdicion": sol.estado != EstadoSolicitudActualizacionEnum.APROBADO,
            }
        )
    elif cli is not None:
        campos.append(
            {
                "id": "identificacion",
                "etiqueta": "Identificación",
                "tipo": "campo",
                "estado": "APROBADO" if sol.estado == EstadoSolicitudActualizacionEnum.APROBADO else "PENDIENTE",
                "valorActual": sol.pre_numero_identificacion or cli.numero_identificacion or "No registrado",
                "permitirEdicion": sol.estado != EstadoSolicitudActualizacionEnum.APROBADO,
            }
        )

    for doc in sol.documentos:
        campos.append(
            {
                "id": f"doc_{doc.id}",
                "etiqueta": doc.tipo_documento.value if hasattr(doc.tipo_documento, "value") else str(doc.tipo_documento),
                "tipo": "documento",
                "estado": "APROBADO"
                if sol.estado == EstadoSolicitudActualizacionEnum.APROBADO
                else "PENDIENTE",
                "valorActual": doc.nombre_archivo,
                "permitirEdicion": sol.estado != EstadoSolicitudActualizacionEnum.APROBADO,
            }
        )
    return campos


def _map_crm_estado(
    sol: SolicitudActualizacionIdentidad,
    seg: dict[str, Any] | None,
    latest_payment: HistorialPago | None,
) -> str:
    if latest_payment is not None:
        if latest_payment.estado_pago == "APPROVED":
            return "PAGO_APROBADO"
        if latest_payment.estado_pago in ("PENDING", "PENDIENTE_REVISION"):
            return "COMPROBANTE_SUBIDO"
    if sol.estado == EstadoSolicitudActualizacionEnum.RECHAZADO:
        return "RECHAZADA" if sol.proveedor_id else ("OBSERVADA" if sol.motivo_rechazo else "RECHAZADA")
    if sol.estado == EstadoSolicitudActualizacionEnum.APROBADO:
        if not seg or seg.get("crm_estado") in {"OBSERVADA", "CORREGIDA", "EN_REVISION", "RECIBIDA"}:
            return "APROBADA_DOCUMENTAL"
    if seg and seg.get("crm_estado"):
        return str(seg["crm_estado"])
    return "EN_REVISION"


def _serialize_crm_solicitud(
    sol: SolicitudActualizacionIdentidad,
    seg: dict[str, Any] | None,
    sub: SuscripcionNegocio | None,
    latest_payment: HistorialPago | None,
) -> dict[str, Any]:
    prov = sol.proveedor
    cli = sol.cliente
    base_campos = _derive_base_campos(sol)
    saved_campos = seg.get("campos_json") if seg else None
    if sol.estado == EstadoSolicitudActualizacionEnum.PENDIENTE and isinstance(saved_campos, list) and saved_campos:
        saved_by_id = {c["id"]: c for c in saved_campos if isinstance(c, dict) and "id" in c}
        merged_campos = []
        for base in base_campos:
            override = saved_by_id.get(base["id"])
            merged_campos.append({**base, **override} if override else base)
    else:
        merged_campos = base_campos

    historial = seg.get("historial_json") if (seg and isinstance(seg.get("historial_json"), list)) else []
    city = "Cuenca"
    province = "Azuay"
    email = ""
    phone = ""
    if prov is not None:
        if prov.usuario:
            email = prov.usuario.email
        if prov.telefonos:
            phone = prov.telefonos[0].numero
        elif prov.locales and prov.locales[0].telefonos:
            phone = prov.locales[0].telefonos[0].numero
        addr = None
        if prov.direcciones:
            addr = prov.direcciones[0]
        elif prov.locales and prov.locales[0].direcciones:
            addr = prov.locales[0].direcciones[0]
        if addr is not None:
            if getattr(addr, "canton", None):
                city = addr.canton.nombre
            if getattr(addr, "provincia", None):
                province = addr.provincia.nombre
    elif cli is not None:
        if cli.usuario:
            email = cli.usuario.email
        if cli.telefonos:
            phone = cli.telefonos[0].numero

    crm_estado = _map_crm_estado(sol, seg, latest_payment)
    plan_info = None
    if sub is not None and sub.plan is not None:
        plan_tipo = sub.plan.tipo.value if hasattr(sub.plan.tipo, "value") else str(sub.plan.tipo)
        plan_info = {
            "plan": "FREEMIUM" if plan_tipo == "FREEMIUM" else "PREMIUM",
            "modalidad": "ANUAL" if "ANUAL" in plan_tipo else ("SEMESTRAL" if "SEMESTRAL" in plan_tipo else "MENSUAL"),
            "monto": float(sub.plan.precio or 0),
            "fechaSeleccion": sub.created_at.isoformat() if sub.created_at else sol.created_at.isoformat(),
        }

    pago_info = None
    if latest_payment is not None:
        pago_info = {
            "id": str(latest_payment.id),
            "solicitudId": f"REQ-{sol.id}",
            "proveedorId": prov.id if prov else 0,
            "plan": plan_info["plan"] if plan_info else "PREMIUM",
            "modalidad": plan_info["modalidad"] if plan_info else "MENSUAL",
            "monto": float(latest_payment.monto or 0),
            "numeroComprobante": latest_payment.transaccion_id_deuna or f"PAY-{latest_payment.id}",
            "metodo": "DEUNA",
            "archivoUrl": latest_payment.deeplink or "",
            "nombreArchivo": latest_payment.transaccion_id_deuna or f"pago_{latest_payment.id}",
            "fechaCarga": latest_payment.created_at.isoformat() if latest_payment.created_at else sol.created_at.isoformat(),
            "estado": "APROBADO"
            if latest_payment.estado_pago == "APPROVED"
            else ("RECHAZADO" if latest_payment.estado_pago == "REJECTED" else "PENDIENTE_REVISION"),
            "idTransaccionConfirmada": latest_payment.transaccion_id_deuna
            if latest_payment.estado_pago == "APPROVED"
            else None,
        }

    docs = [
        {
            "id": d.id,
            "tipo_documento": d.tipo_documento.value if hasattr(d.tipo_documento, "value") else str(d.tipo_documento),
            "nombre_archivo": d.nombre_archivo,
            "estado": d.estado.value if hasattr(d.estado, "value") else str(d.estado),
            "orden": d.orden,
        }
        for d in sol.documentos
    ]

    tipo_persona = "NATURAL"
    if prov is not None:
        tipo_persona = "JURIDICA" if prov.tipo_persona == TipoPersonaEnum.J else "NATURAL"
    elif sol.pre_tipo_persona == TipoPersonaEnum.J:
        tipo_persona = "JURIDICA"

    return {
        "id": f"REQ-{sol.id}",
        "solicitudDbId": sol.id,
        "fechaLlegada": sol.created_at.isoformat() if sol.created_at else datetime.now().isoformat(),
        "proveedorId": prov.id if prov else 0,
        "clienteId": cli.id if cli else None,
        "nombreComercial": (
            prov.nombre_comercial
            if prov and prov.nombre_comercial
            else (sol.pre_razon_social or (f"{cli.primer_nombre or ''} {cli.apellido_paterno or ''}".strip() if cli else f"Solicitud #{sol.id}"))
        ),
        "razonSocial": (prov.razon_social if prov and prov.razon_social else (sol.pre_razon_social or "")),
        "tipoPersona": tipo_persona,
        "identificacion": (
            sol.pre_ruc
            or (prov.ruc if prov else None)
            or sol.pre_numero_identificacion
            or (cli.numero_identificacion if cli else None)
            or "Sin identificación"
        ),
        "telefono": phone or "No registrado",
        "email": email or "No registrado",
        "ciudad": city,
        "provincia": province,
        "estado": crm_estado,
        "estadoBackend": sol.estado.value,
        "confirmacionRecepcionEnviada": True,
        "fechaConfirmacionRecepcion": sol.created_at.isoformat() if sol.created_at else datetime.now().isoformat(),
        "campos": merged_campos,
        "documentos": docs,
        "historial": historial,
        "planSeleccionado": plan_info,
        "comprobantePago": pago_info,
        "servicioHabilitado": bool(
            (prov and prov.estado.value == "ACTIVO" and sub and sub.estado_efectivo == "ACTIVA")
            or crm_estado == "PAGO_APROBADO"
        ),
        "fechaHabilitacion": sub.fecha_inicio.isoformat() if sub and sub.fecha_inicio else None,
    }


@router.get("/solicitudes", summary="Cola FIFO real de solicitudes y seguimiento CRM")
def list_crm_solicitudes(
    db: Session = Depends(get_db),
    _: Usuario = Depends(require_permission("crm", AccionCLAD.LISTAR)),
):
    solicitudes = (
        db.query(SolicitudActualizacionIdentidad)
        .options(
            joinedload(SolicitudActualizacionIdentidad.proveedor).joinedload(Proveedor.usuario),
            joinedload(SolicitudActualizacionIdentidad.proveedor).joinedload(Proveedor.telefonos),
            joinedload(SolicitudActualizacionIdentidad.proveedor).joinedload(Proveedor.direcciones),
            joinedload(SolicitudActualizacionIdentidad.proveedor).joinedload(Proveedor.locales),
            joinedload(SolicitudActualizacionIdentidad.cliente),
            joinedload(SolicitudActualizacionIdentidad.documentos),
        )
        .order_by(
            SolicitudActualizacionIdentidad.created_at.asc(),
            SolicitudActualizacionIdentidad.id.asc(),
        )
        .all()
    )

    seg_rows = db.execute(
        text("SELECT solicitud_id, crm_estado, campos_json, historial_json FROM crm_solicitud_seguimiento")
    ).mappings().all()
    seg_by_sol = {r["solicitud_id"]: dict(r) for r in seg_rows}

    subs = (
        db.query(SuscripcionNegocio)
        .options(joinedload(SuscripcionNegocio.plan))
        .order_by(SuscripcionNegocio.id.desc())
        .all()
    )
    sub_by_prov: dict[int, SuscripcionNegocio] = {}
    for s in subs:
        if s.proveedor_id and s.proveedor_id not in sub_by_prov:
            sub_by_prov[s.proveedor_id] = s

    payments = db.query(HistorialPago).order_by(HistorialPago.created_at.desc(), HistorialPago.id.desc()).all()
    pay_by_sub: dict[int, HistorialPago] = {}
    for p in payments:
        if p.suscripcion_id and p.suscripcion_id not in pay_by_sub:
            pay_by_sub[p.suscripcion_id] = p

    items = []
    for sol in solicitudes:
        sub = sub_by_prov.get(sol.proveedor_id) if sol.proveedor_id else None
        latest_payment = pay_by_sub.get(sub.id) if sub else None
        items.append(_serialize_crm_solicitud(sol, seg_by_sol.get(sol.id), sub, latest_payment))
    return items


@router.post("/solicitudes/{solicitud_id}/revisar-campos", summary="Emitir observaciones por campo y persistir en PostgreSQL")
def revisar_campos_crm(
    solicitud_id: int,
    body: CrmReviewFieldsRequest,
    request: Request,
    background_tasks: BackgroundTasks,
    db: Session = Depends(get_db),
    admin: Usuario = Depends(require_permission("crm", AccionCLAD.ACTUALIZAR)),
):
    sol = (
        db.query(SolicitudActualizacionIdentidad)
        .options(joinedload(SolicitudActualizacionIdentidad.documentos), joinedload(SolicitudActualizacionIdentidad.proveedor))
        .filter(SolicitudActualizacionIdentidad.id == solicitud_id)
        .with_for_update(of=SolicitudActualizacionIdentidad)
        .first()
    )
    if not sol:
        raise HTTPException(status_code=404, detail="Solicitud no encontrada")
    if sol.estado != EstadoSolicitudActualizacionEnum.PENDIENTE:
        raise HTTPException(status_code=409, detail="La solicitud ya fue procesada.")

    base_campos = _derive_base_campos(sol)
    seg = db.execute(
        text("SELECT id, crm_estado, historial_json, campos_json FROM crm_solicitud_seguimiento WHERE solicitud_id = :sid"),
        {"sid": solicitud_id},
    ).mappings().first()
    prev_state = seg["crm_estado"] if seg else "EN_REVISION"
    historial = list(seg["historial_json"]) if seg and isinstance(seg["historial_json"], list) else []

    observed_reasons: list[str] = []
    updated_campos: list[dict[str, Any]] = []
    for base in base_campos:
        dec = body.campos.get(base["id"])
        if dec and dec.estado == "OBSERVADO":
            reason = dec.motivo.strip()
            if len(reason) < 3:
                raise HTTPException(
                    status_code=422,
                    detail=f"Debes indicar un motivo de observación para el campo {base['etiqueta']}.",
                )
            observed_reasons.append(f"{base['etiqueta']}: {reason}")
            updated_campos.append(
                {
                    **base,
                    "estado": "OBSERVADO",
                    "motivoObservacion": reason,
                    "permitirEdicion": True,
                }
            )
        else:
            updated_campos.append(
                {
                    **base,
                    "estado": "APROBADO",
                    "motivoObservacion": None,
                    "permitirEdicion": False,
                }
            )

    if not observed_reasons:
        raise HTTPException(
            status_code=422,
            detail="Marca al menos un campo como OBSERVADO para emitir observaciones.",
        )

    if seg and prev_state == 'OBSERVADA' and seg['campos_json'] == updated_campos:
        return {'ok': True, 'crm_estado': prev_state, 'campos': updated_campos, 'historial': historial}

    new_state = "OBSERVADA"
    summary_reason = "; ".join(observed_reasons)
    historial.append(
        {
            "id": f"HIST-{uuid4()}",
            "fecha": datetime.now().isoformat(),
            "responsable": admin.email,
            "rol": ",".join(r.rol.value for r in admin.roles if r.activo) or "SOPORTE_VENTAS",
            "accion": "Emisión de observaciones documentales (campos aprobados bloqueados)",
            "detalle": summary_reason,
            "estadoAnterior": prev_state,
            "estadoNuevo": new_state,
        }
    )

    sol.motivo_rechazo = summary_reason[:500]

    db.execute(
        text(
            """
            INSERT INTO crm_solicitud_seguimiento
                (solicitud_id, crm_estado, campos_json, historial_json, revisado_por_usuario_id, updated_at)
            VALUES
                (:sid, :estado, CAST(:campos AS jsonb), CAST(:hist AS jsonb), :uid, NOW())
            ON CONFLICT (solicitud_id) DO UPDATE SET
                crm_estado = EXCLUDED.crm_estado,
                campos_json = EXCLUDED.campos_json,
                historial_json = EXCLUDED.historial_json,
                revisado_por_usuario_id = EXCLUDED.revisado_por_usuario_id,
                updated_at = NOW()
            """
        ),
        {
            "sid": solicitud_id,
            "estado": new_state,
            "campos": json.dumps(updated_campos),
            "hist": json.dumps(historial),
            "uid": admin.id,
        },
    )
    record_audit_log(
        db,
        usuario_id=admin.id,
        accion="CRM_EMITIR_OBSERVACIONES",
        tabla_afectada="solicitudes_actualizacion_identidad",
        registro_id=solicitud_id,
        request=request,
    )
    if sol.proveedor:
        enqueue_business_email(
            db, sol.proveedor.usuario_id, sol.proveedor.usuario.email, "observed", solicitud_id,
            revision=historial[-1]['id'],
            details=tuple(
                (correction_email_label(item["etiqueta"]), item["motivoObservacion"])
                for item in updated_campos
                if item["estado"] == "OBSERVADO"
            ),
        )

    db.commit()

    target_uid = sol.proveedor.usuario_id if sol.proveedor else (sol.cliente.usuario_id if sol.cliente else None)
    if target_uid:
        NotificacionService().save_safe(
            usuario_id=target_uid,
            title="Observaciones en tu solicitud",
            body=summary_reason[:240],
            notif_type="IDENTITY_OBSERVED",
            data={"solicitud_id": solicitud_id},
        )
    return {"ok": True, "crm_estado": new_state, "campos": updated_campos, "historial": historial}


@router.post("/solicitudes/{solicitud_id}/aprobar-documental", summary="Aprobar documentalmente solicitud desde CRM")
def aprobar_documental_crm(
    solicitud_id: int,
    background_tasks: BackgroundTasks,
    request: Request,
    db: Session = Depends(get_db),
    identity_update_service: IIdentityUpdateService = Depends(get_identity_update_service),
    admin: Usuario = Depends(require_permission("crm", AccionCLAD.ACTUALIZAR)),
):
    try:
        detail = identity_update_service.approve_solicitud(
            db, solicitud_id, admin.id, background_tasks
        )
    except SolicitudNotFoundError as exc:
        raise HTTPException(status_code=404, detail=exc.message) from exc
    except InvalidSolicitudStateError as exc:
        raise HTTPException(status_code=409, detail=exc.message) from exc
    except DatabaseError as exc:
        raise HTTPException(status_code=500, detail=exc.message) from exc

    seg = db.execute(
        text("SELECT crm_estado, historial_json FROM crm_solicitud_seguimiento WHERE solicitud_id = :sid"),
        {"sid": solicitud_id},
    ).mappings().first()
    prev_state = seg["crm_estado"] if seg else "EN_REVISION"
    historial = list(seg["historial_json"]) if seg and isinstance(seg["historial_json"], list) else []
    historial.append(
        {
            "id": f"HIST-{int(datetime.now().timestamp() * 1000)}",
            "fecha": datetime.now().isoformat(),
            "responsable": admin.email,
            "rol": ",".join(r.rol.value for r in admin.roles if r.activo) or "SOPORTE_VENTAS",
            "accion": "Aprobación documental completa en CRM",
            "estadoAnterior": prev_state,
            "estadoNuevo": "APROBADA_DOCUMENTAL",
        }
    )
    db.execute(
        text(
            """
            INSERT INTO crm_solicitud_seguimiento
                (solicitud_id, crm_estado, historial_json, revisado_por_usuario_id, updated_at)
            VALUES
                (:sid, 'APROBADA_DOCUMENTAL', CAST(:hist AS jsonb), :uid, NOW())
            ON CONFLICT (solicitud_id) DO UPDATE SET
                crm_estado = 'APROBADA_DOCUMENTAL',
                historial_json = EXCLUDED.historial_json,
                revisado_por_usuario_id = EXCLUDED.revisado_por_usuario_id,
                updated_at = NOW()
            """
        ),
        {"sid": solicitud_id, "hist": json.dumps(historial), "uid": admin.id},
    )
    record_audit_log(
        db,
        usuario_id=admin.id,
        accion="CRM_APROBAR_DOCUMENTAL",
        tabla_afectada="solicitudes_actualizacion_identidad",
        registro_id=solicitud_id,
        request=request,
    )
    db.commit()
    return {"ok": True, "solicitud": detail}


@router.post("/pagos/{pago_id}/aprobar", summary="Aprobar pago pendiente desde CRM/Contabilidad")
def aprobar_pago_crm(
    pago_id: int,
    body: CrmPaymentApproveRequest,
    request: Request,
    db: Session = Depends(get_db),
    admin: Usuario = Depends(require_permission("pagos", AccionCLAD.ACTUALIZAR)),
):
    historial = db.query(HistorialPago).filter(HistorialPago.id == pago_id).with_for_update().first()
    if not historial or not historial.suscripcion:
        raise HTTPException(status_code=404, detail="Pago no encontrado")
    was_approved = historial.estado_pago == "APPROVED"
    proveedor_id = historial.suscripcion.proveedor_id
    try:
        result = confirm_local_payment(db, historial.id, proveedor_id)
    except PermissionError as exc:
        db.rollback()
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail=str(exc)) from exc

    historial.transaccion_id_deuna = body.transaccion_confirmada.strip()
    notif_payload = None if was_approved else queue_payment_confirmed_notification(db, historial.id)
    record_audit_log(
        db,
        usuario_id=admin.id,
        accion="CONTABILIDAD_APROBAR_PAGO",
        tabla_afectada="historial_pagos",
        registro_id=pago_id,
        request=request,
    )
    db.commit()
    dispatch_post_commit_push(notif_payload)
    return {"ok": True, "pago_id": pago_id, **result}


@router.post("/pagos/{pago_id}/rechazar", summary="Rechazar comprobante/pago pendiente desde Contabilidad")
def rechazar_pago_crm(
    pago_id: int,
    body: CrmPaymentRejectRequest,
    request: Request,
    db: Session = Depends(get_db),
    admin: Usuario = Depends(require_permission("pagos", AccionCLAD.ACTUALIZAR)),
):
    historial = db.query(HistorialPago).filter(HistorialPago.id == pago_id).with_for_update().first()
    if not historial:
        raise HTTPException(status_code=404, detail="Pago no encontrado")
    if historial.estado_pago == "APPROVED":
        raise HTTPException(status_code=409, detail="No se puede rechazar un pago ya aprobado")

    was_rejected = historial.estado_pago == "REJECTED"
    historial.estado_pago = "REJECTED"
    notif_payload = None if was_rejected else queue_payment_status_notification(
        db, historial.id, "REJECTED", reason=body.motivo
    )
    record_audit_log(
        db,
        usuario_id=admin.id,
        accion="CONTABILIDAD_RECHAZAR_PAGO",
        tabla_afectada="historial_pagos",
        registro_id=pago_id,
        request=request,
    )
    db.commit()
    dispatch_post_commit_push(notif_payload)
    return {"ok": True, "pago_id": pago_id, "estado_pago": "REJECTED"}
