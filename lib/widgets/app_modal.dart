import 'package:flutter/material.dart';

/// Shared UI helpers for standardized modals, bottom sheets, and buttons
/// across desktop, tablet, and mobile viewports.
class AppModal {
  static const Color primaryColor = Color(0xFF5D4037);
  static const Color destructiveColor = Color(0xFFD32F2F);

  static ButtonStyle primaryButtonStyle({Color? backgroundColor}) =>
      ElevatedButton.styleFrom(
        backgroundColor: backgroundColor ?? primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
      );

  static ButtonStyle secondaryButtonStyle() => OutlinedButton.styleFrom(
        foregroundColor: primaryColor,
        side: BorderSide(color: Colors.grey[300]!),
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      );

  static ButtonStyle destructiveButtonStyle() =>
      primaryButtonStyle(backgroundColor: destructiveColor);

  /// Constrains a dialog on wide screens (desktop/tablet) while staying responsive on mobile.
  static Widget wrapDialog({
    required Widget child,
    double maxWidth = 420,
  }) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }

  /// Constrains a bottom sheet on desktop/tablet (`maxWidth: 580–640`) with rounded top corners
  /// and keyboard-safe bottom padding.
  static Widget wrapBottomSheet({
    required BuildContext context,
    required Widget child,
    double maxWidth = 600,
    double? maxHeightFactor,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(24, 12, 24, 24),
  }) {
    final maxH = maxHeightFactor != null
        ? MediaQuery.of(context).size.height * maxHeightFactor
        : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: maxH ?? double.infinity,
          ),
          child: Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }

  /// Standard drag handle for bottom sheets.
  static Widget dragHandle() => Center(
        child: Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: Colors.grey[300],
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
}
