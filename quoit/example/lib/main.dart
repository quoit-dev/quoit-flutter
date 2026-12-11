import 'dart:io';

import 'package:flutter/material.dart';
import 'package:quoit/quoit.dart';

// Quoit.runZoned records print() output for reports; it wraps all of main.
void main() => Quoit.runZoned(() {
  runApp(
    Quoit(
      // Dev key from packages/db/seed.sql; accepted by the local edge stub.
      projectKey: 'pk_dev_acmeshop00000000',
      // Local edge (pnpm dev:edge). From the Android emulator use
      // http://10.0.2.2:8787.
      endpoint: 'http://localhost:8787',
      // The floating button helps where there is no accelerometer (desktop,
      // simulators). Shake stays on its default (auto). Network capture is
      // opt-in; the demo request below shows it (and its redaction). The
      // reporter links the app's privacy policy from its "what is sent" line.
      options: QuoitOptions(
        showButton: true,
        captureNetwork: true,
        privacyPolicyUrl: Uri.parse('https://example.com/privacy'),
      ),
      child: const ExampleApp(),
    ),
  );
});

/// Minimal host app used for manual testing and the SDK size budget.
class ExampleApp extends StatelessWidget {
  /// Creates the example app.
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quoit example',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: Scaffold(
        appBar: AppBar(title: const Text('Quoit example')),
        body: const Center(
          child: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Shake the device to report a bug.'),
                SizedBox(height: 24),
                // Masked automatically in screenshots (obscureText).
                TextField(
                  obscureText: true,
                  decoration: InputDecoration(labelText: 'Password'),
                ),
                SizedBox(height: 24),
                TextButton(
                  onPressed: _demoRequest,
                  child: Text('Make a test request'),
                ),
                SizedBox(height: 24),
                // Masked explicitly.
                QuoitMask(
                  child: Text('Account: DE89 3704 0044 0532 0130 00'),
                ),
              ],
            ),
          ),
        ),
        floatingActionButton: const FloatingActionButton.extended(
          onPressed: Quoit.show,
          icon: Icon(Icons.bug_report),
          label: Text('Report a bug'),
        ),
      ),
    );
  }
}

/// A request for the network log; the token is redacted in reports. The
/// print shows up in the report's logs (and the token in it is redacted too).
Future<void> _demoRequest() async {
  // ignore: avoid_print, demonstrates print() capture.
  print('Demo request with token=demo-secret');
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://localhost:8787/healthz?token=demo-secret&page=1'),
    );
    await (await request.close()).drain<void>();
  } on Object {
    // The local edge may not be running; the failure is captured too.
  } finally {
    client.close();
  }
}
