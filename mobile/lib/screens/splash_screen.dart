import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';

/// Initial splash screen with subtle branded introduction animation.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.autoNavigate = true});

  /// Allows widget tests to inspect the splash view without triggering timers.
  final bool autoNavigate;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  bool _bootstrapped = false;
  Timer? _navTimer;
  late final AnimationController _animController;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );
    _scaleAnimation = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward();
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bootstrapped) {
      _bootstrapped = true;
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    final appState = AppStateScope.of(context);
    final voiceService = VoiceServiceScope.of(context);

    await appState.initialize();
    await voiceService.initialize(
      speechRate: appState.speechRate,
      pitch: appState.speechPitch,
      language: appState.speechLanguage,
      voiceOutputEnabled: appState.voiceOutputEnabled,
    );

    unawaited(appState.refreshBackendHealth());

    if (appState.isBlindMode && appState.autoSpeakScreens && mounted) {
      unawaited(
        voiceService.speak(
          'Welcome to VoiceMart AI. Loading your shopping workspace.',
          context: context,
        ),
      );
    }

    if (!widget.autoNavigate || !mounted) return;

    _navTimer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      final String nextRoute;
      if (appState.isAuthenticated) {
        nextRoute = AppConstants.routeHome;
      } else if (appState.onboardingComplete) {
        nextRoute = AppConstants.routeLogin;
      } else {
        nextRoute = AppConstants.routeWelcome;
      }
      Navigator.pushReplacementNamed(context, nextRoute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: ScaleTransition(
                scale: _scaleAnimation,
                child: Semantics(
                  label:
                      'VoiceMart AI. Voice-first AI shopping assistant. Initializing application.',
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 52,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        AppConstants.appName,
                        style: textTheme.headlineLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        AppConstants.appTagline,
                        style: textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      const SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(strokeWidth: 3.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
