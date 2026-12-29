# Flutter & VoiceMart AI Release ProGuard / R8 Keep Rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class com.voicemart.ai.voicemart_ai.** { *; }

# Keep Tink / EncryptedSharedPreferences & Google Play Core optional refs clean under R8
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
-dontwarn com.google.android.play.core.**
