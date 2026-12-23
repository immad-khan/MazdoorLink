# MazdoorLink

MazdoorLink is a bilingual English/Urdu Flutter app backed by Firebase. New customer bookings are **inspection visits only**, not bookings for repair work.

## Visit workflow

- **Customer:** Home → Plumber or Electrician → online approved workers in that category within **10 km** → worker profile → **Request a Visit**. The customer enters an address, preferred date/time, optional photos/note, and chooses **Cash** or **Safepay** for the standard **Rs. 500** visit fee. The request goes only to that worker. Visit status is visible under **Visits**.
- **Worker:** Dashboard → go online (requires location enabled) and open **Visit Requests** to accept or decline the proposed time, cancel a confirmed visit, or mark it complete. **Accept new visit requests** can be turned off without cancelling existing requests.
- Every inspection visit has a fixed **Rs. 500** visit fee (`visit_requests`, separate from legacy repair `jobs`), supporting **Cash** on visit or **Safepay** online checkout, with a 2% platform commission recorded on completion. Only the customer, assigned worker, and admins can read a visit record.

## Rollout

Deploy the updated Firestore rules and indexes to your Firebase project and wait for the indexes to finish building before releasing the app:

```sh
firebase deploy --only firestore:rules,firestore:indexes --project YOUR_PROJECT_ID
```

The rules stop old clients from creating repair jobs. Existing repair bookings remain accessible under **Repair Bookings** or **Repair booking history** and can still be completed. No data migration is required: past job records and old `skills` fields are left untouched. The app no longer reads or writes skill catalogs. Approved workers who haven't set visit availability are accepting requests by default.

Deploy Cloud Functions separately — they send FCM chat notifications, expire unanswered visit requests on a schedule, and expose an email callable (`firebase/functions/index.js`):

```sh
firebase deploy --only functions --project YOUR_PROJECT_ID
```

## Voice access

A floating microphone is available throughout the app, including welcome, sign-in, and sign-up. Focus a text field and tap the mic to dictate at the cursor; with no text field focused, it listens for supported app commands such as **“open visits,” “find a plumber,” “show earnings,”** and **“open settings.”** Spoken email addresses and common spoken digits are normalized for email, phone, and CNIC inputs. Password fields deliberately do not accept voice dictation.

Speech recognition uses the platform speech service through `speech_to_text`. The mic sheet lets users choose Urdu or English independently of the app's display language, and the choice carries across mic surfaces for the session. Urdu requests prefer Pakistani Urdu and never silently switch to English. Urdu availability still depends on the device/browser speech service and its installed language pack. Android requests microphone permission at runtime; web speech recognition generally needs a secure browser context and may need network access.

Command interpretation is **hybrid** (`lib/services/voice_assistant_service.dart`):

- **No key configured (default):** commands are parsed locally by the rule-based `VoiceIntentParser` (`lib/services/voice_intent_parser.dart`). Nothing is sent to a model, and no custom model or training is required. This is also how the tests run.
- **Groq configured:** if `GROQ_API_KEY` is set (via `.env` or `--dart-define=GROQ_API_KEY=…`, model from `GROQ_MODEL`, default `openai/gpt-oss-120b`), the recognized command text is sent to Groq so flexible phrasing can be understood. The model's reply is only accepted if it names an allowlisted intent (admin intents additionally require the admin role); on timeout (8s), error, or an unrecognized intent, the app falls back to the local parser. The UI discloses when Groq is enabled ("command text is sent for interpretation"). As a safeguard, text that looks sensitive — passwords/secrets, CNIC, email, or phone terms, an `@`, or 10+ digits — is **never** sent to Groq and is handled locally only.

Voice currently navigates and dictates; payments, account changes, and other sensitive submissions still require the normal review/confirmation flow.

> ⚠️ The Flutter client loads `.env` as a bundled asset, so a key placed there is extractable from distributed builds. The direct-client Groq call is for local prototyping only — in production, route model requests through a server-side proxy instead of shipping a private API key in the app.

## Run and test locally

With Flutter installed and a local `.env` file in the repository root (an empty file is enough for the unit and widget tests):

```sh
flutter pub get
flutter test
flutter run
```

The Firestore rules tests use a local emulator, not production data. With Node.js and the Firebase CLI installed:

```sh
npm --prefix test/firestore install
firebase emulators:exec --only firestore --project demo-mazdoorlink-visits "npm --prefix test/firestore test"
```
