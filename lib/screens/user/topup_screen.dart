import 'package:flutter/material.dart';

import '../../core/l10n/app_language.dart';
import '../../core/services/coin_package_service.dart';
import '../shared/coin_text.dart';
import '../shared/skeleton.dart';
import 'user_ui_shared.dart';
import 'voucher_redeem_sheet.dart';

const _topupGradient = [Color(0xFFA96935), Color(0xFFC67334)];
const _offRed = Color(0xFFE5484D);
const _ink = Color(0xFF3B2A20);
const _muted = Color(0xFF8E8881);

/// Top-up: the coin packages the admin put on sale. A tap opens the
/// package's detail, from where the user goes on to pay.
class TopUpScreen extends StatefulWidget {
  const TopUpScreen({super.key, this.loadPackages, this.onChoosePayment});

  /// Where the packages come from; the server by default.
  final Future<List<CoinPackageData>> Function()? loadPackages;

  /// Called by "Pilih metode pembayaran" in a package's detail.
  final void Function(BuildContext context, CoinPackageData package)?
  onChoosePayment;

  @override
  State<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends State<TopUpScreen> {
  List<CoinPackageData>? _packages;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final packages = await (widget.loadPackages ?? CoinPackageService.fetch)
          .call();
      if (mounted) {
        setState(() => _packages = packages);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  void _openPackage(CoinPackageData package) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => CoinPackageSheet(
        package: package,
        onChoosePayment: () {
          final choose = widget.onChoosePayment ?? _paymentComingSoon;
          choose(sheetContext, package);
        },
      ),
    );
  }

  /// Until Midtrans is connected: say so, and charge nothing.
  static void _paymentComingSoon(BuildContext context, CoinPackageData _) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          tr(
            'Online payment is coming soon. Nothing has been charged.',
            'Pembayaran online segera hadir. Belum ada yang ditagih.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFBF6),
      body: Column(
        children: [
          _header(context),
          Expanded(
            child: RefreshIndicator(
              color: userAmberDark,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const VoucherRedeemCard(),
                  const SizedBox(height: 24),
                  Text(
                    tr('Choose a coin package', 'Pilih paket koin'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'Tap a package to see the details.',
                      'Ketuk paket untuk melihat detailnya.',
                    ),
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                  const SizedBox(height: 18),
                  _body(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: _topupGradient),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 22),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(
                  Icons.chevron_left_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Top Up Coins', 'Isi Ulang Koin'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(
                        'Coins for calls, chats and meetups',
                        'Koin untuk telepon, chat, dan meetup',
                      ),
                      style: const TextStyle(
                        color: Color(0xE6FFFFFF),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const CoinIcon(size: 44),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    final packages = _packages;
    if (packages == null && !_failed) {
      return const _PackageGridSkeleton();
    }
    if (packages == null) {
      return _Notice(
        icon: Icons.wifi_off_rounded,
        text: tr(
          'Packages could not be loaded. Check your connection.',
          'Paket belum bisa dimuat. Periksa koneksimu.',
        ),
        actionLabel: tr('Try again', 'Coba lagi'),
        onAction: _load,
      );
    }
    if (packages.isEmpty) {
      return _Notice(
        icon: Icons.inventory_2_outlined,
        text: tr(
          'No coin packages are on sale yet. Check back soon.',
          'Belum ada paket koin yang dijual. Cek lagi nanti ya.',
        ),
        actionLabel: tr('Refresh', 'Muat ulang'),
        onAction: _load,
      );
    }
    return _PackageGrid(
      children: [
        for (final package in packages)
          CoinPackageCard(
            key: ValueKey('coin-package-${package.id}'),
            package: package,
            onTap: () => _openPackage(package),
          ),
      ],
    );
  }
}

/// Two cards per row, each as tall as its content.
class _PackageGrid extends StatelessWidget {
  const _PackageGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        final width = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap + 6,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _PackageGridSkeleton extends StatelessWidget {
  const _PackageGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      key: const ValueKey('coin-packages-loading'),
      child: _PackageGrid(
        children: List.generate(
          4,
          (_) => const SkeletonBox(height: 176, radius: 22),
        ),
      ),
    );
  }
}

/// "OFF 10%" in red.
class _OffBadge extends StatelessWidget {
  const _OffBadge(this.percent, {this.large = false});

  final int percent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: large ? 10 : 7,
        vertical: large ? 4 : 3,
      ),
      decoration: BoxDecoration(
        color: _offRed,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'OFF $percent%',
        style: TextStyle(
          color: Colors.white,
          fontSize: large ? 13 : 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// The struck-through price before the discount.
class _OldPrice extends StatelessWidget {
  const _OldPrice(this.package, {this.size = 12});

  final CoinPackageData package;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      formatMoney(package.price, package.currency),
      style: TextStyle(
        fontSize: size,
        color: const Color(0xFFA8A29E),
        decoration: TextDecoration.lineThrough,
        decorationColor: const Color(0xFFA8A29E),
      ),
    );
  }
}

/// One package in the grid: coins, price and its discount.
class CoinPackageCard extends StatelessWidget {
  const CoinPackageCard({
    super.key,
    required this.package,
    required this.onTap,
  });

  final CoinPackageData package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            child: Ink(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFF7E6), Color(0xFFFFE4BF)],
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFF3CF94)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1FB45309),
                    blurRadius: 16,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
                child: Column(
                  children: [
                    const CoinIcon(size: 40),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        groupDigits(package.coins),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: _ink,
                        ),
                      ),
                    ),
                    Text(
                      tr('coins', 'koin'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 16,
                      child: package.hasDiscount
                          ? FittedBox(child: _OldPrice(package))
                          : null,
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: _topupGradient),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatMoney(package.finalPrice, package.currency),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (package.hasDiscount &&
            package.discountType == CoinDiscountType.percent)
          Positioned(
            top: 10,
            right: 10,
            child: _OffBadge(package.discountPercent),
          ),
        if (package.label.isNotEmpty)
          Positioned(
            top: -11,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFB45309),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  package.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
    );
  }
}

