import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:voicemart_ai/core/services/voice_service.dart';

class _FakeFlutterTts implements FlutterTts {
  @override
  VoidCallback? startHandler;
  @override
  VoidCallback? completionHandler;
  @override
  VoidCallback? pauseHandler;
  @override
  VoidCallback? continueHandler;
  @override
  VoidCallback? cancelHandler;
  @override
  ProgressHandler? progressHandler;
  @override
  ErrorHandler? errorHandler;

  String? lastLanguage;
  double? lastRate;
  double? lastPitch;
  final List<String> spokenTexts = [];
  int stopCalls = 0;
  int pauseCalls = 0;
  bool shouldThrowOnSpeak = false;
  bool nativePauseSupported = true;

  @override
  void setStartHandler(VoidCallback callback) => startHandler = callback;
  @override
  void setCompletionHandler(VoidCallback callback) =>
      completionHandler = callback;
  @override
  void setCancelHandler(VoidCallback callback) => cancelHandler = callback;
  @override
  void setPauseHandler(VoidCallback callback) => pauseHandler = callback;
  @override
  void setContinueHandler(VoidCallback callback) => continueHandler = callback;
  @override
  void setProgressHandler(ProgressHandler callback) =>
      progressHandler = callback;
  @override
  void setErrorHandler(ErrorHandler callback) => errorHandler = callback;

  @override
  Future<dynamic> setLanguage(String language) async {
    lastLanguage = language;
    return 1;
  }

  @override
  Future<dynamic> setSpeechRate(double rate) async {
    lastRate = rate;
    return 1;
  }

