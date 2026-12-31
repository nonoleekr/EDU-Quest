import 'dart:js_interop';

@JS('window')
external _JsWindow get _window;

extension type _JsWindow._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _JsBeforeUnloadEvent._(JSObject _) implements JSObject {
  external void preventDefault();
  external set returnValue(JSAny value);
}

JSFunction? _listener;

void setBrowserLeaveGuardEnabled(bool enabled) {
  if (enabled) {
    if (_listener != null) return;
    _listener = ((JSAny event) {
      final e = event as _JsBeforeUnloadEvent;
      e.preventDefault();
      // Empty string triggers the standard browser "Leave site?" prompt.
      e.returnValue = ''.toJS;
    }).toJS;
    _window.addEventListener('beforeunload', _listener!);
  } else {
    final existing = _listener;
    if (existing == null) return;
    _window.removeEventListener('beforeunload', existing);
    _listener = null;
  }
}
