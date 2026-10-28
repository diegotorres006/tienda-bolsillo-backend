import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/store_member_model.dart';
import 'package:tienda_bolsillo/screens/cadena_escalamiento_screen.dart';
import 'package:tienda_bolsillo/screens/gestion_miembro_local_screen.dart';
import 'package:tienda_bolsillo/service/store_member_service.dart';

/// Punto de entrada de "dueño + miembros invitados" (Fase 2 / HU-2a): lista
/// los locales del proveedor para elegir a cuál darle una cuenta propia.
class GestionSucursalesScreen extends StatefulWidget {
  const GestionSucursalesScreen({super.key});

  @override
  State<GestionSucursalesScreen> createState() =>
      _GestionSucursalesScreenState();
}

class _GestionSucursalesScreenState extends State<GestionSucursalesScreen> {
  late final StoreMemberService _service;
  Future<List<Store>>? _future;

  @override
  void initState() {
    super.initState();
    _service = StoreMemberService();
    _load();
  }

  void _load() {
    setState(() {
      _future = _service.getMyStores();
    });
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Gestión de sucursales'),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          tooltip: 'Volver',
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.arrowRightLeft),
            tooltip: 'Orden de traslado automático',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const CadenaEscalamientoScreen(),
              ),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<Store>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            );
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(
                  AppTheme.scale(context, AppTheme.spacing24),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppTheme.errorColor),
                    ),
                    SizedBox(
                      height: AppTheme.scale(context, AppTheme.spacing12),
                    ),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }

          final stores = snapshot.data ?? [];
          if (stores.isEmpty) {
            return Center(
              child: Text(
                'Todavía no tienes locales registrados',
                style: TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: AppTheme.scaleText(context, 15),
                ),
              ),
            );
          }

          return ListView.separated(
            padding: EdgeInsets.symmetric(
              vertical: AppTheme.scale(context, AppTheme.spacing12),
            ),
            itemCount: stores.length,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              color: AppTheme.border,
              indent: AppTheme.scale(context, AppTheme.spacing16),
            ),
            itemBuilder: (context, index) {
              final store = stores[index];
              return ListTile(
                leading: Icon(
                  store.tipoLocal == 'MATRIZ'
                      ? LucideIcons.building2
                      : LucideIcons.store,
                  color: AppTheme.primaryColor,
                ),
                title: Text(store.nombreMostrado),
                subtitle: Text(
                  store.tipoLocal == 'MATRIZ' ? 'Matriz' : 'Sucursal',
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GestionMiembroLocalScreen(store: store),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
