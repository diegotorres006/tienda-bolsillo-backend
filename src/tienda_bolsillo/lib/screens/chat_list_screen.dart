import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/chat_model.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/widgets/app_empty_state.dart';
import 'package:tienda_bolsillo/widgets/calls/calls.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  ChatRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ChatService>().fetchConversaciones(reset: true);
    });
    _refreshSignal = context.read<ChatRefreshSignal>();
    _refreshSignal!.addListener(_onChatEvent);
  }

  /// Coalesce ráfagas de eventos FCM/WS cercanos en un solo refresh.
  /// Cubre el caso en que un mensaje llegó mientras la app estaba en
  /// background (el isolate de FCM no puede tocar ChatService) y el
  /// usuario reabre la app sin tocar la notificación.
  void _onChatEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      final svc = context.read<ChatService>();
      svc.fetchConversaciones(
        reset: true,
        silent: svc.conversaciones.isNotEmpty,
      );
      svc.fetchUnreadCount();
    });
  }

  @override
  void dispose() {
    _refreshSignal?.removeListener(_onChatEvent);
    _refreshDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: _buildAppBar(),
      body: Consumer<ChatService>(
        builder: (context, svc, _) {
          if (svc.loadingConversaciones && svc.conversaciones.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }

          if (svc.conversaciones.isEmpty) {
            return _buildEmpty();
          }

          return RefreshIndicator(
            color: AppTheme.primaryColor,
            onRefresh: () => svc.fetchConversaciones(reset: true),
            child: ListView.builder(
              padding: EdgeInsets.only(
                top: AppTheme.scale(context, AppTheme.spacing8),
                bottom:
                    MediaQuery.of(context).padding.bottom +
                    AppTheme.scale(context, AppTheme.spacing16),
              ),
              itemCount:
                  svc.conversaciones.length +
                  (svc.hasMoreConversaciones ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == svc.conversaciones.length) {
                  svc.fetchConversaciones();
                  return Padding(
                    padding: EdgeInsets.all(
                      AppTheme.scale(context, AppTheme.spacing16),
                    ),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.primaryColor,
                        strokeWidth: 2,
                      ),
                    ),
                  );
                }
                return _ConversacionTile(conv: svc.conversaciones[index]);
              },
            ),
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      leading: IconButton(
        icon: const Icon(LucideIcons.chevronLeft),
        tooltip: 'Volver',
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          const Text('Mensajes'),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Consumer<ChatService>(
            builder: (context, svc, _) {
              if (svc.unreadTotal == 0) return const SizedBox.shrink();
              return Container(
                padding: EdgeInsets.symmetric(
                  horizontal: AppTheme.scale(context, AppTheme.spacing8),
                  vertical: AppTheme.scale(context, AppTheme.spacing2),
                ),
                decoration: BoxDecoration(
                  color: AppTheme.white.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
                ),
                child: Text(
                  svc.unreadTotal > 99 ? '99+' : '${svc.unreadTotal}',
                  style: TextStyle(
                    fontSize: AppTheme.scaleText(context, 12),
                    color: AppTheme.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return const Center(
      child: SizedBox(
        height: AppTheme.emptyStateBoxHeight,
        child: AppEmptyState(
          icon: LucideIcons.messageCircle,
          title: 'Sin conversaciones',
          subtitle: 'Cuando contactes a un negocio,\ntu chat aparecerá aquí.',
        ),
      ),
    );
  }
}

// ── Tile de conversación ──────────────────────────────────────────────────────

class _ConversacionTile extends StatefulWidget {
  final ConversacionModel conv;

  const _ConversacionTile({required this.conv});

  @override
  State<_ConversacionTile> createState() => _ConversacionTileState();
}

class _ConversacionTileState extends State<_ConversacionTile> {
  void _openChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConversacionScreen(conversacion: widget.conv),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conv = widget.conv;
    final tieneUnread = conv.unreadCount > 0;
    final nombre = conv.nombreInterlocutor;
    final inicial = nombre.isNotEmpty ? nombre[0].toUpperCase() : '?';
    final puedeIniciarLlamada = conv.miRol == 'CLIENTE' && conv.estaActiva;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _openChat,
        splashColor: AppTheme.primaryColor.withValues(alpha: 0.06),
        highlightColor: AppTheme.primaryColor.withValues(alpha: 0.04),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppTheme.scale(context, AppTheme.spacing16),
            vertical: AppTheme.scale(context, AppTheme.spacing12),
          ),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppTheme.border, width: 0.5),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // ── Avatar ────────────────────────────────────────────────
              Stack(
                children: [
                  Container(
                    width: AppTheme.scale(context, 48),
                    height: AppTheme.scale(context, 48),
                    decoration: BoxDecoration(
                      color: conv.estaBloqueada
                          ? AppTheme.textTertiary
                          : AppTheme.primaryColor,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        inicial,
                        style: TextStyle(
                          color: AppTheme.white,
                          fontWeight: FontWeight.w700,
                          fontSize: AppTheme.scaleText(context, 18),
                        ),
                      ),
                    ),
                  ),
                  if (conv.estaBloqueada)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: AppTheme.scale(context, AppTheme.spacing16),
                        height: AppTheme.scale(context, AppTheme.spacing16),
                        decoration: BoxDecoration(
                          color: AppTheme.textSecondary,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.white, width: 1.5),
                        ),
                        child: Icon(
                          LucideIcons.lock,
                          size: AppTheme.scale(context, 8),
                          color: AppTheme.white,
                        ),
                      ),
                    ),
                ],
              ),

              SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),

              // ── Contenido ─────────────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Nombre + hora
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            nombre,
                            style: TextStyle(
                              fontWeight: tieneUnread
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              fontSize: AppTheme.scaleText(context, 14),
                              color: AppTheme.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (conv.updatedAt != null) ...[
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing6),
                          ),
                          Text(
                            _formatTime(conv.updatedAt!),
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 12),
                              color: tieneUnread
                                  ? AppTheme.primaryColor
                                  : AppTheme.textTertiary,
                              fontWeight: tieneUnread
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ],
                    ),

                    // Solicitud título
                    if (conv.solicitudTitulo != null) ...[
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Row(
                        children: [
                          Icon(
                            LucideIcons.clipboardList,
                            size: AppTheme.icon12,
                            color: AppTheme.secondaryColor.withValues(
                              alpha: 0.7,
                            ),
                          ),
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing3),
                          ),
                          Expanded(
                            child: Text(
                              conv.solicitudTitulo!,
                              style: TextStyle(
                                fontSize: AppTheme.scaleText(context, 12),
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Último mensaje + badge
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing3),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _previewMensaje(conv),
                            style: TextStyle(
                              fontSize: AppTheme.scaleText(context, 13),
                              color: tieneUnread
                                  ? AppTheme.textPrimary
                                  : AppTheme.textSecondary,
                              fontWeight: tieneUnread
                                  ? FontWeight.w500
                                  : FontWeight.normal,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                        if (tieneUnread) ...[
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing8),
                          ),
                          Container(
                            constraints: const BoxConstraints(minWidth: 20),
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
                              color: AppTheme.primaryColor,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radius8,
                              ),
                            ),
                            child: Text(
                              conv.unreadCount > 99
                                  ? '99+'
                                  : conv.unreadCount.toString(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppTheme.white,
                                fontSize: AppTheme.scaleText(context, 12),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // ── Botón videollamada ────────────────────────────────────
              if (puedeIniciarLlamada && conv.proveedorUsuarioId != null) ...[
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                CallIconButton(
                  proveedorUsuarioId: conv.proveedorUsuarioId!,
                  proveedorName: conv.proveedorNombre,
                  conversacionId: conv.id,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _previewMensaje(ConversacionModel conv) {
    if (conv.estaBloqueada) return 'Conversación cerrada';
    if (!conv.iniciadaPorCliente) {
      return conv.miRol == 'PROVEEDOR'
          ? 'El cliente aún no ha iniciado el chat'
          : 'Envía el primer mensaje para iniciar';
    }
    final msg = conv.ultimoMensaje;
    if (msg == null) return 'Sin mensajes aún';
    return msg.previewText;
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt.toLocal());
    if (diff.inDays == 0) return DateFormat('HH:mm').format(dt.toLocal());
    if (diff.inDays == 1) return 'Ayer';
    if (diff.inDays < 7) return DateFormat('EEE', 'es').format(dt.toLocal());
    return DateFormat('dd/MM').format(dt.toLocal());
  }
}
