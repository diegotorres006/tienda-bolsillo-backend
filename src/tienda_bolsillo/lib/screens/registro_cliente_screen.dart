import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:tienda_bolsillo/app/routes.dart';
import 'package:tienda_bolsillo/config/api_config.dart';
import 'package:tienda_bolsillo/config/theme/app_theme.dart';
import 'package:tienda_bolsillo/core/session/registration_draft.dart';
import 'package:tienda_bolsillo/core/session/registration_draft_service.dart';
import 'package:tienda_bolsillo/service/email_verification_link_signal.dart';
import 'package:tienda_bolsillo/service/signup_service.dart';
import 'package:tienda_bolsillo/widgets/app_dialog.dart';
import 'package:tienda_bolsillo/widgets/custom_button.dart';
import 'package:tienda_bolsillo/widgets/icon_badge.dart';
import 'package:tienda_bolsillo/widgets/form_widgets.dart';
import 'package:tienda_bolsillo/widgets/otp_dialog.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Registro de cliente — Nivel 0 (registro mínimo).
///
/// Solo pide lo indispensable para crear la cuenta: acceso + nombre +
/// teléfono + Términos. La cédula, el documento de identidad y la fecha de
/// nacimiento se piden después, en "Editar perfil" (Nivel 1), y requieren
/// aprobación de un admin de soporte antes de poder pedir/pagar/recibir.
class RegistroClienteScreen extends StatefulWidget {
  const RegistroClienteScreen({super.key});

  @override
  State<RegistroClienteScreen> createState() => _RegistroClienteScreenState();
}

