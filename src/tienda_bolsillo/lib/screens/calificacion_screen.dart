import 'package:flutter/material.dart';
import '../app/routes.dart';
import '../config/theme/app_theme.dart';
import '../core/errors/app_error_messages.dart';
import '../core/session/session_service.dart';
import '../models/calificacion_api_model.dart';
import '../screens/calificar_app_screen.dart';
import '../screens/pedido_cerrado_screen.dart';
import '../service/calificacion_service.dart';
import '../service/favorito_service.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_scaffold.dart';
import '../widgets/custom_button.dart';
import '../widgets/rating_card_widget.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CalificacionScreen extends StatefulWidget {
  final int? transaccionId;
  final String? tituloSolicitud;
  final String? nombreContraparte;
  final double? montoTotal;

  const CalificacionScreen({
    super.key,
    this.transaccionId,
    this.tituloSolicitud,
    this.nombreContraparte,
    this.montoTotal,
  });

  @override
  State<CalificacionScreen> createState() => _CalificacionScreenState();
}

class _CalificacionScreenState extends State<CalificacionScreen> {
  final _calificacionService = CalificacionService();
  final _favoritoService = FavoritoService();
  final _counterpartComentarioController = TextEditingController();

  int? _counterpartRating;
  final Set<String> _counterpartTags = {};
  bool _isSubmitting = false;
  bool _checkingStatus = true;
  bool _alreadyRated = false;
  bool _statusCheckFailed = false;
  bool _marcarFavorito = false;
  late final bool _isProveedor;

  @override
  void initState() {
    super.initState();
    _isProveedor = SessionService().isProveedor;
    _checkStatus();
  }

  @override
  void dispose() {
    _counterpartComentarioController.dispose();
    _calificacionService.dispose();
    _favoritoService.dispose();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    if (widget.transaccionId == null) {
      setState(() => _checkingStatus = false);
      return;
    }
    setState(() {
      _checkingStatus = true;
      _statusCheckFailed = false;
    });
    try {
      final hasRated = await _calificacionService.hasRatedTransaction(
        widget.transaccionId!,
      );
      if (!mounted) return;
      setState(() {
        _alreadyRated = hasRated;
        _checkingStatus = false;
      });
    } catch (_) {
      // No asumir "no calificado" al fallar la verificación: reintentar el
      // submit chocaría con un 409 confuso. Mejor mostrar error con retry.
      if (mounted) {
        setState(() {
          _checkingStatus = false;
          _statusCheckFailed = true;
        });
      }
    }
  }

