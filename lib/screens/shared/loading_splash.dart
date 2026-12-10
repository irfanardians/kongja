import 'package:flutter/material.dart';
import '../../core/l10n/app_language.dart';

class AppLoadingOverlayController extends ChangeNotifier {
  int _activeRequests = 0;
  String _message = tr('Loading...', 'Memuat...');

  bool get isVisible => _activeRequests > 0;
  String get message => _message;

  void show({String? message}) {
    _activeRequests += 1;
    _message = message ?? tr('Loading...', 'Memuat...');
    notifyListeners();
  }

  void hide() {
    if (_activeRequests == 0) {
      return;
    }

    _activeRequests -= 1;
    if (_activeRequests == 0) {
      _message = tr('Loading...', 'Memuat...');
    }
    notifyListeners();
  }

  Future<T> run<T>(Future<T> Function() action, {String? message}) async {
    show(message: message);
    try {
      return await action();
    } finally {
      hide();
    }
  }
}

class AppLoadingOverlay extends StatefulWidget {
  const AppLoadingOverlay({super.key, required this.child});

  final Widget child;

  static AppLoadingOverlayController of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_AppLoadingOverlayScope>();
    assert(
      scope != null,
      'AppLoadingOverlay is not available in this context.',
    );
    return scope!.controller;
  }

  @override
  State<AppLoadingOverlay> createState() => _AppLoadingOverlayState();
}

class _AppLoadingOverlayState extends State<AppLoadingOverlay> {
  late final AppLoadingOverlayController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AppLoadingOverlayController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AppLoadingOverlayScope(
      controller: _controller,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return Stack(
            fit: StackFit.expand,
            children: [
              child!,
              IgnorePointer(
                ignoring: !_controller.isVisible,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _controller.isVisible ? 1 : 0,
                  // Nothing spins while hidden: build the view only when shown.
                  child: _controller.isVisible
                      ? _LoadingSplashView(customMessage: _controller.message)
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _AppLoadingOverlayScope extends InheritedWidget {
  const _AppLoadingOverlayScope({
    required this.controller,
    required super.child,
  });

  final AppLoadingOverlayController controller;

  @override
  bool updateShouldNotify(_AppLoadingOverlayScope oldWidget) {
    return controller != oldWidget.controller;
  }
}

/// While real work runs (sign in, saving): a dimmed screen with a spinner and
/// what is happening, in the middle of the screen.
class _LoadingSplashView extends StatelessWidget {
  const _LoadingSplashView({this.customMessage});

  final String? customMessage;

  String get message => customMessage ?? tr('Loading...', 'Memuat...');

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0x66000000),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          margin: const EdgeInsets.symmetric(horizontal: 40),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Color(0xFF8B5A3C),
                ),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF3B2F27),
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
