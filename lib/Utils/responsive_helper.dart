import 'package:flutter/material.dart';

class ResponsiveHelper {
  late final double width;
  late final double height;

  ResponsiveHelper(BuildContext context, {BoxConstraints? constraints}) {
    final media = MediaQuery.of(context);
    final bool hasValidConstraints =
        constraints != null &&
        constraints.hasBoundedWidth &&
        constraints.hasBoundedHeight &&
        constraints.maxWidth.isFinite &&
        constraints.maxHeight.isFinite;
    final Size size = hasValidConstraints ? constraints.biggest : media.size;
    width = size.width;
    height = size.height;
  }

  // Breakpoints
  bool get isCompact => width < 380 || height < 700;
  bool get isTablet => width >= 600;

  // Escala limitada per evitar que els elements creixin o s'encongeixin massa
  double get widthScale => (width / 375).clamp(0.85, 1.15).toDouble();
  double get heightScale => (height / 812).clamp(0.82, 1.15).toDouble();

  double scale(double size) => size * widthScale;

  double verticalScale(double size) => size * heightScale;

  // Espaiat adaptat a l'espai disponible
  double spacing(double base) => verticalScale(base);

  // Tamaños de fuente responsivos amb límits
  double fontSize(double base) {
    return (base * widthScale).clamp(base * 0.85, base * 1.15).toDouble();
  }

  // Padding responsiu (horitzontal per amplada, vertical per alçada)
  EdgeInsets padding({
    double? all,
    double? horizontal,
    double? vertical,
    double? left,
    double? right,
    double? top,
    double? bottom,
  }) {
    return EdgeInsets.only(
      left: scale(left ?? horizontal ?? all ?? 0),
      right: scale(right ?? horizontal ?? all ?? 0),
      top: verticalScale(top ?? vertical ?? all ?? 0),
      bottom: verticalScale(bottom ?? vertical ?? all ?? 0),
    );
  }
}
