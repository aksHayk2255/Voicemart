/// Backend-aligned user, preference, and JWT session models.
class UserPreferencesDto {
  const UserPreferencesDto({
    required this.operatingMode,
    required this.preferredLanguage,
    required this.speechRate,
    required this.voiceFeedbackEnabled,
    required this.autoSpeakScreens,
    required this.highContrastEnabled,
    required this.themeMode,
  });

  final String operatingMode;
  final String preferredLanguage;
  final double speechRate;
  final bool voiceFeedbackEnabled;
  final bool autoSpeakScreens;
  final bool highContrastEnabled;
  final String themeMode;

  factory UserPreferencesDto.fromJson(Map<String, dynamic> json) {
    return UserPreferencesDto(
      operatingMode:
          json['operating_mode'] as String? ?? 'blind_accessibility',
      preferredLanguage: json['preferred_language'] as String? ?? 'en-IN',
      speechRate: (json['speech_rate'] as num?)?.toDouble() ?? 0.5,
      voiceFeedbackEnabled: json['voice_feedback_enabled'] as bool? ?? true,
      autoSpeakScreens: json['auto_speak_screens'] as bool? ?? true,
      highContrastEnabled: json['high_contrast_enabled'] as bool? ?? true,
      themeMode: json['theme_mode'] as String? ?? 'system',
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    this.phoneNumber,
    required this.isActive,
    required this.isVerified,
    this.preference,
  });

  final String id;
  final String email;
  final String fullName;
  final String? phoneNumber;
  final bool isActive;
  final bool isVerified;
  final UserPreferencesDto? preference;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final prefJson = json['preference'];
    return UserProfile(
      id: json['id']?.toString() ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      phoneNumber: json['phone_number'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      isVerified: json['is_verified'] as bool? ?? false,
      preference: prefJson is Map<String, dynamic>
          ? UserPreferencesDto.fromJson(prefJson)
          : null,
    );
  }
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.tokenType,
    required this.expiresIn,
    required this.user,
  });

  final String accessToken;
  final String tokenType;
  final int expiresIn;
  final UserProfile user;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      accessToken: json['access_token'] as String? ?? '',
      tokenType: json['token_type'] as String? ?? 'bearer',
      expiresIn: (json['expires_in'] as num?)?.toInt() ?? 3600,
      user: UserProfile.fromJson(
        json['user'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }
}
