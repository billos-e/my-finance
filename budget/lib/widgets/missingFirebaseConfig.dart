import 'package:flutter/material.dart';

/// Replaces the app when the build has no Firebase config, so the PWA shows
/// why it cannot start instead of hanging on a blank page.
void showMissingFirebaseConfig(String message) {
  print(message);
  runApp(MissingFirebaseConfigApp(message: message));
}

class MissingFirebaseConfigApp extends StatelessWidget {
  const MissingFirebaseConfigApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SelectableText(message, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
