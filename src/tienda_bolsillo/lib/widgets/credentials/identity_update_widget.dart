import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/models/document_attachment.dart';
import 'package:tienda_bolsillo/models/enums.dart';
import 'package:tienda_bolsillo/models/transaccion_model.dart';
import 'package:tienda_bolsillo/service/banco_service.dart';
import 'package:tienda_bolsillo/service/cuenta_service.dart';
import 'package:tienda_bolsillo/service/identity_update_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/bank_picker_sheet.dart';
import 'package:tienda_bolsillo/widgets/document_upload_widget.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum _IdentityProfileType { cliente, proveedor }

/// Widget para actualizar los documentos de identidad de un perfil.
///
/// Para Clientes: permite cambiar tipo_identificacion + numero_identificacion
///   junto con la foto/PDF de la cédula.
///
/// Para Proveedores: permite cambiar el RUC y/o cédula del representante
///   junto con los documentos de respaldo.
///
/// Los datos NO se aplican de inmediato; quedan en staging PENDIENTE hasta
/// que el administrador apruebe la solicitud.
class IdentityUpdateWidget extends StatefulWidget {
  final _IdentityProfileType _profileType;

  // ── Campos para cliente ───────────────────────────────────────────────
  final int? clienteId;
  final String? tipoIdentificacionActual;
  final String? numeroIdentificacionActual;
  // Nivel 1 del registro por niveles: cliente que todavía no tiene fecha de
  // nacimiento (o no está aprobado) debe darla junto con la identificación.
  final bool requireFechaNacimiento;
  final DateTime? fechaNacimientoActual;
  // Nombre/apellido/género ya no se piden en el registro Nivel 0 (salvo
  // Jurídica, que no los usa): se completan acá junto con la identificación,
  // en cada envío -- no solo la primera vez -- y se prellenan con lo que ya
  // tenga el cliente para no hacerlo retipear todo al actualizar su cédula.
  final String? primerNombreActual;
  final String? segundoNombreActual;
  final String? apellidoPaternoActual;
  final String? apellidoMaternoActual;
  final String? sexoActual;
  // Solo Jurídica.
  final DateTime? fechaConstitucionActual;

  // ── Campos para proveedor ─────────────────────────────────────────────
  final int? proveedorId;
  final String? rucActual;
  final String? cedulaActual;
  final String? razonSocialActual;
  // Valor actual del selector de tipo de persona. Para proveedor: 'N' o 'J'
  // (tipo_persona se mudó a Nivel 1, migración 097), null si el negocio
  // todavía no lo declaró. Para cliente: una de las 4 opciones de
  // _tipoPersonaOpciones (NATURAL/JURIDICA/EXTRANJERO_*), derivada de
  // tipo_persona + es_extranjero + tipo_identificacion por el caller.
  final String? tipoPersonaActual;
  // Una vez que la cuenta queda aprobada con un tipo de persona, Natural y
  // Jurídica dejan de ser intercambiables: cada una exige documentos y
  // campos exclusivos (cédula vs RUC, representante legal, etc.) que ya
  // fueron validados para ese tipo. Permitir cambiarlo acá dejaría la
  // cuenta en un estado a medio migrar entre ambos.
  final bool tipoPersonaBloqueado;

  // ── Callback de éxito ─────────────────────────────────────────────────
  final VoidCallback? onSolicitudEnviada;

  /// El widget ocupa su propia pantalla: sin tarjeta ni cabecera plegable,
  /// el formulario se muestra abierto desde el inicio.
  final bool standalone;

  const IdentityUpdateWidget.cliente({
    super.key,
    required this.clienteId,
    required this.tipoIdentificacionActual,
    required this.numeroIdentificacionActual,
    this.requireFechaNacimiento = false,
    this.fechaNacimientoActual,
    this.primerNombreActual,
    this.segundoNombreActual,
    this.apellidoPaternoActual,
    this.apellidoMaternoActual,
    this.sexoActual,
    this.fechaConstitucionActual,
    this.tipoPersonaActual,
    this.tipoPersonaBloqueado = false,
    this.onSolicitudEnviada,
    this.standalone = false,
  }) : _profileType = _IdentityProfileType.cliente,
       proveedorId = null,
       rucActual = null,
       cedulaActual = null,
       razonSocialActual = null;

  const IdentityUpdateWidget.proveedor({
    super.key,
    required this.proveedorId,
    required this.rucActual,
    required this.cedulaActual,
    this.razonSocialActual,
    this.tipoPersonaActual,
    this.tipoPersonaBloqueado = false,
    this.onSolicitudEnviada,
    this.standalone = false,
  }) : _profileType = _IdentityProfileType.proveedor,
       clienteId = null,
       tipoIdentificacionActual = null,
       numeroIdentificacionActual = null,
       requireFechaNacimiento = false,
       fechaNacimientoActual = null,
       primerNombreActual = null,
       segundoNombreActual = null,
       apellidoPaternoActual = null,
       apellidoMaternoActual = null,
       sexoActual = null,
       fechaConstitucionActual = null;

  @override
  State<IdentityUpdateWidget> createState() => _IdentityUpdateWidgetState();
}

class _IdentityUpdateWidgetState extends State<IdentityUpdateWidget> {
  final _service = IdentityUpdateService();
  final _formKey = GlobalKey<FormState>();

  // Siempre visible por defecto: los campos de identidad se completan
  // directo en Editar Perfil, sin exigir un tap extra para desplegarlos.
  bool _expanded = true;
  bool _loading = true;
  bool _submitting = false;

  SolicitudActualizacionModel? _solicitudPendiente;
  SolicitudActualizacionModel? _solicitudRechazada;

  // ── Formulario cliente ────────────────────────────────────────────────
  // Elección de Nivel 1: Natural / Jurídica / Extranjero no nacionalizado /
  // Extranjero nacionalizado. El servidor deriva tipo_persona,
  // es_extranjero y tipo_identificacion a partir de esta elección -- acá
  // solo se usa para mostrar/ocultar campos y elegir el label correcto.
  String? _tipoPersonaSeleccion;
  final _numeroCtrl = TextEditingController();
  List<DocumentAttachment> _docsIdentificacion = [];
  DateTime? _fechaNacimiento;

  // Nombre/apellido/género del cliente mismo -- no aplica a Jurídica (ver
  // _esJuridica más abajo).
  final _primerNombreCtrl = TextEditingController();
  final _segundoNombreCtrl = TextEditingController();
  final _apellidoPaternoCtrl = TextEditingController();
  final _apellidoMaternoCtrl = TextEditingController();
  String? _sexo;
  DateTime? _fechaConstitucion;

  bool get _esJuridica => _tipoPersonaSeleccion == 'JURIDICA';

  // Jurídica no tiene fecha de nacimiento propia (la tiene su representante
  // legal): el campo se oculta y tampoco se valida ni se envía. Una sola
  // condición para las tres cosas, para que no vuelvan a desincronizarse.
  bool get _pideFechaNacimiento =>
      widget.requireFechaNacimiento && !_esJuridica;
  bool get _esPasaporte =>
      _tipoPersonaSeleccion == 'EXTRANJERO_NO_NACIONALIZADO';

  bool get _esJuridicaProveedor => _tipoPersonaProveedor == 'J';

  BancoInfo? get _bancoSeleccionado =>
      _bancos.where((b) => b.id == _cuentaBancoId).firstOrNull;

