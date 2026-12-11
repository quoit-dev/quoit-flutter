/// Hand-written validation helpers used by the generated models.
///
/// These are generic (no contract-specific knowledge), so the contracts are
/// still defined exactly once, in `packages/contracts`.
library;

/// Thrown when JSON does not satisfy a Quoit contract.
final class ContractViolation implements Exception {
  /// Creates a violation at [path] (JSONPath-like, rooted at `$`).
  const ContractViolation(this.path, this.message);

  /// Location of the offending value, e.g. `$.assets[2].sha256`.
  final String path;

  /// What was wrong. Never includes the offending value, which may be PII.
  final String message;

  @override
  String toString() => 'ContractViolation($path): $message';
}

/// Reads a JSON object and checks required and (if [strict]) unknown keys.
Map<String, Object?> readObject(
  Object? json,
  String path, {
  required Set<String> known,
  required Set<String> required,
  required bool strict,
}) {
  if (json is! Map) throw ContractViolation(path, 'expected object');
  final m = <String, Object?>{};
  for (final entry in json.entries) {
    final key = entry.key;
    if (key is! String) throw ContractViolation(path, 'non-string key');
    if (strict && !known.contains(key)) {
      // The key name is attacker-chosen (possibly PII), so it is not reported.
      throw ContractViolation(path, 'unknown field');
    }
    m[key] = entry.value;
  }
  for (final key in required) {
    if (!m.containsKey(key)) {
      throw ContractViolation('$path.$key', 'required field missing');
    }
  }
  return m;
}

/// Reads the discriminator of a tagged union without validating the rest.
String readDiscriminator(Object? json, String path, String tag) {
  if (json is! Map) throw ContractViolation(path, 'expected object');
  final value = json[tag];
  if (value is! String) {
    throw ContractViolation('$path.$tag', 'expected string discriminator');
  }
  return value;
}

/// Checks a constant (literal) field.
void readConst(Object? value, String path, String expected) {
  if (value != expected) {
    throw ContractViolation(path, 'expected constant "$expected"');
  }
}

/// Reads a string with optional length, pattern and URL checks.
///
/// Lengths are in UTF-16 code units, matching JavaScript (and Zod).
String readString(
  Object? value,
  String path, {
  int? minLength,
  int? maxLength,
  RegExp? pattern,
  bool httpUrl = false,
}) {
  if (value is! String) throw ContractViolation(path, 'expected string');
  if (minLength != null && value.length < minLength) {
    throw ContractViolation(path, 'shorter than $minLength');
  }
  if (maxLength != null && value.length > maxLength) {
    throw ContractViolation(path, 'longer than $maxLength');
  }
  if (pattern != null && !pattern.hasMatch(value)) {
    throw ContractViolation(path, 'does not match the required format');
  }
  if (httpUrl) {
    final uri = Uri.tryParse(value);
    final ok =
        uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
    if (!ok) throw ContractViolation(path, 'expected http(s) URL');
  }
  return value;
}

/// Reads an integer. A JSON number with no fractional part is accepted,
/// matching JavaScript's `Number.isInteger`.
int readInt(Object? value, String path, {num? min, num? max}) {
  if (value is! num || value is double && value != value.truncateToDouble()) {
    throw ContractViolation(path, 'expected integer');
  }
  _range(value, path, min, max);
  return value.toInt();
}

/// Reads a finite number.
double readDouble(Object? value, String path, {num? min, num? max}) {
  if (value is! num || !value.isFinite) {
    throw ContractViolation(path, 'expected number');
  }
  _range(value, path, min, max);
  return value.toDouble();
}

/// Reads a boolean.
bool readBool(Object? value, String path) {
  if (value is! bool) throw ContractViolation(path, 'expected boolean');
  return value;
}

/// Reads a list, validating each item with [item].
List<T> readList<T>(
  Object? value,
  String path,
  T Function(Object? item, String path) item, {
  int? minItems,
  int? maxItems,
}) {
  if (value is! List) throw ContractViolation(path, 'expected array');
  if (minItems != null && value.length < minItems) {
    throw ContractViolation(path, 'fewer than $minItems items');
  }
  if (maxItems != null && value.length > maxItems) {
    throw ContractViolation(path, 'more than $maxItems items');
  }
  return List<T>.unmodifiable([
    for (var i = 0; i < value.length; i++) item(value[i], '$path[$i]'),
  ]);
}

/// Reads an enum by its wire value.
T readEnum<T extends Enum>(
  Object? value,
  String path,
  List<T> values,
  String Function(T) wire,
) {
  for (final v in values) {
    if (wire(v) == value) return v;
  }
  throw ContractViolation(path, 'unknown enum value');
}

void _range(num value, String path, num? min, num? max) {
  if (min != null && value < min) throw ContractViolation(path, 'below $min');
  if (max != null && value > max) throw ContractViolation(path, 'above $max');
}
