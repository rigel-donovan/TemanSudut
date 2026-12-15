import 'package:flutter/material.dart';

/// A reusable popup widget inspired by the LINE Design System.
/// Clean, minimal, centered text, large rounded corners.
class LinePopup extends StatelessWidget {
  final String title;
  final String? description;
  final Widget? icon;
  final Widget? content;
  final List<LinePopupAction> actions;

  const LinePopup({
    super.key,
    required this.title,
    this.description,
    this.icon,
    this.content,
    this.actions = const [],
  });

  /// Show a simple confirmation popup (single button).
  static Future<void> showConfirm(
    BuildContext context, {
    required String title,
    String? description,
    Widget? icon,
    String confirmText = 'Konfirmasi',
    VoidCallback? onConfirm,
  }) {
    return showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (_) => LinePopup(
        title: title,
        description: description,
        icon: icon,
        actions: [
          LinePopupAction(
            label: confirmText,
            style: LinePopupActionStyle.textBold,
            onTap: () {
              Navigator.of(context).pop();
              onConfirm?.call();
            },
          ),
        ],
      ),
    );
  }

  /// Show a dual-action popup with dismiss/affirmative text buttons.
  static Future<T?> showDual<T>(
    BuildContext context, {
    required String title,
    String? description,
    Widget? icon,
    String dismissText = 'Batal',
    String affirmText = 'Ya',
    Color? affirmColor,
    VoidCallback? onDismiss,
    VoidCallback? onAffirm,
  }) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (_) => LinePopup(
        title: title,
        description: description,
        icon: icon,
        actions: [
          LinePopupAction(
            label: dismissText,
            style: LinePopupActionStyle.textNormal,
            onTap: () {
              Navigator.of(context).pop();
              onDismiss?.call();
            },
          ),
          LinePopupAction(
            label: affirmText,
            style: LinePopupActionStyle.textBold,
            color: affirmColor ?? const Color(0xFF5D4037),
            onTap: () {
              Navigator.of(context).pop();
              onAffirm?.call();
            },
          ),
        ],
      ),
    );
  }

  /// Show a stacked-button popup (primary filled + secondary outlined + cancel text).
  static Future<T?> showStacked<T>(
    BuildContext context, {
    required String title,
    String? description,
    Widget? icon,
    required String primaryText,
    String? secondaryText,
    String cancelText = 'Batal',
    VoidCallback? onPrimary,
    VoidCallback? onSecondary,
    VoidCallback? onCancel,
  }) {
    final List<LinePopupAction> actions = [
      LinePopupAction(
        label: primaryText,
        style: LinePopupActionStyle.filled,
        onTap: () {
          Navigator.of(context).pop();
          onPrimary?.call();
        },
      ),
    ];
    if (secondaryText != null) {
      actions.add(
        LinePopupAction(
          label: secondaryText,
          style: LinePopupActionStyle.outlined,
          onTap: () {
            Navigator.of(context).pop();
            onSecondary?.call();
          },
        ),
      );
    }
    actions.add(
      LinePopupAction(
        label: cancelText,
        style: LinePopupActionStyle.textBold,
        onTap: () {
          Navigator.of(context).pop();
          onCancel?.call();
        },
      ),
    );

    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (_) => LinePopup(
        title: title,
        description: description,
        icon: icon,
        actions: actions,
      ),
    );
  }

  /// Show a dual popup that returns true/false (for WillPopScope etc.)
  static Future<bool> showConfirmChoice(
    BuildContext context, {
    required String title,
    String? description,
    Widget? icon,
    String dismissText = 'Batal',
    String affirmText = 'Ya',
    Color? affirmColor,
  }) async {
    return (await showDialog<bool>(
          context: context,
          barrierColor: Colors.black.withOpacity(0.4),
          builder: (_) => LinePopup(
            title: title,
            description: description,
            icon: icon,
            actions: [
              LinePopupAction(
                label: dismissText,
                style: LinePopupActionStyle.textNormal,
                onTap: () => Navigator.of(context).pop(false),
              ),
              LinePopupAction(
                label: affirmText,
                style: LinePopupActionStyle.textBold,
                color: affirmColor ?? const Color(0xFF5D4037),
                onTap: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        )) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    // Separate text-style actions (inline row) from button-style actions (stacked)
    final inlineActions = actions
        .where(
          (a) =>
              a.style == LinePopupActionStyle.textBold ||
              a.style == LinePopupActionStyle.textNormal,
        )
        .toList();
    final buttonActions = actions
        .where(
          (a) =>
              a.style == LinePopupActionStyle.filled ||
              a.style == LinePopupActionStyle.outlined,
        )
        .toList();

    final bool hasButtons = buttonActions.isNotEmpty;
    final bool hasInline = inlineActions.isNotEmpty && !hasButtons;
    final bool hasMixed = buttonActions.isNotEmpty && inlineActions.isNotEmpty;

    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Optional icon
              if (icon != null) ...[icon!, const SizedBox(height: 16)],
              // Title
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                  height: 1.3,
                ),
              ),
              // Description
              if (description != null) ...[
                const SizedBox(height: 10),
                Text(
                  description!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                    height: 1.5,
                  ),
                ),
              ],
              // Custom Content
              if (content != null) ...[const SizedBox(height: 16), content!],
              const SizedBox(height: 24),
              // Standardized button layout
              if (hasMixed && buttonActions.length == 1 && inlineActions.length == 1) ...[
                Row(
                  children: [
                    Expanded(
                      child: _buildOutlinedButton(
                        inlineActions.first.label,
                        inlineActions.first.onTap,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildButtonAction(buttonActions.first, marginBottom: 0),
                    ),
                  ],
                ),
              ] else if (hasButtons || hasMixed) ...[
                ...buttonActions.map(
                  (action) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildButtonAction(action),
                  ),
                ),
                ...inlineActions.map(
                  (action) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: SizedBox(
                      width: double.infinity,
                      child: _buildOutlinedButton(action.label, action.onTap),
                    ),
                  ),
                ),
              ] else if (hasInline) ...[
                if (inlineActions.length == 1)
                  SizedBox(
                    width: double.infinity,
                    child: _buildButtonAction(
                      LinePopupAction(
                        label: inlineActions.first.label,
                        style: LinePopupActionStyle.filled,
                        color: inlineActions.first.color,
                        onTap: inlineActions.first.onTap,
                      ),
                      marginBottom: 0,
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: _buildOutlinedButton(
                          inlineActions[0].label,
                          inlineActions[0].onTap,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildButtonAction(
                          LinePopupAction(
                            label: inlineActions[1].label,
                            style: LinePopupActionStyle.filled,
                            color: inlineActions[1].color,
                            onTap: inlineActions[1].onTap,
                          ),
                          marginBottom: 0,
                        ),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOutlinedButton(String label, VoidCallback? onTap) {
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFF5D4037),
          side: BorderSide(color: Colors.grey[300]!),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildButtonAction(LinePopupAction action, {double marginBottom = 0}) {
    if (action.style == LinePopupActionStyle.filled) {
      return SizedBox(
        width: double.infinity,
        height: 46,
        child: ElevatedButton(
          onPressed: action.onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: action.color ?? const Color(0xFF5D4037),
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            action.label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
        ),
      );
    } else {
      return _buildOutlinedButton(action.label, action.onTap);
    }
  }

}

enum LinePopupActionStyle {
  textBold, // Bold text button (confirm/affirmative)
  textNormal, // Normal text button (dismiss/cancel)
  filled, // Full-width filled button (primary action)
  outlined, // Full-width outlined button (secondary action)
}

class LinePopupAction {
  final String label;
  final LinePopupActionStyle style;
  final Color? color;
  final VoidCallback? onTap;

  const LinePopupAction({
    required this.label,
    required this.style,
    this.color,
    this.onTap,
  });
}
