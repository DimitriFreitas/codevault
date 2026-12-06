/// Abstraction for storing the JWT between operations.
///
/// Deliberately storage-agnostic: this stage only provides an in-memory
/// implementation. A persistent implementation can be added later without
/// touching the callers.
abstract class TokenStore {
  /// The currently stored token, or `null` when there is none.
  String? get token;

  /// Stores [token], replacing any previous value.
  Future<void> save(String token);

  /// Removes the stored token.
  Future<void> clear();
}

/// Keeps the token only for the lifetime of the process.
class InMemoryTokenStore implements TokenStore {
  String? _token;

  @override
  String? get token => _token;

  @override
  Future<void> save(String token) async {
    final normalized = token.trim();
    _token = normalized.isEmpty ? null : normalized;
  }

  @override
  Future<void> clear() async {
    _token = null;
  }
}
