import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/cliente_direccion_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/widgets/image_carousel.dart';
import 'package:tienda_bolsillo/widgets/client_address_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class SolicitudDetallesTab extends StatefulWidget {
  final SolicitudResponse solicitud;
  final SolicitudService solicitudService;
  final String Function(DateTime date) formatTimeAgo;
  final String Function(DateTime fechaExpiracion) formatTimeRemaining;

  const SolicitudDetallesTab({
    super.key,
    required this.solicitud,
    required this.solicitudService,
    required this.formatTimeAgo,
    required this.formatTimeRemaining,
  });

  @override
  State<SolicitudDetallesTab> createState() => _SolicitudDetallesTabState();
}

class _SolicitudDetallesTabState extends State<SolicitudDetallesTab> {
  // Dirección local: se actualiza al vincular desde el sheet
  ClienteDireccionModel? _direccionLocal;
  bool _updatingDireccion = false;

  SolicitudResponse get _solicitud => widget.solicitud;

  /// Pedidos anteriores a la multi-imagen solo traen la portada, así que se
  /// cae a `imagenId` cuando la lista viene vacía.
  List<String> get _fotos => _solicitud.imagenesIds.isNotEmpty
      ? _solicitud.imagenesIds
      : [if (_solicitud.imagenId != null) _solicitud.imagenId!];

  @override
  void initState() {
    super.initState();
    _direccionLocal = widget.solicitud.direccionEntrega;
  }

  @override
  void didUpdateWidget(SolicitudDetallesTab old) {
    super.didUpdateWidget(old);
    if (old.solicitud.id != widget.solicitud.id) {
      _direccionLocal = widget.solicitud.direccionEntrega;
    }
  }