  Future<void> _guardarCalificacion() async {
    if (_counterpartRating == null || _counterpartRating == 0) {
      _mostrarError(
        'Por favor selecciona una calificación para la contraparte.',
      );
      return;
    }

    if (_contraparteReasonsFor(_counterpartRating).isNotEmpty &&
        _counterpartTags.isEmpty) {
      _mostrarError('Selecciona al menos una opción de "¿Qué pasó?".');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final contraparteRequest = CalificacionUsuarioCreateRequest(
        puntuacion: _counterpartRating!,
        comentario: _counterpartComentarioController.text.trim().isEmpty
            ? null
            : _counterpartComentarioController.text,
        tags: _counterpartTags.isEmpty ? null : _counterpartTags.toList(),
      );

      final request = CalificacionTransaccionCreateRequest(
        transaccionId: widget.transaccionId!,
        contraparte: contraparteRequest,
      );

      final response = await _calificacionService.createTransaccionCalificacion(
        request,
      );
      if (!mounted) return;

      if (_marcarFavorito && widget.transaccionId != null) {
        // No bloquea la navegación si falla: la calificación (acción
        // principal) ya se guardó con éxito.
        try {
          await _favoritoService.addFavoritoFromTransaccion(
            widget.transaccionId!,
          );
        } catch (_) {
          // Silencioso: agregar a favoritos es una acción secundaria.
        }
        if (!mounted) return;
      }

      _navigateAfterRating(debeCalificarApp: response.debeCalificarApp);
    } catch (e) {
      if (mounted) _mostrarError(AppErrorMessages.fromException(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _navigateAfterRating({required bool debeCalificarApp}) {
    if (debeCalificarApp) {
      // Cada N calificaciones se pide también calificar la app; esa
      // pantalla continúa a PedidoCerradoScreen al terminar u omitir.
      Navigator.of(context, rootNavigator: true).pushReplacement(
        MaterialPageRoute(
          builder: (_) => CalificarAppScreen(
            transaccionId: widget.transaccionId,
            tituloSolicitud: widget.tituloSolicitud,
            nombreContraparte: widget.nombreContraparte,
            montoTotal: widget.montoTotal,
            counterpartRating: _counterpartRating,
          ),
        ),
      );
      return;
    }
    // Cierre con reconocimiento para ambos roles (cliente y proveedor).
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => PedidoCerradoScreen(
          transaccionId: widget.transaccionId,
          tituloSolicitud: widget.tituloSolicitud,
          nombreContraparte: widget.nombreContraparte,
          montoTotal: widget.montoTotal,
          counterpartRating: _counterpartRating,
        ),
      ),
      (route) => false,
    );
  }

  void _redirectToHome() {
    Navigator.of(context, rootNavigator: true).pushNamedAndRemoveUntil(
      SessionService().isProveedor
          ? AppRoutes.providerLayout
          : AppRoutes.clienteShell,
      (route) => false,
    );
  }

  void _mostrarError(String mensaje) {
    AppDialog.blocked(
      context,
      title: 'Atención',
      message: mensaje,
      icon: LucideIcons.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _isProveedor
        ? 'Califica este pedido'
        : 'Califica tu experiencia';

    if (_checkingStatus && widget.transaccionId != null) {
      return _buildScaffold(
        title: title,
        body: const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryColor),
        ),
      );
    }

    if (widget.transaccionId == null) {
      return _buildScaffold(
        title: title,
        body: _buildMessageState(
          icon: LucideIcons.info,
          color: AppTheme.errorColor,
          message: 'Transacción no válida para calificar.',
          buttonLabel: 'Volver al inicio',
          onPressed: _redirectToHome,
        ),
      );
    }

    if (_statusCheckFailed) {
      return _buildScaffold(
        title: title,
        body: _buildMessageState(
          icon: LucideIcons.wifiOff,
          color: AppTheme.errorColor,
          message: 'No se pudo verificar el estado de la calificación.',
          buttonLabel: 'Reintentar',
          onPressed: _checkStatus,
        ),
      );
    }

    if (_alreadyRated) {
      return _buildScaffold(
        title: title,
        body: _buildMessageState(
          icon: LucideIcons.checkCircle,
          color: AppTheme.successColor,
          message: 'Ya calificaste esta transacción',
          buttonLabel: 'Finalizar',
          onPressed: _redirectToHome,
        ),
      );
    }

    // Form state: bloqueo suave para evitar que se vaya sin calificar
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final shouldLeave = await AppDialog.confirm(
          context,
          title: '¿Salir sin calificar?',
          message:
              'Las calificaciones mutuas son clave para la confianza del marketplace. ¿Seguro que quieres salir?',
          confirmLabel: 'Salir',
          cancelLabel: 'Completar',
          icon: LucideIcons.star,
        );
        if (shouldLeave == true && mounted) {
          navigator.pop();
        }
      },
      child: _buildScaffold(
        title: title,
        body: _buildForm(),
        primaryAction: CustomButton(
          text: 'Calificar',
          onPressed: _isSubmitting ? null : _guardarCalificacion,
          isLoading: _isSubmitting,
          variant: ButtonVariant.primary,
          height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
        ),
      ),
    );
  }

  Widget _buildScaffold({
    required String title,
    required Widget body,
    Widget? primaryAction,
  }) {
    return AppScaffold(title: title, primaryAction: primaryAction, body: body);
  }

  // Razones por nivel (1-5) que describen a la contraparte, no a la app, para
  // no mezclar quejas de software con la reputación de una persona.
  static const Map<int, List<String>> _clienteContraparteReasons = {
    1: [
      'El servicio de entrega a domicilio es deplorable',
      'La comunicación con la tienda fue pésima',
      'El producto no era lo que esperaba',
    ],
    2: [
      'Calidad del producto es malo',
      'El repartidor tardó más de lo prometido',
    ],
    3: [
      'Cumple con lo justo, pero sin novedades',
      'Precios y ofertas normales',
      'El tiempo de entrega fue aceptable',
      'La atención al cliente resolvió el problema',
    ],
    4: [
      'El precio de la oferta fue muy atractivo',
      'La entrega llegó antes de lo estimado',
      'Buena comunicación durante todo el proceso',
    ],
    5: [
      'Precios espectaculares',
      'Entrega rápida y empaque impecable',
      'Atención al cliente personalizada',
    ],
  };

  static const Map<int, List<String>> _proveedorContraparteReasons = {
    1: [],
    2: ['Pedido llegó fuera de la hora atención'],
    3: ['El envío se confirmo en su debido momento'],
    4: ['Comunicación muy buena', 'La confirmación llegó sin demora'],
    5: ['Comunicación de buena calidad'],
  };

  List<String> _contraparteReasonsFor(int? level) {
    if (level == null) return const [];
    final reasons = _isProveedor
        ? _proveedorContraparteReasons
        : _clienteContraparteReasons;
    return reasons[level] ?? const [];
  }

  Widget _buildForm() {
    final counterpartTitle = _isProveedor
        ? '¿Cómo fue este cliente?'
        : 'Servicio Recibido';
    // El proveedor necesita la pregunta explícita porque su título no la
    // deja clara; el cliente ya la ve implícita en "Servicio Recibido".
    final counterpartQuestion = _isProveedor
        ? '¿Cómo calificarías a este cliente?'
        : null;
    final counterpartCommentHint = _isProveedor
        ? 'Cuéntanos qué pasó con este cliente...'
        : 'Comentario opcional...';

    final contraparteReasons = _contraparteReasonsFor(_counterpartRating);

    return SingleChildScrollView(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isProveedor
                ? 'Tu opinión ayuda a construir confianza'
                : 'Tu opinión nos ayuda a mejorar',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 18),
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, 32)),
          RatingCardWidget(
            title: counterpartTitle,
            question: counterpartQuestion,
            selectedRating: _counterpartRating,
            onRatingChanged: (v) => setState(() {
              _counterpartRating = v;
              _counterpartTags.clear();
            }),
          ),
          if (contraparteReasons.isNotEmpty) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            _buildOptionsChips(
              question: _isProveedor
                  ? '¿Qué pasó con este cliente? Puedes elegir varias'
                  : '¿Qué pasó con tu pedido? Puedes elegir varias',
              options: contraparteReasons,
              selected: _counterpartTags,
            ),
          ],
          if (_counterpartRating != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            _buildComentarioField(
              label: 'Detalles adicionales',
              hintText: counterpartCommentHint,
              controller: _counterpartComentarioController,
            ),
          ],
          if (!_isProveedor) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            _buildFavoritoToggle(),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionsChips({
    required String question,
    required List<String> options,
    required Set<String> selected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          question,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        Wrap(
          spacing: AppTheme.scale(context, AppTheme.spacing8),
          runSpacing: AppTheme.scale(context, AppTheme.spacing8),
          children: options.map((option) {
            final isSelected = selected.contains(option);
            return FilterChip(
              label: Text(option),
              selected: isSelected,
              onSelected: (v) => setState(() {
                if (v) {
                  selected.add(option);
                } else {
                  selected.remove(option);
                }
              }),
              showCheckmark: false,
              labelStyle: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                fontWeight: FontWeight.w600,
                color: isSelected ? AppTheme.white : AppTheme.textSecondary,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildFavoritoToggle() {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radius8),
      onTap: () => setState(() => _marcarFavorito = !_marcarFavorito),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing12),
          vertical: AppTheme.scale(context, AppTheme.spacing10),
        ),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.radius8),
        ),
        child: Row(
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Icon(
                _marcarFavorito ? LucideIcons.heart : LucideIcons.heart,
                key: ValueKey(_marcarFavorito),
                size: AppTheme.icon40,
                color: _marcarFavorito
                    ? AppTheme.primaryColor
                    : AppTheme.textTertiary,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
            Expanded(
              child: Text(
                _marcarFavorito
                    ? 'Agregado a tus negocios favoritos'
                    : 'Agregar este negocio a mis favoritos',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 13),
                  fontWeight: FontWeight.w500,
                  color: _marcarFavorito
                      ? AppTheme.primaryColor
                      : AppTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageState({
    required IconData icon,
    required Color color,
    required String message,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, 32)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppTheme.icon64, color: color),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 16),
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, 32)),
            CustomButton(
              text: buttonLabel,
              onPressed: onPressed,
              variant: ButtonVariant.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComentarioField({
    required String label,
    required String hintText,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 14),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        TextField(
          controller: controller,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: hintText,
            filled: true,
            fillColor: AppTheme.surfaceSubtle,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius8),
              borderSide: BorderSide(color: AppTheme.border),
            ),
          ),
        ),
      ],
    );
  }
}
