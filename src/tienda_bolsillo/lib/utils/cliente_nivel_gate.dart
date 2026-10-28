import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';

/// Chequeo optimista de Nivel 1 antes de pedir/pagar/recibir.
///
/// Devuelve `true` si el cliente ya está aprobado (Nivel 1) y puede seguir
/// con la acción. Si no, muestra un diálogo invitando a completar la
/// verificación de identidad y devuelve `false` -- el llamador debe abortar
/// la acción en ese caso. El backend igual rechaza la acción con 403 si el
/// flag cacheado en `SessionService` quedó desactualizado (otra sesión
/// aprobó recién); ese caso se maneja aparte en el `catch` de cada acción.
Future<bool> ensureClienteNivelAprobado(BuildContext context) async {
  if (SessionService().clienteNivelAprobado) return true;

  final ir = await AppDialog.confirm(
    context,
    title: 'Verificación pendiente',
    message:
        'Para pedir, pagar o recibir primero debes completar la '
        'verificación de tu identidad.',
    confirmLabel: 'Completar ahora',
    cancelLabel: 'Más tarde',
    confirmColor: AppTheme.primaryColor,
  );
  if (ir && context.mounted) {
    Navigator.of(context).pushNamed(AppRoutes.clientProfileEdit);
  }
  return false;
}
