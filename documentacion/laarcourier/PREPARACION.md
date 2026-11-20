# Preparación de la integración con Laarcourier

Fecha: 19/11/2026. Estado: implementación en espera de documentación y confirmación del proveedor, por decisión del usuario.

## Alcance acordado

El trabajo futuro se realizará exclusivamente en rama-pasantes. Main conserva los cambios existentes; no se integrarán estas modificaciones ni se publicarán en producción sin una instrucción posterior.

El objetivo planteado es permitir que Mi Negocio consulte el costo antes de ofertar, gestione una guía y consulte su seguimiento. Se propuso que Laarcourier facture a cada negocio y que tienda bolsillo facilite la integración. Ese modelo comercial todavía debe confirmarlo Laarcourier; no se considera una capacidad aprobada de su API.

## Revisión del código existente

- El backend ya distingue EN_LOCAL, PROPIO y COURIER en MetodoEntregaEnum. Esto no prueba que exista una integración operativa con Laarcourier.
- Oferta y su logística ya incluyen costo y tiempo de envío a domicilio. La cotización futura deberá respetar el precio aceptado y su vigencia, sin sustituir importes silenciosamente.
- Entrega ya contiene codigo_seguimiento, costo_entrega y un destino persistido. El servicio actual selecciona EN_LOCAL o PROPIO al crear la entrega: conectar un courier requerirá un cambio explícito y pruebas de regresión.
- /entregas/mias atiende a cliente y proveedor. Los cambios futuros deben preservar el contrato que consume la app móvil y comprobar la autorización por negocio/local.
- El frontend web no tiene todavía un módulo operativo de ofertas y entregas en src/storefront/features. Los campos courier de src/lib/types.ts pertenecen a tickets de soporte; no deben confundirse con un flujo de logística existente.

## Información pendiente del proveedor

1. Documentación oficial vigente: URL base, autenticación, campos, respuestas, errores y límites.
2. Cuentas o contratos individuales por negocio y procedimiento autorizado para vincularlos; titular de la facturación.
3. Entorno de prueba y credenciales propias de prueba, por un canal privado.
4. Operaciones disponibles: cotización, creación/cancelación de guía, recolección, seguimiento y comprobante de entrega.
5. Datos obligatorios de origen, destino, paquete, peso, dimensiones, valor declarado y cobertura; impuestos, recargos y vencimiento de cotizaciones.
6. Prevención de guías duplicadas, consultas tras un timeout y reglas de reintento. No asumir que la API ofrece idempotencia.
7. Estados oficiales, notificaciones o webhooks, autenticidad de eventos y reglas de cancelación/devolución.

## Secuencia prevista después de recibir la respuesta

1. Revisar el contrato oficial y acordar el alcance disponible. Definir qué parte de Mi Negocio será web y cuál seguirá en la app móvil.
2. Conectar el backend al entorno autorizado y mantener los secretos fuera del navegador, repositorio y logs. Resolver la cuenta por negocio, sin usar una cuenta global como sustituto del modelo pendiente.
3. Incorporar la cotización antes de ofertar, con condiciones visibles y validación del importe en el servidor.
4. Gestionar la guía únicamente en el momento acordado del pedido; resolver respuestas inciertas antes de repetir una solicitud que pueda generar cobros.
5. Incorporar seguimiento y cancelación solo si el proveedor los documenta. Separar el estado del courier de la confirmación de recepción y de las disputas existentes.
6. Validar datos persistidos y compatibilidad con el cliente móvil y Mi Negocio antes de solicitar cualquier despliegue.

Esta secuencia es una preparación de trabajo, no un contrato de API ni una implementación terminada.

## Pruebas que deberán ejecutarse

- Acceso al negocio/local correcto y rechazo de consultas o guías de otro titular.
- Cotizaciones rechazadas, vencidas, sin cobertura o con importes inconsistentes; conservación del precio aceptado.
- Creación duplicada o concurrente, reinicios, timeouts y recuperación del número de guía.
- Eventos repetidos o fuera de orden y autenticación de notificaciones, si existen webhooks oficiales.
- Cancelación y confirmación de entrega según las reglas reales de Laarcourier.
- Regresión de retiro en local, envío propio, ofertas, pagos, recepción y disputas para ambos actores de la app móvil.

## Acciones realizadas en esta preparación

Se revisaron los modelos y flujos existentes y se seleccionó rama-pasantes en frontend y backend, sin cambios en sus ramas main. Se creó únicamente este documento. No se añadieron endpoints, tablas, variables de configuración, credenciales o pantallas; no se invocó una API operativa de Laarcourier ni se generaron envíos o cobros. No corresponde ejecutar pruebas de integración de un servicio que todavía no se ha implementado.
