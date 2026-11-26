import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalStorageService {
  static const _accessKey = "access_token";
  static const _refreshKey = "refresh_token";
  static const _accountTypeKey = "account_type";
  static const _emailKey = "user_email";
  static const _roleKey = "user_role";
  static const _tenantIdKey = "tenant_id";
  static const _secureStorage = FlutterSecureStorage();

  Future<void> _saveTokenPair(String access, String refresh) async {
    // On Android/iOS, keep credentials in the OS-backed encrypted store.
    // Browsers cannot provide the same guarantee, so web sessions remain
    // intentionally short-lived and must never receive bundled secrets.
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_accessKey, access);
      await prefs.setString(_refreshKey, refresh);
      return;
    }
    await _secureStorage.write(key: _accessKey, value: access);
    await _secureStorage.write(key: _refreshKey, value: refresh);
  }

  Future<(String?, String?)> _readTokenPair() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_accessKey), prefs.getString(_refreshKey));
    }
    final access = await _secureStorage.read(key: _accessKey);
    final refresh = await _secureStorage.read(key: _refreshKey);
    if (access != null || refresh != null) return (access, refresh);

    // One-time migration for sessions written before encrypted storage.
    final prefs = await SharedPreferences.getInstance();
    final legacyAccess = prefs.getString(_accessKey);
    final legacyRefresh = prefs.getString(_refreshKey);
    if (legacyAccess != null && legacyRefresh != null) {
      await _saveTokenPair(legacyAccess, legacyRefresh);
      await prefs.remove(_accessKey);
      await prefs.remove(_refreshKey);
    }
    return (legacyAccess, legacyRefresh);
  }

  Future<void> saveTokens(
    String access,
    String refresh, {
    String? accountType,
    String? userEmail,
    String? role,
    String? tenantId,
  }) async {
    await _saveTokenPair(access, refresh);
    final prefs = await SharedPreferences.getInstance();
    if (accountType != null) {
      await prefs.setString(_accountTypeKey, accountType);
    }
    if (userEmail != null) {
      await prefs.setString(_emailKey, userEmail);
    }
    if (role != null) {
      await prefs.setString(_roleKey, role);
    }
    if (tenantId != null) {
      await prefs.setString(_tenantIdKey, tenantId);
    }
  }

  Future<Map<String, String?>> getTokens() async {
    final tokenPair = await _readTokenPair();
    final prefs = await SharedPreferences.getInstance();
    return {
      "access": tokenPair.$1,
      "refresh": tokenPair.$2,
      "account_type": prefs.getString(_accountTypeKey),
      "user_email": prefs.getString(_emailKey),
      "role": prefs.getString(_roleKey),
      "tenant_id": prefs.getString(_tenantIdKey),
    };
  }

  Future<void> clear() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_accessKey);
      await prefs.remove(_refreshKey);
    } else {
      await _secureStorage.delete(key: _accessKey);
      await _secureStorage.delete(key: _refreshKey);
    }
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(_accountTypeKey),
      prefs.remove(_emailKey),
      prefs.remove(_roleKey),
      prefs.remove(_tenantIdKey),
    ]);
  }
}
