import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/widgets/cuenta/cuenta_form_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/simple_app_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CuentasUsuarioScreen extends StatefulWidget {
  const CuentasUsuarioScreen({super.key});

  @override
  State<CuentasUsuarioScreen> createState() => _CuentasUsuarioScreenState();
}

class _CuentasUsuarioScreenState extends State<CuentasUsuarioScreen> {
  final _cuentaService = CuentaService();
  bool _loading = true;
  List<CuentaInfo> _cuentas = [];

  @override
  void initState() {
    super.initState();
    _fetchCuentas();
  }

  Future<void> _fetchCuentas() async {
    setState(() => _loading = true);
    try {
      final usuarioId = SessionService().userId;
      if (usuarioId == null) throw Exception('No hay usuario autenticado');
      // Un proveedor necesita ver también las cuentas PENDIENTE_VERIFICACION/
      // RECHAZADA que agregó -- un cliente no tiene ese concepto (sus
      // cuentas siempre nacen ACTIVAS).
      final cuentas = await _cuentaService.getCuentasByUsuario(
        usuarioId,
        incluirPendientes: SessionService().isProveedor,
      );
      if (!mounted) return;
      setState(() {
        _cuentas = cuentas;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppDialog.blocked(
        context,
        title: 'Error de carga',
        message: 'No se pudo cargar las cuentas: $e',
      );
    }
  }

  Future<void> _abrirFormulario({CuentaInfo? cuenta}) async {
    final result = await CuentaFormSheet.show(context, cuenta: cuenta);
    if (!mounted) return;
    if (result == true) _fetchCuentas();
  }

  Future<void> _confirmarEliminar(CuentaInfo cuenta) async {
    final confirm = await AppDialog.confirm(
      context,
      title: 'Eliminar cuenta',
      message:
          '¿Estás seguro de eliminar la cuenta de ${cuenta.banco?.nombreBanco ?? 'banco'} '
          'terminada en ${cuenta.numeroCuenta.substring(cuenta.numeroCuenta.length > 4 ? cuenta.numeroCuenta.length - 4 : 0)}?',
      confirmLabel: 'Eliminar',
    );
    if (confirm != true || !mounted) return;
    try {
      await _cuentaService.deleteCuenta(cuenta.id);
      if (!mounted) return;
      _fetchCuentas();
      AppDialog.success(
        context,
        title: 'Cuenta eliminada',
        message: 'La cuenta bancaria ha sido eliminada correctamente.',
      );
    } catch (e) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error al eliminar',
        message: 'No se pudo eliminar la cuenta: $e',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: const SimpleAppBar(title: 'Cuentas bancarias'),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : RefreshIndicator(
              color: AppTheme.primaryColor,
              onRefresh: _fetchCuentas,
              child: _cuentas.isEmpty
                  ? _buildEmptyState()
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        AppTheme.scale(context, AppTheme.spacing16),
                        AppTheme.scale(context, AppTheme.spacing16),
                        AppTheme.scale(context, AppTheme.spacing16),
                        AppTheme.scale(context, 100),
                      ),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _cuentas.length,
                      separatorBuilder: (_, _) => SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing10),
                      ),
                      itemBuilder: (_, i) => _CuentaCard(
                        cuenta: _cuentas[i],
                        onEditar: () => _abrirFormulario(cuenta: _cuentas[i]),
                        onEliminar: () => _confirmarEliminar(_cuentas[i]),
                      ),
                    ),
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _abrirFormulario(),
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: AppTheme.white,
        child: const Icon(LucideIcons.plus),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing24),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.landmark,
                  size: AppTheme.icon48,
                  color: AppTheme.primaryColor,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              Text(
                'Sin cuentas registradas',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 16),
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                'Agrega una cuenta bancaria\npara recibir tus pagos.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 14),
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CuentaCard extends StatelessWidget {
  final CuentaInfo cuenta;
  final VoidCallback onEditar;
  final VoidCallback onEliminar;

  const _CuentaCard({
    required this.cuenta,
    required this.onEditar,
    required this.onEliminar,
  });

  @override
  Widget build(BuildContext context) {
    final nombreBanco = cuenta.banco?.nombreBanco.isNotEmpty == true
        ? cuenta.banco!.nombreBanco
        : 'Banco';
    final inicial = nombreBanco[0].toUpperCase();

    return InkWell(
      onTap: onEditar,
      borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.white,
          borderRadius: BorderRadius.circular(AppTheme.inputFieldBorderRadius),
          border: Border.all(color: AppTheme.border),
          boxShadow: AppTheme.shadowSmall,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
            vertical: AppTheme.scale(context, AppTheme.spacing14),
          ),
          child: Row(
            children: [
              // Ícono banco
              Container(
                width: AppTheme.scale(context, 44),
                height: AppTheme.scale(context, 44),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(AppTheme.radius8),
                ),
                child: Center(
                  child: Text(
                    inicial,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 18),
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryColor,
                    ),
                  ),
                ),
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing14)),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombreBanco,
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 15),
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    Text(
                      cuenta.numeroCuenta,
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 13),
                        color: AppTheme.textSecondary,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    Row(
                      children: [
                        _Badge(cuenta.tipoCuentaLabel),
                        SizedBox(
                          width: AppTheme.scale(context, AppTheme.spacing6),
                        ),
                        Expanded(
                          child: Text(
                            cuenta.nombreTitular,
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              color: AppTheme.textSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (cuenta.estado != 'ACTIVO') ...[
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      _EstadoCuentaBadge(cuenta.estado),
                    ],
                  ],
                ),
              ),

              // Eliminar + chevron
              _IconAction(
                icon: LucideIcons.trash2,
                color: AppTheme.errorColor,
                onTap: onEliminar,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing2)),
              Icon(
                LucideIcons.chevronRight,
                color: AppTheme.textTertiary,
                size: AppTheme.icon20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstadoCuentaBadge extends StatelessWidget {
  final String estado;
  const _EstadoCuentaBadge(this.estado);

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (estado) {
      'PENDIENTE_VERIFICACION' => (AppTheme.warningColor, 'En revisión'),
      'RECHAZADA' => (AppTheme.errorColor, 'Rechazada'),
      _ => (AppTheme.textTertiary, estado),
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing7),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.radius5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 11),
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  const _Badge(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing7),
        vertical: AppTheme.scale(context, AppTheme.spacing2),
      ),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radius5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w600,
          color: AppTheme.primaryColor,
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _IconAction({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius6),
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing6)),
        child: Icon(icon, size: AppTheme.icon20, color: color),
      ),
    );
  }
}
