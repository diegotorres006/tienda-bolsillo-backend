import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/config/flutter_plataform.dart';
import 'package:tienda_bolsillo/models/chat_model.dart';
import 'package:tienda_bolsillo/screens/calificacion_screen.dart';
import 'package:tienda_bolsillo/screens/chat_list_screen.dart';
import 'package:tienda_bolsillo/screens/conversacion_screen.dart';
import 'package:tienda_bolsillo/screens/entrega_detalle_screen.dart';
import 'package:tienda_bolsillo/screens/transacciones_list_screen.dart';
import 'package:tienda_bolsillo/screens/edit_provider_profile_screen.dart';
import 'package:tienda_bolsillo/screens/login_screen.dart';
import 'package:tienda_bolsillo/screens/cliente_shell_screen.dart';
import 'package:tienda_bolsillo/screens/provider_layout.dart';
import 'package:tienda_bolsillo/screens/update_required_screen.dart';
import 'package:tienda_bolsillo/screens/incoming_call_screen.dart';
import 'package:tienda_bolsillo/screens/buscar_producto_screen.dart';
import 'package:tienda_bolsillo/screens/mis_pedidos_screen.dart';
import 'package:tienda_bolsillo/screens/entregas_screen.dart';
import 'package:tienda_bolsillo/screens/cliente_perfil_screen.dart';
import 'package:tienda_bolsillo/screens/notifications_screen.dart';
import 'package:tienda_bolsillo/screens/edit_customer_profile_screen.dart';
import 'package:tienda_bolsillo/screens/cuentas_usuario_screen.dart';
import 'package:tienda_bolsillo/screens/proveedor_direcciones_screen.dart';
import 'package:tienda_bolsillo/screens/provider_business_categories_screen.dart';
import 'package:tienda_bolsillo/screens/forgot_password_screen.dart';
import 'package:tienda_bolsillo/screens/otp_verification_screen.dart';
import 'package:tienda_bolsillo/screens/reset_password_screen.dart';
import 'package:tienda_bolsillo/screens/password_success_screen.dart';
import 'package:tienda_bolsillo/screens/subscripcion_proovider.dart';
import 'package:tienda_bolsillo/screens/mis_direcciones_screen.dart';
import 'package:tienda_bolsillo/screens/orden_proveedor_screen.dart';
import 'package:tienda_bolsillo/screens/gestion_sucursales_screen.dart';
import 'package:tienda_bolsillo/screens/activar_sucursal_screen.dart';
import 'package:tienda_bolsillo/screens/traslados_pendientes_screen.dart';
import 'package:tienda_bolsillo/screens/cadena_escalamiento_screen.dart';
import 'package:tienda_bolsillo/screens/proforma_viewer_screen.dart';

class AppRoutes {
  static const String calificacion = '/calificacion';
  static const String transaccionDetalle = '/transacciones/detalle';
  static const String transaccionesList = '/transacciones';
  static const String chatList = '/chat';
  static const String chatConversacion = '/chat/conversacion';
  static const String editProfileNatural = '/edit-profile-natural';
  static const String editProfileJuridico = '/edit-profile-juridico';
  static const String notifications = '/notifications';
  static const String clientProfileEdit = '/client/profile/edit';
  static const String clientAddresses = '/client/addresses';
  static const String providerProfileEdit = '/provider/profile/edit';
  static const String providerAddresses = '/provider/addresses';
  static const String providerCategories = '/provider/categories';
  static const String userBankAccounts = '/user/bank-accounts';
  static const String subscription = '/subscription';
  static const String ordenProveedor = '/proveedor/orden';

  // Nuevas rutas homologadas
  static const String login = '/login';
  static const String clienteShell = '/cliente';
  static const String providerLayout = '/provider';
  static const String updateRequired = '/update-required';
  static const String incomingCall = '/incoming-call';
  static const String buscarProducto = '/buscar-producto';
  static const String misSolicitudes = '/mis-solicitudes';
  static const String entregas = '/entregas';
  static const String clientePerfil = '/cliente/perfil';
  static const String forgotPassword = '/forgot-password';
  static const String otpVerification = '/otp-verification';
  static const String resetPassword = '/reset-password';
  static const String passwordSuccess = '/password-success';
  static const String gestionSucursales = '/provider/stores/members';
  static const String activarSucursal = '/activar-sucursal';
  static const String trasladosPendientes = '/provider/transfers/pending';
  static const String cadenaEscalamiento = '/provider/stores/escalation-chain';
  static const String proformaViewer = '/offers/proforma';

