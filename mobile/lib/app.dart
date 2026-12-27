import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/navigation/app_router.dart';
import 'core/services/voice_service.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_theme.dart';

/// Root Material 3 application widget for VoiceMart AI.
class VoiceMartApp extends StatefulWidget {
  const VoiceMartApp({
    super.key,
    this.appState,
    this.voiceService,
    this.initialRoute = AppConstants.routeSplash,
  });

  final AppState? appState;
  final VoiceService? voiceService;
  final String initialRoute;

  @override
  State<VoiceMartApp> createState() => _VoiceMartAppState();
}

class _VoiceMartAppState extends State<VoiceMartApp> {
  late final AppState _appState;
  late final VoiceService _voiceService;
  late final bool _ownsAppState;
  late final bool _ownsVoiceService;

  @override
  void initState() {
    super.initState();
    _ownsAppState = widget.appState == null;
    _ownsVoiceService = widget.voiceService == null;
    _appState = widget.appState ?? AppState();
    _voiceService = widget.voiceService ?? VoiceService();
  }

  @override
  void dispose() {
    if (_ownsAppState) _appState.dispose();
    if (_ownsVoiceService) _voiceService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      appState: _appState,
      child: VoiceServiceScope(
        voiceService: _voiceService,
        child: AnimatedBuilder(
          animation: _appState,
          builder: (context, _) {
            final bool highContrast = _appState.isBlindMode;
            return MaterialApp(
              title: AppConstants.appName,
              debugShowCheckedModeBanner: false,
              themeMode: _appState.themeMode,
              theme: AppTheme.light(highContrastMode: highContrast),
              darkTheme: AppTheme.dark(highContrastMode: highContrast),
              initialRoute: widget.initialRoute,
              onGenerateInitialRoutes: (String initialRouteName) {
                return [
                  AppRouter.onGenerateRoute(
                    RouteSettings(name: initialRouteName),
                  ),
                ];
              },
              onGenerateRoute: AppRouter.onGenerateRoute,
            );
          },
        ),
      ),
    );
  }
}
