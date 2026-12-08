import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/cbt_models.dart';
import 'backend_auth_headers.dart';

class CbtApiService {
  CbtApiService({required this.baseUrl});

  /// Base URL of the Flask backend, e.g.:
  /// - Android emulator: http://10.0.2.2:5000
  /// - iOS simulator / desktop: http://localhost:5000
  final String baseUrl;

  /// Calls the LIME /explain endpoint and returns a map of
  /// { word → importance score (0.0–1.0) }.
  /// Returns an empty map on any network or parsing error so the UI never crashes.
  Future<Map<String, double>> fetchExplanation(String text) async {
    try {
      final uri = Uri.parse('$baseUrl/explain');
      final response = await http
          .post(
            uri,
            headers: await backendAuthHeaders(
              uri,
              headers: const {'Content-Type': 'application/json'},
            ),
            body: jsonEncode({'text': text}),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode != 200) return {};

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final raw = data['word_scores'] as Map<String, dynamic>? ?? {};
      return raw.map((k, v) => MapEntry(k, (v as num).toDouble()));
    } catch (_) {
      return {};
    }
  }

  Future<CbtIntervention?> fetchIntervention({
    required String? emotionLabel,
    required double intensity,
    String userText = '',
  }) async {
    final uri = Uri.parse('$baseUrl/cbt/intervention');

    final response = await http
        .post(
          uri,
          headers: await backendAuthHeaders(
            uri,
            headers: const {'Content-Type': 'application/json'},
          ),
          body: jsonEncode({
            'emotion_label': emotionLabel,
            'intensity': intensity,
            'user_text': userText,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      return null;
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return CbtIntervention.fromJson(data);
  }
}
