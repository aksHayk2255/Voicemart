import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Distinct operational states for the Voice Assistant UI.
enum VoiceState {
  idle,
  listening,
  processing,
  speaking,
  error,
}

extension VoiceStateLabels on VoiceState {
  String get label => switch (this) {
        VoiceState.idle => 'Idle',
        VoiceState.listening => 'Listening',
        VoiceState.processing => 'Processing',
        VoiceState.speaking => 'Speaking',
        VoiceState.error => 'Error',
      };
}

/// Coordinates real Speech-to-Text (`speech_to_text`), Text-to-Speech (`flutter_tts`),
/// and Android TalkBack accessibility announcements without audio conflicts.
class VoiceService extends ChangeNotifier {
  VoiceService({
    FlutterTts? tts,
    SpeechToText? speechToText,
    this.listenTimeout = const Duration(seconds: 20),
    this.pauseFor = const Duration(seconds: 4),
  })  : _tts = tts ?? FlutterTts(),
        _speechToText = speechToText ?? SpeechToText();

  final FlutterTts _tts;
  final SpeechToText _speechToText;
  final Duration listenTimeout;
  final Duration pauseFor;

  bool _ttsReady = false;
  bool _sttReady = false;
  bool _isStartingListen = false;
  bool _voiceOutputEnabled = true;
  bool _handsFreeEnabled = false;
  int _consecutiveTimeouts = 0;
  bool _isPaused = false;
  bool _preserveErrorState = false;
  VoidCallback? onSpeechCompleted;
  String _language = 'en-IN';
  double _speechRate = 0.5;
  double _pitch = 1.0;
  double _soundLevel = 0.0;
  VoiceState _state = VoiceState.idle;
  String _lastRecognizedText = '';
  String _lastSpokenText = '';
  int _spokenProgressOffset = 0;
  String? _statusMessage;
  String? _lastErrorMessage;
  Timer? _listenTimeoutTimer;

  bool get ttsReady => _ttsReady;
  bool get sttReady => _sttReady;
  bool get voiceOutputEnabled => _voiceOutputEnabled;
  bool get handsFreeEnabled => _handsFreeEnabled;
  bool get isTimeoutError {
    final msg = _lastErrorMessage?.toLowerCase() ?? '';
    return _state == VoiceState.error &&
        (msg.contains('timeout') || msg.contains('no speech'));
  }
  bool get isPaused => _isPaused;
  String get language => _language;
  double get speechRate => _speechRate;
  double get pitch => _pitch;
  double get soundLevel => _soundLevel;
  VoiceState get state => _state;
  bool get isSpeaking => _state == VoiceState.speaking;
  bool get isListening => _state == VoiceState.listening;
  bool get isProcessing => _state == VoiceState.processing;
  bool get hasError => _state == VoiceState.error;
  String get lastRecognizedText => _lastRecognizedText;
  String get lastSpokenText => _lastSpokenText;
  String? get statusMessage => _statusMessage;
  String? get lastErrorMessage => _lastErrorMessage;

  Future<void> initialize({
    double speechRate = 0.5,
    double pitch = 1.0,
    String language = 'en-IN',
    bool voiceOutputEnabled = true,
  }) async {
    _speechRate = speechRate.clamp(0.1, 1.0);
    _pitch = pitch.clamp(0.5, 2.0);
    _language = language;
    _voiceOutputEnabled = voiceOutputEnabled;

    await _initializeTts();

    // Pre-warm STT only if microphone permission was already granted earlier;
    // otherwise wait for an intentional user tap to prompt for permission.
    try {
      final alreadyPermitted = await _speechToText.hasPermission;
      if (alreadyPermitted) {
        await _ensureSttInitialized();
      }
    } catch (_) {
      // Safe fallback on platforms where hasPermission throws before init.
    }

    notifyListeners();
  }

