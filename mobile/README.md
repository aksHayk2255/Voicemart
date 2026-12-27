# VoiceMart AI — Mobile Application (Flutter)

Android-targeted Flutter foundation built with Material Design 3 and accessibility-first architecture.

## Operating Modes

1. **Blind Accessibility Mode:** Voice-first layout with high-contrast colors, large touch targets, automatic TTS summaries, speech recognition dock, and Android TalkBack semantics.
2. **Regular Shopping Mode:** Conventional visual Material 3 shopping interface with optional voice search.

## Screens (Phase 2)

- Splash Screen (`/`)
- Welcome Screen (`/welcome`)
- Accessibility Mode Selection (`/mode-selection`)
- Login Screen (`/login`)
- Registration Screen (`/register`)
- Home Screen — Regular & Blind Accessibility Modes (`/home`)
- Voice Assistant Screen (`/voice-assistant`)
- Product Search Results (`/search`)
- Shopping Plan Screen (`/shopping-plan`)
- Product Details Screen (`/product-details`)
- Cart Screen (`/cart`)
- Checkout Screen (`/checkout`)
- Order Confirmation Screen (`/order-confirmation`)
- Order History Screen (`/order-history`)
- Settings Screen (`/settings`)

## Commands

```bash
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```
