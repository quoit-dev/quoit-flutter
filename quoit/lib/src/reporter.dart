import 'package:meta/meta.dart';

/// Who is reporting bugs from this install.
///
/// Guest reporters need no account and send no personal data.
@immutable
sealed class QuoitReporter {
  const QuoitReporter._();

  /// An anonymous tester identified only by a random per-install id.
  const factory QuoitReporter.guest() = GuestQuoitReporter._;

  /// A known user of the host app. [email] is optional and only used to
  /// notify them when a fix for their report is ready to verify.
  const factory QuoitReporter.identified({
    required String userId,
    String? email,
  }) = IdentifiedQuoitReporter._;
}

/// Internal: see [QuoitReporter.guest].
@internal
final class GuestQuoitReporter extends QuoitReporter {
  const GuestQuoitReporter._() : super._();

  @override
  bool operator ==(Object other) => other is GuestQuoitReporter;

  @override
  int get hashCode => (GuestQuoitReporter).hashCode;
}

/// Internal: see [QuoitReporter.identified].
@internal
final class IdentifiedQuoitReporter extends QuoitReporter {
  const IdentifiedQuoitReporter._({required this.userId, this.email})
    : super._();

  /// Host app's user id.
  final String userId;

  /// Optional contact email.
  final String? email;

  @override
  bool operator ==(Object other) =>
      other is IdentifiedQuoitReporter &&
      other.userId == userId &&
      other.email == email;

  @override
  int get hashCode => Object.hash(userId, email);
}
