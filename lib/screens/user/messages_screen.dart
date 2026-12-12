import 'package:kongja/core/utils/country_code.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/config/api_config.dart';
import '../../core/services/chat_notification_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/telephone_session_service.dart';
import '../../core/services/talent_public_profile_service.dart';
import '../../core/services/video_session_service.dart';
import '../shared/telephone_session_screen.dart';
import '../shared/video_session_screen.dart';
import 'chat_screen.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/loading_splash.dart';
import '../shared/skeleton.dart';
import '../shared/session_billing.dart';
import '../../core/services/auth_service.dart';

const Color _userInboxHeaderStart = Color(0xFF8A573A);
const Color _userInboxHeaderEnd = Color(0xFFB17443);
const Color _userInboxSurface = Color(0xFFF5F1E8);

/// A meetup chat is its own type: free, tied to a meetup booking and kept
/// apart from the paid chat in the list.
enum _UserActivityType { message, meetChat, phone, video }

class _UserActivity {
  const _UserActivity({
    required this.id,
    required this.name,
    required this.message,
    required this.time,
    required this.avatar,
    required this.unread,
    required this.status,
    required this.trailingLabel,
    required this.type,
    this.country = '',
    this.countryCode = 'US',
    this.remainingLabel,
    this.chatSession,
    this.telephoneSession,
    this.videoSession,
    this.host,
  });

  final int id;
  final String name;
  final String message;
  final String time;
  final String avatar;
  final int unread;
  final String status;
  final String trailingLabel;
  final _UserActivityType type;
  final String country;
  final String countryCode;
  final String? remainingLabel;
  final ChatSessionSummary? chatSession;
  final TelephoneSessionListItem? telephoneSession;
  final TelephoneSessionListItem? videoSession;
  final DemoUserHost? host;
}

