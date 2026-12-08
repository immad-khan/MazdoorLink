import 'package:flutter/material.dart';

/// Replaces the current selection (or inserts at the cursor) with a dictated
/// phrase. A few common spoken-email and spoken-digit forms are normalized for
/// login, phone, and CNIC fields.
class VoiceTextInsertion {
  const VoiceTextInsertion._();

  static TextEditingValue insert(
    TextEditingValue current,
    String transcript, {
    bool addWordSpacing = true,
  }) {
    final textToInsert = transcript.trim();
    if (textToInsert.isEmpty) return current;

    final selection = current.selection;
    final length = current.text.length;
    final hasValidSelection = selection.isValid &&
        selection.start >= 0 &&
        selection.end >= 0 &&
        selection.start <= length &&
        selection.end <= length;
    final start = hasValidSelection
        ? (selection.start < selection.end ? selection.start : selection.end)
        : length;
    final end = hasValidSelection
        ? (selection.start > selection.end ? selection.start : selection.end)
        : length;
    final before = current.text.substring(0, start);
    final after = current.text.substring(end);

    var insertion = textToInsert;
    if (addWordSpacing) {
      final startsWithPunctuation = RegExp(r'^[,.;:!?؟]').hasMatch(insertion);
      final endsWithPunctuation = RegExp(r'[,.;:!?؟]$').hasMatch(insertion);
      if (before.isNotEmpty &&
          !RegExp(r'\s$').hasMatch(before) &&
          !startsWithPunctuation) {
        insertion = ' $insertion';
      }
      if (after.isNotEmpty &&
          !RegExp(r'^\s').hasMatch(after) &&
          !endsWithPunctuation) {
        insertion = '$insertion ';
      }
    }

    final updatedText = '$before$insertion$after';
    final caretOffset = before.length + insertion.length;
    return TextEditingValue(
      text: updatedText,
      selection: TextSelection.collapsed(offset: caretOffset),
      composing: TextRange.empty,
    );
  }

  static String formatForInput(String transcript, TextInputType? keyboardType) {
    final trimmed = transcript.trim();
    if (keyboardType == TextInputType.emailAddress) {
      return trimmed
          .replaceAll(
            RegExp(r'\s+at\s+', caseSensitive: false),
            '@',
          )
          .replaceAll(
            RegExp(r'\s+dot\s+', caseSensitive: false),
            '.',
          )
          .replaceAllMapped(
            RegExp(r'\s+(underscore|dash|hyphen)\s+', caseSensitive: false),
            (match) => match.group(1)!.toLowerCase() == 'underscore' ? '_' : '-',
          )
          .replaceAll(RegExp(r'\s+'), '');
    }

    if (keyboardType == TextInputType.phone ||
        keyboardType == TextInputType.number) {
      const spokenDigits = <String, String>{
        'zero': '0',
        'oh': '0',
        'one': '1',
        'two': '2',
        'three': '3',
        'four': '4',
        'five': '5',
        'six': '6',
        'seven': '7',
        'eight': '8',
        'nine': '9',
        'صفر': '0',
        'ایک': '1',
        'دو': '2',
        'تین': '3',
        'چار': '4',
        'پانچ': '5',
        'چھ': '6',
        'سات': '7',
        'آٹھ': '8',
        'نو': '9',
      };
      const localizedDigits = <String, String>{
        '۰': '0',
        '۱': '1',
        '۲': '2',
        '۳': '3',
        '۴': '4',
        '۵': '5',
        '۶': '6',
        '۷': '7',
        '۸': '8',
        '۹': '9',
        '٠': '0',
        '١': '1',
        '٢': '2',
        '٣': '3',
        '٤': '4',
        '٥': '5',
        '٦': '6',
        '٧': '7',
        '٨': '8',
        '٩': '9',
      };
      final tokens = trimmed.toLowerCase().split(RegExp(r'\s+'));
      var normalized = tokens.map((token) => spokenDigits[token] ?? token).join();
      for (final digit in localizedDigits.entries) {
        normalized = normalized.replaceAll(digit.key, digit.value);
      }
      if (RegExp(r'^\+?[0-9().-]+$').hasMatch(normalized)) return normalized;
    }

    return trimmed;
  }
}
