import 'package:flutter/widgets.dart';
import 'package:quoit/src/buffers/log_buffer.dart';
import 'package:quoit_contracts/quoit_contracts.dart' as c;

/// Records route changes for Quoit reports (the steps before the bug) and
/// the current route.
///
/// Add one to each navigator; a navigator observer can belong to only one
/// navigator at a time, so create a new instance per navigator (for example
/// one per GoRouter shell route). All instances feed the same report.
///
/// ```dart
/// MaterialApp(navigatorObservers: [QuoitNavigatorObserver()])
/// GoRouter(observers: [QuoitNavigatorObserver()], ...)
/// ```
///
/// Only route names (`RouteSettings.name`) are recorded, never arguments,
/// which often hold user data. Name routes to get readable reports.
final class QuoitNavigatorObserver extends NavigatorObserver {
  /// Creates an observer; add it to your app's `navigatorObservers`.
  QuoitNavigatorObserver();

  void _add(
    c.NavigationAction action,
    Route<dynamic>? route,
    Route<dynamic>? previous,
  ) {
    try {
      final visible = route?.settings.name;
      if (visible != null && visible.isNotEmpty) {
        LogBuffer.instance.currentRoute = visible;
      }
      LogBuffer.instance.add(
        RawNavigation(
          DateTime.now(),
          action,
          route?.settings.name,
          previous?.settings.name,
        ),
      );
    } on Object {
      // Never affect navigation.
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _add(c.NavigationAction.push, route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      // After a pop, the visible route is the previous one.
      _add(c.NavigationAction.pop, previousRoute, route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _add(c.NavigationAction.replace, newRoute, oldRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _add(c.NavigationAction.remove, previousRoute, route);
}
