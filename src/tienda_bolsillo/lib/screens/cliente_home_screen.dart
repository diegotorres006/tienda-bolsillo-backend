import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/banner_model.dart';
import 'package:tienda_bolsillo/models/cliente_model.dart';
import 'package:tienda_bolsillo/models/delivery_model.dart';
import 'package:tienda_bolsillo/models/entrega_detalle_seed.dart';
import 'package:tienda_bolsillo/models/entrega_list_model.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/screens/ayuda_soporte_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/service/banner_service.dart';
import 'package:tienda_bolsillo/service/cliente_service.dart';
import 'package:tienda_bolsillo/service/entrega_service.dart';
import 'package:tienda_bolsillo/service/refresh_signal.dart';
import 'package:tienda_bolsillo/service/solicitud_service.dart';
import 'package:tienda_bolsillo/utils/pedido_distintivo.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/publicidad_banner.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class ClienteHomeScreen extends StatefulWidget {
  final ValueChanged<int> onSelectCategoria;

  const ClienteHomeScreen({super.key, required this.onSelectCategoria});

  @override
  State<ClienteHomeScreen> createState() => _ClienteHomeScreenState();
}

class _ClienteHomeScreenState extends State<ClienteHomeScreen> {
  static const double _actividadTileHeight = 36;
  // Oculto hasta confirmar el API de IA que va a enrutar el pedido a partir
  // de este texto -- se deja la lógica lista para no rehacerla al activarlo.
  static const bool _busquedaCategoriaHabilitada = false;

  final _clienteService = ClienteService();
  final _solicitudService = SolicitudService();
  final _bannerService = BannerService();
  final _entregaService = EntregaService();
  final _categoriaSearchCtrl = TextEditingController();
  final _categoriaFocusNode = FocusNode();

  ClientePublicResponse? _cliente;
  List<CategoriaOption> _categorias = [];
  bool _loadingCategorias = true;
  List<BannerModel> _banners = [];
  List<EntregaListItem> _actividadReciente = [];
  bool _loadingActividad = true;