/// The detail of one package, shown when it is tapped.
class CoinPackageSheet extends StatelessWidget {
  const CoinPackageSheet({
    super.key,
    required this.package,
    required this.onChoosePayment,
  });

  final CoinPackageData package;
  final VoidCallback onChoosePayment;

  @override
  Widget build(BuildContext context) {
    final percent =
        package.hasDiscount && package.discountType == CoinDiscountType.percent;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5DED6),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF8B5A3C), Color(0xFFC67334)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    const CoinIcon(size: 64),
                    const SizedBox(height: 10),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        tr(
                          '${groupDigits(package.coins)} coins',
                          '${groupDigits(package.coins)} koin',
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (package.label.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          package.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Price', 'Harga'),
                          style: const TextStyle(color: _muted, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        if (package.hasDiscount)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Row(
                              children: [
                                _OldPrice(package, size: 15),
                                if (percent) ...[
                                  const SizedBox(width: 8),
                                  _OffBadge(
                                    package.discountPercent,
                                    large: true,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatMoney(package.finalPrice, package.currency),
                            key: const ValueKey('coin-package-final-price'),
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              color: userAmberDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7EC),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.bolt_rounded,
                      color: Color(0xFFC67334),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(
                          'Coins go to your wallet as soon as the payment is confirmed.',
                          'Koin masuk ke dompetmu begitu pembayaran terkonfirmasi.',
                        ),
                        style: const TextStyle(fontSize: 12.5, color: _ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('coin-package-choose-payment'),
                  onPressed: onChoosePayment,
                  style: FilledButton.styleFrom(
                    backgroundColor: userAmberDark,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          tr(
                            'Choose payment method',
                            'Pilih metode pembayaran',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEDE4DA)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: const Color(0xFFC9A27E)),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              foregroundColor: userAmberDark,
              side: const BorderSide(color: Color(0xFFE2C9AE)),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
