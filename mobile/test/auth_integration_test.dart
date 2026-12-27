import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voicemart_ai/app.dart';
import 'package:voicemart_ai/core/constants/app_constants.dart';
import 'package:voicemart_ai/core/services/api_client.dart';
import 'package:voicemart_ai/core/services/token_storage.dart';
import 'package:voicemart_ai/core/services/voice_service.dart';
import 'package:voicemart_ai/core/state/app_state.dart';

class _StubVoiceService extends VoiceService {
  @override
  Future<void> initialize({
    double speechRate = 0.5,
    double pitch = 1.0,
    String language = 'en-IN',
    bool voiceOutputEnabled = true,
  }) async {}

  @override
  Future<void> speak(
    String text, {
    BuildContext? context,
    bool preserveErrorState = false,
  }) async {
    resetToIdle();
  }

  @override
  Future<void> stopSpeaking() async {
    resetToIdle();
  }
}

Map<String, dynamic> _sampleUserJson({
  String mode = 'blind_accessibility',
  String theme = 'system',
}) {
  return {
    'id': '00000000-0000-0000-0000-000000000001',
    'email': 'aarav@example.com',
    'full_name': 'Aarav Sharma',
    'phone_number': '+91 98765 43210',
    'is_active': true,
    'is_verified': false,
    'created_at': '2026-12-16T10:00:00Z',
    'updated_at': '2026-12-16T10:00:00Z',
    'preference': {
      'id': '00000000-0000-0000-0000-000000000002',
      'user_id': '00000000-0000-0000-0000-000000000001',
      'operating_mode': mode,
      'preferred_language': 'en-IN',
      'speech_rate': 0.65,
      'voice_feedback_enabled': true,
      'auto_speak_screens': true,
      'high_contrast_enabled': true,
      'theme_mode': theme,
      'default_budget': null,
      'created_at': '2026-12-16T10:00:00Z',
      'updated_at': '2026-12-16T10:00:00Z',
    },
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 5 Flutter Auth & Backend Integration Tests', () {
    testWidgets('Successful registration stores JWT securely and opens Home',
        (WidgetTester tester) async {
      final tokenStorage = InMemoryTokenStorage();
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/auth/register')) {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt.reg.token',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': _sampleUserJson(),
            }),
            201,
          );
        }
        if (request.url.path.endsWith('/users/me/preferences')) {
          expect(request.headers['Authorization'], 'Bearer jwt.reg.token');
          return http.Response(
            jsonEncode(_sampleUserJson()['preference']),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(httpClient: mockHttp),
        tokenStorage: tokenStorage,
      );
      await appState.setAutoSpeakScreens(false);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeRegister,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Aarav Sharma');
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'aarav@example.com',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        '+91 98765 43210',
      );
      await tester.enterText(find.byType(TextFormField).at(3), 'Password123');
      await tester.enterText(find.byType(TextFormField).at(4), 'Password123');

      final createBtn = find.widgetWithText(FilledButton, 'Create Account');
      await tester.ensureVisible(createBtn);
      await tester.pumpAndSettle();
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      expect(appState.isAuthenticated, isTrue);
      expect(await tokenStorage.readToken(), 'jwt.reg.token');

      // Token must NEVER be stored in ordinary SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect(prefs.get(key).toString(), isNot(contains('jwt.reg.token')));
      }

      expect(find.text('Start Voice Shopping'), findsOneWidget);
    });

    testWidgets(
      'Successful login shows loading state, stores token, and restores preferences',
      (WidgetTester tester) async {
        final tokenStorage = InMemoryTokenStorage();
        final completer = Completer<http.Response>();

        final mockHttp = MockClient((request) async {
          if (request.url.path.endsWith('/auth/login')) {
            return completer.future;
          }
          return http.Response('{}', 404);
        });

        final appState = AppState(
          apiClient: ApiClient(httpClient: mockHttp),
          tokenStorage: tokenStorage,
        );
        await appState.setAutoSpeakScreens(false);

        await tester.pumpWidget(
          VoiceMartApp(
            appState: appState,
            voiceService: _StubVoiceService(),
            initialRoute: AppConstants.routeLogin,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'aarav@example.com',
        );
        await tester.enterText(find.byType(TextFormField).at(1), 'Password123');

        final signInBtn = find.widgetWithText(FilledButton, 'Sign In');
        await tester.ensureVisible(signInBtn);
        await tester.pumpAndSettle();
        await tester.tap(signInBtn);
        await tester.pump();

        // Loading state active while request is in-flight
        expect(appState.authStatus, AuthStatus.authenticating);
        expect(find.text('Signing In...'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        completer.complete(
          http.Response(
            jsonEncode({
              'access_token': 'jwt.login.token',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': _sampleUserJson(
                mode: 'regular_shopping',
                theme: 'dark',
              ),
            }),
            200,
          ),
        );
        await tester.pumpAndSettle();

        expect(appState.authStatus, AuthStatus.authenticated);
        expect(await tokenStorage.readToken(), 'jwt.login.token');
        expect(appState.operatingMode, OperatingMode.regularShopping);
        expect(appState.themeMode, ThemeMode.dark);
        expect(find.text('Featured Products'), findsOneWidget);
      },
    );

    testWidgets('Invalid login displays accessible 401 error message',
        (WidgetTester tester) async {
      final tokenStorage = InMemoryTokenStorage();
      final mockHttp = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'invalid_credentials',
              'message': 'Invalid email or password.',
            },
          }),
          401,
        );
      });

      final appState = AppState(
        apiClient: ApiClient(httpClient: mockHttp),
        tokenStorage: tokenStorage,
      );
      await appState.setAutoSpeakScreens(false);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeLogin,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'aarav@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'WrongPass1');

      final signInBtn = find.widgetWithText(FilledButton, 'Sign In');
      await tester.ensureVisible(signInBtn);
      await tester.pumpAndSettle();
      await tester.tap(signInBtn);
      await tester.pumpAndSettle();

      expect(appState.authStatus, AuthStatus.error);
      expect(find.text('Invalid email or password.'), findsOneWidget);
      expect(await tokenStorage.readToken(), isNull);
    });

    testWidgets('API connection failure reports network unavailable message',
        (WidgetTester tester) async {
      final tokenStorage = InMemoryTokenStorage();
      final mockHttp = MockClient((request) async {
        throw const SocketException('Connection refused');
      });

      final appState = AppState(
        apiClient: ApiClient(httpClient: mockHttp),
        tokenStorage: tokenStorage,
      );
      await appState.setAutoSpeakScreens(false);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeLogin,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'aarav@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'Password123');

      final signInBtn = find.widgetWithText(FilledButton, 'Sign In');
      await tester.ensureVisible(signInBtn);
      await tester.pumpAndSettle();
      await tester.tap(signInBtn);
      await tester.pumpAndSettle();

      expect(appState.authStatus, AuthStatus.error);
      expect(
        find.textContaining('Network unavailable'),
        findsOneWidget,
      );
    });

    test('Startup restores valid token via /auth/me and clears expired token',
        () async {
      // Case 1: Valid stored token restores session & preferences
      final validStorage = InMemoryTokenStorage();
      await validStorage.saveToken('valid.jwt.token');

      final validClient = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer valid.jwt.token');
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode(_sampleUserJson(mode: 'regular_shopping')),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final restoredState = AppState(
        apiClient: ApiClient(httpClient: validClient),
        tokenStorage: validStorage,
      );
      await restoredState.initialize();

      expect(restoredState.authStatus, AuthStatus.authenticated);
      expect(restoredState.userEmail, 'aarav@example.com');
      expect(restoredState.operatingMode, OperatingMode.regularShopping);

      // Case 2: Expired token returns 401, clears storage, preserves selected mode
      final expiredStorage = InMemoryTokenStorage();
      await expiredStorage.saveToken('expired.jwt.token');

      final expiredClient = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'token_expired',
              'message': 'Authentication token has expired.',
            },
          }),
          401,
        );
      });

      final expiredState = AppState(
        apiClient: ApiClient(httpClient: expiredClient),
        tokenStorage: expiredStorage,
      );
      await expiredState.setOperatingMode(OperatingMode.blindAccessibility);
      await expiredState.initialize();

      expect(expiredState.authStatus, AuthStatus.unauthenticated);
      expect(expiredState.isAuthenticated, isFalse);
      expect(expiredState.authError, isNull);
      expect(await expiredStorage.readToken(), isNull);
      expect(expiredState.operatingMode, OperatingMode.blindAccessibility);
    });

    testWidgets('Logout clears stored token while preserving accessibility mode',
        (WidgetTester tester) async {
      final tokenStorage = InMemoryTokenStorage();
      await tokenStorage.saveToken('active.jwt.token');

      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(jsonEncode(_sampleUserJson()), 200);
        }
        if (request.url.path.endsWith('/users/me/preferences')) {
          return http.Response(
            jsonEncode(_sampleUserJson()['preference']),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final appState = AppState(
        apiClient: ApiClient(httpClient: mockHttp),
        tokenStorage: tokenStorage,
      );
      await appState.initialize();
      await appState.setAutoSpeakScreens(false);

      expect(appState.isAuthenticated, isTrue);

      await tester.pumpWidget(
        VoiceMartApp(
          appState: appState,
          voiceService: _StubVoiceService(),
          initialRoute: AppConstants.routeSettings,
        ),
      );
      await tester.pumpAndSettle();

      final signOutBtn = find.text('Sign Out');
      await tester.ensureVisible(signOutBtn);
      await tester.tap(signOutBtn);
      await tester.pumpAndSettle();

      expect(appState.authStatus, AuthStatus.unauthenticated);
      expect(await tokenStorage.readToken(), isNull);
      expect(appState.operatingMode, OperatingMode.blindAccessibility);
      expect(find.text('Welcome Back'), findsOneWidget);
    });
  });
}
