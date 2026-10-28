import 'package:flutter/material.dart';

import '../config/theme/app_theme.dart';
import '../models/enums.dart';
import '../models/proveedor_model.dart';
import '../widgets/credentials/identity_update_widget.dart';
import '../widgets/simple_app_bar.dart';

/// Captura de los datos de identidad del negocio (Nivel 1) en su propia
/// pantalla. Vive separada de "Editar perfil" por el mismo motivo que
/// VerificarIdentidadScreen (cliente): ahí los mismos campos ya aparecen en
/// modo lectura, y tenerlos también como formulario embebido mostraba cada
/// dato dos veces (uno vacío/bloqueado, otro editable) mientras el negocio
/// no estaba verificado.
class VerificarIdentidadNegocioScreen extends StatelessWidget {
  final ProveedorResponse proveedor;

  const VerificarIdentidadNegocioScreen({super.key, required this.proveedor});

  @override
  Widget build(BuildContext context) {
    final verificado = proveedor.estado == EstadoProveedorEnum.activo;

    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: SimpleAppBar(
        title: verificado ? 'Actualizar identidad' : 'Verificar identidad',
      ),
      body: SingleChildScrollView(
        child: IdentityUpdateWidget.proveedor(
          standalone: true,
          proveedorId: proveedor.id,
          rucActual: proveedor.ruc,
          cedulaActual: proveedor.cedula,
          razonSocialActual: proveedor.razonSocial,
          tipoPersonaActual: proveedor.tipoPersona.isEmpty
              ? null
              : proveedor.tipoPersona,
          tipoPersonaBloqueado: verificado,
          onSolicitudEnviada: () => Navigator.pop(context, true),
        ),
      ),
    );
  }
}
