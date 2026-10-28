import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/descripcion_evidencia_viewer_screen.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/image_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/utils/cliente_nivel_gate.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/calls/call_icon_button.dart';
import 'package:tienda_bolsillo/widgets/cliente/aceptar_oferta_panel.dart';
import 'package:tienda_bolsillo/widgets/cliente/desglose_oferta_sheet.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/ig_icon_button.dart';
import 'package:tienda_bolsillo/widgets/ig_icons_pill.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class OfertaPendienteCard extends StatefulWidget {
  final OfertaOrdenada oferta;
  final int solicitudId;

  /// Descripción + "#id" del pedido al que responde esta oferta (ver
  /// `pedidoDistintivo`) — se muestra dentro de la tarjeta en vez de en una
  /// franja aparte arriba, para que cada oferta sea autocontenida.
  final String pedidoDistintivo;

  /// Pestaña de orden activa en la pantalla ("Precio"/"Rapidez"/"Cercanía")
  /// -- con dos modalidades de precio/tiempo distintos, marca cuál de las
  /// dos fue la que hizo calificar a esta oferta para ese criterio. Sin
  /// esto, el precio/tiempo que se ve en la tarjeta no dejaba claro por
  /// qué la oferta quedó en esa posición de la lista.
  final OrdenOfertas criterioOrden;

  final VoidCallback onAccepted;
  final VoidCallback onRejected;

  const OfertaPendienteCard({
    super.key,
    required this.oferta,
    required this.solicitudId,
    required this.pedidoDistintivo,
    required this.criterioOrden,
    required this.onAccepted,
    required this.onRejected,
  });

  @override
  State<OfertaPendienteCard> createState() => _OfertaPendienteCardState();
}

class _OfertaPendienteCardState extends State<OfertaPendienteCard> {
  final _solicitudService = SolicitudService();
  final _imageService = ImageService();
  bool _loadingChat = false;
  bool _processingReject = false;
  bool _openingAceptarPanel = false;
  Uint8List? _avatarBytes;
  @override
  void initState() {
    super.initState();
    final fotoPerfilId = widget.oferta.proveedor?.fotoPerfilId;
    if (fotoPerfilId != null) _loadAvatar(fotoPerfilId);
  }

  Future<void> _loadAvatar(String fotoPerfilId) async {
    try {
      final bytes = await _imageService.getImageBytes(fotoPerfilId);
      if (mounted) setState(() => _avatarBytes = bytes);
    } catch (_) {}
  }

  @override
  void dispose() {
    _solicitudService.dispose();
    _imageService.dispose();
    super.dispose();
  }

