import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';

class ApiUnauthorizedException implements Exception {
  const ApiUnauthorizedException();

  @override
  String toString() => 'Sessao expirada. Entre novamente.';
}

class ApiConnectionException implements Exception {
  const ApiConnectionException();

  @override
  String toString() => 'Nao foi possivel conectar com a API.';
}

/// Erro retornado pela API com uma mensagem segura para a pessoa usuária.
/// O código é mantido para logs/telemetria, mas não precisa ser exibido na UI.
class ApiRequestException implements Exception {
  final int? statusCode;
  final String message;
  final String? action;
  final String? code;

  const ApiRequestException({
    required this.message,
    this.statusCode,
    this.action,
    this.code,
  });

  @override
  String toString() =>
      action == null || action!.isEmpty ? message : '$message\n$action';
}

class AuthorizedApiResponse {
  final int statusCode;
  final Map<String, dynamic> body;

  const AuthorizedApiResponse({required this.statusCode, required this.body});
}

class ApiService {
  static Future<void> Function()? onUnauthorized;
  static const _timeout = Duration(seconds: 12);

  Future<List<dynamic>> get(String endpoint) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    final response = await http.get(url).timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body);
    }

    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> getMap(String endpoint) async {
    final response = await http
        .get(Uri.parse('${ApiConstants.baseUrl}$endpoint'))
        .timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception(_errorMessage(response));
  }

  Future<List<dynamic>> getAuthorized(String endpoint, String token) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    final response = await http
        .get(url, headers: _authorizedHeaders(token))
        .timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      if (decoded is List<dynamic>) return decoded;
      // Keep a typed error instead of letting the web runtime throw a raw
      // `_JsonMap is not a subtype of List` exception when an endpoint returns
      // a structured API error with HTTP 2xx by mistake.
      if (decoded is Map<String, dynamic>) {
        for (final key in const ['items', 'data', 'results']) {
          final value = decoded[key];
          if (value is List<dynamic>) return value;
          if (value is Map<String, dynamic>) {
            for (final nestedKey in const ['items', 'results']) {
              final nested = value[nestedKey];
              if (nested is List<dynamic>) return nested;
            }
          }
        }
        final detail = decoded['detail'];
        throw _requestException(
          detail,
          statusCode: 200,
          fallback:
              'Resposta inválida da API (objeto recebido onde era esperada uma lista).',
        );
      }
      throw Exception('Resposta inválida da API (formato inesperado).');
    }

    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> getMapAuthorized(
    String endpoint,
    String token,
  ) async {
    final response = await http
        .get(
          Uri.parse('${ApiConstants.baseUrl}$endpoint'),
          headers: _authorizedHeaders(token),
        )
        .timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> getAuthorizedMap(
    String endpoint,
    String token,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    final response = await http
        .get(url, headers: _authorizedHeaders(token))
        .timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    late final http.Response response;
    try {
      response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on http.ClientException {
      throw const ApiConnectionException();
    } on TimeoutException {
      throw const ApiConnectionException();
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> postAuthorized(
    String endpoint,
    Map<String, dynamic> body,
    String token,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    final response = await http
        .post(url, headers: _authorizedHeaders(token), body: jsonEncode(body))
        .timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  /// Returns structured non-2xx responses for endpoints whose status codes are
  /// part of the workflow, such as 402 when checkout requires payment.
  Future<AuthorizedApiResponse> postAuthorizedWithStatus(
    String endpoint,
    Map<String, dynamic> body,
    String token,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");
    final response = await http
        .post(url, headers: _authorizedHeaders(token), body: jsonEncode(body))
        .timeout(_timeout);
    await _handleUnauthorized(response);

    Map<String, dynamic> decoded;
    try {
      final value = jsonDecode(response.body);
      decoded = value is Map<String, dynamic>
          ? value
          : <String, dynamic>{'detail': value};
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    return AuthorizedApiResponse(
      statusCode: response.statusCode,
      body: decoded,
    );
  }

  Future<Map<String, dynamic>> uploadAuthorizedFile(
    String endpoint,
    String token,
    String fileName,
    List<int> bytes,
  ) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${ApiConstants.baseUrl}$endpoint'),
    )..headers.addAll(_authorizedHeaders(token));
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: fileName,
        contentType: _imageMediaType(fileName),
      ),
    );
    final response = await http.Response.fromStream(
      await request.send().timeout(_timeout),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> postAuthorizedMultipart(
    String endpoint,
    String token, {
    required Map<String, String> fields,
    required String fileName,
    required List<int> bytes,
  }) async {
    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('${ApiConstants.baseUrl}$endpoint'),
          )
          ..headers.addAll(_authorizedHeaders(token))
          ..fields.addAll(fields)
          ..files.add(
            http.MultipartFile.fromBytes(
              'photo',
              bytes,
              filename: fileName,
              contentType: _imageMediaType(fileName),
            ),
          );
    final response = await http.Response.fromStream(
      await request.send().timeout(_timeout),
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Uint8List> getAuthorizedBytes(String endpoint, String token) async {
    final response = await http
        .get(
          Uri.parse('${ApiConstants.baseUrl}$endpoint'),
          headers: _authorizedHeaders(token),
        )
        .timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  http.MediaType _imageMediaType(String fileName) {
    final extension = fileName.toLowerCase().split('.').last;
    return switch (extension) {
      'pdf' => http.MediaType('application', 'pdf'),
      'png' => http.MediaType('image', 'png'),
      'webp' => http.MediaType('image', 'webp'),
      'heic' => http.MediaType('image', 'heic'),
      'heif' => http.MediaType('image', 'heif'),
      _ => http.MediaType('image', 'jpeg'),
    };
  }

  String _errorMessage(http.Response response) {
    try {
      final detail =
          (jsonDecode(response.body) as Map<String, dynamic>)['detail'];
      if (detail is String) {
        return const {
              'Pre-reservation expired':
                  'A pré-reserva expirou. Crie uma nova reserva.',
              'Spot already reserved':
                  'Esta vaga acabou de ser reservada. Escolha outra.',
              'Cash received must cover the total':
                  'O valor recebido deve cobrir o total.',
              'Arrival must not be in the past':
                  'A previsão de chegada não pode estar no passado.',
            }[detail] ??
            detail;
      }
      if (detail is Map && detail['message'] is String) {
        final action = detail['action'];
        return action is String && action.trim().isNotEmpty
            ? '${detail['message']}\n$action'
            : detail['message'] as String;
      }
    } catch (_) {
      // Non-JSON responses keep the HTTP status without exposing the raw body.
    }
    return 'Erro na API: ${response.statusCode}';
  }

  ApiRequestException _requestException(
    dynamic detail, {
    int? statusCode,
    String fallback = 'Não foi possível concluir a operação.',
  }) {
    if (detail is Map) {
      return ApiRequestException(
        statusCode: statusCode,
        code: detail['code']?.toString(),
        message: detail['message']?.toString() ?? fallback,
        action: detail['action']?.toString(),
      );
    }
    return ApiRequestException(
      statusCode: statusCode,
      message: detail?.toString() ?? fallback,
    );
  }

  Future<void> _handleUnauthorized(http.Response response) async {
    if (response.statusCode != 401) return;
    await onUnauthorized?.call();
    throw const ApiUnauthorizedException();
  }

  Future<Map<String, dynamic>> putAuthorized(
    String endpoint,
    Map<String, dynamic> body,
    String token,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");

    final response = await http
        .put(url, headers: _authorizedHeaders(token), body: jsonEncode(body))
        .timeout(_timeout);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }

    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<Map<String, dynamic>> patchAuthorized(
    String endpoint,
    Map<String, dynamic> body,
    String token,
  ) async {
    final url = Uri.parse("${ApiConstants.baseUrl}$endpoint");
    final response = await http
        .patch(url, headers: _authorizedHeaders(token), body: jsonEncode(body))
        .timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Future<void> deleteAuthorized(String endpoint, String token) async {
    final response = await http
        .delete(
          Uri.parse("${ApiConstants.baseUrl}$endpoint"),
          headers: _authorizedHeaders(token),
        )
        .timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    await _handleUnauthorized(response);
    throw Exception(_errorMessage(response));
  }

  Map<String, String> _authorizedHeaders(String token) {
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }
}
