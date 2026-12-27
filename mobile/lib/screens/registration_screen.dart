import 'package:material_ui/material_ui.dart';

import '../core/constants/app_constants.dart';
import '../core/services/voice_service.dart';
import '../core/state/app_state.dart';
import '../widgets/accessible_button.dart';
import '../widgets/accessible_text_field.dart';

/// Accessible user registration screen connected to `POST /api/v1/auth/register`.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);

    if (appState.isAuthenticating) return;
    appState.clearAuthError();

    if (!_formKey.currentState!.validate()) {
      const validationMsg = 'Please review the registration form errors.';
      if (appState.isBlindMode) {
        await voice.speak(validationMsg, context: context);
      } else {
        voice.announceForTalkBack(context, validationMsg);
      }
      return;
    }

    final ok = await appState.register(
      fullName: _nameController.text,
      email: _emailController.text,
      phoneNumber: _phoneController.text.trim().isEmpty
          ? null
          : _phoneController.text.trim(),
      password: _passwordController.text,
    );

    if (!mounted) return;

    if (!ok) {
      final err =
          appState.authError ?? 'Registration failed. Please try again.';
      if (appState.isBlindMode) {
        await voice.speak(err, context: context);
      } else {
        voice.announceForTalkBack(context, err);
      }
      return;
    }

    if (appState.isBlindMode) {
      await voice.speak(
        'Account created for ${appState.userName ?? appState.userEmail}. Opening Home.',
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
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final appState = AppStateScope.of(context);
    final voice = VoiceServiceScope.of(context);
    final authError = appState.authError;

    return Scaffold(
      appBar: AppBar(title: const Text('Create Account')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Join VoiceMart AI',
                    style: textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Selected mode: ${appState.operatingMode.displayName}',
                  style: textTheme.bodyLarge,
                ),
                if (authError != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    label: 'Registration error: $authError',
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
                const SizedBox(height: 20),
                AccessibleTextField(
                  controller: _nameController,
                  label: 'Full Name',
                  hint: 'Aarav Sharma',
                  prefixIcon: Icons.person_outline_rounded,
                  textInputAction: TextInputAction.next,
                  onVoiceInput: () => voice.startListening(
                    onTranscript: (text) => _nameController.text = text,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().length < 2) {
                      return 'Enter your full name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                AccessibleTextField(
                  controller: _emailController,
                  label: 'Email Address',
                  hint: 'name@example.com',
                  keyboardType: TextInputType.emailAddress,
                  prefixIcon: Icons.email_outlined,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || !value.contains('@')) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                AccessibleTextField(
                  controller: _phoneController,
                  label: 'Phone Number (Optional)',
                  hint: '+91 98765 43210',
                  keyboardType: TextInputType.phone,
                  prefixIcon: Icons.phone_outlined,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return null;
                    }
                    final digits = value.replaceAll(RegExp(r'\D'), '');
                    if (digits.length < 7 || digits.length > 15) {
                      return 'Enter a valid phone number (7 to 15 digits)';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                AccessibleTextField(
                  controller: _passwordController,
                  label: 'Password',
                  hint: 'Min 8 characters with letters and numbers',
                  obscureText: true,
                  showPasswordToggle: true,
                  prefixIcon: Icons.lock_outline_rounded,
                  textInputAction: TextInputAction.next,
                  validator: (value) {
                    if (value == null || value.length < 8) {
                      return 'Password must be at least 8 characters';
                    }
                    if (!RegExp(r'[A-Za-z]').hasMatch(value) ||
                        !RegExp(r'\d').hasMatch(value)) {
                      return 'Include at least one letter and one number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                AccessibleTextField(
                  controller: _confirmController,
                  label: 'Confirm Password',
                  obscureText: true,
                  showPasswordToggle: true,
                  prefixIcon: Icons.lock_reset_rounded,
                  textInputAction: TextInputAction.done,
                  validator: (value) {
                    if (value != _passwordController.text) {
                      return 'Passwords do not match';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                if (appState.isAuthenticating)
                  Semantics(
                    liveRegion: true,
                    label: 'Creating account, please wait',
                    child: const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(),
                    ),
                  ),
                AccessibleButton(
                  label: appState.isAuthenticating
                      ? 'Creating Account...'
                      : 'Create Account',
                  icon: Icons.check_rounded,
                  onPressed: appState.isAuthenticating ? null : _register,
                ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'Already Have an Account? Sign In',
                  isPrimary: false,
                  onPressed: appState.isAuthenticating
                      ? null
                      : () {
                          if (Navigator.canPop(context)) {
                            Navigator.pop(context);
                          } else {
                            Navigator.pushReplacementNamed(
                              context,
                              AppConstants.routeLogin,
                            );
                          }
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
