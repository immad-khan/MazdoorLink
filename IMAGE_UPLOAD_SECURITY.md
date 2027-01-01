# MazdoorLink CNIC Upload — Options & Implementation

## The two problems

1. **Storage abuse**: the app originally signed Cloudinary uploads with an API secret embedded in the Flutter APK. Anyone could extract it and upload arbitrary files until the quota was exhausted. Every CNIC picker also only checked file size — no content check at all.
2. **Manual shrinking**: a hard `100 KB` limit rejected almost every real phone photo, forcing users to resize images by hand before signup.

## Three solution options

### Option 1 — Client-side checks only
Keep direct client → Cloudinary uploads, add magic-byte checks, CNIC aspect-ratio check, and `image_picker` auto-resize/compression.

- **Pros**: ~1 day, no backend work, fixes the UX pain immediately.
- **Cons**: does *not* stop a determined attacker; secret still in the APK; a random 1.6:1 photo passes.
- **Verdict**: necessary first filter, not sufficient.

### Option 2 — Client auto-compression + Cloudinary server-side controls
Option 1 + unsigned upload presets with dashboard-enforced folder/formats/size/transformation, plus quota alerts.

- **Pros**: users never shrink anything; every stored file is bounded; secret removed from the app.
- **Cons**: still no *content* verification — any real image can be uploaded as "CNIC".
- **Verdict**: implemented as the baseline.

### Option 3 — Server-side OCR + automatic deletion (implemented)
Google Cloud Vision `DOCUMENT_TEXT_DETECTION` (English + Urdu) in a Firebase Function that:
- verifies CNIC keywords on the card plus a 13-digit CNIC number,
- cross-checks that number against the 13-digit number entered at signup,
- writes an immutable audit record to `users/{uid}/cnicChecks/{side}`,
- **deletes rejected images from Cloudinary immediately** so junk never consumes storage,
- runs automatically from a Firestore trigger for *every* signup/edit path (bypass-proof), plus an authenticated callable for instant feedback in logged-in screens.

- **Pros**: genuinely checks the image contents, closes the secret leak, bounds storage.
- **Cons**: requires enabling Cloud Vision + deploying functions; ~$1.50 / 1,000 images; OCR can false-reject blurry photos (user simply retakes).
- **Verdict**: **this is what "truly check if the image is CNIC" requires**, together with admin review.

> **Honest limitation**: OCR verifies that the text/structure of a Pakistani CNIC is present and matches the typed CNIC number. It cannot detect a physically forged/photoshopped card with real-looking text. That is why `admin_worker_registrations_tab.dart` still shows both images and lets an admin approve or reject, now with the OCR result badge next to them.

## Implemented architecture

```
Phone: pick → auto-resize/compress → magic bytes + size + ratio check
   ↓  unsigned upload preset (no API secret in app)
Cloudinary: preset enforces folder, formats, max size, w_1600,q_auto,f_jpg
   ↓  users/{uid} gets idFrontUrl / idBackUrl
Firestore trigger (reviewSubmittedCnicImages) → Cloud Vision OCR (en + ur)
   ├─ PASS → cnicChecks/{side}: ok=true → admin reviews visually
   └─ FAIL → cnicChecks/{side}: ok=false + reason → DELETE from Cloudinary
```

### Files

