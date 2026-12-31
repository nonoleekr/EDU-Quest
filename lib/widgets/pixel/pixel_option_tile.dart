import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/pixel_theme.dart';
import 'pixel_panel.dart';

/// Shared keyboard-accessible 16-bit answer option tile used across Solo/Class
/// Quizzes, Daily Quest, and Game Night Live Rooms.
///
/// - Tab moves focus across options; Enter/Space chooses the focused option.
/// - Focus renders a crisp outer gold ring that is visually distinct from the
///   primary-blue selected state in both Light and Dark themes.
/// - Exposes semantic letter, answer text, selected state, and enabled state.
class PixelOptionTile extends StatefulWidget {
  const PixelOptionTile({
    super.key,
    required this.letter,
    required this.text,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
    this.backgroundColor,
    this.borderColor,
    this.trailing,
  });

  final String letter;
  final String text;
  final VoidCallback? onTap;
  final bool selected;
  final bool enabled;
  final Color? backgroundColor;
  final Color? borderColor;
  final Widget? trailing;

  @override
  State<PixelOptionTile> createState() => _PixelOptionTileState();
}

class _PixelOptionTileState extends State<PixelOptionTile> {
  bool _focused = false;
  bool _hovered = false;

  bool get _canActivate => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final bg = widget.backgroundColor ??
        (widget.selected ? tokens.primary.withValues(alpha: 0.14) : tokens.surface);
    final effectiveBg =
        _hovered && _canActivate ? Color.alphaBlend(tokens.gold.withValues(alpha: 0.08), bg) : bg;
    final border = widget.borderColor ?? (widget.selected ? tokens.primary : tokens.border);

    return FocusableActionDetector(
      enabled: _canActivate,
      mouseCursor: _canActivate ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (_canActivate) widget.onTap!();
            return null;
          },
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) {
            if (_canActivate) widget.onTap!();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _canActivate ? widget.onTap : null,
        child: Semantics(
          button: true,
          enabled: _canActivate,
          selected: widget.selected,
          label: 'Option ${widget.letter}: ${widget.text}',
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              border: Border.all(
                color: _focused ? tokens.gold : Colors.transparent,
                width: 3,
              ),
            ),
            child: PixelPanel(
              color: effectiveBg,
              borderColor: border,
              shadowOffset: widget.selected ? const Offset(2, 2) : const Offset(4, 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: widget.selected ? tokens.primary : tokens.surfaceAlt,
                        border: Border.all(color: tokens.border, width: 2),
                      ),
                      child: Text(
                        widget.letter,
                        style: PixelTheme.displayStyle(
                          12,
                          color: widget.selected ? tokens.onPrimary : tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.text,
                        style: PixelTheme.bodyStyle(
                          15,
                          color: tokens.ink,
                          weight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (widget.trailing != null) ...[
                      const SizedBox(width: 8),
                      widget.trailing!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Listens for `A`–`D` and `1`–`4` key presses and invokes [onSelectDisplayIndex]
/// by on-screen display position (`0..optionCount-1`).
///
/// Automatically ignores shortcuts when:
/// - [enabled] is false (e.g. question locked, briefing, results, lobby)
/// - another route or dialog is on top (`ModalRoute.of(context)?.isCurrent != true`)
/// - any text field (`EditableText`) has focus
/// - modifier keys (Ctrl, Alt, Meta) are held.
class OptionKeyboardShortcuts extends StatefulWidget {
  const OptionKeyboardShortcuts({
    super.key,
    required this.enabled,
    required this.optionCount,
    required this.onSelectDisplayIndex,
    required this.child,
  });

  final bool enabled;
  final int optionCount;
  final ValueChanged<int> onSelectDisplayIndex;
  final Widget child;

  @override
  State<OptionKeyboardShortcuts> createState() => _OptionKeyboardShortcutsState();
}

class _OptionKeyboardShortcutsState extends State<OptionKeyboardShortcuts> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _isTextFieldFocused() {
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    if (focusCtx.widget is EditableText) return true;
    return focusCtx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || !widget.enabled) return false;
    if (event is! KeyDownEvent) return false;

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    if (_isTextFieldFocused()) return false;

    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return false;
    }

    final displayIndex = _displayIndexForKey(event.logicalKey);
    if (displayIndex == null || displayIndex >= widget.optionCount) return false;

    widget.onSelectDisplayIndex(displayIndex);
    return true;
  }

  static int? _displayIndexForKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyA ||
        key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.numpad1) {
      return 0;
    }
    if (key == LogicalKeyboardKey.keyB ||
        key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.numpad2) {
      return 1;
    }
    if (key == LogicalKeyboardKey.keyC ||
        key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.numpad3) {
      return 2;
    }
    if (key == LogicalKeyboardKey.keyD ||
        key == LogicalKeyboardKey.digit4 ||
        key == LogicalKeyboardKey.numpad4) {
      return 3;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
