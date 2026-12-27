import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../widgets/accessible_button.dart';
import '../widgets/accessible_text_field.dart';
import '../widgets/mode_badge.dart';

/// Accessible Login screen connected to `POST /api/v1/auth/login`.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    if (appState.isAuthenticating) return;
    appState.clearAuthError();

    if (!_formKey.currentState!.validate()) {
      const validationMsg = 'Please fix the highlighted login fields.';
      if (appState.isBlindMode) {
        await voice.speak(validationMsg, context: context);
      } else {
        voice.announceForTalkBack(context, validationMsg);
      }
      return;
    }

    final ok = await appState.login(
      email: _emailController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;

    if (!ok) {
      final err = appState.authError ?? 'Sign in failed. Please try again.';
      if (appState.isBlindMode) {
        await voice.speak(err, context: context);
      } else {
        voice.announceForTalkBack(context, err);
      }
      return;
    }

    if (appState.isBlindMode) {
      await voice.speak(
        'Signed in as ${appState.userName ?? appState.userEmail}. Opening Home.',
        context: context,
      );
    }

    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppConstants.routeHome,
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final voice = VoiceServiceScope.of(context);
    final authError = appState.authError;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign In'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Welcome Back',
                        style: textTheme.headlineMedium,
                      ),
                    ),
                    const ModeBadge(),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Sign in to your VoiceMart AI account to sync preferences and restore sessions.',
                  style: textTheme.bodyLarge,
                ),
                if (authError != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    label: 'Authentication error: $authError',
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: scheme.error),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: scheme.onErrorContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              authError,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onErrorContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                AccessibleTextField(
                  controller: _emailController,
                  label: 'Email Address',
                  hint: 'name@example.com',
                  keyboardType: TextInputType.emailAddress,
                  prefixIcon: Icons.email_outlined,
                  textInputAction: TextInputAction.next,
                  onVoiceInput: () => voice.startListening(
                    onTranscript: (text) {
                      _emailController.text =
                          text.replaceAll(' ', '').toLowerCase();
                    },
                  ),
                  validator: (value) {
                    if (value == null || !value.contains('@')) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                AccessibleTextField(
                  controller: _passwordController,
                  label: 'Password',
                  hint: 'Enter your password',
                  obscureText: true,
                  showPasswordToggle: true,
                  prefixIcon: Icons.lock_outline_rounded,
                  textInputAction: TextInputAction.done,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Enter your password';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                if (appState.isAuthenticating)
                  Semantics(
                    liveRegion: true,
                    label: 'Signing in, please wait',
                    child: const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(),
                    ),
                  ),
                AccessibleButton(
                  label: appState.isAuthenticating ? 'Signing In...' : 'Sign In',
                  icon: Icons.login_rounded,
                  semanticHint: 'Submits your email and password to sign in',
                  onPressed: appState.isAuthenticating ? null : _submit,
                ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'Create New Account',
                  icon: Icons.person_add_alt_1_rounded,
                  isPrimary: false,
                  onPressed: appState.isAuthenticating
                      ? null
                      : () => Navigator.pushNamed(
                            context,
                            AppConstants.routeRegister,
                          ),
                ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'Continue as Guest',
                  isPrimary: false,
                  onPressed: appState.isAuthenticating
                      ? null
                      : () {
                          Navigator.pushNamedAndRemoveUntil(
                            context,
                            AppConstants.routeHome,
                            (route) => false,
                          );
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
