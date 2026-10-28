import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/navigator_key.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/widgets/provider/motivo_anulacion_sheet.dart';
import 'package:tienda_bolsillo/controllers/entrega_detalle_controller.dart';
import 'package:tienda_bolsillo/models/chat_model.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/calificacion_screen.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/editar_transaccion_sheet.dart';
import 'package:tienda_bolsillo/utils/cliente_nivel_gate.dart';
import 'package:tienda_bolsillo/utils/delivery_status_flow.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/widgets/calls/call_icon_button.dart';
import 'package:tienda_bolsillo/service/inicializar_app_notificaciones.dart';
import 'package:tienda_bolsillo/service/nav_badge_signal.dart';
import 'package:tienda_bolsillo/service/shell_navigation_signal.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_bottom_bar.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_comprobante_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_destino_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_estado_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_expandable_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_gestion_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_header.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/entrega_detalle_resumen_section.dart';
import 'package:tienda_bolsillo/widgets/entrega_detalle/motivo_sheet.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class EntregaDetalleScreen extends StatefulWidget {
  final int transaccionId;
  final EntregaDetalleSeed? seed;

  EntregaDetalleScreen({super.key, required this.transaccionId, this.seed})
    : assert(
        seed == null || seed.transaccionId == transaccionId,
        'El seed debe corresponder a la misma transacción.',
      );

  @override
  State<EntregaDetalleScreen> createState() => _EntregaDetalleScreenState();
}