  EntregasRefreshSignal? _refreshSignal;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _loadCliente();
    if (_busquedaCategoriaHabilitada) _loadCategorias();
    _loadBanners();
    _loadActividadReciente();
    _categoriaSearchCtrl.addListener(() => setState(() {}));
    _categoriaFocusNode.addListener(() => setState(() {}));
    _refreshSignal = context.read<EntregasRefreshSignal>();
    _refreshSignal!.addListener(_onEntregaEvent);
  }

  /// Refresca la actividad reciente ante un evento push de entrega. Esta
  /// pantalla vive en el IndexedStack del shell del cliente (nunca se
  /// remonta al cambiar de tab), así que sin esto solo se refrescaba al
  /// entrar/salir de un detalle de entrega manualmente — un cambio de
  /// estado disparado por el proveedor (ej. "listo para retirar") mientras
  /// el cliente estaba en el Home quedaba invisible hasta un refresh manual.
  void _onEntregaEvent() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      _loadActividadReciente();
    });
  }

  @override
  void dispose() {
    _refreshSignal?.removeListener(_onEntregaEvent);
    _refreshDebounce?.cancel();
    _clienteService.dispose();
    _solicitudService.dispose();
    _bannerService.dispose();
    _entregaService.dispose();
    _categoriaSearchCtrl.dispose();
    _categoriaFocusNode.dispose();
    super.dispose();
  }

  List<CategoriaOption> get _categoriaSuggestions {
    final query = _categoriaSearchCtrl.text.trim().toLowerCase();
    if (query.isEmpty) return const [];
    final startsWith = <CategoriaOption>[];
    final contains = <CategoriaOption>[];
    for (final cat in _categorias) {
      final nombre = cat.nombre.toLowerCase();
      if (nombre.startsWith(query)) {
        startsWith.add(cat);
      } else if (nombre.contains(query)) {
        contains.add(cat);
      }
    }
    return [...startsWith, ...contains].take(5).toList();
  }

  void _selectCategoria(CategoriaOption cat) {
    _categoriaFocusNode.unfocus();
    _categoriaSearchCtrl.text = cat.nombre;
    widget.onSelectCategoria(cat.id);
  }

  void _acceptCategoriaSearch() {
    final suggestions = _categoriaSuggestions;
    if (suggestions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No encontramos esa categoría')),
      );
      return;
    }
    _selectCategoria(suggestions.first);
  }

  Future<void> _loadCliente() async {
    try {
      final cliente = await _clienteService.getAuthenticatedCustomer();
      if (!mounted) return;
      setState(() => _cliente = cliente);
    } catch (_) {}
  }

  Future<void> _loadCategorias() async {
    try {
      final categorias = await _solicitudService.getActiveCategories();
      if (!mounted) return;
      setState(() {
        _categorias = categorias;
        _loadingCategorias = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingCategorias = false);
    }
  }

  Future<void> _loadBanners() async {
    try {
      final banners = await _bannerService.getActiveBanners();
      if (!mounted) return;
      setState(() => _banners = banners);
    } catch (_) {}
  }

  Future<void> _loadActividadReciente() async {
    try {
      final result = await _entregaService.getMisEntregas(
        actor: EntregaActor.cliente,
        limit: 4,
        soloActivas: true,
      );
      if (!mounted) return;
      setState(() {
        _actividadReciente = result.items;
        _loadingActividad = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingActividad = false);
    }
  }

  Future<void> _openEntregaDetalle(EntregaListItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EntregaDetalleScreen(
          transaccionId: item.transaccionId,
          seed: EntregaDetalleSeed(
            transaccionId: item.transaccionId,
            titulo: item.titulo,
            counterpartName: item.counterpart.nombre,
          ),
        ),
      ),
    );
    if (mounted) _loadActividadReciente();
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing16),
            AppTheme.scale(context, AppTheme.spacing16),
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(LucideIcons.share2),
                      color: AppTheme.textTertiary,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Compartir app',
                      onPressed: () => AppDialog.comingSoon(
                        context,
                        message:
                            'Pronto podrás compartir tienda bolsillo con tus contactos.',
                      ),
                    ),
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.heart),
                      color: AppTheme.textTertiary,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Proveedores favoritos',
                      onPressed: () => AppDialog.comingSoon(
                        context,
                        message: 'Pronto verás aqui tus negocios favoritos.',
                      ),
                    ),
                    SizedBox(
                      width: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.circleHelp),
                      color: AppTheme.textTertiary,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Ayuda / soporte',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AyudaSoporteScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                Text(
                  'Hola',
                  textAlign: TextAlign.center,
                  style: AppTheme.bodyMuted,
                ),
                Text(
                  _cliente?.nombreCompleto ?? 'Cliente',
                  textAlign: TextAlign.center,
                  style: AppTheme.displayLarge.copyWith(
                    fontSize: AppTheme.scaleText(context, 16),
                  ),
                ),
                if (_busquedaCategoriaHabilitada) ...[
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
                  Text(
                    '¿Qué vas a pedir hoy?',
                    textAlign: TextAlign.center,
                    style: AppTheme.titleSmall,
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),

                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                    ),
                    child: TextField(
                      controller: _categoriaSearchCtrl,
                      focusNode: _categoriaFocusNode,
                      enabled: !_loadingCategorias,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _acceptCategoriaSearch(),
                      decoration: InputDecoration(
                        hintText: '¿Tecnologia, Ropa, Medicina, Accesorios?  ',
                        hintStyle: TextStyle(
                          fontSize: AppTheme.scaleText(context, 14),
                          color: AppTheme.textTertiary,
                        ),
                        prefixIcon: const Icon(
                          LucideIcons.search,
                          size: AppTheme.icon18,
                          color: AppTheme.textTertiary,
                        ),
                        suffixIcon: _categoriaSearchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(
                                  LucideIcons.arrowRight,
                                  color: AppTheme.primaryColor,
                                ),
                                tooltip: 'Aceptar',
                                onPressed: _acceptCategoriaSearch,
                              ),
                        // El tema global define un focusedBorder/enabledBorder
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          vertical: AppTheme.scale(context, AppTheme.spacing14),
                          horizontal: AppTheme.scale(
                            context,
                            AppTheme.spacing20,
                          ),
                        ),
                        isDense: true,
                      ),
                      style: TextStyle(
                        fontSize: AppTheme.scaleText(context, 14),
                      ),
                    ),
                  ),
                  if (_loadingCategorias)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: AppTheme.scale(context, AppTheme.spacing8),
                        ),
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryColor,
                          strokeWidth: 2,
                        ),
                      ),
                    )
                  else if (_categoriaFocusNode.hasFocus &&
                      _categoriaSuggestions.isNotEmpty)
                    Container(
                      margin: EdgeInsets.only(
                        top: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      padding: EdgeInsets.symmetric(
                        vertical: AppTheme.scale(context, AppTheme.spacing4),
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.white,
                        borderRadius: BorderRadius.circular(AppTheme.radius10),
                        boxShadow: AppTheme.shadowSmall,
                      ),
                      child: Column(
                        children: _categoriaSuggestions
                            .map(
                              (cat) => InkWell(
                                onTap: () => _selectCategoria(cat),
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radius10,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: AppTheme.scale(
                                      context,
                                      AppTheme.spacing8,
                                    ),
                                    horizontal: AppTheme.scale(
                                      context,
                                      AppTheme.spacing12,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        LucideIcons.search,
                                        size: AppTheme.icon14,
                                        color: AppTheme.textTertiary,
                                      ),
                                      SizedBox(
                                        width: AppTheme.scale(
                                          context,
                                          AppTheme.spacing8,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          cat.nombre,
                                          style: TextStyle(
                                            fontSize: AppTheme.scaleText(
                                              context,
                                              14,
                                            ),
                                            color: AppTheme.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                ],
                SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),

                if (_loadingActividad)
                  Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      child: CircularProgressIndicator(
                        color: AppTheme.primaryColor,
                        strokeWidth: 2,
                      ),
                    ),
                  )
                else if (_actividadReciente.isNotEmpty) ...[
                  const Text('Actividad reciente', style: AppTheme.titleSmall),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  if (_actividadReciente.length > 3)
                    SizedBox(
                      height: _actividadTileHeight * 3,
                      child: ListView(
                        padding: EdgeInsets.zero,
                        physics: const ClampingScrollPhysics(),
                        children: _actividadReciente
                            .map(_buildActividadTile)
                            .toList(),
                      ),
                    )
                  else
                    ..._actividadReciente.map(_buildActividadTile),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(
            top: AppTheme.scale(context, AppTheme.spacing2),
          ),
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: PublicidadBanner(banners: _banners, expand: true),
          ),
        ),
      ],
    );
  }

  Widget _buildActividadTile(EntregaListItem item) {
    final estado = item.delivery.estadoEntrega;
    // Completada pero sin calificar: el backend la sigue mandando a
    // propósito (ver EntregaListItem.calificada) para que no se pierda de
    // vista --
    final faltaCalificar =
        estado == DeliveryStatus.completed && !item.calificada;
    return InkWell(
      onTap: () => _openEntregaDetalle(item),
      borderRadius: BorderRadius.circular(AppTheme.radius10),
      child: Container(
        margin: EdgeInsets.only(
          bottom: AppTheme.scale(context, AppTheme.spacing4),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing12),
          vertical: AppTheme.scale(context, AppTheme.spacing6),
        ),
        decoration: BoxDecoration(
          color: AppTheme.primaryColor.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(AppTheme.radius10),
        ),
        child: Row(
          children: [
            const Icon(
              LucideIcons.truck,
              size: AppTheme.icon20,
              color: AppTheme.textTertiary,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
            Expanded(
              child: Text(
                pedidoDistintivo(id: item.transaccionId, titulo: item.titulo),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.bodyMuted.copyWith(
                  fontSize: AppTheme.scaleText(context, 12),
                ),
              ),
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppTheme.scale(context, AppTheme.spacing8),
                vertical: AppTheme.scale(context, AppTheme.spacing3),
              ),
              decoration: BoxDecoration(
                color: faltaCalificar
                    ? AppTheme.primaryColor
                    : AppTheme.black.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (faltaCalificar) ...[
                    Icon(
                      LucideIcons.star,
                      size: AppTheme.scale(context, 11),
                      color: AppTheme.white,
                    ),
                    SizedBox(width: AppTheme.scale(context, AppTheme.spacing3)),
                  ],
                  Text(
                    faltaCalificar ? 'Calificar' : estado.label,
                    style: TextStyle(
                      fontSize: AppTheme.scaleText(context, 11),
                      fontWeight: FontWeight.w700,
                      color: faltaCalificar ? AppTheme.white : AppTheme.black,
                    ),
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