  Future<void> _initializeTts() async {
    try {
      await _tts.setLanguage(_language);
      await _tts.setSpeechRate(_speechRate);
      await _tts.setPitch(_pitch);

      _tts.setStartHandler(() {
        _isPaused = false;
        if (!_preserveErrorState) {
          _state = VoiceState.speaking;
          _statusMessage = 'Speaking response...';
        }
        notifyListeners();
      });
      _tts.setCompletionHandler(() {
        _isPaused = false;
        _spokenProgressOffset = 0;
        final wasErrorPreserved = _preserveErrorState;
        if (!_preserveErrorState && _state == VoiceState.speaking) {
          _state = VoiceState.idle;
          _statusMessage = null;
        }
        _preserveErrorState = false;
        notifyListeners();
        if (!wasErrorPreserved && _handsFreeEnabled) {
          onSpeechCompleted?.call();
        }
      });
      _tts.setCancelHandler(() {
        _isPaused = false;
        if (!_preserveErrorState && _state == VoiceState.speaking) {
          _state = VoiceState.idle;
        }
        _preserveErrorState = false;
        notifyListeners();
      });
      _tts.setPauseHandler(() {
        _isPaused = true;
        _statusMessage = 'Speech paused.';
        notifyListeners();
      });
      _tts.setContinueHandler(() {
        _isPaused = false;
        _state = VoiceState.speaking;
        _statusMessage = 'Resuming speech...';
        notifyListeners();
      });
      _tts.setProgressHandler((String text, int start, int end, String word) {
        _spokenProgressOffset = end;
      });
      _tts.setErrorHandler((dynamic msg) {
        _isPaused = false;
        _state = VoiceState.error;
        _lastErrorMessage = 'Text-to-speech error: $msg';
        _statusMessage = _lastErrorMessage;
        notifyListeners();
      });

      _ttsReady = true;
    } catch (error) {
      _ttsReady = false;
      _lastErrorMessage = 'Unable to initialize text-to-speech: $error';
    }
  }

  Future<bool> _ensureSttInitialized() async {
    if (_sttReady && _speechToText.isAvailable) {
      return true;
    }

    try {
      _sttReady = await _speechToText.initialize(
        onStatus: _handleSttStatus,
        onError: _handleSttError,
        finalTimeout: const Duration(milliseconds: 2000),
      );
      if (!_sttReady) {
        bool hasPermission = false;
        try {
          hasPermission = await _speechToText.hasPermission;
        } catch (_) {}

        _lastErrorMessage = !hasPermission
            ? 'Microphone permission was denied. Please grant microphone access in Android Settings or use text input.'
            : 'Speech recognition service is unavailable on this device. Please use text input.';
        _statusMessage = _lastErrorMessage;
        _state = VoiceState.error;
        notifyListeners();
      }
      return _sttReady;
    } catch (error) {
      _sttReady = false;
      _lastErrorMessage = 'Failed to initialize speech recognition: $error';
      _statusMessage = _lastErrorMessage;
      _state = VoiceState.error;
      notifyListeners();
      return false;
    }
  }

  void _handleSttStatus(String status) {
    if (status == SpeechToText.listeningStatus) {
      _state = VoiceState.listening;
      _statusMessage = 'Listening... Speak your shopping command.';
    } else if (status == SpeechToText.notListeningStatus ||
        status == SpeechToText.doneStatus) {
      _cancelListenTimeout();
      _soundLevel = 0.0;
      if (_state == VoiceState.listening) {
        _state = VoiceState.idle;
        _statusMessage = _lastRecognizedText.isNotEmpty
            ? 'Captured voice input.'
            : null;
      }
    }
    notifyListeners();
  }

  void _handleSttError(SpeechRecognitionError error) {
    _cancelListenTimeout();
    _soundLevel = 0.0;
    _isStartingListen = false;

    final String msg = error.errorMsg.toLowerCase();
    if (msg.contains('permission')) {
      _lastErrorMessage =
          'Microphone permission denied. Enable microphone access in Android Settings or use text input.';
    } else if (msg.contains('timeout') || msg.contains('no_match')) {
      _consecutiveTimeouts += 1;
      _lastErrorMessage =
          'No speech detected before timeout. Tap the microphone to try again.';
    } else if (msg.contains('network')) {
      _lastErrorMessage =
          'Speech service network error. Check connectivity or use text input.';
    } else if (msg.contains('busy')) {
      _lastErrorMessage =
          'Microphone is busy with another session. Please wait and try again.';
    } else {
      _lastErrorMessage = 'Speech recognition error: ${error.errorMsg}';
    }

    _state = VoiceState.error;
    _statusMessage = _lastErrorMessage;
    notifyListeners();
  }

  Future<void> updateSpeechRate(double rate) async {
    _speechRate = rate.clamp(0.1, 1.0);
    notifyListeners();
    if (!_ttsReady) return;
    try {
      await _tts.setSpeechRate(_speechRate);
    } catch (_) {}
  }

  Future<void> updatePitch(double pitch) async {
    _pitch = pitch.clamp(0.5, 2.0);
    notifyListeners();
    if (!_ttsReady) return;
    try {
      await _tts.setPitch(_pitch);
    } catch (_) {}
  }

  Future<void> setLanguage(String languageCode) async {
    _language = languageCode;
    notifyListeners();
    if (!_ttsReady) return;
    try {
      await _tts.setLanguage(languageCode);
    } catch (_) {}
  }

  void setVoiceOutputEnabled(bool enabled) {
    _voiceOutputEnabled = enabled;
    if (!enabled) {
      stopSpeaking();
    }
    notifyListeners();
  }

