import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'cloudinary_service.dart';

/// What kind of image is being uploaded. Each purpose has its own
/// folder, resize/compression settings and validation rules so CNIC
/// images, profile pictures and visit photos are never mixed up.
enum UploadPurpose {
  cnicFront,
  cnicBack,
  profilePic,
  certificate,
  paymentReceipt,
  visitPhoto,
}

extension UploadPurposeConfig on UploadPurpose {
  /// Cloudinary folder — keeps storage organised and lets you set
  /// per-folder limits/transformations in the Cloudinary dashboard.
  String get folder {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 'mazdoorlink/cnic';
      case UploadPurpose.profilePic:
        return 'mazdoorlink/profile';
      case UploadPurpose.certificate:
        return 'mazdoorlink/certificates';
      case UploadPurpose.paymentReceipt:
        return 'mazdoorlink/payments';
      case UploadPurpose.visitPhoto:
        return 'mazdoorlink/visits';
    }
  }

  bool get isCnic =>
      this == UploadPurpose.cnicFront || this == UploadPurpose.cnicBack;

  /// image_picker auto-resize: the phone shrinks the photo for us,
  /// so users never have to compress anything by hand.
  int get maxWidth {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 1600;
      case UploadPurpose.profilePic:
        return 800;
      case UploadPurpose.certificate:
      case UploadPurpose.paymentReceipt:
        return 1600;
      case UploadPurpose.visitPhoto:
        return 1280;
    }
  }

  int? get maxHeight {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 1200;
      case UploadPurpose.profilePic:
        return 800;
      case UploadPurpose.certificate:
      case UploadPurpose.paymentReceipt:
        return 1200;
      case UploadPurpose.visitPhoto:
        return 1280;
    }
  }

  /// JPEG quality used by image_picker (0–100). Lower = smaller file.
  int get quality {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 75;
      case UploadPurpose.profilePic:
        return 80;
      case UploadPurpose.certificate:
      case UploadPurpose.paymentReceipt:
        return 75;
      case UploadPurpose.visitPhoto:
        return 80;
    }
  }

  /// Hard cap AFTER auto-compression. Generous on purpose: the old
  /// 100 KB rule rejected almost every phone photo. With resize +
  /// quality 75 a CNIC photo is normally 200–500 KB. Cloudinary's
  /// server-side transformation shrinks it further on upload.
  int get maxBytes {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 1024 * 1024; // 1 MB
      case UploadPurpose.profilePic:
        return 512 * 1024; // 512 KB
      case UploadPurpose.certificate:
      case UploadPurpose.paymentReceipt:
        return 2 * 1024 * 1024; // 2 MB
      case UploadPurpose.visitPhoto:
        return 1024 * 1024; // 1 MB
    }
  }

  /// Minimum width in pixels so the CNIC text stays readable for
  /// the admin reviewer. 0 = no minimum.
  int get minWidth {
    switch (this) {
      case UploadPurpose.cnicFront:
      case UploadPurpose.cnicBack:
        return 800;
      case UploadPurpose.profilePic:
        return 200;
      case UploadPurpose.certificate:
      case UploadPurpose.paymentReceipt:
        return 600;
      case UploadPurpose.visitPhoto:
        return 0;
    }
  }
}

enum ImageType { jpeg, png, webp, unknown }

/// Detects the real file type from magic bytes — never trust the
/// file extension or MIME string a phone sends us. This stops
/// someone renaming a PDF/video/SVG to ".jpg".
ImageType detectImageType(Uint8List bytes) {
  if (bytes.length < 12) return ImageType.unknown;
  // JPEG: FF D8 FF
  if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
    return ImageType.jpeg;
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return ImageType.png;
  }
  // WebP: "RIFF" .... "WEBP"
  if (bytes[0] == 0x52 && // R
      bytes[1] == 0x49 && // I
      bytes[2] == 0x46 && // F
      bytes[3] == 0x46 && // F
      bytes[8] == 0x57 && // W
      bytes[9] == 0x45 && // E
      bytes[10] == 0x42 && // B
      bytes[11] == 0x50) {
    // P
    return ImageType.webp;
  }
  return ImageType.unknown;
}

/// CNIC card is 85.6 × 53.98 mm → aspect ratio ≈ 1.586.
/// Photos can be landscape or portrait (card held either way) and
/// slightly tilted, so we check max(w,h)/min(w,h) with tolerance.
/// A selfie, screenshot or random photo will usually fail this.
bool isCnicAspectRatio(int width, int height) {
  if (width <= 0 || height <= 0) return false;
  final ratio = (width > height ? width : height) /
      (width > height ? height : width);
  return ratio >= 1.2 && ratio <= 2.2;
}

class ImageValidationResult {
  const ImageValidationResult({required this.ok, this.error});
  final bool ok;
  final String? error;
}