| File | Change |
| --- | --- |
| `firebase/functions/cnicOcr.js` | **New** Vision OCR + `evaluateCnicOcr` (English/Urdu signals, Urdu/Arabic digit normalization, 13-digit number cross-check), `verifyCnicImage` callable (auth + rate limit), `reviewSubmittedCnicImages` Firestore trigger, signed Cloudinary `destroy` for rejected assets. |
| `firebase/functions/index.js`, `package.json`, `package-lock.json` | Registers the functions and adds `@google-cloud/vision`. |
| `firebase/functions/cnicOcr.test.js` | **New** Node tests for the evaluator and Cloudinary URL/public-id parsing (10 tests pass). |
| `lib/services/cloudinary_service.dart` | **Removed embedded API secret**; unsigned uploads with a preset per purpose folder; 10 MB ceiling + magic-byte guard. |
| `lib/services/cnic_ocr_service.dart` | **New** Flutter client for the `verifyCnicImage` callable (uses existing `http` + Firebase ID token). |
| `lib/screens/worker_verification_screen.dart`, `lib/screens/profile_management_screen.dart` | Call OCR before saving re-verification / profile changes; reject bad images immediately. |
| `lib/screens/admin_worker_registrations_tab.dart` | Shows live OCR status badge and failure reasons beside the CNIC images. |
| `firestore.rules` | `users/{uid}/cnicChecks` is server-write-only; clients cannot spoof `cnicOcrStatus`. |
| `lib/services/image_upload_service.dart`, `test/image_upload_service_test.dart` | Client-side auto-compression + first-filter validation (from Option 2). |

### Upload settings by purpose (no manual shrinking)

| Purpose | Pick resize | Quality | Post-compress cap | Cloudinary folder | Preset |
| --- | --- | --- | --- | --- | --- |
| CNIC front/back | 1600×1200 | 75 | 1 MB | `mazdoorlink/cnic` | `mazdoorlink_cnic` |
| Profile pic | 800×800 | 80 | 512 KB | `mazdoorlink/profile` | `mazdoorlink_profile` |
| Certificate | 1600×1200 | 75 | 2 MB | `mazdoorlink/certificates` | `mazdoorlink_certificates` |
| Payment receipt | 1600×1200 | 75 | 2 MB | `mazdoorlink/payments` | `mazdoorlink_payments` |
| Visit photo | 1280×1280 | 80 | 1 MB | `mazdoorlink/visits` | `mazdoorlink_visits` |

The `100 KB` rule is gone. A typical phone photo of a CNIC compresses to ~200–500 KB, and the Cloudinary preset optimizes it further.

## Deployment checklist (required before the app works)

1. **Rotate the leaked Cloudinary API secret** in Cloudinary → Settings → Access keys, and delete the old key.
2. **Enable Cloud Vision API** in Google Cloud Console for project `mazdoorlink-30879` and set a billing budget/alert.
3. **Set the Cloudinary secret for Functions**:
   ```bash
   firebase functions:secrets:set CLOUDINARY_API_SECRET
   ```
   (enter the new API secret; used only by Cloud Functions to delete rejected images).
4. **Create unsigned upload presets** in Cloudinary → Settings → Upload → Upload presets, one per folder name in the table above (`mazdoorlink_cnic`, `mazdoorlink_profile`, `mazdoorlink_certificates`, `mazdoorlink_payments`, `mazdoorlink_visits`, `mazdoorlink_misc`), each with:
   - **Unsigned** mode
   - `Folder`: matching folder (`mazdoorlink/cnic`, etc.)
   - `Allowed formats`: `jpg, png, webp`
   - `Max file size`: `2 MB`
   - **Incoming transformation**: `w_1600,h_1200,c_limit,q_auto,f_jpg` (for `mazdoorlink_profile`: `w_800,h_800,c_limit,q_auto,f_jpg`)
   - Enable **Strict transformations** in Settings → Security, and set a **monthly usage limit / alert**.
5. **Deploy**:
   ```bash
   cd firebase/functions && npm install
   firebase deploy --only functions,firestore:rules
   ```
6. **Test**: sign up with a real CNIC front/back and with a random photo; check `users/{uid}/cnicChecks` in Firestore and Cloudinary Media Library (rejected photo should be deleted).

## Testing

```bash
# Backend OCR logic (works in Node 20+)
cd firebase/functions && npm install && node --test cnicOcr.test.js

# Flutter client validation
flutter pub get
flutter test test/image_upload_service_test.dart
flutter analyze
```
