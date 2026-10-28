import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';

/// Preguntas frecuentes, distintas para cliente y proveedor. Sin acción de
/// "contactar": aún no hay canal de soporte (email/WhatsApp) conectado.
class AyudaSoporteScreen extends StatelessWidget {
  const AyudaSoporteScreen({super.key});

  static const List<(String, String)> _clienteFaqs = [
    (
      '¿Cómo hago un pedido?',
      'Ve a la pestaña "Pide", elige una categoría y describe lo que '
          'necesitas. Los negocios cercanos podrán enviarte ofertas.',
    ),
    (
      '¿Cómo pago mi pedido?',
      'Cuando aceptas una oferta, pagas por transferencia (subiendo tu '
          'comprobante) o directamente en el local al retirar tu pedido, '
          'según lo que ofrezca el proveedor.',
    ),
    (
      '¿Cómo elijo cómo recibo mi pedido?',
      'Al aceptar una oferta puedes elegir retiro en local o envío a '
          'domicilio, si el proveedor ofrece ambas opciones.',
    ),
    (
      '¿Cómo veo el estado de mis pedidos?',
      'En la pestaña "Recibe" o en "Actividad reciente" del inicio puedes '
          'ver en qué va cada entrega.',
    ),
    (
      'Tuve un problema con mi entrega, ¿qué hago?',
      'Desde el detalle de la entrega toca "Tuve un problema con este '
          'pedido" y envía tu reclamo contándonos qué pasó. El negocio '
          'quedará notificado.',
    ),
    (
      '¿Cómo califico mi experiencia?',
      'Cuando tu pedido se completa, la app te pide calificar al proveedor. '
          'De vez en cuando también te preguntamos por tu experiencia con '
          'la app. Tu calificación al proveedor se hace visible cuando él '
          'también deja la suya.',
    ),
    (
      '¿Qué pasa con mis pedidos si elimino o suspendo mi cuenta?',
      'Tus pedidos activos se cancelan automáticamente y se avisa a los '
          'negocios que tenían una oferta pendiente contigo — no hace falta '
          'cancelarlos uno por uno antes. Si tienes una transacción '
          'pendiente de pago o una entrega en curso, primero debes esperar '
          'a que se resuelva.',
    ),
  ];

  static const List<(String, String)> _proveedorFaqs = [
    (
      '¿Cómo respondo a un pedido?',
      'En la pestaña "Oferta" ves las solicitudes de los clientes y les '
          'envías tu oferta con precio, entrega y un mensaje.',
    ),
    (
      '¿Cómo recibo mis pagos?',
      'Si el cliente paga por transferencia, revisa su comprobante en '
          '"Cobra" y apruébalo o anúlalo. Si paga en el local al retirar, '
          'confírmalo o cancélalo al momento de la entrega.',
    ),
    (
      '¿Cómo gestiono una entrega?',
      'Desde "Entrega" avanzas el estado paso a paso: en retiro en local es '
          '"En preparación" → "Listo para retirar" → "Pedido cerrado"; en '
          'envío a domicilio es "En preparación" → "En camino" → "Pedido '
          'cerrado".',
    ),
    (
      'Tuve un problema con una entrega, ¿qué hago?',
      'Puedes marcarla con una incidencia desde el detalle de esa entrega.',
    ),
    (
      '¿Cómo veo mis calificaciones?',
      'Tu promedio aparece en el inicio. Los clientes te califican cuando '
          'se completa cada pedido, y esa calificación se hace visible '
          'cuando tú también calificas al cliente.',
    ),
    (
      '¿Cómo edito los datos de mi negocio?',
      'Desde tu perfil (el ícono de arriba) puedes actualizar la '
          'información de tu tienda.',
    ),
    (
      '¿Qué pasa con mis ofertas si elimino o suspendo mi cuenta?',
      'Tus ofertas que ningún cliente había elegido se cancelan '
          'automáticamente y se avisa a los clientes afectados — no hace '
          'falta cancelarlas una por una antes. Si tienes una oferta ya '
          'elegida por un cliente que está pagando, una transacción '
          'pendiente o una entrega en curso, primero debes esperar a que '
          'se resuelva.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final faqs = SessionService().isProveedor ? _proveedorFaqs : _clienteFaqs;

    return Scaffold(
      appBar: AppTheme.standardAppBar(context, 'Ayuda'),
      body: ListView.separated(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing16)),
        itemCount: faqs.length,
        separatorBuilder: (_, _) =>
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        itemBuilder: (context, index) {
          final (pregunta, respuesta) = faqs[index];
          return Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing16),
              ),
              childrenPadding: EdgeInsets.fromLTRB(
                AppTheme.scale(context, AppTheme.spacing16),
                0,
                AppTheme.scale(context, AppTheme.spacing16),
                AppTheme.scale(context, AppTheme.spacing16),
              ),
              collapsedIconColor: AppTheme.overlayMedium,
              iconColor: AppTheme.overlayMedium,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
              ),
              collapsedShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius10),
                side: const BorderSide(color: AppTheme.border),
              ),
              title: Text(pregunta, style: AppTheme.labelSmall),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(respuesta, style: AppTheme.bodyMuted),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
