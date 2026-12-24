import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_search.dart';

/// Sucht und baut den Index in einem eigenen Isolate, damit das Tippen nie ruckelt.
/// Es läuft immer nur eine Suche; eine neuere Eingabe verdrängt die wartende.
class ArchiveSearchService {
  ArchiveSearchService._(this._isolate, this._inbox, this._outbox);
  final Isolate _isolate;
  final ReceivePort _inbox;
  final SendPort _outbox;

  /// Noch nicht indexierte Dokumente (0 = fertig).
  void Function(int pending)? onIndexing;

  ({ArchiveRequest request, void Function(ArchiveResult) reply})? _running, _waiting;
  final _pages = <int, Completer<List<int>>>{};
  var _pageId = 0;
  var _closed = false;

  static Future<ArchiveSearchService> start(String path, Uint8List catalogKey) async {
    final inbox = ReceivePort();
    final isolate = await Isolate.spawn(_worker, (inbox.sendPort, path, Uint8List.fromList(catalogKey)));
    final ready = Completer<SendPort>();
    late final ArchiveSearchService service;
    inbox.listen((message) {
      if (message is SendPort) {
        service = ArchiveSearchService._(isolate, inbox, message);
        ready.complete(message);
      } else if (message is String) {
        if (!ready.isCompleted) ready.completeError(StateError(message));
      } else {
        service._receive(message as (String, Object));
      }
    });
    try {
      await ready.future;
    } on Object {
      inbox.close();
      isolate.kill();
      rethrow;
    }
    return service;
  }

  void _receive((String, Object) message) {
    final (kind, value) = message;
    switch (kind) {
      case 'indexing':
        onIndexing?.call(value as int);
      case 'pages':
        final (id, pages) = value as (int, List<int>);
        _pages.remove(id)?.complete(pages);
      case 'result':
        final result = value as ArchiveResult;
        final current = _running;
        // Ist inzwischen eine neue Eingabe da, ist dieses Ergebnis überholt.
        if (current != null && _waiting == null) current.reply(result);
        if (result.complete || _waiting != null) {
          _running = null;
          _next();
        }
      case 'error':
        if (_waiting == null) _running?.reply(const ArchiveResult([], failed: true));
        _running = null;
        _next();
    }
  }

  void _next() {
    if (_closed || _running != null || _waiting == null) return;
    _running = _waiting;
    _waiting = null;
    _outbox.send(('search', _running!.request));
  }

  /// [reply] kommt ein- oder zweimal (zuerst genau, dann mit Tippfehlern).
  void search(ArchiveRequest request, void Function(ArchiveResult) reply) {
    _waiting = (request: request, reply: reply);
    _next();
  }

  Future<List<int>> hitPages(String doc, List<String> terms) {
    if (_closed) return Future.value(const []);
    final id = ++_pageId;
    final done = _pages[id] = Completer<List<int>>();
    _outbox.send(('pages', (id, doc, terms)));
    return done.future;
  }

  /// Neue Dokumente in den Index aufnehmen.
  void refresh() {
    if (!_closed) _outbox.send(('refresh', 0));
  }

  /// Schließt die Datenbank im Isolate (dabei verschwindet dort der Schlüssel).
  void close() {
    if (_closed) return;
    _closed = true;
    _running = _waiting = null;
    onIndexing = null;
    for (final c in _pages.values) {
      c.complete(const []);
    }
    _pages.clear();
    _outbox.send(('close', 0));
    _inbox.close();
  }

  static Future<void> _worker((SendPort, String, Uint8List) start) async {
    final (out, path, key) = start;
    final ArchiveCatalog catalog;
    try {
      catalog = ArchiveCatalog.open(path, key);
    } on Object {
      out.send('Der Suchindex lässt sich nicht öffnen.');
      return;
    } finally {
      key.fillRange(0, key.length, 0);
    }
    final engine = ArchiveSearchEngine(catalog.db);
    final inbox = ReceivePort();
    var closed = false;
    var indexing = false;

    Future<void> index() async {
      if (indexing) return;
      indexing = true;
      try {
        var left = engine.pending;
        while (!closed && left > 0) {
          out.send(('indexing', left));
          if (engine.indexPending() == 0) break;
          left = engine.pending;
          // Wartende Suchen dazwischen drannehmen.
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        if (!closed) out.send(('indexing', 0));
      } on Object {
        // Die Datenbank ist gerade belegt: beim nächsten Anstoß weiter.
      } finally {
        indexing = false;
      }
    }

    out.send(inbox.sendPort);
    unawaited(index());
    await for (final message in inbox) {
      final (kind, value) = message as (String, Object);
      if (kind == 'close') break;
      try {
        switch (kind) {
          case 'refresh':
            unawaited(index());
          case 'search':
            final request = value as ArchiveRequest;
            final first = engine.search(request.copyWith(fuzzy: false));
            final more = request.fuzzy && first.total < 8;
            out.send(('result', ArchiveResult(first.hits, total: first.total, nameOnly: first.nameOnly, complete: !more, millis: first.millis)));
            if (more) out.send(('result', engine.search(request)));
          case 'pages':
            final (id, doc, terms) = value as (int, String, List<String>);
            out.send(('pages', (id, engine.hitPages(doc, terms))));
        }
      } on Object {
        out.send(('error', 0));
      }
    }
    closed = true;
    inbox.close();
    catalog.close();
  }
}