  Future<void> _openAddressSheet() async {
    final selected = await ClientAddressSheet.show(
      context,
      initialSelected: _direccionLocal,
    );
    if (selected == null || !mounted) return;

    setState(() => _updatingDireccion = true);
    try {
      final updated = await widget.solicitudService.updateRequest(
        _solicitud.id,
        SolicitudUpdateRequest(clienteDireccionId: selected.id),
      );
      if (!mounted) return;
      setState(() {
        _direccionLocal = updated.direccionEntrega ?? selected;
        _updatingDireccion = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _updatingDireccion = false);
      AppDialog.blocked(
        context,
        title: 'Error',
        message: 'No se pudo actualizar la dirección.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Imagen cabecera ─────────────────────────────────────────
          // Solo la portada: deslizar entre todas las fotos del pedido
          // vive en la pantalla de "Activos", no acá.
          if (_fotos.isNotEmpty)
            ImageCarousel(
              imagenIds: [_fotos.first],
              fetch: widget.solicitudService.getRequestImageBytes,
              height: 200,
            ),

          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),

          // ── Sección principal: título + descripción ─────────────────
          _buildMainSection(context),

          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),

          // ── Sección de metadatos ────────────────────────────────────
          _buildMetaSection(context),

          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),

          // ── Dirección de entrega ────────────────────────────────────
          _buildDireccionSection(context),

          SizedBox(
            height: bottomInset + AppTheme.scale(context, AppTheme.spacing16),
          ),
        ],
      ),
    );
  }

  Widget _buildMainSection(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusBadge(estado: _solicitud.estado),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              _TipoBadge(tipo: _solicitud.tipoSolicitud),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _solicitud.titulo,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 18),
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                    height: 1.3,
                  ),
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
              Padding(
                padding: EdgeInsets.only(
                  top: AppTheme.scale(context, AppTheme.spacing3),
                ),
                child: Text(
                  _formatDate(_solicitud.createdAt),
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    color: AppTheme.overlayMedium,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          Divider(height: 1, color: AppTheme.surfaceSubtle),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),

          Text(
            _solicitud.descripcion,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 14),
              color: AppTheme.overlayStrong,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaSection(BuildContext context) {
    final isActive = _solicitud.estado == EstadoSolicitudEnum.activo;
    final expiration = _solicitud.fechaExpiracion;

    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'DETALLES',
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 12),
              fontWeight: FontWeight.w700,
              color: AppTheme.textTertiary,
              letterSpacing: 0.8,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          LiveTicker(
            builder: (_) => _MetaRow(
              icon: LucideIcons.clock,
              label: 'Publicada',
              value: 'hace ${widget.formatTimeAgo(_solicitud.createdAt)}',
            ),
          ),
          if (expiration != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
            isActive
                ? LiveTicker(
                    builder: (_) => _MetaRow(
                      icon: LucideIcons.calendarDays,
                      label: 'Expira en',
                      value: widget.formatTimeRemaining(expiration),
                      valueColor: AppTheme.primaryColor,
                    ),
                  )
                : _MetaRow(
                    icon: LucideIcons.calendarDays,
                    label: 'Expiración',
                    value: _formatDate(expiration),
                  ),
          ],
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
          _MetaRow(
            icon: LucideIcons.radar,
            label: 'Radio de búsqueda',
            value: '${_solicitud.radioBusquedaKm.toStringAsFixed(0)} km',
          ),
        ],
      ),
    );
  }

  Widget _buildDireccionSection(BuildContext context) {
    final dir = _direccionLocal;
    final canEdit = _solicitud.estado == EstadoSolicitudEnum.activo;

    return Container(
      width: double.infinity,
      color: AppTheme.white,
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'DIRECCIÓN DE ENTREGA',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textTertiary,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              if (_updatingDireccion)
                SizedBox(
                  width: AppTheme.scale(context, AppTheme.spacing14),
                  height: AppTheme.scale(context, AppTheme.spacing14),
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.primaryColor,
                  ),
                )
              else if (canEdit)
                GestureDetector(
                  onTap: _openAddressSheet,
                  child: Text(
                    dir != null ? 'Cambiar' : 'Agregar',
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 12),
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          if (dir != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  LucideIcons.house,
                  size: AppTheme.icon16,
                  color: AppTheme.primaryColor,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dir.descripcionCorta, style: AppTheme.labelSmall),
                      if (dir.referencia.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(
                            top: AppTheme.scale(context, AppTheme.spacing2),
                          ),
                          child: Text(
                            dir.referencia,
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              color: AppTheme.overlayStrong,
                              height: 1.4,
                            ),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.only(
                          top: AppTheme.scale(context, AppTheme.spacing4),
                        ),
                        child: Text(
                          dir.parroquiaNombre.isNotEmpty
                              ? '${dir.parroquiaNombre}, ${dir.cantonNombre}'
                              : dir.cantonNombre,
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.overlayMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Icon(
                  LucideIcons.house,
                  size: AppTheme.icon16,
                  color: AppTheme.textTertiary,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                Text(
                  'Sin dirección de entrega registrada',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 13),
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
}

// ── Fila de metadato ──────────────────────────────────────────────────────────

class _MetaRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  const _MetaRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: AppTheme.icon16, color: AppTheme.overlayMedium),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
        Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            color: AppTheme.overlayStrong,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontSize: AppTheme.scaleText(context, 13),
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

// ── Imagen de solicitud ───────────────────────────────────────────────────────

// ── Badge de estado ───────────────────────────────────────────────────────────

class _StatusBadge extends StatelessWidget {
  final EstadoSolicitudEnum estado;

  const _StatusBadge({required this.estado});

  @override
  Widget build(BuildContext context) {
    Color color;
    String label;

    switch (estado) {
      case EstadoSolicitudEnum.activo:
        color = AppTheme.successColor;
        label = 'Activa';
        break;
      case EstadoSolicitudEnum.aceptada:
        color = AppTheme.primaryColor;
        label = 'Aceptada';
        break;
      case EstadoSolicitudEnum.cerrado:
        color = AppTheme.textSecondary;
        label = 'Cerrada';
        break;
      case EstadoSolicitudEnum.cancelada:
        color = AppTheme.textSecondary;
        label = 'Cancelada';
        break;
      case EstadoSolicitudEnum.expirada:
        color = AppTheme.textSecondary;
        label = 'Expirada';
        break;
    }

    return _badge(context, label, color);
  }
}

class _TipoBadge extends StatelessWidget {
  final TipoSolicitudEnum tipo;

  const _TipoBadge({required this.tipo});

  @override
  Widget build(BuildContext context) {
    final label = tipo == TipoSolicitudEnum.producto
        ? 'Producto'
        : tipo == TipoSolicitudEnum.servicio
        ? 'Servicio'
        : 'Producto + Servicio';

    return _badge(context, label, AppTheme.primaryColor);
  }
}

Widget _badge(BuildContext context, String label, Color color) {
  return Container(
    padding: EdgeInsets.symmetric(
      horizontal: AppTheme.scale(context, AppTheme.spacing10),
      vertical: AppTheme.scale(context, AppTheme.spacing5),
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(AppTheme.radius4),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: AppTheme.scaleText(context, 12),
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}