class _EntregaDetalleScreenState extends State<EntregaDetalleScreen> {
  late final EntregaDetalleController _controller;
  EntregasRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _controller = EntregaDetalleController(
      transaccionId: widget.transaccionId,
      seed: widget.seed,
    );
    _controller.addListener(_onControllerChanged);
    _loadAndClearBadge();
    _refreshSignal = context.read<EntregasRefreshSignal>();
    _refreshSignal!.addListener(_onEntregaEvent);
  }

  /// Refresca la transacción ante un evento push de entrega -- sin esto,
  /// la barra de progreso quedaba estática hasta un pull-to-refresh manual.
  void _onEntregaEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _controller.refresh();
    });
  }

  /// Carga la transacción y limpia el badge de la tab "Entrega" recordando
  /// su estado real -- la reconciliación solo lo vuelve a marcar si cambia.
  Future<void> _loadAndClearBadge() async {
    await _controller.load();
    if (!mounted) return;
    final tx = _controller.transaccion;
    if (tx == null) return;
    context.read<NavBadgeSignal>().clearEntrega(
      widget.transaccionId,
      currentState:
          '${tx.estado.value}|${tx.entrega?.status.toDatabaseValue ?? ''}',
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _refreshSignal?.removeListener(_onEntregaEvent);
    _refreshDebounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_controller.shouldNavigateToRating) {
      _controller.consumedRatingNavigation();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showCompletionSheet();
      });
    }
  }

  Future<void> _refresh() async {
    final success = await _controller.refresh();
    if (!success && mounted && _controller.errorMessage != null) {
      _showResultDialog(
        _controller.errorMessage ?? 'No se pudo actualizar la entrega.',
        isError: true,
      );
    }
  }

  Future<void> _handleQuickAction(DeliveryStatus target) async {
    if (_controller.processingAction) return;
    final deliveryType = _controller.transaccion?.entrega?.deliveryType;

    final confirmed = await AppDialog.confirm(
      context,
      title: DeliveryStatusFlow.quickActionLabel(target),
      message: deliveryType != null
          ? '¿Confirmas que el pedido pasa a "${DeliveryStatusFlow.statusLabel(target, deliveryType)}"?'
          : '¿Confirmas este cambio de estado?',
      confirmLabel: 'Confirmar',
      cancelLabel: 'Cancelar',
    );
    if (confirmed != true || !mounted) return;

    final success = await _controller.actualizarEntregaEstado(target);
    if (!mounted) return;

    if (success) {
      context.read<EntregasRefreshSignal>().notify();
      if (target == DeliveryStatus.completed) {
        _showCompletionSheet();
      } else if (target == DeliveryStatus.inTransit) {
        // "Despachar pedido": ya no hay nada más que gestionar hasta que el
        // cliente confirme -- de vuelta a la lista en vez del detalle.
        final tabSignal = context.read<ShellNavigationSignal>();
        Navigator.of(context).pop();
        tabSignal.go(ShellAudience.proveedor, ProviderTab.entregas);
      } else {
        _showResultDialog(
          'Estado actualizado a "${_controller.transaccion?.entrega?.status.label ?? target.label}".',
          isSuccess: true,
        );
      }
      return;
    }

    _showResultDialog(
      _controller.errorMessage ?? 'No se pudo actualizar la entrega.',
      isError: true,
    );
  }

  Future<void> _confirmEntrega() async {
    if (_controller.processingAction) return;

    final confirmed = await AppDialog.confirm(
      context,
      title: '¿Recibiste tu pedido?',
      message: '"${_controller.titulo}"',
      confirmLabel: 'Sí',
      cancelLabel: 'Aún no',
      icon: LucideIcons.checkCircle,
      confirmColor: AppTheme.successColor,
    );

    if (!confirmed) {
      // "Aún no" abre el chat para que el cliente le pregunte al proveedor
      // el motivo de la demora, en vez de simplemente cerrar el diálogo.
      await _abrirChat();
      return;
    }

    if (!mounted) return;
    if (!await ensureClienteNivelAprobado(context)) return;
    if (!mounted) return;

    final success = await _controller.confirmarEntrega();
    if (!mounted) return;

    if (success) {
      context.read<EntregasRefreshSignal>().notify();
      _showCompletionSheet();
      return;
    }

    _showResultDialog(
      _controller.errorMessage ?? 'No se pudo confirmar la entrega.',
      isError: true,
    );
  }

  Future<void> _handleValidarComprobante() async {
    // Pago en el local: es una reserva, no hay transferencia que validar —
    // el diálogo debe hablar de confirmar el retiro, no de "validar".
    final esLocal = _controller.transaccion?.esPagoLocal ?? false;
    final confirmed = await AppDialog.confirm(
      context,
      title: esLocal ? 'Confirmar retiro en el local' : 'Validar Transacción',
      message: esLocal
          ? '¿Confirmas que el cliente va a retirar el producto y pagar en '
                'el local?'
          : '¿Confirmas que la transferencia bancaria es válida?',
      confirmLabel: esLocal ? 'Confirmar' : 'Validar',
      confirmColor: AppTheme.successColor,
      icon: esLocal ? LucideIcons.store : LucideIcons.checkCircle,
    );
    if (confirmed != true) return;

    final success = await _controller.validarComprobante();
    if (!mounted) return;

    if (success) {
      context.read<PagosRefreshSignal>().notify();
      // Validar crea la Entrega en ese mismo instante -- sin esto el badge
      // "Entrega" del bottom nav no subía hasta el poll de 2 min.
      context.read<EntregasRefreshSignal>().notify();
      _showResultDialog(
        esLocal
            ? 'El retiro fue confirmado exitosamente.'
            : 'El pago ha sido validado exitosamente.',
        isSuccess: true,
      );
    } else {
      _showResultDialog(
        _controller.errorMessage ??
            'No se pudo validar la transacción en este momento.',
        isError: true,
      );
    }
  }

  Future<void> _handleAnularComprobante() async {
    final esLocal = _controller.transaccion?.esPagoLocal ?? false;
    final result = await AppDialog.threeActions(
      context,
      title: esLocal ? '¿Cancelamos esta reserva?' : '¿Anulamos este pago?',
      message: esLocal
          ? 'Ojo: esta acción es definitiva, una vez cancelada no hay '
                'vuelta atrás.\n\nSi algo cambió, muchas veces es más fácil '
                'contarle al cliente por chat qué pasó, en vez de cancelar '
                'de una.'
          : 'Ojo: esta acción es definitiva, una vez anulado no hay vuelta '
                'atrás.\n\nSi algo no cuadra en el comprobante, muchas veces es '
                'más fácil contarle al cliente por chat qué está mal para que '
                'suba uno nuevo, en vez de anular de una.',
      primaryLabel: esLocal ? 'Cancelar reserva' : 'Anular pago',
      primaryColor: AppTheme.errorColor,
      secondaryLabel: 'Hablar con el cliente',
    );

    if (result == ThreeWayDialogResult.secondary) {
      await _abrirChat();
      return;
    }
    if (result != ThreeWayDialogResult.primary || !mounted) return;

    // El pago en el local no tiene comprobante: ahí se cancela la reserva.
    MotivoAnulacionResult? motivo;
    if (!esLocal) {
      motivo = await showMotivoAnulacionSheet(context);
      if (motivo == null || !mounted) return;
    }

    final success = await _controller.anularComprobante(
      motivo: (motivo?.motivo ?? MotivoAnulacion.otro).value,
      nota: motivo?.nota ?? (esLocal ? 'El negocio canceló la reserva.' : null),
    );
    if (!mounted) return;

    if (success) {
      context.read<PagosRefreshSignal>().notify();
      _showResultDialog(
        esLocal ? 'La reserva fue cancelada.' : 'El pago fue anulado.',
        isSuccess: true,
      );
    } else {
      _showResultDialog(
        _controller.errorMessage ??
            'No se pudo anular la transacción en este momento.',
        isError: true,
      );
    }
  }

  Future<void> _handleReenviarComprobante() async {
    final tx = _controller.transaccion;
    if (tx == null) return;

    final updated = await EditarTransaccionSheet.show(
      context,
      transaccion: tx,
      isAnulada: true,
    );
    if (updated == true && mounted) {
      await _controller.refresh();
    }
  }

  Future<void> _abrirChat() async {
    final tx = _controller.transaccion;
    final ofertaId = tx?.ordenId;
    if (ofertaId == null) {
      _showResultDialog('No se pudo obtener la información de la oferta.');
      return;
    }

    final conv = await _controller.runChatAction<ConversacionModel>(() async {
      final chatService = context.read<ChatService>();
      if (_controller.isProveedor) {
        return chatService.getConversacionByOfertaId(ofertaId);
      }

      return chatService.getOrCreateConversacion(
        ofertaId: ofertaId,
        proveedorId: tx!.proveedorId,
      );
    });

    if (!mounted) return;
    if (conv != null) {
      navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => ConversacionScreen(conversacion: conv),
        ),
      );
      return;
    }

    _showResultDialog('No se pudo abrir el chat. Intenta de nuevo.');
  }

  void _showCompletionSheet() {
    if (!mounted) return;
    final isProveedor = _controller.isProveedor;
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppBottomSheet(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing24),
            0,
            AppTheme.scale(context, AppTheme.spacing24),
            AppTheme.scale(context, AppTheme.spacing24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: AppTheme.scale(
                  context,
                  AppTheme.dialogLargeIconCircleSize,
                ),
                height: AppTheme.scale(
                  context,
                  AppTheme.dialogLargeIconCircleSize,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.successColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.checkCircle,
                  size: AppTheme.icon40,
                  color: AppTheme.successColor,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
              Text(
                'Pedido completado',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 20),
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              Text(
                isProveedor
                    ? 'El ciclo del pedido ha cerrado exitosamente.'
                    : 'Tu pedido fue recibido. Cuéntanos tu experiencia.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.overlayStrong,
                  height: 1.4,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              // Info: contraparte + título del pedido
              Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing12),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppTheme.radius10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.user,
                          size: AppTheme.icon15,
                          color: AppTheme.textSecondary,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        Text(
                          '${_controller.counterpartLabel}:',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 13),
                            color: AppTheme.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    Text(
                      _controller.counterpartName,
                      style: AppTheme.labelSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.shoppingBag,
                          size: AppTheme.icon15,
                          color: AppTheme.textSecondary,
                        ),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        Expanded(
                          child: Text(
                            _controller.titulo,
                            style: AppTheme.bodySmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textSecondary,
                        side: const BorderSide(color: AppTheme.border),
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.borderRadiusLarge,
                          ),
                        ),
                        textStyle: TextStyle(
                          fontSize: AppTheme.scaleText(context, 15),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Después'),
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
                  Expanded(
                    child: CustomButton(
                      text: 'Calificar ahora',
                      onPressed: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CalificacionScreen(
                              transaccionId: widget.transaccionId,
                              tituloSolicitud: _controller.titulo,
                              nombreContraparte: _controller.counterpartName,
                              montoTotal: _controller.transaccion?.montoTotal,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _showMotivoSheet({
    required String title,
    required String message,
    required String actionLabel,
    required Color actionColor,
    String? warning,
    String campoLabel = 'Motivo (opcional)',
    IconData campoIcono = LucideIcons.notebookPen,
    int maxLines = 3,
    TextInputType? keyboardType,
    int? maxLength,
    String? secondaryLabel,
  }) {
    return showMotivoSheet(
      context,
      title: title,
      message: message,
      actionLabel: actionLabel,
      actionColor: actionColor,
      warning: warning,
      campoLabel: campoLabel,
      campoIcono: campoIcono,
      maxLines: maxLines,
      keyboardType: keyboardType,
      maxLength: maxLength,
      secondaryLabel: secondaryLabel,
    );
  }

  /// El código es la prueba que el cliente le muestra al proveedor al
  /// recibir: va pegado a la imagen del comprobante.
  Widget? _buildCodigoParaCliente() {
    final codigo = _controller.codigoParaMostrar;
    if (codigo == null || codigo.isEmpty) return null;

    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radius12),
        border: Border.all(
          color: AppTheme.primaryColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Icon(
            LucideIcons.qrCode,
            size: AppTheme.scale(context, AppTheme.icon36),
            color: AppTheme.primaryColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing9)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tu código de entrega', style: AppTheme.labelSmall),
                Text(
                  codigo,
                  style: AppTheme.titleSmall.copyWith(
                    color: AppTheme.primaryColor,
                    letterSpacing: 3,
                  ),
                ),
                Text(
                  'Muéstraselo a quien te entregue el pedido',
                  style: AppTheme.captionStrong.copyWith(
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// El proveedor cierra la entrega con el código del cliente — pegado a la
  /// imagen del comprobante en vez de escondido en una sección aparte.
  Widget? _buildRegistrarEntregaButton() {
    if (!_controller.canProviderRegister) return null;
    return CustomButton(
      text: 'Validar',
      onPressed: _handleRegistrarEntrega,
      isLoading: _controller.processingAction,
      variant: ButtonVariant.green,
      height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
    );
  }

  Widget? _buildBottomBar() {
    if (_controller.canClientWithdrawDispute) {
      return CustomButton(
        text: 'Ya se resolvió, retirar mi reclamo',
        onPressed: _handleRetirarDisputa,
        isLoading: _controller.processingAction,
        // secondary (fondo rosa clarito + texto gris, sin borde ni sombra)
        // se leía como un aviso, no como un botón tocable -- primary da el
        // contraste que le faltaba.
        variant: ButtonVariant.primary,
        height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
      );
    }

    final isCompleted =
        _controller.transaccion?.entrega?.status == DeliveryStatus.completed;
    if (!EntregaDetalleBottomBar.shouldShow(
      visible: _controller.canClientConfirm,
      isCompleted: isCompleted,
      hasRated: _controller.hasRated,
    )) {
      return null;
    }

    return EntregaDetalleBottomBar(
      processingAction: _controller.processingAction,
      onConfirm: _confirmEntrega,
      isCompleted: isCompleted,
      onDispute: _controller.canClientDispute ? _handleAbrirDisputa : null,
      onRate: () {
        Navigator.pushNamed(
          context,
          AppRoutes.calificacion,
          arguments: widget.transaccionId,
        );
      },
    );
  }

  Future<void> _handleRegistrarEntrega() async {
    final codigo = await _showMotivoSheet(
      title: 'Registrar la entrega',
      message:
          'Pídele al cliente el código que aparece en su app y escríbelo aquí. '
          'Con el código, el pedido se cerrará automáticamente si el cliente '
          'no reporta un problema.',
      actionLabel: 'Confirmar entrega',
      actionColor: AppTheme.secondaryColor,
      campoLabel: 'Código del cliente',
      campoIcono: LucideIcons.qrCode,
      maxLines: 1,
      keyboardType: TextInputType.number,
      maxLength: 6,
      secondaryLabel: 'No pude obtener el código',
    );

    if (!mounted) return;

    if (codigo == null) {
      // Eligió la ruta sin código: queda como declaración suya y el pedido no
      // se cerrará solo, así que se le pide explicar qué pasó.
      await _handleRegistrarSinCodigo();
      return;
    }
    if (codigo.isEmpty) return;

    final ok = await _controller.registrarEntrega(codigo: codigo);
    if (!mounted) return;
    _showResultDialog(
      ok
          ? 'Entrega registrada. El pedido se cerrará automáticamente si el '
                'cliente no reporta un problema.'
          : _controller.errorMessage ?? 'No se pudo registrar la entrega.',
      isSuccess: ok,
      isError: !ok,
    );
  }

  Future<void> _handleRegistrarSinCodigo() async {
    final motivo = await _showMotivoSheet(
      title: 'Entrega sin código',
      message:
          'Cuéntanos por qué no pudiste obtener el código. El pedido quedará '
          'entregado, pero no se cerrará solo: hará falta que el cliente lo '
          'confirme.',
      actionLabel: 'Registrar sin código',
      actionColor: AppTheme.warningColor,
      campoLabel: 'Qué pasó',
    );
    if (motivo == null || !mounted) return;
    if (motivo.isEmpty) {
      _showResultDialog(
        'Necesitamos que expliques por qué no pudiste obtener el código.',
        isError: true,
      );
      return;
    }

    final ok = await _controller.registrarEntrega(observaciones: motivo);
    if (!mounted) return;
    _showResultDialog(
      ok
          ? 'Entrega registrada. Le avisamos al cliente para que la confirme.'
          : _controller.errorMessage ?? 'No se pudo registrar la entrega.',
      isSuccess: ok,
      isError: !ok,
    );
  }

  Future<void> _handleRetirarDisputa() async {
    final confirmado = await AppDialog.warn(
      context,
      title: '¿Retirar tu reclamo?',
      message:
          'El pedido volverá a su curso normal y se cerrará automáticamente '
          'si no reportas otro problema. Aún podrás volver a reclamar '
          'mientras esa opción siga disponible.',
      confirmLabel: 'Retirar reclamo',
      cancelLabel: 'Mantenerlo',
    );
    if (!confirmado || !mounted) return;

    final ok = await _controller.retirarDisputa();
    if (!mounted) return;
    _showResultDialog(
      ok
          ? 'Retiramos tu reclamo.'
          : _controller.errorMessage ?? 'No se pudo retirar el reclamo.',
      isSuccess: ok,
      isError: !ok,
    );
  }

  Future<void> _handleAbrirDisputa() async {
    final motivo = await _showMotivoSheet(
      title: 'Reportar un problema',
      message:
          'Cuéntanos qué pasó con tu pedido. Mientras revisamos tu reclamo, el '
          'pedido no se cerrará.',
      actionLabel: 'Enviar reclamo',
      actionColor: AppTheme.errorColor,
      campoLabel: 'Qué pasó',
    );
    if (motivo == null || !mounted) return;
    if (motivo.isEmpty) {
      _showResultDialog('Cuéntanos qué pasó con tu pedido.', isError: true);
      return;
    }

    final ok = await _controller.abrirDisputa(motivo);
    if (!mounted) return;
    _showResultDialog(
      ok
          ? 'Enviamos tu reclamo. El negocio ya fue notificado.'
          : _controller.errorMessage ?? 'No se pudo enviar el reclamo.',
      isSuccess: ok,
      isError: !ok,
    );
  }

  Future<void> _handleReportarIncidencia() async {
    final motivo = await _showMotivoSheet(
      title: 'Reportar incidencia',
      message:
          'Cuéntale al cliente qué está pasando con su pedido. Podrás '
          'retomarlo después.',
      actionLabel: 'Reportar incidencia',
      actionColor: AppTheme.warningColor,
    );
    if (motivo == null || !mounted) return;

    final success = await _controller.actualizarEntregaEstado(
      DeliveryStatus.incident,
      observaciones: motivo.isEmpty ? null : motivo,
    );
    if (!mounted) return;

    if (success) {
      context.read<EntregasRefreshSignal>().notify();
      _showResultDialog('Incidencia reportada.', isSuccess: true);
    } else {
      _showResultDialog(
        _controller.errorMessage ?? 'No se pudo reportar la incidencia.',
        isError: true,
      );
    }
  }

  Future<void> _handleCancelarEntrega() async {
    final motivo = await _showMotivoSheet(
      title: 'Cancelar entrega',
      message: 'El pedido quedará marcado como cancelado.',
      actionLabel: 'Cancelar entrega',
      actionColor: AppTheme.errorColor,
      warning: 'Esta acción no se puede deshacer.',
    );
    if (motivo == null || !mounted) return;

    final success = await _controller.actualizarEntregaEstado(
      DeliveryStatus.cancelled,
      observaciones: motivo.isEmpty ? null : motivo,
    );
    if (!mounted) return;

    if (success) {
      context.read<EntregasRefreshSignal>().notify();
      _showResultDialog('La entrega fue cancelada.', isSuccess: true);
    } else {
      _showResultDialog(
        _controller.errorMessage ?? 'No se pudo cancelar la entrega.',
        isError: true,
      );
    }
  }

  void _showResultDialog(
    String message, {
    bool isError = false,
    bool isSuccess = false,
  }) {
    if (!mounted) return;
    if (isError) {
      AppDialog.blocked(context, title: 'Algo salió mal', message: message);
    } else if (isSuccess) {
      AppDialog.success(context, title: 'Éxito', message: message);
    } else {
      AppDialog.warn(context, title: 'Atención', message: message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => AppScaffold(
        title: 'Detalle de entrega',
        backgroundColor: AppTheme.surfaceSubtle,
        body: _buildBody(),
        primaryAction: _buildBottomBar(),
      ),
    );
  }

  Widget _buildBody() {
    if (_controller.initialLoading) {
      return _buildLoadingState();
    }

    if (_controller.errorMessage != null && _controller.transaccion == null) {
      return _buildErrorState(_controller.errorMessage!);
    }

    final tx = _controller.transaccion;
    if (tx == null) {
      return Center(
        child: Text(
          'No se pudo cargar la información de este pago.',
          style: AppTheme.bodyMedium,
        ),
      );
    }

    final entrega = tx.entrega;
    if (entrega == null) {
      // Todavía no existe logística de entrega (pagos recién creados). El
      // comprobante no depende de eso, así que igual se muestra.
      return _buildSinEntregaBody(tx);
    }

    final header = EntregaDetalleHeader(
      counterpartName: _controller.counterpartName,
      avatarBytes: _controller.counterpartAvatarBytes,
      loadingChat: _controller.loadingChat,
      onChatTap: _abrirChat,
      callWidget: _controller.isProveedor
          ? null
          : _CallButtonWrapper(controller: _controller),
    );

    final estadoSection = EntregaDetalleExpandableSection(
      icon: LucideIcons.circleCheckBig,
      label: 'Estado del envío',
      initiallyExpanded: _controller.isCliente,
      child: EntregaDetalleEstadoSection(transaccion: tx, entrega: entrega),
    );

    final comprobanteSection = EntregaDetalleExpandableSection(
      icon: tx.esPagoLocal ? LucideIcons.store : LucideIcons.receipt,
      label: tx.esPagoLocal ? 'Método de entrega' : 'Comprobante de pago',
      initiallyExpanded: true,
      child: EntregaDetalleComprobanteSection(
        comprobanteBytes: _controller.comprobanteImageBytes,
        ofertaImagenIds: _controller.ofertaImagenIds,
        fetchOfertaImagen: _controller.fetchOfertaImageBytes,
        proformaPdfPath: _controller.proformaPdfPath,
        ofertaId: _controller.oferta?.id,
        descripcionEvidencia: _controller.oferta?.descripcionEvidencia,
        loading: _controller.loadingComprobanteImage,
        esPagoLocal: tx.esPagoLocal,
        esRetiroLocal: entrega.deliveryType == DeliveryType.store,
        canValidar: _controller.canValidarComprobante,
        canReenviar:
            _controller.isCliente &&
            _controller.transaccion?.estado == EstadoTransaccion.anulada,
        processingAction: _controller.processingAction,
        onValidar: _handleValidarComprobante,
        onAnular: _handleAnularComprobante,
        onReenviar: _handleReenviarComprobante,
        afterImage: _controller.isProveedor
            ? _buildRegistrarEntregaButton()
            : (_controller.canClientConfirm ? _buildCodigoParaCliente() : null),
      ),
    );

    final destinoSection = entrega.deliveryAddress != null
        ? EntregaDetalleExpandableSection(
            icon: LucideIcons.mapPin,
            label: 'Destino',
            initiallyExpanded: false,
            child: EntregaDetalleDestinoSection(
              address: entrega.deliveryAddress!,
            ),
          )
        : null;

    final direccionNegocioSection = _buildDireccionNegocioSection(tx);

    return RefreshIndicator(
      color: AppTheme.primaryColor,
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          header,
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          comprobanteSection,
          if (_controller.isProveedor) ...[
            // Proveedor: la acción de gestión va primero y expandida, luego
            // el resumen -- necesita un recordatorio rápido de cada pedido.
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            EntregaDetalleExpandableSection(
              icon: LucideIcons.package,
              label: 'Gestión de pedido',
              initiallyExpanded: true,
              child: EntregaDetalleGestionSection(
                entrega: entrega,
                processingAction: _controller.processingAction,
                onQuickAction: _handleQuickAction,
                onReportarIncidencia: _handleReportarIncidencia,
                onCancelarEntrega: _handleCancelarEntrega,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            EntregaDetalleExpandableSection(
              icon: LucideIcons.receiptText,
              label: 'Resumen del pedido',
              initiallyExpanded: true,
              child: EntregaDetalleResumenSection(oferta: _controller.oferta),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            estadoSection,
            if (destinoSection != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              destinoSection,
            ],
          ] else ...[
            // Cliente: estado del envío primero, luego resumen, luego destino.
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            estadoSection,
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            EntregaDetalleExpandableSection(
              icon: LucideIcons.receiptText,
              label: 'Resumen del pedido',
              initiallyExpanded: false,
              child: EntregaDetalleResumenSection(oferta: _controller.oferta),
            ),
            if (destinoSection != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              destinoSection,
            ],
            if (direccionNegocioSection != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
              direccionNegocioSection,
            ],
          ],

          SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
        ],
      ),
    );
  }

  Widget? _buildDireccionNegocioSection(TransaccionResponse tx) {
    if (_controller.isProveedor) return null;
    final local = tx.local;
    if (local == null || local.direccionResumida == null) return null;

    return EntregaDetalleExpandableSection(
      icon: LucideIcons.store,
      label: 'Dirección del negocio',
      initiallyExpanded: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: AddressRow(
          icon: LucideIcons.mapPin,
          label: local.nombreLocal ?? 'Local del negocio',
          value: local.direccionResumida!,
        ),
      ),
    );
  }

  Widget _buildSinEntregaBody(TransaccionResponse tx) {
    final comprobanteSection = EntregaDetalleExpandableSection(
      icon: tx.esPagoLocal ? LucideIcons.store : LucideIcons.receipt,
      label: tx.esPagoLocal ? 'Método de entrega' : 'Comprobante de pago',
      initiallyExpanded: true,
      child: EntregaDetalleComprobanteSection(
        comprobanteBytes: _controller.comprobanteImageBytes,
        ofertaImagenIds: _controller.ofertaImagenIds,
        fetchOfertaImagen: _controller.fetchOfertaImageBytes,
        proformaPdfPath: _controller.proformaPdfPath,
        ofertaId: _controller.oferta?.id,
        descripcionEvidencia: _controller.oferta?.descripcionEvidencia,
        loading: _controller.loadingComprobanteImage,
        esPagoLocal: tx.esPagoLocal,
        canValidar: _controller.canValidarComprobante,
        canReenviar:
            _controller.isCliente && tx.estado == EstadoTransaccion.anulada,
        processingAction: _controller.processingAction,
        onValidar: _handleValidarComprobante,
        onAnular: _handleAnularComprobante,
        onReenviar: _handleReenviarComprobante,
      ),
    );

    return RefreshIndicator(
      color: AppTheme.primaryColor,
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            width: double.infinity,
            color: AppTheme.white,
            padding: EdgeInsets.fromLTRB(
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing12),
              AppTheme.scale(context, AppTheme.spacing16),
              AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_controller.titulo, style: AppTheme.titleSmall),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      Text(
                        '${_controller.counterpartLabel}: ${_controller.counterpartName}',
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 13),
                          color: AppTheme.overlayMedium,
                        ),
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      Text(
                        'Aún no hay información de entrega para este pedido.',
                        style: AppTheme.caption.copyWith(
                          color: AppTheme.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: _controller.loadingChat
                      ? SizedBox(
                          width: AppTheme.scale(context, 18),
                          height: AppTheme.scale(context, 18),
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(LucideIcons.messageSquareText),
                  color: AppTheme.primaryColor,
                  onPressed: _controller.loadingChat ? null : _abrirChat,
                ),
              ],
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          comprobanteSection,
          if (_buildDireccionNegocioSection(tx) != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            _buildDireccionNegocioSection(tx)!,
          ],
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    final seed = widget.seed;
    if (seed == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryColor),
      );
    }

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          width: double.infinity,
          color: AppTheme.white,
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: AppTheme.scale(context, 48),
                height: AppTheme.scale(context, 48),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppTheme.radius6),
                  border: Border.all(color: AppTheme.border),
                ),
                child: const Icon(
                  LucideIcons.truck,
                  color: AppTheme.textSecondary,
                  size: AppTheme.icon24,
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(seed.titulo, style: AppTheme.titleSmall),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    Text(
                      '${_controller.counterpartLabel}: ${seed.counterpartName}',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 13),
                        color: AppTheme.overlayMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: LinearProgressIndicator(color: AppTheme.primaryColor),
        ),
      ],
    );
  }

  Widget _buildErrorState(String message) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circleAlert,
              size: AppTheme.icon56,
              color: AppTheme.errorColor,
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTheme.bodyMedium.copyWith(
                color: AppTheme.textSecondary,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
            ElevatedButton.icon(
              onPressed: () => _controller.load(),
              icon: const Icon(LucideIcons.refreshCw, size: AppTheme.icon18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

// Carga lazy de proveedorUsuarioId; una vez cargado, delega en
// CallIconButton para el comportamiento estándar.
class _CallButtonWrapper extends StatefulWidget {
  final EntregaDetalleController controller;
  const _CallButtonWrapper({required this.controller});

  @override
  State<_CallButtonWrapper> createState() => _CallButtonWrapperState();
}

class _CallButtonWrapperState extends State<_CallButtonWrapper> {
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    final userId = widget.controller.providerUserId;

    if (userId != null) {
      return CallIconButton(
        proveedorUsuarioId: userId,
        proveedorName: widget.controller.counterpartName,
        flat: true,
        color: AppTheme.black,
        label: 'Llamar',
        size: AppTheme.icon20,
      );
    }

    return Consumer<CallService>(
      builder: (context, call, _) {
        final disabled = call.hasActiveCall || _loading;
        final color = disabled
            ? AppTheme.black.withValues(alpha: 0.4)
            : AppTheme.black;
        return GestureDetector(
          onTap: disabled ? null : _ensureAndCall,
          child: Padding(
            padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
            child: _loading
                ? SizedBox(
                    width: AppTheme.icon20,
                    height: AppTheme.icon20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: color,
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.video,
                        size: AppTheme.icon20,
                        color: color,
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Text(
                        'Llamar',
                        style: TextStyle(
                          color: color,
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w700,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Future<void> _ensureAndCall() async {
    setState(() => _loading = true);
    final userId = await widget.controller.ensureCallContext();
    if (!mounted) return;
    setState(() => _loading = false);

    if (userId == null) {
      AppDialog.blocked(
        context,
        title: 'Error',
        message: 'No se pudo obtener el contacto del negocio.',
      );
      return;
    }

    final call = context.read<CallService>();
    if (call.hasActiveCall) return;
    try {
      await call.initiateCall(
        proveedorUsuarioId: userId,
        proveedorName: widget.controller.counterpartName,
        onReady: goToActiveCallScreen,
      );
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error de llamada',
        message: AppErrorMessages.fromException(e),
      );
    }
  }
}
