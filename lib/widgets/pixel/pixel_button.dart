import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/chiptune_sfx_service.dart';
import '../../theme/pixel_theme.dart';
import 'pixel_panel.dart';

enum PixelButtonVariant { primary, gold, secondary, danger, outline }

/// Tactile 16-bit action button supporting Default, Focus, Pressed (+2px shift),
/// Loading, and Disabled states, with minimum 48dp touch height.
class PixelButton extends ConsumerStatefulWidget {
  const PixelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = PixelButtonVariant.primary,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final PixelButtonVariant variant;
  final bool isLoading;
  final bool expand;
  final bool compact;

  @override
  ConsumerState<PixelButton> createState() => _PixelButtonState();
}

class _PixelButtonState extends ConsumerState<PixelButton> {
  bool _pressed = false;
  bool _focused = false;
  bool _hovered = false;

  bool get _enabled => widget.onPressed != null && !widget.isLoading;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final (bg, fg, border) = switch (widget.variant) {
      PixelButtonVariant.primary => (tokens.primary, tokens.onPrimary, tokens.border),
      PixelButtonVariant.gold => (tokens.gold, tokens.onGold, tokens.border),
      PixelButtonVariant.secondary => (tokens.surfaceAlt, tokens.ink, tokens.border),
      PixelButtonVariant.danger => (tokens.danger, Colors.white, tokens.border),
      PixelButtonVariant.outline => (tokens.surface, tokens.ink, tokens.border),
    };

    final effectiveBg = _enabled ? bg : tokens.surfaceAlt.withValues(alpha: 0.7);
    final effectiveFg = _enabled ? fg : tokens.mutedInk;
    final shift = (_pressed && _enabled && !disableAnimations) ? const Offset(2, 2) : Offset.zero;
    final shadow = _enabled
        ? (_pressed ? const Offset(2, 2) : const Offset(4, 4))
        : Offset.zero;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.isLoading) ...[
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: effectiveFg),
          ),
          const SizedBox(width: 8),
        ] else if (widget.icon != null) ...[
          widget.icon!,
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PixelTheme.displayStyle(
              widget.compact ? 12 : 13,
              color: effectiveFg,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );

    return FocusableActionDetector(
      enabled: _enabled,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _handleTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: () => setState(() => _pressed = false),
        onTap: _enabled ? _handleTap : null,
        child: Semantics(
          button: true,
          enabled: _enabled,
          label: widget.label,
          child: Container(
            constraints: BoxConstraints(minHeight: widget.compact ? 42 : 48),
            foregroundDecoration: _focused
                ? BoxDecoration(border: Border.all(color: tokens.gold, width: 2))
                : null,
            child: Transform.translate(
              offset: shift,
              child: PixelPanel(
                color: _hovered && _enabled ? bg.withValues(alpha: 0.92) : effectiveBg,
                borderColor: border,
                shadowOffset: shadow,
                // Reserve identical shadow space across default, pressed, and disabled states
                // so buttons never resize or shift neighboring chips on press/focus.
                margin: EdgeInsets.only(
                  right: 4 - shadow.dx,
                  bottom: 4 - shadow.dy,
                ),
                notch: 4,
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 12 : 16,
                  vertical: widget.compact ? 8 : 12,
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    ref.read(sfxServiceProvider).play(PixelSfx.tap);
    widget.onPressed?.call();
  }
}
