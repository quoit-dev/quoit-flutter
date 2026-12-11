import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Hides [child] in Quoit screenshots: its area is painted solid black on
/// the device, before the screenshot is stored or uploaded.
///
/// ```dart
/// QuoitMask(child: Text(user.iban))
/// ```
///
/// Password fields (`obscureText`), fields with sensitive autofill hints and
/// platform views are masked automatically. This widget adds one render box to
/// your tree and has no cost outside a capture.
class QuoitMask extends SingleChildRenderObjectWidget {
  /// Masks [child] in screenshots.
  const QuoitMask({required Widget super.child, super.key});

  @override
  RenderProxyBox createRenderObject(BuildContext context) => RenderProxyBox();
}
