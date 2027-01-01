import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/settings_bloc.dart';
import '../core/theme/app_theme.dart';
import 'common.dart';
import 'pin_reset_dialog.dart';

/// Asks for the PIN before something in [categoryId] is played, if that category
/// is hidden. Returns whether it may go ahead.
Future<bool> unlockCategory(BuildContext context, String categoryId) async {
  final settings = context.read<SettingsBloc>().state;
  if (!settings.isHidden(categoryId)) return true;
  return requestPin(context, expected: settings.pin, title: 'Parental control');
}

/// Optional 4-6 digit parental PIN prompt.
///
/// Returns `true` when the entered code matches [expected] (or when [expected]
/// is empty, i.e. no PIN configured).
///
/// A forgotten PIN can be replaced from here. That answers `false`: whatever was
/// asked for is then opened with the new one.
Future<bool> requestPin(
  BuildContext context, {
  required String expected,
  String title = 'Enter PIN',
}) async {
  if (expected.isEmpty) return true;

  // A PIN saved before the settings insisted on digits still has to be typable.
  final digitsOnly = RegExp(r'^\d+$').hasMatch(expected);
  final controller = TextEditingController();
  var forgotten = false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (context) => AlertDialog(
      // A phone on its side has little height left above the keyboard.
      scrollable: true,
      title: Text(title, style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 260,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: true,
              keyboardType: digitsOnly ? TextInputType.number : TextInputType.text,
              inputFormatters: [if (digitsOnly) FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, letterSpacing: 8),
              onSubmitted: (value) => Navigator.of(context).pop(value == expected),
              decoration: const InputDecoration(counterText: '', hintText: '••••'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                forgotten = true;
                Navigator.of(context).pop(false);
              },
              child: const Text(
                'Forgot PIN?',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(controller.text == expected),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppPalette.of(context).accent,
            elevation: 0,
          ),
          child: const Text('Unlock'),
        ),
      ],
    ),
  );
  if (forgotten && context.mounted) await resetForgottenPin(context);
  return result ?? false;
}

/// Asks for a new PIN. Returns it, empty to turn the PIN off, or null when nothing
/// was chosen.
Future<String?> choosePin(BuildContext context, {String current = ''}) {
  final palette = context.palette;
  final controller = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Parental control', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: fitWidth(context, 380, inset: 128),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Set a 4 to 6 digit PIN. Categories marked as hidden will require it.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              decoration: const InputDecoration(hintText: 'PIN', counterText: ''),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(''),
          child: const Text('Disable', style: TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          // Left open on a PIN that is too short; the line above says why.
          onPressed: () {
            if (controller.text.length >= 4) Navigator.of(dialogContext).pop(controller.text);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: inkOn(palette.accent),
            elevation: 0,
          ),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}
