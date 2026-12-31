import 'dart:js_interop';

import 'discord_activity_bridge.dart';

@JS('__eduquestDiscord')
external _JsDiscordContext? get _jsDiscordContext;

extension type _JsDiscordContext._(JSObject _) implements JSObject {
  external bool? get isEmbedded;
  external String? get instanceId;
  external String? get channelId;
  external String? get guildId;
  external String? get proxyOrigin;
  external bool? get ready;
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
}

DiscordActivityContext detectDiscordActivityContext() {
  final raw = _jsDiscordContext;
  if (raw == null) return DiscordActivityContext.standalone;
  final embedded = raw.isEmbedded ?? false;
  if (!embedded) return DiscordActivityContext.standalone;
  return DiscordActivityContext(
    isEmbedded: true,
    instanceId: _nonEmpty(raw.instanceId),
    channelId: _nonEmpty(raw.channelId),
    guildId: _nonEmpty(raw.guildId),
    proxyOrigin: _nonEmpty(raw.proxyOrigin),
    ready: raw.ready ?? false,
  );
}
