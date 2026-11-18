import logging
from datetime import datetime
from decimal import Decimal, InvalidOperation
from urllib.parse import urlsplit

import httpx
from fastapi import status

from tdservice.app.core.config import DB_CONFIG
from tdservice.app.core.exceptions import BussinesException

logger = logging.getLogger(__name__)


class DeunaService:
    def __init__(self):
        # Toda la configuración es obligatoria y sin default: cobrar contra el
        # ambiente o el comercio equivocado es peor que no cobrar, así que un
        # despliegue incompleto falla aquí y nunca llega a la pasarela.
        self.api_key = self._require("DEUNA_API_KEY", DB_CONFIG.deuna_api_key)
        self.api_secret = self._require("DEUNA_API_SECRET", DB_CONFIG.deuna_api_secret)
        self.base_url = self._require(
            "DEUNA_BASE_URL", DB_CONFIG.deuna_base_url
        ).rstrip("/")
        self.point_of_sale = self._require(
            "DEUNA_POINT_OF_SALE", DB_CONFIG.deuna_point_of_sale
        )

    @staticmethod
    def _require(env_var: str, value: str | None) -> str:
        if not value:
            logger.error(
                "Pasarela de pagos sin configurar: falta la variable %s", env_var
            )
            raise BussinesException(
                detail="La pasarela de pagos no está configurada en este ambiente",
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return value

    def _get_headers(self):
        return {
            "x-api-key": self.api_key,
            "x-api-secret": self.api_secret,
            "Content-Type": "application/json"
        }

    @staticmethod
    def normalize_status(payload: dict) -> tuple[str, str]:
        """Mapea el estado proveedor al contrato estable de la aplicación.

        El contrato V1 instalado devuelve ``status``. El contrato oficial de
        notificaciones/órdenes expone ``order.payment.data.status``; aceptar
        ambos permite conciliar durante la certificación sin confiar en el
        navegador ni relajar los estados internos.
        """
        order = payload.get("order") if isinstance(payload.get("order"), dict) else {}
        payment = order.get("payment") if isinstance(order.get("payment"), dict) else {}
        data = payment.get("data") if isinstance(payment.get("data"), dict) else {}
        raw = data.get("status") or order.get("payment_status") or payload.get("status")
        provider_status = str(raw or "UNKNOWN").strip().upper()
        mapping = {
            "APPROVED": "APPROVED", "PROCESSED": "APPROVED", "CAPTURED": "APPROVED",
            "SUCCEEDED": "APPROVED", "CONFIRMED": "APPROVED", "COMPLETED": "APPROVED",
            "PENDING": "PENDING", "PROCESSING": "PENDING", "AUTHORIZED": "PENDING",
            "CREATED": "PENDING", "INITIATED": "PENDING",
            "REJECTED": "REJECTED", "DENIED": "REJECTED", "DECLINED": "REJECTED",
            "FAILED": "REJECTED", "ERROR": "REJECTED",
            "CANCELLED": "CANCELLED", "CANCELED": "CANCELLED", "VOIDED": "CANCELLED",
            "REVERSED": "CANCELLED", "REFUNDED": "CANCELLED",
            "EXPIRED": "EXPIRED",
        }
        return mapping.get(provider_status, "UNKNOWN"), provider_status

    @staticmethod
    def provider_reference(payload: dict) -> str | None:
        order = payload.get("order") if isinstance(payload.get("order"), dict) else {}
        value = order.get("token") or order.get("transaction_id") or payload.get("transactionId")
        return str(value)[:128] if value else None

    @staticmethod
    def expires_at(payload: dict) -> datetime | None:
        value = payload.get("expiresAt") or payload.get("expiredTime")
        if not isinstance(value, str):
            return None
        try:
            return datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            return None

    @staticmethod
    def validate_confirmation(payload: dict, reference: str, amount: Decimal, currency: str) -> None:
        """Valida identidad/importe cuando el proveedor los incluye.

        El V1 certificado del repositorio no publica todos estos campos en
        cada respuesta. Un campo presente nunca se ignora: cualquier
        discrepancia impide activar. La certificación pendiente debe fijar
        cuáles pasan a ser obligatorios para el comercio.
        """
        order = payload.get("order") if isinstance(payload.get("order"), dict) else {}
        returned_ref = order.get("order_id") or payload.get("internalTransactionReference")
        if returned_ref is not None and str(returned_ref) != reference:
            raise ValueError("La referencia confirmada por DEUNA no coincide")
        returned_currency = order.get("currency") or payload.get("currency")
        if returned_currency is not None and str(returned_currency).upper() != currency:
            raise ValueError("La moneda confirmada por DEUNA no coincide")
        returned_amount = order.get("total_amount") or payload.get("amount")
        if returned_amount is not None:
            try:
                candidate = Decimal(str(returned_amount))
                # Orders V2 expresa unidades menores; V1 expresa dólares.
                if candidate == amount * 100:
                    candidate /= 100
                if candidate != amount:
                    raise ValueError("El monto confirmado por DEUNA no coincide")
            except InvalidOperation as exc:
                raise ValueError("DEUNA devolvió un monto inválido") from exc

    @staticmethod
    def validate_deeplink(value: object) -> str:
        if not isinstance(value, str):
            raise ValueError("DEUNA no devolvió un enlace de pago")
        parsed = urlsplit(value)
        allowed = parsed.scheme == "deuna" or (
            parsed.scheme == "https" and parsed.hostname is not None and
            any(parsed.hostname == host or parsed.hostname.endswith("." + host)
                for host in ("deuna.ec", "deunaapp.com", "deuna.io"))
        )
        if not allowed or parsed.username or parsed.password:
            raise ValueError("DEUNA devolvió un enlace de pago no permitido")
        return value

    async def request_payment(self, amount: float, detail: str, transaction_ref: str) -> dict:
        """
        Llama al endpoint V1/PAYMENT/REQUEST para generar un link de pago.
        Retorna el deeplink y transactionId.
        """
        # Según la documentación, format: 0 significa "Entrega link de pago"
        payload = {
            "pointOfSale": self.point_of_sale, # OBLIGATORIO según Deuna
            "qrType": "dynamic",
            "amount": amount,
            "detail": detail,
            "internalTransactionReference": transaction_ref,
            "format": "0", # 0 = Link de pago, sin QR
            # "expiredTime": 1440, # Lo comentamos porque Deuna devuelve error de formato
            # "callbackUrl": "myapp://pagoexitoso" # Opcional
        }

        async with httpx.AsyncClient(trust_env=False) as client:
            try:
                response = await client.post(
                    f"{self.base_url}/v1/payment/request",
                    json=payload,
                    headers=self._get_headers(),
                    timeout=15.0
                )
                response.raise_for_status()
                return response.json()
            except httpx.HTTPStatusError as e:
                logger.error(f"Error de Deuna API [request_payment]: {e.response.text}")
                raise
            except Exception as e:
                logger.error(f"Error interno conectando con Deuna: {e!s}")
                raise

    async def verify_payment(self, transaction_ref: str, id_type: str = "1") -> dict:
        """
        Llama a V1/PAYMENT/INFO para consultar el estado del pago.
        id_type="1" significa buscar por internalTransactionReference.
        """
        payload = {
            "idTransacionReference": transaction_ref,
            "idType": id_type
        }


        async with httpx.AsyncClient(trust_env=False) as client:
            try:
                response = await client.post(
                    f"{self.base_url}/v1/payment/info",
                    json=payload,
                    headers=self._get_headers(),
                    timeout=15.0
                )
                response.raise_for_status()
                return response.json()
            except httpx.HTTPStatusError as e:
                logger.error(f"Error de Deuna API [verify_payment]: {e.response.text}")
                raise
            except Exception as e:
                logger.error(f"Error interno conectando con Deuna: {e!s}")
                raise
