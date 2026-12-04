class AuthResponse {
  final String accessToken;
  final String refreshToken;
  final int userId;
  final String username;
  final String? displayName;

  AuthResponse({required this.accessToken, required this.refreshToken,
    required this.userId, required this.username, this.displayName});

  factory AuthResponse.fromJson(Map<String, dynamic> json) => AuthResponse(
        accessToken: json['accessToken']?.toString() ?? '',
        refreshToken: json['refreshToken']?.toString() ?? '',
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: json['username']?.toString() ?? '',
        displayName: json['displayName']?.toString(),
      );
}

class LoginRequest {
  final String usernameOrEmail;
  final String password;
  LoginRequest({required this.usernameOrEmail, required this.password});
  Map<String, dynamic> toJson() => {'username': usernameOrEmail, 'password': password};
}

class RegisterRequest {
  final String username;
  final String email;
  final String password;
  final String displayName;
  RegisterRequest({required this.username, required this.email,
    required this.password, required this.displayName});
  Map<String, dynamic> toJson() => {
    'username': username, 'email': email,
    'password': password, 'displayName': displayName,
  };
}
