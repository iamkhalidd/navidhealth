import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:navid_api/navid_api.dart';

/// Keeps the sign-in tokens in the phone's keystore / keychain.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'navid.tokens';

  @override
  Future<Tokens?> read() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      return Tokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Unreadable (e.g. keystore reset): treat as signed out.
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(Tokens tokens) =>
      _storage.write(key: _key, value: jsonEncode(tokens.toJson()));

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } on Object {
      // Nothing to clear.
    }
  }
}