class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<void>? _sessionSubscription;
  Timer? _refreshTimer;
  List<ChatSessionSummary> _chatSessions = const [];
  List<TelephoneSessionListItem> _telephoneSessions = const [];
  List<TelephoneSessionListItem> _videoSessions = const [];
  Map<String, TalentPublicProfileData> _talentProfilesByAccountId = const {};
  bool _isLoadingSessions = false;
  String _activeTab = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    userTabRouteNotifier.addListener(_handleTabVisibilityChanged);
    _loadActivities();
    _sessionSubscription = ChatService.realtime.sessionStream.listen((_) {
      if (!mounted) {
        return;
      }
      _loadActivities(forceRefresh: true);
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted || userTabRouteNotifier.value != '/messages') {
        return;
      }
      _loadActivities(forceRefresh: true);
    });
    unawaited(ChatService.realtime.connect());
    ChatNotificationService.pendingChatRoom.addListener(_openPendingChatRoom);
  }

  /// Room the last refresh was made for, so a missing room reloads only once.
  String _pendingRefreshedFor = '';

  /// Opens the chat a notification was tapped for, once the list has it.
  void _openPendingChatRoom() {
    final roomId = ChatNotificationService.pendingChatRoom.value ?? '';
    if (roomId.isEmpty || !mounted) {
      return;
    }
    final session = _chatSessions
        .where((item) => item.roomId == roomId)
        .firstOrNull;
    if (session == null) {
      if (_pendingRefreshedFor != roomId) {
        _pendingRefreshedFor = roomId;
        unawaited(_loadActivities(forceRefresh: true));
      }
      return;
    }
    ChatNotificationService.pendingChatRoom.value = null;
    unawaited(_openActivity(_chatActivityFromSession(session)));
  }

  @override
  void dispose() {
    ChatNotificationService.pendingChatRoom.removeListener(
      _openPendingChatRoom,
    );
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    userTabRouteNotifier.removeListener(_handleTabVisibilityChanged);
    _sessionSubscription?.cancel();
    _refreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  late final WidgetsBindingObserver _lifecycleObserver =
      _MessagesLifecycleObserver(
        onResumed: () {
          if (!mounted) {
            return;
          }
          _loadActivities(forceRefresh: true);
        },
      );

  void _handleTabVisibilityChanged() {
    if (!mounted || userTabRouteNotifier.value != '/messages') {
      return;
    }
    _loadActivities(forceRefresh: true);
  }

  Future<void> _loadActivities({bool forceRefresh = false}) async {
    setState(() => _isLoadingSessions = true);
    try {
      // Each list loads on its own: one failing must not hide the others.
      final (sessions, telephoneSessions, videoSessions) = await (
        ChatService.getChatSessions(
          forceRefresh: forceRefresh,
        ).catchError((Object _) => _chatSessions),
        TelephoneSessionService.getSessions(
          forceRefresh: forceRefresh,
        ).catchError((Object _) => _telephoneSessions),
        VideoSessionService.getVideoSessions(
          forceRefresh: forceRefresh,
        ).catchError((Object _) => _videoSessions),
      ).wait;
      final talentProfilesByAccountId = await _loadTalentProfilesForSessions(
        sessions,
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }

      setState(() {
        _chatSessions = sessions;
        _telephoneSessions = telephoneSessions;
        _videoSessions = videoSessions;
        _talentProfilesByAccountId = talentProfilesByAccountId;
        _isLoadingSessions = false;
      });
      _openPendingChatRoom();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _isLoadingSessions = false);
    }
  }

  Future<Map<String, TalentPublicProfileData>> _loadTalentProfilesForSessions(
    List<ChatSessionSummary> sessions, {
    required bool forceRefresh,
  }) async {
    final accountIds = sessions
        .map((session) => session.counterpartAccountId.trim())
        .where((accountId) => accountId.isNotEmpty)
        .toSet();

    if (accountIds.isEmpty) {
      return _talentProfilesByAccountId;
    }

    final nextProfiles = Map<String, TalentPublicProfileData>.from(
      _talentProfilesByAccountId,
    );

    await Future.wait(
      accountIds.map((accountId) async {
        if (!forceRefresh && nextProfiles.containsKey(accountId)) {
          return;
        }

        try {
          final profile = await TalentPublicProfileService.getTalentProfile(
            accountId,
            forceRefresh: forceRefresh,
          );
          nextProfiles[accountId] = profile;
        } catch (_) {
          // Keep chat sessions usable even when profile enrichment fails.
        }
      }),
    );

    return nextProfiles;
  }

  String _countryFromLocation(String location) {
    final parts = location
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) {
      return '';
    }
    return parts.last;
  }

  DemoUserHost _resolveHost(ChatSessionSummary session) {
    final profile =
        _talentProfilesByAccountId[session.counterpartAccountId.trim()];
    final displayName = session.counterpartName.trim().isNotEmpty
        ? session.counterpartName
        : (profile?.stageName.trim().isNotEmpty == true
              ? profile!.stageName
              : 'Talent');
    final avatarUrl = profile?.avatarUrl.trim().isNotEmpty == true
        ? ApiConfig.resolveExternalUrl(profile!.avatarUrl)
        : (session.counterpartAvatarUrl.trim().isNotEmpty
              ? ApiConfig.resolveExternalUrl(session.counterpartAvatarUrl)
              : '');
    final country = profile?.country.trim().isNotEmpty == true
        ? profile!.country.trim()
        : (session.counterpartCountry.trim().isNotEmpty
              ? session.counterpartCountry.trim()
              : '');
    final countryCode = profile != null
        ? countryCodeFor(code: profile.countryCode, country: profile.country)
        : countryCodeFor(
            code: session.counterpartCountryCode,
            country: session.counterpartCountry,
          );

    return DemoUserHost(
      id: session.roomId.hashCode,
      accountId: session.counterpartAccountId.isNotEmpty
          ? session.counterpartAccountId
          : '',
      name: displayName,
      age: profile?.age ?? 0,
      city: profile?.city.trim().isNotEmpty == true
          ? profile!.city.trim()
          : tr('Unknown City', 'Kota tidak diketahui'),
      countryCode: countryCode,
      description: profile?.bio.trim().isNotEmpty == true
          ? profile!.bio.trim()
          : tr('Chat talent', 'Obrolan talent'),
      imageUrl: avatarUrl,
      pricePerMin: profile?.servicePrices['chat'] ?? 0,
      tierLabel: profile?.level.trim().isNotEmpty == true
          ? _capitalize(profile!.level)
          : tr('Basic', 'Dasar'),
      rating: profile?.rating ?? 0,
      reviewCount: profile?.reviewCount ?? 0,
      badges: profile != null
          ? [
              if (profile.verificationStatus.trim().isNotEmpty)
                _capitalize(profile.verificationStatus),
              ...profile.specialties.take(2),
            ]
          : const <String>[],
      portfolio: profile?.portfolioUrls ?? const [],
      isOnline: profile?.isOnline ?? false,
      location: [
        profile?.city.trim().isNotEmpty == true ? profile!.city.trim() : '',
        country,
      ].where((part) => part.trim().isNotEmpty).join(', '),
      biography: profile?.bio ?? '',
      languages: profile?.languages ?? const [],
      specialties: profile?.specialties ?? const [],
      servicePrices: profile?.servicePrices ?? const {},
    );
  }

  String _capitalize(String value) {
    if (value.isEmpty) {
      return value;
    }
    return '${value[0].toUpperCase()}${value.substring(1)}';
  }

  _UserActivityType _activityTypeFromChannel(String channelType) {
    switch (channelType.trim().toLowerCase()) {
      case 'telephone':
      case 'voice':
        return _UserActivityType.phone;
      case 'video':
        return _UserActivityType.video;
      default:
        return _UserActivityType.message;
    }
  }

  _UserActivity _telephoneActivityFromSession(
    TelephoneSessionListItem session,
  ) {
    final now = DateTime.now();
    final isExpired =
        session.validUntil != null && now.isAfter(session.validUntil!);
    final status = session.status.trim().toLowerCase();
    // Cancelled: the first call was declined or not answered.
    final isCompleted =
        status == 'completed' ||
        status == 'cancelled' ||
        status == 'rejected' ||
        session.closedReason.trim().toLowerCase() == 'manual_end_transaction';
    final isArchived = isExpired || isCompleted;

    final message = switch (session.callStatus.trim().toLowerCase()) {
      'ringing' => tr('Calling the talent.', 'Sedang memanggil talent.'),
      'ongoing' => tr('The call is active.', 'Panggilan telepon sedang aktif.'),
      'rejected' =>
        isArchived
            ? tr(
                'The talent declined the call. Order again to call.',
                'Talent menolak panggilan. Pesan lagi untuk menelepon.',
              )
            : tr(
                'The talent declined the call, you can call again.',
                'Talent menolak panggilan, kamu bisa menelepon lagi.',
              ),
      'missed' =>
        isArchived
            ? tr(
                'Not answered. Order again to call.',
                'Tidak dijawab. Pesan lagi untuk menelepon.',
              )
            : tr(
                'The call was not answered, you can call again.',
                'Panggilan tidak dijawab, kamu bisa menelepon lagi.',
              ),
      'ended' => tr(
        'Call finished, the remaining time can still be used.',
        'Panggilan selesai, sisa waktu masih bisa dipakai.',
      ),
      _ =>
        isArchived
            ? tr(
                'The call session is no longer active.',
                'Sesi telepon sudah tidak aktif.',
              )
            : (session.status.trim().toLowerCase() == 'pending'
                  ? tr(
                      'Not started yet: the hour starts and coins are taken only when the talent answers. Closes by itself if you do not call within 10 minutes.',
                      'Belum dimulai: waktu 1 jam berjalan dan koin baru dipotong saat talent mengangkat. Tertutup otomatis jika tidak ada panggilan dalam 10 menit.',
                    )
                  : tr(
                      'The call session is ready.',
                      'Sesi telepon siap dipakai.',
                    )),
    };

    return _UserActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : tr('Telephone Talent', 'Telepon Talent'),
      message: message,
      time: _activityTimeLabel(session.updatedAt),
      avatar: session.counterpartAvatarUrl.trim(),
      unread: 0,
      status: isArchived ? 'archived' : 'active',
      trailingLabel: isArchived
          ? tr('Telephone archived', 'Telepon diarsipkan')
          : tr('Telephone session', 'Sesi telepon'),
      type: _UserActivityType.phone,
      countryCode: countryCodeFor(code: session.counterpartCountryCode),
      remainingLabel: status == 'cancelled'
          ? tr('Cancelled', 'Dibatalkan')
          : isExpired
          ? tr('Session time is up', 'Waktu sesi habis')
          // Not answered yet: the hour has not started, nothing is used.
          : status == 'pending'
          ? tr('Not started', 'Belum dimulai')
          : tr(
              '${_durationLabel(session.remainingDurationSeconds)} left',
              'Sisa ${_durationLabel(session.remainingDurationSeconds)}',
            ),
      telephoneSession: session,
    );
  }

  _UserActivity _videoActivityFromSession(TelephoneSessionListItem session) {
    final now = DateTime.now();
    final isExpired =
        session.validUntil != null && now.isAfter(session.validUntil!);
    final status = session.status.trim().toLowerCase();
    // Cancelled: the first call was declined or not answered.
    final isCompleted =
        status == 'completed' ||
        status == 'cancelled' ||
        status == 'rejected' ||
        session.closedReason.trim().toLowerCase() == 'manual_end_transaction';
    final isArchived = isExpired || isCompleted;

    final message = switch (session.callStatus.trim().toLowerCase()) {
      'ringing' => tr(
        'Video calling the talent.',
        'Sedang memanggil talent via video.',
      ),
      'ongoing' => tr(
        'The video call is active.',
        'Panggilan video sedang aktif.',
      ),
      'rejected' =>
        isArchived
            ? tr(
                'The talent declined the call. Order again to call.',
                'Talent menolak panggilan. Pesan lagi untuk menelepon.',
              )
            : tr(
                'The talent declined the call, you can call again.',
                'Talent menolak panggilan, kamu bisa menelepon lagi.',
              ),
      'missed' =>
        isArchived
            ? tr(
                'Not answered. Order again to call.',
                'Tidak dijawab. Pesan lagi untuk menelepon.',
              )
            : tr(
                'The call was not answered, you can call again.',
                'Panggilan tidak dijawab, kamu bisa menelepon lagi.',
              ),
      'ended' => tr(
        'Video call finished, the remaining time can still be used.',
        'Panggilan video selesai, sisa waktu masih bisa dipakai.',
      ),
      _ =>
        isArchived
            ? tr(
                'The video session is no longer active.',
                'Sesi video sudah tidak aktif.',
              )
            : (session.status.trim().toLowerCase() == 'pending'
                  ? tr(
                      'Not started yet: the hour starts and coins are taken only when the talent answers. Closes by itself if you do not call within 10 minutes.',
                      'Belum dimulai: waktu 1 jam berjalan dan koin baru dipotong saat talent mengangkat. Tertutup otomatis jika tidak ada panggilan dalam 10 menit.',
                    )
                  : tr(
                      'The video session is ready.',
                      'Sesi video siap dipakai.',
                    )),
    };

    return _UserActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : tr('Video Talent', 'Video Talent'),
      message: message,
      time: _activityTimeLabel(session.updatedAt),
      avatar: session.counterpartAvatarUrl.trim(),
      unread: 0,
      status: isArchived ? 'archived' : 'active',
      trailingLabel: isArchived
          ? tr('Video archived', 'Video diarsipkan')
          : tr('Video session', 'Sesi video'),
      type: _UserActivityType.video,
      countryCode: countryCodeFor(code: session.counterpartCountryCode),
      remainingLabel: status == 'cancelled'
          ? tr('Cancelled', 'Dibatalkan')
          : isExpired
          ? tr('Session time is up', 'Waktu sesi habis')
          // Not answered yet: the hour has not started, nothing is used.
          : status == 'pending'
          ? tr('Not started', 'Belum dimulai')
          : tr(
              '${_durationLabel(session.remainingDurationSeconds)} left',
              'Sisa ${_durationLabel(session.remainingDurationSeconds)}',
            ),
      videoSession: session,
    );
  }

  _UserActivity _chatActivityFromSession(ChatSessionSummary session) {
    final normalizedStatus = session.status.trim().toLowerCase();
    final isOpenable = session.isOpen;
    final host = _resolveHost(session);
    final isMeet = session.isMeetChat;
    final statusLabel = isMeet
        ? (isOpenable
              ? tr('Meetup chat open', 'Chat meetup aktif')
              : tr('Meetup chat closed', 'Chat meetup ditutup'))
        : !isOpenable
        ? tr('Chat expired', 'Obrolan kedaluwarsa')
        : switch (normalizedStatus) {
            'pending' => tr(
              'Waiting for the talent\'s reply',
              'Menunggu balasan talent',
            ),
            'confirmed' => tr('Chat active', 'Obrolan aktif'),
            'active' => tr('Chat active', 'Obrolan aktif'),
            '' => tr('Chat active', 'Obrolan aktif'),
            _ => tr('Chat active', 'Obrolan aktif'),
          };

    return _UserActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : host.name,
      message: session.lastMessageText.trim().isNotEmpty
          ? session.lastMessageText
          : isMeet
          ? tr('Free chat for your meetup.', 'Chat gratis untuk meetup kamu.')
          : tr('The chat is ready to open.', 'Percakapan obrolan siap dibuka.'),
      time: session.lastMessageTimeLabel.trim().isNotEmpty
          ? session.lastMessageTimeLabel
          : tr('Just now', 'Baru saja'),
      avatar: host.imageUrl,
      unread: session.unreadCount,
      status: isOpenable ? 'active' : 'archived',
      trailingLabel: isMeet
          ? tr('Meetup chat', 'Chat meetup')
          : isOpenable
          ? tr('Realtime chat', 'Obrolan waktu nyata')
          : tr('Expired chat', 'Obrolan kedaluwarsa'),
      type: isMeet
          ? _UserActivityType.meetChat
          : _activityTypeFromChannel(session.channelType),
      country: host.location.isNotEmpty
          ? _countryFromLocation(host.location)
          : '',
      countryCode: host.countryCode,
      remainingLabel: statusLabel,
      chatSession: session,
      host: host,
    );
  }

  /// A telephone or video session that ended: shows the latest price and
  /// the balance, and orders a new session with the same talent.
  Future<void> _offerNewCallSession(_UserActivity activity) async {
    final isVideo = activity.type == _UserActivityType.video;
    final ended = isVideo ? activity.videoSession : activity.telephoneSession;
    if (ended == null) {
      return;
    }
    final quote = await AppLoadingOverlay.of(context).run(
      () => ChatReorderQuote.load(
        roomId: ended.roomId,
        talentAccountId: ended.counterpartAccountId,
        service: isVideo ? 'video' : 'voice',
      ),
      message: tr('Checking the price...', 'Memeriksa harga...'),
    );
    if (!mounted) {
      return;
    }
    final start = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isVideo
              ? tr('Video session has ended', 'Sesi video sudah berakhir')
              : tr('Call session has ended', 'Sesi telepon sudah berakhir'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isVideo
                    ? tr(
                        'The video session with ${activity.name} has ended. Start a new one?',
                        'Sesi video dengan ${activity.name} sudah berakhir. Mulai sesi baru?',
                      )
                    : tr(
                        'The call session with ${activity.name} has ended. Start a new one?',
                        'Sesi telepon dengan ${activity.name} sudah berakhir. Mulai sesi baru?',
                      ),
              ),
              const SizedBox(height: 12),
              ChatReorderPriceBox(quote: quote),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('Cancel', 'Batal')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              quote.price == null || quote.isFree
                  ? tr('New session', 'Sesi baru')
                  : tr(
                      'New session (${quote.price} coins)',
                      'Sesi baru (${quote.price} koin)',
                    ),
            ),
          ),
        ],
      ),
    );
    if (start != true || !mounted) {
      return;
    }
    // Not enough coins: the usual "insufficient coins" dialog.
    if (quote.notEnoughCoins) {
      await showNotEnoughCoinsDialog(context);
      return;
    }
    try {
      final roomId = await AppLoadingOverlay.of(context).run(
        () async => isVideo
            ? (await VideoSessionService.createSession(
                talentAccountId: ended.counterpartAccountId,
              )).roomId
            : (await TelephoneSessionService.createOrReuseSession(
                talentAccountId: ended.counterpartAccountId,
              )).roomId,
        message: isVideo
            ? tr('Creating the video session...', 'Membuat sesi video...')
            : tr('Creating the call session...', 'Membuat sesi telepon...'),
      );
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(
            name: isVideo ? '/video-session' : '/phone-session',
          ),
          builder: (context) => isVideo
              ? VideoSessionScreen(
                  roomId: roomId,
                  fallbackPeerName: activity.name,
                  fallbackPeerAvatar: activity.avatar,
                )
              : TelephoneSessionScreen(
                  roomId: roomId,
                  fallbackPeerName: activity.name,
                  fallbackPeerAvatar: activity.avatar,
                ),
        ),
      );
      if (mounted) {
        unawaited(_loadActivities(forceRefresh: true));
      }
    } on NotEnoughCoinsException {
      if (mounted) {
        await showNotEnoughCoinsDialog(context);
      }
    } on AuthServiceException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _openActivity(_UserActivity activity) async {
    if (activity.status != 'active' &&
        activity.type != _UserActivityType.message &&
        activity.type != _UserActivityType.meetChat) {
      await _offerNewCallSession(activity);
      return;
    }

    switch (activity.type) {
      // Free and tied to the booking: no paid re-order, closed rooms open
      // as read-only history.
      case _UserActivityType.meetChat:
        final session = activity.chatSession;
        if (session == null) {
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/chat-session'),
            builder: (context) => ChatScreen(
              host: activity.host ?? emptyUserHost,
              session: session,
            ),
          ),
        );
      case _UserActivityType.message:
        var session = activity.chatSession;
        final host = activity.host ?? emptyUserHost;
        if (session == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'The chat room for this activity is not available yet.',
                  'Ruang obrolan untuk aktivitas ini belum tersedia.',
                ),
              ),
            ),
          );
          return;
        }

        if (activity.status != 'active') {
          // The latest price, so a change since the last session is visible.
          final endedRoomId = session.roomId;
          final quote = await AppLoadingOverlay.of(context).run(
            () => ChatReorderQuote.load(
              roomId: endedRoomId,
              talentAccountId: session!.counterpartAccountId,
            ),
            message: tr('Checking the price...', 'Memeriksa harga...'),
          );
          if (!mounted) {
            return;
          }
          final choice = await showDialog<String>(
            context: context,
            builder: (dialogContext) {
              return AlertDialog(
                title: Text(tr('Chat has ended', 'Obrolan sudah berakhir')),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'The chat with ${activity.name} has ended. You can read the history, or start a new paid session.',
                          'Obrolan dengan ${activity.name} sudah berakhir. Anda bisa membaca riwayatnya, atau memulai sesi berbayar baru.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      ChatReorderPriceBox(quote: quote),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(tr('Cancel', 'Batal')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop('view'),
                    child: Text(tr('View history', 'Lihat riwayat')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop('new'),
                    child: Text(
                      quote.price == null || quote.isFree
                          ? tr('New session', 'Sesi baru')
                          : tr(
                              'New session (${quote.price} coins)',
                              'Sesi baru (${quote.price} koin)',
                            ),
                    ),
                  ),
                ],
              );
            },
          );

          if (choice == null || !mounted) {
            return;
          }
          // Not enough coins: the usual "insufficient coins" dialog.
          if (choice == 'new' && quote.notEnoughCoins) {
            await showNotEnoughCoinsDialog(context);
            return;
          }

          if (choice == 'new') {
            try {
              session = await AppLoadingOverlay.of(context).run(
                () => ChatService.reactivateRoom(
                  endedRoomId,
                  // Refused if the price changed again after this dialog.
                  expectedCoinAmount: quote.isFree ? null : quote.price,
                ),
                message: tr('Ordering the chat...', 'Memesan obrolan...'),
              );
              final refreshedSessions = await ChatService.getChatSessions(
                forceRefresh: true,
              );
              if (!mounted) {
                return;
              }
              setState(() {
                _chatSessions = refreshedSessions;
              });
            } on NotEnoughCoinsException {
              if (mounted) {
                await showNotEnoughCoinsDialog(context);
              }
              return;
            } on Exception catch (error) {
              if (!mounted) {
                return;
              }
              final message = error is AuthServiceException
                  ? error.message
                  : error.toString();
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(message)));
              return;
            }
          }
        }
        if (!mounted) {
          return;
        }

        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/chat-session'),
            builder: (context) => ChatScreen(host: host, session: session),
          ),
        );
      case _UserActivityType.phone:
        final telephoneSession = activity.telephoneSession;
        if (telephoneSession == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'The call session for this activity is not available yet.',
                  'Sesi telepon untuk aktivitas ini belum tersedia.',
                ),
              ),
            ),
          );
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/phone-session'),
            builder: (context) => TelephoneSessionScreen(
              roomId: telephoneSession.roomId,
              fallbackPeerName: activity.name,
              fallbackPeerAvatar: activity.avatar,
            ),
          ),
        );
        if (!mounted) {
          return;
        }
        await _loadActivities(forceRefresh: true);
      case _UserActivityType.video:
        final videoSession = activity.videoSession;
        if (videoSession == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'The video session for this activity is not available yet.',
                  'Sesi video untuk aktivitas ini belum tersedia.',
                ),
              ),
            ),
          );
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/video-session'),
            builder: (context) => VideoSessionScreen(
              roomId: videoSession.roomId,
              fallbackPeerName: activity.name,
              fallbackPeerAvatar: activity.avatar,
            ),
          ),
        );
        if (!mounted) {
          return;
        }
        await _loadActivities(forceRefresh: true);
    }
  }

  String _typeLabel(_UserActivityType type) {
    switch (type) {
      case _UserActivityType.message:
        return tr('Message', 'Pesan');
      case _UserActivityType.meetChat:
        return tr('Meetup chat', 'Chat meetup');
      case _UserActivityType.phone:
        return tr('Phone', 'Telepon');
      case _UserActivityType.video:
        return tr('Video Call', 'Panggilan Video');
    }
  }

  IconData _typeIcon(_UserActivityType type) {
    switch (type) {
      case _UserActivityType.message:
        return Icons.message_rounded;
      case _UserActivityType.meetChat:
        return Icons.place_rounded;
      case _UserActivityType.phone:
        return Icons.call_rounded;
      case _UserActivityType.video:
        return Icons.videocam_rounded;
    }
  }

  Color _typeColor(_UserActivityType type) {
    switch (type) {
      case _UserActivityType.message:
        return const Color(0xFF2FA655);
      case _UserActivityType.meetChat:
        return const Color(0xFFB7791F);
      case _UserActivityType.phone:
        return const Color(0xFF3B82F6);
      case _UserActivityType.video:
        return const Color(0xFFDB2777);
    }
  }

  String _activityTimeLabel(DateTime? value) {
    if (value == null) {
      return tr('Just now', 'Baru saja');
    }

    final difference = DateTime.now().difference(value);
    if (difference.inMinutes < 1) {
      return tr('Just now', 'Baru saja');
    }
    if (difference.inHours < 1) {
      return tr(
        '${difference.inMinutes} min ago',
        '${difference.inMinutes} mnt lalu',
      );
    }
    if (difference.inDays < 1) {
      return tr(
        '${difference.inHours} hr ago',
        '${difference.inHours} jam lalu',
      );
    }
    return tr('${difference.inDays} day ago', '${difference.inDays} hari lalu');
  }

  String _durationLabel(int totalSeconds) {
    final minutes = (totalSeconds / 60).ceil();
    if (minutes <= 0) {
      return tr('00 min', '00 mnt');
    }
    return tr('$minutes min', '$minutes mnt');
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.toLowerCase();
    final allActivities = <_UserActivity>[
      ..._videoSessions.map(_videoActivityFromSession),
      ..._telephoneSessions.map(_telephoneActivityFromSession),
      ..._chatSessions.map(_chatActivityFromSession),
    ];
    final filtered = allActivities.where((activity) {
      final matchesTab = _activeTab == 'all' || activity.status == _activeTab;
      final matchesQuery =
          query.isEmpty ||
          activity.name.toLowerCase().contains(query) ||
          activity.message.toLowerCase().contains(query) ||
          _typeLabel(activity.type).toLowerCase().contains(query);
      return matchesTab && matchesQuery;
    }).toList();

    return Scaffold(
      backgroundColor: _userInboxSurface,
      bottomNavigationBar: widget.showBottomNav
          ? const UserBottomNav(currentRoute: '/messages')
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [_userInboxHeaderStart, _userInboxHeaderEnd],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(32),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Notifications', 'Notifikasi'),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: tr('Search activity...', 'Cari aktivitas...'),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Color(0xFFA79F97),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x12000000),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      _tabButton('all', tr('All', 'Semua')),
                      _tabButton('active', tr('Active', 'Aktif')),
                      _tabButton('archived', tr('Archived', 'Arsip')),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: _isLoadingSessions && filtered.isEmpty
                  ? const SkeletonList()
                  : filtered.isEmpty
                  ? SkeletonRefresh(
                      background: _userInboxSurface,
                      onRefresh: () => _loadActivities(forceRefresh: true),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                        children: [
                          SizedBox(height: 160),
                          Center(
                            child: Text(
                              tr(
                                'No chat rooms yet.',
                                'Belum ada ruang obrolan.',
                              ),
                              style: TextStyle(color: Color(0xFF8B837D)),
                            ),
                          ),
                        ],
                      ),
                    )
                  : SkeletonRefresh(
                      background: _userInboxSurface,
                      onRefresh: () => _loadActivities(forceRefresh: true),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 14),
                        itemBuilder: (context, index) {
                          final activity = filtered[index];
                          final typeColor = _typeColor(activity.type);
                          final avatarProvider =
                              activity.avatar.trim().isNotEmpty
                              ? NetworkImage(activity.avatar)
                              : null;

                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x12000000),
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: InkWell(
                              onTap: () => _openActivity(activity),
                              borderRadius: BorderRadius.circular(18),
                              child: Row(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      CircleAvatar(
                                        radius: 28,
                                        backgroundColor: const Color(
                                          0xFFF4E4D3,
                                        ),
                                        backgroundImage: avatarProvider,
                                        child: avatarProvider == null
                                            ? Text(
                                                activity.name.isNotEmpty
                                                    ? activity.name[0]
                                                          .toUpperCase()
                                                    : '?',
                                                style: const TextStyle(
                                                  color: Color(0xFF8A573A),
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              )
                                            : null,
                                      ),
                                      Positioned(
                                        right: -2,
                                        bottom: -2,
                                        child: UserFlagBadge(
                                          countryCode: activity.countryCode,
                                          size: 22,
                                          borderWidth: 2,
                                          innerPadding: 2,
                                        ),
                                      ),
                                      if (activity.unread > 0)
                                        Positioned(
                                          top: -4,
                                          right: -2,
                                          child: Container(
                                            width: 20,
                                            height: 20,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFE34B57),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                '${activity.unread}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                activity.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 16,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              activity.time,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFFAAA39C),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          activity.message,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: activity.unread > 0
                                                ? const Color(0xFF272421)
                                                : const Color(0xFF89827C),
                                            fontWeight: activity.unread > 0
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: typeColor.withValues(
                                                  alpha: 0.12,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    _typeIcon(activity.type),
                                                    size: 14,
                                                    color: typeColor,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    _typeLabel(activity.type),
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: typeColor,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color:
                                                    activity.status == 'active'
                                                    ? const Color(0xFFEAF8EF)
                                                    : const Color(0xFFF3F0EC),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                activity.status == 'active'
                                                    ? tr('Active', 'Aktif')
                                                    : tr('Archived', 'Arsip'),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      activity.status ==
                                                          'active'
                                                      ? const Color(0xFF2FA655)
                                                      : const Color(0xFF8A837D),
                                                ),
                                              ),
                                            ),
                                            Text(
                                              activity.status == 'active'
                                                  ? (activity.remainingLabel ??
                                                        tr(
                                                          'Realtime updates on',
                                                          'Waktu nyata pembaruan aktif',
                                                        ))
                                                  : tr(
                                                      'Archived activity',
                                                      'Aktivitas diarsipkan',
                                                    ),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color:
                                                    activity.status == 'active'
                                                    ? const Color(0xFF2FA655)
                                                    : const Color(0xFF8A837D),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              activity.trailingLabel,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF2FA655),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(String value, String label) {
    final isActive = _activeTab == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _activeTab = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isActive ? _userInboxHeaderStart : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isActive ? Colors.white : const Color(0xFF6F6862),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _MessagesLifecycleObserver with WidgetsBindingObserver {
  _MessagesLifecycleObserver({required this.onResumed});

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}
