import 'browser_leave_guard_stub.dart'
    if (dart.library.js_interop) 'browser_leave_guard_web.dart' as impl;

/// Arms or disarms the browser's native "Leave site?" (`beforeunload`) warning
/// while a quiz is actively in progress and unsubmitted. No-op on non-web platforms.
class BrowserLeaveGuard {
  static bool _enabled = false;

  static bool get isEnabled => _enabled;

  static void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    impl.setBrowserLeaveGuardEnabled(enabled);
  }
}
