import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/router.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/party_pack_repository.dart';
import '../../models/app_user.dart';
import '../../models/live_room.dart';
import '../../models/question.dart';
import '../../providers/ai_providers.dart';
import '../../providers/auth_provider.dart';
import '../../providers/daily_quest_providers.dart';
import '../../providers/live_room_providers.dart';
import '../../providers/repository_providers.dart';
import '../../services/ai/ai_provider_adapter.dart';
import '../../services/option_shuffle_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';
import '../../widgets/pixel/pixel_text_field.dart';
import '../ai/ai_settings_dialog.dart';
import 'live_room_view.dart';

enum _DeckSource { partyPack, aiTopic }

/// 16-bit Pixel RPG Game Night Hub where friends join a live room via 6-char
/// PIN or host an instant match using bundled Party Trivia Packs or AI Topic
/// Party Decks.
class GameNightHubView extends ConsumerStatefulWidget {
  const GameNightHubView({super.key});

  /// Resolves the Game Night player identity safely:
  /// - A signed-in, non-guest user uses their own account (matching Supabase auth
  ///   in Cloud Mode).
  /// - A guest in Cloud Mode may use ONLY an anonymous Supabase session and must
  ///   never inherit a named student's session.
  static Future<({String userId, String displayName})> resolvePlayerIdentity({
    required String rawDisplayName,
    required AppUser? appUser,
    required bool isCloud,
    required SupabaseClient? supabaseClient,
    required String Function() nextLocalGuestId,
  }) async {
    final displayName =
        rawDisplayName.trim().isEmpty ? 'PartyPlayer' : rawDisplayName.trim();

    if (appUser != null && !appUser.isGuest) {
      if (isCloud && supabaseClient != null) {
        final supaUser = supabaseClient.auth.currentUser;
        if (supaUser == null ||
            SupabaseAuthRepository.isAnonymousUser(supaUser) ||
            supaUser.id != appUser.id) {
          throw const FormatException(
            'Your signed-in session does not match this account. Please refresh or sign in again.',
          );
        }
      }
      return (userId: appUser.id, displayName: displayName);
    }

    if (isCloud && supabaseClient != null) {
      var supaUser = supabaseClient.auth.currentUser;
      if (supaUser != null && !SupabaseAuthRepository.isAnonymousUser(supaUser)) {
        throw const FormatException(
          'Another account is still signed in on this browser. Please sign out before joining as a guest.',
        );
      }
      if (supaUser == null) {
        try {
          final res = await supabaseClient.auth.signInAnonymously(
            data: {'display_name': displayName, 'role': 'student'},
          );
          supaUser = res.user;
        } catch (_) {
          throw const FormatException(
            'Sign in (or enable Anonymous Sign-In in Supabase) to join Cloud Game Night rooms.',
          );
        }
      }
      if (supaUser == null || !SupabaseAuthRepository.isAnonymousUser(supaUser)) {
        throw const FormatException('Could not initialize guest session.');
      }
      return (userId: supaUser.id, displayName: displayName);
    }

    return (userId: nextLocalGuestId(), displayName: displayName);
  }

  @override
  ConsumerState<GameNightHubView> createState() => _GameNightHubViewState();
}

class _GameNightHubViewState extends ConsumerState<GameNightHubView> {
  final _nicknameController = TextEditingController();
  final _joinPinController = TextEditingController();
  final _aiTopicController = TextEditingController();

  String _selectedAvatar = partyAvatarIds.first;
  _DeckSource _deckSource = _DeckSource.partyPack;
  String _selectedCategory = PartyPackRepository.mixedCategory;
  PartyDifficulty _aiDifficulty = PartyDifficulty.mixed;
  int _questionCount = 5;
  int _timeLimitSec = 20;
  bool _bossFinal2x = true;

