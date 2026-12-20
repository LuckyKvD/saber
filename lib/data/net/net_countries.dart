/// Länder mit deutschen Namen (ISO-3166-Kürzel, klein) für die Roaming-Länderliste.
abstract class NetCountries {
  const NetCountries._();

  /// Voreinstellung: EU, Island, Liechtenstein, Norwegen, dazu Schweiz und Vereinigtes Königreich.
  static const defaults = [
    'at', 'be', 'bg', 'hr', 'cy', 'cz', 'dk', 'ee', 'fi', 'fr', 'de', 'gr', 'hu', 'ie', 'it', 'lv', 'lt', 'lu', 'mt', 'nl', 'pl', 'pt', 'ro', 'sk', 'si', 'es', 'se',
    'is', 'li', 'no', 'ch', 'gb',
  ];

  static String get defaultText => defaults.join(',');

  static Set<String> parse(String text) => {
    for (final p in text.split(RegExp(r'[,\s;]+')))
      if (p.trim().length == 2) p.trim().toLowerCase(),
  };

  static String encode(Iterable<String> codes) => (codes.toSet().toList()..sort()).join(',');

  /// Deutscher Name; unbekannte Kürzel erscheinen groß geschrieben.
  static String name(String code) => _names[code.toLowerCase()] ?? code.toUpperCase();

  /// Alle bekannten Länder, nach Namen sortiert.
  static List<String> all() => _names.keys.toList()..sort((a, b) => _names[a]!.compareTo(_names[b]!));

