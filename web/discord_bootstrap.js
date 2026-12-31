(function () {
  var params = new URLSearchParams(window.location.search || '');
  var host = (window.location.hostname || '').toLowerCase();
  var frameId = params.get('frame_id');
  var instanceId = params.get('instance_id');
  var channelId = params.get('channel_id');
  var guildId = params.get('guild_id');
  var isEmbedded = host.endsWith('.discordsays.com') || (!!frameId && !!instanceId);

  window.__eduquestDiscord = {
    isEmbedded: isEmbedded,
    frameId: frameId || '',
    instanceId: instanceId || '',
    channelId: channelId || '',
    guildId: guildId || '',
    proxyOrigin: isEmbedded ? window.location.origin : '',
    ready: !isEmbedded
  };

  // Phase-0 handshake: when embedded inside Discord's Activity iframe, notify
  // the parent frame that the app shell has loaded. Full OAuth exchange uses
  // @discord/embedded-app-sdk once the Developer Portal Client ID is configured.
  if (isEmbedded && window.parent && window.parent !== window) {
    try {
      window.parent.postMessage(
        {
          cmd: 'DISPATCH',
          evt: 'READY',
          data: { frame_id: frameId, instance_id: instanceId }
        },
        '*'
      );
      window.__eduquestDiscord.ready = true;
    } catch (_) {
      // Never block normal Flutter boot if postMessage is restricted.
    }
  }
})();
