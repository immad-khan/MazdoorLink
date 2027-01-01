import 'dart:convert';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:http/http.dart' as http;

/// Cloudinary uploader using **unsigned upload presets** — there is no
/// API key or secret in the Flutter app anymore.
///
/// Every preset is configured in the Cloudinary dashboard with:
///  - fixed `folder` (so a client cannot choose where files land)
///  - `allowed_formats`: jpg, png, webp
///  - `max_file_size`: 2 MB
///  - incoming transformation: `w_1600,h_1200,c_limit,q_auto,f_jpg`
///    (Cloudinary stores an optimized JPG regardless of what the phone sent)
///
/// On top of that, CNIC images are checked with server-side OCR in
/// `firebase/functions/cnicOcr.js`; rejected images are deleted from
/// Cloudinary immediately. See IMAGE_UPLOAD_SECURITY.md for setup.
class CloudinaryService {
  CloudinaryService._();

  static const String _cloudName = 'b0vhqrfm';

  /// Map folder → unsigned upload preset name. Create these presets in
  /// Cloudinary → Settings → Upload → Upload presets (unsigned).
  static const Map<String, String> _presets = {
    'mazdoorlink/cnic': 'mazdoorlink_cnic',
    'mazdoorlink/profile': 'mazdoorlink_profile',
    'mazdoorlink/certificates': 'mazdoorlink_certificates',
    'mazdoorlink/payments': 'mazdoorlink_payments',
    'mazdoorlink/visits': 'mazdoorlink_visits',
    'mazdoorlink/misc': 'mazdoorlink_misc',
  };

  /// Absolute ceiling — anything bigger is rejected before upload.
  static const int maxUploadBytes = 10 * 1024 * 1024;

  /// Legacy entry point kept for existing callers.
  static Future<String?> uploadImage(XFile imageFile) async {
    return uploadImageWithOptions(file: imageFile, folder: 'mazdoorlink/misc');
  }

  static Future<String?> uploadImageWithOptions({
    required XFile file,
    required String folder,
    String? transformation,
    String? tags,
  }) async {
    final Uint8List fileBytes;
    try {
      fileBytes = await file.readAsBytes();
    } catch (_) {
      return null;
    }

    // Never let a huge or non-image file reach Cloudinary.
    if (fileBytes.length > maxUploadBytes) return null;
    if (!_looksLikeImage(fileBytes)) return null;

    final preset = _presets[folder] ?? 'mazdoorlink_misc';
    final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/$_cloudName/image/upload',
    );
    final request = http.MultipartRequest('POST', uri);
    // For unsigned presets, folder/format/quality/size limits come from
    // the preset on the server — never trust client-supplied parameters.
    request.fields['upload_preset'] = preset;
    if (tags != null) request.fields['tags'] = tags;
    request.files.add(
      http.MultipartFile.fromBytes('file', fileBytes, filename: file.name),
    );

    try {
      final response = await request.send();
      if (response.statusCode == 200) {
        final responseData = await response.stream.bytesToString();
        final jsonMap = json.decode(responseData) as Map<String, dynamic>;
        return jsonMap['secure_url'] as String?;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static bool _looksLikeImage(Uint8List bytes) {
    if (bytes.length < 12) return false;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return true;
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    return false;
  }
}
