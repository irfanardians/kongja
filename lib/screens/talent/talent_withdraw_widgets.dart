import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/api_client.dart';
import '../../core/services/talent_payout_service.dart';

const _brown = Color(0xFFB45309);
const _muted = Color(0xFF7D746D);
const _border = Color(0xFFE8E1D8);

/// The server calls behind the withdraw screens; tests pass fakes.
class TalentPayoutActions {
  const TalentPayoutActions({
    this.listAccounts = TalentPayoutService.listAccounts,
    this.addAccount = TalentPayoutService.addAccount,
    this.removeAccount = TalentPayoutService.removeAccount,
    this.withdraw = TalentPayoutService.withdraw,
    this.listWithdraws = TalentPayoutService.listWithdraws,
    this.cancelWithdraw = TalentPayoutService.cancelWithdraw,
  });

  final Future<List<PayoutAccount>> Function() listAccounts;
  final Future<PayoutAccount> Function({
    required String method,
    required String providerName,
    required String accountHolderName,
    required String accountNumber,
    bool isDefault,
  })
  addAccount;
  final Future<void> Function(String id) removeAccount;
  final Future<WithdrawRequestItem> Function({
    required int coinAmount,
    required String payoutAccountId,
  })
  withdraw;
  final Future<List<WithdrawRequestItem>> Function() listWithdraws;
  final Future<void> Function(String id) cancelWithdraw;
}

