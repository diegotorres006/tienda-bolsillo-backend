import base64
import binascii
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal, InvalidOperation
from uuid import UUID

import httpx


class ChasError(Exception):
    pass


@dataclass(frozen=True)
class ChasQr:
    order_id: str
    image: str
    expires_at: datetime


def verified_status(data: dict, order_id: str, reference: UUID, amount: Decimal) -> str:
    value = data.get("status")
    if data.get("statusCode") not in (None, 200, "200") or value not in ("APPROVED", "PENDING", "REJECTED", "REFUND", "REFUNDED"):
        raise ChasError("Unknown CHAS payment state")
    if data.get("orderId") != order_id:
        raise ChasError("CHAS order does not match")
    if value in ("APPROVED", "REFUND", "REFUNDED"):
        try:
            actual = Decimal(str(data.get("amount")))
        except InvalidOperation as exc:
            raise ChasError("Invalid CHAS amount") from exc
        if not actual.is_finite() or actual != amount:
            raise ChasError("CHAS amount does not match")
        if data.get("internalTransactionReference") != str(reference):
            raise ChasError("CHAS reference does not match")
    return "REFUNDED" if value == "REFUND" else value


@dataclass(frozen=True, repr=False)
class ChasService:
    url: str
    username: str
    password: str
    api_key: str
    api_secret: str
    sale_point: int
    service: int

    async def _post(self, client: httpx.AsyncClient, path: str, body: dict, headers=None) -> dict:
        try:
            response = await client.post(self.url.rstrip("/") + path, json=body, headers=headers)
            response.raise_for_status()
            data = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ChasError("Invalid or unavailable CHAS response") from exc
        if (not isinstance(data, dict) or data.get("status") in ("error", -1)
                or data.get("statusCode") not in (None, 200, "200")):
            raise ChasError("CHAS rejected the operation")
        return data

    async def _headers(self, client: httpx.AsyncClient) -> dict[str, str]:
        for value in (self.username, self.password):
            if not value or not value.isascii() or not value.isprintable() or value != value.strip():
                raise ChasError("Invalid CHAS authentication credentials")
        body = await self._post(
            client,
            "/token",
            {},
            headers={"username": self.username, "password": self.password},
        )
        token = body.get("token")
        if not isinstance(token, str) or not token or not token.isascii() or any(c.isspace() for c in token):
            raise ChasError("Invalid CHAS token")
        return {"Authorization": "Bearer " + token, "api-key": self.api_key, "api-secret": self.api_secret}

    async def create(self, client: httpx.AsyncClient, reference: UUID, amount: Decimal) -> ChasQr:
        if not amount.is_finite() or not 0 < amount <= Decimal("999999.99") or amount != round(amount, 2):
            raise ChasError("Amount outside CHAS limits")
        data = await self._post(
            client, "/request",
            {"type": "dynamic", "mode": "qr", "amount": float(amount),
             "purpose": "Suscripcion Tienda Bolsillo", "expirationTime": 900,
             "salePointId": self.sale_point, "serviceId": self.service,
             "transaccionInternalCode": str(reference)},
            await self._headers(client),
        )
        try:
            order_id, image = data["orderId"], data["qr_base64"]
            expires_at = datetime.fromisoformat(data["expires_at"])
            if (data.get("status") != "ok" or data.get("transaccionInternalCode") != str(reference)
                    or not isinstance(order_id, str) or not 1 <= len(order_id) <= 128
                    or not isinstance(image, str) or not 1 <= len(image) <= 512_000
                    or expires_at.utcoffset() is None
                    or not base64.b64decode(image, validate=True).startswith(b"\x89PNG\r\n\x1a\n")):
                raise ValueError
        except (KeyError, TypeError, ValueError, binascii.Error) as exc:
            raise ChasError("Invalid CHAS QR response") from exc
        return ChasQr(order_id, image, expires_at)

    async def status(self, client: httpx.AsyncClient, order_id: str, reference: UUID, amount: Decimal) -> str:
        data = await self._post(client, "/status", {"orderId": order_id}, await self._headers(client))
        return verified_status(data, order_id, reference, amount)
