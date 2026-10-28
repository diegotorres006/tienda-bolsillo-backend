import 'package:flutter/material.dart';

import '../config/theme/app_theme.dart';
import '../models/cliente_model.dart';
import '../models/enums.dart';
import '../widgets/credentials/identity_update_widget.dart';
import '../widgets/simple_app_bar.dart';

/// Captura de los datos de identidad del cliente (Nivel 1) en su propia
/// pantalla. Vive separada de "Editar perfil" porque ahí los mismos campos
/// ya aparecen en modo lectura: tenerlos también como formulario embebido
/// mostraba cada dato dos veces mientras el cliente no estaba verificado.
class VerificarIdentidadScreen extends StatelessWidget {
  final ClientePublicResponse cliente;

  const VerificarIdentidadScreen({super.key, required this.cliente});

  /// Traduce la tripleta real (tipo_persona, es_extranjero,
  /// tipo_identificacion) a la elección de 4 opciones que usa el selector --
  /// el inverso de `DERIVE_TIPO_PERSONA` del backend (identity_update.py).
  ///
  /// Null si el cliente todavía no envió ninguna identificación: sin eso,
  /// `tipoPersona` cae en el default 'N' del modelo aunque nadie eligió
  /// nada, y precargar "Natural" ahí forzaría un valor no elegido en vez de
  /// dejar el selector vacío para la primera elección real.
  String? _tipoPersonaSeleccionActual() {
    if (cliente.tipoIdentificacion == null) return null;
    if (cliente.tipoPersona == 'J') return 'JURIDICA';
    if (!cliente.esExtranjero) return 'NATURAL';
    return cliente.tipoIdentificacion == 'PASAPORTE'
        ? 'EXTRANJERO_NO_NACIONALIZADO'
        : 'EXTRANJERO_NACIONALIZADO';
  }

  @override
  Widget build(BuildContext context) {
    final verificado =
        cliente.nivelRegistro == NivelRegistroClienteEnum.n1Aprobado;

    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: SimpleAppBar(
        title: verificado ? 'Actualizar identidad' : 'Verificar identidad',
      ),
      body: SingleChildScrollView(
        child: IdentityUpdateWidget.cliente(
          standalone: true,
          clienteId: cliente.id,
          tipoIdentificacionActual: cliente.tipoIdentificacion,
          numeroIdentificacionActual: cliente.numeroIdentificacion,
          requireFechaNacimiento: !verificado,
          fechaNacimientoActual: cliente.fechaNacimiento,
          primerNombreActual: cliente.primerNombre,
          segundoNombreActual: cliente.segundoNombre,
          apellidoPaternoActual: cliente.apellidoPaterno,
          apellidoMaternoActual: cliente.apellidoMaterno,
          sexoActual: cliente.sexo,
          fechaConstitucionActual: cliente.fechaConstitucion,
          tipoPersonaActual: _tipoPersonaSeleccionActual(),
          tipoPersonaBloqueado: verificado,
          onSolicitudEnviada: () => Navigator.pop(context, true),
        ),
      ),
    );
  }
}