  void setProcessing([String? message]) {
    _cancelListenTimeout();
    _state = VoiceState.processing;
    _statusMessage = message ?? 'Processing your request...';
    notifyListeners();
  }

  void setError(String message, {BuildContext? context}) {
    _cancelListenTimeout();
    _lastErrorMessage = message;
    _statusMessage = message;
    _state = VoiceState.error;
    notifyListeners();
    if (context != null && context.mounted) {
      speak(message, context: context, preserveErrorState: true);
    }
  }

  void setHandsFreeEnabled(bool enabled) {
    if (_handsFreeEnabled == enabled) return;
    _handsFreeEnabled = enabled;
    _consecutiveTimeouts = 0;
    notifyListeners();
  }

  /// Whether hands-free listening should pause after repeated silent timeouts.
  bool get canAutoListenAfterTimeout =>
      _handsFreeEnabled && _consecutiveTimeouts < 2;

  void resetToIdle() {
    _cancelListenTimeout();
    _isPaused = false;
    _preserveErrorState = false;
    _consecutiveTimeouts = 0;
    _soundLevel = 0.0;
    _state = VoiceState.idle;
    _statusMessage = null;
    notifyListeners();
  }

  /// Speaks [text] through `flutter_tts` while preventing duplicate TalkBack audio.
  ///
  /// When TTS audio output is enabled and ready, only `flutter_tts` speaks the
  /// response so TalkBack does not read the identical message simultaneously.
  /// When TTS output is disabled or unavailable, falls back to TalkBack
  /// `SemanticsService.sendAnnouncement` if a [context] is mounted.
  Future<void> speak(
    String text, {
    BuildContext? context,
    bool preserveErrorState = false,
  }) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;

    // Prevent microphone and TTS conflict by stopping any active listening.
    if (_state == VoiceState.listening || _speechToText.isListening) {
      await stopListening();
    }

    _lastSpokenText = cleaned;
    _spokenProgressOffset = 0;
    _isPaused = false;

    if (!_voiceOutputEnabled || !_ttsReady) {
      if (context != null && context.mounted) {
        announceForTalkBack(context, cleaned);
      }
      if (!preserveErrorState && _state == VoiceState.processing) {
        _state = VoiceState.idle;
        _statusMessage = null;
      }
      _preserveErrorState = false;
      notifyListeners();
      return;
    }

