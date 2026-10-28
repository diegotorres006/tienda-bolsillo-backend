/// Borrador local del formulario de registro de cliente (Nivel 0). Nunca
/// contiene la contraseña -- mismo criterio que `SavedAccount` -- así que al
/// restaurar el borrador el usuario siempre debe volver a escribirla.
class RegistrationDraft {
  final String email;
  final String telefono;
  final bool aceptaTerminos;
  final bool autorizaDatos;

  const RegistrationDraft({
    required this.email,
    required this.telefono,
    required this.aceptaTerminos,
    required this.autorizaDatos,
  });

  bool get isEmpty =>
      email.isEmpty && telefono.isEmpty && !aceptaTerminos && !autorizaDatos;

  factory RegistrationDraft.fromJson(Map<String, dynamic> json) =>
      RegistrationDraft(
        email: json['email'] as String? ?? '',
        telefono: json['telefono'] as String? ?? '',
        aceptaTerminos: json['acepta_terminos'] as bool? ?? false,
        autorizaDatos: json['autoriza_datos'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
    'email': email,
    'telefono': telefono,
    'acepta_terminos': aceptaTerminos,
    'autoriza_datos': autorizaDatos,
  };
}
