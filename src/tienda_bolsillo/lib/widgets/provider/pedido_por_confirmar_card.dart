import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/oferta_api_model.dart';
import 'package:tienda_bolsillo/widgets/blurred_cover_image.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';

/// Pedido que un cliente reservó y espera que el proveedor confirme.
///
/// Va arriba de las solicitudes disponibles y con las acciones en la propia
/// tarjeta: el reloj corre en minutos, así que entrar al detalle para decidir
/// costaría pedidos vencidos.
class PedidoPorConfirmarCard extends StatelessWidget {
  final OfertaListItem oferta;
  final String? clienteNombre;
  final Uint8List? imageBytes;

  /// Mientras la acción viaja al backend se bloquean ambos botones, para que
  /// un doble toque no dispare confirmar y rechazar sobre el mismo pedido.
  final bool procesando;

  final VoidCallback onConfirmar;
  final VoidCallback onRechazar;

  const PedidoPorConfirmarCard({
    super.key,
    required this.oferta,
    required this.onConfirmar,
    required this.onRechazar,
    this.clienteNombre,
    this.imageBytes,
    this.procesando = false,
  });

  Duration? get _restante {
    final vence = oferta.fechaVencimientoConfirmacion;
    if (vence == null) return null;
    final falta = vence.difference(DateTime.now());
    return falta.isNegative ? Duration.zero : falta;
  }

  String _formatoCuenta(Duration d) {
    final minutos = d.inMinutes;
    final segundos = d.inSeconds % 60;
    return '${minutos.toString().padLeft(2, '0')}:'
        '${segundos.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImagen(),
          const IgnorePointer(child: _Scrim()),
          Positioned(
            top: AppTheme.scale(context, AppTheme.spacing9),
            left: AppTheme.scale(context, AppTheme.spacing9),
            right: AppTheme.scale(context, AppTheme.spacing9),
            child: IgnorePointer(child: _buildEncabezado(context)),
          ),
          Positioned(
            left: AppTheme.scale(context, AppTheme.spacing9),
            right: AppTheme.scale(context, AppTheme.spacing9),
            bottom: AppTheme.scale(context, AppTheme.spacing9),
            child: _buildAcciones(context),
          ),
        ],
      ),
    );
  }

  Widget _buildImagen() {
    if (imageBytes != null) {
      return BlurredCoverImage(
        image: MemoryImage(imageBytes!),
        errorBuilder: (_, _, _) => const _ImagenPlaceholder(),
      );
    }
    return const _ImagenPlaceholder();
  }

  Widget _buildEncabezado(BuildContext context) {
    final quien = clienteNombre != null
        ? '$clienteNombre te eligió'
        : 'Te eligieron para este pedido';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing9),
        vertical: AppTheme.scale(context, AppTheme.spacing6),
      ),
      decoration: BoxDecoration(
        color: AppTheme.summaryCardBackground,
        borderRadius: BorderRadius.circular(AppTheme.radius12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            quien,
            textAlign: TextAlign.center,
            style: AppTheme.titleSmall.copyWith(
              color: AppTheme.white,
              fontSize: AppTheme.scaleText(context, 12),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
          Text(
            '\$${(oferta.totalFinal ?? oferta.totalMinimo).toStringAsFixed(2)}'
            '${_modalidad() != null ? ' · ${_modalidad()}' : ''}',
            textAlign: TextAlign.center,
            style: AppTheme.labelSmall.copyWith(
              color: AppTheme.white,
              fontWeight: FontWeight.w700,
              fontSize: AppTheme.scaleText(context, 12),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          _buildCuentaRegresiva(context),
        ],
      ),
    );
  }

  String? _modalidad() => switch (oferta.tipoEntregaSeleccionado?.value) {
    'RETIRO_TIENDA' => 'Retiro en el local',
    'ENVIO_DOMICILIO' => 'Envío a domicilio',
    _ => null,
  };

  Widget _buildCuentaRegresiva(BuildContext context) {
    return LiveTicker(
      interval: const Duration(seconds: 1),
      builder: (_) {
        final restante = _restante;
        final vencido = restante == null || restante == Duration.zero;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing6),
            vertical: AppTheme.scale(context, AppTheme.spacing4),
          ),
          decoration: BoxDecoration(
            color: vencido
                ? AppTheme.textTertiary.withValues(alpha: 0.9)
                : AppTheme.primaryColor,
            borderRadius: BorderRadius.circular(AppTheme.radius6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                vencido ? LucideIcons.circleOff : LucideIcons.timer,
                size: AppTheme.scale(context, AppTheme.icon14),
                color: AppTheme.white,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
              Text(
                vencido
                    ? 'Se está liberando'
                    : 'Confirma en ${_formatoCuenta(restante)}',
                style: AppTheme.captionStrong.copyWith(
                  color: AppTheme.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAcciones(BuildContext context) {
    return LiveTicker(
      interval: const Duration(seconds: 1),
      builder: (_) {
        // Vencido: el job todavía no lo liberó, pero el backend ya
        // respondería 409. Mejor no ofrecer una acción que va a fallar.
        final habilitado = !procesando && _restante != Duration.zero;

        return Row(
          children: [
            Expanded(
              child: CustomButton(
                text: 'No puedo',
                variant: ButtonVariant.secondary,
                isDisabled: !habilitado,
                onPressed: habilitado ? onRechazar : null,
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
            Expanded(
              flex: 2,
              child: CustomButton(
                text: 'Confirmar',
                isLoading: procesando,
                isDisabled: !habilitado,
                boldText: true,
                onPressed: habilitado ? onConfirmar : null,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Scrim extends StatelessWidget {
  const _Scrim();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppTheme.black.withValues(alpha: 0.15),
            AppTheme.black.withValues(alpha: 0.70),
          ],
        ),
      ),
    );
  }
}

class _ImagenPlaceholder extends StatelessWidget {
  const _ImagenPlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.surfaceSubtle,
    child: Center(
      child: Icon(
        LucideIcons.package,
        size: AppTheme.scale(context, AppTheme.icon36),
        color: AppTheme.textTertiary,
      ),
    ),
  );
}
