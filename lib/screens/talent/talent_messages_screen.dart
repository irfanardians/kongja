import 'package:kongja/core/utils/country_code.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/chat_notification_service.dart';
import '../../core/services/chat_service.dart';
import '../../core/services/telephone_session_service.dart';
import '../../core/services/video_session_service.dart';
import '../shared/telephone_session_screen.dart';
import '../shared/video_session_screen.dart';
import '../user/user_ui_shared.dart';
import 'talent_chat_screen.dart';
import 'talent_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

/// A meetup chat is its own type: free, tied to a meetup booking and kept
/// apart from the paid chat in the list.
enum _TalentActivityType { message, meetChat, phone, video }

class _TalentActivity {
  const _TalentActivity({
    required this.id,
    required this.name,
    required this.message,
    required this.time,
    required this.avatar,
    required this.unread,
    required this.status,
    required this.lastEarning,
    required this.type,
    this.countryCode = 'US',
    this.remainingLabel,
    this.chatSession,
    this.telephoneSession,
    this.videoSession,
  });

  final int id;
  final String name;
  final String message;
  final String time;
  final String avatar;
  final int unread;
  final String status;
  final String lastEarning;
  final _TalentActivityType type;
  final String countryCode;
  final String? remainingLabel;
  final ChatSessionSummary? chatSession;
  final TelephoneSessionListItem? telephoneSession;
  final TelephoneSessionListItem? videoSession;
}

class TalentMessagesScreen extends StatefulWidget {
  const TalentMessagesScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  State<TalentMessagesScreen> createState() => _TalentMessagesScreenState();
}

