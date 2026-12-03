import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Displays startup progress or an initialization failure with a retry action.
class StartupScreen extends StatelessWidget {
  final Widget _content;

  const StartupScreen._({required Widget content, super.key}) : _content = content;

  StartupScreen.loading({bool updatingContent = false, super.key})
    : _content = updatingContent
          ? const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 24),
                Text('Updating learning content…', textAlign: TextAlign.center),
                SizedBox(height: 8),
                Text(
                  'This happens once after an update and can take a moment. '
                  'Your progress is kept.',
                  textAlign: TextAlign.center,
                ),
              ],
            )
          : const CircularProgressIndicator();

  factory StartupScreen.failure({
    required Object error,
    required VoidCallback onRetry,
    Key? key,
  }) {
    return StartupScreen._(
      key: key,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Psitta could not be initialized.'),
          if (kDebugMode) ...[
            const SizedBox(height: 8),
            Text(error.toString(), textAlign: TextAlign.center),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: _content,
          ),
        ),
      ),
    );
  }
}
