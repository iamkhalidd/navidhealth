import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/tokens.dart';

/// How the Paystack page ended.
enum CheckoutEnd {
  /// Paystack sent the patient back: the payment is probably done.
  returned,

  /// The patient closed the page themselves.
  closed,
}

/// Paystack's page that closes a standard checkout.
const _paystackClose = 'https://standard.paystack.co/close';

/// True when [uri] is Paystack sending the patient back for [reference]:
/// it adds `trxref` and `reference` to the callback address.
bool isCheckoutReturn(Uri uri, String reference) {
  if (uri.toString().startsWith(_paystackClose)) return true;
  final q = uri.queryParameters;
  return q['trxref'] == reference || q['reference'] == reference;
}

/// Opens Paystack's secure page for [url]. The card details go straight to
/// Paystack; the app never sees them. On the web it opens a new tab and
/// returns at once, and the caller keeps checking the payment.
Future<CheckoutEnd> openCheckout(
  BuildContext context, {
  required String url,
  required String reference,
  Future<bool> Function()? isPaid,
}) async {
  if (kIsWeb) {
    await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
    return CheckoutEnd.returned;
  }
  final end = await Navigator.of(context).push<CheckoutEnd>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          CheckoutScreen(url: url, reference: reference, isPaid: isPaid),
    ),
  );
  return end ?? CheckoutEnd.closed;
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.url,
    required this.reference,
    this.isPaid,
  });
  final String url;
  final String reference;

  /// Asked every few seconds; the page closes once it says yes, even if
  /// Paystack never sends the patient back.
  final Future<bool> Function()? isPaid;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final WebViewController _web;
  int _progress = 0;
  bool _done = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    if (widget.isPaid case final check?) {
      _poll = Timer.periodic(const Duration(seconds: 4), (_) async {
        try {
          if (await check()) _finish(CheckoutEnd.returned);
        } catch (_) {
          // Keep the page open; the next check may work.
        }
      });
    }
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => setState(() => _progress = p),
          onNavigationRequest: _onNavigate,
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  NavigationDecision _onNavigate(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (isCheckoutReturn(uri, widget.reference)) {
      _finish(CheckoutEnd.returned);
      return NavigationDecision.prevent;
    }
    // Bank apps, USSD dialling and the like open outside the page.
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) {
        return false;
      });
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _finish(CheckoutEnd end) {
    if (_done || !mounted) return;
    _done = true;
    _poll?.cancel();
    Navigator.of(context).pop(end);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      leading: IconButton(
        tooltip: 'Close',
        icon: const Icon(Symbols.close_rounded),
        onPressed: () => _finish(CheckoutEnd.closed),
      ),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Symbols.lock_rounded, size: 18, color: NavidColors.green),
          const SizedBox(width: 6),
          Text(
            'Secure payment by Paystack',
            style: jakarta(15, FontWeight.w600, color: NavidColors.ink),
          ),
        ],
      ),
      bottom: _progress < 100
          ? PreferredSize(
              preferredSize: const Size.fromHeight(2),
              child: LinearProgressIndicator(
                value: _progress / 100,
                minHeight: 2,
              ),
            )
          : null,
    ),
    body: WebViewWidget(controller: _web),
  );
}
