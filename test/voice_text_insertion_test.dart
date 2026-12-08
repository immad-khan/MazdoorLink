import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_frontend/services/voice_text_insertion.dart';

void main() {
  group('VoiceTextInsertion', () {
    test('replaces the selected text and leaves the caret after the phrase', () {
      const current = TextEditingValue(
        text: 'Hello world',
        selection: TextSelection(baseOffset: 6, extentOffset: 11),
      );

      final updated = VoiceTextInsertion.insert(current, 'MazdoorLink');

      expect(updated.text, 'Hello MazdoorLink');
      expect(updated.selection, const TextSelection.collapsed(offset: 17));
    });

    test('normalizes spoken email punctuation', () {
      expect(
        VoiceTextInsertion.formatForInput(
          'sara at example dot com',
          TextInputType.emailAddress,
        ),
        'sara@example.com',
      );
    });

    test('normalizes common spoken digits for phone and CNIC inputs', () {
      expect(
        VoiceTextInsertion.formatForInput('three zero zero one', TextInputType.phone),
        '3001',
      );
    });
  });
}
