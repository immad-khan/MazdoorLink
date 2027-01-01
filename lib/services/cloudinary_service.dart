import 'dart:convert';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Cloudinary uploader.
///
/// SECURITY NOTE: the API secret is currently embedded in the app,
/// which means anyone who extracts it from the APK can upload
/// anything to this account. The client-side checks in
/// [ImageUploadService] stop casual abuse and bound storage, but
/// the only real fix is to move signing into a Firebase Function
/// (see docs/image-upload-security.md). Do that before launch.
///
/// Storage protection layered here:
///  - hard 10 MB pre-upload cap (never send huge files)
///  - magic-byte check (reject non-images before upload)
///  - per-purpose folder + server-side transformation
///    (resize / auto-quality / JPG) so Cloudinary stores a small
///    file even if the phone sends a big one.
class CloudinaryService {
  CloudinaryService._();

  static const String _cloudName = 'b0vhqrfm';
  static const String _apiKey = '657242695212519';
  static const String _apiSecret = 'G9iyrAgMdcns90ZdHuVX9iWrHNU';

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

    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // Cloudinary signature: alphabetical "key=value" pairs joined
    // by "&", then the secret appended. Must include every signed
    // param we send (except file / api_key / signature itself).
    final params = <String, String>{
      'folder': folder,
      'resource_type': 'image',
      'timestamp': timestamp.toString(),
      if (tags != null) 'tags': tags,
      if (transformation != null) 'transformation': transformation,
    };
    final keys = params.keys.toList()..sort();
    final toSign =
        keys.map((k) => '$k=${params[k]}').join('&') + _apiSecret;
    final signature = sha1.convert(utf8.encode(toSign)).toString();

    final uri = Uri.parse('https://api.cloudinary.com/v1_1/$_cloudName/image/upload');
    final request = http.MultipartRequest('POST', uri);
    request.fields['api_key'] = _apiKey;
    request.fields['timestamp'] = timestamp.toString();
    request.fields['signature'] = signature;
    request.fields['folder'] = folder;
    request.fields['resource_type'] = 'image';
    if (tags != null) request.fields['tags'] = tags;
    if (transformation != null) request.fields['transformation'] = transformation;
    request.files.add(http.MultipartFile.fromBytes('file', fileBytes, filename: file.name));

    try {
      final response = await request.send();
      if (response.statusCode == 200) {
        final responseData = await response.stream.bytesToString();
        final jsonMap = json.decode(responseData);
        return jsonMap['secure_url'];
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
