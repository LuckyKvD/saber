import 'package:flutter/material.dart';

/// Ergebnis des Filterdialogs: ausgeblendete Werte und/oder Sortierwunsch.
class FilterChoice {
  const FilterChoice(this.hide, this.sort);
  final Set<String> hide;

  /// `asc`, `desc` oder `null`.
  final String? sort;
}

const filterEmpty = '(Leer)';

Future<FilterChoice?> showFilterDialog(
  BuildContext context, {
  required String title,
  required List<String> values,
  required Set<String> hidden,
}) {
  final hide = {...hidden};
  return showDialog<FilterChoice>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    key: const Key('flt-asc'),
                    label: const Text('A → Z sortieren'),
                    onPressed: () => Navigator.of(c).pop(FilterChoice(hide, 'asc')),
                  ),
                  ActionChip(
                    key: const Key('flt-desc'),
                    label: const Text('Z → A sortieren'),
                    onPressed: () => Navigator.of(c).pop(FilterChoice(hide, 'desc')),
                  ),
                ],
              ),
              Row(
                children: [
                  TextButton(onPressed: () => setState(hide.clear), child: const Text('Alle')),
                  TextButton(onPressed: () => setState(() => hide.addAll(values)), child: const Text('Keine')),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final v in values)
                      CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: !hide.contains(v),
                        title: Text(v.isEmpty ? filterEmpty : v, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onChanged: (on) => setState(() => on == true ? hide.remove(v) : hide.add(v)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(
            key: const Key('flt-ok'),
            onPressed: () => Navigator.of(c).pop(FilterChoice(hide, null)),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

class SortChoice {
  const SortChoice(this.key, this.asc, this.header);
  final int key;
  final bool asc, header;
}

Future<SortChoice?> showSortDialog(
  BuildContext context, {
  required List<(int, String)> columns,
  required bool header,
}) {
  var key = columns.first.$1;
  var asc = true;
  var hdr = header;
  return showDialog<SortChoice>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Sortieren'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButton<int>(
              key: const Key('sort-col'),
              isExpanded: true,
              value: key,
              items: [for (final e in columns) DropdownMenuItem(value: e.$1, child: Text(e.$2, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => key = v ?? key),
            ),
            RadioListTile<bool>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: true,
              groupValue: asc,
              title: const Text('Aufsteigend (A → Z, klein → groß)'),
              onChanged: (v) => setState(() => asc = true),
            ),
            RadioListTile<bool>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: false,
              groupValue: asc,
              title: const Text('Absteigend (Z → A, groß → klein)'),
              onChanged: (v) => setState(() => asc = false),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: hdr,
              title: const Text('Erste Zeile ist Überschrift'),
              onChanged: (v) => setState(() => hdr = v ?? true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          TextButton(
            key: const Key('sort-ok'),
            onPressed: () => Navigator.of(c).pop(SortChoice(key, asc, hdr)),
            child: const Text('Sortieren'),
          ),
        ],
      ),
    ),
  );
}
