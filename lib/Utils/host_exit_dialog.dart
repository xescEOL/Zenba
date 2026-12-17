import 'package:flutter/material.dart';
import 'translations.dart';

enum HostExitAction { deleteGame, transferHost }

Future<HostExitAction?> showHostExitDialog(
  BuildContext context, {
  required String currentLang,
}) {
  return showDialog<HostExitAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFF1A1F2B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        Translations.getText('host_exit_title', currentLang),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: Text(
        Translations.getText('host_exit_body', currentLang),
        style: const TextStyle(color: Colors.white70),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(
            Translations.getText('btn_cancel', currentLang),
            style: const TextStyle(color: Colors.grey),
          ),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(dialogContext, HostExitAction.transferHost),
          child: Text(
            Translations.getText('host_exit_transfer', currentLang),
            style: const TextStyle(
              color: Colors.cyanAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(dialogContext, HostExitAction.deleteGame),
          child: Text(
            Translations.getText('host_exit_delete', currentLang),
            style: const TextStyle(
              color: Colors.redAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    ),
  );
}
