import 'dart:io';

/// The contract fixtures shared with the TypeScript side:
/// `packages/contracts/fixtures` in Quoit's main repository,
/// `contract-fixtures` in the public mirror. Found by walking up from the
/// package, so the tests run in both.
String contractFixtures() {
  var dir = Directory.current.absolute;
  while (true) {
    for (final candidate in const [
      'packages/contracts/fixtures',
      'contract-fixtures',
    ]) {
      final found = Directory('${dir.path}/$candidate');
      if (found.existsSync()) return found.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Contract fixtures not found above ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}
