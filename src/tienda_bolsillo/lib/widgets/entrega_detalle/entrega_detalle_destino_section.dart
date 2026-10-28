import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Destino en `direccion_entrega` (JSONB): `DIRECCION` solo muestra la dirección
/// (no las coords de la solicitud). `COORDENADAS` / legado: enlace a Google Maps.
class EntregaDetalleDestinoSection extends StatelessWidget {
  final Map<String, dynamic> address;

  const EntregaDetalleDestinoSection({super.key, required this.address});

  static String? _str(dynamic v) {
    if (v == null) return null;
    if (v is String) return v.trim().isEmpty ? null : v.trim();
    return v.toString();
  }

  static Map<String, dynamic>? _map(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  }

  static String _formatStructuredAddress(Map<String, dynamic> d) {
    final lines = <String>[];
    final ubicacion = [
      _str(d['parroquia_nombre']),
      _str(d['canton_nombre']),
      _str(d['provincia_nombre']),
    ].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    if (ubicacion.isNotEmpty) lines.add(ubicacion);

    final calles = [
      _str(d['calle_principal']),
      _str(d['calle_secundaria']),
    ].whereType<String>().where((s) => s.isNotEmpty).join(' / ');
    if (calles.isNotEmpty) lines.add(calles);

    final numero = _str(d['numero_casa']);
    if (numero != null) lines.add('N.º $numero');

    final ref = _str(d['referencia']);
    if (ref != null) lines.add('Ref.: $ref');

    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final modo = _str(address['modo'])?.toUpperCase();

    if (modo == 'LOCAL_PROVEEDOR') {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AddressRow(
              icon: LucideIcons.store,
              label: 'Retiro en local',
              value: _str(address['nombre_local']) ?? 'Local del negocio',
            ),
            if (_map(address['direccion']) != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              AddressRow(
                icon: LucideIcons.mapPin,
                label: 'Dirección del local',
                value: _formatStructuredAddress(_map(address['direccion'])!),
              ),
            ],
          ],
        ),
      );
    }

    if (modo == 'DIRECCION') {
      final nested = _map(address['direccion']);
      final formatted = nested != null ? _formatStructuredAddress(nested) : '';
      final hasAddress = formatted.isNotEmpty;
      // No mostrar lat/long del JSON: son las de la solicitud, no la ubicación de la dirección.
      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: hasAddress
            ? AddressRow(
                icon: LucideIcons.building2,
                label: 'Dirección de entrega',
                value: formatted,
              )
            : const Text('Sin datos de destino.', style: AppTheme.bodyMuted),
      );
    }

    if (modo == 'COORDENADAS' || modo == null) {
      final lat = _str(address['latitud']);
      final lng = _str(address['longitud']);
      if (lat == null || lng == null) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing12),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing16),
          ),
          child: Text(
            'Sin coordenadas disponibles.',
            style: AppTheme.bodyMuted,
          ),
        );
      }

      return Padding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing12),
          AppTheme.scale(context, AppTheme.spacing16),
          AppTheme.scale(context, AppTheme.spacing16),
        ),
        child: _GoogleMapsLinkRow(lat: lat, lng: lng),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing12),
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Text(
        'Formato de destino no reconocido.',
        style: AppTheme.bodyMuted,
      ),
    );
  }
}

/// `https://www.google.com/maps?q=lat,lng` — abre en navegador o app de Maps (Android/iOS).
class _GoogleMapsLinkRow extends StatelessWidget {
  final String lat;
  final String lng;

  const _GoogleMapsLinkRow({required this.lat, required this.lng});

  static Uri _mapsUri(String lat, String lng) {
    return Uri.parse('https://www.google.com/maps?q=$lat,$lng');
  }

  Future<void> _open(BuildContext context) async {
    final uri = _mapsUri(lat, lng);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de Mapa',
          message: 'No se pudo abrir el mapa en este dispositivo.',
        );
      }
    } catch (_) {
      if (context.mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de Mapa',
          message: 'Ocurrió un error al intentar abrir el mapa.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          LucideIcons.map,
          size: AppTheme.icon18,
          color: AppTheme.textTertiary,
        ),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Entrega en el lugar del pedido',
                style: AppTheme.caption.copyWith(
                  color: AppTheme.textTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
              InkWell(
                onTap: () => _open(context),
                borderRadius: BorderRadius.circular(AppTheme.radius4),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: AppTheme.scale(context, AppTheme.spacing2),
                  ),
                  child: Text(
                    'Abrir en Google Maps',
                    style: AppTheme.bodyMedium.copyWith(
                      color: AppTheme.primaryColor,
                      decoration: TextDecoration.underline,
                      decorationColor: AppTheme.primaryColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AddressRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const AddressRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppTheme.icon18, color: AppTheme.textTertiary),
        SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTheme.caption.copyWith(
                  color: AppTheme.textTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
              Text(value, style: AppTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