class _TalentMessagesScreenState extends State<TalentMessagesScreen> {
  String activeTab = 'all';
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<void>? _sessionSubscription;
  Timer? _refreshTimer;
  List<ChatSessionSummary> _chatSessions = const [];
  List<TelephoneSessionListItem> _telephoneSessions = const [];
  List<TelephoneSessionListItem> _videoSessions = const [];
  bool _isLoadingSessions = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    talentTabRouteNotifier.addListener(_handleTabVisibilityChanged);
    _loadActivities();
    _sessionSubscription = ChatService.realtime.sessionStream.listen((_) {
      if (!mounted) {
        return;
      }
      _loadActivities(forceRefresh: true);
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted || talentTabRouteNotifier.value != '/talent-messages') {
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
    unawaited(_handleActivityTap(_chatActivityFromSession(session)));
  }

  @override
  void dispose() {
    ChatNotificationService.pendingChatRoom.removeListener(
      _openPendingChatRoom,
    );
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    talentTabRouteNotifier.removeListener(_handleTabVisibilityChanged);
    _sessionSubscription?.cancel();
    _refreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  late final WidgetsBindingObserver _lifecycleObserver =
      _TalentMessagesLifecycleObserver(
        onResumed: () {
          if (!mounted) {
            return;
          }
          _loadActivities(forceRefresh: true);
        },
      );

  void _handleTabVisibilityChanged() {
    if (!mounted || talentTabRouteNotifier.value != '/talent-messages') {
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
      if (!mounted) {
        return;
      }

      setState(() {
        _chatSessions = sessions;
        _telephoneSessions = telephoneSessions;
        _videoSessions = videoSessions;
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

  _TalentActivity _chatActivityFromSession(ChatSessionSummary session) {
    final normalizedStatus = session.status.trim().toLowerCase();
    final isOpenable = session.isOpen;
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

    return _TalentActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : tr('User', 'Pengguna'),
      message: session.lastMessageText.trim().isNotEmpty
          ? session.lastMessageText
          : isMeet
          ? tr('Free chat for the meetup.', 'Chat gratis untuk meetup.')
          : tr(
              'The user started a new chat room.',
              'Pengguna memulai ruang obrolan baru.',
            ),
      time: session.lastMessageTimeLabel.trim().isNotEmpty
          ? session.lastMessageTimeLabel
          : tr('Just now', 'Baru saja'),
      avatar: session.counterpartAvatarUrl,
      unread: session.unreadCount,
      status: isOpenable ? 'active' : 'archived',
      lastEarning: isMeet
          ? tr('Meetup chat', 'Chat meetup')
          : isOpenable
          ? tr('Realtime chat', 'Obrolan waktu nyata')
          : tr('Expired chat', 'Obrolan kedaluwarsa'),
      type: isMeet
          ? _TalentActivityType.meetChat
          : _activityTypeFromChannel(session.channelType),
      countryCode: countryCodeFor(code: session.counterpartCountryCode),
      remainingLabel: statusLabel,
      chatSession: session,
    );
  }

  _TalentActivityType _activityTypeFromChannel(String channelType) {
    switch (channelType.trim().toLowerCase()) {
      case 'telephone':
      case 'voice':
        return _TalentActivityType.phone;
      case 'video':
        return _TalentActivityType.video;
      default:
        return _TalentActivityType.message;
    }
  }

  _TalentActivity _telephoneActivityFromSession(
    TelephoneSessionListItem session,
  ) {
    final now = DateTime.now();
    final isExpired =
        session.validUntil != null && now.isAfter(session.validUntil!);
    final isCompleted =
        session.status.trim().toLowerCase() == 'completed' ||
        session.closedReason.trim().toLowerCase() == 'manual_end_transaction';
    final isArchived = isExpired || isCompleted;

    final message = switch (session.callStatus.trim().toLowerCase()) {
      'ringing' => tr('The user is calling.', 'Pengguna sedang memanggil.'),
      'ongoing' => tr('The call is active.', 'Panggilan telepon sedang aktif.'),
      'ended' => tr(
        'Call finished, time remains.',
        'Panggilan selesai, kuota masih tersisa.',
      ),
      _ =>
        isArchived
            ? tr(
                'The call session is no longer active.',
                'Sesi telepon sudah tidak aktif.',
              )
            : (session.status.trim().toLowerCase() == 'pending'
                  ? tr(
                      'Not started yet: the hour starts when you answer the user\'s call.',
                      'Belum dimulai: waktu 1 jam berjalan saat kamu mengangkat panggilan pengguna.',
                    )
                  : tr(
                      'The call session is ready.',
                      'Sesi telepon siap dipakai.',
                    )),
    };

    return _TalentActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : tr('Telephone User', 'Telepon Pengguna'),
      message: message,
      time: _activityTimeLabel(session.updatedAt),
      avatar: session.counterpartAvatarUrl,
      unread: 0,
      status: isArchived ? 'archived' : 'active',
      lastEarning: isArchived
          ? tr('Telephone archived', 'Telepon diarsipkan')
          : tr('Telephone session', 'Sesi telepon'),
      type: _TalentActivityType.phone,
      countryCode: countryCodeFor(code: session.counterpartCountryCode),
      remainingLabel: session.status.trim().toLowerCase() == 'cancelled'
          ? tr('Cancelled', 'Dibatalkan')
          : isExpired
          ? tr('Session time is up', 'Waktu sesi habis')
          // Not answered yet: the hour has not started.
          : session.status.trim().toLowerCase() == 'pending'
          ? tr('Not started', 'Belum dimulai')
          : tr(
              '${_durationLabel(session.remainingDurationSeconds)} left',
              'Sisa ${_durationLabel(session.remainingDurationSeconds)}',
            ),
      telephoneSession: session,
    );
  }

  _TalentActivity _videoActivityFromSession(TelephoneSessionListItem session) {
    final now = DateTime.now();
    final isExpired =
        session.validUntil != null && now.isAfter(session.validUntil!);
    final isCompleted =
        session.status.trim().toLowerCase() == 'completed' ||
        session.closedReason.trim().toLowerCase() == 'manual_end_transaction';
    final isArchived = isExpired || isCompleted;

    final message = switch (session.callStatus.trim().toLowerCase()) {
      'ringing' => tr(
        'The user is video calling.',
        'Pengguna sedang memanggil panggilan video.',
      ),
      'ongoing' => tr(
        'The video call is active.',
        'Panggilan video sedang aktif.',
      ),
      'ended' => tr(
        'Video call finished, time remains.',
        'Panggilan video selesai, kuota masih tersisa.',
      ),
      _ =>
        isArchived
            ? tr(
                'The video session is no longer active.',
                'Sesi video sudah tidak aktif.',
              )
            : (session.status.trim().toLowerCase() == 'pending'
                  ? tr(
                      'Not started yet: the hour starts when you answer the user\'s call.',
                      'Belum dimulai: waktu 1 jam berjalan saat kamu mengangkat panggilan pengguna.',
                    )
                  : tr(
                      'The video session is ready.',
                      'Sesi video siap dipakai.',
                    )),
    };

    return _TalentActivity(
      id: session.roomId.hashCode,
      name: session.counterpartName.trim().isNotEmpty
          ? session.counterpartName
          : tr('Video User', 'Video Pengguna'),
      message: message,
      time: _activityTimeLabel(session.updatedAt),
      avatar: session.counterpartAvatarUrl,
      unread: 0,
      status: isArchived ? 'archived' : 'active',
      lastEarning: isArchived
          ? tr('Video archived', 'Video diarsipkan')
          : tr('Video session', 'Sesi video'),
      type: _TalentActivityType.video,
      countryCode: countryCodeFor(code: session.counterpartCountryCode),
      remainingLabel: session.status.trim().toLowerCase() == 'cancelled'
          ? tr('Cancelled', 'Dibatalkan')
          : isExpired
          ? tr('Session time is up', 'Waktu sesi habis')
          // Not answered yet: the hour has not started.
          : session.status.trim().toLowerCase() == 'pending'
          ? tr('Not started', 'Belum dimulai')
          : tr(
              '${_durationLabel(session.remainingDurationSeconds)} left',
              'Sisa ${_durationLabel(session.remainingDurationSeconds)}',
            ),
      videoSession: session,
    );
  }

  Future<void> _handleActivityTap(_TalentActivity activity) async {
    // A closed meetup chat still opens, read-only, as the meetup's history.
    if (activity.status != 'active' &&
        activity.type != _TalentActivityType.meetChat) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '${_typeLabel(activity.type)} with ${activity.name} is no longer active.',
              '${_typeLabel(activity.type)} dengan ${activity.name} sudah tidak aktif.',
            ),
          ),
        ),
      );
      return;
    }

