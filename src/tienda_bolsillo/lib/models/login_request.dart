class LoginRequest {
  final String identifier; // email
  final String password;

  const LoginRequest({required this.identifier, required this.password});

  factory LoginRequest.fromJson(Map<String, dynamic> json) {
    return LoginRequest(
      identifier: json['identifier'] as String,
      password: json['password'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {'identifier': identifier, 'password': password};
  }

  bool isValid() {
    return identifier.trim().isNotEmpty && password.trim().isNotEmpty;
  }

  @override
  String toString() {
    return 'LoginRequest(identifier: ${identifier.replaceRange(0, identifier.length, '*' * identifier.length)}, password: ***)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LoginRequest &&
        other.identifier == identifier &&
        other.password == password;
  }

  @override
  int get hashCode => Object.hash(identifier, password);
}