  static const _names = <String, String>{
    'af': 'Afghanistan', 'eg': 'Ägypten', 'al': 'Albanien', 'dz': 'Algerien', 'ad': 'Andorra', 'ao': 'Angola', 'ai': 'Anguilla',
    'ag': 'Antigua und Barbuda', 'ar': 'Argentinien', 'am': 'Armenien', 'aw': 'Aruba', 'az': 'Aserbaidschan', 'et': 'Äthiopien',
    'au': 'Australien', 'bs': 'Bahamas', 'bh': 'Bahrain', 'bd': 'Bangladesch', 'bb': 'Barbados', 'by': 'Belarus', 'be': 'Belgien',
    'bz': 'Belize', 'bj': 'Benin', 'bm': 'Bermuda', 'bt': 'Bhutan', 'bo': 'Bolivien', 'ba': 'Bosnien und Herzegowina',
    'bw': 'Botsuana', 'br': 'Brasilien', 'bn': 'Brunei', 'bg': 'Bulgarien', 'bf': 'Burkina Faso', 'bi': 'Burundi', 'cl': 'Chile',
    'cn': 'China', 'cr': 'Costa Rica', 'ci': 'Elfenbeinküste', 'dk': 'Dänemark', 'de': 'Deutschland', 'dm': 'Dominica',
    'do': 'Dominikanische Republik', 'dj': 'Dschibuti', 'ec': 'Ecuador', 'sv': 'El Salvador', 'ee': 'Estland', 'fj': 'Fidschi',
    'fi': 'Finnland', 'fr': 'Frankreich', 'ga': 'Gabun', 'gm': 'Gambia', 'ge': 'Georgien', 'gh': 'Ghana', 'gi': 'Gibraltar',
    'gd': 'Grenada', 'gr': 'Griechenland', 'gl': 'Grönland', 'gb': 'Vereinigtes Königreich', 'gp': 'Guadeloupe', 'gt': 'Guatemala',
    'gn': 'Guinea', 'gy': 'Guyana', 'ht': 'Haiti', 'hn': 'Honduras', 'hk': 'Hongkong', 'in': 'Indien', 'id': 'Indonesien',
    'iq': 'Irak', 'ir': 'Iran', 'ie': 'Irland', 'is': 'Island', 'il': 'Israel', 'it': 'Italien', 'jm': 'Jamaika', 'jp': 'Japan',
    'ye': 'Jemen', 'jo': 'Jordanien', 'ky': 'Kaimaninseln', 'kh': 'Kambodscha', 'cm': 'Kamerun', 'ca': 'Kanada', 'cv': 'Kap Verde',
    'kz': 'Kasachstan', 'qa': 'Katar', 'ke': 'Kenia', 'kg': 'Kirgisistan', 'co': 'Kolumbien', 'xk': 'Kosovo', 'hr': 'Kroatien',
    'cu': 'Kuba', 'kw': 'Kuwait', 'la': 'Laos', 'ls': 'Lesotho', 'lv': 'Lettland', 'lb': 'Libanon', 'ly': 'Libyen',
    'li': 'Liechtenstein', 'lt': 'Litauen', 'lu': 'Luxemburg', 'mo': 'Macau', 'mg': 'Madagaskar', 'mw': 'Malawi', 'my': 'Malaysia',
    'mv': 'Malediven', 'ml': 'Mali', 'mt': 'Malta', 'ma': 'Marokko', 'mq': 'Martinique', 'mr': 'Mauretanien', 'mu': 'Mauritius',
    'mx': 'Mexiko', 'md': 'Moldau', 'mc': 'Monaco', 'mn': 'Mongolei', 'me': 'Montenegro', 'ms': 'Montserrat', 'mz': 'Mosambik',
    'na': 'Namibia', 'np': 'Nepal', 'nz': 'Neuseeland', 'ni': 'Nicaragua', 'nl': 'Niederlande', 'ne': 'Niger', 'ng': 'Nigeria',
    'mk': 'Nordmazedonien', 'no': 'Norwegen', 'om': 'Oman', 'at': 'Österreich', 'pk': 'Pakistan', 'ps': 'Palästina', 'pa': 'Panama',
    'py': 'Paraguay', 'pe': 'Peru', 'ph': 'Philippinen', 'pl': 'Polen', 'pt': 'Portugal', 'pr': 'Puerto Rico', 're': 'Réunion',
    'rw': 'Ruanda', 'ro': 'Rumänien', 'ru': 'Russland', 'zm': 'Sambia', 'sm': 'San Marino', 'sa': 'Saudi-Arabien', 'se': 'Schweden',
    'ch': 'Schweiz', 'sn': 'Senegal', 'rs': 'Serbien', 'sc': 'Seychellen', 'sl': 'Sierra Leone', 'zw': 'Simbabwe', 'sg': 'Singapur',
    'sx': 'Sint Maarten', 'sk': 'Slowakei', 'si': 'Slowenien', 'so': 'Somalia', 'es': 'Spanien', 'lk': 'Sri Lanka',
    'kn': 'St. Kitts und Nevis', 'lc': 'St. Lucia', 'vc': 'St. Vincent und die Grenadinen', 'za': 'Südafrika', 'sd': 'Sudan',
    'kr': 'Südkorea', 'sr': 'Suriname', 'sy': 'Syrien', 'tj': 'Tadschikistan', 'tw': 'Taiwan', 'tz': 'Tansania', 'th': 'Thailand',
    'tg': 'Togo', 'to': 'Tonga', 'tt': 'Trinidad und Tobago', 'td': 'Tschad', 'cz': 'Tschechien', 'tn': 'Tunesien', 'tr': 'Türkei',
    'tm': 'Turkmenistan', 'tc': 'Turks- und Caicosinseln', 'ug': 'Uganda', 'ua': 'Ukraine', 'hu': 'Ungarn', 'uy': 'Uruguay',
    'us': 'USA', 'uz': 'Usbekistan', 'vu': 'Vanuatu', 'va': 'Vatikanstadt', 've': 'Venezuela', 'ae': 'Vereinigte Arabische Emirate',
    'vn': 'Vietnam', 'vg': 'Britische Jungferninseln', 'vi': 'Amerikanische Jungferninseln', 'cy': 'Zypern', 'cd': 'Kongo (Dem. Rep.)',
    'cg': 'Kongo (Rep.)', 'ck': 'Cookinseln', 'cw': 'Curaçao', 'bq': 'Bonaire, Sint Eustatius und Saba', 'bl': 'St. Barthélemy',
    'mf': 'St. Martin', 'gf': 'Französisch-Guayana', 'pf': 'Französisch-Polynesien', 'nc': 'Neukaledonien', 'yt': 'Mayotte',
    'fo': 'Färöer', 'ax': 'Åland', 'je': 'Jersey', 'gg': 'Guernsey', 'im': 'Isle of Man', 'fk': 'Falklandinseln', 'gu': 'Guam',
    'mm': 'Myanmar', 'kp': 'Nordkorea', 'er': 'Eritrea', 'ss': 'Südsudan', 'gq': 'Äquatorialguinea', 'gw': 'Guinea-Bissau',
    'cf': 'Zentralafrikanische Republik', 'km': 'Komoren', 'st': 'São Tomé und Príncipe', 'tl': 'Timor-Leste', 'pg': 'Papua-Neuguinea',
    'ws': 'Samoa', 'sb': 'Salomonen', 'ki': 'Kiribati', 'fm': 'Mikronesien', 'mh': 'Marshallinseln', 'pw': 'Palau', 'nr': 'Nauru',
    'tv': 'Tuvalu',
  };
}
