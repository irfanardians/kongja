import '../shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/wallet_history_service.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../../shared/demo_schedule_store.dart';
import '../shared/skeleton.dart';

const _green = Color(0xFF2FA655);
const _red = Color(0xFFD34C4C);
const _ink = Color(0xFF1F1A17);
const _soft = Color(0xFF7E7770);
const _line = Color(0xFFF0ECE8);

List<String> get _months => monthNamesShort;

String _two(int value) => value.toString().padLeft(2, '0');

/// "5 Des 2026"
String formatHistoryDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

/// "14:30"
String formatHistoryTime(DateTime date) =>
    '${_two(date.hour)}:${_two(date.minute)}';

/// "1.250"
String formatCoins(int value) {
  final digits = value.abs().toString();
  final out = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      out.write('.');
    }
    out.write(digits[i]);
  }
  return out.toString();
}

/// "Rp 50.000"
String formatRupiah(double value) => 'Rp ${formatCoins(value.round())}';

/// "1 jam 5 menit", "12 menit", "45 detik"
String formatSessionDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes % 60;
  if (hours > 0) {
    return minutes > 0
        ? tr('$hours h $minutes min', '$hours jam $minutes menit')
        : tr('$hours h', '$hours jam');
  }
  if (duration.inMinutes > 0) {
    return tr('${duration.inMinutes} min', '${duration.inMinutes} menit');
  }
  return tr('${duration.inSeconds} sec', '${duration.inSeconds} detik');
}

/// "Hari ini", "Kemarin" or the date.
String historyDayLabel(DateTime date, DateTime now) {
  final day = DateTime(date.year, date.month, date.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) {
    return tr('Today', 'Hari ini');
  }
  if (diff == 1) {
    return tr('Yesterday', 'Kemarin');
  }
  return formatHistoryDate(date);
}

String serviceLabel(String category) => switch (category) {
  'topup' => tr('Top up', 'Isi ulang'),
  'voucher' => 'Voucher',
  'chat' => tr('Chat', 'Obrolan'),
  'telephone' => tr('Phone call', 'Telepon'),
  'video' => tr('Video call', 'Panggilan video'),
  'meet' => tr('Meetup', 'Pertemuan'),
  _ => tr('Adjustment', 'Penyesuaian'),
};

IconData _categoryIcon(String category) => switch (category) {
  'topup' => Icons.add_card_rounded,
  'voucher' => Icons.card_giftcard_rounded,
  'chat' => Icons.chat_bubble_outline_rounded,
  'telephone' => Icons.call_rounded,
  'video' => Icons.videocam_rounded,
  'meet' => Icons.place_outlined,
  _ => Icons.tune_rounded,
};

Color _categoryColor(String category) => switch (category) {
  'topup' || 'voucher' => _green,
  'chat' => const Color(0xFF3A7BD5),
  'telephone' => const Color(0xFF8F5A38),
  'video' => const Color(0xFF8E44AD),
  'meet' => const Color(0xFFE08A00),
  _ => _soft,
};