    switch (activity.type) {
      case _TalentActivityType.message || _TalentActivityType.meetChat:
        final session = activity.chatSession;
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
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/talent-chat-session'),
            builder: (context) => TalentChatScreen(session: session),
          ),
        );
      case _TalentActivityType.phone:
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
            settings: const RouteSettings(name: '/talent-phone-session'),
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
      case _TalentActivityType.video:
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
            settings: const RouteSettings(name: '/talent-video-session'),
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

  String _typeLabel(_TalentActivityType type) {
    switch (type) {
      case _TalentActivityType.message:
        return tr('Message', 'Pesan');
      case _TalentActivityType.meetChat:
        return tr('Meetup chat', 'Chat meetup');
      case _TalentActivityType.phone:
        return tr('Phone', 'Telepon');
      case _TalentActivityType.video:
        return tr('Video Call', 'Panggilan Video');
    }
  }

  IconData _typeIcon(_TalentActivityType type) {
    switch (type) {
      case _TalentActivityType.message:
        return Icons.message_rounded;
      case _TalentActivityType.meetChat:
        return Icons.place_rounded;
      case _TalentActivityType.phone:
        return Icons.call_rounded;
      case _TalentActivityType.video:
        return Icons.videocam_rounded;
    }
  }

  IconData _activityIcon(_TalentActivity activity) {
    return _typeIcon(activity.type);
  }

  Color _typeColor(_TalentActivityType type) {
    switch (type) {
      case _TalentActivityType.message:
        return const Color(0xFF2FA655);
      case _TalentActivityType.meetChat:
        return const Color(0xFFB7791F);
      case _TalentActivityType.phone:
        return const Color(0xFF3B82F6);
      case _TalentActivityType.video:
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
    final allActivities = <_TalentActivity>[
      ..._videoSessions.map(_videoActivityFromSession),
      ..._telephoneSessions.map(_telephoneActivityFromSession),
      ..._chatSessions.map(_chatActivityFromSession),
    ];
    final filtered = allActivities.where((activity) {
      final matchesTab = activeTab == 'all' || activity.status == activeTab;
      final matchesQuery =
          query.isEmpty ||
          activity.name.toLowerCase().contains(query) ||
          activity.message.toLowerCase().contains(query) ||
          _typeLabel(activity.type).toLowerCase().contains(query);
      return matchesTab && matchesQuery;
    }).toList();

    return Scaffold(
      backgroundColor: talentBg,
      bottomNavigationBar: widget.showBottomNav
          ? const TalentBottomNav(currentRoute: '/talent-messages')
          : null,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [talentAmberDark, talentAmber],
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
                        tr('Activity', 'Aktivitas'),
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
                          hintText: tr(
                            'Search activity...',
                            'Cari aktivitas...',
                          ),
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
                    child: TalentSectionCard(
                      padding: const EdgeInsets.all(6),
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
                          background: talentBg,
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
                          background: talentBg,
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

                              return TalentSectionCard(
                                padding: const EdgeInsets.all(14),
                                child: InkWell(
                                  onTap: () => _handleActivityTap(activity),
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
                                                      fontWeight:
                                                          FontWeight.w700,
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
                                                      fontWeight:
                                                          FontWeight.w700,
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
                                                      fontWeight:
                                                          FontWeight.w700,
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
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        _activityIcon(activity),
                                                        size: 14,
                                                        color: typeColor,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        _typeLabel(
                                                          activity.type,
                                                        ),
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
                                                        activity.status ==
                                                            'active'
                                                        ? const Color(
                                                            0xFFEAF8EF,
                                                          )
                                                        : const Color(
                                                            0xFFF3F0EC,
                                                          ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    activity.status == 'active'
                                                        ? tr('Active', 'Aktif')
                                                        : tr(
                                                            'Archived',
                                                            'Arsip',
                                                          ),
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          activity.status ==
                                                              'active'
                                                          ? const Color(
                                                              0xFF2FA655,
                                                            )
                                                          : const Color(
                                                              0xFF8A837D,
                                                            ),
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  activity.status == 'active'
                                                      ? (activity
                                                                .remainingLabel ??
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
                                                        activity.status ==
                                                            'active'
                                                        ? const Color(
                                                            0xFF2FA655,
                                                          )
                                                        : const Color(
                                                            0xFF8A837D,
                                                          ),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  activity.lastEarning,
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
          ],
        ),
      ),
    );
  }

  Widget _tabButton(String value, String label) {
    final isActive = activeTab == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => activeTab = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isActive ? talentAmberDark : Colors.transparent,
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

class _TalentMessagesLifecycleObserver with WidgetsBindingObserver {
  _TalentMessagesLifecycleObserver({required this.onResumed});

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}
