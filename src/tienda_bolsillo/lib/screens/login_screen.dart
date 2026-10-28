import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tienda_bolsillo/screens/forgot_password_screen.dart';

import 'package:tienda_bolsillo/screens/update_required_screen.dart';
import 'package:tienda_bolsillo/screens/registro_seleccion_screen.dart';
import 'package:tienda_bolsillo/service/auth_service.dart';
import 'package:tienda_bolsillo/service/fcm/fcm_registration_service.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/controllers/login_controller.dart';
import 'package:tienda_bolsillo/core/session/saved_account.dart';
import 'package:tienda_bolsillo/core/session/saved_accounts_service.dart';
import 'package:tienda_bolsillo/core/session/session_service.dart';
import 'package:tienda_bolsillo/widgets/app_card.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/user_avatar.dart';
import 'package:provider/provider.dart';
import 'package:tienda_bolsillo/service/chat_service.dart';
import 'package:tienda_bolsillo/service/notification_service.dart';
import 'package:tienda_bolsillo/app/routes.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final LoginController _controller;
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _identifierFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  final _savedAccountsService = SavedAccountsService();
  List<SavedAccount> _savedAccounts = [];
  bool _loadingAccounts = true;
  bool _showForm = false;
  int? _switchingUserId;

  @override
  void initState() {
    super.initState();
    final authService = AuthServiceFactory.create();

    _controller = LoginController(authService: authService);
    _controller.addListener(_handleControllerChange);
    _identifierController.text = '';
    _passwordController.text = '';
    _controller.updateIdentifier(_identifierController.text);
    _controller.updatePassword(_passwordController.text);
    _loadSavedAccounts();
  }

  // El selector de cuentas guardadas está deshabilitado a propósito: el
  // token FCM es por dispositivo, no por cuenta, y "cambiar de cuenta" sin
  // cerrar sesión de verdad (ver switchAccount() en logout_helper.dart)
  // dejaba el mismo token registrado a dos usuarios a la vez, rompiendo el
  // enrutamiento de notificaciones. Se ignoran las cuentas ya guardadas de
  // antes de este cambio y no se persisten nuevas (ver _rememberAccount) --
  // siempre se muestra el formulario normal.
  Future<void> _loadSavedAccounts() async {
    if (!mounted) return;
    setState(() {
      _savedAccounts = const [];
      _loadingAccounts = false;
      _showForm = true;
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChange);
    _controller.dispose();
    _identifierController.dispose();
    _passwordController.dispose();
    _identifierFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  void _handleControllerChange() {
    setState(() {});
  }

  void _onIdentifierChanged(String value) {
    _controller.updateIdentifier(value);
  }

  void _onPasswordChanged(String value) {
    _controller.updatePassword(value);
  }

  Future<void> _handleSubmitCustomer() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();

    final success = await _controller.login();
    if (!mounted) return;

    if (!success) {
      if (_controller.requiresUpdate) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const UpdateRequiredScreen()),
          (route) => false,
        );
      }
      return;
    }

    final authResponse = _controller.authResponse;
    if (authResponse == null) {
      AppDialog.blocked(
        context,
        title: 'Error de sesión',
        message:
            'No pudimos obtener la información de tu perfil. Por favor, intenta iniciar sesión de nuevo.',
        icon: LucideIcons.circleAlert,
      );
      return;
    }

    // Retomar una cuenta suspendida no debe pasar en silencio: el usuario pidió
    // la pausa y tiene que enterarse de que acaba de terminar.
    if (authResponse.cuentaReactivada) {
      AppTheme.showSuccessToast(
        context,
        'Tu cuenta estaba suspendida y la reactivamos. Bienvenido de vuelta.',
      );
    }

    await _rememberAccount(
      userId: authResponse.userId,
      email: _identifierController.text.trim(),
      role: authResponse.userRole,
      refreshToken: authResponse.refreshToken,
    );
    if (!mounted) return;

    await _completeLogin(authResponse, forceFcmRegister: false);
  }

  /// No-op a propósito: el selector de cuentas está deshabilitado (ver
  /// _loadSavedAccounts). Se deja el método en vez de borrar sus llamadas
  /// para no tocar el resto del flujo de login.
  Future<void> _rememberAccount({
    required int userId,
    required String email,
    required UserRole role,
    String? refreshToken,
  }) async {}

  /// Pasos posteriores a una autenticación exitosa (por credenciales o por
  /// reactivar una cuenta guardada): registro FCM, datos de sesión, estado
  /// inicial de notificaciones/chat y navegación al home según el rol.
  ///
  /// [forceFcmRegister] debe ser `true` al cambiar de cuenta: el dispositivo
  /// puede ya figurar como "registrado" según la bandera persistida de
  /// [FcmRegistrationService] (de la cuenta anterior), y hace falta forzar
  /// la reasignación del token al usuario recién activado.
  Future<void> _completeLogin(
    AuthResponse authResponse, {
    required bool forceFcmRegister,
  }) async {
    // La app móvil es solo para clientes y negocios: las cuentas de
    // administración/soporte se gestionan fuera de la app. Se revoca la
    // sesión antes de registrar FCM o abrir el chat con ese token.
    if (!authResponse.isClienteFinal && !authResponse.isProveedor) {
      try {
        await AuthServiceFactory.create().logout();
      } catch (e) {
        debugPrint('Error cerrando sesión de un rol no soportado: $e');
        await SessionService().clearSession();
      }
      await _savedAccountsService.remove(authResponse.userId);
      if (!mounted) return;
      AppDialog.blocked(
        context,
        title: 'Acceso no permitido',
        message:
            'La aplicación móvil es solo para clientes y negocios. '
            'Esta cuenta no puede iniciar sesión aquí.',
        icon: LucideIcons.circleAlert,
      );
      return;
    }

    if (forceFcmRegister) {
      unawaited(
        FcmRegistrationService.defaultInstance().forceRegister(
          authResponse.userId,
        ),
      );
    } else {
      unawaited(
        FcmRegistrationService.defaultInstance().ensureRegistered(
          authResponse.userId,
        ),
      );
    }
    if (authResponse.isClienteFinal) {
      await SessionService().loadClienteId();
      if (!mounted) return;
    }

    // Espejo exacto de schedulePostFrameTasks para el flujo de login por credenciales.
    // En cold start con sesión guardada ese método lo hace; aquí lo replicamos para
    // que el badge, las preferencias y el chat queden listos desde el primer frame.
    final notifService = Provider.of<NotificationService>(
      context,
      listen: false,
    );
    final chatSvc = Provider.of<ChatService>(context, listen: false);
    notifService.reset();
    notifService.loadFilterPreference(defaultFilter: NotificationFilter.todas);
    unawaited(notifService.fetchReminderPreferences());
    unawaited(notifService.fetchNotifications());
    // Si ya había un WS de chat conectado con el token de otra cuenta (ej.
    // venimos de "Cambiar de cuenta" sin cerrar la app), connect() es un
    // no-op mientras siga "connected" — hay que forzar la desconexión para
    // que el nuevo socket se autentique con el token de esta cuenta.
    chatSvc.disconnect();
    unawaited(chatSvc.connect());
    unawaited(chatSvc.fetchUnreadCount());

    final route = authResponse.isClienteFinal
        ? AppRoutes.clienteShell
        : AppRoutes.providerLayout;

    Navigator.pushNamedAndRemoveUntil(context, route, (route) => false);
  }

  /// Reactiva una cuenta guardada usando su refresh token — sin pedir
  /// contraseña. Si el token ya no es válido (se cerró sesión explícitamente
  /// desde esa cuenta, o expiró), se quita del selector y se pide loguearse
  /// de nuevo.
  Future<void> _switchToAccount(SavedAccount account) async {
    setState(() => _switchingUserId = account.userId);

    final authService = AuthServiceFactory.create();
    final auth = await authService.refreshAccessToken(account.refreshToken);
    if (!mounted) return;

    if (auth == null) {
      await _savedAccountsService.remove(account.userId);
      if (!mounted) return;
      setState(() {
        _savedAccounts.removeWhere((a) => a.userId == account.userId);
        _switchingUserId = null;
        if (_savedAccounts.isEmpty) _showForm = true;
      });
      await AppDialog.blocked(
        context,
        title: 'Sesión expirada',
        message:
            'Tu sesión con ${account.email} expiró o se cerró. Inicia sesión de nuevo.',
        icon: LucideIcons.circleAlert,
      );
      return;
    }

    await SessionService().updateTokens(auth);
    if (!mounted) return;
    await _rememberAccount(
      userId: auth.userId,
      email: account.email,
      role: auth.userRole,
      refreshToken: auth.refreshToken ?? account.refreshToken,
    );
    if (!mounted) return;

    await _completeLogin(auth, forceFcmRegister: true);
    if (mounted) setState(() => _switchingUserId = null);
  }

  Future<void> _forgetAccount(SavedAccount account) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: 'Olvidar cuenta',
      message: '¿Quitar ${account.email} del selector de cuentas?',
      confirmLabel: 'Olvidar',
    );
    if (confirmed != true) return;

    await _savedAccountsService.remove(account.userId);
    if (!mounted) return;
    setState(() {
      _savedAccounts.removeWhere((a) => a.userId == account.userId);
      if (_savedAccounts.isEmpty) _showForm = true;
    });
  }

  Widget _buildAccountPicker(double hPad, double logoSize) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: hPad,
        vertical: AppTheme.scale(context, AppTheme.spacing12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
          Center(
            child: Text(
              'tienda bolsillo',
              style: AppTheme.displayTitle(
                fontSize: AppTheme.tiendaBolsilloTitleFontSize,
              ),
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing8)),
          Center(
            child: Image.asset(
              'lib/assets/logo.png',
              width: logoSize,
              height: logoSize,
              fit: BoxFit.contain,
            ),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing24)),
          Text(
            '¿Con qué cuenta quieres entrar?',
            textAlign: TextAlign.center,
            style: AppTheme.bodyMedium.copyWith(color: AppTheme.textSecondary),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
          ..._savedAccounts.map(_buildAccountTile),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
          CustomButton(
            text: 'Usar otra cuenta',
            onPressed: () => setState(() => _showForm = true),
          ),
          SizedBox(height: AppTheme.scale(context, AppTheme.spacing12)),
        ],
      ),
    );
  }

  Widget _buildAccountTile(SavedAccount account) {
    final isSwitching = _switchingUserId == account.userId;
    final isProveedor = account.role == UserRole.proveedor;

    return Padding(
      padding: EdgeInsets.only(
        bottom: AppTheme.scale(context, AppTheme.spacing10),
      ),
      child: AppCard(
        child: InkWell(
          onTap: isSwitching ? null : () => _switchToAccount(account),
          borderRadius: BorderRadius.circular(AppTheme.dialogRadius),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppTheme.scale(context, AppTheme.spacing14),
              vertical: AppTheme.scale(context, AppTheme.spacing12),
            ),
            child: Row(
              children: [
                UserAvatar(
                  initials: account.email.isNotEmpty
                      ? account.email[0].toUpperCase()
                      : '?',
                  radius: 20,
                  filled: true,
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing12)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.email,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(
                        height: AppTheme.scale(context, AppTheme.spacing2),
                      ),
                      Row(
                        children: [
                          Icon(
                            isProveedor
                                ? LucideIcons.store
                                : LucideIcons.user,
                            size: AppTheme.icon14,
                            color: AppTheme.textSecondary,
                          ),
                          SizedBox(
                            width: AppTheme.scale(context, AppTheme.spacing4),
                          ),
                          Text(
                            isProveedor
                                ? 'Proveedor'
                                : 'Cliente',
                            style: AppTheme.caption.copyWith(
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isSwitching)
                  SizedBox(
                    width: AppTheme.scale(context, AppTheme.spacing20),
                    height: AppTheme.scale(context, AppTheme.spacing20),
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  IconButton(
                    icon: Icon(
                      LucideIcons.x,
                      size: AppTheme.icon16,
                      color: AppTheme.textTertiary,
                    ),
                    tooltip: 'Olvidar cuenta',
                    onPressed: () => _forgetAccount(account),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screenHeight = mq.size.height;
    final screenWidth = mq.size.width;
    final isSmall = screenHeight < 620;
    final isWide = screenWidth > 600;

    final logoSize = (screenHeight * AppTheme.logoSizeFraction).clamp(
      AppTheme.logoSizeMin,
      AppTheme.logoSizeMax,
    );
    final hPad = isWide ? (screenWidth - 420) / 2 : 24.0;

    return Scaffold(
      backgroundColor: AppTheme.white,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          SafeArea(
            child:
                (!_loadingAccounts && !_showForm && _savedAccounts.isNotEmpty)
                ? _buildAccountPicker(hPad, logoSize)
                : LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: hPad,
                        vertical: AppTheme.scale(context, AppTheme.spacing12),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 24,
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing20,
                                ),
                              ),

                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing4,
                                ),
                              ),

                              Center(
                                child: Text(
                                  'tienda bolsillo',
                                  style: AppTheme.displayTitle(
                                    fontSize:
                                        AppTheme.tiendaBolsilloTitleFontSize,
                                  ),
                                ),
                              ),

                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing8,
                                ),
                              ),

                              Center(
                                child: Image.asset(
                                  'lib/assets/logo.png',
                                  width: logoSize,
                                  height: logoSize,
                                  fit: BoxFit.contain,
                                ),
                              ),

                              SizedBox(height: isSmall ? 24 : 32),

                              if (_savedAccounts.isNotEmpty)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        setState(() => _showForm = false),
                                    icon: const Icon(
                                      LucideIcons.chevronLeft,
                                      size: AppTheme.icon14,
                                    ),
                                    label: const Text(
                                      'Ver cuentas guardadas',
                                      style: AppTheme.linkLabel,
                                    ),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  ),
                                ),

                              if (_savedAccounts.isNotEmpty)
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing12,
                                  ),
                                ),

                              AppFormField(
                                controller: _identifierController,
                                label: 'Correo electrónico',
                                icon: LucideIcons.mail,
                                isRequired: true,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                onChanged: _onIdentifierChanged,
                                onFieldSubmitted: (_) =>
                                    _passwordFocusNode.requestFocus(),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Por favor, ingresa tu email'
                                    : null,
                              ),

                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing12,
                                ),
                              ),

                              AppFormField(
                                controller: _passwordController,
                                label: 'Contraseña',
                                icon: LucideIcons.lock,
                                isRequired: true,
                                keyboardType: TextInputType.visiblePassword,
                                textInputAction: TextInputAction.done,
                                obscureText: !_controller.isPasswordVisible,
                                focusNode: _passwordFocusNode,
                                onChanged: _onPasswordChanged,
                                onFieldSubmitted: (_) =>
                                    _handleSubmitCustomer(),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _controller.isPasswordVisible
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                    color: AppTheme.textSecondary,
                                  ),
                                  onPressed:
                                      _controller.togglePasswordVisibility,
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Por favor, ingresa tu contraseña'
                                    : null,
                              ),

                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const ForgotPasswordScreen(),
                                    ),
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 0,
                                      vertical: AppTheme.scale(
                                        context,
                                        AppTheme.spacing6,
                                      ),
                                    ),
                                  ),
                                  child: const Text(
                                    '¿Olvidaste tu contraseña?',
                                    style: AppTheme.linkLabel,
                                  ),
                                ),
                              ),

                              if (_controller.errorMessage != null) ...[
                                SizedBox(
                                  height: AppTheme.scale(
                                    context,
                                    AppTheme.spacing4,
                                  ),
                                ),
                                Container(
                                  padding: EdgeInsets.all(
                                    AppTheme.scale(context, AppTheme.spacing10),
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.errorColor.withValues(
                                      alpha: 0.1,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.borderRadiusSmall,
                                    ),
                                    border: Border.all(
                                      color: AppTheme.errorColor.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        LucideIcons.circleAlert,
                                        color: AppTheme.errorColor,
                                        size: AppTheme.icon16,
                                      ),
                                      SizedBox(
                                        width: AppTheme.scale(
                                          context,
                                          AppTheme.spacing8,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          _controller.errorMessage!,
                                          style: AppTheme.caption.copyWith(
                                            color: AppTheme.errorColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing16,
                                ),
                              ),

                              CustomButton(
                                text: 'Continuar',
                                onPressed:
                                    _controller.canSubmit &&
                                        _controller.state != LoginState.loading
                                    ? _handleSubmitCustomer
                                    : null,
                                isLoading:
                                    _controller.state == LoginState.loading,
                                boldText: true,
                                trailingIcon:
                                    _controller.state != LoginState.loading
                                    ? const Icon(
                                        LucideIcons.chevronRight,
                                        color: AppTheme.white,
                                        size: AppTheme.icon20,
                                      )
                                    : null,
                              ),

                              SizedBox(height: isSmall ? 20 : 28),

                              Column(
                                children: [
                                  Text(
                                    '¿Aún no tienes cuenta?',
                                    style: AppTheme.bodyMedium.copyWith(
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                  SizedBox(
                                    height: AppTheme.scale(
                                      context,
                                      AppTheme.spacing4,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const RegistroSeleccionScreen(),
                                      ),
                                    ),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: AppTheme.scale(
                                          context,
                                          AppTheme.spacing6,
                                        ),
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text(
                                      'Regístrate',
                                      style: AppTheme.linkLabel,
                                    ),
                                  ),
                                ],
                              ),

                              SizedBox(
                                height: AppTheme.scale(
                                  context,
                                  AppTheme.spacing12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
