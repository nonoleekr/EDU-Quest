# Discord Activity Phase-0 Feasibility Spike Guide

EduQuest's web bundle (`flutter build web --release`) is pre-wired with a lightweight Discord Activity bridge:

- `web/discord_bootstrap.js` detects `*.discordsays.com` / `frame_id` + `instance_id` query parameters and exposes `window.__eduquestDiscord`.
- `lib/services/discord/discord_activity_bridge.dart` automatically rewrites `SUPABASE_URL` to `<proxyOrigin>/supabase` when embedded inside Discord so Discord's Content Security Policy (CSP) never blocks REST/RPC/Realtime calls.
- All fonts (`Silkscreen`, `PlusJakartaSans`) and pixel sprites (`CustomPainter`) are bundled locally — zero external CDN fonts.

## Developer Portal Setup Steps (1-Day Spike)

1. Open [Discord Developer Portal](https://discord.com/developers/applications) and create **EduQuest**.
2. Enable **Activities** under **Activities → Settings**.
3. Under **Activities → URL Mappings**, configure:
   - `/` → `https://eduquest-quiz-2026.web.app` (or your preview HTTPS URL)
   - `/supabase` → `https://wuqgrzezlwomiatxhzrv.supabase.co`
4. Launch EduQuest in a private Discord voice channel (Desktop + Mobile) and verify:
   - CanvasKit/Wasm renders cleanly with zero CSP console errors.
   - `Daily Quest` plays smoothly and chiptune audio unlocks on first tap.
   - Supabase RPCs route cleanly through `/supabase`.
5. Once the spike passes, add `supabase/functions/discord-auth-exchange` with `DISCORD_CLIENT_SECRET` to link Discord usernames/avatars and auto-join Game Night rooms via `instanceId`.
