import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/models/chat_model.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/screens/buscar_producto_screen.dart';
import 'package:tienda_bolsillo/screens/crear_oferta_screen.dart';
import 'package:tienda_bolsillo/service/call_service.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tienda_bolsillo/service/image_compression_service.dart';
import 'package:tienda_bolsillo/utils/image_policy.dart';
import 'package:tienda_bolsillo/service/moderacion_service.dart';
import 'package:tienda_bolsillo/service/oferta_service.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/service/transaccion_service.dart';
import 'package:tienda_bolsillo/widgets/app_bottom_sheet.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/app_image_viewer.dart';
import 'package:tienda_bolsillo/widgets/calls/calls.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

final _currencyFmt = NumberFormat.currency(locale: 'es_EC', symbol: '\$');

enum _MenuAccion { reportar, bloquear, desbloquear }

class ConversacionScreen extends StatefulWidget {
  final ConversacionModel conversacion;

  const ConversacionScreen({super.key, required this.conversacion});

  @override
  State<ConversacionScreen> createState() => _ConversacionScreenState();
}

class _ConversacionScreenState extends State<ConversacionScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _focusNode = FocusNode();

  late ChatService _chatService;
  late CallService _callService;
  final ModeracionService _moderacionService = ModeracionService();
  late ConversacionModel _conv;
  bool _showScrollFab = false;
  bool _hadActiveCall = false;
  bool _pickingImages = false;
  List<Uint8List> _pendingImages = [];
  bool _bloqueadoPorMi = false;
  bool _meBloqueo = false;
  bool _bloqueoRequiereMotivo = false;

  @override
  void initState() {
    super.initState();
    _conv = widget.conversacion;
    _chatService = context.read<ChatService>();
    _callService = context.read<CallService>();

    _chatService.clearActiveChat();

    _scrollController.addListener(_onScroll);
    _chatService.addListener(_onChatUpdated);
    _callService.addListener(_onCallStateChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chatService
          .fetchMensajes(_conv.id, reset: true)
          .then((_) => _scrollToBottom(animated: false));
      _chatService.subscribeToChat(_conv.id);
      _chatService.markRead(_conv.id);
    });
    _cargarEstadoBloqueo();
  }

  Future<void> _cargarEstadoBloqueo() async {
    try {
      final estado = await _moderacionService.estadoBloqueo(_conv.id);
      if (!mounted) return;
      setState(() {
        _bloqueadoPorMi = estado.bloqueadoPorMi;
        _meBloqueo = estado.meBloqueo;
        _bloqueoRequiereMotivo = estado.requiereMotivo;
      });
    } catch (_) {
      // Silencioso: si falla, el envío igual queda protegido del lado del
      // backend (403), esto solo afecta si se muestra el aviso de bloqueo.
    }
  }

  @override
  void dispose() {
    _chatService.removeListener(_onChatUpdated);
    _callService.removeListener(_onCallStateChanged);
    _chatService.unsubscribeFromChat();
    _moderacionService.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onCallStateChanged() {
    final hasActive = _callService.hasActiveCall;
    if (_hadActiveCall && !hasActive) {
      // La llamada terminó: refrescar para mostrar el resultado en la burbuja CALL
      _chatService
          .fetchMensajes(_conv.id, reset: true)
          .then((_) => _scrollToBottom(animated: false));
    }
    _hadActiveCall = hasActive;
  }

  void _onChatUpdated() {
    final msgs = _chatService.mensajes;
    if (msgs.isNotEmpty) {
      // Solo auto-scroll si estamos cerca del fondo
      final atBottom =
          !_scrollController.hasClients ||
          _scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 120;
      if (atBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      }
    }
  }

  void _onScroll() {
    if (!mounted) return;
    if (!_scrollController.hasClients) return;
    final atTop =
        _scrollController.position.pixels <=
        _scrollController.position.minScrollExtent + 60;
    final nearBottom =
        _scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200;

    if (atTop &&
        _chatService.hasMoreMensajes &&
        !_chatService.loadingMensajes) {
      _chatService.fetchMensajes(_conv.id);
    }

    final shouldShow = !nearBottom;
    if (shouldShow != _showScrollFab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _showScrollFab = shouldShow);
      });
    }
  }

  Future<void> _sendMessage() async {
    final text = _inputController.text.trim();
    final images = List<Uint8List>.from(_pendingImages);
    if (text.isEmpty && images.isEmpty) return;

    _inputController.clear();
    setState(() => _pendingImages = []);
    _focusNode.requestFocus();

    // Enviar imágenes primero, una por una
    for (final bytes in images) {
      await _chatService.sendImageMessage(_conv.id, bytes);
    }
    // Luego texto si hay
    if (text.isNotEmpty) {
      await _chatService.sendMessage(_conv.id, text);
    }
    _scrollToBottom();
  }

  void _scrollToBottom({bool animated = true}) {
    if (!mounted) return;
    if (_scrollController.hasClients) {
      final max = _scrollController.position.maxScrollExtent;
      if (animated) {
        _scrollController.animateTo(
          max,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(max);
      }
    } else {
      // Lista aún no montada — esperar al siguiente frame
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToBottom(animated: animated),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: _buildAppBar(),
      body: Stack(
        children: [
          Column(
            children: [
              if (_conv.estaBloqueada) _buildBlockedBanner(),
              Expanded(
                child: Container(
                  color: AppTheme.surfaceSubtle,
                  child: _buildMessageList(),
                ),
              ),
              _buildInputSection(),
            ],
          ),
          if (_showScrollFab)
            Positioned(
              bottom: AppTheme.scale(context, 80),
              right: AppTheme.scale(context, AppTheme.spacing16),
              child: _ScrollDownFab(onTap: _scrollToBottom),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    final nombre = _conv.nombreInterlocutor;
    final inicial = nombre.isNotEmpty ? nombre[0].toUpperCase() : '?';
    // Solo el CLIENTE puede iniciar llamadas
    final puedeIniciarLlamada =
        _conv.miRol == 'CLIENTE' &&
        _conv.estaActiva &&
        !_bloqueadoPorMi &&
        !_meBloqueo;

    return AppBar(
      backgroundColor: AppTheme.white,
      foregroundColor: AppTheme.textPrimary,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      leadingWidth: 40,
      leading: IconButton(
        icon: const Icon(LucideIcons.chevronLeft),
        tooltip: 'Volver',
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(height: 1, color: AppTheme.border),
      ),
      title: Row(
        children: [
          UserAvatar(initials: inicial, radius: AppTheme.scale(context, 18)),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          Expanded(
            child: Text(
              nombre,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 15),
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      actions: [
        Padding(
          padding: EdgeInsets.only(
            right: AppTheme.scale(context, AppTheme.spacing8),
          ),
          child: _ContextCard(conv: _conv),
        ),
        if (puedeIniciarLlamada && _conv.proveedorUsuarioId != null)
          Padding(
            padding: EdgeInsets.only(
              right: AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: Tooltip(
              message: 'Videollamada',
              child: CallIconButton(
                proveedorUsuarioId: _conv.proveedorUsuarioId!,
                proveedorName: _conv.proveedorNombre,
                conversacionId: _conv.id,
              ),
            ),
          ),
        PopupMenuButton<_MenuAccion>(
          icon: const Icon(LucideIcons.moreVertical),
          tooltip: 'Más opciones',
          onSelected: _onMenuAccion,
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: _MenuAccion.reportar,
              child: Text('Reportar usuario'),
            ),
            PopupMenuItem(
              value: _bloqueadoPorMi
                  ? _MenuAccion.desbloquear
                  : _MenuAccion.bloquear,
              child: Text(
                _bloqueadoPorMi ? 'Desbloquear usuario' : 'Bloquear usuario',
                style: const TextStyle(color: AppTheme.errorColor),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _onMenuAccion(_MenuAccion accion) async {
    switch (accion) {
      case _MenuAccion.reportar:
        await _mostrarReportar();
        break;
      case _MenuAccion.bloquear:
        await _confirmarBloquear();
        break;
      case _MenuAccion.desbloquear:
        await _desbloquear();
        break;
    }
  }

  Future<void> _confirmarBloquear() async {
    // El estado puede haber cambiado desde que se abrió el chat (un pago que
    // se validó, una entrega que cerró): se confirma antes de decidir si hace
    // falta pedir el motivo.
    await _cargarEstadoBloqueo();
    if (!mounted) return;

    final nombre = _conv.nombreInterlocutor;
    final requiereMotivo = _bloqueoRequiereMotivo;
    final confirmado = await AppDialog.confirm(
      context,
      title: 'Bloquear usuario',
      message: requiereMotivo
          ? '¿Bloquear a $nombre? Tienen un pedido en curso: el bloqueo se '
                'aplica de inmediato, pero tendrás que indicar un motivo y '
                'nuestro equipo revisará el caso. No podrán enviarse mensajes '
                'ni llamarse mientras dure el bloqueo.'
          : '¿Bloquear a $nombre? No podrán enviarse mensajes en ninguna '
                'conversación mientras dure el bloqueo. Puedes desbloquear más '
                'tarde desde este mismo menú.',
      confirmLabel: requiereMotivo ? 'Continuar' : 'Bloquear',
    );
    if (!confirmado || !mounted) return;

    MotivoReporte? motivo;
    if (requiereMotivo) {
      motivo = await _pedirMotivo('¿Por qué bloqueas a este usuario?');
      if (motivo == null || !mounted) return;
    }

    try {
      await _moderacionService.bloquear(_conv.id, motivo: motivo);
      if (!mounted) return;
      setState(() {
        _bloqueadoPorMi = true;
        _bloqueoRequiereMotivo = false;
      });
    } on ModeracionException catch (e) {
      if (!mounted) return;
      // Si falló porque el estado cambió (p. ej. ahora sí hay un pedido en
      // curso), se refresca para que el próximo intento pida el motivo.
      _cargarEstadoBloqueo();
      await AppDialog.success(
        context,
        title: 'No se pudo bloquear',
        message: e.message,
      );
    }
  }

  Future<void> _desbloquear() async {
    try {
      await _moderacionService.desbloquear(_conv.id);
      if (!mounted) return;
      setState(() => _bloqueadoPorMi = false);
    } on ModeracionException catch (e) {
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'No se pudo desbloquear',
        message: e.message,
      );
    }
  }

  /// Hoja para elegir el motivo (reportar, o bloquear con un pedido en curso).
  /// Devuelve null si el usuario la cierra sin elegir.
  Future<MotivoReporte?> _pedirMotivo(String titulo) {
    return showModalBottomSheet<MotivoReporte>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AppBottomSheet(
        title: titulo,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in MotivoReporte.values)
              ListTile(
                title: Text(m.label),
                onTap: () => Navigator.pop(ctx, m),
              ),
            SizedBox(height: MediaQuery.of(ctx).padding.bottom),
          ],
        ),
      ),
    );
  }

  Future<void> _mostrarReportar() async {
    final motivo = await _pedirMotivo('¿Por qué reportas a este usuario?');
    if (motivo == null || !mounted) return;

    try {
      await _moderacionService.reportar(_conv.id, motivo);
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'Reporte enviado',
        message: 'Gracias, nuestro equipo va a revisarlo.',
      );
    } on ModeracionException catch (e) {
      if (!mounted) return;
      await AppDialog.success(
        context,
        title: 'No se pudo enviar el reporte',
        message: e.message,
      );
    }
  }

  Widget _buildBlockedBanner() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
        vertical: AppTheme.scale(context, AppTheme.spacing10),
      ),
      decoration: BoxDecoration(
        color: AppTheme.warningBackground,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Icon(
            LucideIcons.lock,
            size: AppTheme.icon15,
            color: AppTheme.warningColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Expanded(
            child: Text(
              'Esta conversación ya no está disponible.',
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.warningColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList() {
    return Consumer<ChatService>(
      builder: (context, svc, _) {
        if (svc.loadingMensajes && svc.mensajes.isEmpty) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.primaryColor),
          );
        }

        if (svc.mensajes.isEmpty) {
          return _buildEmptyChatWithBg();
        }

        final extraItems = svc.loadingMensajes ? 1 : 0;
        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing14),
            vertical: AppTheme.scale(context, AppTheme.spacing12),
          ),
          itemCount: svc.mensajes.length + extraItems,
          itemBuilder: (context, index) {
            if (index == 0 && svc.loadingMensajes) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing8),
                  ),
                  child: SizedBox(
                    width: AppTheme.scale(context, 20),
                    height: AppTheme.scale(context, 20),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
            }
            final msgIndex = svc.loadingMensajes ? index - 1 : index;
            final msg = svc.mensajes[msgIndex];
            final prev = msgIndex > 0 ? svc.mensajes[msgIndex - 1] : null;
            final next = msgIndex < svc.mensajes.length - 1
                ? svc.mensajes[msgIndex + 1]
                : null;

            final showDate =
                msgIndex == 0 || !_sameDay(prev?.enviadoAt, msg.enviadoAt);

            // Agrupar burbujas consecutivas del mismo remitente
            // CALL y EVENT siempre rompen el grupo (son mensajes sistema centrados)
            final isSysType =
                msg.tipoContenido == 'CALL' || msg.tipoContenido == 'EVENT';
            final isFirstInGroup =
                isSysType ||
                prev == null ||
                prev.remitenteTipo != msg.remitenteTipo ||
                prev.tipoContenido == 'CALL' ||
                prev.tipoContenido == 'EVENT';
            final isLastInGroup =
                isSysType ||
                next == null ||
                next.remitenteTipo != msg.remitenteTipo ||
                next.tipoContenido == 'CALL' ||
                next.tipoContenido == 'EVENT';

            return Column(
              children: [
                if (showDate) _buildDateSeparator(msg.enviadoAt),
                _buildBubble(
                  msg,
                  isFirstInGroup: isFirstInGroup,
                  isLastInGroup: isLastInGroup,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyChatWithBg() {
    return _buildEmptyChat();
  }

  Widget _buildEmptyChat() {
    final isCliente = SessionService().isClienteFinal;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(AppTheme.scale(context, 32)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: AppTheme.scale(context, 72),
              height: AppTheme.scale(context, 72),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.messageCircle,
                size: AppTheme.icon32,
                color: AppTheme.primaryColor.withValues(alpha: 0.5),
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            Text(
              isCliente ? 'Inicia la conversación' : 'Esperando al cliente...',
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 16),
                fontWeight: FontWeight.w600,
                color: AppTheme.overlayStrong,
              ),
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              isCliente
                  ? 'Escribe un mensaje para comenzar.'
                  : 'El cliente debe iniciar el chat.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 13),
                color: AppTheme.overlayMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateSeparator(DateTime? dt) {
    if (dt == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Divider(color: AppTheme.black.withValues(alpha: 0.1)),
          ),
          Container(
            margin: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing10),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing12),
              vertical: AppTheme.scale(context, AppTheme.spacing4),
            ),
            decoration: BoxDecoration(
              color: AppTheme.black.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
            ),
            child: Text(
              _formatDateLabel(dt),
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.overlayMedium,
              ),
            ),
          ),
          Expanded(
            child: Divider(color: AppTheme.black.withValues(alpha: 0.1)),
          ),
        ],
      ),
    );
  }

  Widget _buildImageBubble(
    MensajeModel msg, {
    required bool isFirstInGroup,
    required bool isLastInGroup,
  }) {
    final esMio = msg.remitenteTipo == _conv.miRol;
    const r = Radius.circular(18);
    const rSmall = Radius.circular(4);
    final borderRadius = esMio
        ? BorderRadius.only(
            topLeft: r,
            topRight: isFirstInGroup ? r : rSmall,
            bottomLeft: r,
            bottomRight: rSmall,
          )
        : BorderRadius.only(
            topLeft: isFirstInGroup ? r : rSmall,
            topRight: r,
            bottomLeft: rSmall,
            bottomRight: r,
          );

    return Padding(
      padding: EdgeInsets.only(
        bottom: isLastInGroup
            ? AppTheme.scale(context, AppTheme.spacing6)
            : AppTheme.scale(context, AppTheme.spacing2),
        top: isFirstInGroup ? AppTheme.scale(context, AppTheme.spacing2) : 0,
      ),
      child: Row(
        mainAxisAlignment: esMio
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!esMio) ...[
            SizedBox(
              width: AppTheme.scale(context, 28),
              child: isLastInGroup
                  ? UserAvatar(
                      initials: _conv.nombreInterlocutor.isNotEmpty
                          ? _conv.nombreInterlocutor[0].toUpperCase()
                          : '?',
                      radius: AppTheme.scale(context, 12),
                    )
                  : null,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.65,
            ),
            child: Column(
              crossAxisAlignment: esMio
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                FutureBuilder<Uint8List?>(
                  // La imagen se pide por su id; el servicio la sirve de
                  // memoria si este dispositivo fue quien la mandó.
                  future: _chatService.imagenDeMensaje(msg.id),
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return ClipRRect(
                        borderRadius: borderRadius,
                        child: _buildImageLoading(),
                      );
                    }
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: bytes != null
                          ? () => AppImageViewer.showMemory(context, bytes)
                          : null,
                      child: ClipRRect(
                        borderRadius: borderRadius,
                        child: bytes != null
                            ? _buildImageThumbnail(bytes)
                            : _buildImageError(),
                      ),
                    );
                  },
                ),
                if (msg.contenido != null && msg.contenido!.isNotEmpty)
                  Container(
                    margin: EdgeInsets.only(
                      top: AppTheme.scale(context, AppTheme.spacing2),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: AppTheme.scale(context, AppTheme.spacing12),
                      vertical: AppTheme.scale(context, AppTheme.spacing6),
                    ),
                    decoration: BoxDecoration(
                      color: esMio ? AppTheme.primaryColor : AppTheme.white,
                      borderRadius: BorderRadius.only(
                        bottomLeft: rSmall,
                        bottomRight: rSmall,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.black.withValues(alpha: 0.06),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Text(
                      msg.contenido!,
                      style: TextStyle(
                        color: esMio ? AppTheme.white : AppTheme.textPrimary,
                        fontSize: AppTheme.scaleText(context, 14),
                      ),
                    ),
                  ),
                if (isLastInGroup)
                  Padding(
                    padding: EdgeInsets.only(
                      top: AppTheme.scale(context, AppTheme.spacing3),
                      left: AppTheme.scale(context, AppTheme.spacing4),
                      right: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(msg.enviadoAt),
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.overlayMedium,
                          ),
                        ),
                        if (esMio) ...[
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing3),
                          ),
                          Icon(
                            msg.esLeido
                                ? LucideIcons.checkCheck
                                : LucideIcons.check,
                            size: AppTheme.icon13,
                            color: msg.esLeido
                                ? AppTheme.secondaryColor
                                : AppTheme.overlayMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (esMio)
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
        ],
      ),
    );
  }

  Widget _buildImageThumbnail(Uint8List bytes) {
    return SizedBox(
      width: AppTheme.scale(context, 220),
      height: AppTheme.scale(context, 200),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            bytes,
            fit: BoxFit.cover,
            frameBuilder: (_, child, frame, wasSyncLoaded) {
              if (wasSyncLoaded || frame != null) return child;
              return _buildImageSkeleton();
            },
            errorBuilder: (_, _, _) => _buildImageError(),
          ),
          Positioned(
            bottom: AppTheme.scale(context, AppTheme.spacing6),
            right: AppTheme.scale(context, AppTheme.spacing6),
            child: Container(
              padding: EdgeInsets.all(
                AppTheme.scale(context, AppTheme.spacing4),
              ),
              decoration: BoxDecoration(
                color: AppTheme.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppTheme.radius4),
              ),
              child: const Icon(
                LucideIcons.fullscreen,
                color: AppTheme.white,
                size: AppTheme.icon16,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageSkeleton() {
    return Container(
      width: AppTheme.scale(context, 220),
      height: AppTheme.scale(context, 200),
      color: AppTheme.border,
      child: Center(
        child: SizedBox(
          width: AppTheme.scale(context, 24),
          height: AppTheme.scale(context, 24),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }

  Widget _buildImageLoading() {
    return Container(
      width: AppTheme.scale(context, 200),
      height: AppTheme.scale(context, 200),
      color: AppTheme.surfaceSubtle,
      child: const Center(
        child: CircularProgressIndicator(
          color: AppTheme.primaryColor,
          strokeWidth: 2,
        ),
      ),
    );
  }

  Widget _buildImageError() {
    return Container(
      width: AppTheme.scale(context, 220),
      height: AppTheme.scale(context, 120),
      color: AppTheme.border,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            LucideIcons.imageOff,
            color: AppTheme.overlayFaint,
            size: AppTheme.icon32,
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
          Text(
            'No se pudo cargar',
            style: TextStyle(
              color: AppTheme.overlayMedium,
              fontSize: AppTheme.scaleText(context, 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallBubble(MensajeModel msg) {
    Map<String, dynamic> data = {};
    try {
      if (msg.contenido != null) {
        data = jsonDecode(msg.contenido!) as Map<String, dynamic>;
      }
    } catch (_) {}

    final estado = data['estado'] as String? ?? 'en_curso';
    final duracionS = data['duracion_s'] as int?;

    final IconData icon;
    final Color color;
    final String label;
    final String? sublabel;

    final esCliente = _conv.miRol == 'CLIENTE';

    switch (estado) {
      case 'completada':
        icon = LucideIcons.video;
        color = AppTheme.secondaryColor;
        label = 'Videollamada';
        sublabel = duracionS != null ? _formatCallDuration(duracionS) : null;
      case 'sin_contestar':
        icon = LucideIcons.phoneMissed;
        color = AppTheme.primaryColor;
        label = esCliente ? 'Sin respuesta' : 'Llamada perdida';
        sublabel = esCliente
            ? 'El negocio no contestó'
            : 'No pudiste contestar';
      case 'rechazada':
        icon = LucideIcons.phoneOff;
        color = AppTheme.primaryColor;
        label = 'Llamada rechazada';
        sublabel = null;
      default: // en_curso
        icon = LucideIcons.video;
        color = AppTheme.secondaryColor;
        label = 'Videollamada en curso';
        sublabel = null;
    }

    return _buildSystemBubble(
      icon: icon,
      color: color,
      label: label,
      sublabel: sublabel,
      time: _formatTime(msg.enviadoAt),
    );
  }

  String _formatCallDuration(int seconds) {
    if (seconds < 60) return '$seconds s';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return s == 0 ? '$m min' : '$m min $s s';
  }

  Widget _buildEventBubble(MensajeModel msg) {
    Map<String, dynamic> data = {};
    try {
      if (msg.contenido != null) {
        data = jsonDecode(msg.contenido!) as Map<String, dynamic>;
      }
    } catch (_) {}

    final event = data['event'] as String? ?? '';
    final esSolicitud = event == 'solicitud_actualizada';

    return _buildSystemBubble(
      icon: esSolicitud ? LucideIcons.clipboardCheck : LucideIcons.store,
      color: esSolicitud ? AppTheme.primaryColor : AppTheme.secondaryColor,
      label: esSolicitud ? 'Pedido actualizado' : 'Oferta actualizada',
      sublabel: esSolicitud
          ? 'El cliente modificó el pedido'
          : 'El negocio actualizó la oferta',
      time: _formatTime(msg.enviadoAt),
    );
  }

  /// Widget base compartido por CALL y EVENT. Diseño compacto en línea.
  Widget _buildSystemBubble({
    required IconData icon,
    required Color color,
    required String label,
    String? sublabel,
    String? time,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing4),
        horizontal: AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing12),
            vertical: AppTheme.scale(context, AppTheme.spacing7),
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
            border: Border.all(color: color.withValues(alpha: 0.35), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: AppTheme.icon15, color: color),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: label,
                        style: TextStyle(
                          fontSize: AppTheme.scaleText(context, 12),
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                      if (sublabel != null)
                        TextSpan(
                          text: '  $sublabel',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: color.withValues(alpha: 0.75),
                          ),
                        ),
                      if (time != null && time.isNotEmpty)
                        TextSpan(
                          text: '  $time',
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: color.withValues(alpha: 0.55),
                          ),
                        ),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(
    MensajeModel msg, {
    required bool isFirstInGroup,
    required bool isLastInGroup,
  }) {
    if (msg.tipoContenido == 'CALL') return _buildCallBubble(msg);
    if (msg.tipoContenido == 'EVENT') return _buildEventBubble(msg);
    if (msg.tipoContenido == 'IMAGE') {
      return _buildImageBubble(
        msg,
        isFirstInGroup: isFirstInGroup,
        isLastInGroup: isLastInGroup,
      );
    }

    final esMio = msg.remitenteTipo == _conv.miRol;
    const r = Radius.circular(18);
    const rSmall = Radius.circular(4);

    final borderRadius = esMio
        ? BorderRadius.only(
            topLeft: r,
            topRight: isFirstInGroup ? r : rSmall,
            bottomLeft: r,
            bottomRight: isLastInGroup ? rSmall : rSmall,
          )
        : BorderRadius.only(
            topLeft: isFirstInGroup ? r : rSmall,
            topRight: r,
            bottomLeft: isLastInGroup ? rSmall : rSmall,
            bottomRight: r,
          );

    return Padding(
      padding: EdgeInsets.only(
        bottom: isLastInGroup
            ? AppTheme.scale(context, AppTheme.spacing6)
            : AppTheme.scale(context, AppTheme.spacing2),
        top: isFirstInGroup ? AppTheme.scale(context, AppTheme.spacing2) : 0,
      ),
      child: Row(
        mainAxisAlignment: esMio
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!esMio) ...[
            SizedBox(
              width: AppTheme.scale(context, 28),
              child: isLastInGroup
                  ? UserAvatar(
                      initials: _conv.nombreInterlocutor.isNotEmpty
                          ? _conv.nombreInterlocutor[0].toUpperCase()
                          : '?',
                      radius: AppTheme.scale(context, 12),
                    )
                  : null,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing6)),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.70,
            ),
            child: Column(
              crossAxisAlignment: esMio
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppTheme.scale(context, AppTheme.spacing14),
                    vertical: AppTheme.scale(context, AppTheme.spacing9),
                  ),
                  decoration: BoxDecoration(
                    color: esMio ? AppTheme.primaryColor : AppTheme.white,
                    borderRadius: borderRadius,
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.black.withValues(alpha: 0.06),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Text(
                    msg.contenido ?? '',
                    style: TextStyle(
                      color: esMio ? AppTheme.white : AppTheme.textPrimary,
                      fontSize: AppTheme.scaleText(context, 14.5),
                      height: 1.4,
                    ),
                  ),
                ),
                if (isLastInGroup)
                  Padding(
                    padding: EdgeInsets.only(
                      top: AppTheme.scale(context, AppTheme.spacing3),
                      left: AppTheme.scale(context, AppTheme.spacing4),
                      right: AppTheme.scale(context, AppTheme.spacing4),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(msg.enviadoAt),
                          style: TextStyle(
                            fontSize: AppTheme.scaleText(context, 12),
                            color: AppTheme.overlayMedium,
                          ),
                        ),
                        if (esMio) ...[
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing3),
                          ),
                          Icon(
                            msg.esLeido
                                ? LucideIcons.checkCheck
                                : LucideIcons.check,
                            size: AppTheme.icon13,
                            color: msg.esLeido
                                ? AppTheme.secondaryColor
                                : AppTheme.overlayMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (esMio)
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
        ],
      ),
    );
  }

  Future<void> _pickImages() async {
    if (_pickingImages) return;

    final source = await showImageSourceSheet(context);
    if (source == null || !mounted) return;

    setState(() => _pickingImages = true);
    try {
      final PickedImages seleccion;
      if (source == ImageSource.gallery) {
        seleccion = await ImageCompressionService.pickMultiple(
          preset: ImagePreset.catalogo,
        );
      } else {
        final foto = await ImageCompressionService.pickOne(
          source: ImageSource.camera,
          preset: ImagePreset.catalogo,
        );
        seleccion = PickedImages(images: foto != null ? [foto] : []);
      }
      if (!mounted) return;

      if (seleccion.images.isNotEmpty) {
        setState(
          () => _pendingImages = [
            ..._pendingImages,
            ...seleccion.images.map((i) => i.bytes),
          ],
        );
      }
      if (seleccion.fallidas > 0) {
        final n = seleccion.fallidas;
        AppDialog.warn(
          context,
          title: 'Imágenes omitidas',
          message:
              '$n imagen${n > 1 ? 'es' : ''} no se pudo${n > 1 ? 'ieron' : ''} procesar. '
              'Intenta con otra${n > 1 ? 's' : ''}.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppDialog.blocked(
          context,
          title: 'Error de imágenes',
          message: 'Error al seleccionar imágenes: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _pickingImages = false);
    }
  }

  Widget _buildImagePreviewStrip() {
    if (_pendingImages.isEmpty) return const SizedBox.shrink();
    return Container(
      height: AppTheme.scale(context, 90),
      margin: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing8),
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _pendingImages.length,
        itemBuilder: (context, i) {
          final bytes = _pendingImages[i];
          return Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => AppImageViewer.showMemory(context, bytes),
                child: Container(
                  width: AppTheme.scale(context, 80),
                  height: AppTheme.scale(context, 80),
                  margin: EdgeInsets.only(
                    right: AppTheme.scale(context, AppTheme.spacing8),
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppTheme.radius8),
                    image: DecorationImage(
                      image: MemoryImage(bytes),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: AppTheme.scale(context, AppTheme.spacing4),
                child: GestureDetector(
                  onTap: () => setState(
                    () =>
                        _pendingImages = List.from(_pendingImages)..removeAt(i),
                  ),
                  child: Container(
                    width: AppTheme.scale(context, 20),
                    height: AppTheme.scale(context, 20),
                    decoration: const BoxDecoration(
                      color: AppTheme.overlayStrong,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.x,
                      size: AppTheme.icon12,
                      color: AppTheme.white,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildInputSection() {
    final isProveedor = SessionService().isProveedor;
    final puedeEscribir =
        _conv.estaActiva && (!isProveedor || _conv.iniciadaPorCliente);
    if (_bloqueadoPorMi) {
      return _buildLockedBar('Bloqueaste a este usuario');
    }
    if (_meBloqueo) {
      return _buildLockedBar('No puedes escribirle a este usuario');
    }
    if (_conv.estaBloqueada) {
      return _buildLockedBar('Conversación bloqueada');
    }
    if (isProveedor && !_conv.iniciadaPorCliente) {
      return _buildLockedBar('El cliente aún no ha iniciado el chat');
    }

    return Consumer<ChatService>(
      builder: (context, svc, _) => Container(
        decoration: BoxDecoration(
          color: AppTheme.white,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        padding: EdgeInsets.only(
          left: AppTheme.scale(context, AppTheme.spacing12),
          right: AppTheme.scale(context, AppTheme.spacing8),
          top: AppTheme.scale(context, AppTheme.spacing10),
          bottom:
              MediaQuery.of(context).padding.bottom +
              AppTheme.scale(context, AppTheme.spacing10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (svc.sendError != null)
              Padding(
                padding: EdgeInsets.only(
                  bottom: AppTheme.scale(context, AppTheme.spacing6),
                  left: AppTheme.scale(context, AppTheme.spacing4),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.circleAlert,
                      size: AppTheme.icon14,
                      color: AppTheme.errorColor,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
                    Expanded(
                      child: Text(
                        svc.sendError!,
                        style: TextStyle(
                          color: AppTheme.errorColor,
                          fontSize: AppTheme.scaleText(context, 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            _buildImagePreviewStrip(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                GestureDetector(
                  onTap: _pickingImages ? null : _pickImages,
                  child: Container(
                    width: AppTheme.scale(context, 38),
                    height: AppTheme.scale(context, 38),
                    margin: EdgeInsets.only(
                      right: AppTheme.scale(context, AppTheme.spacing6),
                      bottom: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      shape: BoxShape.circle,
                    ),
                    child: _pickingImages
                        ? Padding(
                            padding: EdgeInsets.all(
                              AppTheme.scale(context, AppTheme.spacing10),
                            ),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.secondaryColor,
                            ),
                          )
                        : const Icon(
                            LucideIcons.image,
                            size: AppTheme.icon20,
                            color: AppTheme.secondaryColor,
                          ),
                  ),
                ),
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 120),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppTheme.radius18),
                    ),
                    child: TextField(
                      controller: _inputController,
                      focusNode: _focusNode,
                      maxLines: null,
                      maxLength: 4000,
                      buildCounter:
                          (
                            _, {
                            required currentLength,
                            required isFocused,
                            required maxLength,
                          }) => null,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 15),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Escribe un mensaje...',
                        hintStyle: TextStyle(color: AppTheme.overlayMedium),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: AppTheme.scale(
                            context,
                            AppTheme.spacing18,
                          ),
                          vertical: AppTheme.scale(context, 11),
                        ),
                        border: InputBorder.none,
                      ),
                      onSubmitted: (text) {
                        if (puedeEscribir &&
                            (text.isNotEmpty || _pendingImages.isNotEmpty) &&
                            !svc.sending) {
                          _sendMessage();
                        }
                      },
                    ),
                  ),
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _inputController,
                  builder: (context, textValue, _) {
                    final hasContent =
                        textValue.text.isNotEmpty || _pendingImages.isNotEmpty;
                    return svc.sending
                        ? Padding(
                            padding: EdgeInsets.all(
                              AppTheme.scale(context, AppTheme.spacing10),
                            ),
                            child: SizedBox(
                              width: AppTheme.scale(context, 22),
                              height: AppTheme.scale(context, 22),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.primaryColor,
                              ),
                            ),
                          )
                        : GestureDetector(
                            onTap: (puedeEscribir && hasContent && !svc.sending)
                                ? _sendMessage
                                : null,
                            child: Container(
                              width: AppTheme.scale(context, 44),
                              height: AppTheme.scale(context, 44),
                              decoration: BoxDecoration(
                                color:
                                    (puedeEscribir &&
                                        hasContent &&
                                        !svc.sending)
                                    ? AppTheme.primaryColor
                                    : AppTheme.border,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                LucideIcons.send,
                                color: (puedeEscribir && hasContent)
                                    ? AppTheme.white
                                    : AppTheme.textSecondary,
                                size: AppTheme.icon20,
                              ),
                            ),
                          );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLockedBar(String message) {
    return Container(
      padding: EdgeInsets.only(
        left: AppTheme.scale(context, AppTheme.spacing16),
        right: AppTheme.scale(context, AppTheme.spacing16),
        top: AppTheme.scale(context, AppTheme.spacing14),
        bottom:
            MediaQuery.of(context).padding.bottom +
            AppTheme.scale(context, AppTheme.spacing14),
      ),
      decoration: BoxDecoration(
        color: AppTheme.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            LucideIcons.lock,
            size: AppTheme.icon15,
            color: AppTheme.textTertiary,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Text(
            message,
            style: TextStyle(
              fontSize: AppTheme.scaleText(context, 13),
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    return DateFormat('HH:mm').format(dt.toLocal());
  }

  String _formatDateLabel(DateTime dt) {
    final now = DateTime.now();
    final local = dt.toLocal();
    if (_sameDay(local, now)) return 'Hoy';
    final ayer = now.subtract(const Duration(days: 1));
    if (_sameDay(local, ayer)) return 'Ayer';
    return DateFormat('dd MMM yyyy', 'es').format(local);
  }

  bool _sameDay(DateTime? a, DateTime? b) {
    if (a == null || b == null) return false;
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }
}

// ── Tarjeta de contexto (solicitud + oferta) ──────────────────────────────

class _ContextCard extends StatefulWidget {
  final ConversacionModel conv;
  const _ContextCard({required this.conv});

  @override
  State<_ContextCard> createState() => _ContextCardState();
}

class _ContextCardState extends State<_ContextCard> {
  // "Actualizar pedido" solo tiene sentido antes de aceptar la oferta.
  // `null` mientras se resuelve el estado de la oferta.
  bool? _ofertaAceptada;

  // "Ver / editar oferta": tras aceptar, sigue disponible hasta validar el
  // comprobante (transferencia) o se corta al aceptar (pago en el local).
  bool? _pagoLocal;
  EstadoTransaccion? _txEstado;

  final _ofertaService = OfertaService();
  final _transaccionService = TransaccionService();

  @override
  void initState() {
    super.initState();
    _loadOfertaEstado();
  }

  // `oferta.estaAceptada` solo es true en el estado 'ACEPTADA' puntual;
  // acá interesa "ya fue decidida", no el estado exacto en el que quedó.
  static const _estadosOfertaDecidida = {
    EstadoOfertaEnum.aceptada,
    EstadoOfertaEnum.enProceso,
    EstadoOfertaEnum.completada,
  };

  Future<void> _loadOfertaEstado() async {
    try {
      final oferta = await _ofertaService.getOfferById(widget.conv.ofertaId);
      if (!mounted) return;
      final yaDecidida = _estadosOfertaDecidida.contains(oferta.estado);
      setState(() => _ofertaAceptada = yaDecidida);
      if (yaDecidida) await _loadTransaccionEstado();
    } catch (_) {
      if (!mounted) return;
      // Si no se pudo resolver el estado, no se muestra el botón — mejor
      // ocultarlo que ofrecer una acción que puede estar bloqueada.
      setState(() => _ofertaAceptada = true);
    }
  }

  Future<void> _loadTransaccionEstado() async {
    try {
      final tx = await _transaccionService.getTransaccionByOrden(
        widget.conv.ofertaId,
      );
      if (!mounted) return;
      setState(() {
        _pagoLocal = tx.esPagoLocal;
        _txEstado = tx.estado;
      });
    } catch (_) {
      // Sin transacción resuelta, "Ver / editar oferta" queda oculto por
      // el mismo criterio conservador de arriba.
    }
  }

  @override
  void dispose() {
    _ofertaService.dispose();
    _transaccionService.dispose();
    super.dispose();
  }

  Future<void> _navigateToEditSolicitud() async {
    final conv = widget.conv;
    if (conv.solicitudId == null) return;
    final svc = SolicitudService();
    SolicitudResponse? solicitud;
    try {
      solicitud = await svc.getRequestById(conv.solicitudId!);
    } catch (_) {
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Error de carga',
        message: 'No se pudo cargar el pedido.',
      );
      return;
    } finally {
      svc.dispose();
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BuscarProductoScreen(solicitudEditar: solicitud!),
      ),
    );
  }

  void _navigateToEditOferta() {
    final conv = widget.conv;
    if (conv.solicitudId == null) return;
    // rootNavigator: true — evita que el bottomNavigationBar del shell
    // quede visible debajo de la pantalla de armar oferta.
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => CrearOfertaScreen(
          solicitudId: conv.solicitudId!,
          ofertaId: conv.ofertaId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conv = widget.conv;
    final hasContext =
        conv.solicitudTitulo != null ||
        conv.ofertaDescripcion != null ||
        conv.ofertaTotal != null;

    // "Actualizar pedido": solo si no fue aceptada. "Ver/editar oferta":
    // sigue tras aceptar con transferencia sin validar, se corta con pago local.
    Widget? actionButton;
    if (conv.miRol == 'CLIENTE') {
      if (_ofertaAceptada == false) {
        actionButton = _EditActionButton(
          icon: LucideIcons.notebookPen,
          label: 'Actualizar pedido',
          onTap: _navigateToEditSolicitud,
        );
      }
    } else if (conv.iniciadaPorCliente) {
      final puedeEditarOferta =
          _ofertaAceptada == false ||
          (_ofertaAceptada == true &&
              _pagoLocal == false &&
              _txEstado != null &&
              _txEstado != EstadoTransaccion.validada);
      if (puedeEditarOferta) {
        actionButton = _EditActionButton(
          icon: LucideIcons.store,
          label: 'Ver / editar oferta',
          onTap: _navigateToEditOferta,
          color: AppTheme.secondaryColor,
        );
      }
    }

    if (!hasContext) return const SizedBox.shrink();

    // Mismo tamaño/estilo circular que el botón de videollamada de al
    // lado -- la info del pedido vive en una hoja aparte, no una tarjeta fija.
    return Tooltip(
      message: 'Sobre este pedido',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _showPedidoInfo(context, actionButton),
        child: Container(
          width: AppTheme.scale(context, 36),
          height: AppTheme.scale(context, 36),
          decoration: BoxDecoration(
            color: AppTheme.secondaryColor.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            LucideIcons.info,
            color: AppTheme.secondaryColor,
            size: AppTheme.icon20,
          ),
        ),
      ),
    );
  }

  void _showPedidoInfo(BuildContext context, Widget? actionButton) {
    final conv = widget.conv;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AppBottomSheet(
        title: 'Sobre este pedido',
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing20),
            AppTheme.scale(context, AppTheme.spacing4),
            AppTheme.scale(context, AppTheme.spacing20),
            AppTheme.scale(context, AppTheme.spacing20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (conv.solicitudTitulo != null) ...[
                Text(
                  conv.solicitudTitulo!,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 13),
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (conv.solicitudImagenId != null) ...[
                    _SolicitudImage(imagenId: conv.solicitudImagenId!),
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (conv.ofertaDescripcion != null ||
                            conv.ofertaTotal != null) ...[
                          // Etiqueta chip
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: AppTheme.scale(
                                context,
                                AppTheme.spacing7,
                              ),
                              vertical: AppTheme.scale(
                                context,
                                AppTheme.spacing3,
                              ),
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.secondaryColor.withValues(
                                alpha: 0.08,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppTheme.radius5,
                              ),
                            ),
                            child: Text(
                              'OFERTA DEL NEGOCIO',
                              style: TextStyle(
                                fontSize: AppTheme.scaleText(context, 9),
                                fontWeight: FontWeight.w700,
                                color: AppTheme.secondaryColor.withValues(
                                  alpha: 0.8,
                                ),
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          if (conv.ofertaDescripcion != null) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing5,
                              ),
                            ),
                            Text(
                              conv.ofertaDescripcion!,
                              style: TextStyle(
                                fontSize: AppTheme.scaleText(context, 13),
                                color: AppTheme.textPrimary,
                                height: 1.35,
                              ),
                            ),
                          ],
                          if (conv.ofertaTotal != null) ...[
                            SizedBox(
                              height: AppTheme.scale(
                                context,
                                AppTheme.spacing8,
                              ),
                            ),
                            // Badge de precio
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: AppTheme.scale(
                                  context,
                                  AppTheme.spacing10,
                                ),
                                vertical: AppTheme.scale(
                                  context,
                                  AppTheme.spacing5,
                                ),
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryColor.withValues(
                                  alpha: 0.09,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppTheme.dialogRadius,
                                ),
                                border: Border.all(
                                  color: AppTheme.secondaryColor.withValues(
                                    alpha: 0.22,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.banknote,
                                    size: AppTheme.icon13,
                                    color: AppTheme.secondaryColor,
                                  ),
                                  SizedBox(
                                    width: AppTheme.scale(
                                      context,
                                      AppTheme.spacing5,
                                    ),
                                  ),
                                  Text(
                                    _currencyFmt.format(conv.ofertaTotal),
                                    style: TextStyle(
                                      fontSize: AppTheme.scaleText(context, 14),
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.secondaryColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              // ── Botón de acción según rol ──────────────────────
              if (conv.estaActiva &&
                  conv.solicitudId != null &&
                  actionButton != null) ...[
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),
                actionButton,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Botón de acción para editar solicitud/oferta ──────────────────────────

class _EditActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  const _EditActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = AppTheme.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing14),
            vertical: AppTheme.scale(context, AppTheme.spacing10),
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(AppTheme.radius8),
            border: Border.all(color: color.withValues(alpha: 0.22)),
          ),
          child: Row(
            children: [
              Icon(icon, size: AppTheme.icon15, color: color),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing7)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 13),
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                LucideIcons.chevronRight,
                size: AppTheme.scale(context, 11),
                color: color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Widget para cargar imagen de solicitud ────────────────────────────────

class _SolicitudImage extends StatefulWidget {
  final String imagenId;
  const _SolicitudImage({required this.imagenId});

  @override
  State<_SolicitudImage> createState() => _SolicitudImageState();
}

class _SolicitudImageState extends State<_SolicitudImage> {
  final _svc = SolicitudService();
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = _svc.getRequestImageBytes(widget.imagenId);
  }

  @override
  void dispose() {
    _svc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Container(
            width: AppTheme.scale(context, 72),
            height: AppTheme.scale(context, 72),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
            ),
            child: Center(
              child: SizedBox(
                width: AppTheme.scale(context, 18),
                height: AppTheme.scale(context, 18),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        if (snap.hasError || snap.data == null) {
          return Container(
            width: AppTheme.scale(context, 72),
            height: AppTheme.scale(context, 72),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppTheme.radius10),
            ),
            child: Icon(
              LucideIcons.imageOff,
              size: AppTheme.icon28,
              color: AppTheme.textTertiary,
            ),
          );
        }
        final provider = MemoryImage(snap.data!);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => AppImageViewer.showMemory(context, snap.data!),
          child: SizedBox(
            width: AppTheme.scale(context, 72),
            height: AppTheme.scale(context, 72),
            child: ViewableImage(
              imageProvider: provider,
              height: AppTheme.scale(context, 72),
              borderRadius: AppTheme.radius10,
              showFullscreenIcon: false,
            ),
          ),
        );
      },
    );
  }
}

// ── FAB scroll to bottom ───────────────────────────────────────────────────

class _ScrollDownFab extends StatelessWidget {
  final VoidCallback onTap;

  const _ScrollDownFab({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: AppTheme.scale(context, 36),
        height: AppTheme.scale(context, 36),
        decoration: BoxDecoration(
          color: AppTheme.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppTheme.black.withValues(alpha: 0.15),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          LucideIcons.chevronDown,
          size: AppTheme.scale(context, 22),
          color: AppTheme.overlayStrong,
        ),
      ),
    );
  }
}
