import 'package:flutter/material.dart';

/// Lets users choose the recognizer language independently from the app UI.
class VoiceLanguageSelector extends StatelessWidget {
  const VoiceLanguageSelector({
    super.key,
    required this.selectedLanguageCode,
    required this.onChanged,
  });

  final String selectedLanguageCode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = selectedLanguageCode.toLowerCase().startsWith('ur')
        ? 'ur'
        : 'en';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Recognition language / زبان',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.grey.shade700,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment<String>(value: 'ur', label: Text('اردو')),
            ButtonSegment<String>(value: 'en', label: Text('English')),
          ],
          selected: {selected},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) onChanged(selection.first);
          },
        ),
      ],
    );
  }
}