/// Pure validation — no UI, no I/O. Unit-testable.
ImageValidationResult validateImageBytes(
  Uint8List bytes, {
  required UploadPurpose purpose,
  int? width,
  int? height,
}) {
  if (bytes.isEmpty) {
    return const ImageValidationResult(ok: false, error: 'Image is empty.');
  }
  if (bytes.length > purpose.maxBytes) {
    final kb = (bytes.length / 1024).round();
    return ImageValidationResult(
      ok: false,
      error: 'Image is too large ($kb KB). Please try a clearer photo.',
    );
  }
  final type = detectImageType(bytes);
  if (type == ImageType.unknown) {
    return const ImageValidationResult(
      ok: false,
      error: 'Only JPG, PNG or WebP photos are allowed.',
    );
  }
  if (width != null && height != null) {
    if (width < purpose.minWidth) {
      return ImageValidationResult(
        ok: false,
        error:
            'Photo is too small ($width px wide). Please take a closer, clearer photo.',
      );
    }
    if (purpose.isCnic && !isCnicAspectRatio(width, height)) {
      return const ImageValidationResult(
        ok: false,
        error:
            'This does not look like a CNIC photo. Please photograph the CNIC card itself, filling the frame.',
      );
    }
  }
  return const ImageValidationResult(ok: true);
}

class PreparedImage {
  const PreparedImage({
    required this.file,
    required this.bytes,
    required this.width,
    required this.height,
    required this.purpose,
  });
  final XFile file;
  final Uint8List bytes;
  final int width;
  final int height;
  final UploadPurpose purpose;
}

/// Central image pipeline used by every screen.
///
/// Flow: pick (camera/gallery) → auto-resize/compress by the phone
/// → validate magic bytes + size + dimensions + CNIC shape →
/// upload to Cloudinary with server-side transformation.
///
/// Users never compress anything by hand. The old "must be under
/// 100 KB or go shrink it yourself" error is gone.
class ImageUploadService {
  ImageUploadService._();
  static final ImageUploadService instance = ImageUploadService._();

  final ImagePicker _picker = ImagePicker();

  /// Shows a Camera / Gallery chooser, picks, auto-compresses and
  /// validates. Returns null if the user cancels or the image is
  /// invalid (an error message is shown via [onError]).
  Future<PreparedImage?> pickAndPrepare({
    required BuildContext context,
    required UploadPurpose purpose,
    ImageSource? preferredSource,
    void Function(String message)? onError,
  }) async {
    ImageSource? source = preferredSource;
    if (source == null) {
      source = await _chooseSource(context);
      if (source == null) return null; // user dismissed
    }

    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: purpose.maxWidth.toDouble(),
      maxHeight: purpose.maxHeight?.toDouble(),
      imageQuality: purpose.quality,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (picked == null) return null;

    return prepareFile(picked, purpose: purpose, onError: onError);
  }

  /// Validates an already-picked file (used by screens that keep
  /// their own picker UI). Auto-compression already happened via
  /// image_picker params at pick time; this re-checks the result.
  Future<PreparedImage?> prepareFile(
    XFile file, {
    required UploadPurpose purpose,
    void Function(String message)? onError,
  }) async {
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      onError?.call('Could not read the selected photo. Please try again.');
      return null;
    }

    final dims = await _decodeDimensions(bytes);
    final result = validateImageBytes(
      bytes,
      purpose: purpose,
      width: dims?.width,
      height: dims?.height,
    );
    if (!result.ok) {
      onError?.call(result.error ?? 'Invalid image.');
      return null;
    }

    return PreparedImage(
      file: file,
      bytes: bytes,
      width: dims?.width ?? 0,
      height: dims?.height ?? 0,
      purpose: purpose,
    );
  }

  /// Uploads a prepared image to its purpose folder with a
  /// server-side transformation (resize + auto quality + JPG).
  /// Cloudinary re-encodes even if the client sends something big,
  /// so storage stays bounded.
  Future<String?> upload(PreparedImage image) {
    return CloudinaryService.uploadImageWithOptions(
      file: image.file,
      folder: image.purpose.folder,
      // Server-side: cap width, auto quality, always JPG (small,
      // universally readable by the admin reviewer).
      transformation: 'w_${image.purpose.maxWidth},q_auto,f_jpg',
      tags: image.purpose.isCnic ? 'cnic,pending-review' : 'pending-review',
    );
  }

  Future<ImageSource?> _chooseSource(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choose photo',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Take a fresh photo for best quality, or pick from gallery.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, 'camera'),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Take photo'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'gallery'),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose from gallery'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == 'camera') return ImageSource.camera;
    if (choice == 'gallery') return ImageSource.gallery;
    return null;
  }

  Future<({int width, int height})?> _decodeDimensions(
    Uint8List bytes,
  ) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final size = (width: image.width, height: image.height);
      image.dispose();
      codec.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }
}