String _coins(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _errorText(Object error) => error is ApiClientException
    ? error.message
    : 'Terjadi kesalahan. Coba lagi sebentar lagi.';

/// Pick an amount and a saved account, then ask for the withdraw.
/// Pops with the [WithdrawRequestItem] once the server took it.
class TalentWithdrawForm extends StatefulWidget {
  const TalentWithdrawForm({
    super.key,
    required this.availableCoins,
    this.actions = const TalentPayoutActions(),
  });

  final int availableCoins;
  final TalentPayoutActions actions;

  @override
  State<TalentWithdrawForm> createState() => _TalentWithdrawFormState();
}

class _TalentWithdrawFormState extends State<TalentWithdrawForm> {
  final TextEditingController _amount = TextEditingController();
  List<PayoutAccount> _accounts = const [];
  String? _selectedId;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final accounts = await widget.actions.listAccounts();
      if (!mounted) {
        return;
      }
      setState(() {
        _accounts = accounts;
        final stillThere = accounts.any((a) => a.id == _selectedId);
        if (!stillThere) {
          _selectedId = accounts
              .where((a) => a.isDefault)
              .followedBy(accounts)
              .map((a) => a.id)
              .firstOrNull;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = _errorText(error);
      });
    }
  }

  Future<void> _addAccount() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (context) => _AddPayoutAccountDialog(actions: widget.actions),
    );
    if (added == true) {
      await _loadAccounts();
    }
  }

  Future<void> _removeAccount(PayoutAccount account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus rekening?'),
        content: Text(
          '${account.providerName} ${account.accountNumber} tidak bisa '
          'dipakai lagi. Withdraw yang sedang diproses tetap dibayar ke '
          'rekening ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          TextButton(
            key: const Key('payout-remove-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await widget.actions.removeAccount(account.id);
      await _loadAccounts();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _errorText(error));
      }
    }
  }

  Future<void> _submit() async {
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    final accountId = _selectedId;
    String? problem;
    if (amount <= 0) {
      problem = 'Isi jumlah koin yang ingin dicairkan.';
    } else if (amount > widget.availableCoins) {
      problem = 'Saldo kamu hanya ${_coins(widget.availableCoins)} koin.';
    } else if (accountId == null) {
      problem = 'Tambahkan rekening tujuan dulu.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final request = await widget.actions.withdraw(
        coinAmount: amount,
        payoutAccountId: accountId!,
      );
      if (mounted) {
        Navigator.pop(context, request);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = _errorText(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFEAF8EF), Color(0xFFDFF7E8)],
            ),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Saldo bisa dicairkan',
                style: TextStyle(color: Color(0xFF5C7B66)),
              ),
              const SizedBox(height: 8),
              Text(
                '🪙 ${_coins(widget.availableCoins)}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1F7A45),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Nilai rupiah dan biaya dihitung saat admin memproses. '
                'Koin ditahan sampai dibayar; jika ditolak, koin kembali.',
                style: TextStyle(color: Color(0xFF5C7B66), fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Jumlah koin',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('withdraw-amount'),
          controller: _amount,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            hintText: 'Contoh: 500',
            filled: true,
            fillColor: Colors.white,
            suffixIcon: TextButton(
              key: const Key('withdraw-all'),
              onPressed: widget.availableCoins <= 0
                  ? null
                  : () => setState(
                      () => _amount.text = '${widget.availableCoins}',
                    ),
              child: const Text('Semua'),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Kirim ke',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton.icon(
              key: const Key('payout-add'),
              onPressed: _accounts.length >= 5 ? null : _addAccount,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah rekening'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_accounts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border),
            ),
            child: const Text(
              'Belum ada rekening. Tambahkan rekening bank atau e-wallet '
              'atas nama kamu.',
              style: TextStyle(color: _muted),
            ),
          )
        else
          ..._accounts.map(_accountTile),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const Key('withdraw-error'),
            style: const TextStyle(color: Color(0xFFD54343)),
          ),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('withdraw-submit'),
            onPressed: _submitting || widget.availableCoins <= 0
                ? null
                : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _brown,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(_submitting ? 'Mengirim…' : 'Ajukan withdraw'),
          ),
        ),
      ],
    );
  }

  Widget _accountTile(PayoutAccount account) {
    final selected = account.id == _selectedId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: Key('payout-account-${account.id}'),
        onTap: () => setState(() => _selectedId = account.id),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFF6EA) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? _brown : _border, width: 2),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? _brown : const Color(0xFFCFC5BC),
              ),
              const SizedBox(width: 12),
              Icon(
                account.isBank
                    ? Icons.account_balance_rounded
                    : Icons.account_balance_wallet_rounded,
                color: _brown,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${account.providerName} • ${account.accountNumber}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      account.isDefault
                          ? '${account.accountHolderName} · Utama'
                          : account.accountHolderName,
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('payout-remove-${account.id}'),
                tooltip: 'Hapus rekening',
                onPressed: () => _removeAccount(account),
                icon: const Icon(Icons.delete_outline_rounded, color: _muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddPayoutAccountDialog extends StatefulWidget {
  const _AddPayoutAccountDialog({required this.actions});

  final TalentPayoutActions actions;

  @override
  State<_AddPayoutAccountDialog> createState() =>
      _AddPayoutAccountDialogState();
}

class _AddPayoutAccountDialogState extends State<_AddPayoutAccountDialog> {
  final TextEditingController _provider = TextEditingController();
  final TextEditingController _holder = TextEditingController();
  final TextEditingController _number = TextEditingController();
  String _method = 'bank';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _provider.dispose();
    _holder.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final number = _number.text.replaceAll(RegExp(r'[\s-]'), '');
    String? problem;
    if (_provider.text.trim().length < 2) {
      problem = _method == 'bank' ? 'Isi nama bank.' : 'Isi nama e-wallet.';
    } else if (_holder.text.trim().length < 2) {
      problem = 'Isi nama pemilik rekening.';
    } else if (!RegExp(r'^\d{5,30}$').hasMatch(number)) {
      problem = 'Nomor hanya angka, 5 sampai 30 digit.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.actions.addAccount(
        method: _method,
        providerName: _provider.text,
        accountHolderName: _holder.text,
        accountNumber: number,
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorText(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBank = _method == 'bank';
    return AlertDialog(
      title: const Text('Tambah rekening'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'bank', label: Text('Bank')),
                ButtonSegment(value: 'ewallet', label: Text('E-wallet')),
              ],
              selected: {_method},
              onSelectionChanged: (value) =>
                  setState(() => _method = value.first),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('payout-provider'),
              controller: _provider,
              decoration: InputDecoration(
                labelText: isBank ? 'Nama bank' : 'Nama e-wallet',
                hintText: isBank ? 'BCA, Mandiri, BRI…' : 'DANA, OVO, GoPay…',
              ),
            ),
            TextField(
              key: const Key('payout-holder'),
              controller: _holder,
              decoration: const InputDecoration(
                labelText: 'Nama pemilik (sesuai rekening)',
              ),
            ),
            TextField(
              key: const Key('payout-number'),
              controller: _number,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: isBank ? 'Nomor rekening' : 'Nomor HP e-wallet',
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Jangan masukkan nomor kartu debit/kredit.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const Key('payout-error'),
                style: const TextStyle(color: Color(0xFFD54343)),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('payout-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
        ),
      ],
    );
  }
}

/// Every withdraw and its status; a waiting one can be cancelled.
class TalentWithdrawHistory extends StatefulWidget {
  const TalentWithdrawHistory({
    super.key,
    this.actions = const TalentPayoutActions(),
    this.onChanged,
  });

  final TalentPayoutActions actions;

  /// A cancel gave coins back: the balance should be read again.
  final VoidCallback? onChanged;

  @override
  State<TalentWithdrawHistory> createState() => _TalentWithdrawHistoryState();
}

class _TalentWithdrawHistoryState extends State<TalentWithdrawHistory> {
  List<WithdrawRequestItem>? _items;
  String? _error;
  String? _cancelling;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.actions.listWithdraws();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = _errorText(error));
      }
    }
  }

  Future<void> _cancel(WithdrawRequestItem item) async {
    setState(() => _cancelling = item.id);
    try {
      await widget.actions.cancelWithdraw(item.id);
      widget.onChanged?.call();
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _errorText(error));
      }
    } finally {
      if (mounted) {
        setState(() => _cancelling = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items == null) {
      return _error != null
          ? Text(_error!, style: const TextStyle(color: Color(0xFFD54343)))
          : const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
    }
    final pending = items
        .where((item) => item.isPending)
        .fold<int>(0, (sum, item) => sum + item.coinAmount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'Sedang diproses: 🪙 ${_coins(pending)}',
            key: const Key('withdraw-pending-total'),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFFD97706),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: Color(0xFFD54343))),
        ],
        const SizedBox(height: 14),
        if (items.isEmpty)
          const Text('Belum ada withdraw.', style: TextStyle(color: _muted)),
        ...items.map(_tile),
      ],
    );
  }

  Widget _tile(WithdrawRequestItem item) {
    final color = switch (item.status) {
      'paid' => const Color(0xFF2BAE66),
      'pending' => const Color(0xFFD97706),
      _ => const Color(0xFFD54343),
    };
    final date = item.createdAt;
    return Container(
      key: Key('withdraw-item-${item.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${item.payoutAccount.providerName} • '
                  '${item.payoutAccount.accountNumber}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '-🪙 ${_coins(item.coinAmount)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  date == null
                      ? item.statusLabel
                      : '${date.day.toString().padLeft(2, '0')}/'
                            '${date.month.toString().padLeft(2, '0')}/'
                            '${date.year} · ${item.statusLabel}',
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
              if (item.isPending)
                TextButton(
                  key: Key('withdraw-cancel-${item.id}'),
                  onPressed: _cancelling == null ? () => _cancel(item) : null,
                  child: Text(
                    _cancelling == item.id ? 'Membatalkan…' : 'Batalkan',
                  ),
                ),
            ],
          ),
          if (item.decisionNote != null)
            Text(
              'Catatan: ${item.decisionNote}',
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
          if (item.payoutReference != null)
            Text(
              'No. transfer: ${item.payoutReference}',
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
        ],
      ),
    );
  }
}
