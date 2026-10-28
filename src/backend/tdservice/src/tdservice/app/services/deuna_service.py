import logging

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

        async with httpx.AsyncClient() as client:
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


        async with httpx.AsyncClient() as client:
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