  @override
  Future<dynamic> setPitch(double pitch) async {
    lastPitch = pitch;
    return 1;
  }

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    if (shouldThrowOnSpeak) {
      throw Exception('TTS engine crashed');
    }
    spokenTexts.add(text);
    startHandler?.call();
    return 1;
  }

  @override
  Future<dynamic> stop() async {
    stopCalls++;
    cancelHandler?.call();
    return 1;
  }

  @override
  Future<dynamic> pause() async {
    pauseCalls++;
    if (nativePauseSupported) {
      pauseHandler?.call();
      return 1;
    }
    return 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSpeechToText implements SpeechToText {
  bool mockHasPermission = true;
  bool mockInitResult = true;
  bool mockIsAvailable = true;
  bool mockIsListening = false;
  bool throwOnInitialize = false;
  int listenCallCount = 0;
  int stopCallCount = 0;
  String? lastLocaleId;
  @override
  SpeechErrorListener? errorListener;
  @override
  SpeechStatusListener? statusListener;
  SpeechResultListener? _resultListener;

  @override
  Future<bool> get hasPermission async => mockHasPermission;

  @override
  bool get isAvailable => mockIsAvailable;

  @override
  bool get isListening => mockIsListening;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    if (throwOnInitialize) {
      throw Exception('Platform channel error');
    }
    errorListener = onError;
    statusListener = onStatus;
    mockIsAvailable = mockInitResult;
    return mockInitResult;
  }

  @override
  Future<dynamic> listen({
    SpeechResultListener? onResult,
    Duration? listenFor,
    Duration? pauseFor,
    String? localeId,
    SpeechSoundLevelChange? onSoundLevelChange,
    dynamic cancelOnError = false,
    dynamic partialResults = true,
    dynamic onDevice = false,
    ListenMode listenMode = ListenMode.confirmation,
    dynamic sampleRate = 0,
    SpeechListenOptions? listenOptions,
  }) async {
    listenCallCount++;
    mockIsListening = true;
    lastLocaleId = listenOptions?.localeId ?? localeId;
    _resultListener = onResult;
    statusListener?.call(SpeechToText.listeningStatus);
    return null;
  }

  @override
  Future<void> stop() async {
    stopCallCount++;
    mockIsListening = false;
    statusListener?.call(SpeechToText.notListeningStatus);
  }

  void emitResult(String words, {required bool isFinal}) {
    final result = SpeechRecognitionResult.init(
      [SpeechRecognitionWords(words, null, 0.95)],
      isFinal ? ResultType.finalResult : ResultType.partial,
    );
    _resultListener?.call(result);
    if (isFinal) {
      mockIsListening = false;
      statusListener?.call(SpeechToText.doneStatus);
    }
  }

  void emitError(String errorMsg, {bool permanent = false}) {
    mockIsListening = false;
    errorListener?.call(SpeechRecognitionError(errorMsg, permanent));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('VoiceService configures en-IN and hi-IN TTS rate and pitch', () async {
    final tts = _FakeFlutterTts();
    final stt = _FakeSpeechToText()..mockHasPermission = false;
    final service = VoiceService(tts: tts, speechToText: stt);

    await service.initialize(
      speechRate: 0.65,
      pitch: 1.2,
      language: 'en-IN',
    );
    expect(tts.lastLanguage, 'en-IN');
    expect(tts.lastRate, 0.65);
    expect(tts.lastPitch, 1.2);
    expect(service.state, VoiceState.idle);

    await service.setLanguage('hi-IN');
    expect(tts.lastLanguage, 'hi-IN');
    expect(service.language, 'hi-IN');
  });

  test('VoiceService handles partial/final STT and prevents duplicate sessions',
      () async {
    final tts = _FakeFlutterTts();
    final stt = _FakeSpeechToText();
    final service = VoiceService(tts: tts, speechToText: stt);
    await service.initialize(language: 'en-IN');

    // Start speaking first to verify startListening stops TTS conflict.
    await service.speak('Hello');
    expect(service.state, VoiceState.speaking);

    final partials = <String>[];
    String? finalText;

    final started = await service.startListening(
      onTranscript: partials.add,
      onFinalTranscript: (text) => finalText = text,
    );
    expect(started, isTrue);
    expect(tts.stopCalls, greaterThanOrEqualTo(1));
    expect(service.state, VoiceState.listening);
    expect(stt.lastLocaleId, 'en_IN');

    // Duplicate startListening call must be ignored while already listening.
    final duplicate = await service.startListening(onTranscript: (_) {});
    expect(duplicate, isFalse);
    expect(stt.listenCallCount, 1);

    stt.emitResult('Search for', isFinal: false);
    stt.emitResult('Search for laptops', isFinal: true);

    expect(partials, ['Search for', 'Search for laptops']);
    expect(finalText, 'Search for laptops');
    expect(service.state, VoiceState.idle);
  });

  test('VoiceService handles permission denial and unavailable speech service',
      () async {
    final tts = _FakeFlutterTts();
    final sttDenied = _FakeSpeechToText()
      ..mockHasPermission = false
      ..mockInitResult = false;

    final deniedService = VoiceService(tts: tts, speechToText: sttDenied);
    await deniedService.initialize();

    final startedDenied = await deniedService.startListening(
      onTranscript: (_) {},
    );
    expect(startedDenied, isFalse);
    expect(deniedService.state, VoiceState.error);
    expect(deniedService.lastErrorMessage, contains('permission was denied'));

    final sttUnavailable = _FakeSpeechToText()
      ..mockHasPermission = true
      ..mockInitResult = false;
    final unavailableService =
        VoiceService(tts: tts, speechToText: sttUnavailable);
    await unavailableService.initialize();

    final startedUnavailable = await unavailableService.startListening(
      onTranscript: (_) {},
    );
    expect(startedUnavailable, isFalse);
    expect(unavailableService.state, VoiceState.error);
    expect(unavailableService.lastErrorMessage, contains('unavailable'));
  });

  test('VoiceService handles speech timeout and TTS errors cleanly', () async {
    final tts = _FakeFlutterTts();
    final stt = _FakeSpeechToText();
    final service = VoiceService(
      tts: tts,
      speechToText: stt,
      listenTimeout: const Duration(milliseconds: 50),
    );
    await service.initialize();

    await service.startListening(onTranscript: (_) {});
    stt.emitError('error_speech_timeout');
    expect(service.state, VoiceState.error);
    expect(service.lastErrorMessage, contains('timeout'));

    // Test TTS error handler and exception path
    tts.errorHandler?.call('audio focus lost');
    expect(service.state, VoiceState.error);
    expect(service.lastErrorMessage, contains('Text-to-speech error'));

    tts.shouldThrowOnSpeak = true;
    await service.speak('Retry speech');
    expect(service.state, VoiceState.error);
    expect(service.lastErrorMessage, contains('Unable to play spoken audio'));
  });

  test('VoiceService supports pause, resume from progress offset, stop, and repeat',
      () async {
    final tts = _FakeFlutterTts()..nativePauseSupported = false;
    final stt = _FakeSpeechToText();
    final service = VoiceService(tts: tts, speechToText: stt);
    await service.initialize();

    await service.speak('Chair three thousand two hundred rupees');
    expect(service.state, VoiceState.speaking);

    tts.progressHandler?.call(
      'Chair three thousand two hundred rupees',
      0,
      6,
      'Chair ',
    );
    await service.pauseSpeaking();
    expect(service.isPaused, isTrue);

    await service.resumeSpeaking();
    expect(tts.spokenTexts.last, 'three thousand two hundred rupees');

    await service.repeatLastResponse();
    expect(tts.spokenTexts.length, 3);

    await service.stopSpeaking();
    expect(service.state, VoiceState.idle);
  });
}
