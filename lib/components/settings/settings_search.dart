import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Suche in den Einstellungen: vergleicht die Eingabe mit allen sichtbaren Texten eines Eintrags
/// (Titel, Beschreibung, Werte) und dem Namen seines Abschnitts. Alle Suchwörter müssen vorkommen.
abstract class SettingsSearch {
  const SettingsSearch._();

  /// Klein schreiben und Umlaute vereinfachen, damit „größe“ auch „groesse“ und „grosse“ findet.
  static String normalize(String s) {
    var t = s.toLowerCase();
    const map = {'ä': 'a', 'ö': 'o', 'ü': 'u', 'ß': 'ss', 'é': 'e', 'è': 'e', 'á': 'a', 'à': 'a'};
    map.forEach((k, v) => t = t.replaceAll(k, v));
    // „ae“, „oe“, „ue“ wie „a“, „o“, „u“ behandeln
    t = t.replaceAll('ae', 'a').replaceAll('oe', 'o').replaceAll('ue', 'u');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Passt [text] zu allen Wörtern in [query]?
  static bool matches(String text, String query) {
    final words = normalize(query).split(' ').where((w) => w.isNotEmpty);
    if (words.isEmpty) return true;
    final hay = normalize(text);
    return words.every(hay.contains);
  }
}

/// Zeigt die Einstellungen mit einem Suchfeld darüber. Jeder Eintrag bleibt ein normales Widget
/// (alles funktioniert wie sonst); beim Suchen werden nur die passenden Einträge und ihre
/// Abschnittsüberschriften gezeigt. Die Texte werden aus dem Widget-Baum gelesen, es muss also
/// nichts von Hand eingetragen werden.
class SettingsSearchBody extends StatefulWidget {
  const SettingsSearchBody({super.key, required this.children});

  final List<Widget> children;

  @override
  State<SettingsSearchBody> createState() => _SettingsSearchBodyState();
}

class _SettingsSearchBodyState extends State<SettingsSearchBody> {
  final _ctrl = TextEditingController();
  final _entries = <_EntryState>{};

  /// `null`: alles zeigen.
  Set<int>? _visible;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _search(String q) {
    if (SettingsSearch.normalize(q).isEmpty) {
      setState(() => _visible = null);
      return;
    }
    final texts = <int, String>{};
    for (final e in _entries) {
      texts[e.widget.index] = e.collectText();
    }
    final vis = <int>{};
    var header = -1;
    var headerText = '';
    final sectionMembers = <int>[];
    void closeSection() {
      if (header >= 0 && sectionMembers.any(vis.contains)) vis.add(header);
    }

    for (var i = 0; i < widget.children.length; i++) {
      final c = widget.children[i];
      if (c is SettingsSubtitle) {
        closeSection();
        header = i;
        headerText = c.subtitle;
        sectionMembers.clear();
        // Passt schon der Abschnittsname, gehört der ganze Abschnitt dazu.
        if (SettingsSearch.matches(headerText, q)) vis.add(i);
        continue;
      }
      final text = '${texts[i] ?? ''} $headerText';
      if (SettingsSearch.matches(text, q)) {
        vis.add(i);
        sectionMembers.add(i);
      }
    }
    closeSection();
    // Abschnitt mit passendem Namen: alle Einträge zeigen.
    header = -1;
    headerText = '';
    var nameMatches = false;
    for (var i = 0; i < widget.children.length; i++) {
      final c = widget.children[i];
      if (c is SettingsSubtitle) {
        nameMatches = SettingsSearch.matches(c.subtitle, q);
        continue;
      }
      if (nameMatches) vis.add(i);
    }
    setState(() => _visible = vis);
  }

  @override
  Widget build(BuildContext context) {
    final vis = _visible;
    final none = vis != null && vis.where((i) => widget.children[i] is! SettingsSubtitle).isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(contextMenuBuilder: federContextMenu, 
            key: const Key('settings-search'),
            controller: _ctrl,
            onChanged: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Einstellungen durchsuchen',
              border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(28))),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              suffixIcon: _ctrl.text.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('settings-search-clear'),
                      tooltip: 'Löschen',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _ctrl.clear();
                        _search('');
                      },
                    ),
            ),
          ),
        ),
        if (none)
          const Padding(
            key: Key('settings-search-empty'),
            padding: EdgeInsets.all(24),
            child: Text('Nichts gefunden. Versuche ein anderes Wort.'),
          ),
        for (var i = 0; i < widget.children.length; i++)
          _Entry(
            index: i,
            owner: this,
            hidden: vis != null && !vis.contains(i),
            child: widget.children[i],
          ),
      ],
    );
  }
}

class _Entry extends StatefulWidget {
  const _Entry({required this.index, required this.owner, required this.hidden, required this.child});

  final int index;
  final _SettingsSearchBodyState owner;
  final bool hidden;
  final Widget child;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  @override
  void initState() {
    super.initState();
    widget.owner._entries.add(this);
  }

  @override
  void dispose() {
    widget.owner._entries.remove(this);
    super.dispose();
  }

  /// Alle Texte dieses Eintrags (auch verborgene, z. B. zugeklappte Bereiche).
  String collectText() {
    final buf = StringBuffer();
    void walk(Element e) {
      final w = e.widget;
      if (w is Text) {
        buf
          ..write(' ')
          ..write(w.data ?? w.textSpan?.toPlainText() ?? '');
      } else if (w is Tooltip && w.message != null) {
        buf
          ..write(' ')
          ..write(w.message);
      }
      e.visitChildren(walk);
    }

    context.visitChildElements(walk);
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) => Offstage(offstage: widget.hidden, child: widget.child);
}
