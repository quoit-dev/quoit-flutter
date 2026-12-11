import 'package:meta/meta.dart';

/// Zone value marking code that belongs to the SDK itself. HTTP clients
/// created inside such a zone are never captured (network capture checks it
/// when a client is created, before any request or failure).
@internal
final Object sdkZoneKey = Object();
