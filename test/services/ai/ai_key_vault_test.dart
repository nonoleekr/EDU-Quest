import 'package:eduquest/services/ai/ai_key_vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiKeyVault (Web security defaults)', () {
    test('defaults to session-only memory on Web without touching persistent storage', () async {
      final webPersistent = MemorySecretBackend();
      final vault = AiKeyVault(
        isWeb: true,
        nativeBackend: MemorySecretBackend(),
        webPersistentBackend: webPersistent,
      );

      await vault.saveConfig(
        const StoredByokConfig(
          provider: ByokProvider.gemini,
          apiKey: 'AIzaSyTestSecretKey1234',
          rememberOnWeb: false,
        ),
      );

      // Available in the active tab session.
      final loaded = await vault.loadConfig();
      expect(loaded?.apiKey, 'AIzaSyTestSecretKey1234');
      expect(loaded?.rememberOnWeb, isFalse);

      // Simulating tab close (fresh AiKeyVault instance) finds nothing persisted.
      final afterReload = AiKeyVault(
        isWeb: true,
        nativeBackend: MemorySecretBackend(),
        webPersistentBackend: webPersistent,
      );
      expect(await afterReload.loadConfig(), isNull);
    });

    test('persists on Web only when rememberOnWeb is opted in, and wipes on clearKey', () async {
      final webPersistent = MemorySecretBackend();
      final vault = AiKeyVault(
        isWeb: true,
        nativeBackend: MemorySecretBackend(),
        webPersistentBackend: webPersistent,
      );

      await vault.saveConfig(
        const StoredByokConfig(
          provider: ByokProvider.openRouter,
          apiKey: 'sk-or-v1-testsecret9999',
          customModel: 'google/gemini-2.5-flash',
          rememberOnWeb: true,
        ),
      );

      // Survives simulated reload when opted in.
      final afterReload = AiKeyVault(
        isWeb: true,
        nativeBackend: MemorySecretBackend(),
        webPersistentBackend: webPersistent,
      );
      final restored = await afterReload.loadConfig();
      expect(restored?.provider, ByokProvider.openRouter);
      expect(restored?.apiKey, 'sk-or-v1-testsecret9999');
      expect(restored?.customModel, 'google/gemini-2.5-flash');

      // Clearing deletes both session memory and persistent web storage.
      await afterReload.clearKey();
      expect(await afterReload.hasKey(), isFalse);
      final thirdVault = AiKeyVault(
        isWeb: true,
        nativeBackend: MemorySecretBackend(),
        webPersistentBackend: webPersistent,
      );
      expect(await thirdVault.loadConfig(), isNull);
    });
  });

  group('AiKeyVault (Native secure storage & redaction)', () {
    test('stores in native backend and redacts apiKey in toString()', () async {
      final nativeBackend = MemorySecretBackend();
      final vault = AiKeyVault(
        isWeb: false,
        nativeBackend: nativeBackend,
        webPersistentBackend: MemorySecretBackend(),
      );

      const config = StoredByokConfig(
        provider: ByokProvider.gemini,
        apiKey: 'AIzaSySuperSecretValue9876',
      );
      expect(config.toString(), isNot(contains('AIzaSySuperSecretValue9876')));
      expect(config.toString(), contains('REDACTED'));
      expect(config.maskedKey, 'AIza...9876');

      await vault.saveConfig(config);

      final freshVault = AiKeyVault(
        isWeb: false,
        nativeBackend: nativeBackend,
        webPersistentBackend: MemorySecretBackend(),
      );
      final loaded = await freshVault.loadConfig();
      expect(loaded?.apiKey, 'AIzaSySuperSecretValue9876');
    });
  });
}