class _RegistroClienteScreenState extends State<RegistroClienteScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _autoValidate = false;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _aceptaTerminos = false;
  bool _autorizaDatos = false;
  late final TapGestureRecognizer _termsRecognizer;
  late final TapGestureRecognizer _privacyRecognizer;

  final _signupService = SignupService();
  final _scrollCtrl = ScrollController();
  final _draftService = RegistrationDraftService();
  Timer? _draftDebounce;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restoreDraft();
    _termsRecognizer = TapGestureRecognizer()
      ..onTap = () => launchUrl(
        Uri.parse(ApiConfig.termsUrl),
        mode: LaunchMode.externalApplication,
      );
    _privacyRecognizer = TapGestureRecognizer()
      ..onTap = () => launchUrl(
        Uri.parse(ApiConfig.privacyUrl),
        mode: LaunchMode.externalApplication,
      );
  }

  @override
  void dispose() {
    _draftDebounce?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _telefonoCtrl.dispose();
    _signupService.dispose();
    _scrollCtrl.dispose();
    _termsRecognizer.dispose();
    _privacyRecognizer.dispose();
    super.dispose();
  }

  // Cubre el caso de cerrar la app antes de ingresar el código de
  // verificación: el formulario vivía solo en memoria y se perdía por
  // completo. La contraseña nunca se persiste (mismo criterio que
  // SavedAccount) -- el usuario siempre debe volver a escribirla.

  Future<void> _restoreDraft() async {
    final draft = await _draftService.load();
    if (draft == null || !mounted) return;
    setState(() {
      _emailCtrl.text = draft.email;
      _telefonoCtrl.text = draft.telefono;
      _aceptaTerminos = draft.aceptaTerminos;
      _autorizaDatos = draft.autorizaDatos;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recuperamos los datos de tu registro anterior.'),
        ),
      );
    });
  }

  RegistrationDraft _currentDraft() => RegistrationDraft(
    email: _emailCtrl.text.trim(),
    telefono: _telefonoCtrl.text.trim(),
    aceptaTerminos: _aceptaTerminos,
    autorizaDatos: _autorizaDatos,
  );

  void _scheduleDraftSave() {
    _draftDebounce?.cancel();
    _draftDebounce = Timer(
      const Duration(milliseconds: 500),
      () => _draftService.save(_currentDraft()),
    );
  }

  void _setError(String? msg) {
    setState(() => _error = msg);
    if (msg != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            0,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  void _showOtpDialog(int initialSecondsRemaining) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OtpDialog(
        title: 'Verifica tu correo',
        destination: _emailCtrl.text.trim(),
        initialSecondsRemaining: initialSecondsRemaining,
        onVerify: _registerWithCode,
        onResend: () =>
            _signupService.resendVerificationCode(_emailCtrl.text.trim()),
        onCancel: () {
          Navigator.of(context).pop();
          setState(() => _error = null);
        },
        onSuccess: _onRegistrationSuccess,
        deepLinkSignal: context.read<EmailVerificationLinkSignal>(),
      ),
    );
  }

  void _onRegistrationSuccess() {
    _draftService.clear();
    if (!mounted) return;
    AppDialog.success(
      context,
      title: 'Registro exitoso',
      message:
          'Tu cuenta ha sido creada. Ya puedes iniciar sesión y explorar la app. '
          'Para pedir, pagar o recibir, completa la verificación de tu identidad '
          'desde tu perfil.',
      actionLabel: 'Iniciar Sesión',
    ).then((_) {
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.login,
        (route) => false,
      );
    });
  }

  Future<void> _submit() async {
    setState(() {
      _autoValidate = true;
      _error = null;
    });

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (!_aceptaTerminos || !_autorizaDatos) {
      _setError(
        'Debes aceptar los Términos y Condiciones y autorizar el uso de tus datos.',
      );
      return;
    }

    setState(() => _loading = true);

    final email = _emailCtrl.text.trim();

    try {
      try {
        final availability = await _signupService.checkRegistrationAvailability(
          email: email,
        );
        if (!availability.emailAvailable) {
          _setError(
            'El correo $email ya está registrado. Usa otro correo o inicia sesión.',
          );
          return;
        }
      } catch (_) {
        // Si el pre-check falla, continúa. El backend lo validará al registrar.
      }

      // Guardar el borrador antes del request, no después: es el punto
      // exacto donde hoy se pierde el formulario si la app se cierra antes
      // de ingresar el código.
      _draftDebounce?.cancel();
      await _draftService.save(_currentDraft());

      final expiresInMinutes = await _signupService.requestVerification(
        _buildPayload(email),
      );
      final expirySeconds =
          (expiresInMinutes ?? ApiConfig.verificationCodeExpirationMinutes) *
          60;

      _showOtpDialog(expirySeconds);
    } on SignupException catch (e) {
      if (e.statusCode == 409) {
        _showOtpDialog(ApiConfig.verificationCodeExpirationMinutes * 60);
        Future.delayed(Duration.zero, () {
          if (mounted) {
            _setError(
              'Ya tienes un código pendiente. Revisa tu email o usa "Reenviar".',
            );
          }
        });
      } else {
        _setError(e.message);
      }
    } catch (_) {
      _setError('Error de conexión. Verifica tu red e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Lanza excepción en caso de error (el diálogo la captura y la muestra).

  Future<void> _registerWithCode(String code) async {
    final email = _emailCtrl.text.trim();
    await _signupService.verifyAndRegisterCustomer(
      email: email,
      code: code,
      payload: _buildPayload(email),
      docsIdentificacion: const [],
    );
  }

  // Nivel 0: sin cédula, documento ni nombre/apellido -- esos datos se
  // piden en Nivel 1, desde "Editar perfil". tipo_persona se fija en
  // Natural: el registro por niveles no cubre persona jurídica.
  Map<String, dynamic> _buildPayload(String email) => {
    'usuario': {
      'email': email,
      'password': _passwordCtrl.text,
      'acepta_terminos': _aceptaTerminos,
      'acepta_uso_datos': _autorizaDatos,
    },
    'tipo_persona': 'N',
    'telefonos': [
      {
        'tipo_telefono': 'PERSONAL',
        'numero': _telefonoCtrl.text.trim(),
        'verificado': false,
      },
    ],
    'direcciones': [],
  };

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final hPad = width > 720 ? (width - 680) / 2 : 20.0;

    return Scaffold(
      backgroundColor: AppTheme.white,
      appBar: AppBar(
        backgroundColor: AppTheme.white,
        elevation: 0,
        leading: IconButton(
          icon: Icon(LucideIcons.chevronLeft, color: AppTheme.textPrimary),
          tooltip: 'Volver',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Crear cuenta', style: AppTheme.titleMedium),
      ),
      body: SingleChildScrollView(
        controller: _scrollCtrl,
        padding: EdgeInsets.symmetric(
          horizontal: hPad,
          vertical: AppTheme.scale(context, AppTheme.spacing20),
        ),
        child: Form(
          key: _formKey,
          autovalidateMode: _autoValidate
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle('Datos de la cuenta', icon: LucideIcons.lock),
              AppFormField(
                controller: _emailCtrl,
                label: 'Correo electrónico',
                icon: LucideIcons.mail,
                isRequired: true,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                hintText: 'Escribe tu correo electrónico',
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                  _scheduleDraftSave();
                },
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Campo requerido';
                  if (!RegExp(
                    r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                  ).hasMatch(v.trim())) {
                    return 'Ingresa un correo válido';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),
              AppFormField(
                controller: _passwordCtrl,
                label: 'Contraseña',
                icon: LucideIcons.lock,
                isRequired: true,
                obscureText: !_showPassword,
                hintText: 'Escribe una contraseña',
                textInputAction: TextInputAction.next,
                maxLength: 64,
                showCounter: true,
                suffixIcon: Semantics(
                  label: _showPassword
                      ? 'Ocultar contraseña'
                      : 'Mostrar contraseña',
                  button: true,
                  excludeSemantics: true,
                  child: IconButton(
                    icon: Icon(
                      _showPassword ? LucideIcons.eye : LucideIcons.eyeOff,
                      color: AppTheme.textSecondary,
                      size: AppTheme.icon20,
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Campo requerido';
                  if (v.length < 8) return 'Mínimo 8 caracteres';
                  return null;
                },
              ),
              _buildPasswordStrengthBar(),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing14)),
              AppFormField(
                controller: _confirmPasswordCtrl,
                label: 'Confirmar contraseña',
                icon: LucideIcons.lock,
                isRequired: true,
                obscureText: !_showConfirmPassword,
                hintText: 'Repite tu contraseña',
                textInputAction: TextInputAction.next,
                suffixIcon: Semantics(
                  label: _showConfirmPassword
                      ? 'Ocultar contraseña'
                      : 'Mostrar contraseña',
                  button: true,
                  excludeSemantics: true,
                  child: IconButton(
                    icon: Icon(
                      _showConfirmPassword
                          ? LucideIcons.eye
                          : LucideIcons.eyeOff,
                      color: AppTheme.textSecondary,
                      size: AppTheme.icon20,
                    ),
                    onPressed: () => setState(
                      () => _showConfirmPassword = !_showConfirmPassword,
                    ),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return 'Campo requerido';
                  if (v != _passwordCtrl.text) {
                    return 'Las contraseñas no coinciden';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              AppFormField(
                controller: _telefonoCtrl,
                label: 'Teléfono de contacto',
                icon: LucideIcons.phone,
                isRequired: true,
                hintText: '09xxxxxxxx',
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => _scheduleDraftSave(),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Campo requerido';
                  if (v.trim().length < 9) {
                    return 'Ingresa un número válido ( 9 dígitos)';
                  }
                  return null;
                },
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              _sectionTitle('Términos y privacidad', icon: LucideIcons.gavel),
              Semantics(
                label: 'Acepto los Términos y Condiciones, obligatorio',
                child: CheckboxListTile(
                  value: _aceptaTerminos,
                  onChanged: (v) {
                    setState(() => _aceptaTerminos = v!);
                    _scheduleDraftSave();
                  },
                  activeColor: AppTheme.secondaryColor,
                  contentPadding: EdgeInsets.zero,
                  dense: false,
                  minVerticalPadding: 12,
                  controlAffinity: ListTileControlAffinity.leading,
                  titleAlignment: ListTileTitleAlignment.center,
                  title: Text.rich(
                    TextSpan(
                      style: AppTheme.bodySmall.copyWith(
                        color: AppTheme.textPrimary,
                      ),
                      children: [
                        const TextSpan(text: 'Acepto los '),
                        TextSpan(
                          text: 'Términos y Condiciones',
                          style: AppTheme.linkLabelSmall,
                          recognizer: _termsRecognizer,
                        ),
                        const TextSpan(
                          text: ' *',
                          style: TextStyle(
                            color: AppTheme.errorColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Semantics(
                label:
                    'Autorizo el uso de mis datos según la Política de Privacidad, obligatorio',
                child: CheckboxListTile(
                  value: _autorizaDatos,
                  onChanged: (v) {
                    setState(() => _autorizaDatos = v!);
                    _scheduleDraftSave();
                  },
                  activeColor: AppTheme.secondaryColor,
                  contentPadding: EdgeInsets.zero,
                  dense: false,
                  minVerticalPadding: 12,
                  controlAffinity: ListTileControlAffinity.leading,
                  titleAlignment: ListTileTitleAlignment.center,
                  title: Text.rich(
                    TextSpan(
                      style: AppTheme.bodySmall.copyWith(
                        color: AppTheme.textPrimary,
                      ),
                      children: [
                        const TextSpan(
                          text: 'Autorizo el uso de mis datos según la ',
                        ),
                        TextSpan(
                          // Espacios sin salto: si la frase no cabe entera en
                          // la línea, se mueve completa a la siguiente en vez
                          // de partirse a mitad de "Política de Privacidad".
                          text: 'Política de Privacidad',
                          style: AppTheme.linkLabelSmall,
                          recognizer: _privacyRecognizer,
                        ),
                        const TextSpan(
                          text: ' *',
                          style: TextStyle(
                            color: AppTheme.errorColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _buildErrorBox(),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing20)),
              _buildPrimaryButton(
                label: 'Registrarme',
                onPressed: _loading ? null : _submit,
              ),
              SizedBox(height: AppTheme.scale(context, AppTheme.spacing16)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text, {required IconData icon}) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppTheme.scale(context, AppTheme.spacing4),
        bottom: AppTheme.scale(context, AppTheme.spacing14),
      ),
      child: Row(
        children: [
          ExcludeSemantics(child: IconBadge(icon: icon)),
          SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
          Text(text, style: AppTheme.titleSmall),
        ],
      ),
    );
  }

  Widget _buildErrorBox() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -0.35),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: _error == null
          ? const SizedBox.shrink(key: ValueKey('no-error'))
          : Semantics(
              liveRegion: true,
              child: Padding(
                key: ValueKey(_error),
                padding: EdgeInsets.only(
                  top: AppTheme.scale(context, AppTheme.spacing12),
                ),
                child: Container(
                  padding: EdgeInsets.all(
                    AppTheme.scale(context, AppTheme.spacing12),
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.errorColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppTheme.radius6),
                    border: Border.all(
                      color: AppTheme.errorColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        LucideIcons.circleAlert,
                        color: AppTheme.errorColor,
                        size: AppTheme.icon18,
                      ),
                      SizedBox(
                        width: AppTheme.scale(context, AppTheme.spacing8),
                      ),
                      Expanded(
                        child: Text(
                          _error!,
                          textAlign: TextAlign.justify,
                          style: AppTheme.errorLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildPrimaryButton({
    required String label,
    IconData? icon,
    VoidCallback? onPressed,
  }) {
    return CustomButton(
      text: label,
      onPressed: onPressed,
      isLoading: _loading && onPressed == null,
      height: AppTheme.scale(context, AppTheme.buttonHeightXLarge),
      trailingIcon: icon != null
          ? Icon(icon, color: AppTheme.white, size: AppTheme.icon18)
          : null,
    );
  }

  Widget _buildPasswordStrengthBar() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _passwordCtrl,
      builder: (context, value, _) {
        final text = value.text;
        if (text.isEmpty) return const SizedBox.shrink();

        int score = 0;
        if (text.length >= 8) score++;
        if (text.contains(RegExp(r'[A-Z]'))) score++;
        if (text.contains(RegExp(r'[0-9]'))) score++;
        if (text.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>_\-]'))) score++;

        const labels = ['Débil', 'Débil', 'Regular', 'Buena', 'Fuerte'];
        final colors = [
          AppTheme.errorColor,
          AppTheme.errorColor,
          AppTheme.warningColor,
          AppTheme.warningColor,
          AppTheme.successColor,
        ];
        final barColor = colors[score];
        final barLabel = labels[score];

        return Semantics(
          liveRegion: true,
          label: 'Fortaleza de contraseña: $barLabel',
          excludeSemantics: true,
          child: Padding(
            padding: EdgeInsets.only(
              top: AppTheme.scale(context, AppTheme.spacing8),
              bottom: AppTheme.scale(context, AppTheme.spacing2),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radius4),
                    child: LinearProgressIndicator(
                      value: score / 4,
                      backgroundColor: AppTheme.border,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      minHeight: 6,
                    ),
                  ),
                ),
                SizedBox(width: AppTheme.scale(context, AppTheme.spacing10)),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    barLabel,
                    key: ValueKey(score),
                    style: AppTheme.captionStrong.copyWith(color: barColor),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
