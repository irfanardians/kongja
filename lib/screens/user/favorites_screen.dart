import 'package:flutter/material.dart';

import '../../core/services/favorite_service.dart';
import 'talent_host_mapper.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/skeleton.dart';

/// The talents the user liked with the heart on their page, last liked
/// first. Unliking removes a talent at once; a new like shows up as soon as
/// the server saved it, without reloading.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  List<DemoUserHost> _hosts = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    FavoriteService.likedIds.addListener(_likesChanged);
    FavoriteService.savedChanges.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    FavoriteService.likedIds.removeListener(_likesChanged);
    FavoriteService.savedChanges.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _isLoading = _hosts.isEmpty;
      _error = null;
    });
    try {
      final talents = await FavoriteService.getFavorites();
      if (!mounted) {
        return;
      }
      // A heart may have changed while this loaded: follow the hearts.
      final liked = FavoriteService.likedIds.value;
      setState(() {
        _hosts = mapTalentsToHosts(
          talents
              .where((talent) => liked.contains('${talent['account_id']}'))
              .toList(growable: false),
        );
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = tr(
          'Favorites could not be loaded. Pull down to try again.',
          'Favorit belum bisa dimuat. Tarik ke bawah untuk mencoba lagi.',
        );
        _isLoading = false;
      });
    }
  }

  /// A heart tapped on a talent's page: an unliked talent leaves at once. A
  /// newly liked one is fetched once the server saved it ([_load] runs on
  /// [FavoriteService.savedChanges]), since asking earlier returns the old
  /// list.
  void _likesChanged() {
    final liked = FavoriteService.likedIds.value;
    final shown = {for (final host in _hosts) host.accountId};
    if (shown.difference(liked).isNotEmpty && mounted) {
      setState(() {
        _hosts = _hosts
            .where((host) => liked.contains(host.accountId))
            .toList(growable: false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: userCreamBackground,
      bottomNavigationBar: widget.showBottomNav
          ? const UserBottomNav(currentRoute: '/favorites')
          : null,
      body: SafeArea(
        bottom: false,
        child: SkeletonRefresh(
          background: userCreamBackground,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            children: [
              Row(
                children: [
                  Icon(
                    Icons.favorite_rounded,
                    color: Color(0xFFE34A57),
                    size: 28,
                  ),
                  SizedBox(width: 8),
                  Text(
                    tr('Favorites', 'Favorit'),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _hosts.isEmpty
                    ? tr('Talents you like', 'Talent yang kamu sukai')
                    : tr(
                        '${_hosts.length} talents you like',
                        '${_hosts.length} talent yang kamu sukai',
                      ),
                style: const TextStyle(color: Color(0xFF7D7670), fontSize: 15),
              ),
              const SizedBox(height: 24),
              if (_isLoading)
                const SkeletonList(rows: 5, padding: EdgeInsets.zero)
              else if (_hosts.isEmpty)
                _EmptyFavorites(error: _error)
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 16.0;
                    final itemWidth =
                        (constraints.maxWidth - (spacing * 2)) / 3;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: 22,
                      children: [
                        for (final host in _hosts)
                          SizedBox(
                            width: itemWidth,
                            child: UserHostCard(
                              host: host,
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/profile',
                                arguments: host,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  const _EmptyFavorites({this.error});

  final String? error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            error == null
                ? Icons.favorite_border_rounded
                : Icons.cloud_off_rounded,
            size: 56,
            color: const Color(0xFFD5CCC3),
          ),
          const SizedBox(height: 14),
          Text(
            error ??
                tr(
                  'You have not liked any talent yet.\nOpen a talent\'s profile and tap the heart icon in the top right corner.',
                  'Belum ada talent yang kamu sukai.\nBuka profil talent dan '
                      'ketuk ikon hati di pojok kanan atas.',
                ),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF7D7670), height: 1.4),
          ),
        ],
      ),
    );
  }
}
