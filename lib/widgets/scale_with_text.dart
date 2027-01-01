import 'package:flutter/widgets.dart';

/// Scales a layout [size] by as much as text of [fontSize] grows.
///
/// Android 14 and later enlarge big font sizes less than small ones, so passing a layout size straight to [TextScaler.scale] leaves it behind the text it has to fit.
double scaleWithText(
  BuildContext context,
  double size, {
  required double fontSize,
}) => size * MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