  static Map<String, WidgetBuilder> routes = {
    calificacion: (context) => const CalificacionScreen(),
    transaccionesList: (context) => const TransaccionesListScreen(),
    chatList: (context) => const ChatListScreen(),
    editProfileNatural: (context) => const EditProviderNaturalProfileScreen(),
    editProfileJuridico: (context) => const EditProviderJuridicoProfileScreen(),
    notifications: (context) => const NotificationsScreen(),
    clientProfileEdit: (context) => const EditarPerfilScreen(),
    clientAddresses: (context) => const MisDireccionesScreen(),
    providerProfileEdit: (context) => const EditProviderProfileScreen(),
    userBankAccounts: (context) => CuentasUsuarioScreen(),
    login: (context) => const LoginScreen(),
    clienteShell: (context) => const ClienteShellScreen(),
    providerLayout: (context) => const ProviderLayout(),
    incomingCall: (context) => const IncomingCallScreen(),
    buscarProducto: (context) => const BuscarProductoScreen(),
    misSolicitudes: (context) => const MisPedidosScreen(),
    entregas: (context) => const EntregasScreen(),
    clientePerfil: (context) => const ClientePerfilScreen(),
    forgotPassword: (context) => const ForgotPasswordScreen(),
    passwordSuccess: (context) => const PasswordSuccessScreen(),
    // En iOS la pantalla de suscripciones no existe (ver isIOSApp).
    if (!isIOSApp) subscription: (context) => const SubscriptionScreen(),
    gestionSucursales: (context) => const GestionSucursalesScreen(),
    trasladosPendientes: (context) => const TrasladosPendientesScreen(),
    cadenaEscalamiento: (context) => const CadenaEscalamientoScreen(),
  };

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case calificacion:
        final transaccionId = settings.arguments as int?;
        return MaterialPageRoute(
          builder: (context) =>
              CalificacionScreen(transaccionId: transaccionId),
        );

      case transaccionDetalle:
        final transaccionId = settings.arguments as int;
        return MaterialPageRoute(
          builder: (context) =>
              EntregaDetalleScreen(transaccionId: transaccionId),
        );

      case transaccionesList:
        final clienteId = settings.arguments as int?;
        return MaterialPageRoute(
          builder: (context) => TransaccionesListScreen(clienteId: clienteId),
        );

      case chatConversacion:
        final conv = settings.arguments as ConversacionModel;
        return MaterialPageRoute(
          builder: (context) => ConversacionScreen(conversacion: conv),
        );

      case buscarProducto:
        final args = settings.arguments as Map<String, dynamic>?;
        return MaterialPageRoute(
          builder: (context) => BuscarProductoScreen(
            isEmbedded: args?['isEmbedded'] as bool? ?? false,
          ),
        );

      case providerAddresses:
        final localId = settings.arguments as int;
        return MaterialPageRoute(
          builder: (context) =>
              ProveedorDireccionesScreen(localProveedorId: localId),
        );

      case providerCategories:
        final providerId = settings.arguments as int;
        return MaterialPageRoute(
          builder: (context) =>
              ProviderBusinessCategoriesScreen(providerId: providerId),
        );

      case updateRequired:
        final details = settings.arguments as String;
        return MaterialPageRoute(
          builder: (context) => UpdateRequiredScreen(details: details),
        );

      case otpVerification:
        final identifier = settings.arguments as String;
        return MaterialPageRoute(
          builder: (context) => OtpVerificationScreen(identifier: identifier),
        );

      case ordenProveedor:
        final args = settings.arguments as Map<String, dynamic>;
        return MaterialPageRoute(
          builder: (context) => OrdenProveedorScreen(
            ofertaId: args['ofertaId'] as int,
            tituloSolicitud: args['tituloSolicitud'] as String?,
          ),
        );

      case resetPassword:
        final args = settings.arguments as Map<String, dynamic>;
        return MaterialPageRoute(
          builder: (context) =>
              ResetPasswordScreen(code: args['code'] as String),
        );

      case activarSucursal:
        final token = settings.arguments as String;
        return MaterialPageRoute(
          builder: (context) => ActivarSucursalScreen(token: token),
        );

      case proformaViewer:
        final offerId = settings.arguments as int;
        return MaterialPageRoute(
          builder: (context) => ProformaViewerScreen(offerId: offerId),
        );

      default:
        if (routes.containsKey(settings.name)) {
          return MaterialPageRoute(builder: routes[settings.name]!);
        }
        return null;
    }
  }
}
