import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/bookmarks/bookmarks_cache.dart';
import 'package:saber/data/browser/link_router.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/translate/translator.dart';
import 'package:saber/components/settings/translate_settings_tile.dart' show chooseSearchEngine;
import 'package:saber/pages/browser/bookmark_dialog.dart';
import 'package:saber/pages/browser/bookmark_menu.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Öffnet [uri] je nach Einstellung im Feder-Browser oder extern.
Future<void> openLink(BuildContext context, Uri uri, {bool forceExternal = false}) =>
    openLinkIn(Navigator.of(context), uri, forceExternal: forceExternal);

/// Wie [openLink], aber mit einem Navigator (für die obere Leiste, die über dem Navigator sitzt).
Future<void> openLinkIn(NavigatorState nav, Uri uri, {bool forceExternal = false}) async {
  if (!forceExternal && BrowserInput.openInFeder(uri, pref: stows.linksInFeder.value)) {
    await nav.push(MaterialPageRoute<void>(builder: (_) => FederBrowserPage(start: uri)));
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Einfacher Browser in Feder: Adressleiste (URL oder Suche), Vor/Zurück,
/// Seitenübersetzung, Lesezeichen in Nextcloud.
class FederBrowserPage extends StatefulWidget {
  const FederBrowserPage({super.key, this.start});
  final Uri? start;

  @override
  State<FederBrowserPage> createState() => _FederBrowserPageState();
}

class _FederBrowserPageState extends State<FederBrowserPage> {
  late final WebViewController _c;
  final _addr = TextEditingController();
  final _focus = FocusNode();
  int _progress = 0;
  String _title = '';
  String _url = '';
  bool _canBack = false;
  bool _translating = false;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (u) {
            if (mounted) {
              setState(() {
                _url = u;
                if (!_focus.hasFocus) _addr.text = u;
              });
            }
          },
          onPageFinished: (u) async {
            final t = await _c.getTitle();
            final back = await _c.canGoBack();
            if (mounted) {
              setState(() {
                _url = u;
                _title = t ?? '';
                _canBack = back;
                if (!_focus.hasFocus) _addr.text = u;
              });
            }
          },
          onNavigationRequest: (r) {
            final u = Uri.tryParse(r.url);
            // Fremde Schemata (mailto:, tel:, intent:) nicht im WebView laden.
            if (u != null && !BrowserInput.isWeb(u) && u.scheme != 'about' && u.scheme != 'data') {
              if (u.scheme == 'mailto' || u.scheme == 'tel') unawaited(launchUrl(u));
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );
    final s = widget.start;
    if (s != null) {
      _addr.text = s.toString();
      _c.loadRequest(s);
    } else {
      _c.loadHtmlString(
        '<html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>'
        '<body style="font-family:sans-serif;padding:32px;color:#666;text-align:center">'
        'Adresse oder Suchbegriff oben eingeben.</body></html>',
      );
    }
  }

  @override
  void dispose() {
    _addr.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(String input) {
    _focus.unfocus();
    final u = BrowserInput.resolve(input, engine: stows.searchEngine.value);
    _c.loadRequest(u);
  }

  void _msg(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  static const _extractJs = r'''
(function(){
  var out=[], nodes=[];
  var w=document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
    acceptNode:function(n){
      var p=n.parentNode; if(!p) return NodeFilter.FILTER_REJECT;
      var t=p.nodeName;
      if(t==='SCRIPT'||t==='STYLE'||t==='NOSCRIPT'||t==='TEXTAREA'||t==='CODE') return NodeFilter.FILTER_REJECT;
      if(n.nodeValue.trim().length<2) return NodeFilter.FILTER_REJECT;
      return NodeFilter.FILTER_ACCEPT;
    }});
  var n; while((n=w.nextNode()) && nodes.length<600){ nodes.push(n); out.push(n.nodeValue); }
  window.__fT=nodes;
  return JSON.stringify(out);
})()
''';

  Future<void> _translatePage() async {
    if (_translating) return;
    if (!Translator.available) {
      _msg('Kein Übersetzer eingerichtet (Einstellungen → Übersetzer).');
      return;
    }
    setState(() => _translating = true);
    try {
      final raw = BrowserInput.unwrapJs(await _c.runJavaScriptReturningResult(_extractJs));
      if (raw is! List || raw.isEmpty) {
        _msg('Kein Text zum Übersetzen gefunden.');
        return;
      }
      final texts = [for (final e in raw) e.toString()];
      final tr = await Translator.translateAll(texts);
      final js = 'var t=${jsonEncode(tr)};for(var i=0;i<t.length&&i<window.__fT.length;i++){window.__fT[i].nodeValue=t[i];}';
      await _c.runJavaScript(js);
    } on TranslateException catch (e) {
      _msg(e.message);
    } catch (e) {
      _msg('Übersetzen fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _translating = false);
    }
  }

  Future<void> _bookmark() async {
    final u = Uri.tryParse(_url);
    if (u == null || !BrowserInput.isWeb(u)) {
      _msg('Diese Seite lässt sich nicht als Lesezeichen speichern.');
      return;
    }
    if (await saveBookmarkDialog(context, url: _url, title: _title)) unawaited(BookmarksCache.instance.refresh());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_canBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && await _c.canGoBack()) await _c.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: TextField(
            key: const Key('browser-address'),
            controller: _addr,
            focusNode: _focus,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: 'Adresse oder Suchbegriff',
              border: InputBorder.none,
              prefixIcon: _url.startsWith('https://') ? const Icon(Icons.lock_outline, size: 18) : null,
            ),
            onTap: () => _addr.selection = TextSelection(baseOffset: 0, extentOffset: _addr.text.length),
            onSubmitted: _go,
          ),
          actions: [
            IconButton(
              tooltip: 'Neu laden',
              icon: const Icon(Icons.refresh),
              onPressed: _c.reload,
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'translate':
                    unawaited(_translatePage());
                  case 'bookmark':
                    unawaited(_bookmark());
                  case 'engine':
                    await chooseSearchEngine(context);
                  case 'bar':
                    stows.browserBookmarkBar.value = !stows.browserBookmarkBar.value;
                  case 'forward':
                    if (await _c.canGoForward()) await _c.goForward();
                  case 'external':
                    final u = Uri.tryParse(_url);
                    if (u != null && BrowserInput.isWeb(u)) await launchUrl(u, mode: LaunchMode.externalApplication);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'translate', child: Text('Seite übersetzen (${Translator.providerLabel})')),
                const PopupMenuItem(value: 'bookmark', child: Text('Als Lesezeichen speichern')),
                const PopupMenuItem(value: 'forward', child: Text('Vorwärts')),
                PopupMenuItem(value: 'bar', child: Text(stows.browserBookmarkBar.value ? 'Lesezeichenzeile ausblenden' : 'Lesezeichenzeile einblenden')),
                const PopupMenuItem(value: 'engine', child: Text('Suchmaschine wählen …')),
                const PopupMenuItem(value: 'external', child: Text('Im externen Browser öffnen')),
              ],
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: (_progress < 100 || _translating)
                ? LinearProgressIndicator(value: _translating ? null : _progress / 100, minHeight: 3)
                : const SizedBox(height: 3),
          ),
        ),
        body: Column(
          children: [
            ListenableBuilder(
              listenable: stows.browserBookmarkBar,
              builder: (context, _) => stows.browserBookmarkBar.value
                  ? BookmarkBar(onOpen: (b) {
                      final u = Uri.tryParse(b.url);
                      if (u != null && BrowserInput.isWeb(u)) _c.loadRequest(u);
                    })
                  : const SizedBox.shrink(),
            ),
            Expanded(child: WebViewWidget(controller: _c)),
          ],
        ),
      ),
    );
  }
}
