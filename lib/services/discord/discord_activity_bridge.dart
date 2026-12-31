import 'discord_activity_bridge_stub.dart'
    if (dart.library.js_interop) 'discord_activity_bridge_web.dart' as impl;

/// Runtime metadata detected when EduQuest runs inside a Discord Activity iframe
/// (`*.discordsays.com`). Outside Discord, [isEmbedded] is false.
class DiscordActivityContext {
  const DiscordActivityContext({
    required this.isEmbedded,
    this.instanceId,
    this.channelId,
    this.guildId,
    this.proxyOrigin,
    this.ready = true,
  });

  final bool isEmbedded;
  final String? instanceId;
  final String? channelId;
  final String? guildId;
  final String? proxyOrigin;
  final bool ready;

  static const standalone = DiscordActivityContext(isEmbedded: false, ready: true);
}

class DiscordActivityBridge {
  /// Reads the current Discord Activity iframe context (safe no-op on non-Web).
  static DiscordActivityContext detect() => impl.detectDiscordActivityContext();

  /// Rewrites the Supabase base URL through Discord's CSP URL Mapping
  /// (`<proxyOrigin>/supabase`) when running inside a Discord Activity iframe.
  /// Outside Discord, returns [configuredUrl] untouched.
  static String resolveSupabaseUrl(
    String configuredUrl,
    DiscordActivityContext context,
  ) {
    final trimmed = configuredUrl.trim();
    if (trimmed.isEmpty) return '';
    if (!context.isEmbedded) return trimmed;
    final origin = context.proxyOrigin?.trim() ?? '';
    if (origin.isEmpty) return trimmed;
    final normalizedOrigin =
        origin.endsWith('/') ? origin.substring(0, origin.length - 1) : origin;
    return '$normalizedOrigin/supabase';
  }
}