    try {
      await _tts.stop();
      _preserveErrorState = preserveErrorState;
      if (!preserveErrorState) {
        _state = VoiceState.speaking;
        _statusMessage = 'Speaking response...';
      }
      notifyListeners();
      await _tts.speak(cleaned);
    } catch (error) {
      _preserveErrorState = false;
      _state = VoiceState.error;
      _lastErrorMessage = 'Unable to play spoken audio: $error';
      _statusMessage = _lastErrorMessage;
      notifyListeners();
      if (context != null && context.mounted) {
        announceForTalkBack(context, cleaned);
      }
    }
  }

  Future<void> pauseSpeaking() async {
    if (!_ttsReady || _state != VoiceState.speaking || _isPaused) return;
    try {
      final result = await _tts.pause();
      if (result == 1 || result == true) {
        _isPaused = true;
        _statusMessage = 'Speech paused.';
      } else {
        // Fallback when platform engine lacks native pause: stop and keep progress offset.
        await _tts.stop();
        _isPaused = true;
        _statusMessage = 'Speech paused.';
      }
      notifyListeners();
    } catch (_) {
      await stopSpeaking();
    }
  }

  Future<void> resumeSpeaking({BuildContext? context}) async {
    if (!_isPaused || _lastSpokenText.isEmpty) return;
    final remaining = _spokenProgressOffset > 0 &&
            _spokenProgressOffset < _lastSpokenText.length
        ? _lastSpokenText.substring(_spokenProgressOffset).trimLeft()
        : _lastSpokenText;
    _isPaused = false;
    await speak(remaining.isNotEmpty ? remaining : _lastSpokenText, context: context);
  }

  Future<void> repeatLastResponse({BuildContext? context}) async {
    if (_lastSpokenText.isEmpty) return;
    await speak(_lastSpokenText, context: context);
  }

  Future<void> stopSpeaking() async {
    _isPaused = false;
    if (_ttsReady) {
      try {
        await _tts.stop();
      } catch (_) {}
    }
    if (_state == VoiceState.speaking) {
      _state = VoiceState.idle;
      _statusMessage = null;
    }
    notifyListeners();
  }

  /// Announces a screen transition using TTS when auto-speak is active, or TalkBack otherwise.
  Future<void> announceScreenTransition(
    BuildContext context,
    String summary, {
    required bool autoSpeakScreens,
  }) async {
    if (summary.trim().isEmpty || !context.mounted) return;
    if (autoSpeakScreens && _voiceOutputEnabled && _ttsReady) {
      await speak(summary, context: context);
    } else if (autoSpeakScreens) {
      announceForTalkBack(context, summary);
    }
  }

  /// Announces a concise message directly to Android TalkBack / screen readers.
  void announceForTalkBack(BuildContext context, String message) {
    final view = View.maybeOf(context);
    if (view == null) return;
    SemanticsService.sendAnnouncement(
      view,
      message,
      Directionality.of(context),
    );
  }

  /// Starts microphone speech recognition strictly from an intentional user action.
  ///
  /// Prevents duplicate listening sessions, cancels conflicting TTS playback,
  /// enforces a recognition timeout, and reports partial and final results.
  Future<bool> startListening({
    required ValueChanged<String> onTranscript,
    ValueChanged<String>? onFinalTranscript,
    BuildContext? context,
  }) async {
    if (_isStartingListen ||
        _state == VoiceState.listening ||
        _speechToText.isListening) {
      return false;
    }

    _isStartingListen = true;
    try {
      await stopSpeaking();

      final ready = await _ensureSttInitialized();
      if (!ready) {
        if (_lastErrorMessage != null) {
          await speak(_lastErrorMessage!, preserveErrorState: true);
        }
        return false;
      }

      _lastRecognizedText = '';
      _lastErrorMessage = null;
      _soundLevel = 0.0;
      _statusMessage = 'Listening... Speak now.';
      _state = VoiceState.listening;
      notifyListeners();

      _startListenTimeout(onFinalTranscript: onFinalTranscript);

      await _speechToText.listen(
        onResult: (SpeechRecognitionResult result) {
          _lastRecognizedText = result.recognizedWords;
          if (result.recognizedWords.trim().isNotEmpty) {
            _consecutiveTimeouts = 0;
          }
          onTranscript(result.recognizedWords);
          if (result.finalResult) {
            _cancelListenTimeout();
            _soundLevel = 0.0;
            _state = VoiceState.idle;
            _statusMessage = 'Captured voice input.';
            onFinalTranscript?.call(result.recognizedWords);
          }
          notifyListeners();
        },
        onSoundLevelChange: (double level) {
          _soundLevel = level;
          notifyListeners();
        },
        listenOptions: SpeechListenOptions(
          localeId: _language.replaceAll('-', '_'),
          listenFor: listenTimeout,
          pauseFor: pauseFor,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.confirmation,
        ),
      );
      return true;
    } catch (error) {
      _cancelListenTimeout();
      _soundLevel = 0.0;
      _lastErrorMessage = 'Could not start speech recognition: $error';
      _statusMessage = _lastErrorMessage;
      _state = VoiceState.error;
      notifyListeners();
      await speak(_lastErrorMessage!, preserveErrorState: true);
      return false;
    } finally {
      _isStartingListen = false;
    }
  }

  void _startListenTimeout({
    ValueChanged<String>? onFinalTranscript,
  }) {
    _cancelListenTimeout();
    _listenTimeoutTimer = Timer(listenTimeout + const Duration(seconds: 2), () async {
      if (_state != VoiceState.listening) return;
      await stopListening();
      if (_lastRecognizedText.trim().isNotEmpty) {
        onFinalTranscript?.call(_lastRecognizedText);
      } else {
        const timeoutMsg =
            'Listening timed out without detecting speech. Tap the microphone to try again.';
        _lastErrorMessage = timeoutMsg;
        _statusMessage = timeoutMsg;
        _state = VoiceState.error;
        notifyListeners();
        await speak(timeoutMsg, preserveErrorState: true);
      }
    });
  }

  void _cancelListenTimeout() {
    _listenTimeoutTimer?.cancel();
    _listenTimeoutTimer = null;
  }

  Future<void> stopListening() async {
    _cancelListenTimeout();
    _soundLevel = 0.0;
    if (_sttReady) {
      try {
        await _speechToText.stop();
      } catch (_) {}
    }
    if (_state == VoiceState.listening) {
      _state = VoiceState.idle;
      _statusMessage = _lastRecognizedText.isNotEmpty
          ? 'Captured voice input.'
          : null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelListenTimeout();
    super.dispose();
  }
}

/// InheritedNotifier exposing [VoiceService] across the widget tree.
class VoiceServiceScope extends InheritedNotifier<VoiceService> {
  const VoiceServiceScope({
    super.key,
    required VoiceService voiceService,
    required super.child,
  }) : super(notifier: voiceService);

  static VoiceService of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<VoiceServiceScope>();
    assert(scope != null, 'VoiceServiceScope not found in widget tree');
    return scope!.notifier!;
  }
}
