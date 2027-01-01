import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/services/image_upload_service.dart';

Uint8List _jpegBytes() => Uint8List.fromList([
      0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1,
      ...List<int>.filled(100, 0x42),
      0xFF, 0xD9,
    ]);

Uint8List _pngBytes() => Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      ...List<int>.filled(100, 0x11),
    ]);

void main() {
  group('detectImageType', () {
    test('recognizes JPEG, PNG and WebP magic bytes', () {
      expect(detectImageType(_jpegBytes()), ImageType.jpeg);
      expect(detectImageType(_pngBytes()), ImageType.png);
      expect(
        detectImageType(Uint8List.fromList([
          0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50,
        ])),
        ImageType.webp,
      );
    });

    test('rejects non-image bytes even if named .jpg', () {
      expect(
        detectImageType(Uint8List.fromList(utf8.encode('%PDF-1.7\n...'))),
        ImageType.unknown,
      );
      expect(detectImageType(Uint8List.fromList([0x3C, 0x73, 0x76, 0x67])),
          ImageType.unknown);
      expect(detectImageType(Uint8List.fromList([0xFF, 0xD8])),
          ImageType.unknown);
    });
  });

  group('isCnicAspectRatio', () {
    test('accepts CNIC card ratio in landscape and portrait', () {
      expect(isCnicAspectRatio(1600, 1008), isTrue); // 1.587
      expect(isCnicAspectRatio(1008, 1600), isTrue);
      expect(isCnicAspectRatio(1200, 1000), isTrue); // slight tilt
    });

    test('rejects square selfies and tall/wide screenshots', () {
      expect(isCnicAspectRatio(1000, 1000), isFalse);
      expect(isCnicAspectRatio(600, 1600), isFalse);
      expect(isCnicAspectRatio(1600, 400), isFalse);
    });
  });

  group('validateImageBytes', () {
    test('accepts a normal auto-compressed CNIC photo', () {
      final res = validateImageBytes(
        _jpegBytes(),
        purpose: UploadPurpose.cnicFront,
        width: 1600,
        height: 1008,
      );
      expect(res.ok, isTrue, reason: res.error);
    });

    test('rejects a non-image file renamed to .jpg', () {
      final res = validateImageBytes(
        Uint8List.fromList(utf8.encode('not an image')),
        purpose: UploadPurpose.cnicFront,
        width: 1600,
        height: 1008,
      );
      expect(res.ok, isFalse);
      expect(res.error, contains('JPG'));
    });

    test('rejects a random square photo as CNIC but allows it as profile pic', () {
      final cnic = validateImageBytes(
        _pngBytes(),
        purpose: UploadPurpose.cnicBack,
        width: 1000,
        height: 1000,
      );
      expect(cnic.ok, isFalse);
      expect(cnic.error, contains('CNIC'));

      final profile = validateImageBytes(
        _pngBytes(),
        purpose: UploadPurpose.profilePic,
        width: 1000,
        height: 1000,
      );
      expect(profile.ok, isTrue);
    });

    test('rejects oversized compressed files', () {
      final huge = Uint8List.fromList([
        0xFF, 0xD8, 0xFF,
        ...List<int>.filled(UploadPurpose.cnicFront.maxBytes + 1, 0),
      ]);
      final res = validateImageBytes(
        huge,
        purpose: UploadPurpose.cnicFront,
        width: 1600,
        height: 1008,
      );
      expect(res.ok, isFalse);
      expect(res.error, contains('too large'));
    });

    test('rejects tiny low-resolution images for CNIC', () {
      final res = validateImageBytes(
        _jpegBytes(),
        purpose: UploadPurpose.cnicFront,
        width: 300,
        height: 190,
      );
      expect(res.ok, isFalse);
      expect(res.error, contains('too small'));
    });
  });
}