(String, Color) _statusLabel(String status) => switch (status) {
  'held' => (tr('Held', 'Ditahan'), const Color(0xFFE08A00)),
  'paid' => (
    tr('Paid to talent', 'Dibayar ke talent'),
    const Color(0xFF8F5A38),
  ),
  'refunded' => (tr('Refunded', 'Dikembalikan'), const Color(0xFF3A7BD5)),
  _ => (tr('Successful', 'Berhasil'), _green),
};

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({super.key});

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  String _filter = 'all';
  WalletHistory? _history;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final history = await WalletHistoryService.getUserHistory();
      if (!mounted) {
        return;
      }
      setState(() {
        _history = history;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = tr(
          'Transaction history could not be loaded. Pull to try again.',
          'Riwayat transaksi belum bisa dimuat. Tarik untuk mencoba lagi.',
        );
        _isLoading = false;
      });
    }
  }

  List<WalletTransaction> get _visible {
    final all = _history?.transactions ?? const <WalletTransaction>[];
    return switch (_filter) {
      'topup' => all.where((item) => item.isTopup).toList(),
      'service' => all.where((item) => !item.isTopup).toList(),
      _ => all,
    };
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              history: history,
              onTopUp: () async {
                await Navigator.pushNamed(context, '/topup');
                if (mounted) {
                  _load();
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
              child: Row(
                children: [
                  _filterChip('all', tr('All', 'Semua')),
                  const SizedBox(width: 8),
                  _filterChip('topup', tr('Top up', 'Isi ulang')),
                  const SizedBox(width: 8),
                  _filterChip('service', tr('Services', 'Layanan')),
                ],
              ),
            ),
            Expanded(
              child: SkeletonRefresh(
                skeleton: const SkeletonList(avatar: false, rows: 8),
                onRefresh: _load,
                child: _buildList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_isLoading && _history == null) {
      return const SkeletonList(avatar: false, rows: 8);
    }
    final items = _visible;
    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(40),
        children: [
          const SizedBox(height: 40),
          Icon(
            _error != null
                ? Icons.cloud_off_rounded
                : Icons.receipt_long_outlined,
            size: 56,
            color: const Color(0xFFD5CCC3),
          ),
          const SizedBox(height: 14),
          Text(
            _error ??
                switch (_filter) {
                  'topup' => tr('No top ups yet.', 'Belum ada isi ulang.'),
                  'service' => tr(
                    'No service transactions yet. Coins for calls, video calls and meetups will be recorded here.',
                    'Belum ada transaksi layanan. Koin untuk telepon, panggilan video dan pertemuan akan tercatat di sini.',
                  ),
                  _ => tr('No transactions yet.', 'Belum ada transaksi.'),
                },
            textAlign: TextAlign.center,
            style: const TextStyle(color: _soft, height: 1.4),
          ),
        ],
      );
    }

    final now = DateTime.now();
    final children = <Widget>[];
    String? lastDay;
    for (final item in items) {
      final day = historyDayLabel(item.createdAt, now);
      if (day != lastDay) {
        lastDay = day;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Text(
              day,
              style: const TextStyle(
                color: _soft,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        );
      }
      children.add(
        _TransactionTile(
          item: item,
          onTap: () => showTransactionDetailSheet(context, item),
        ),
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      children: children,
    );
  }

  Widget _filterChip(String value, String label) {
    final active = _filter == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _filter = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: active ? userAmberDark : const Color(0xFFF1EEEA),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF6E665F),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.history, required this.onTopUp});

  final WalletHistory? history;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    final history = this.history;
    final held = history?.heldCoins ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 24, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF8F5A38), Color(0xFFB57440)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(
                  Icons.chevron_left_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                tr('Transaction History', 'Riwayat Transaksi'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Coin balance', 'Saldo koin'),
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      CoinText(
                        history?.availableCoins == null
                            ? '🪙 -'
                            : '🪙 ${formatCoins(history!.availableCoins!)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (held > 0)
                        CoinText(
                          tr(
                            '🪙 ${formatCoins(held)} on hold',
                            '🪙 ${formatCoins(held)} sedang ditahan',
                          ),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: onTopUp,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: userAmberDark,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(tr('Top up', 'Isi ulang')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              children: [
                Expanded(
                  child: _summaryCard(
                    Icons.arrow_upward_rounded,
                    tr('Total topped up', 'Total isi ulang'),
                    history?.totalTopUp,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _summaryCard(
                    Icons.arrow_downward_rounded,
                    tr('Total spent', 'Total dipakai'),
                    history?.totalSpent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(IconData icon, String label, int? value) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          CoinText(
            value == null ? '🪙 -' : '🪙 ${formatCoins(value)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryBadge extends StatelessWidget {
  const _CategoryBadge({required this.category, this.size = 40});

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(_categoryIcon(category), color: color, size: size / 2),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = _statusLabel(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TalentAvatar extends StatelessWidget {
  const _TalentAvatar({required this.talent, this.radius = 10});

  final WalletCounterparty talent;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = talent.avatarUrl;
    final initial = talent.displayName.isEmpty
        ? '?'
        : talent.displayName.characters.first.toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFF4EDE4),
      foregroundImage: url == null || url.isEmpty ? null : NetworkImage(url),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.9,
          color: userAmberDark,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({required this.item, required this.onTap});

  final WalletTransaction item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final talent = item.counterparty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                _CategoryBadge(category: item.category),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (talent != null) ...[
                            _TalentAvatar(talent: talent, radius: 9),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              '${serviceLabel(item.category)} · '
                              '${formatHistoryTime(item.createdAt)}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: _soft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    CoinText(
                      '${item.isCredit ? '+' : '-'}🪙 ${formatCoins(item.coinAmount)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: item.isCredit ? _green : _red,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _StatusChip(status: item.status),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The detail of one transaction: the invoice of a top up, or the session
/// and the talent it was with.
Future<void> showTransactionDetailSheet(
  BuildContext context,
  WalletTransaction item,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) =>
          TransactionDetailView(item: item, controller: controller),
    ),
  );
}

class TransactionDetailView extends StatelessWidget {
  const TransactionDetailView({super.key, required this.item, this.controller});

  final WalletTransaction item;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final invoice = item.invoice;
    final talent = item.counterparty;
    final service = item.service;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE0D8CF),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Center(child: _CategoryBadge(category: item.category, size: 56)),
        const SizedBox(height: 12),
        Text(
          invoice != null
              ? tr('Top-up invoice', 'Faktur isi ulang')
              : item.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 6),
        CoinText(
          '${item.isCredit ? '+' : '-'}🪙 ${formatCoins(item.coinAmount)}',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: item.isCredit ? _green : _red,
          ),
        ),
        const SizedBox(height: 8),
        Center(child: _StatusChip(status: item.status)),
        const SizedBox(height: 22),
        if (invoice != null)
          _InvoiceCard(invoice: invoice)
        else if (talent != null) ...[
          _TalentCard(talent: talent, category: item.category),
          const SizedBox(height: 14),
        ],
        if (invoice == null)
          _DetailCard(
            rows: [
              (tr('Service', 'Layanan'), serviceLabel(item.category)),
              if (service?.startedAt != null)
                (
                  tr('Start', 'Mulai'),
                  '${formatHistoryDate(service!.startedAt!)}, '
                      '${formatHistoryTime(service.startedAt!)}',
                ),
              if (service?.endedAt != null)
                (
                  tr('End', 'Selesai'),
                  '${formatHistoryDate(service!.endedAt!)}, '
                      '${formatHistoryTime(service.endedAt!)}',
                ),
              if (service?.duration != null)
                (
                  tr('Duration', 'Durasi'),
                  formatSessionDuration(service!.duration!),
                ),
              if (service?.date != null)
                (tr('Meetup date', 'Tanggal pertemuan'), service!.date!),
              if (service?.startHour != null)
                (
                  tr('Start time', 'Jam mulai'),
                  '${_two(service!.startHour!)}:00',
                ),
              if (service?.durationHours != null)
                (
                  tr('Meetup length', 'Lama pertemuan'),
                  tr(
                    '${service!.durationHours} hours',
                    '${service.durationHours} jam',
                  ),
                ),
              if (service?.eventType != null)
                (tr('Event', 'Acara'), eventTypeLabel(service!.eventType!)),
              ('Status', _statusLabel(item.status).$1),
              (
                tr('Transaction time', 'Waktu transaksi'),
                '${formatHistoryDate(item.createdAt)}, '
                    '${formatHistoryTime(item.createdAt)}',
              ),
              (
                tr('Balance after', 'Saldo setelahnya'),
                '🪙 ${formatCoins(item.balanceAfter)}',
              ),
            ],
          ),
        const SizedBox(height: 14),
        _DetailCard(
          rows: [(tr('Transaction ID', 'ID transaksi'), item.id)],
          copyable: true,
        ),
        if (item.status == 'held') ...[
          const SizedBox(height: 14),
          _Note(
            tr(
              'Coins are held while the session runs. They are paid to the talent when the session finishes, or returned to your balance if the session is cancelled.',
              'Koin ditahan selama sesi berjalan. Koin dibayarkan ke talent saat '
                  'sesi selesai, atau kembali ke saldo kamu jika sesi batal.',
            ),
          ),
        ],
      ],
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice});

  final WalletInvoice invoice;

  @override
  Widget build(BuildContext context) {
    final price = invoice.priceAmount;
    final rate = invoice.exchangeRate;
    final paidAt = invoice.paidAt;
    return Column(
      children: [
        _DetailCard(
          rows: [
            (tr('Invoice no.', 'No. faktur'), invoice.invoiceNumber),
            if (paidAt != null)
              (
                tr('Date', 'Tanggal'),
                '${formatHistoryDate(paidAt)}, ${formatHistoryTime(paidAt)}',
              ),
            (
              tr('Number of coins', 'Jumlah koin'),
              '🪙 ${formatCoins(invoice.coinAmount)}',
            ),
            if (rate != null && rate > 0)
              (tr('Price per coin', 'Harga per koin'), formatRupiah(rate)),
            (
              tr('Payment method', 'Metode bayar'),
              invoice.paymentMethod ?? '-',
            ),
            if (invoice.notes != null) (tr('Note', 'Catatan'), invoice.notes!),
          ],
          copyable: true,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF8EF),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('Total paid', 'Total dibayar'),
                  style: TextStyle(fontWeight: FontWeight.w700, color: _ink),
                ),
              ),
              Text(
                price == null || price <= 0 ? '-' : formatRupiah(price),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  color: _green,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TalentCard extends StatelessWidget {
  const _TalentCard({required this.talent, required this.category});

  final WalletCounterparty talent;
  final String category;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF8F4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          _TalentAvatar(talent: talent, radius: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Transaction with talent', 'Transaksi dengan talent'),
                  style: TextStyle(fontSize: 12, color: _soft),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        talent.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: _ink,
                        ),
                      ),
                    ),
                    if (talent.countryCode != null) ...[
                      const SizedBox(width: 6),
                      UserFlagBadge(
                        countryCode: talent.countryCode!,
                        size: 20,
                        borderWidth: 1.5,
                        innerPadding: 2,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Icon(_categoryIcon(category), color: _categoryColor(category)),
        ],
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.rows, this.copyable = false});

  final List<(String, String)> rows;
  final bool copyable;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: _line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      rows[i].$1,
                      style: const TextStyle(color: _soft, fontSize: 13),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onLongPress: copyable
                          ? () {
                              Clipboard.setData(
                                ClipboardData(text: rows[i].$2),
                              );
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr(
                                      '${rows[i].$1} copied',
                                      '${rows[i].$1} disalin',
                                    ),
                                  ),
                                ),
                              );
                            }
                          : null,
                      child: CoinText(
                        rows[i].$2,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: _ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: Color(0xFFE08A00),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12.5, color: _ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
