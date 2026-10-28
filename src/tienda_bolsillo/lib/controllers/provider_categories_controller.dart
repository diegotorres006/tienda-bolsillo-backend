import 'package:flutter/foundation.dart';
import 'package:tienda_bolsillo/models/solicitud_model.dart';
import 'package:tienda_bolsillo/service/proveedor_service.dart';
import 'package:tienda_bolsillo/core/errors/app_error_messages.dart';

/// Solo lectura: el proveedor no puede cambiar la categoría de operación de
/// su negocio a su voluntad — esa asignación la controla el negocio en el
/// registro/onboarding, no un botón en su perfil.
class ProviderCategoriesController extends ChangeNotifier {
  final ProveedorService _proveedorService;
  final int providerId;

  ProviderCategoriesController({
    required this.providerId,
    ProveedorService? proveedorService,
  }) : _proveedorService = proveedorService ?? ProveedorService();

  List<CategoriaOption> _currentCategorias = [];
  bool _isLoading = false;
  String? _errorMessage;
  bool _disposed = false;

  List<CategoriaOption> get currentCategorias => _currentCategorias;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> loadCurrentCategories() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentCategorias = await _proveedorService
          .getProviderBusinessCategories(providerId);
      _currentCategorias.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()),
      );
    } on ProveedorException catch (e) {
      _errorMessage = e.message;
    } catch (e) {
      _errorMessage = AppErrorMessages.fromException(e);
    } finally {
      _isLoading = false;
      // La carga es async: si el usuario navegó fuera de la pantalla antes
      // de que resuelva, el controller ya está disposed y notifyListeners()
      // explota con "used after being disposed".
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _proveedorService.dispose();
    super.dispose();
  }
}
