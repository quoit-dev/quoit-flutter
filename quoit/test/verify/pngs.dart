// Test images for the verification card (generated).
// The images are single base64 literals, which cannot be wrapped.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
import 'dart:typed_data';

/// A valid 40x80 PNG.
final Uint8List smallPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACgAAABQCAIAAADk7aCWAAAAQElEQVR4nO3NMQ0AAAgDsElDGtKQxosDnib9m+p5EbFYLBaLxWKxWCwWi8VisVgsFovFYrFYLBaLxWKxWCwWXwusBMEPoBWVxAAAAABJRU5ErkJggg==',
);

/// A PNG whose header declares 20000x20000 pixels (no pixel data).
final Uint8List hugePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAATiAAAE4gCAIAAABsEtFuAAAACElEQVR4nAMAAAAAAUgGidIAAAAASUVORK5CYII=',
);
