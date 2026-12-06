import 'model_parsing.dart';

/// An application user returned by the backend or loaded from seed assets.
class AppUser {
  const AppUser({
    required this.id,
    required this.displayName,
    required this.username,
  });

  final String id;
  final String displayName;
  final String username;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: requireString(json, 'id'),
      displayName: requireString(json, 'name'),
      username: requireString(json, 'username'),
    );
  }
}
