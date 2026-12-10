import '../shared/coin_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/api_client.dart';
import '../../core/services/user_wallet_service.dart';
import '../../shared/demo_schedule_store.dart';
import 'user_ui_shared.dart';
import '../../core/l10n/app_language.dart';

/// Formats typed or pasted digits as `1234 5678 9012 3456`.
class VoucherCodeFormatter extends TextInputFormatter {
  const VoucherCodeFormatter();

  static String format(String input) {
    final digits = UserWalletService.voucherDigits(input);
    final kept = digits.length > 16 ? digits.substring(0, 16) : digits;
    final groups = <String>[];
    for (var i = 0; i < kept.length; i += 4) {
      groups.add(kept.substring(i, i + 4 > kept.length ? kept.length : i + 4));
    }
    return groups.join(' ');
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = format(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

String _coins(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(text[i]);
  }
  return buffer.toString();
}

/// The card on the top-up page that opens the voucher form.
class VoucherRedeemCard extends StatelessWidget {
  const VoucherRedeemCard({super.key, this.onRedeemed});

  /// Called after coins were added, with the result.
  final ValueChanged<VoucherClaimResult>? onRedeemed;

  Future<void> _open(BuildContext context) async {
    final result = await showModalBottomSheet<VoucherClaimResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const VoucherRedeemSheet(),
    );
    if (result != null) {
      onRedeemed?.call(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF6EA),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF2DFC1)),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.card_giftcard_rounded,
                  color: userAmberDark,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Have a voucher code?', 'Punya kode voucher?'),
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 2),
                    Text(
                      tr(
                        'Enter the 16-digit coin code from an agency',
                        'Masukkan 16 angka kode koin dari agensi',
                      ),
                      style: TextStyle(fontSize: 13, color: Color(0xFF8E8881)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: userAmberDark),
            ],
          ),
        ),
      ),
    );
  }
}

/// The form: type or paste the code, redeem it, then see the coins added.
class VoucherRedeemSheet extends StatefulWidget {
  const VoucherRedeemSheet({super.key, this.claim});

  /// Replaces the real request in tests.
  final Future<VoucherClaimResult> Function(String code)? claim;

  @override
  State<VoucherRedeemSheet> createState() => _VoucherRedeemSheetState();
}

class _VoucherRedeemSheetState extends State<VoucherRedeemSheet> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  VoucherClaimResult? _result;

  bool get _complete =>
      UserWalletService.voucherDigits(_controller.text).length == 16;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !mounted) {
      return;
    }
    setState(() {
      _controller.text = VoucherCodeFormatter.format(text);
      _error = null;
    });
  }

  Future<void> _redeem() async {
    if (!_complete || _busy) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final claim = widget.claim ?? UserWalletService.claimVoucher;
      final result = await claim(_controller.text);
      // Home and profile listen to this and reload the balance at once.
      demoScheduleStore.coinChanges.value++;
      if (!mounted) {
        return;
      }
      setState(() => _result = result);
    } on ApiClientException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = tr(
            'Cannot connect to the server. Check your internet.',
            'Tidak bisa terhubung ke server. Periksa internetmu.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _success(VoucherClaimResult result) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: const BoxDecoration(
            color: Color(0xFFEAF8EF),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check_rounded,
            size: 40,
            color: Color(0xFF2FA655),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          tr('Voucher redeemed', 'Voucher berhasil ditukar'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        CoinText(
          tr(
            '🪙 ${_coins(result.coinsAdded)} coins added to your balance',
            '🪙 ${_coins(result.coinsAdded)} koin masuk ke saldomu',
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF817A74)),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFFF6EA), Color(0xFFFFEBD9)],
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              Text(
                tr('Balance now', 'Saldo sekarang'),
                style: TextStyle(color: Color(0xFF817A74)),
              ),
              const SizedBox(height: 4),
              CoinText(
                '🪙 ${_coins(result.newBalance)}',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: userAmberDark,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, result),
            style: FilledButton.styleFrom(
              backgroundColor: userAmberDark,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(tr('Done', 'Selesai')),
          ),
        ),
      ],
    );
  }

  Widget _form() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Redeem voucher code', 'Tukar kode voucher'),
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'A 16-digit code from an agency. Each code can only be used once.',
            'Kode 16 angka dari agensi. Satu kode hanya bisa dipakai sekali.',
          ),
          style: TextStyle(fontSize: 13, color: Color(0xFF817A74)),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _controller,
          autofocus: true,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          inputFormatters: const [VoucherCodeFormatter()],
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _redeem(),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            hintText: '0000 0000 0000 0000',
            hintStyle: const TextStyle(color: Color(0xFFCFC6BC)),
            errorText: _error,
            errorMaxLines: 3,
            suffixIcon: IconButton(
              tooltip: tr('Paste code', 'Tempel kode'),
              onPressed: _busy ? null : _paste,
              icon: const Icon(Icons.content_paste_rounded),
            ),
            filled: true,
            fillColor: const Color(0xFFFBF8F4),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE8E1D8)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE8E1D8)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: userAmberDark, width: 2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _complete && !_busy ? _redeem : null,
            style: FilledButton.styleFrom(
              backgroundColor: userAmberDark,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Text(tr('Redeem', 'Tukar')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: result == null ? _form() : _success(result),
      ),
    );
  }
}
