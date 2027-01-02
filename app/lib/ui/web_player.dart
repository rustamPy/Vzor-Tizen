import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/parser.dart';
import '../core/providers/site_provider.dart';
import '../core/site.dart';
import 'widgets.dart' show AppColors;

/// Shown when Cloudflare wants a human: the user passes the check, we take the page.
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key, required this.v});
  final Verification v;

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  bool done = false;

  @override
  void dispose() {
    widget.v.finish(null);
    super.dispose();
  }

  /// The site's own page is there: each site has its own look, so its titles are what tells.
  bool _passed(String page) {
    if (page.contains('dle-content')) return true;
    if (SiteParser.isChallenge(page)) return false;
    final p = SiteProvider.forUrl(widget.v.url).parse(page, widget.v.url);
    return p.cards.isNotEmpty || p.detail != null;
  }

  Future<void> _check(InAppWebViewController c) async {
    for (var i = 0; i < 120 && !done && mounted; i++) {
      final page = await c.evaluateJavascript(source: 'document.documentElement.outerHTML');
      if (page is String && _passed(page)) {
        done = true;
        widget.v.finish(page);
        return;
      }
      await Future.delayed(const Duration(seconds: 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(widget.v.url)),
      onLoadStop: (c, _) => _check(c),
    );
  }
}

/// The same check on a Samsung TV, on the whole screen: the TV's browser gets the remote's keys.
class TvVerification extends StatefulWidget {
  const TvVerification({super.key, required this.v});
  final Verification v;

  @override
  State<TvVerification> createState() => _TvVerificationState();
}

class _TvVerificationState extends State<TvVerification> {
  final _web = FocusScopeNode(debugLabel: 'check');

  /// Not left over the app for good when the check doesn't pass.
  late final Timer _giveUp;

  @override
  void initState() {
    super.initState();
    _giveUp = Timer(const Duration(minutes: 3), () => widget.v.finish(null));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _web.requestFocus();
      if (_web.focusedChild == null) _web.nextFocus();
    });
  }

  @override
  void dispose() {
    _giveUp.cancel();
    _web.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: AppColors.bg,
        child: Column(children: [
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('Сайт проверяет, что ты не робот. Обычно это проходит само за несколько секунд.\n'
                'Если просит отметку, выбери её стрелками и нажми ОК. «Назад» закроет проверку.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
          ),
          Expanded(child: FocusScope(node: _web, child: VerificationScreen(v: widget.v))),
        ]),
      );
}
