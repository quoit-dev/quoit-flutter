import 'package:flutter/material.dart';
import 'package:quoit/quoit.dart';
import 'package:quoit_shorebird/quoit_shorebird.dart';

/// Wraps the app in Quoit with Shorebird fix delivery: a fix for a tester's
/// report arrives on their own device as a code push patch, then they are
/// asked whether it works. Release builds must be made with
/// `shorebird release`.
void main() => runApp(
  Quoit(
    projectKey: 'pk_live_replace_with_your_key', // Settings → Apps
    endpoint: 'https://ingest.example.com', // your Quoit ingest URL
    fixInstaller: ShorebirdFixInstaller(),
    child: const MaterialApp(
      home: Scaffold(body: Center(child: Text('My app'))),
    ),
  ),
);