  Future<void> _openBancoSheet() async {
    if (_loadingCuentas) return;
    final result = await BankPickerSheet.show(
      context,
      bancos: _bancos,
      selectedId: _cuentaBancoId,
    );
    if (!mounted) return;
    setState(() {
      _cuentaBancoId = result;
      final banco = _bancos.where((b) => b.id == result).firstOrNull;
      if (banco != null && !banco.esBanco && _cuentaTipoCuenta == 'CORRIENTE') {
        _cuentaTipoCuenta = 'AHORROS';
      }
    });
  }

  static const _tipoPersonaOpciones = [
    DropdownMenuItem(value: 'NATURAL', child: Text('Natural')),
    DropdownMenuItem(value: 'JURIDICA', child: Text('Jurídica')),
    DropdownMenuItem(
      value: 'EXTRANJERO_NO_NACIONALIZADO',
      child: Text('Extranjero no nacionalizado'),
    ),
    DropdownMenuItem(
      value: 'EXTRANJERO_NACIONALIZADO',
      child: Text('Extranjero nacionalizado'),
    ),
  ];

  String _tipoPersonaLabel(String? value) {
    switch (value) {
      case 'NATURAL':
        return 'Natural';
      case 'JURIDICA':
        return 'Jurídica';
      case 'EXTRANJERO_NO_NACIONALIZADO':
        return 'Extranjero no nacionalizado';
      case 'EXTRANJERO_NACIONALIZADO':
        return 'Extranjero nacionalizado';
      default:
        return 'Natural';
    }
  }

  // ── Representante legal (solo si _esJuridica) ───────────────────────────
  String? _tipoIdRepresentante;
  final _numeroRepresentanteCtrl = TextEditingController();
  final _primerNombreRepresentanteCtrl = TextEditingController();
  final _segundoNombreRepresentanteCtrl = TextEditingController();
  final _apellidoPaternoRepresentanteCtrl = TextEditingController();
  final _apellidoMaternoRepresentanteCtrl = TextEditingController();
  DateTime? _fechaNacimientoRepresentante;
  String? _sexoRepresentante;
  List<DocumentAttachment> _docsRuc = [];

  // ── Formulario proveedor ──────────────────────────────────────────────
  final _rucCtrl = TextEditingController();
  final _cedulaCtrl = TextEditingController();
  final _razonSocialCtrl = TextEditingController();
  String? _tipoPersonaProveedor;
  DateTime? _fechaInicioActividadComercialProveedor;
  // El backend exige RUC y cédula en cada envío de Nivel 1 -- ver
  // utils/proveedor_documents.py::required_documents_for_provider.
  // Certificado bancario y nombramiento son condicionales (ver
  // _tieneCuentaBancaria / _esJuridicaProveedor).
  List<DocumentAttachment> _docsProveedorRuc = [];
  List<DocumentAttachment> _docsProveedorCedula = [];
  List<DocumentAttachment> _docsProveedorCert = [];
  List<DocumentAttachment> _docsProveedorNombramiento = [];
  // 4 fotos del local físico, obligatorias para Natural y Jurídica -- la
  // app apunta a negocios con establecimiento, no a domicilio.
  List<DocumentAttachment> _docsProveedorFotosLocal = [];

  // ── Cuenta bancaria del negocio (solo si aún no tiene ninguna) ─────────
  final _bancoService = BancoService();
  final _cuentaService = CuentaService();
  bool _loadingCuentas = true;
  bool _tieneCuentaBancaria = false;
  List<BancoInfo> _bancos = [];
  int? _cuentaBancoId;
  String? _cuentaTipoCuenta;
  final _cuentaNumeroCtrl = TextEditingController();
  final _cuentaNombreTitularCtrl = TextEditingController();
  final _cuentaCiRucCtrl = TextEditingController();
  final _cuentaEmailCtrl = TextEditingController();

  bool get _isCliente => widget._profileType == _IdentityProfileType.cliente;

  // Cliente que todavía no llegó a N1 aprobado y no tiene una solicitud en
  // revisión: este es el paso obligatorio para pedir, pagar o recibir, así
  // que se destaca distinto de una simple "actualización" opcional.
  bool get _isPendienteN1 =>
      _isCliente &&
      widget.requireFechaNacimiento &&
      _solicitudPendiente == null;

  @override
  void initState() {
    super.initState();
    _fechaNacimiento = widget.fechaNacimientoActual;
    _primerNombreCtrl.text = widget.primerNombreActual ?? '';
    _segundoNombreCtrl.text = widget.segundoNombreActual ?? '';
    _apellidoPaternoCtrl.text = widget.apellidoPaternoActual ?? '';
    _apellidoMaternoCtrl.text = widget.apellidoMaternoActual ?? '';
    _sexo = widget.sexoActual;
    _fechaConstitucion = widget.fechaConstitucionActual;
    _tipoPersonaProveedor = widget.tipoPersonaActual;
    _tipoPersonaSeleccion = widget.tipoPersonaActual;
    _razonSocialCtrl.text = widget.razonSocialActual ?? '';
    _rucCtrl.text = widget.rucActual ?? '';
    _cedulaCtrl.text = widget.cedulaActual ?? '';
    _loadPendiente();
  }

  @override
  void dispose() {
    _service.dispose();
    _numeroCtrl.dispose();
    _primerNombreCtrl.dispose();
    _segundoNombreCtrl.dispose();
    _apellidoPaternoCtrl.dispose();
    _apellidoMaternoCtrl.dispose();
    _numeroRepresentanteCtrl.dispose();
    _primerNombreRepresentanteCtrl.dispose();
    _segundoNombreRepresentanteCtrl.dispose();
    _apellidoPaternoRepresentanteCtrl.dispose();
    _apellidoMaternoRepresentanteCtrl.dispose();
    _rucCtrl.dispose();
    _cedulaCtrl.dispose();
    _razonSocialCtrl.dispose();
    _cuentaNumeroCtrl.dispose();
    _cuentaNombreTitularCtrl.dispose();
    _cuentaCiRucCtrl.dispose();
    _cuentaEmailCtrl.dispose();
    _cuentaService.dispose();
    super.dispose();
  }