  Future<void> _rejectOffer() async {
    if (_processingReject) return;
    final confirmed = await AppDialog.warn(
      context,
      title: '¿Rechazar esta oferta?',
      message: 'No podrás deshacer esta acción.',
      confirmLabel: 'Rechazar',
      confirmColor: AppTheme.errorColor,
      icon: LucideIcons.xCircle,
      iconColor: AppTheme.errorColor,
    );
    if (!confirmed || !mounted) return;

    setState(() => _processingReject = true);
    try {
      await _solicitudService.rejectRequestOffer(
        widget.solicitudId,
        widget.oferta.id,
      );
      // Sin esto, "Mis ofertas" del proveedor no se entera del rechazo
      // hasta el próximo poll manual o resume.
      if (mounted) context.read<OfertasRefreshSignal>().notify();
      widget.onRejected();
    } catch (_) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error al rechazar',
          message: 'No se pudo rechazar la oferta. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _processingReject = false);
    }
  }

  String _formatTimeRemaining(DateTime fechaExpiracion) {
    final difference = fechaExpiracion.difference(DateTime.now());
    if (difference.isNegative) return 'Expirada';
    if (difference.inDays > 0) {
      return '${difference.inDays} ${difference.inDays == 1 ? 'día' : 'días'}';
    }
    if (difference.inHours > 0) {
      return '${difference.inHours} ${difference.inHours == 1 ? 'hora' : 'horas'}';
    }
    return '${difference.inMinutes} min';
  }

  String _formatTiempo(int minutos) {
    if (minutos < 60) return '$minutos min';
    final h = minutos ~/ 60;
    final m = minutos % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}min';
  }

  String _tipoPagoTexto(OfertaOrdenada oferta) {
    return [
      if (oferta.aceptaPagoLocal) 'Pago en el local',
      if (oferta.aceptaTransferencia) 'Transferencia',
    ].join(' o ');
  }

  Widget _bloqueOferta({
    required int numero,
    required String tipoPago,
    required String metodo,
    required bool esRetiro,
    String? tiempo,
    String? distancia,
    String? costo,
    // Sin título "Oferta N" cuando es la única modalidad disponible -- no
    // hace falta numerar algo que no compite con nada más.
    bool mostrarTitulo = true,
    // Esta modalidad es la que hace calificar a la oferta para la pestaña
    // de orden activa (Precio/Rapidez) -- ver cálculo en build().
    bool esGanador = false,
    // "Oferta 1" a la izquierda, "Oferta 2" a la derecha -- cada bloque
    // justificado hacia su lado en vez de centrado.
    CrossAxisAlignment alineacion = CrossAxisAlignment.center,
  }) {
    final textAlign = switch (alineacion) {
      CrossAxisAlignment.start => TextAlign.left,
      CrossAxisAlignment.end => TextAlign.right,
      _ => TextAlign.center,
    };
    final wrapAlignment = switch (alineacion) {
      CrossAxisAlignment.start => WrapAlignment.start,
      CrossAxisAlignment.end => WrapAlignment.end,
      _ => WrapAlignment.center,
    };
    final valorStyle = TextStyle(
      fontFamily: AppTheme.fontFamily,
      color: AppTheme.white,
      fontWeight: FontWeight.w700,
      fontSize: AppTheme.scaleText(context, 12),
    );
    final iconSize = AppTheme.scaleText(context, 14);

    Widget iconoValor(IconData icon, String texto) {
      return Wrap(
        alignment: wrapAlignment,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppTheme.scale(context, AppTheme.spacing4),
        children: [
          Icon(icon, size: iconSize, color: AppTheme.white),
          Text(texto, style: valorStyle),
        ],
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: AppTheme.scale(context, 6)),
      child: Column(
        // stretch (no el lado de `alineacion`): así el texto se justifica
        // contra el borde real del bloque, no contra el ancho de su línea
        // más larga.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mostrarTitulo) ...[
            Text(
              'Oferta $numero',
              textAlign: textAlign,
              style: AppTheme.onDarkLabel.copyWith(
                fontFamily: AppTheme.fontFamily,
                color: AppTheme.white,
                fontWeight: FontWeight.w700,
                fontSize: AppTheme.scaleText(context, 12),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          ],
          if (esGanador) ...[
            Wrap(
              alignment: wrapAlignment,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.scale(context, AppTheme.spacing2),
              children: [
                Icon(
                  LucideIcons.star,
                  size: iconSize,
                  color: AppTheme.secondaryColor,
                ),
                Text(
                  widget.criterioOrden == OrdenOfertas.mejorTiempo
                      ? 'Más rápido'
                      : 'Más barato',
                  style: valorStyle.copyWith(color: AppTheme.secondaryColor),
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          ],
          // Fila 1: tipo de pago.
          iconoValor(LucideIcons.creditCard, tipoPago),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          // Fila 2: método de entrega.
          iconoValor(esRetiro ? LucideIcons.store : LucideIcons.truck, metodo),
          // Fila 3: distancia + tiempo -- misma distancia al local aplica
          // para "veo cuánto tengo que viajar a retirar" igual que para
          // "cuánto falta para que me lo traigan".
          if (distancia != null || tiempo != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
            Wrap(
              alignment: wrapAlignment,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.scale(context, AppTheme.spacing9),
              runSpacing: AppTheme.scale(context, AppTheme.spacing2),
              children: [
                if (distancia != null)
                  iconoValor(LucideIcons.mapPin, distancia),
                if (tiempo != null) iconoValor(LucideIcons.clock, tiempo),
              ],
            ),
          ],
          if (costo != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
            Text(
              'Costo: $costo',
              textAlign: textAlign,
              style: AppTheme.onDarkTitle.copyWith(
                fontFamily: AppTheme.fontFamily,
                color: AppTheme.white,
                fontSize: AppTheme.scaleText(context, 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _payOffer() async {
    // Sin esta guardia, un doble-tap dispara dos veces esta función antes
    // de que la primera termine de abrir el panel (ensureClienteNivelAprobado
    // resuelve casi instantáneo cuando ya está aprobado, así que no alcanza
    // a haber un rebuild entre los dos taps) -- apilando dos paneles
    // "Aceptar oferta" para la misma oferta.
    if (_openingAceptarPanel) return;
    setState(() => _openingAceptarPanel = true);
    try {
      // El panel de aceptar muestra precio y desglose -- si el cliente no
      // tiene Nivel 1 aprobado, ni siquiera debe abrirse (el precio ya está
      // oculto en esta tarjeta, y el backend tampoco se lo manda).
      if (!await ensureClienteNivelAprobado(context)) return;
      if (!mounted) return;

      await showAceptarOfertaPanel(
        context,
        oferta: widget.oferta,
        solicitudId: widget.solicitudId,
        onSuccess: widget.onAccepted,
      );
    } finally {
      if (mounted) setState(() => _openingAceptarPanel = false);
    }
  }

  Future<void> _openChat() async {
    final proveedorId = widget.oferta.proveedor?.id;
    if (proveedorId == null || _loadingChat) return;
    // Chatear con el proveedor antes de aceptar la oferta es la vía más
    // directa para negociar el pedido fuera de la plataforma -- se exige la
    // misma verificación que ya se pide para pagar.
    if (!await ensureClienteNivelAprobado(context)) return;
    if (!mounted) return;
    setState(() => _loadingChat = true);
    try {
      final chatService = context.read<ChatService>();
      final conv = await chatService.getOrCreateConversacion(
        ofertaId: widget.oferta.id,
        proveedorId: proveedorId,
      );
      if (!mounted) return;
      if (conv != null) {
        navigatorKey.currentState!.push(
          MaterialPageRoute(
            builder: (_) => ConversacionScreen(conversacion: conv),
          ),
        );
      } else {
        AppDialog.blocked(
          context,
          title: 'Chat no disponible',
          message: 'No se pudo abrir el chat con este negocio.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de chat',
          message: 'Error al abrir el chat. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingChat = false);
    }
  }

  bool _tieneFotos(OfertaOrdenada oferta) =>
      oferta.imagenesIds.isNotEmpty || oferta.imagenId != null;

  /// Tocar el fondo de la tarjeta abre la evidencia a pantalla completa: el
  /// visor de PDF (con descarga) o el texto completo -- solo cuando la
  /// oferta NO tiene fotos. Con fotos, `ImageCarousel` (dentro de
  /// `_OfertaBg`) maneja su propio tap para ampliar cada una y su propio
  /// swipe entre fotos, así que este detector de tarjeta completa no debe
  /// competir por esos gestos.
  VoidCallback? _heroTapSinFotos(BuildContext context, OfertaOrdenada oferta) {
    if (oferta.tieneProforma) {
      return () => Navigator.pushNamed(
        context,
        AppRoutes.proformaViewer,
        arguments: oferta.id,
      );
    }
    final descripcion = oferta.descripcionEvidencia;
    if (descripcion != null && descripcion.trim().isNotEmpty) {
      return () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DescripcionEvidenciaViewerScreen(texto: descripcion),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final oferta = widget.oferta;
    final providerName =
        oferta.proveedor?.nombreComercial ??
        oferta.proveedor?.razonSocial ??
        'Negocio';
    final distanciaKm = oferta.distanciaConduccionKm;
    final distanciaText = distanciaKm != null
        ? distanciaKm < 1
              ? '${(distanciaKm * 1000).toStringAsFixed(0)} m'
              : '${distanciaKm.toStringAsFixed(1)} km'
        : null;
    final isAceptada = oferta.estaAceptada;
    final ambasModalidades =
        oferta.logistica.retiroTienda != null &&
        oferta.logistica.envioDomicilio != null;
    // Con las dos modalidades a la vista, marca cuál de las dos es la que
    // hace calificar a la oferta para la pestaña de orden activa -- solo
    // tiene sentido para Precio/Rapidez, que sí comparan por modalidad
    // ("Cercanía" compara distancia, que es una sola por oferta, no por
    // modalidad).
    var retiroGana = false;
    var envioGana = false;
    if (ambasModalidades) {
      final retiro = oferta.logistica.retiroTienda!;
      final envio = oferta.logistica.envioDomicilio!;
      if (widget.criterioOrden == OrdenOfertas.mejorPrecio &&
          oferta.precioVisible) {
        retiroGana = retiro.total < envio.total;
        envioGana = envio.total < retiro.total;
      } else if (widget.criterioOrden == OrdenOfertas.mejorTiempo) {
        final tRetiro = retiro.tiempoEstimadoMinutos;
        final tEnvio = envio.tiempoEstimadoMinutos;
        if (tRetiro != null && tEnvio != null && tRetiro > 0 && tEnvio > 0) {
          retiroGana = tRetiro < tEnvio;
          envioGana = tEnvio < tRetiro;
        }
      }
    }

    final tieneFotos = _tieneFotos(oferta);

    final card = Stack(
      fit: StackFit.expand,
      children: [
        _OfertaBg(oferta: oferta, providerName: providerName),
        const IgnorePointer(
          child: DecoratedBox(decoration: AppTheme.fullscreenCardScrim),
        ),
        // Con fotos, el carrusel de `_OfertaBg` ya maneja su propio tap
        // (ampliar) y swipe (cambiar de foto) -- este detector de tarjeta
        // completa solo se agrega cuando NO hay fotos, para no robarle esos
        // gestos al `PageView` de abajo.
        if (!tieneFotos)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _heroTapSinFotos(context, oferta),
            ),
          ),

        Positioned(
          top: AppTheme.scale(context, AppTheme.spacing9),
          left: AppTheme.scale(context, AppTheme.spacing9),
          right: AppTheme.scale(context, AppTheme.spacing9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: const BoxDecoration(
                  // Azul marino ligero -- antes negro sólido, muy plano para
                  // el panel de datos de la oferta.
                  color: AppTheme.summaryCardBackground,
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppTheme.radius12),
                  ),
                ),
                // clipBehavior recorta las esquinas cuadradas de la franja de
                // la flecha con el mismo radio redondeado del bloque.
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTheme.scale(context, AppTheme.spacing9),
                        vertical: AppTheme.scale(context, AppTheme.spacing6),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Fila 1: foto del negocio (izquierda), nombre y
                          // calificación (derecha, en la misma línea). Fila 2:
                          // expiración, bajo el nombre.
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                padding: EdgeInsets.all(
                                  AppTheme.scale(context, 2),
                                ),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.fromBorderSide(
                                    BorderSide(color: AppTheme.white, width: 2),
                                  ),
                                ),
                                child: UserAvatar(
                                  initials: providerName,
                                  imageBytes: _avatarBytes,
                                  radius: AppTheme.scale(context, 16),
                                ),
                              ),
                              SizedBox(
                                width: AppTheme.scale(
                                  context,
                                  AppTheme.spacing9,
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: AppTheme.scale(
                                            context,
                                            120,
                                          ),
                                        ),
                                        child: Text(
                                          providerName,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTheme.caption.copyWith(
                                            fontFamily: AppTheme.fontFamily,
                                            color: AppTheme.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: AppTheme.scaleText(
                                              context,
                                              14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if ((oferta
                                                      .proveedor
                                                      ?.calificacionPromedio !=
                                                  null &&
                                              oferta
                                                      .proveedor!
                                                      .calificacionTotal >
                                                  0) ||
                                          oferta
                                                  .proveedor
                                                  ?.cumplimientoPorcentaje !=
                                              null) ...[
                                        SizedBox(
                                          width: AppTheme.scale(
                                            context,
                                            AppTheme.spacing6,
                                          ),
                                        ),
                                        if (oferta
                                                    .proveedor
                                                    ?.calificacionPromedio !=
                                                null &&
                                            oferta
                                                    .proveedor!
                                                    .calificacionTotal >
                                                0) ...[
                                          Icon(
                                            LucideIcons.star,
                                            size: AppTheme.scale(
                                              context,
                                              AppTheme.icon12,
                                            ),
                                            color: AppTheme.ratingStar,
                                          ),
                                          SizedBox(
                                            width: AppTheme.scale(
                                              context,
                                              AppTheme.spacing2,
                                            ),
                                          ),
                                          Text(
                                            oferta
                                                .proveedor!
                                                .calificacionPromedio!
                                                .toStringAsFixed(1),
                                            style: AppTheme.captionStrong
                                                .copyWith(
                                                  fontFamily:
                                                      AppTheme.fontFamily,
                                                  color: AppTheme.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: AppTheme.scaleText(
                                                    context,
                                                    14,
                                                  ),
                                                ),
                                          ),
                                        ],
                                        if (oferta
                                                .proveedor
                                                ?.cumplimientoPorcentaje !=
                                            null) ...[
                                          SizedBox(
                                            width: AppTheme.scale(
                                              context,
                                              AppTheme.spacing5,
                                            ),
                                          ),
                                          Icon(
                                            LucideIcons.badgeCheck,
                                            size: AppTheme.scale(
                                              context,
                                              AppTheme.icon12,
                                            ),
                                            color: AppTheme.secondaryColor,
                                          ),
                                          SizedBox(
                                            width: AppTheme.scale(
                                              context,
                                              AppTheme.spacing2,
                                            ),
                                          ),
                                          Text(
                                            '${oferta.proveedor!.cumplimientoPorcentaje}%',
                                            style: AppTheme.captionStrong
                                                .copyWith(
                                                  fontFamily:
                                                      AppTheme.fontFamily,
                                                  color: AppTheme.white,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: AppTheme.scaleText(
                                                    context,
                                                    14,
                                                  ),
                                                ),
                                          ),
                                        ],
                                      ],
                                    ],
                                  ),
                                  if (!isAceptada &&
                                      oferta.solicitudFechaExpiracion !=
                                          null) ...[
                                    SizedBox(
                                      height: AppTheme.scale(
                                        context,
                                        AppTheme.spacing4,
                                      ),
                                    ),
                                    LiveTicker(
                                      builder: (_) => Text(
                                        'Expira en: '
                                        '${_formatTimeRemaining(oferta.solicitudFechaExpiracion!)}',
                                        style: AppTheme.captionStrong.copyWith(
                                          fontFamily: AppTheme.fontFamily,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.white,
                                          fontSize: AppTheme.scaleText(
                                            context,
                                            12,
                                          ),
                                        ),
                                        maxLines: 1,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing6),
                          ),

                          // Los bloques van lado a lado -- uno a la izquierda
                          // (retiro) y otro a la derecha (envío), en vez de
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (oferta.logistica.retiroTienda != null)
                                  Expanded(
                                    child: _bloqueOferta(
                                      numero: 1,
                                      alineacion: ambasModalidades
                                          ? CrossAxisAlignment.start
                                          : CrossAxisAlignment.center,
                                      esRetiro: true,
                                      esGanador: retiroGana,
                                      mostrarTitulo:
                                          oferta.logistica.envioDomicilio !=
                                          null,
                                      tipoPago: _tipoPagoTexto(oferta),
                                      // Mismo texto que usa el proveedor en su
                                      // formulario para crear la oferta (ver
                                      // crear_oferta_screen.dart) -- no inventar
                                      // una etiqueta distinta acá.
                                      metodo: 'Retiro en el local',
                                      tiempo:
                                          oferta
                                              .logistica
                                              .retiroTienda!
                                              .tieneEta
                                          ? _formatTiempo(
                                              oferta
                                                  .logistica
                                                  .retiroTienda!
                                                  .tiempoEstimadoMinutos!,
                                            )
                                          : null,
                                      distancia: distanciaText,
                                      costo: oferta.precioVisible
                                          ? '\$${oferta.logistica.retiroTienda!.total.toStringAsFixed(2)}'
                                          : null,
                                    ),
                                  ),
                                // Separador entre los dos bloques -- sin esto, un
                                // renglón corto de "Oferta 1" podía leerse como
                                // pegado al comienzo de "Oferta 2".
                                if (oferta.logistica.retiroTienda != null &&
                                    oferta.logistica.envioDomicilio !=
                                        null) ...[
                                  // Espacio angosto antes de la línea y ancho
                                  // después -- así la línea queda corrida hacia
                                  // la izquierda en vez de centrada, y "Oferta 2"
                                  // no le queda pegada.
                                  Container(
                                    width: 2.5,
                                    margin: EdgeInsets.symmetric(
                                      vertical: AppTheme.scale(
                                        context,
                                        AppTheme.spacing4,
                                      ),
                                    ),
                                    color: AppTheme.white,
                                  ),
                                  SizedBox(width: AppTheme.scale(context, 20)),
                                ],
                                if (oferta.logistica.envioDomicilio != null)
                                  Expanded(
                                    child: _bloqueOferta(
                                      numero:
                                          oferta.logistica.retiroTienda != null
                                          ? 2
                                          : 1,
                                      alineacion: ambasModalidades
                                          ? CrossAxisAlignment.start
                                          : CrossAxisAlignment.center,
                                      esRetiro: false,
                                      esGanador: envioGana,
                                      mostrarTitulo:
                                          oferta.logistica.retiroTienda != null,
                                      tipoPago: _tipoPagoTexto(oferta),
                                      metodo: 'Envío a domicilio',
                                      tiempo:
                                          oferta
                                              .logistica
                                              .envioDomicilio!
                                              .tieneEta
                                          ? _formatTiempo(
                                              oferta
                                                  .logistica
                                                  .envioDomicilio!
                                                  .tiempoEstimadoMinutos!,
                                            )
                                          : null,
                                      distancia: distanciaText,
                                      costo: oferta.precioVisible
                                          ? '\$${oferta.logistica.envioDomicilio!.total.toStringAsFixed(2)}'
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (!oferta.precioVisible) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing4,
                              ),
                            ),
                            Text(
                              'Verifica tu identidad para ver el precio',
                              textAlign: TextAlign.center,
                              style: AppTheme.captionStrong.copyWith(
                                fontFamily: AppTheme.fontFamily,
                                color: AppTheme.white,
                                fontWeight: FontWeight.w700,
                                fontSize: AppTheme.scaleText(context, 12),
                              ),
                            ),
                          ],
                          if (isAceptada || oferta.tieneProforma) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing5,
                              ),
                            ),
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: AppTheme.scale(
                                context,
                                AppTheme.spacing9,
                              ),
                              runSpacing: AppTheme.scale(
                                context,
                                AppTheme.spacing5,
                              ),
                              children: [
                                if (isAceptada) const _EstadoChip(),
                                if (oferta.tieneProforma)
                                  GestureDetector(
                                    onTap: () => Navigator.pushNamed(
                                      context,
                                      AppRoutes.proformaViewer,
                                      arguments: oferta.id,
                                    ),
                                    child: const _Pill(
                                      icon: LucideIcons.fileText,
                                      label: 'Ver proforma',
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          SizedBox(
                            height: AppTheme.scale(context, AppTheme.spacing2),
                          ),

                          // Cuando no hay foto ni PDF, la descripción ya es el
                          // fondo de la tarjeta (ver `_OfertaBg`/`_DescripcionHero`)
                          // -- mostrarla también acá la duplicaba.
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (oferta.detalles.isNotEmpty) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    child: GestureDetector(
                      onTap: () => showDesgloseOfertaSheet(
                        context,
                        ofertaId: oferta.id,
                        detallesPrecargados: oferta.detalles,
                        costoEnvioPrecargado:
                            oferta.logistica.envioDomicilio?.recargo,
                      ),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppTheme.scale(
                            context,
                            AppTheme.spacing8,
                          ),
                          vertical: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(AppTheme.radius6),
                          border: Border.all(
                            color: AppTheme.white.withValues(alpha: 0.6),
                          ),
                        ),
                        child: const _Pill(
                          icon: LucideIcons.receipt,
                          label: 'Ver desglose',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          left: AppTheme.scale(context, AppTheme.spacing9),
          right: AppTheme.scale(context, AppTheme.spacing9),
          bottom: AppTheme.scale(context, AppTheme.spacing24),
          child: Center(
            child: IgIconsPill(
              color: AppTheme.surfaceSubtle,
              children: _buildActionIcons(
                context,
                oferta,
                isAceptada,
                providerName,
              ),
            ),
          ),
        ),
      ],
    );

    return card;
  }

  List<Widget> _buildActionIcons(
    BuildContext context,
    OfertaOrdenada oferta,
    bool isAceptada,
    String providerName,
  ) {
    final iconSize = AppTheme.scale(context, AppTheme.icon20);
    final icons = <Widget>[
      if (!isAceptada)
        IgIconButton(
          icon: LucideIcons.x,
          label: 'Rechazar',
          color: AppTheme.black,
          size: iconSize * AppTheme.iconXCompensation,
          onTap: _processingReject ? null : _rejectOffer,
        ),
      _loadingChat
          ? _LoadingIconSlot(size: iconSize)
          : IgIconButton(
              icon: LucideIcons.messageCircle,
              label: 'Mensaje',
              color: AppTheme.black,
              size: iconSize,
              onTap: _openChat,
            ),
      if (oferta.proveedor?.usuarioId != null)
        SessionService().clienteNivelAprobado
            ? CallIconButton(
                proveedorUsuarioId: oferta.proveedor!.usuarioId,
                proveedorName: providerName,
                flat: true,
                color: AppTheme.black,
                label: 'Llamar',
                size: iconSize,
                ensureConversacion: () async {
                  final proveedorId = oferta.proveedor?.id;
                  if (proveedorId == null) return null;
                  final chatService = context.read<ChatService>();
                  final conv = await chatService.getOrCreateConversacion(
                    ofertaId: oferta.id,
                    proveedorId: proveedorId,
                  );
                  return conv?.id;
                },
              )
            // Igual que el chat: llamar antes de aceptar la oferta también
            // permite negociar el pedido fuera de la plataforma sin
            // verificación. El tap solo dispara el aviso de completar N1.
            : IgIconButton(
                icon: LucideIcons.video,
                label: 'Llamar',
                color: AppTheme.black,
                size: iconSize,
                onTap: () => ensureClienteNivelAprobado(context),
              ),
      if (!isAceptada)
        IgIconButton(
          icon: LucideIcons.banknote,
          label: 'Aceptar',
          color: AppTheme.black,
          size: iconSize,
          onTap: (_processingReject || _openingAceptarPanel) ? null : _payOffer,
        ),
    ];

    return icons;
  }
}

// ── Fondo: carrusel de fotos de la oferta, su proforma en PDF, su texto de
// evidencia, o degradado con inicial como último recurso ──────────────────

class _OfertaBg extends StatefulWidget {
  final OfertaOrdenada oferta;
  final String providerName;

  const _OfertaBg({required this.oferta, required this.providerName});

  @override
  State<_OfertaBg> createState() => _OfertaBgState();
}

class _OfertaBgState extends State<_OfertaBg> {
  late final Future<String>? _pdfPathFuture;
  final _service = OfertaService();

  /// Todas las fotos, en orden -- `imagenesIds` es la lista completa;
  /// `imagenId` (la portada) es el único campo que traían las ofertas de
  /// antes de la multi-imagen, así que se cae a él si la lista viene vacía.
  List<String> get _fotos {
    final oferta = widget.oferta;
    if (oferta.imagenesIds.isNotEmpty) return oferta.imagenesIds;
    return oferta.imagenId != null ? [oferta.imagenId!] : const [];
  }

  bool get _mostrarPdf => _fotos.isEmpty && widget.oferta.tieneProforma;

  @override
  void initState() {
    super.initState();
    _pdfPathFuture = _mostrarPdf ? _loadPdf() : null;
  }

  Future<String> _loadPdf() async {
    final bytes = await _service.getOfferProformaBytes(widget.oferta.id);
    final dir = await Directory.systemTemp.createTemp('proforma_bg_');
    final file = File('${dir.path}/proforma_${widget.oferta.id}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fotos = _fotos;
    if (fotos.isNotEmpty) {
      // `ImageCarousel` maneja su propio tap (ampliar) y swipe (cambiar de
      // foto) -- por eso la tarjeta solo agrega su GestureDetector de
      // tarjeta completa cuando NO hay fotos (ver `_tieneFotos` en
      // `OfertaPendienteCard`).
      return ImageCarousel(
        imagenIds: fotos,
        fetch: _service.getOfferImageBytes,
        bottomInset: 70,
      );
    }

    if (_mostrarPdf) {
      return FutureBuilder<String>(
        future: _pdfPathFuture,
        builder: (_, snapshot) {
          if (!snapshot.hasData) return _fallback(context);
          // Solo vista previa -- sin gestos propios para que el tap de la
          // tarjeta (manejado más arriba en el Stack) siga funcionando
          // encima de esta vista nativa.
          return IgnorePointer(
            child: PDFView(
              filePath: snapshot.data!,
              enableSwipe: false,
              swipeHorizontal: false,
              autoSpacing: false,
              pageFling: false,
              fitPolicy: FitPolicy.BOTH,
            ),
          );
        },
      );
    }

    final descripcion = widget.oferta.descripcionEvidencia;
    if (descripcion != null && descripcion.trim().isNotEmpty) {
      return _DescripcionHero(texto: descripcion);
    }

    return _fallback(context);
  }

  Widget _fallback(BuildContext context) {
    final initial = widget.providerName.isNotEmpty
        ? widget.providerName[0].toUpperCase()
        : 'P';
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.primaryColor, AppTheme.primaryColor],
        ),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: AppTheme.icon64,
            fontWeight: FontWeight.w900,
            color: AppTheme.white.withValues(alpha: 0.20),
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ),
    );
  }
}

// ── Fondo de texto: oferta hecha solo con descripción (sin foto ni PDF) ───────

class _DescripcionHero extends StatelessWidget {
  final String texto;

  const _DescripcionHero({required this.texto});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.black,
      alignment: Alignment.center,
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
      child: SingleChildScrollView(
        child: Text(
          texto,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppTheme.white,
            fontWeight: FontWeight.w800,
            fontSize: AppTheme.scaleText(context, 20),
            height: 1.4,
          ),
        ),
      ),
    );
  }
}

// ── Slot de carga para el ícono "Mensaje" mientras abre el chat ───────────────

class _LoadingIconSlot extends StatelessWidget {
  final double size;

  const _LoadingIconSlot({required this.size});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing5)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: const CircularProgressIndicator(
              strokeWidth: 2,
              color: AppTheme.black,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Text(
            'Mensaje',
            style: TextStyle(
              color: AppTheme.black,
              fontSize: AppTheme.scaleText(context, 12),
              fontWeight: FontWeight.w700,
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Chip de estado ────────────────────────────────────────────────────────────
//
// Solo se muestra cuando la oferta ya fue aceptada — es la única transición
// de estado que vale la pena señalar en esta pantalla (todo lo demás está
// "Activa" por definición, así que mostrarlo ahí no aportaba nada).

class _EstadoChip extends StatelessWidget {
  const _EstadoChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing9),
        vertical: AppTheme.scale(context, AppTheme.spacing5),
      ),
      decoration: BoxDecoration(
        color: AppTheme.successColor.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        border: Border.all(
          color: AppTheme.white.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Text(
        'Aceptada',
        style: AppTheme.captionStrong.copyWith(
          color: AppTheme.white,
          fontWeight: FontWeight.w700,
          fontFamily: AppTheme.fontFamily,
        ),
      ),
    );
  }
}

// ── Pill de ícono + etiqueta ───────────────────────────────────────────────

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _Pill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    const color = AppTheme.white;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppTheme.icon14, color: color),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing2)),
        Text(
          label,
          style: AppTheme.onDarkLabel.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            fontFamily: AppTheme.fontFamily,
          ),
        ),
      ],
    );
  }
}
