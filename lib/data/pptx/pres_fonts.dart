/// Die in Feder enthaltenen Schriften und ihre Namen in .pptx-Dateien.
abstract class PresFonts {
  /// Familie in Feder → Anzeigename.
  static const names = <String, String>{
    'Carlito': 'Carlito (wie Calibri)',
    'LiberationSans': 'Liberation Sans (wie Arial)',
    'LiberationSerif': 'Liberation Serif (wie Times)',
    'LiberationMono': 'Liberation Mono (wie Courier)',
    'AtkinsonHyperlegibleNext': 'Atkinson Hyperlegible',
    'FiraMono': 'Fira Mono',
    'Neucha': 'Neucha (Handschrift)',
    'Dekko': 'Dekko (Handschrift)',
  };

  static const _office = <String, String>{
    'Carlito': 'Calibri',
    'LiberationSans': 'Arial',
    'LiberationSerif': 'Times New Roman',
    'LiberationMono': 'Courier New',
    'AtkinsonHyperlegibleNext': 'Atkinson Hyperlegible Next',
    'FiraMono': 'Fira Mono',
    'Neucha': 'Neucha',
    'Dekko': 'Dekko',
  };

  static String? officeName(String family) => _office[family];

  /// Aus dem Schriftnamen einer .pptx-Datei; unbekannte Schriften werden zum Standard.
  static String? fromOffice(String? typeface) {
    if (typeface == null) return null;
    final t = typeface.toLowerCase();
    for (final e in _office.entries) {
      if (e.value.toLowerCase() == t) return e.key;
    }
    if (t.startsWith('helvetica')) return 'LiberationSans';
    if (t.startsWith('times')) return 'LiberationSerif';
    return null;
  }
}
