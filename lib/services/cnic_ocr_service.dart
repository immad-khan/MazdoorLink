import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Client for the server-side `verifyCnicImage` Cloud Function.
///
/// This is a convenience check for logged-in users (re-verification and
/// profile edits) so they get instant feedback. Initial signup happens
/// before `FirebaseAuth.createUserWithEmailAndPassword`, so the
/// authoritative `reviewSubmittedCnicImages` Firestore trigger performs
/// the same OCR check as soon as the user document is created.
class CnicOcrResult {
  const CnicOcrResult({
    required this.ok,
    required this.code,
    required this.reason,
    this.confidence = 0,
    this.detectedNumber,
    this.signals = const [],
  });
  final bool ok;
  final String code;
  final String reason;
  final double confidence;
  final String? detectedNumber;
  final List<String> signals;
}

class CnicOcrService {
  CnicOcrService._();
  static final CnicOcrService instance = CnicOcrService._();

  static const String _functionUrl =
      'https://us-central1-mazdoorlink-30879.cloudfunctions.net/verifyCnicImage';

  /// Calls the callable function using the Firebase callable protocol
  /// (`{"data": ...}` + ID token). Returns null if the request could not
  /// be completed (network error / function not deployed yet).
  Future<CnicOcrResult?> verify({
    required String imageUrl,
    required String side,
    String? cnicNumber,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final token = await user.getIdToken();
    try {
      final response = await http.post(
        Uri.parse(_functionUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'data': {
            'imageUrl': imageUrl,
            'side': side,
            if (cnicNumber != null) 'cnicNumber': cnicNumber,
          },
        }),
      ).timeout(const Duration(seconds: 30));

      final body = json.decode(response.body) as Map<String, dynamic>;
      if (body.containsKey('error')) {
        final err = body['error'] as Map<String, dynamic>;
        return CnicOcrResult(
          ok: false,
          code: err['status']?.toString() ?? 'error',
          reason: err['message']?.toString() ?? 'CNIC verification failed.',
        );
      }
      final data = body['result'] as Map<String, dynamic>?;
      if (data == null) return null;
      return CnicOcrResult(
        ok: data['ok'] == true,
        code: data['code']?.toString() ?? 'unknown',
        reason: data['reason']?.toString() ?? 'CNIC verification failed.',
        confidence: (data['confidence'] as num?)?.toDouble() ?? 0,
        detectedNumber: data['detectedNumber']?.toString(),
        signals: (data['signals'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
      );
    } catch (_) {
      return null;
    }
  }
}
