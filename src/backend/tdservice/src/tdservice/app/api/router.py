"""
API Router Aggregator - Versión 1.

Este módulo centraliza y agrupa todos los endpoints de la versión 1 de la API.
Actúa como un 'índice maestro' de rutas, facilitando la importación en la aplicación principal.
"""

from fastapi import APIRouter
from tdservice.app.api.v1.email_notices import router as email_notices_router

from tdservice.app.api.v1.addresses import router as addresses_router
from tdservice.app.api.v1.admin_usuarios import router as admin_usuarios_router
from tdservice.app.api.v1.app_config import router as app_config_router
from tdservice.app.api.v1.auth import router as auth_router
from tdservice.app.api.v1.business_email_auth import router as business_email_auth_router
from tdservice.app.api.v1.bancos import router as banco_router
from tdservice.app.api.v1.banners import router as banners_router
from tdservice.app.api.v1.calificaciones import router as calificaciones_router
from tdservice.app.api.v1.categorias import router as categorias_router
from tdservice.app.api.v1.chat import router as chat_router
from tdservice.app.api.v1.client_addresses import router as client_addresses_router
from tdservice.app.api.v1.contact import router as contact_router
from tdservice.app.api.v1.crm import router as crm_router
from tdservice.app.api.v1.health import router as health_router
from tdservice.app.api.v1.seguridad import router as seguridad_router
from tdservice.app.api.v1.cuentas import router as cuenta_router
from tdservice.app.api.v1.cumplimiento import router as cumplimiento_router
from tdservice.app.api.v1.customers import router as customers_router
from tdservice.app.api.v1.documents import router as documents_router
from tdservice.app.api.v1.entregas import router as entregas_router
from tdservice.app.api.v1.favoritos import router as favoritos_router
from tdservice.app.api.v1.fcm import router as fcm_router
from tdservice.app.api.v1.geo import router as geo_router
from tdservice.app.api.v1.identity_updates import router as identity_updates_router
from tdservice.app.api.v1.images import router as images_router
from tdservice.app.api.v1.metricas_proveedor import router as metricas_proveedor_router
from tdservice.app.api.v1.metrics import router as metrics_router
from tdservice.app.api.v1.moderacion import router as moderacion_router
from tdservice.app.api.v1.notifications import router as notifications_router
from tdservice.app.api.v1.offers import router as offers_router
from tdservice.app.api.v1.chas import router as chas_router
from tdservice.app.api.v1.tarjeta import router as tarjeta_router
from tdservice.app.api.v1.pagos import router as pagos_router
from tdservice.app.api.v1.parametros_sistema import router as parametros_sistema_router
from tdservice.app.api.v1.phones import router as phones_router
from tdservice.app.api.v1.profile import router as profile_router
from tdservice.app.api.v1.provider_categories import (
    router as provider_categories_router,
)
from tdservice.app.api.v1.providers import router as providers_router
from tdservice.app.api.v1.requests import router as requests_router
from tdservice.app.api.v1.soporte import router as soporte_router
from tdservice.app.api.v1.soporte_cuentas import router as soporte_cuentas_router
from tdservice.app.api.v1.stores import router as stores_router
from tdservice.app.api.v1.streaming import router as streaming_router
from tdservice.app.api.v1.transaccion import router as transaccion_router
from tdservice.app.api.v1.transfers import router as transfers_router

router_v1 = APIRouter(prefix="/api")
router_v1.include_router(email_notices_router)

router_v1.include_router(requests_router)
router_v1.include_router(images_router)
router_v1.include_router(app_config_router)
router_v1.include_router(offers_router)
router_v1.include_router(phones_router)
router_v1.include_router(profile_router)
router_v1.include_router(addresses_router)
router_v1.include_router(stores_router)
router_v1.include_router(customers_router)
router_v1.include_router(providers_router)
router_v1.include_router(auth_router)
router_v1.include_router(business_email_auth_router)
router_v1.include_router(streaming_router)
router_v1.include_router(fcm_router)
router_v1.include_router(calificaciones_router)
router_v1.include_router(favoritos_router)
router_v1.include_router(notifications_router)
router_v1.include_router(transaccion_router)
router_v1.include_router(banco_router)
router_v1.include_router(cuenta_router)
router_v1.include_router(chat_router)
router_v1.include_router(moderacion_router)
router_v1.include_router(categorias_router)
router_v1.include_router(provider_categories_router)
router_v1.include_router(client_addresses_router)
router_v1.include_router(entregas_router)
router_v1.include_router(cumplimiento_router)
router_v1.include_router(soporte_router)
router_v1.include_router(soporte_cuentas_router)
router_v1.include_router(geo_router)
router_v1.include_router(documents_router)
router_v1.include_router(identity_updates_router)
router_v1.include_router(admin_usuarios_router)
router_v1.include_router(metrics_router)
router_v1.include_router(metricas_proveedor_router)
router_v1.include_router(banners_router)
router_v1.include_router(pagos_router)
router_v1.include_router(chas_router)
router_v1.include_router(tarjeta_router)
router_v1.include_router(parametros_sistema_router)
router_v1.include_router(transfers_router)
router_v1.include_router(health_router)
router_v1.include_router(contact_router)
router_v1.include_router(seguridad_router)
router_v1.include_router(crm_router)