  bool _joining = false;
  bool _creating = false;
  String? _joinError;
  String? _createError;
  String? _localGuestId;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).user;
    _nicknameController.text = user?.displayName ?? 'PartyPlayer';
  }

  @override
  void dispose() {
    _nicknameController.dispose();
    _joinPinController.dispose();
    _aiTopicController.dispose();
    super.dispose();
  }

  Future<({String userId, String displayName})> _ensurePlayerIdentity() {
    final isCloud = ref.read(isSupabaseConfiguredProvider);
    return GameNightHubView.resolvePlayerIdentity(
      rawDisplayName: _nicknameController.text,
      appUser: ref.read(authProvider).user,
      isCloud: isCloud,
      supabaseClient: isCloud ? Supabase.instance.client : null,
      nextLocalGuestId: () =>
          _localGuestId ??= 'guest-gn-${DateTime.now().microsecondsSinceEpoch}',
    );
  }

  Future<void> _joinRoom() async {
    final pin = _joinPinController.text.trim().toUpperCase();
    if (pin.length < 4) {
      setState(() => _joinError = 'Enter the 6-character Room PIN from your host.');
      return;
    }

    setState(() {
      _joining = true;
      _joinError = null;
    });

    try {
      final identity = await _ensurePlayerIdentity();
      final room = await ref.read(liveRoomRepositoryProvider).joinRoomByPin(
            userId: identity.userId,
            pin: pin,
            displayName: identity.displayName,
            avatarId: _selectedAvatar,
          );
      if (!mounted) return;
      setState(() => _joining = false);
      _openRoom(room, identity.userId, identity.displayName);
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _joining = false;
          _joinError = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _joining = false;
          _joinError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _createRoom() async {
    setState(() {
      _creating = true;
      _createError = null;
    });

    try {
      final identity = await _ensurePlayerIdentity();
      final List<Question> questions;
      final String title;
      final LiveSourceType sourceType;

      if (_deckSource == _DeckSource.partyPack) {
        questions = await ref.read(partyPackRepositoryProvider).buildDeck(
              category: _selectedCategory,
              count: _questionCount,
            );
        title = _selectedCategory == PartyPackRepository.mixedCategory
            ? 'Game Night · Mixed Chaos'
            : 'Game Night · $_selectedCategory';
        sourceType = LiveSourceType.pack;
      } else {
        final topic = _aiTopicController.text.trim();
        if (topic.length < 3) {
          throw const FormatException('Enter a party topic (at least 3 characters).');
        }
        final draft = await ref.read(aiStudyServiceProvider).generate(
              StudyPackRequest(
                sourceText: topic,
                sourceLabel: 'Game Night Topic',
                questionCount: _questionCount,
                mode: GenerationMode.partyDeck,
                difficulty: _aiDifficulty,
              ),
            );
        if (draft.questions.isEmpty) {
          throw const FormatException(
            'No valid 4-option party questions were returned. Try another topic.',
          );
        }
        questions = draft.questions;
        title = draft.title.isNotEmpty ? draft.title : 'AI Party · $topic';
        sourceType = LiveSourceType.aiParty;
      }

      final roomSeed = DateTime.now().microsecondsSinceEpoch.toString();
      final shuffledQuestions = [
        for (var i = 0; i < questions.length; i++)
          OptionShuffleService.shuffleQuestionCopy(
            questions[i],
            seed: OptionShuffleService.seedFromStrings([
              roomSeed,
              questions[i].id,
              '$i',
            ]),
          ),
      ];

      final discordCtx = ref.read(discordActivityContextProvider);
      final room = await ref.read(liveRoomRepositoryProvider).createRoom(
            hostUserId: identity.userId,
            hostDisplayName: identity.displayName,
            hostAvatarId: _selectedAvatar,
            title: title,
            sourceType: sourceType,
            questions: shuffledQuestions,
            timeLimitSec: _timeLimitSec,
            bossFinal2x: _bossFinal2x,
            discordInstanceId: discordCtx.isEmbedded ? discordCtx.instanceId : null,
          );

      if (!mounted) return;
      setState(() => _creating = false);
      _openRoom(room, identity.userId, identity.displayName);
    } on AiGenerationException catch (e) {
      if (mounted) {
        setState(() {
          _creating = false;
          _createError = e.message;
        });
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _creating = false;
          _createError = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _creating = false;
          _createError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _openRoom(LiveRoomState room, String userId, String displayName) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(
        '/game-night/room/${Uri.encodeComponent(room.id)}',
        extra: LiveRoomRouteArgs(
          initialRoom: room,
          currentUserId: userId,
          currentDisplayName: displayName,
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LiveRoomView(
          initialRoom: room,
          currentUserId: userId,
          currentDisplayName: displayName,
        ),
      ),
    );
  }

  void _leaveHub() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    final user = ref.read(authProvider).user;
    if (user == null) {
      context.go('/auth');
    } else if (user.isTeacher) {
      context.go('/teacher');
    } else {
      context.go('/student');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final categoriesAsync = ref.watch(partyPackCategoriesProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.arrow_back),
          onPressed: _leaveHub,
        ),
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.trophy, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Game Night',
                overflow: TextOverflow.ellipsis,
                style: PixelTheme.displayStyle(16, color: tokens.onPrimary),
              ),
            ),
          ],
        ),
        actions: const [PixelHudActions()],
      ),
      body: PixelResponsiveContainer(
        maxWidth: 1020,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 820;

            final profileStrip = _buildPlayerStrip(tokens);
            final joinCard = _buildJoinCard(tokens);
            final hostCard = _buildHostCard(
              tokens,
              categoriesAsync.valueOrNull ?? const [PartyPackRepository.mixedCategory],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                profileStrip,
                const SizedBox(height: 16),
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: joinCard),
                      const SizedBox(width: 16),
                      Expanded(flex: 7, child: hostCard),
                    ],
                  )
                else ...[
                  joinCard,
                  const SizedBox(height: 16),
                  hostCard,
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPlayerStrip(PixelThemeTokens tokens) {
    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'YOUR PARTY PROFILE',
            style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: PixelTextField(
                  key: const Key('gn_nickname_field'),
                  controller: _nicknameController,
                  isDense: true,
                  labelText: 'Nickname',
                  hintText: 'Enter nickname',
                  inputFormatters: [LengthLimitingTextInputFormatter(24)],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final avatarId in partyAvatarIds)
                    Semantics(
                      button: true,
                      selected: _selectedAvatar == avatarId,
                      child: InkWell(
                        onTap: () => setState(() => _selectedAvatar = avatarId),
                        child: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _selectedAvatar == avatarId
                                ? tokens.gold.withValues(alpha: 0.35)
                                : tokens.surfaceAlt,
                            border: Border.all(
                              color: _selectedAvatar == avatarId
                                  ? tokens.primary
                                  : tokens.border,
                              width: _selectedAvatar == avatarId ? 3 : 2,
                            ),
                          ),
                          child: PixelSpriteIcon(spriteForAvatarId(avatarId), size: 24),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJoinCard(PixelThemeTokens tokens) {
    return PixelPanel(
      color: tokens.surfaceAlt,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.key, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Join a Friend\'s Room',
                  style: PixelTheme.displayStyle(15, color: tokens.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Enter the 6-character PIN shared by your host to jump right into the lobby.',
            style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
          ),
          const SizedBox(height: 14),
          PixelTextField(
            key: const Key('gn_join_pin_field'),
            controller: _joinPinController,
            textCapitalization: TextCapitalization.characters,
            isDense: true,
            labelText: 'Room PIN',
            hintText: 'e.g. K7P4MX',
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (_) {
              if (_joinError != null) setState(() => _joinError = null);
            },
            onSubmitted: (_) => _joinRoom(),
          ),
          if (_joinError != null) ...[
            const SizedBox(height: 8),
            Text(
              _joinError!,
              style: PixelTheme.bodyStyle(12, color: tokens.danger, weight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 14),
          PixelButton(
            key: const Key('gn_join_button'),
            label: 'Join Room',
            variant: PixelButtonVariant.gold,
            icon: const PixelSpriteIcon(PixelSprite.shield, size: 18),
            isLoading: _joining,
            expand: true,
            onPressed: _joining ? null : _joinRoom,
          ),
        ],
      ),
    );
  }

  Widget _buildHostCard(PixelThemeTokens tokens, List<String> categories) {
    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const PixelSpriteIcon(PixelSprite.crown, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Host a Game Night',
                  style: PixelTheme.displayStyle(15, color: tokens.primary),
                ),
              ),
              PixelBadge(
                compact: true,
                color: tokens.gold,
                textColor: tokens.onGold,
                label: 'Up to 16 players',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PixelButton(
                key: const Key('gn_source_pack_button'),
                label: 'Party Trivia Pack',
                compact: true,
                variant: _deckSource == _DeckSource.partyPack
                    ? PixelButtonVariant.primary
                    : PixelButtonVariant.outline,
                onPressed: _creating
                    ? null
                    : () => setState(() {
                          _deckSource = _DeckSource.partyPack;
                          _createError = null;
                        }),
              ),
              PixelButton(
                key: const Key('gn_source_ai_button'),
                label: 'AI Topic Party Deck',
                compact: true,
                icon: const PixelSpriteIcon(PixelSprite.spark, size: 14),
                variant: _deckSource == _DeckSource.aiTopic
                    ? PixelButtonVariant.primary
                    : PixelButtonVariant.outline,
                onPressed: _creating
                    ? null
                    : () => setState(() {
                          _deckSource = _DeckSource.aiTopic;
                          _createError = null;
                        }),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_deckSource == _DeckSource.partyPack) ...[
            Text(
              'Category Pack',
              style: PixelTheme.displayStyle(11, color: tokens.mutedInk),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in categories)
                  PixelButton(
                    label: cat,
                    compact: true,
                    variant: _selectedCategory == cat
                        ? PixelButtonVariant.gold
                        : PixelButtonVariant.outline,
                    onPressed: _creating
                        ? null
                        : () => setState(() => _selectedCategory = cat),
                  ),
              ],
            ),
          ] else ...[
            PixelTextField(
              key: const Key('gn_ai_topic_field'),
              controller: _aiTopicController,
              isDense: true,
              labelText: 'Party Topic',
              hintText: 'e.g. 90s Anime, Malaysian Street Food, Our CS Degree',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final diff in PartyDifficulty.values)
                  PixelButton(
                    label: diff.name.toUpperCase(),
                    compact: true,
                    variant: _aiDifficulty == diff
                        ? PixelButtonVariant.gold
                        : PixelButtonVariant.outline,
                    onPressed: _creating
                        ? null
                        : () => setState(() => _aiDifficulty = diff),
                  ),
                PixelButton(
                  label: 'AI Settings',
                  compact: true,
                  variant: PixelButtonVariant.secondary,
                  onPressed: () => showAiSettingsDialog(context),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rounds', style: PixelTheme.displayStyle(10, color: tokens.mutedInk)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final c in const [5, 8, 10])
                        PixelButton(
                          label: '$c',
                          compact: true,
                          variant: _questionCount == c
                              ? PixelButtonVariant.primary
                              : PixelButtonVariant.outline,
                          onPressed:
                              _creating ? null : () => setState(() => _questionCount = c),
                        ),
                    ],
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Timer',
                    style: PixelTheme.displayStyle(10, color: tokens.mutedInk),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final sec in const [15, 20, 30])
                        PixelButton(
                          label: '${sec}s',
                          compact: true,
                          variant: _timeLimitSec == sec
                              ? PixelButtonVariant.primary
                              : PixelButtonVariant.outline,
                          onPressed:
                              _creating ? null : () => setState(() => _timeLimitSec = sec),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _bossFinal2x,
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'Final Boss Question (2x Points)',
              style: PixelTheme.bodyStyle(13, color: tokens.ink, weight: FontWeight.w700),
            ),
            onChanged: _creating ? null : (v) => setState(() => _bossFinal2x = v ?? true),
          ),
          if (_createError != null) ...[
            const SizedBox(height: 6),
            Text(
              _createError!,
              style: PixelTheme.bodyStyle(12, color: tokens.danger, weight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 12),
          PixelButton(
            key: const Key('gn_create_room_button'),
            label: _creating ? 'Creating Room...' : 'Create Game Night Room',
            variant: PixelButtonVariant.primary,
            icon: const PixelSpriteIcon(PixelSprite.trophy, size: 18),
            isLoading: _creating,
            expand: true,
            onPressed: _creating ? null : _createRoom,
          ),
        ],
      ),
    );
  }
}
