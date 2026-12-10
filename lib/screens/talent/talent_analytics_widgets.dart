import 'package:flutter/material.dart';

import '../../core/services/talent_analytics_service.dart';
import '../../core/l10n/app_language.dart';

const _barColor = Color(0xFFC2410C);
const _barIdle = Color(0xFFF2B98F);
const _gridColor = Color(0xFFEDE7E0);
const _mutedText = Colors.black54;

List<String> get _dayNames => weekdayNamesShort;
List<String> get _monthNames => monthNamesShort;

/// 1000 -> "1.000".
String formatCoins(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[index]);
  }
  return buffer.toString();
}

/// "Sel, 8 Des".
String formatEarningDay(DateTime date) =>
    '${_dayNames[date.weekday - 1]}, ${date.day} ${_monthNames[date.month - 1]}';

/// A clean top for the axis: 1, 2 or 5 times a power of ten, at least [max].
int niceAxisTop(int max) {
  if (max <= 0) {
    return 100;
  }
  var step = 1;
  while (step * 10 <= max) {
    step *= 10;
  }
  for (final factor in const [1, 2, 5, 10]) {
    if (step * factor >= max) {
      return step * factor;
    }
  }
  return step * 10;
}

/// The talent's own coins, and, only while in an agency, what went to it.
class TalentCoinsCard extends StatelessWidget {
  const TalentCoinsCard({super.key, required this.coins});

