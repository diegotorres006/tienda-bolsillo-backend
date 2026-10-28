import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/traspaso_model.dart';
import 'package:tienda_bolsillo/service/traspaso_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/live_ticker.dart';

/// Bandeja de traslados propuestos por otro local de la misma red (Fase 4 /
/// HU-2c). Una cuenta delegada solo ve lo que le corresponde a su propio
/// local; el dueño ve toda su red.
class TrasladosPendientesScreen extends StatefulWidget {
  const TrasladosPendientesScreen({super.key});

  @override
  State<TrasladosPendientesScreen> createState() =>
      _TrasladosPendientesScreenState();
}

class _TrasladosPendientesScreenState extends State<TrasladosPendientesScreen> {
  late final TraspasoService _service;
  Future<List<Traspaso>>? _future;
  int? _procesandoId;

  @override
  void initState() {
    super.initState();
    _service = TraspasoService();
    _load();
  }

  void _load() {
    setState(() {
      _future = _service.listarPendientes();
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _confirmar(Traspaso t) async {
    setState(() => _procesandoId = t.id);
    try {
      await _service.ackTraspaso(t.id);
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'Traslado confirmado',
        message: '${t.solicitudTitulo} ya está en tu bandeja de pedidos.',
      );
      _load();
    } on TraspasoException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo confirmar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _procesandoId = null);
    }
  }

  Future<void> _declinar(Traspaso t) async {
    final confirmado = await AppDialog.confirm(
      context,
      title: 'Declinar traslado',
      message: 'Se propondrá de inmediato al siguiente local de la cadena.',
      confirmLabel: 'Declinar',
    );
    if (!confirmado) return;

    setState(() => _procesandoId = t.id);
    try {
      await _service.declinarTraspaso(t.id);
      _load();
    } on TraspasoException catch (e) {
      if (!mounted) return;
      await AppDialog.blocked(
        context,
        title: 'No se pudo declinar',
        message: e.message,
      );
    } finally {
      if (mounted) setState(() => _procesandoId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Traslados pendientes'),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: FutureBuilder<List<Traspaso>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Text(
                '${snapshot.error}',
                style: const TextStyle(color: AppTheme.errorColor),
              ),
            );
          }

          final traspasos = snapshot.data ?? [];
          if (traspasos.isEmpty) {
            return Center(
              child: Text(
                'No tienes traslados esperando confirmación.',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.all(
              AppTheme.scale(context, AppTheme.spacing16),
            ),
            itemCount: traspasos.length,
            separatorBuilder: (_, _) =>
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            itemBuilder: (context, index) {
              final t = traspasos[index];
              final procesando = _procesandoId == t.id;
              return Container(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing16),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.white,
                  border: Border.all(color: AppTheme.border),
                  borderRadius: BorderRadius.circular(AppTheme.borderRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.solicitudTitulo,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: AppTheme.scaleText(context, 15),
                            ),
                          ),
                        ),
                        if (t.ofertaId != null)
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: AppTheme.scale(
                                context,
                                AppTheme.spacing6,
                              ),
                              vertical: AppTheme.scale(
                                context,
                                AppTheme.spacing2,
                              ),
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSubtle,
                              borderRadius: BorderRadius.circular(
                                AppTheme.borderRadiusSmall,
                              ),
                            ),
                            child: Text(
                              'Oferta enviada',
                              style: TextStyle(
                                fontSize: AppTheme.scaleText(context, 11),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    Text(
                      'Trasladado por ${t.origenLocalNombre}',
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    // Un solo LiveTicker para el texto y los botones: al
                    // vencer, el countdown local ("Por vencer...") ya
                    // anticipa lo que el backend va a rechazar (el job de
                    // escalamiento corre cada 60s y puede haber movido este
                    // traslado a otro local mientras tanto) -- sin
                    // deshabilitarlos acá, el usuario le pegaba a un botón
                    // que solo iba a devolver un 409.
                    LiveTicker(
                      interval: const Duration(seconds: 1),
                      builder: (_) {
                        final restante = t.tiempoRestante;
                        final vencido = restante.isNegative;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vencido
                                  ? 'Por vencer...'
                                  : 'Vence en ${restante.inMinutes}m ${restante.inSeconds % 60}s',
                              style: TextStyle(
                                color: vencido
                                    ? AppTheme.errorColor
                                    : AppTheme.warningColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing12,
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: CustomButton(
                                    text: 'Confirmar',
                                    isLoading: procesando,
                                    onPressed: vencido
                                        ? null
                                        : () => _confirmar(t),
                                  ),
                                ),
                                SizedBox(
                                  width: AppTheme.scale(
                                    context,
                                    AppTheme.spacing8,
                                  ),
                                ),
                                Expanded(
                                  child: CustomButton(
                                    text: 'Declinar',
                                    variant: ButtonVariant.secondary,
                                    isLoading: procesando,
                                    onPressed: vencido
                                        ? null
                                        : () => _declinar(t),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
