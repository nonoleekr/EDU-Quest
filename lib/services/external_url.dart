import 'external_url_stub.dart'
    if (dart.library.js_interop) 'external_url_web.dart' as impl;

/// Opens a relative or external URL in a new browser tab on web.
/// Returns `true` when dispatched to the browser, `false` on non-web platforms.
bool openExternalUrl(String url) => impl.openExternalUrl(url);
