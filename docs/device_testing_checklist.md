# VoiceMart AI — Physical Android Device Testing Checklist (Phase 4)

Use this checklist to verify real TalkBack focus, live microphone speech recognition, and TTS audio on a physical Android phone (automated Flutter tests use mocks and cannot verify hardware audio).

## Prerequisites

1. Enable **USB Debugging** on your Android phone (`Settings → Developer options → USB debugging`) and connect via USB.
2. Verify device visibility:
   ```powershell
   flutter devices
   ```
3. Launch VoiceMart AI on the connected device:
   ```powershell
   cd c:\Users\aksha\Desktop\voicemartapp\VoiceMart-AI\mobile
   flutter run -d <DEVICE_ID>
   ```

---

## Checklist

### 1. Enable TalkBack
- On the Android phone, open **Settings → Accessibility → TalkBack** and toggle **Use TalkBack** ON (or hold both Volume keys for 3 seconds if the shortcut is enabled).
- Confirm TalkBack announces elements when touched and advances focus on swipe-right.

### 2. Navigate Application Using TalkBack Gestures & Verify Focus Order
- **Swipe Right / Left:** Move cleanly from the AppBar title → Cart (`"Shopping Cart, 0 items, button"`) → Settings → Mode badge → Main heading → Action buttons → Bottom Voice Command Bar.
- **Double-Tap:** Activate focused buttons (`Start Shopping`, `Blind Accessibility Mode`, `Continue as Guest`, `Start Voice Shopping`).
- **Two-Finger Scroll:** Verify long screens (`Settings`, `Product Details`, `Shopping Plan`) scroll smoothly without losing focus or clipping text.
- **Verify:** No unlabeled icon-only buttons, no duplicate double-reading of TTS + TalkBack simultaneously.

### 3. Test Microphone Permission
- On `Home` (Blind Mode) or `Voice Assistant`, swipe to **Tap Microphone to Speak** and double-tap.
- Verify Android prompts for **Allow VoiceMart AI to record audio** (`RECORD_AUDIO`).
- Grant **"While using the app"**.
- Confirm status transitions from `Idle` → `Listening` with pulsing microphone feedback.

### 4. Test English India (`en-IN`) Speech Recognition
- Open **Settings → Voice & Speech → Speech Language** and verify **English (India)** (`en-IN`) is selected.
- Open **Voice Assistant**, tap the microphone, and speak clearly:
  1. `"I need a chair, table and lamp under ten thousand rupees"`
  2. `"Search for laptops"`
  3. `"Show cheaper alternatives"`
  4. `"Change the chair"`
  5. `"Remove the table"`
  6. `"Repeat my shopping plan"`
  7. `"Tell me the total"`
- Verify partial words appear in real time and the spoken response reads automatically without overlapping TalkBack.

### 5. Test Hindi (`hi-IN`) Speech Recognition (If Language Packs Available)
- Open **Settings → Speech Language** and switch to **Hindi (India)** (`hi-IN`).
- Tap **Test Spoken Voice** to verify Hindi TTS engine voice output.
- In **Voice Assistant**, tap the microphone and speak Hindi/Hinglish phrases supported by Google Speech Services (ensure offline/online `hi-IN` pack is installed in Android **Settings → System → Languages & input → On-device speech recognition / Google TTS**).

### 6. Test Spoken Product Details
- Open **Browse & Search** (or a product from the **Shopping Plan**) and open **Product Details**.
- Double-tap **Read Product Details Aloud**.
- Confirm price, rating, availability, description, features, and specifications are spoken clearly.
- Double-tap **Add to Cart** and verify spoken confirmation + updated Cart badge count.

### 7. Test Cart and Checkout
- Open **Cart** (`"Shopping Cart, X items"`).
- Swipe through each item: verify unit price, line total, `Decrease quantity`, `Quantity`, `Increase quantity`, and `Remove` are separate focus stops.
- Double-tap `Increase quantity` and verify the updated quantity and total are spoken.
- Double-tap **Proceed to Checkout**.
- Verify Order Summary, Delivery Details fields, **Read Order Summary Aloud**, **Cash on Delivery**, and **Simulated Online Payment** radio options announce selected/unselected state cleanly.

### 8. Verify Order Confirmation Announcements
- Double-tap **Place Demo Order**.
- Confirm **Order Confirmation** announces the Order ID, total amount, and payment method automatically in Blind Accessibility Mode, and **Read Order Confirmation Aloud** replays it cleanly.

### 9. Test With Microphone Permission Denied
- Open Android **App Info → VoiceMart AI → Permissions → Microphone** and choose **Don't allow**.
- Re-open **Voice Assistant** and tap **Tap Microphone to Speak**.
- Verify status enters **Error** (`Status: Error`), displays and speaks a clear permission-denied explanation without crashing, and **Type shopping command** + quick chips still complete a full order end-to-end.

### 10. Test With Voice Output Disabled
- Open **Settings → Voice & Speech** and toggle **Voice Output (TTS)** OFF.
- Navigate across **Home**, **Shopping Plan**, **Cart**, and **Checkout**.
- Verify `flutter_tts` stays silent while TalkBack (`SemanticsService.sendAnnouncement` and standard TalkBack focus labels) still communicates all navigation, quantities, and totals cleanly.

### 11. Test Large Display / Font Size
- In Android **Settings → Display → Display size and text**, set **Font size** to **Largest** (`~2.0x`).
- Inspect **Home**, **Shopping Plan**, **Cart**, **Checkout**, **Order History**, and **Settings** to confirm zero clipped buttons or horizontal overflow.
