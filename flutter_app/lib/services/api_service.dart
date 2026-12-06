import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/prediction_response.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  const ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  String _baseUrl;
  final http.Client _client;
  final Duration timeout;

  ApiService({
    String? baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  })  : _baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl()),
        _client = client ?? http.Client();

  static String defaultBaseUrl() {
    if (_envBaseUrl.isNotEmpty) {
      return _normalizeBaseUrl(_envBaseUrl);
    }
    if (kIsWeb) {
      return 'http://127.0.0.1:8000';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String newBaseUrl) {
    final normalized = _normalizeBaseUrl(newBaseUrl);
    if (normalized.isNotEmpty) {
      _baseUrl = normalized;
    }
  }

  String? resolveImageUrl(String? imageUrl) {
    if (imageUrl == null || imageUrl.isEmpty) return null;
    if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
      return imageUrl;
    }
    final normalizedPath = imageUrl.startsWith('/') ? imageUrl : '/$imageUrl';
    return '$_baseUrl$normalizedPath';
  }

  Future<HealthStatus> checkHealth() async {
    final uri = Uri.parse('$_baseUrl/health');
    try {
      final response = await _client.get(uri).timeout(timeout);
      final data = _decodeJsonMap(response);
      return HealthStatus.fromJson(data);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Waktu koneksi ke server habis (timeout).');
    } catch (e) {
      throw ApiException(
        'Tidak dapat terhubung ke server ($_baseUrl). Pastikan backend FastAPI berjalan.',
      );
    }
  }

  Future<PredictionResponse> predictImage(
    Uint8List imageBytes, {
    String filename = 'leaf.jpg',
  }) async {
    final uri = Uri.parse('$_baseUrl/predict');
    try {
      final request = http.MultipartRequest('POST', uri)
        ..files.add(
          http.MultipartFile.fromBytes(
            'file',
            imageBytes,
            filename: filename.isNotEmpty ? filename : 'leaf.jpg',
          ),
        );

      final streamedResponse = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamedResponse);
      final data = _decodeJsonMap(response);
      return PredictionResponse.fromJson(data);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Proses klasifikasi melebihi batas waktu (timeout).');
    } catch (e) {
      throw ApiException(
        'Gagal mengirim gambar ke server ($_baseUrl). Periksa koneksi jaringan Anda.',
      );
    }
  }

  Future<HistoryListResponse> fetchHistory({
    int limit = 50,
    int offset = 0,
  }) async {
    final uri = Uri.parse('$_baseUrl/history').replace(
      queryParameters: {
        'limit': limit.toString(),
        'offset': offset.toString(),
      },
    );
    try {
      final response = await _client.get(uri).timeout(timeout);
      final data = _decodeJsonMap(response);
      return HistoryListResponse.fromJson(data);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Gagal memuat riwayat: waktu koneksi habis.');
    } catch (e) {
      throw ApiException(
        'Tidak dapat memuat riwayat dari $_baseUrl. Pastikan backend FastAPI berjalan.',
      );
    }
  }

  Future<HistoryItem> updateHistory(
    int historyId, {
    String? locationLabel,
    String? notes,
    String? verifiedClass,
  }) async {
    final uri = Uri.parse('$_baseUrl/history/$historyId');
    try {
      final response = await _client
          .put(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'location_label': locationLabel,
              'notes': notes,
              'verified_class': verifiedClass,
            }),
          )
          .timeout(timeout);
      final data = _decodeJsonMap(response);
      final rawItem = data['item'];
      if (rawItem is Map<String, dynamic>) {
        return HistoryItem.fromJson(rawItem);
      }
      return HistoryItem.fromJson(data);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Gagal memperbarui riwayat: waktu koneksi habis.');
    } catch (e) {
      throw ApiException(
        'Tidak dapat memperbarui riwayat ID $historyId pada server $_baseUrl.',
      );
    }
  }

  Future<void> deleteHistory(int historyId) async {
    final uri = Uri.parse('$_baseUrl/history/$historyId');
    try {
      final response = await _client.delete(uri).timeout(timeout);
      _decodeJsonMap(response);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException('Gagal menghapus riwayat: waktu koneksi habis.');
    } catch (e) {
      throw ApiException(
        'Tidak dapat menghapus riwayat ID $historyId pada server $_baseUrl.',
      );
    }
  }

  Map<String, dynamic> _decodeJsonMap(http.Response response) {
    Map<String, dynamic>? decoded;
    try {
      final raw = jsonDecode(utf8.decode(response.bodyBytes));
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    } catch (_) {
      // Handled below
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded == null) {
        throw ApiException(
          'Format respons server tidak valid.',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    }

    final detail = decoded?['detail']?.toString();
    throw ApiException(
      detail ?? 'Terjadi kesalahan server (HTTP ${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }

  void dispose() {
    _client.close();
  }
}
