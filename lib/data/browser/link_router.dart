import 'dart:convert';

/// Reine Logik des Feder-Browsers (ohne Flutter, gut testbar).
class BrowserInput {
  BrowserInput._();

  static const searchUrl = 'https://duckduckgo.com/?q=';

  /// Suchmaschinen: Kennung → (Name, Adresse mit Suchbegriff am Ende).
  static const engines = <String, (String, String)>{
    'duckduckgo': ('DuckDuckGo', 'https://duckduckgo.com/?q='),
    'google': ('Google', 'https://www.google.com/search?q='),
    'bing': ('Bing', 'https://www.bing.com/search?q='),
    'startpage': ('Startpage', 'https://www.startpage.com/do/search?q='),
    'ecosia': ('Ecosia', 'https://www.ecosia.org/search?q='),
    'brave': ('Brave Search', 'https://search.brave.com/search?q='),
    'qwant': ('Qwant', 'https://www.qwant.com/?q='),
  };

  /// Macht aus Adressleisten-Eingabe eine URL: Adresse oder Suchbegriff.
  static Uri resolve(String input, {String engine = 'duckduckgo'}) {
    final t = input.trim();
    if (t.isEmpty) return Uri.parse('about:blank');
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(t)) return Uri.parse(t);
    final looksHost = !t.contains(' ') &&
        (RegExp(r'^[\w-]+(\.[\w-]+)+(:\d+)?([/?#].*)?$').hasMatch(t) ||
            RegExp(r'^localhost(:\d+)?([/?#].*)?$').hasMatch(t));
    if (looksHost) return Uri.parse('https://$t');
    final base = (engines[engine] ?? engines['duckduckgo']!).$2;
    return Uri.parse('$base${Uri.encodeQueryComponent(t)}');
  }

  /// Nur http(s) darf im Feder-Browser geöffnet werden.
  static bool isWeb(Uri u) => u.scheme == 'http' || u.scheme == 'https';

  /// Entscheidet, ob ein Link im Feder-Browser landet.
  static bool openInFeder(Uri u, {required bool pref}) => pref && isWeb(u);

  /// Wertet die Rückgabe von `runJavaScriptReturningResult` aus (Android
  /// liefert Strings JSON-kodiert, ggf. doppelt).
  static Object? unwrapJs(Object? r) {
    var v = r;
    for (var i = 0; i < 3 && v is String; i++) {
      final s = v.trim();
      if (!(s.startsWith('"') || s.startsWith('[') || s.startsWith('{'))) break;
      try {
        v = jsonDecode(s);
      } on FormatException {
        break;
      }
    }
    return v;
  }

  /// Tabs für die Merkliste: nur Web-Adressen, höchstens [max].
  static String encodeTabs(List<String> urls, int current, {int max = 10}) {
    final keep = <String>[];
    var cur = 0;
    for (var i = 0; i < urls.length && keep.length < max; i++) {
      final u = Uri.tryParse(urls[i]);
      if (u == null || !isWeb(u)) continue;
      if (i == current) cur = keep.length;
      keep.add(urls[i]);
    }
    return jsonEncode({'u': keep, 'c': cur});
  }

  static ({List<String> urls, int current}) decodeTabs(String s) {
    try {
      final j = jsonDecode(s);
      if (j is Map && j['u'] is List) {
        final u = [for (final e in j['u'] as List) e.toString()].where((e) => isWeb(Uri.tryParse(e) ?? Uri())).toList();
        final c = (j['c'] is int) ? j['c'] as int : 0;
        return (urls: u, current: u.isEmpty ? 0 : c.clamp(0, u.length - 1));
      }
    } on FormatException {
      // leer oder kaputt
    }
    return (urls: <String>[], current: 0);
  }

  /// JS: einzigartige Textstücke der Seite sammeln (JSON-Liste). [nearOnly]: nur
  /// Texte im sichtbaren Bereich und etwa drei Bildschirme darunter.
  static String extractJs({int max = 700, bool nearOnly = false}) =>
      r'''
(function(max, near){
  var seen=Object.create(null), out=[];
  if(!document.body) return '[]';
  var w=document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null), n, h=window.innerHeight;
  while((n=w.nextNode()) && out.length<max){
    var p=n.parentNode; if(!p) continue;
    var tag=p.nodeName;
    if(tag==='SCRIPT'||tag==='STYLE'||tag==='NOSCRIPT'||tag==='TEXTAREA'||tag==='CODE') continue;
    var v=n.nodeValue.trim();
    if(v.length<2 || /^[\d\s.,:;|\/–—•-]+$/.test(v)) continue;
    if(near){ var r=p.getBoundingClientRect(); if((r.width===0 && r.height===0) || r.bottom<-200 || r.top>h*3) continue; }
    if(seen[v]) continue; seen[v]=1; out.push(v);
  }
  return JSON.stringify(out);
})(''' +
      '$max, $nearOnly)';

  /// JS: Übersetzungen (Original → Übersetzung) in alle Textknoten setzen und
  /// per MutationObserver nachziehen, falls die Seite neu zeichnet. Liefert die Zahl der Ersetzungen.
  static String applyJs(Map<String, String> map) =>
      r'''
(function(map){
  var trans=Object.create(null); for (var k in map) trans[map[k]]=1;
  function fix(root){
    var w=document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null), n, list=[], c=0;
    while(n=w.nextNode()) list.push(n);
    for(var i=0;i<list.length;i++){
      var node=list[i], raw=node.nodeValue, v=raw.trim();
      if(v && Object.prototype.hasOwnProperty.call(map,v) && !trans[v]){
        var at=raw.indexOf(v);
        node.nodeValue=raw.substring(0,at)+map[v]+raw.substring(at+v.length); c++;
      }
    }
    return c;
  }
  var count=fix(document.body);
  if(window.__fObs) window.__fObs.disconnect();
  var timer=null;
  window.__fObs=new MutationObserver(function(){
    if(timer) return;
    timer=setTimeout(function(){ timer=null; fix(document.body); },400);
  });
  window.__fObs.observe(document.body,{childList:true,subtree:true,characterData:true});
  return count;
})(''' +
      jsonEncode(map) +
      ')';
}
