import 'package:flutter/material.dart';
import '../config/theme/app_theme.dart';
import '../core/errors/app_error_messages.dart';
import '../core/session/session_service.dart';
import '../models/calificacion_api_model.dart';
import '../models/enums.dart';
import '../screens/pedido_cerrado_screen.dart';
import '../service/calificacion_service.dart';
import '../widgets/app_dialog.dart';
import '../widgets/custom_button.dart';
import '../widgets/rating_card_widget.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Calificación de la app en sí (no de la contraparte) — se pide de forma
/// esporádica, cada N calificaciones a la contraparte que lleva el usuario
/// (ver `debe_calificar_app` en CalificacionTransaccionApiResponse), no en
/// cada transacción. Es opcional: se puede omitir sin perder el resto del
/// flujo de cierre del pedido.
class CalificarAppScreen extends StatefulWidget {
  final int? transaccionId;
  final String? tituloSolicitud;
  final String? nombreContraparte;
  final double? montoTotal;

  /// Nota que el cliente le dio al proveedor (1-5), heredada de la pantalla
  /// anterior — se reenvía a PedidoCerradoScreen sin cambios.
  final int? counterpartRating;

  const CalificarAppScreen({
    super.key,
    this.transaccionId,
    this.tituloSolicitud,
    this.nombreContraparte,
    this.montoTotal,
    this.counterpartRating,
  });

  @override
  State<CalificarAppScreen> createState() => _CalificarAppScreenState();
}

class _CalificarAppScreenState extends State<CalificarAppScreen> {
  final _calificacionService = CalificacionService();

  int? _appRating;
  final Set<String> _appTags = {};
  bool _isSubmitting = false;
  late final bool _isProveedor;

  @override
  void initState() {
    super.initState();
    _isProveedor = SessionService().isProveedor;
  }

  @override
  void dispose() {
    _calificacionService.dispose();
    super.dispose();
  }

  // Mismas razones por nivel (1-5) que antes vivían en CalificacionScreen,
  // ahora exclusivas de esta pantalla porque solo describen la app, nunca
  // a la contraparte.
  static const Map<int, List<String>> _clienteAppReasons = {
    1: ['El método de pago no funcionó', 'La app se cerró sin noticia previa'],
    2: [
      'La app es lenta para cargar la información',
      'Pantallas confusa y cuesta encontrar las cosas',
      'El soporte tardó mucho en responder',
    ],
    3: ['El proceso de pago fue estándar'],
    4: ['El pago fue rápido y seguro', 'La app es muy fluida y fácil de usar'],
    5: ['Pagué sin problema', 'Me gusta la app, es predictiva y moderna'],
  };

  static const Map<int, List<String>> _proveedorAppReasons = {
    1: [
      'Error al enviar la oferta',
      'Comunicación fallida y se colgó sin posibilidad de conversar con el cliente',
      'Valor incorrecto y no fue fácil corregir el error',
      'La app presenta errores de conexión o se vuelva lenta',
      'Soporte nunca me respondió',
    ],
    2: [
      'App lenta para cargar pantallas',
      'Diseño confuso, difícil de navegar en el menú',
      'Opciones para armar la oferta no son claras',
      'Soporte tardó demasiado en responder',
    ],
    3: [
      'La app funciona de manera estándar',
      'Funciona con normalidad',
      'Proceso de pago sin novedades',
      'Soporte resolvió, pero con demora',
    ],
    4: [
      'Pago rápido y con opciones variadas',
      'Interfaz fluida y muy fácil de usar',
      'Notificaciones claras en tiempo real',
    ],
    5: [
      'Aplicación fácil manejo, es intuitiva',
      'Fácil hacer ventas por este canal y sin fricción',
      'Interfaz moderna que anticipa lo que busco',
      'Soporte resuelve problemas inmediatos y de forma humana',
    ],
  };

  List<String> _appReasonsFor(int? level) {
    if (level == null) return const [];
    final reasons = _isProveedor ? _proveedorAppReasons : _clienteAppReasons;
    return reasons[level] ?? const [];
  }

  Future<void> _enviar() async {
    if (_appRating == null || _appRating == 0) {
      _mostrarError('Por favor selecciona una calificación para la app.');
      return;
    }
    if (_appReasonsFor(_appRating).isNotEmpty && _appTags.isEmpty) {
      _mostrarError('Selecciona al menos una opción sobre la app.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await _calificacionService.createCalificacion(
        CalificacionCreateRequest(
          transaccionId: widget.transaccionId,
          puntuacion: _appRating!,
          tags: _appTags.isEmpty ? null : _appTags.toList(),
          aspectoEvaluado: AspectoCalificacionEnum.experienciaGeneral,
        ),
      );
      if (!mounted) return;
      _continuar();
    } catch (e) {
      if (mounted) _mostrarError(AppErrorMessages.fromException(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _continuar() {
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => PedidoCerradoScreen(
          transaccionId: widget.transaccionId,
          tituloSolicitud: widget.tituloSolicitud,
          nombreContraparte: widget.nombreContraparte,
          montoTotal: widget.montoTotal,
          counterpartRating: widget.counterpartRating,
        ),
      ),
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
    final appQuestion = _isProveedor
        ? '¿Cómo calificarías la app para vender?'
        : '¿Cómo calificarías la app para comprar?';
    final appReasons = _appReasonsFor(_appRating);

    // Salir sin calificar equivale a omitir — no bloquea el cierre del
    // pedido, a diferencia de la calificación a la contraparte.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _continuar();
      },
      child: Scaffold(
        backgroundColor: AppTheme.white,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                Text(
                  'Ya casi, una última cosa',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 18),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
                Text(
                  'Cuéntanos qué tal te va con la app.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 14),
                    color: AppTheme.textSecondary,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, 32)),
                RatingCardWidget(
                  title: 'Calificación de la app',
                  question: appQuestion,
                  selectedRating: _appRating,
                  onRatingChanged: (v) => setState(() {
                    _appRating = v;
                    _appTags.clear();
                  }),
                ),
                if (appReasons.isNotEmpty) ...[
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
                  _buildOptionsChips(
                    question:
                        '¿Qué tal tu experiencia con la app? Puedes elegir varias',
                    options: appReasons,
                    selected: _appTags,
                  ),
                ],
                SizedBox(height: AppTheme.scale(context, 40)),
                CustomButton(
                  text: 'Calificar',
                  onPressed: _isSubmitting ? null : _enviar,
                  isLoading: _isSubmitting,
                  variant: ButtonVariant.primary,
                  height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                TextButton(
                  onPressed: _isSubmitting ? null : _continuar,
                  child: const Text('Ahora no'),
                ),
              ],
            ),
          ),
        ),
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
}
