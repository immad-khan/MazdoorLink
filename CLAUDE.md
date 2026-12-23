# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Get dependencies
flutter pub get

# Run on connected device / emulator
flutter run

# Run tests
flutter test

# Analyze code
flutter analyze

# Firestore rules tests (local emulator, see README.md)
npm --prefix test/firestore install
firebase emulators:exec --only firestore --project demo-mazdoorlink-visits "npm --prefix test/firestore test"

# Deploy backend
firebase deploy --only firestore:rules,firestore:indexes --project YOUR_PROJECT_ID
firebase deploy --only functions --project YOUR_PROJECT_ID
```

Copy `.env.example` to `.env` for local runs. `GROQ_API_KEY` may stay empty (voice then uses the local parser; tests need no keys). Other vars read by the code: `GROQ_MODEL` (default `openai/gpt-oss-120b`), `GOOGLE_TRANSLATE_API_KEY`, `SAFEPAY_PUBLIC_KEY` / `SAFEPAY_SECRET_KEY` / `SAFEPAY_ENV`, `TEXTBEE_API_KEY` / `TEXTBEE_DEVICE_ID`. Keys can also be supplied with `--dart-define`.

## Architecture

**MazdoorLink** — a bilingual (English/Urdu) Flutter app for booking **inspection visits** (fixed Rs. 500 fee, Cash or Safepay) from approved, online plumbers and electricians within 10 km. Firebase Authentication and Firestore back user profiles, `visit_requests`, and legacy repair `jobs` (read/complete only — rules deny creating new jobs). Cloud Functions (`firebase/functions/index.js`) send FCM chat notifications, expire unanswered visit requests on a schedule, and expose an email callable.

### State management

`AppController` (ChangeNotifier) holds global `role` (customer/worker/admin) and `locale` (en/ur). Wired through `AppScope` (InheritedNotifier) — accessed via `AppScope.of(context)` throughout widgets. Role and locale preferences are persisted with SharedPreferences.

### Routing

All routes defined in `AppRoutes` class (`lib/screens/mazdoor_flow.dart`, a very large file that also hosts auth, dashboards, and legacy repair screens). Uses `onGenerateRoute` with custom page transitions (fade + slide). Routes are keyed by role:

- **Entry/auth**: `/` (welcome) → `/login`, `/signup`, `/admin/login`
- **Customer**: `/customer/home` → `/customer/workers` → `/customer/worker-public-profile` → `/customer/request-visit` → `/shared/visits`; legacy repairs: `/shared/history` → `/customer/tracking`, `/customer/rating`
- **Worker**: `/worker/onboarding` → `/worker/verification` → `/worker/document-upload` → `/worker/biometric-verification` → `/worker/dashboard` → `/worker/earnings`, `/worker/income`, `/worker/voice-navigation`
- **Shared**: `/shared/visits`, `/shared/chat`, `/shared/conversation`, `/shared/history`, `/shared/settings`, `/shared/profile-management`, `/shared/privacy-settings`, `/shared/notification-preferences`
- **Support**: `/customer/support`, `/worker/support`
- **Admin**: `/admin/dashboard`

### Key files

| File | Purpose |
|------|---------|
| `lib/app_state.dart` | `AppController` + `AppScope` (global role/locale state) |
| `lib/app_theme.dart` | Custom teal/amber Material 3 theme, WorkSans font, text styles |
| `lib/screens/mazdoor_flow.dart` | Routes (`AppRoutes`/`buildRoute`), navigation, auth, worker dashboard, legacy repair screens (~11k lines) |
| `lib/screens/auth_screen.dart` | Sign-in/sign-up forms (customer + worker) |
| `lib/screens/request_visit_screen.dart` | Customer visit request form (address, date/time, Cash/Safepay, Rs. 500 fee) |
| `lib/screens/visit_requests_screen.dart` | Customer/worker visit lists and status actions |
| `lib/screens/customer_home_screen.dart`, `worker_directory_screen.dart`, `worker_public_profile_screen.dart` | Browse online approved workers within 10 km and view profiles |
| `lib/l10n/app_localizations.dart` | Custom localization (en/ur), 128 keys per locale — NOT using Flutter's intl codegen |
| `lib/data/mock_data.dart` | Trade categories (plumber/electrician only), `kVisitFeePkr` (500), `kMaxWorkerDistanceKm` (10), Firestore worker directory model |
| `lib/data/visit_request.dart`, `lib/services/visit_repository.dart` | Visit model/validation and CRUD + status changes on `visit_requests` |
| `lib/services/workers_service.dart` | Worker directory queries, presence heartbeat, messaging, ratings, favourites |
| `lib/services/voice_assistant_service.dart` | Hybrid voice assistant: platform STT (`speech_to_text`), optional Groq intent interpretation with local fallback, TTS |
| `lib/services/voice_intent_parser.dart` | Local rule-based command parser (fallback when Groq is unconfigured/fails) |
| `lib/services/speech_service.dart` | Thin Urdu capture wrapper over `VoiceAssistantService` used by voice settings |
| `lib/services/translation_service.dart` | Real EN↔UR translation: Google Cloud Translation v2 (if key set) → GTX endpoint → MyMemory, with caching |
| `lib/services/notification_service.dart` | Real FCM setup: permission, foreground/background/tap handlers, token storage on the user doc |
| `lib/services/safepay_service.dart` | Safepay checkout session creation for the visit fee |
| `lib/services/location_service.dart`, `cloudinary_service.dart`, `sms_service.dart`, `smtp_service.dart` | GPS/distance, image uploads, TextBee SMS, Gmail SMTP email |
| `lib/widgets/voice_access_layer.dart`, `auth_voice_form_sheet.dart` | App-wide floating mic (dictation + commands; passwords excluded) and voice-filled auth forms |
| `firebase/functions/index.js` | FCM chat notifications, scheduled expiry of unanswered visit requests, `sendEmail` callable |

### UI patterns

- **`MzScaffold`** — shared wrapper with app bar (optional back button), max-width container (430px), and `RoleBottomNav` (4 tabs with central mic button)
- **Bilingual helper**: `bilingual(context, en, ur)` reads `AppScope.isUrdu` to pick text
- **RTL**: `Directionality` set from `AppController.isUrdu` at the scaffold level
- **Voice overlay**: `VoiceOverlaySheet` bottom sheet with animated wave bars; commands are interpreted by Groq when `GROQ_API_KEY` is configured, otherwise by the local parser. Sensitive text (passwords, CNIC, email/phone, 10+ digits) is never sent to Groq.
- **Chat screen** (with auto-translation), **worker earnings dashboard**, **admin dashboard**, **booking history** are standalone screens in `lib/screens/`

### Testing

Run `flutter test` for Dart and widget tests. See the README for the Firestore emulator tests.

### Dependencies

See `pubspec.yaml` — highlights: `firebase_core` / `firebase_auth` / `cloud_firestore` / `firebase_storage` / `firebase_messaging`, `speech_to_text` + `flutter_tts` (voice), `http` (Groq, translation, Safepay, Cloudinary, SMS), `flutter_dotenv` (`.env` / `--dart-define` keys), `google_maps_flutter` + `geolocator` (maps/location), `image_picker` + `cross_file` (uploads), `mailer` (SMTP), `shared_preferences`, `flutter_localizations` + `intl`, `url_launcher`, `crypto`, `cupertino_icons`.

> Historical docs: `code_snippets.md`, `latex/scd/` (FYP chapters), `docs/*.drawio`, and `.kiro/specs/urdu-mojibake-fix/` predate the inspection-visit pivot and the Groq voice integration — see the notes in those files/folders before citing them as current.
