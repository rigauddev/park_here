import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ApiConstants {
  /// Optional provider key. Never commit a real value; inject it via CI or
  /// `--dart-define=MAPS_API_KEY=...` when a commercial map SDK is enabled.
  static String get mapsApiKey {
    const defineKey = String.fromEnvironment('MAPS_API_KEY');
    if (defineKey.isNotEmpty) return defineKey;
    return dotenv.isInitialized ? (dotenv.env['MAPS_API_KEY'] ?? '') : '';
  }

  static String get baseUrl {
    const defineUrl = String.fromEnvironment('API_URL');
    if (defineUrl.isNotEmpty) return _normalizeDefineUrl(defineUrl);

    if (kIsWeb) {
      final host = Uri.base.host;
      if (host.isNotEmpty && host != '0.0.0.0') {
        return 'http://$host:8000';
      }
      return 'http://localhost:8000';
    }

    final envUrl = dotenv.isInitialized ? dotenv.env['API_URL'] : null;
    if (envUrl != null && envUrl.isNotEmpty) {
      if (defaultTargetPlatform == TargetPlatform.android &&
          _isLoopbackUrl(envUrl)) {
        return 'http://10.0.2.2:8000';
      }
      return envUrl;
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }

    return 'http://localhost:8000';
  }

  // Local FastAPI is exposed directly on :8000, while homologation exposes
  // the same API behind Caddy at /api. Accept both values so a copied test
  // command cannot silently turn every request into a 404 locally.
  static String _normalizeDefineUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null) return value.trim().replaceFirst(RegExp(r'/$'), '');
    final isLocal = uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (isLocal && uri.path == '/api') {
      return uri.replace(path: '').toString().replaceFirst(RegExp(r'/$'), '');
    }
    return value.trim().replaceFirst(RegExp(r'/$'), '');
  }

  static bool _isLoopbackUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.host == '127.0.0.1' || uri.host == 'localhost');
  }
}
