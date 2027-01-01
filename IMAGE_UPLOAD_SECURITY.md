# MazdoorLink CNIC Upload — Options & Implementation

## The two problems

1. **Storage abuse**: `CloudinaryService` signs uploads inside the Flutter app using an embedded API secret. Anyone can decompile the APK, take the secret, and upload arbitrary files until the Cloudinary quota is exhausted. Even without the secret, the app itself accepts any gallery image for CNIC with no content check.
2. **Manual shrinking**: a hard `100 KB` limit on CNIC/profile picks rejects normal phone photos. Users have to resize images by hand before signup, which hurts conversion.

## Three solution options

### Option 1 — Client-side checks only (quick patch)
Keep direct client → Cloudinary uploads, add MIME/magic-byte checks, a CNIC aspect-ratio check, and `image_picker` auto-resize/compression.

- **Pros**: ~1 day, no backend work, solves the user-experience problem immediately.
- **Cons**: *Does not* stop a determined attacker. A rooted device or modified APK can bypass any Dart check, and the API secret is still in the binary. A random photo of a landscape that happens to be 1.6:1 still passes.
- **Verdict**: necessary, but not sufficient on its own.

### Option 2 — Client auto-compression + Cloudinary server-side controls (recommended baseline)
Everything in Option 1 **plus**:
- Signed uploads restricted to a `mazdoorlink/cnic` folder with a server-side `transformation` (`w_1600,q_auto,f_jpg`) so Cloudinary re-encodes and caps the stored size.
- Upload `tags` (`cnic,pending-review`) and Cloudinary **Upload Presets / strict mode / folder quotas / rate limits** configured in the dashboard.
- Hard 10 MB pre-upload ceiling and magic-byte guard inside `CloudinaryService`.
- Existing admin human review (`admin_worker_registrations_tab.dart`) is the actual CNIC-content check.

- **Pros**: users never shrink images manually; storage per image is bounded; casual junk uploads are rejected before they cost storage; human review already exists.
- **Cons**: the embedded API secret is still a real risk if the app is distributed publicly.
- **Verdict**: best immediate course of action; ship this now.

### Option 3 — Server-side signed/unsigned uploads via Cloud Functions + OCR (strongest)
Remove `_apiSecret` from the Flutter app completely:
- Add a Firebase Callable Function `requestUploadSignature` that checks `FirebaseAuth` + App Check + per-user rate limit in Firestore, then returns a short-lived signature (or use an **unsigned upload preset** with `allowed_formats: ["jpg", "png", "webp"]`, `max_image_width`, `quality`, `folder: "mazdoorlink/cnic"`).
- Optionally add a Cloud Function triggered on `upload` (or Cloudinary webhook) that runs OCR (e.g. Google Vision / Tesseract) to check for CNIC-like text and a 13-digit number, and deletes uploads that fail.
- Keep admin review as the final authority.

- **Pros**: closes the decompiled-secret hole; real deduplication/quota/rate limits per user; OCR can auto-reject non-CNIC images.
- **Cons**: needs backend deployment, OCR cost, and false-rejects on blurred/Urdu CNICs if OCR thresholds are too strict.
- **Verdict**: do this right after Option 2 before public release. **True "only a real CNIC" detection requires OCR or a human** — pixel heuristics alone can only catch obviously wrong images.

## Recommended course (implemented in this branch)

Option 2 now, structured so Option 3 can be dropped in by replacing one method (`CloudinaryService.uploadImageWithOptions`).

### What changed

| File | Change |
| --- | --- |
| `lib/services/image_upload_service.dart` | **New** central pipeline: Camera/Gallery chooser, `image_picker` auto-resize + quality per `UploadPurpose`, magic-byte detection, dimension + CNIC aspect-ratio checks, size caps. |
| `lib/services/cloudinary_service.dart` | Added `uploadImageWithOptions` with folder + server-side `transformation` + tags, 10 MB hard ceiling and magic-byte guard; documented secret risk. |
| `lib/screens/auth_screen.dart`, `lib/screens/mazdoor_flow.dart` | Signup CNIC front/back, profile, certificate and payment receipt now go through the pipeline; removed 100 KB manual-shrink errors. |
| `lib/screens/worker_verification_screen.dart`, `lib/screens/profile_management_screen.dart`, `lib/screens/document_upload_screen.dart` | Same pipeline + folder-specific uploads; CNIC checks now consistent across all screens. |
| `lib/screens/request_visit_screen.dart` | Validation + visit folder + transformation added to existing compression. |
| `test/image_upload_service_test.dart` | Unit tests for magic bytes, CNIC aspect ratio and validation rules. |

### Upload settings by purpose

| Purpose | Pick resize | Quality | Post-compress cap | Cloudinary folder |
| --- | --- | --- | --- | --- |
| CNIC front/back | 1600×1200 | 75 | 1 MB | `mazdoorlink/cnic` |
| Profile pic | 800×800 | 80 | 512 KB | `mazdoorlink/profile` |
| Certificate | 1600×1200 | 75 | 2 MB | `mazdoorlink/certificates` |
| Payment receipt | 1600×1200 | 75 | 2 MB | `mazdoorlink/payments` |
| Visit photo | 1280×1280 | 80 | 1 MB | `mazdoorlink/visits` |

The `100 KB` rule is **gone**. A typical phone photo of a CNIC is auto-resized/compressed to ~200–500 KB, then Cloudinary's `w_1600,q_auto,f_jpg` transformation stores an optimized JPG.

### What the client checks actually catch

- Non-image files renamed `.jpg` (magic bytes: JPEG/PNG/WebP only).
- Tiny or huge files.
- Obviously non-CNIC shapes (square selfies, tall screenshots) via card aspect ratio ~1.2–2.2 with a minimum width of 800 px.

They **cannot** prove the photo is a genuine CNIC — only OCR or the existing admin review can. Heuristics are a cheap first filter; admin approval is the authority.

## Cloudinary dashboard setup (do this now)

1. **Settings → Upload → Upload presets**: create a *strict* preset per folder (or one strict preset) with:
   - `Allowed formats`: `jpg, png, webp`
   - `Max image width`: `1600`, `Max image height`: `1200`
   - `Quality`: `auto` (or 75), `Format`: `jpg`
   - `Folder`: `mazdoorlink/cnic`
   - `Max file size`: `2 MB`
2. **Settings → Security**: enable **Strict transformations** if using unsigned presets; restrict API key / IP allowlist where possible.
3. **Settings → Usage limits / Notifications**: set a monthly quota alert and a hard cap so a bypass can never produce an unbounded bill.
4. **Delete `mazdoorlink/misc` legacy files** if needed; all new uploads go into purpose folders.

## Next step before public launch (Option 3)

1. Delete `_apiSecret` from `lib/services/cloudinary_service.dart` and rotate the leaked secret in Cloudinary.
2. Add a Firebase Callable Function (or unsigned preset with strict restrictions) that authenticates the user, enforces per-user upload rate limits in Firestore, and issues signatures for a specific folder only.
3. Add App Check on the Flutter client for the callable function.
4. Optional: Cloudinary webhook / Function OCR pass (`cnicNumber` cross-check against the 13-digit number already entered in signup) with auto-delete on failure.

## Testing

Flutter is not installed in this sandbox, so run on your machine:

```bash
flutter pub get
flutter test test/image_upload_service_test.dart
flutter analyze
```