  Future<void> _loadPendiente() async {
    setState(() {
      _loading = true;
    });
    try {
      final sol = _isCliente
          ? await _service.getPendienteCliente()
          : await _service.getPendienteProveedor();
      // Sin solicitud en curso: si la última que mandó fue rechazada, se
      // muestra el motivo acá mismo en vez de que solo quede en la campana
      // de notificaciones.
      final rechazada = sol == null
          ? await (_isCliente
                ? _service.getUltimaRechazadaCliente()
                : _service.getUltimaRechazadaProveedor())
          : null;
      if (!mounted) return;
      setState(() {
        _solicitudPendiente = sol;
        _solicitudRechazada = rechazada;
        _loading = false;
      });
      if (!_isCliente) {
        await _loadCuentaBancariaInfo();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  /// Determina si el negocio ya tiene una cuenta bancaria activa -- si no
  /// tiene ninguna, el formulario de Nivel 1 debe pedirla junto con su
  /// certificado (ver identity_update_service.py::submit_actualizacion_proveedor).
  Future<void> _loadCuentaBancariaInfo() async {
    setState(() => _loadingCuentas = true);
    try {
      final results = await Future.wait([
        _bancoService.getBancos(),
        _cuentaService.getCuentasByProveedor(widget.proveedorId!),
      ]);
      if (!mounted) return;
      setState(() {
        _bancos = results[0] as List<BancoInfo>;
        _tieneCuentaBancaria = (results[1] as List).isNotEmpty;
        _loadingCuentas = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingCuentas = false);
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_isCliente) {
      if (_tipoPersonaSeleccion == null) {
        _showError('Selecciona el tipo de persona');
        return;
      }
      if (_docsIdentificacion.isEmpty) {
        _showError('Adjunta al menos un documento de identidad');
        return;
      }
      if (_pideFechaNacimiento) {
        if (_fechaNacimiento == null) {
          _showError('Ingresa tu fecha de nacimiento');
          return;
        }
        final age = _calculateAge(_fechaNacimiento!);
        if (age < 16 || age > 80) {
          _showError('Debes tener entre 16 y 80 años para continuar');
          return;
        }
      }
      if (!_esJuridica) {
        if (_primerNombreCtrl.text.trim().isEmpty ||
            _apellidoPaternoCtrl.text.trim().isEmpty ||
            _sexo == null) {
          _showError('Completa tu nombre, apellido y género');
          return;
        }
      }
      if (_esJuridica) {
        if (_fechaConstitucion == null) {
          _showError('Ingresa la fecha de constitución de la empresa');
          return;
        }
        if (_fechaConstitucion!.isAfter(DateTime.now())) {
          _showError('La fecha de constitución no puede ser futura');
          return;
        }
        if (_tipoIdRepresentante == null ||
            _numeroRepresentanteCtrl.text.trim().isEmpty ||
            _primerNombreRepresentanteCtrl.text.trim().isEmpty ||
            _apellidoPaternoRepresentanteCtrl.text.trim().isEmpty ||
            _sexoRepresentante == null) {
          _showError('Completa los datos del representante legal');
          return;
        }
        if (_fechaNacimientoRepresentante == null) {
          _showError('Ingresa la fecha de nacimiento del representante legal');
          return;
        }
        final repAge = _calculateAge(_fechaNacimientoRepresentante!);
        if (repAge < 18 || repAge > 80) {
          _showError('El representante legal debe tener entre 18 y 80 años');
          return;
        }
        if (_docsRuc.isEmpty) {
          _showError('Adjunta el documento del RUC');
          return;
        }
      }
    } else {
      // RUC y cédula ya son campos obligatorios/opcionales explícitos con su
      // propio validator en _buildProveedorFields() (Form.validate() ya
      // corrió arriba) -- acá solo quedan los chequeos que ese validator no
      // puede cubrir (selección de tipo, datos del representante, edad,
      // documentos).
      if (widget.tipoPersonaActual == null && _tipoPersonaProveedor == null) {
        _showError('Selecciona el tipo de persona (Natural o Jurídica)');
        return;
      }
      if (_fechaInicioActividadComercialProveedor == null) {
        _showError('Ingresa la fecha de inicio de actividad comercial');
        return;
      }
      if (_esJuridicaProveedor) {
        if (_primerNombreRepresentanteCtrl.text.trim().isEmpty ||
            _apellidoPaternoRepresentanteCtrl.text.trim().isEmpty ||
            _sexoRepresentante == null) {
          _showError('Completa los datos del representante legal');
          return;
        }
        if (_fechaNacimientoRepresentante == null) {
          _showError('Ingresa la fecha de nacimiento del representante legal');
          return;
        }
        final repAge = _calculateAge(_fechaNacimientoRepresentante!);
        if (repAge < 18 || repAge > 80) {
          _showError('El representante legal debe tener entre 18 y 80 años');
          return;
        }
      }
      if (_docsProveedorRuc.isEmpty) {
        _showError('Adjunta el documento del RUC');
        return;
      }
      if (_docsProveedorCedula.isEmpty) {
        _showError('Adjunta la cédula');
        return;
      }
      if (_docsProveedorFotosLocal.length < 4) {
        _showError('Sube las 4 fotos del establecimiento');
        return;
      }
      if (!_tieneCuentaBancaria) {
        // Cuenta bancaria: campos ya tienen su propio validator en
        // _buildCuentaBancariaProveedorFields() (Form.validate() ya corrió
        // arriba) -- acá solo falta el banco (AppPickerField) y el
        // certificado, que no son parte del Form estándar.
        if (_cuentaBancoId == null) {
          _showError('Selecciona el banco de la cuenta del negocio');
          return;
        }
        if (_docsProveedorCert.isEmpty) {
          _showError('Adjunta el certificado bancario');
          return;
        }
      }
    }

    setState(() => _submitting = true);
    try {
      SolicitudActualizacionModel? clienteResult;
      if (_isCliente) {
        clienteResult = await _service.submitClienteUpdate(
          clienteId: widget.clienteId!,
          tipoPersona: _tipoPersonaSeleccion!,
          numeroIdentificacion: _numeroCtrl.text.trim(),
          documentos: _docsIdentificacion,
          fechaNacimiento: _pideFechaNacimiento ? _fechaNacimiento : null,
          primerNombre: _esJuridica ? null : _primerNombreCtrl.text.trim(),
          segundoNombre: _esJuridica ? null : _segundoNombreCtrl.text.trim(),
          apellidoPaterno: _esJuridica
              ? null
              : _apellidoPaternoCtrl.text.trim(),
          apellidoMaterno: _esJuridica
              ? null
              : _apellidoMaternoCtrl.text.trim(),
          sexo: _esJuridica ? null : _sexo,
          fechaConstitucion: _esJuridica ? _fechaConstitucion : null,
          docsRuc: _esJuridica ? _docsRuc : null,
          tipoIdentificacionRepresentante: _esJuridica
              ? _tipoIdRepresentante
              : null,
          numeroIdentificacionRepresentante: _esJuridica
              ? _numeroRepresentanteCtrl.text.trim()
              : null,
          primerNombreRepresentante: _esJuridica
              ? _primerNombreRepresentanteCtrl.text.trim()
              : null,
          segundoNombreRepresentante: _esJuridica
              ? _segundoNombreRepresentanteCtrl.text.trim()
              : null,
          apellidoPaternoRepresentante: _esJuridica
              ? _apellidoPaternoRepresentanteCtrl.text.trim()
              : null,
          apellidoMaternoRepresentante: _esJuridica
              ? _apellidoMaternoRepresentanteCtrl.text.trim()
              : null,
          fechaNacimientoRepresentante: _esJuridica
              ? _fechaNacimientoRepresentante
              : null,
          sexoRepresentante: _esJuridica ? _sexoRepresentante : null,
        );
      } else {
        final ruc = _rucCtrl.text.trim();
        final cedula = _cedulaCtrl.text.trim();
        final razonSocial = _razonSocialCtrl.text.trim();
        await _service.submitProveedorUpdate(
          proveedorId: widget.proveedorId!,
          preRuc: ruc.isNotEmpty ? ruc : null,
          preCedula: cedula.isNotEmpty ? cedula : null,
          preRazonSocial: razonSocial.isNotEmpty ? razonSocial : null,
          preFechaInicioActividadComercial:
              _fechaInicioActividadComercialProveedor,
          preTipoPersona: _tipoPersonaProveedor,
          primerNombreRepresentante: _esJuridicaProveedor
              ? _primerNombreRepresentanteCtrl.text.trim()
              : null,
          segundoNombreRepresentante: _esJuridicaProveedor
              ? _segundoNombreRepresentanteCtrl.text.trim()
              : null,
          apellidoPaternoRepresentante: _esJuridicaProveedor
              ? _apellidoPaternoRepresentanteCtrl.text.trim()
              : null,
          apellidoMaternoRepresentante: _esJuridicaProveedor
              ? _apellidoMaternoRepresentanteCtrl.text.trim()
              : null,
          fechaNacimientoRepresentante: _esJuridicaProveedor
              ? _fechaNacimientoRepresentante
              : null,
          sexoRepresentante: _esJuridicaProveedor ? _sexoRepresentante : null,
          cuentaBancoId: _tieneCuentaBancaria ? null : _cuentaBancoId,
          cuentaNumeroCuenta: _tieneCuentaBancaria
              ? null
              : _cuentaNumeroCtrl.text.trim(),
          cuentaTipoCuenta: _tieneCuentaBancaria ? null : _cuentaTipoCuenta,
          cuentaNombreTitular: _tieneCuentaBancaria
              ? null
              : _cuentaNombreTitularCtrl.text.trim(),
          cuentaCiRuc: _tieneCuentaBancaria
              ? null
              : _cuentaCiRucCtrl.text.trim(),
          cuentaEmail:
              _tieneCuentaBancaria || _cuentaEmailCtrl.text.trim().isEmpty
              ? null
              : _cuentaEmailCtrl.text.trim(),
          documentosRuc: _docsProveedorRuc,
          documentosCedula: _docsProveedorCedula,
          documentosCertBancario: _tieneCuentaBancaria
              ? const []
              : _docsProveedorCert,
          documentosNombramiento: _esJuridicaProveedor
              ? _docsProveedorNombramiento
              : const [],
          documentosFotosEstablecimiento: _docsProveedorFotosLocal,
        );
      }

      if (!mounted) return;
      setState(() {
        _submitting = false;
        _expanded = false;
      });
      if (clienteResult != null) {
        await AppDialog.success(
          context,
          title: 'Datos enviados',
          message:
              'Tus datos están en proceso de verificación, pero ya puedes '
              'pedir, pagar y recibir pedidos.',
        );
        if (!mounted) return;
      } else {
        _showSuccess('Solicitud enviada. El administrador la revisará pronto.');
      }
      await _loadPendiente();
      widget.onSolicitudEnviada?.call();
    } on IdentityUpdateException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showError('Error inesperado: $e');
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    AppTheme.showErrorToast(context, msg);
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    AppTheme.showSuccessToast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.standalone) {
      if (_loading) {
        return const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryColor),
        );
      }
      return _buildBody();
    }

    final destacado = _isPendienteN1;
    return Card(
      margin: EdgeInsets.symmetric(
        vertical: AppTheme.scale(context, AppTheme.spacing8),
      ),
      color: destacado ? AppTheme.warningColor.withValues(alpha: 0.05) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius10),
        side: destacado
            ? BorderSide(color: AppTheme.warningColor.withValues(alpha: 0.4))
            : BorderSide.none,
      ),
      child: Column(children: [_buildHeader(), if (_expanded) _buildBody()]),
    );
  }

  Widget _buildHeader() {
    final destacado = _isPendienteN1;
    final iconColor = destacado
        ? AppTheme.warningColor
        : AppTheme.secondaryColor;
    return InkWell(
      onTap: () {
        if (_solicitudPendiente != null) return; // no abrir si hay pendiente
        setState(() => _expanded = !_expanded);
      },
      borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppTheme.scale(context, AppTheme.spacing16),
          vertical: AppTheme.scale(context, AppTheme.spacing14),
        ),
        child: Row(
          children: [
            Icon(
              destacado ? LucideIcons.shieldAlert : LucideIcons.idCard,
              color: iconColor,
            ),
            SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    destacado
                        ? 'Completar datos de identidad'
                        : 'Actualizar documentos de identidad',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: AppTheme.scaleText(context, 14),
                      color: destacado ? AppTheme.warningColor : null,
                    ),
                  ),
                  SizedBox(height: AppTheme.scale(context, AppTheme.spacing2)),
                  Text(_currentIdentityLabel(), style: AppTheme.caption),
                ],
              ),
            ),
            _buildStatusBadge(),
          ],
        ),
      ),
    );
  }

  String _currentIdentityLabel() {
    if (_isCliente) {
      final tipo = widget.tipoIdentificacionActual;
      final num = widget.numeroIdentificacionActual;
      if (tipo == null || num == null) {
        return _isPendienteN1
            ? 'Obligatorio para pedir, pagar o recibir'
            : 'Sin documento registrado';
      }
      return '$tipo: $num';
    } else {
      final ruc = widget.rucActual ?? '—';
      return 'RUC: $ruc';
    }
  }

  Widget _buildStatusBadge() {
    if (_loading) {
      return SizedBox(
        width: AppTheme.scale(context, AppTheme.spacing16),
        height: AppTheme.scale(context, AppTheme.spacing16),
        child: const CircularProgressIndicator(strokeWidth: 2),
      );
    }

    if (_solicitudPendiente != null) {
      return _chipEstado(_solicitudPendiente!.estado);
    }

    return Icon(
      _expanded ? LucideIcons.chevronUp : LucideIcons.pencil,
      color: AppTheme.secondaryColor,
      size: AppTheme.icon20,
    );
  }

  Widget _chipEstado(EstadoSolicitudActualizacionEnum estado) {
    final Color color;
    final String label;
    switch (estado) {
      case EstadoSolicitudActualizacionEnum.pendiente:
        color = AppTheme.warningColor;
        label = 'En revisión';
      case EstadoSolicitudActualizacionEnum.aprobado:
        color = AppTheme.secondaryColor;
        label = 'Aprobado';
      case EstadoSolicitudActualizacionEnum.rechazado:
        color = AppTheme.errorColor;
        label = 'Rechazado';
    }
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppTheme.scale(context, AppTheme.spacing8),
        vertical: AppTheme.scale(context, AppTheme.spacing3),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: AppTheme.scaleText(context, 12),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_solicitudPendiente != null) {
      return _buildPendingBanner();
    }
    // Cuenta ya validada: el formulario de autoservicio auto-aprobaba
    // cualquier cambio sin revisión (Natural<->Jurídica, cédula, RUC,
    // nombre, etc.), lo que dejaba la cuenta a medio migrar entre estados
    // ya validados. Una vez aprobada, cualquier corrección pasa por
    // soporte -- acá no se ofrece ni siquiera el formulario.
    if (widget.tipoPersonaBloqueado) {
      return _buildIdentidadValidadaBanner();
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        0,
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.standalone) const Divider(),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing4)),
            if (_solicitudRechazada != null) ...[
              _buildRechazadaBanner(_solicitudRechazada!),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],
            if (!_isCliente) ...[
              _buildInfoBanner(),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
            ],
            if (_isCliente)
              ..._buildClienteFields()
            else
              ..._buildProveedorFields(),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            if (_submitting)
              const Center(child: CircularProgressIndicator())
            else
              CustomButton(
                text: 'Enviar ',
                variant: ButtonVariant.green,
                onPressed: _submit,
                leadingIcon: const Icon(
                  LucideIcons.send,
                  size: AppTheme.icon18,
                  color: AppTheme.white,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingBanner() {
    final sol = _solicitudPendiente!;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        0,
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
        decoration: BoxDecoration(
          color: AppTheme.warningBackground,
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.hourglass,
                  color: AppTheme.warningColor,
                  size: AppTheme.icon18,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                Text(
                  'Solicitud en revisión',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.warningColor,
                  ),
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              'Enviaste una solicitud el ${_formatDate(sol.createdAt)}. '
              'El administrador la revisará pronto. '
              'Podrás enviar una nueva solicitud una vez que sea resuelta.',
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.warningColor,
              ),
            ),
            if (sol.preNumeroIdentificacion != null || sol.preRuc != null) ...[
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
              Text(
                _isCliente
                    ? 'Nuevo número propuesto: ${sol.preNumeroIdentificacion}'
                    : 'Nuevo RUC propuesto: ${sol.preRuc ?? sol.preNumeroIdentificacion}',
                style: TextStyle(
                  fontSize: AppTheme.scaleText(context, 12),
                  fontWeight: FontWeight.w500,
                  color: AppTheme.warningColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIdentidadValidadaBanner() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.scale(context, AppTheme.spacing16),
        0,
        AppTheme.scale(context, AppTheme.spacing16),
        AppTheme.scale(context, AppTheme.spacing16),
      ),
      child: Container(
        padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppTheme.radius6),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.shieldCheck,
                  color: AppTheme.secondaryColor,
                  size: AppTheme.icon18,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
                Text(
                  'Identidad validada',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.secondaryColor,
                  ),
                ),
              ],
            ),
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              'Ya validamos tu identidad, así que estos datos no se pueden '
              'editar directamente. Si necesitás corregir algo (documento, '
              'nombre, tipo de persona, etc.), contactá a soporte.',
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRechazadaBanner(SolicitudActualizacionModel sol) {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing12)),
      decoration: BoxDecoration(
        color: AppTheme.errorBackground,
        borderRadius: BorderRadius.circular(AppTheme.radius6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.circleAlert,
                color: AppTheme.errorColor,
                size: AppTheme.icon18,
              ),
              SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
              Text(
                'Tu solicitud anterior fue rechazada',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.errorColor,
                ),
              ),
            ],
          ),
          if (sol.motivoRechazo != null) ...[
            SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
            Text(
              sol.motivoRechazo!,
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.errorColor,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoBanner() {
    return Container(
      padding: EdgeInsets.all(AppTheme.scale(context, AppTheme.spacing10)),
      decoration: BoxDecoration(
        color: AppTheme.infoBackground,
        borderRadius: BorderRadius.circular(AppTheme.radius6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.info,
            size: AppTheme.icon16,
            color: AppTheme.infoColor,
          ),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing8)),
          Expanded(
            child: Text(
              'Los nuevos datos no se aplican de inmediato. '
              'El administrador revisará la solicitud y los documentos antes de aprobarla.',
              textAlign: TextAlign.justify,
              style: TextStyle(
                fontSize: AppTheme.scaleText(context, 12),
                color: AppTheme.infoColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _numeroIdentificacionLabel() {
    switch (_tipoPersonaSeleccion) {
      case 'JURIDICA':
        return 'Número de RUC';
      case 'EXTRANJERO_NO_NACIONALIZADO':
        return 'Número de pasaporte';
      default:
        return 'Número de cédula';
    }
  }

  String _documentoIdentidadLabel() {
    if (_esJuridica) return 'Cédula del representante legal';
    if (_esPasaporte) return 'Pasaporte';
    return 'Cédula / Identificación';
  }

  // Mismas reglas que ya aplica el backend en identification.py (dígito
  // verificador MODULO_10 y serie 30 para NUI) -- acá solo se valida forma
  // (dígitos y longitud) para dar feedback inmediato; el checksum real lo
  // hace el servidor al enviar la solicitud.
  int? _numeroIdentificacionMaxLength() {
    switch (_tipoPersonaSeleccion) {
      case 'JURIDICA':
        return 13;
      case 'NATURAL':
      case 'EXTRANJERO_NACIONALIZADO':
        return 10;
      default:
        return null; // pasaporte: sin límite de longitud
    }
  }

  List<TextInputFormatter>? _numeroIdentificacionFormatters() {
    if (_esPasaporte) return null;
    return [FilteringTextInputFormatter.digitsOnly];
  }

  String? _validateNumeroIdentificacion(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return 'Campo requerido';
    switch (_tipoPersonaSeleccion) {
      case 'NATURAL':
        if (value.length != 10) return 'La cédula debe tener 10 dígitos';
        return null;
      case 'JURIDICA':
        if (value.length != 13) return 'El RUC debe tener 13 dígitos';
        return null;
      case 'EXTRANJERO_NACIONALIZADO':
        if (value.length != 10 || !value.startsWith('30')) {
          return 'El NUI debe tener 10 dígitos e iniciar con 30';
        }
        return null;
      default:
        if (value.length < 4) return 'Mínimo 4 caracteres';
        return null;
    }
  }

  String _documentoIdentidadDescripcion() {
    if (_esPasaporte) {
      return 'Sube una foto o PDF de la página de datos de tu pasaporte';
    }
    return 'Suba una selfie con tu documento de identificación';
  }

  List<Widget> _buildClienteFields() {
    return [
      const FormSectionLabel('Tipo de persona'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormDropdown<String>(
        label: 'Tipo de persona',
        icon: LucideIcons.userCheck,
        isRequired: true,
        value: _tipoPersonaSeleccion,
        enabled: !widget.tipoPersonaBloqueado,
        items: _tipoPersonaOpciones,
        onChanged: (v) => setState(() {
          // Cada tipo tiene su propio formato/longitud de número -- un valor
          // que ya escribió con el tipo anterior podría no calzar con el
          // nuevo y disparar un error de validación que no viene a cuento.
          _numeroCtrl.clear();
          _tipoPersonaSeleccion = v;
          if (v != 'JURIDICA') {
            _fechaConstitucion = null;
            _tipoIdRepresentante = null;
            _numeroRepresentanteCtrl.clear();
            _primerNombreRepresentanteCtrl.clear();
            _segundoNombreRepresentanteCtrl.clear();
            _apellidoPaternoRepresentanteCtrl.clear();
            _apellidoMaternoRepresentanteCtrl.clear();
            _fechaNacimientoRepresentante = null;
            _sexoRepresentante = null;
            _docsRuc = [];
          }
        }),
      ),
      if (widget.tipoPersonaBloqueado) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
        Text(
          'Tu cuenta ya fue aprobada como '
          '${_tipoPersonaLabel(_tipoPersonaSeleccion)}. Para cambiar el '
          'tipo de persona contacta a soporte.',
          style: AppTheme.caption.copyWith(color: AppTheme.textTertiary),
        ),
      ],
      if (!_esJuridica) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
        const Divider(),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        const FormSectionLabel('Datos personales'),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormField(
          controller: _primerNombreCtrl,
          label: 'Primer nombre',
          icon: LucideIcons.user,
          isRequired: true,
          textCapitalization: TextCapitalization.words,
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormField(
          controller: _segundoNombreCtrl,
          label: 'Segundo nombre (opcional)',
          icon: LucideIcons.user,
          textCapitalization: TextCapitalization.words,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormField(
          controller: _apellidoPaternoCtrl,
          label: 'Apellido paterno',
          icon: LucideIcons.user,
          isRequired: true,
          textCapitalization: TextCapitalization.words,
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormField(
          controller: _apellidoMaternoCtrl,
          label: 'Apellido materno (opcional)',
          icon: LucideIcons.user,
          textCapitalization: TextCapitalization.words,
        ),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormDropdown<String>(
          label: 'Género',
          icon: LucideIcons.user,
          isRequired: true,
          value: _sexo,
          items: const [
            DropdownMenuItem(value: 'M', child: Text('Masculino')),
            DropdownMenuItem(value: 'F', child: Text('Femenino')),
          ],
          onChanged: (v) => setState(() => _sexo = v),
        ),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      const FormSectionLabel('Datos de identificación'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _numeroCtrl,
        label: _numeroIdentificacionLabel(),
        icon: LucideIcons.hash,
        isRequired: true,
        // El pasaporte es el único de los 4 tipos que admite letras (p.ej.
        // "AB123456") -- con teclado numérico el usuario no puede escribirlo.
        keyboardType: _esPasaporte ? TextInputType.text : TextInputType.number,
        textCapitalization: _esPasaporte
            ? TextCapitalization.characters
            : TextCapitalization.none,
        maxLength: _numeroIdentificacionMaxLength(),
        inputFormatters: _numeroIdentificacionFormatters(),
        validator: _validateNumeroIdentificacion,
      ),
      // Jurídica no tiene fecha de nacimiento propia -- la persona con fecha
      // de nacimiento acá es el representante legal, más abajo.
      if (_pideFechaNacimiento) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppDateField(
          label: 'Fecha de nacimiento',
          icon: LucideIcons.cake,
          value: _fechaNacimiento,
          isRequired: true,
          placeholder: '',
          onTap: () async {
            final picked = await showAppDatePicker(
              context: context,
              initialDate: _fechaNacimiento ?? DateTime(1990),
              firstDate: DateTime(1900),
              lastDate: DateTime.now().subtract(const Duration(days: 16 * 365)),
            );
            if (picked != null) setState(() => _fechaNacimiento = picked);
          },
        ),
      ],
      if (_esJuridica) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppDateField(
          label: 'Fecha de constitución',
          icon: LucideIcons.building2,
          value: _fechaConstitucion,
          isRequired: true,
          placeholder: '',
          onTap: () async {
            final picked = await showAppDatePicker(
              context: context,
              initialDate: _fechaConstitucion ?? DateTime(2000),
              firstDate: DateTime(1900),
              lastDate: DateTime.now(),
            );
            if (picked != null) setState(() => _fechaConstitucion = picked);
          },
        ),
        ..._buildRepresentanteFields(),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      DocumentUploadWidget(
        label: _documentoIdentidadLabel(),
        description: _documentoIdentidadDescripcion(),
        attachments: _docsIdentificacion,
        onChanged: (docs) => setState(() => _docsIdentificacion = docs),
        emptyIconAsset: 'lib/assets/icons/id_card_upload.png',
        // Un documento de identidad nunca es un PDF -- sin esto, el widget
        // arranca en el selector genérico (botón "Agregar documento") y la
        // ilustración de emptyIconAsset nunca llega a mostrarse porque esa
        // pantalla es la que se ve ANTES de elegir foto/PDF, no el slot de
        // foto en sí.
        allowPdf: false,
        photoMinCount: 1,
        // Una sola foto siempre: para cédula es la cara frontal (con el
        // rostro visible); un pasaporte tampoco tiene "dorso", solo la
        // página de datos personales.
        photoMaxCount: 1,
        slotLabels: _esPasaporte
            ? const ['Página de datos personales']
            : const ['Selfie con tu documento de identificación'],
      ),
      if (_esJuridica) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        const FormSectionLabel('Documento del RUC'),
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        DocumentUploadWidget(
          label: 'RUC activo',
          description: 'Sube una foto o PDF del RUC de la empresa',
          attachments: _docsRuc,
          onChanged: (docs) => setState(() => _docsRuc = docs),
          photoMinCount: 1,
          photoMaxCount: 2,
          slotLabels: const [
            'Página principal del RUC',
            'Página adicional (si aplica)',
          ],
        ),
      ],
    ];
  }

  List<Widget> _buildRepresentanteFields() {
    return [
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
      const Divider(),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      const FormSectionLabel('Representante legal'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormDropdown<String>(
        label: 'Tipo de identificación del representante',
        icon: LucideIcons.creditCard,
        isRequired: true,
        value: _tipoIdRepresentante,
        items: const [
          DropdownMenuItem(value: 'CEDULA', child: Text('Cédula')),
          DropdownMenuItem(value: 'RUC', child: Text('RUC')),
        ],
        onChanged: (v) => setState(() {
          // La cédula (10 dígitos) y el RUC (13) tienen largo distinto -- un
          // número ya escrito con el tipo anterior podría no calzar con el
          // nuevo límite.
          _numeroRepresentanteCtrl.clear();
          _tipoIdRepresentante = v;
        }),
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _numeroRepresentanteCtrl,
        label: 'Número de identificación del representante',
        icon: LucideIcons.idCard,
        isRequired: true,
        keyboardType: TextInputType.number,
        maxLength: _tipoIdRepresentante == 'RUC' ? 13 : 10,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(
            _tipoIdRepresentante == 'RUC' ? 13 : 10,
          ),
        ],
        validator: (v) {
          final val = v?.trim() ?? '';
          if (val.isEmpty) return 'Campo requerido';
          final esperado = _tipoIdRepresentante == 'RUC' ? 13 : 10;
          if (val.length != esperado) {
            return _tipoIdRepresentante == 'RUC'
                ? 'El RUC debe tener exactamente 13 dígitos'
                : 'La cédula debe tener exactamente 10 dígitos';
          }
          return null;
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _primerNombreRepresentanteCtrl,
        label: 'Primer nombre',
        icon: LucideIcons.user,
        isRequired: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _segundoNombreRepresentanteCtrl,
        label: 'Segundo nombre (opcional)',
        icon: LucideIcons.user,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _apellidoPaternoRepresentanteCtrl,
        label: 'Apellido paterno',
        icon: LucideIcons.user,
        isRequired: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _apellidoMaternoRepresentanteCtrl,
        label: 'Apellido materno (opcional)',
        icon: LucideIcons.user,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppDateField(
        label: 'Fecha de nacimiento del representante',
        icon: LucideIcons.cake,
        value: _fechaNacimientoRepresentante,
        isRequired: true,
        placeholder: '',
        onTap: () async {
          final picked = await showAppDatePicker(
            context: context,
            initialDate: _fechaNacimientoRepresentante ?? DateTime(1985),
            firstDate: DateTime(1940),
            lastDate: DateTime.now().subtract(const Duration(days: 18 * 365)),
          );
          if (picked != null) {
            setState(() => _fechaNacimientoRepresentante = picked);
          }
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormDropdown<String>(
        label: 'Género del representante',
        icon: LucideIcons.user,
        isRequired: true,
        value: _sexoRepresentante,
        items: const [
          DropdownMenuItem(value: 'M', child: Text('Masculino')),
          DropdownMenuItem(value: 'F', child: Text('Femenino')),
        ],
        onChanged: (v) => setState(() => _sexoRepresentante = v),
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      const Divider(),
    ];
  }

  List<Widget> _buildProveedorFields() {
    final esJuridica = _esJuridicaProveedor;
    // Persona Natural sin cuenta aún: la cédula no se pide acá -- vive una
    // sola vez en "Cuenta bancaria del negocio" (ver
    // _buildCuentaBancariaProveedorFields) y ese mismo valor identifica al
    // proveedor (submit_actualizacion_proveedor la deriva de cuenta_ci_ruc).
    // Si ya tiene cuenta (corrección posterior, sin esa sección) se vuelve
    // a pedir acá porque no hay de dónde derivarla.
    final mostrarCedulaEnIdentificacion = !esJuridica && _tieneCuentaBancaria;
    return [
      const FormSectionLabel('Tipo de persona'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormDropdown<String>(
        label: 'Tipo de persona',
        icon: LucideIcons.userCheck,
        isRequired: true,
        value: _tipoPersonaProveedor,
        enabled: !widget.tipoPersonaBloqueado,
        items: const [
          DropdownMenuItem(value: 'N', child: Text('Natural')),
          DropdownMenuItem(value: 'J', child: Text('Jurídica')),
        ],
        onChanged: (v) => setState(() {
          final cambiaDeJuridica = _tipoPersonaProveedor == 'J' && v != 'J';
          _tipoPersonaProveedor = v;
          if (v != 'J') {
            // Cambió a Natural: los datos del representante legal ya no
            // aplican, se descartan para no reenviarlos por error.
            _primerNombreRepresentanteCtrl.clear();
            _segundoNombreRepresentanteCtrl.clear();
            _apellidoPaternoRepresentanteCtrl.clear();
            _apellidoMaternoRepresentanteCtrl.clear();
            _fechaNacimientoRepresentante = null;
            _sexoRepresentante = null;
            _docsProveedorNombramiento = [];
          }
          if (cambiaDeJuridica) {
            // La cédula que se haya escrito era la del representante --
            // no vale como identidad propia del proveedor Natural, y si
            // ya tiene cuenta bancaria el campo cambia de sentido (pasa a
            // ser la cédula del proveedor mismo, no la de otra persona).
            _cedulaCtrl.clear();
            _docsProveedorCedula = [];
          }
        }),
      ),
      if (widget.tipoPersonaBloqueado) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing6)),
        Text(
          'Tu cuenta ya fue aprobada como '
          '${esJuridica ? 'Jurídica' : 'Natural'}. Para cambiar el tipo de '
          'persona contacta a soporte.',
          style: AppTheme.caption.copyWith(color: AppTheme.textTertiary),
        ),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      FormSectionLabel(
        esJuridica
            ? 'Datos de identificación del negocio'
            : 'Datos de identificación',
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _rucCtrl,
        label: 'RUC',
        icon: LucideIcons.hash,
        isRequired: true,
        keyboardType: TextInputType.number,
        maxLength: 13,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(13),
        ],
        validator: (v) {
          final val = v?.trim() ?? '';
          if (val.isEmpty) return 'Campo requerido';
          if (!RegExp(r'^\d{13}$').hasMatch(val)) {
            return 'El RUC debe tener exactamente 13 dígitos';
          }
          return null;
        },
      ),
      if (mostrarCedulaEnIdentificacion) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        AppFormField(
          controller: _cedulaCtrl,
          label: 'Cédula',
          icon: LucideIcons.idCard,
          isRequired: true,
          keyboardType: TextInputType.number,
          maxLength: 10,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          validator: (v) {
            final val = v?.trim() ?? '';
            if (val.isEmpty) return 'Campo requerido';
            if (!RegExp(r'^\d{10}$').hasMatch(val)) {
              return 'La cédula debe tener exactamente 10 dígitos';
            }
            return null;
          },
        ),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _razonSocialCtrl,
        label: 'Razón social',
        hintText: 'Nombre registrado ante el SRI',
        icon: LucideIcons.building2,
        isRequired: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppDateField(
        label: 'Fecha de inicio de actividad comercial',
        icon: LucideIcons.building2,
        value: _fechaInicioActividadComercialProveedor,
        isRequired: true,
        placeholder: '',
        onTap: () async {
          final picked = await showAppDatePicker(
            context: context,
            initialDate:
                _fechaInicioActividadComercialProveedor ?? DateTime(2000),
            firstDate: DateTime(1900),
            lastDate: DateTime.now(),
          );
          if (picked != null) {
            setState(() => _fechaInicioActividadComercialProveedor = picked);
          }
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      DocumentUploadWidget(
        label: esJuridica ? 'RUC ' : 'RUC activo',
        attachments: _docsProveedorRuc,
        onChanged: (docs) => setState(() => _docsProveedorRuc = docs),
        photoMinCount: 1,
        photoMaxCount: 2,
        slotLabels: const [
          'Página principal del RUC',
          'Página adicional (si aplica)',
        ],
      ),
      if (mostrarCedulaEnIdentificacion) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
        DocumentUploadWidget(
          label: 'Cédula',
          description: 'Suba una selfie con tu documento de identificación',
          attachments: _docsProveedorCedula,
          onChanged: (docs) => setState(() => _docsProveedorCedula = docs),
          emptyIconAsset: 'lib/assets/icons/id_card_upload.png',
          allowPdf: false,
          photoMinCount: 1,
          photoMaxCount: 1,
          slotLabels: const ['Selfie con tu documento de identificación'],
        ),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
      const Divider(),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      Row(
        children: [
          const FormSectionLabel('Fotos del establecimiento'),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing4)),
          Tooltip(
            triggerMode: TooltipTriggerMode.tap,
            message:
                'tienda bolsillo es para negocios con local físico -- sube '
                '4 fotos que lo muestren claramente.',
            textStyle: TextStyle(
              color: AppTheme.white,
              fontSize: AppTheme.scaleText(context, 12),
            ),
            decoration: BoxDecoration(
              color: AppTheme.textPrimary,
              borderRadius: BorderRadius.circular(AppTheme.radius6),
            ),
            child: Icon(
              LucideIcons.circleHelp,
              size: AppTheme.icon16,
              color: AppTheme.textTertiary,
            ),
          ),
        ],
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing10)),
      DocumentUploadWidget(
        label: '',
        attachments: _docsProveedorFotosLocal,
        onChanged: (docs) => setState(() => _docsProveedorFotosLocal = docs),
        allowPdf: false,
        photoMinCount: 4,
        photoMaxCount: 4,
        slotLabels: const [
          'Fachada / entrada',
          'Rótulo o letrero',
          'Interior 1',
          'Interior 2',
        ],
      ),
      if (esJuridica) ..._buildRepresentanteLegalProveedorFields(),
      if (!_tieneCuentaBancaria) ..._buildCuentaBancariaProveedorFields(),
    ];
  }

  /// Datos de la cuenta bancaria del negocio -- solo se piden cuando el
  /// proveedor todavía no tiene ninguna cuenta activa. Se envían junto con
  /// su certificado bancario para que nunca queden desconectados (ver
  /// identity_update_service.py::submit_actualizacion_proveedor). Mismos
  /// campos/validaciones que widgets/cuenta/cuenta_form_sheet.dart.
  List<Widget> _buildCuentaBancariaProveedorFields() {
    return [
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
      const Divider(),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      const FormSectionLabel('Cuenta bancaria del negocio'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppPickerField(
        label: 'Banco',
        icon: LucideIcons.landmark,
        isRequired: true,
        placeholder: _loadingCuentas
            ? 'Cargando bancos...'
            : 'Buscar y seleccionar tu banco',
        value: _bancos
            .where((b) => b.id == _cuentaBancoId)
            .map((b) => b.nombreBanco)
            .firstOrNull,
        onTap: _loadingCuentas ? null : _openBancoSheet,
        validator: (_) => _cuentaBancoId == null ? 'Selecciona un banco' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      AppFormDropdown<String>(
        value: _cuentaTipoCuenta,
        label: 'Tipo de cuenta',
        icon: LucideIcons.creditCard,
        isRequired: true,
        items: [
          if (_bancoSeleccionado?.esBanco ?? true)
            const DropdownMenuItem(
              value: 'CORRIENTE',
              child: Text('Corriente'),
            ),
          const DropdownMenuItem(value: 'AHORROS', child: Text('Ahorros')),
        ],
        onChanged: (v) => setState(() => _cuentaTipoCuenta = v),
        validator: (v) => v == null ? 'Selecciona el tipo' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      AppFormField(
        controller: _cuentaNumeroCtrl,
        label: 'Número de cuenta',
        icon: LucideIcons.hash,
        isRequired: true,
        keyboardType: TextInputType.number,
        maxLength: 15,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(15),
        ],
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo obligatorio' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      AppFormField(
        controller: _cuentaNombreTitularCtrl,
        label: 'Nombre del titular',
        icon: LucideIcons.user,
        isRequired: true,
        maxLength: 150,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo obligatorio' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      AppFormField(
        controller: _cuentaCiRucCtrl,
        label: 'Cédula del titular',
        icon: LucideIcons.idCard,
        isRequired: true,
        keyboardType: TextInputType.number,
        maxLength: 10,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        validator: (v) {
          final val = v?.trim() ?? '';
          if (val.isEmpty) return 'Campo requerido';
          if (!RegExp(r'^\d{10}$').hasMatch(val)) {
            return 'La cédula debe tener exactamente 10 dígitos';
          }
          return null;
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      AppFormField(
        controller: _cuentaEmailCtrl,
        label: 'Email (opcional)',
        icon: LucideIcons.mail,
        keyboardType: TextInputType.emailAddress,
        maxLength: 100,
        validator: (v) {
          final email = v?.trim() ?? '';
          if (email.isEmpty) return null;
          if (!RegExp(r'^[\w\.-]+@[\w\.-]+$').hasMatch(email)) {
            return 'Email debe tener un @ válido';
          }
          return null;
        },
      ),
      if (!_esJuridicaProveedor) ...[
        SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        DocumentUploadWidget(
          label: 'Cédula',
          description: 'Suba una selfie con tu documento de identificación',
          attachments: _docsProveedorCedula,
          onChanged: (docs) => setState(() => _docsProveedorCedula = docs),
          emptyIconAsset: 'lib/assets/icons/id_card_upload.png',
          allowPdf: false,
          photoMinCount: 1,
          photoMaxCount: 1,
          slotLabels: const ['Selfie con tu documento de identificación'],
        ),
      ],
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      DocumentUploadWidget(
        label: 'Certificado bancario',
        attachments: _docsProveedorCert,
        onChanged: (docs) => setState(() => _docsProveedorCert = docs),
        photoMinCount: 1,
        photoMaxCount: 1,
      ),
    ];
  }

  /// Datos del representante legal para proveedor Jurídica. Reutiliza los
  /// mismos controllers que el bloque análogo de cliente
  /// (_buildRepresentanteFields) -- es seguro porque un mismo widget solo
  /// está activo en modo cliente O proveedor, nunca ambos. A diferencia de
  /// cliente, no se pide tipo de identificación del representante acá:
  /// Proveedor no tiene esa columna por separado, siempre es cédula.
  List<Widget> _buildRepresentanteLegalProveedorFields() {
    return [
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
      const Divider(),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
      const FormSectionLabel('Representante legal'),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _primerNombreRepresentanteCtrl,
        label: 'Primer nombre',
        icon: LucideIcons.user,
        isRequired: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _segundoNombreRepresentanteCtrl,
        label: 'Segundo nombre (opcional)',
        icon: LucideIcons.user,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _apellidoPaternoRepresentanteCtrl,
        label: 'Apellido paterno',
        icon: LucideIcons.user,
        isRequired: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) =>
            (v == null || v.trim().isEmpty) ? 'Campo requerido' : null,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _apellidoMaternoRepresentanteCtrl,
        label: 'Apellido materno (opcional)',
        icon: LucideIcons.user,
        textCapitalization: TextCapitalization.words,
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppDateField(
        label: 'Fecha de nacimiento del representante',
        icon: LucideIcons.cake,
        value: _fechaNacimientoRepresentante,
        isRequired: true,
        placeholder: '',
        onTap: () async {
          final picked = await showAppDatePicker(
            context: context,
            initialDate: _fechaNacimientoRepresentante ?? DateTime(1985),
            firstDate: DateTime(1940),
            lastDate: DateTime.now().subtract(const Duration(days: 18 * 365)),
          );
          if (picked != null) {
            setState(() => _fechaNacimientoRepresentante = picked);
          }
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormDropdown<String>(
        label: 'Género del representante',
        icon: LucideIcons.user,
        isRequired: true,
        value: _sexoRepresentante,
        items: const [
          DropdownMenuItem(value: 'M', child: Text('Masculino')),
          DropdownMenuItem(value: 'F', child: Text('Femenino')),
        ],
        onChanged: (v) => setState(() => _sexoRepresentante = v),
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      AppFormField(
        controller: _cedulaCtrl,
        label: 'Cédula del representante legal',
        icon: LucideIcons.idCard,
        isRequired: true,
        keyboardType: TextInputType.number,
        maxLength: 10,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        validator: (v) {
          final val = v?.trim() ?? '';
          if (val.isEmpty) return 'Campo requerido';
          if (!RegExp(r'^\d{10}$').hasMatch(val)) {
            return 'La cédula debe tener exactamente 10 dígitos';
          }
          return null;
        },
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      DocumentUploadWidget(
        label: 'Cédula del representante legal',
        description: 'Suba una selfie con tu documento de identificación',
        attachments: _docsProveedorCedula,
        onChanged: (docs) => setState(() => _docsProveedorCedula = docs),
        emptyIconAsset: 'lib/assets/icons/id_card_upload.png',
        allowPdf: false,
        photoMinCount: 1,
        photoMaxCount: 1,
        slotLabels: const ['Selfie con tu documento de identificación'],
      ),
      SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
      DocumentUploadWidget(
        label: 'Nombramiento del representante legal (opcional)',
        description: 'Sube una foto o PDF del nombramiento vigente',
        attachments: _docsProveedorNombramiento,
        onChanged: (docs) => setState(() => _docsProveedorNombramiento = docs),
        photoMinCount: 0,
        photoMaxCount: 1,
      ),
    ];
  }

  int _calculateAge(DateTime birth) {
    final now = DateTime.now();
    var age = now.year - birth.year;
    if (now.month < birth.month ||
        (now.month == birth.month && now.day < birth.day)) {
      age--;
    }
    return age;
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/'
        '${dt.month.toString().padLeft(2, '0')}/'
        '${dt.year}';
  }
}
