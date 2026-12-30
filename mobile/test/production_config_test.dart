import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';

void main() {
  group('Phase 12 Flutter Production API & Security Configuration', () {
    test('ApiClient normalizes production HTTPS URL and sends requests safely', () async {
      late Uri capturedUri;
      final mockHttp = MockClient((request) async {
        capturedUri = request.url;
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'app_name': 'VoiceMart AI',
            'version': '1.0.0',
            'environment': 'production',
            'database_connected': true,
          }),
          200,
        );
      });

      final client = ApiClient(
        httpClient: mockHttp,
        baseUrl: 'https://api.voicemart.example.com/api/v1/',
      );
      expect(client.baseUrl, 'https://api.voicemart.example.com/api/v1');

      final health = await client.checkHealth();
      expect(capturedUri.scheme, 'https');
      expect(capturedUri.host, 'api.voicemart.example.com');
      expect(capturedUri.path, '/api/v1/health');
      expect(health.isHealthy, isTrue);
      expect(health.databaseConnected, isTrue);
      expect(health.environment, 'production');
    });

    test('AppConstants exposes valid production-overridable API base URL', () {
      expect(AppConstants.apiBaseUrl, isNotEmpty);
      expect(AppConstants.appVersion, isNotEmpty);
      expect(
        AppConstants.isAllowedProductionUrl(
          'https://voicemart-ai-backend-ijmm.onrender.com/api/v1',
        ),
        isTrue,
      );
      expect(
        AppConstants.isAllowedProductionUrl('https://api.voicemart.example.com/api/v1'),
        isTrue,
      );
      expect(
        AppConstants.isAllowedProductionUrl(
          'https://unestimated-breakably-eugenio.ngrok-free.dev/api/v1',
        ),
        isFalse,
      );
      expect(AppConstants.isAllowedProductionUrl('http://10.0.2.2:8000/api/v1'), isFalse);
      expect(AppConstants.isAllowedProductionUrl('http://localhost:8000/api/v1'), isFalse);
      expect(AppConstants.isAllowedProductionUrl('https://localhost:8000/api/v1'), isFalse);
      expect(AppConstants.isAllowedProductionUrl('https://127.0.0.1:8000/api/v1'), isFalse);
      expect(AppConstants.isAllowedProductionUrl('http://api.voicemart.example.com/api/v1'), isFalse);
      expect(AppConstants.isAllowedProductionUrl(''), isFalse);

      final defaultClient = ApiClient();
      expect(defaultClient.baseUrl, isNotEmpty);
      expect(defaultClient.requestTimeout.inSeconds, greaterThanOrEqualTo(20));
    });
  });
}
