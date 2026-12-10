// Flutter translation of cocoa/src/app/pages/Home.tsx
//
// Semua komponen input, filter, dan list host harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - GET /hosts (list host)
// - GET /hosts?city=xxx&query=xxx (filter)
//
// Komponen reusable (HostCard, BottomNav) dibuat di folder components terpisah.
//
// Untuk pengembangan backend, pastikan response sesuai kebutuhan UI.

import '../../core/services/talent_interest_service.dart';
import '../shared/coin_text.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../shared/skeleton.dart';
import 'package:kongja/core/services/chat_service.dart';

import '../../core/services/api_client.dart';
import '../../core/services/talent_service.dart';
import '../../core/services/user_wallet_service.dart';
import '../../shared/demo_schedule_store.dart';
import 'user_ui_shared.dart';
import '../shared/background_permissions_sheet.dart';
import 'talent_host_mapper.dart';
import '../../core/l10n/app_language.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// people, online, new or vip.
  String activeFilter = 'people';
  String searchQuery = '';
  String selectedCity = tr('All Cities', 'Semua Kota');
  String citySearchQuery = '';
  bool showCityDropdown = false;
  final TextEditingController _cityController = TextEditingController();
  List<DemoUserHost> _hosts = const [];
  bool _isLoadingHosts = false;
  String? _hostsError;
  int _availableCoinBalance = 0;
  StreamSubscription<TalentPresenceChange>? _presenceSub;

  /// Online switches received live, newer than the last loaded list.
  final Map<String, ({bool online, DateTime at})> _liveOnline = {};

  @override
  void initState() {
    super.initState();
    // Once: ask what the phone must allow so messages
    // arrive while the app is closed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        offerBackgroundPermissionsOnce(context, receivesCalls: false);
      }
    });
    // A talent switching online or offline updates the list on the spot,
    // without asking the server again, so even many changes at once are cheap.
    _presenceSub = ChatService.realtime.talentPresenceStream.listen((change) {
      _liveOnline[change.accountId] = (
        online: change.isOnline,
        at: DateTime.now(),
      );
      // The next list load must not come from the cache, which is now stale.
      ApiClient.invalidateCache(
        '/talents',
        queryParameters: const {'get_all': true},
      );
      if (mounted) {
        setState(() => _hosts = _withLiveOnline(_hosts));
      }
    });
    final cachedHosts = _mapTalentsToHosts(TalentService.peekCachedTalents());
    final cachedBalance = UserWalletService.peekCachedAvailableCoinBalance();
    if (cachedHosts.isNotEmpty) {
      _hosts = _withLiveOnline(cachedHosts);
    }
    if (cachedBalance != null) {
      _availableCoinBalance = cachedBalance;
    }
    _loadHosts(showLoading: cachedHosts.isEmpty);
    _loadWalletBalance();
    demoScheduleStore.coinChanges.addListener(_reloadWalletBalance);
    _loadBookings();
  }

  Future<void> _loadBookings() async {
    try {
      await demoScheduleStore.refresh();
    } catch (_) {
      // Keep showing the last known bookings.
    }
  }

  void _reloadWalletBalance() => _loadWalletBalance(forceRefresh: true);

  /// Applies live online switches and keeps online talents first, as the
  /// server orders them, without changing the order inside each group.
  List<DemoUserHost> _withLiveOnline(List<DemoUserHost> hosts) {
    final updated = [
      for (final host in hosts)
        switch (_liveOnline[host.accountId]) {
          final live? when live.online != host.isOnline => host.withOnline(
            live.online,
          ),
          _ => host,
        },
    ];
    return [
      ...updated.where((host) => host.isOnline),
      ...updated.where((host) => !host.isOnline),
    ];
  }

  @override
  void dispose() {
    demoScheduleStore.coinChanges.removeListener(_reloadWalletBalance);
    _presenceSub?.cancel();
    _cityController.dispose();
    super.dispose();
  }

  Future<void> _loadHosts({
    bool forceRefresh = false,
    bool showLoading = true,
  }) async {
    if (showLoading) {
      setState(() {
        _isLoadingHosts = true;
        _hostsError = null;
      });
    }

    final loadStartedAt = DateTime.now();
    try {
      final talents = await TalentService.getAllTalents(
        forceRefresh: forceRefresh,
      );
      final hosts = _mapTalentsToHosts(talents);

      if (!mounted) {
        return;
      }

      if (forceRefresh) {
        // Fresh from the server, so it has every switch made before the
        // request. Keep only those that arrived while it was loading.
        _liveOnline.removeWhere((_, live) => live.at.isBefore(loadStartedAt));
      }
      setState(() {
        _hosts = _withLiveOnline(hosts);
        _isLoadingHosts = false;
        _hostsError = null;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isLoadingHosts = false;
        _hostsError = tr(
          'Failed to load the talent list. Please try again.',
          'Gagal memuat daftar talent. Coba lagi.',
        );
      });
    }
  }

  Future<void> _loadWalletBalance({bool forceRefresh = false}) async {
    try {
      final balance = await UserWalletService.getAvailableCoinBalance(
        forceRefresh: forceRefresh,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _availableCoinBalance = balance;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
    }
  }

  Future<void> _refreshHomeData() async {
    await Future.wait<void>([
      _loadHosts(forceRefresh: true, showLoading: false),
      _loadWalletBalance(forceRefresh: true),
      _loadBookings(),
    ]);
  }

  List<DemoUserHost> _mapTalentsToHosts(List<Map<String, dynamic>> talents) =>
      mapTalentsToHosts(talents);

  String _formatCoinBalance(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();

    for (var index = 0; index < digits.length; index += 1) {
      final remaining = digits.length - index;
      buffer.write(digits[index]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write(',');
      }
    }

    final formatted = buffer.toString();
    return value < 0 ? '-$formatted' : formatted;
  }

  Future<void> _openScheduleNotifications(
    List<DemoScheduleNotification> notifications,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.48,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFFFFFBF6),
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  Center(
                    child: Container(
                      width: 54,
                      height: 5,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD8CCC0),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Schedule Notifications', 'Notifikasi Jadwal'),
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF241B15),
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              tr(
                                'Accepted and rejected schedule updates from talents.',
                                'Pembaruan jadwal yang diterima atau ditolak talent.',
                              ),
                              style: TextStyle(color: Color(0xFF887F79)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (notifications.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Text(
                        tr(
                          'No schedule notifications from talents yet.',
                          'Belum ada notifikasi jadwal dari talent.',
                        ),
                        style: TextStyle(color: Color(0xFF6A625B)),
                      ),
                    )
                  else
                    ...notifications.map(
                      (item) => Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: item.isPositive
                                    ? const Color(0xFFE6F7EC)
                                    : const Color(0xFFFFE8E8),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                item.isPositive
                                    ? Icons.check_circle_rounded
                                    : Icons.cancel_rounded,
                                color: item.isPositive
                                    ? const Color(0xFF218C4F)
                                    : const Color(0xFFD54343),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.body,
                                    style: const TextStyle(
                                      color: Color(0xFF6D655F),
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${eventTypeLabel(item.request.eventType)} • ${item.request.dateLabel}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: item.isPositive
                                          ? const Color(0xFF218C4F)
                                          : const Color(0xFFD54343),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final sourceHosts = _hosts;
    final cities = [
      tr('All Cities', 'Semua Kota'),
      ...{for (final host in sourceHosts) host.city}.toList()..sort(),
    ];

    final filteredHosts = sourceHosts.where((host) {
      final matchCity =
          selectedCity == 'All Cities' ||
          selectedCity == 'Semua Kota' ||
          host.city == selectedCity;
      final matchQuery =
          searchQuery.isEmpty ||
          host.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
          host.city.toLowerCase().contains(searchQuery.toLowerCase());
      final matchFilter = switch (activeFilter) {
        'online' => host.isOnline,
        'vip' => host.badges.any(
          (badge) => badge.toLowerCase().contains('vip'),
        ),
        _ => true,
      };
      return matchCity && matchQuery && matchFilter;
    }).toList();
    final topHosts = filteredHosts.take(3).toList();
    final newHosts = filteredHosts.length > 3
        ? filteredHosts.skip(3).toList()
        : <DemoUserHost>[];

    return ValueListenableBuilder<List<DemoMeetRequest>>(
      valueListenable: demoScheduleStore,
      builder: (context, value, child) {
        final notifications = demoScheduleStore.notifications;

        if (_isLoadingHosts && _hosts.isEmpty) {
          return Scaffold(
            backgroundColor: const Color(0xFFF5F1E8),
            bottomNavigationBar: widget.showBottomNav
                ? const UserBottomNav(currentRoute: '/home')
                : null,
            body: SafeArea(
              bottom: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                children: [
                  Container(
                    width: 160,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE9DED0),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: 220,
                    height: 14,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE9DED0),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 24),
                  ...List.generate(2, (sectionIndex) {
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: sectionIndex == 0 ? 28 : 0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 110,
                            height: 18,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE9DED0),
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: List.generate(3, (cardIndex) {
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: cardIndex == 2 ? 0 : 16,
                                  ),
                                  child: Column(
                                    children: [
                                      AspectRatio(
                                        aspectRatio: 0.78,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFE9DED0),
                                            borderRadius: BorderRadius.circular(
                                              22,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        width: double.infinity,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE9DED0),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Container(
                                        width: 70,
                                        height: 12,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE9DED0),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: const Color(0xFFF5F1E8),
          bottomNavigationBar: widget.showBottomNav
              ? const UserBottomNav(currentRoute: '/home')
              : null,
          body: SafeArea(
            bottom: false,
            child: SkeletonRefresh(
              skeleton: const SkeletonPage(),
              background: const Color(0xFFF5F1E8),
              onRefresh: _refreshHomeData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                tr('Attention', 'Perhatian'),
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Row(
                                children: [
                                  Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black12,
                                          blurRadius: 2,
                                        ),
                                      ],
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.account_balance_wallet,
                                          color: Colors.amber,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 4),
                                        CoinText(
                                          '🪙 ${_formatCoinBalance(_availableCoinBalance)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Stack(
                                    children: [
                                      IconButton(
                                        onPressed: () =>
                                            _openScheduleNotifications(
                                              notifications,
                                            ),
                                        icon: const Icon(
                                          Icons.notifications,
                                          color: Colors.brown,
                                          size: 28,
                                        ),
                                      ),
                                      if (notifications.isNotEmpty)
                                        Positioned(
                                          right: 4,
                                          top: 2,
                                          child: Container(
                                            width: 18,
                                            height: 18,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFE34B57),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                '${notifications.length}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tr(
                              'Find Someone to Talk With',
                              'Cari Teman Bicara',
                            ),
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // Search
                          TextField(
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                Icons.search,
                                color: Colors.grey,
                              ),
                              hintText: tr(
                                'Search by name or city...',
                                'Cari nama atau kota...',
                              ),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 0,
                                horizontal: 0,
                              ),
                            ),
                            onChanged: (val) =>
                                setState(() => searchQuery = val),
                          ),
                          const SizedBox(height: 12),
                          // City Selector
                          Stack(
                            children: [
                              TextField(
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(
                                    Icons.location_on,
                                    color: Colors.grey,
                                  ),
                                  hintText: tr(
                                    'Search cities...',
                                    'Cari kota...',
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide.none,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 0,
                                    horizontal: 0,
                                  ),
                                ),
                                controller: _cityController,
                                onChanged: (val) => setState(() {
                                  citySearchQuery = val;
                                  showCityDropdown = true;
                                }),
                                onTap: () =>
                                    setState(() => showCityDropdown = true),
                              ),
                              if (showCityDropdown)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 48,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black12,
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    constraints: const BoxConstraints(
                                      maxHeight: 180,
                                    ),
                                    child: ListView(
                                      shrinkWrap: true,
                                      children: cities
                                          .where(
                                            (city) =>
                                                city.toLowerCase().contains(
                                                  citySearchQuery.toLowerCase(),
                                                ),
                                          )
                                          .map(
                                            (city) => ListTile(
                                              leading: const Icon(
                                                Icons.location_on,
                                                size: 18,
                                                color: Colors.grey,
                                              ),
                                              title: Text(city),
                                              selected: selectedCity == city,
                                              onTap: () {
                                                // Helps order Home to the
                                                // cities this user looks for.
                                                if (city != cities.first) {
                                                  TalentInterestService.searchCity(
                                                    city,
                                                  );
                                                }
                                                setState(() {
                                                  selectedCity = city;
                                                  citySearchQuery = city;
                                                  _cityController.text = city;
                                                  showCityDropdown = false;
                                                });
                                              },
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Filter
                          SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children:
                                  [
                                    ('people', tr('People', 'Orang')),
                                    ('online', tr('Online', 'Daring')),
                                    ('new', tr('New', 'Baru')),
                                    ('vip', 'VIP'),
                                  ].map((entry) {
                                    final (filter, label) = entry;
                                    final selected = activeFilter == filter;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: ChoiceChip(
                                        label: Text(label),
                                        selected: selected,
                                        selectedColor: Colors.brown,
                                        backgroundColor: Colors.white,
                                        labelStyle: TextStyle(
                                          color: selected
                                              ? Colors.white
                                              : Colors.brown,
                                        ),
                                        onSelected: (_) => setState(
                                          () => activeFilter = filter,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                            ),
                          ),
                          if (_hostsError != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEFEA),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr(
                                        'Failed to load the latest data. Showing the last available data.',
                                        'Gagal memuat data terbaru. Menampilkan data terakhir yang tersedia.',
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF8A4E2A),
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      _loadHosts(forceRefresh: true);
                                      _loadWalletBalance(forceRefresh: true);
                                    },
                                    child: Text(tr('Try again', 'Coba lagi')),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (topHosts.isNotEmpty)
                      _buildHostSection(
                        title: tr('Top Hosts', 'Talent Teratas'),
                        sectionHosts: topHosts,
                      ),

                    if (newHosts.isNotEmpty)
                      _buildHostSection(
                        title: tr('New Hosts', 'Talent Baru'),
                        sectionHosts: newHosts,
                      ),

                    // No Results
                    if (topHosts.isEmpty && newHosts.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Text(
                          tr(
                            'No hosts found matching your search',
                            'Tidak ada talent yang cocok dengan pencarianmu',
                          ),
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHostSection({
    required String title,
    required List<DemoUserHost> sectionHosts,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              TextButton(
                onPressed: () {},
                child: Text(
                  tr('See All >', 'Lihat Semua >'),
                  style: TextStyle(color: Colors.brown),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 16.0;
              final columns = constraints.maxWidth < 420 ? 2 : 3;
              final itemWidth =
                  (constraints.maxWidth - (spacing * (columns - 1))) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: 20,
                children: List.generate(sectionHosts.length, (idx) {
                  return SizedBox(
                    width: itemWidth,
                    child: UserHostCard(
                      host: sectionHosts[idx],
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/profile',
                        arguments: sectionHosts[idx],
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ],
      ),
    );
  }
}
