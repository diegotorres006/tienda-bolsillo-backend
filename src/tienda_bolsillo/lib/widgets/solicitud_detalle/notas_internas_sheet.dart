import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/nota_interna_model.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';

/// Hilo de coordinación interna de la red sobre una Solicitud (Fase 3 /
/// HU-2b): dueño + sucursales activas, invisible para el cliente. Abrirlo
/// no depende de haber reclamado el pedido -- las notas ayudan a coordinar,
/// no son un prerequisito técnico del traslado (ni de ofertar).
Future<void> showNotasInternasSheet(BuildContext context, int solicitudId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (_) => _NotasInternasSheet(solicitudId: solicitudId),
  );
}

class _NotasInternasSheet extends StatefulWidget {
  final int solicitudId;

  const _NotasInternasSheet({required this.solicitudId});

  @override
  State<_NotasInternasSheet> createState() => _NotasInternasSheetState();
}

class _NotasInternasSheetState extends State<_NotasInternasSheet> {
  late final SolicitudService _service;
  final _mensajeController = TextEditingController();
  Future<List<NotaInterna>>? _future;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _service = SolicitudService();
    _load();
  }

  void _load() {
    setState(() {
      _future = _service.getRequestNotes(widget.solicitudId);
    });
  }

  @override
  void dispose() {
    _mensajeController.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final mensaje = _mensajeController.text.trim();
    if (mensaje.isEmpty || _enviando) return;

    setState(() => _enviando = true);
    try {
      await _service.addRequestNote(widget.solicitudId, mensaje);
      _mensajeController.clear();
      _load();
    } on SolicitudException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing16),
                vertical: AppTheme.scale(context, AppTheme.spacing12),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.stickyNote, color: AppTheme.primaryColor),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  Expanded(
                    child: Text(
                      'Notas internas de tu red',
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 16),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.border),
            Expanded(
              child: FutureBuilder<List<NotaInterna>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.primaryColor,
                      ),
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

                  final notas = snapshot.data ?? [];
                  if (notas.isEmpty) {
                    return Center(
                      child: Text(
                        'Nadie ha escrito todavía. Pregunta si otra sucursal '
                        'tiene lo que este pedido necesita.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: EdgeInsets.all(
                      AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    itemCount: notas.length,
                    itemBuilder: (context, index) =>
                        _NotaTile(nota: notas[index]),
                  );
                },
              ),
            ),
            Divider(height: 1, color: AppTheme.border),
            Padding(
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _mensajeController,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        hintText: 'Escribe una nota para tu red...',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _enviar(),
                    ),
                  ),
                  SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                  IconButton(
                    icon: _enviando
                        ? SizedBox(
                            width: AppTheme.scale(context, 20),
                            height: AppTheme.scale(context, 20),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.primaryColor,
                            ),
                          )
                        : const Icon(
                            LucideIcons.send,
                            color: AppTheme.primaryColor,
                          ),
                    onPressed: _enviando ? null : _enviar,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotaTile extends StatelessWidget {
  final NotaInterna nota;

  const _NotaTile({required this.nota});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing12),
      ),
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.borderRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                nota.autorNombre,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppTheme.scaleText(context, 13),
                  color: AppTheme.primaryColor,
                ),
              ),
              const Spacer(),
              Text(
                _formatHora(nota.createdAt),
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 11),
                  color: AppTheme.textTertiary,
                ),
              ),
            ],
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
          Text(
            nota.mensaje,
            style: TextStyle(fontSize: AppTheme.scaleText(context, 14)),
          ),
        ],
      ),
    );
  }

  String _formatHora(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
