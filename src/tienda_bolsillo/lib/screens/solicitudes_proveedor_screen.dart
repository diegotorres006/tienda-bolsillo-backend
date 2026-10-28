import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/screens/mis_ofertas_proveedor_screen.dart';
import 'package:tienda_bolsillo/widgets/app_filter_button.dart';
import 'package:tienda_bolsillo/widgets/app_scaffold.dart';
import 'package:tienda_bolsillo/widgets/provider/solicitudes_tab.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

const _verOfertasOpciones = [
  (EstadoOfertaEnum.aceptada, 'Aceptadas', LucideIcons.checkCircle),
  (EstadoOfertaEnum.activo, 'Esperando cliente', LucideIcons.clock),
];

class SolicitudesProveedorScreen extends StatelessWidget {
  const SolicitudesProveedorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Oferta',
      backgroundColor: AppTheme.surfaceSubtle,
      actions: [
        AppFilterButton(
          groups: [
            AppFilterGroup(
              title: 'Ver Ofertas',
              options: [
                for (final (filtro, label, icon) in _verOfertasOpciones)
                  AppFilterOption(
                    label: label,
                    icon: icon,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            MisOfertasProveedorScreen(estadoFiltro: filtro),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
      body: const SolicitudesProveedorTab(),
    );
  }
}