  final TalentCoins coins;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Personal coins', 'Koin pribadi'),
            style: TextStyle(color: _mutedText, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            '🪙 ${formatCoins(coins.personalBalance)}',
            key: const ValueKey('talent-personal-coins'),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          Text(
            coins.pendingWithdraw > 0
                ? tr(
                    'Yours · 🪙 ${formatCoins(coins.pendingWithdraw)} being withdrawn',
                    'Milikmu · 🪙 ${formatCoins(coins.pendingWithdraw)} sedang dicairkan',
                  )
                : tr('Yours, can be withdrawn', 'Milikmu, bisa dicairkan'),
            style: const TextStyle(color: _mutedText, fontSize: 12),
          ),
          if (coins.inAgency) ...[
            const Divider(height: 26),
            Row(
              children: [
                const Icon(
                  Icons.business_rounded,
                  size: 18,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(
                      'Goes to ${coins.agencyName} · 30 days',
                      'Masuk ke ${coins.agencyName} · 30 hari',
                    ),
                    style: const TextStyle(color: _mutedText, fontSize: 13),
                  ),
                ),
                Text(
                  '🪙 ${formatCoins(coins.agencyLast30Days)}',
                  key: const ValueKey('talent-agency-coins'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Earnings while in an agency go to the agency\'s balance. Payments are handled by the agency.',
                'Pendapatan selama tergabung di agensi masuk ke saldo agensi. '
                    'Pembayarannya diatur oleh agensi.',
              ),
              style: TextStyle(color: _mutedText, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

/// Coins received per day, switchable between the last 7 and 30 days. Tap a
/// bar to see that day's coins.
class TalentEarningsChart extends StatefulWidget {
  const TalentEarningsChart({super.key, required this.analytics});

  final TalentAnalytics analytics;

  @override
  State<TalentEarningsChart> createState() => _TalentEarningsChartState();
}

class _TalentEarningsChartState extends State<TalentEarningsChart> {
  bool _showMonth = false;
  int? _selected;

  List<DailyEarning> get _days =>
      _showMonth ? widget.analytics.month : widget.analytics.week;

  void _switchRange(bool month) {
    if (month == _showMonth) {
      return;
    }
    setState(() {
      _showMonth = month;
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final total = _showMonth
        ? widget.analytics.monthTotal
        : widget.analytics.weekTotal;
    final selected = _selected != null && _selected! < days.length
        ? days[_selected!]
        : null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Coin Earnings', 'Pendapatan Koin'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              _RangeSwitch(month: _showMonth, onChanged: _switchRange),
            ],
          ),
          const SizedBox(height: 14),
          // The headline: the range total, or the tapped day.
          Text(
            selected == null
                ? (_showMonth
                          ? tr(
                              'Total for the last 30 days',
                              'Total 30 hari terakhir',
                            )
                          : tr(
                              'Total for the last 7 days',
                              'Total 7 hari terakhir',
                            )) +
                      (widget.analytics.coins.inAgency
                          ? tr(
                              ' · including what went to the agency',
                              ' · termasuk yang masuk ke agensi',
                            )
                          : '')
                : formatEarningDay(selected.date),
            style: const TextStyle(color: _mutedText, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            '🪙 ${formatCoins(selected?.coins ?? total)}',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: _EarningsBars(
              days: days,
              selected: _selected,
              compactLabels: _showMonth,
              onTap: (index) =>
                  setState(() => _selected = _selected == index ? null : index),
            ),
          ),
          if (total == 0) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                'No coins came in during this period.',
                'Belum ada koin masuk di periode ini.',
              ),
              style: TextStyle(color: _mutedText, fontSize: 13),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              tr(
                'Tap a bar to see coins per day.',
                'Ketuk batang untuk melihat koin per hari.',
              ),
              style: TextStyle(color: _mutedText, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _RangeSwitch extends StatelessWidget {
  const _RangeSwitch({required this.month, required this.onChanged});

  final bool month;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(String label, bool isMonth) {
      final active = month == isMonth;
      return GestureDetector(
        onTap: () => onChanged(isMonth),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: active
                ? const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 6,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? Colors.black87 : _mutedText,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF3EEE8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(tr('7 Days', '7 Hari'), false),
          option(tr('30 Days', '30 Hari'), true),
        ],
      ),
    );
  }
}

/// Columns from one baseline with a recessive grid: thin bars, 4px rounded
/// tops, a 2px gap between neighbors, and the tapped bar in full color.
class _EarningsBars extends StatelessWidget {
  const _EarningsBars({
    required this.days,
    required this.selected,
    required this.compactLabels,
    required this.onTap,
  });

  final List<DailyEarning> days;
  final int? selected;
  final bool compactLabels;
  final ValueChanged<int> onTap;

  static const double _labelHeight = 22;
  // Room above the plot, so the top axis value is not cut off.
  static const double _topPad = 10;
  static const double _axisWidth = 44;

  String _axisLabel(int value) {
    if (value >= 10000) {
      final thousands = value / 1000;
      return '${thousands == thousands.roundToDouble() ? thousands.round() : thousands.toStringAsFixed(1)}K';
    }
    return formatCoins(value);
  }

  String _dayLabel(int index) {
    final date = days[index].date;
    if (!compactLabels) {
      return _dayNames[date.weekday - 1];
    }
    // Every 5th day back from today, so today is always labeled.
    return (days.length - 1 - index) % 5 == 0 ? '${date.day}' : '';
  }

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const SizedBox.shrink();
    }
    final top = niceAxisTop(
      days.map((day) => day.coins).reduce((a, b) => a > b ? a : b),
    );
    const ticks = 2; // 0, half and top.

    return LayoutBuilder(
      builder: (context, constraints) {
        final plotHeight = constraints.maxHeight - _labelHeight - _topPad;
        final plotWidth = constraints.maxWidth - _axisWidth;
        final slot = plotWidth / days.length;
        final barWidth = (compactLabels ? slot - 2 : slot * 0.55).clamp(
          2.0,
          24.0,
        );

        return Stack(
          children: [
            // Grid and axis values.
            for (var tick = 0; tick <= ticks; tick++)
              Positioned(
                left: 0,
                right: 0,
                top: _topPad + plotHeight - plotHeight * tick / ticks - 0.5,
                child: Row(
                  children: [
                    SizedBox(
                      width: _axisWidth - 6,
                      child: Transform.translate(
                        offset: const Offset(0, -7),
                        child: Text(
                          _axisLabel(top * tick ~/ ticks),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 10,
                            color: _mutedText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Container(height: 1, color: _gridColor)),
                  ],
                ),
              ),
            // Bars, each with a tap target the full height of its slot.
            Positioned(
              left: _axisWidth,
              right: 0,
              top: _topPad,
              bottom: 0,
              child: Row(
                children: [
                  for (var index = 0; index < days.length; index++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        label: tr(
                          '${formatEarningDay(days[index].date)}: ${formatCoins(days[index].coins)} coins',
                          '${formatEarningDay(days[index].date)}: ${formatCoins(days[index].coins)} koin',
                        ),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onTap(index),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: barWidth,
                                height: days[index].coins == 0
                                    ? 0
                                    : (plotHeight * days[index].coins / top)
                                          .clamp(3.0, plotHeight),
                                decoration: BoxDecoration(
                                  color: selected == null || selected == index
                                      ? _barColor
                                      : _barIdle,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: _labelHeight,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Text(
                                    _dayLabel(index),
                                    maxLines: 1,
                                    overflow: TextOverflow.visible,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: selected == index
                                          ? Colors.black87
                                          : _mutedText,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

const _tierNames = {
  'bronze': 'Bronze',
  'silver': 'Silver',
  'gold': 'Gold',
  'platinum': 'Platinum',
  'diamond': 'Diamond',
};

const _tierColors = {
  'bronze': Color(0xFFB87333),
  'silver': Color(0xFF8A94A6),
  'gold': Color(0xFFC9A227),
  'platinum': Color(0xFF5B8DA8),
  'diamond': Color(0xFF6C63FF),
};

String tierName(String level) =>
    _tierNames[level.toLowerCase()] ??
    (level.isEmpty ? 'Bronze' : level[0].toUpperCase() + level.substring(1));

/// The talent's tier and what each next tier needs. Meeting any one
/// condition of a tier is enough.
class TalentTierProgress extends StatelessWidget {
  const TalentTierProgress({super.key, required this.analytics});

  final TalentAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final current = analytics.currentLevel.toLowerCase();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Tier Requirements', 'Syarat Naik Tingkat'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              _TierBadge(level: current),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Requirements are based on coins and sessions in the last 30 days.',
              'Syarat dihitung dari koin dan sesi 30 hari terakhir.',
            ),
            style: TextStyle(color: _mutedText, fontSize: 13),
          ),
          if (analytics.keep case final keep?) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('talent-tier-keep'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: keep.met
                    ? const Color(0xFFEAF8EF)
                    : const Color(0xFFFFF3D6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'Requirements to stay at ${tierName(current)}',
                      'Syarat bertahan di ${tierName(current)}',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  _ConditionRow(
                    label: keep.label,
                    current: keep.current,
                    target: keep.target,
                    valueLabel: _conditionValue(keep),
                  ),
                ],
              ),
            ),
          ],
          for (final requirement in analytics.requirements) ...[
            const SizedBox(height: 14),
            _TierRequirementTile(
              requirement: requirement,
              analytics: analytics,
            ),
          ],
        ],
      ),
    );
  }
}

class _TierBadge extends StatelessWidget {
  const _TierBadge({required this.level});

  final String level;

  @override
  Widget build(BuildContext context) {
    final color = _tierColors[level] ?? _tierColors['bronze']!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.workspace_premium_rounded, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            tr('Tier ${tierName(level)}', 'Tingkat ${tierName(level)}'),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}

class _TierRequirementTile extends StatelessWidget {
  const _TierRequirementTile({
    required this.requirement,
    required this.analytics,
  });

  final TierRequirement requirement;
  final TalentAnalytics analytics;

  @override
  Widget build(BuildContext context) {
    final level = requirement.level.toLowerCase();
    final color = _tierColors[level] ?? _barColor;
    final String status;
    final IconData statusIcon;
    final Color statusColor;
    if (requirement.reached) {
      status = tr('Reached', 'Sudah dicapai');
      statusIcon = Icons.check_circle_rounded;
      statusColor = const Color(0xFF2BAE66);
    } else if (!requirement.decided) {
      status = tr('Requirements coming soon', 'Syarat segera diumumkan');
      statusIcon = Icons.hourglass_empty_rounded;
      statusColor = _mutedText;
    } else if (requirement.met) {
      status = tr('Requirement met', 'Syarat terpenuhi');
      statusIcon = Icons.check_circle_rounded;
      statusColor = const Color(0xFF2BAE66);
    } else {
      status = tr('Not met yet', 'Belum terpenuhi');
      statusIcon = Icons.radio_button_unchecked_rounded;
      statusColor = _mutedText;
    }

    final fromServer = requirement.conditions;
    final conditions = <Widget>[
      for (final condition in fromServer)
        _ConditionRow(
          label: condition.label,
          current: condition.current,
          target: condition.target,
          valueLabel: _conditionValue(condition),
        ),
      if (fromServer.isEmpty && requirement.memberDays != null)
        _ConditionRow(
          label: tr(
            'Be a member for at least ${requirement.memberDays} days',
            'Jadi anggota minimal ${requirement.memberDays} hari',
          ),
          current: analytics.memberDays,
          target: requirement.memberDays!,
          valueLabel: tr(
            '${analytics.memberDays} / ${requirement.memberDays} days',
            '${analytics.memberDays} / ${requirement.memberDays} hari',
          ),
        ),
      if (fromServer.isEmpty && requirement.coinsLast30Days != null)
        _ConditionRow(
          label: tr(
            'Receive ${formatCoins(requirement.coinsLast30Days!)} coins in 30 days',
            'Terima ${formatCoins(requirement.coinsLast30Days!)} koin dalam 30 hari',
          ),
          current: analytics.coinsLast30Days,
          target: requirement.coinsLast30Days!,
          valueLabel: tr(
            '${formatCoins(analytics.coinsLast30Days)} / ${formatCoins(requirement.coinsLast30Days!)} coins',
            '${formatCoins(analytics.coinsLast30Days)} / ${formatCoins(requirement.coinsLast30Days!)} koin',
          ),
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.workspace_premium_rounded, color: color, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tierName(level),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(statusIcon, size: 16, color: statusColor),
              const SizedBox(width: 4),
              Text(
                status,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: statusColor == _mutedText
                      ? _mutedText
                      : const Color(0xFF1E7A48),
                ),
              ),
            ],
          ),
          if (!requirement.reached && conditions.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var index = 0; index < conditions.length; index++) ...[
              if (index > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    requirement.matchAll ? 'dan' : 'atau',
                    style: const TextStyle(
                      fontSize: 12,
                      color: _mutedText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              conditions[index],
            ],
          ],
          if (!requirement.reached && requirement.note != null) ...[
            const SizedBox(height: 8),
            Text(
              requirement.note!,
              style: const TextStyle(fontSize: 12, color: _mutedText),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConditionRow extends StatelessWidget {
  const _ConditionRow({
    required this.label,
    required this.current,
    required this.target,
    required this.valueLabel,
  });

  final String label;
  final num current;
  final num target;
  final String valueLabel;

  @override
  Widget build(BuildContext context) {
    final progress = target <= 0 ? 1.0 : (current / target).clamp(0.0, 1.0);
    final done = progress >= 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(
              valueLabel,
              style: const TextStyle(
                fontSize: 12,
                color: _mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: _gridColor,
            color: done ? const Color(0xFF2BAE66) : _barColor,
          ),
        ),
      ],
    );
  }
}

String _conditionValue(TierCondition condition) {
  String number(num value) => value is int || value == value.roundToDouble()
      ? formatCoins(value.toInt())
      : value.toStringAsFixed(1);
  return '${number(condition.current)} / ${number(condition.target)} ${condition.unit}'
      .trim();
}
