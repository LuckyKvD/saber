import 'dart:math' as math;

import 'package:saber/data/sheet/sheet_distributions.dart';
import 'package:saber/data/sheet/sheet_finance.dart';
import 'package:saber/data/sheet/sheet_format.dart';

// ---------------------------------------------------------------- Bezüge

String colNameOf(int c) {
  var n = c + 1;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

int colIndexOf(String letters) {
  var r = 0;
  for (final u in letters.toUpperCase().codeUnits) {
    r = r * 26 + (u - 64);
  }
  return r - 1;
}

const maxSheetCols = 16384;
const maxSheetRows = 1048576;

String cellName(int col, int row) => '${colNameOf(col)}${row + 1}';

final _refRe = RegExp(r'^(\$?)([A-Za-z]{1,3})(\$?)(\d+)$');

/// Zellbezug aus Text wie `$B$7`; sonst null.
({int col, int row, bool absCol, bool absRow})? parseCellRef(String word) {
  final m = _refRe.firstMatch(word);
  if (m == null) return null;
  final col = colIndexOf(m.group(2)!);
  final row = (int.tryParse(m.group(4)!) ?? 0) - 1;
  if (col < 0 || col >= maxSheetCols || row < 0 || row >= maxSheetRows) {
    return null;
  }
  return (col: col, row: row, absCol: m.group(1) == r'$', absRow: m.group(3) == r'$');
}

String quoteSheetName(String n) {
  final plain = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(n);
  final looksLikeRef = RegExp(r'^[A-Za-z]{1,3}\d+$').hasMatch(n);
  if (plain && !looksLikeRef) return n;
  return "'${n.replaceAll("'", "''")}'";
}

// ------------------------------------------------------------------- AST

abstract class Node {
  const Node();
}

class NumNode extends Node {
  const NumNode(this.v);
  final double v;
}

class StrNode extends Node {
  const StrNode(this.v);
  final String v;
}

class BoolNode extends Node {
  const BoolNode(this.v);
  final bool v;
}

class ErrNode extends Node {
  const ErrNode(this.err);
  final SheetError err;
}

class EmptyNode extends Node {
  const EmptyNode();
}

class NameNode extends Node {
  const NameNode(this.name);
  final String name;
}

class ParenNode extends Node {
  const ParenNode(this.e);
  final Node e;
}

class RefNode extends Node {
  const RefNode(
    this.col,
    this.row, {
    this.sheet,
    this.absCol = false,
    this.absRow = false,
  });
  final int col, row;
  final String? sheet;
  final bool absCol, absRow;

  RefNode withSheet(String? s) =>
      RefNode(col, row, sheet: s, absCol: absCol, absRow: absRow);
}

class RangeNode extends Node {
  const RangeNode(this.a, this.b);
  final RefNode a, b;
}

class UnaryNode extends Node {
  const UnaryNode(this.op, this.e);
  final String op;
  final Node e;
}

class PercentNode extends Node {
  const PercentNode(this.e);
  final Node e;
}

class BinaryNode extends Node {
  const BinaryNode(this.op, this.l, this.r);
  final String op;
  final Node l, r;
}

class CallNode extends Node {
  const CallNode(this.name, this.args);
  final String name;
  final List<Node> args;
}

// -------------------------------------------------- Funktionsnamen (de/en)

/// Deutsche Namen -> interne (englische) Namen. Englische Namen werden in der
/// deutschen Eingabe ebenfalls verstanden.
const Map<String, String> _deToEn = {
  'QUARTILE': 'QUARTILE',
  'BESTIMMTHEITSMASS': 'RSQ',
  'STFEHLERYX': 'STEYX',
  'KOVAR': 'COVAR',
  'SCHIEFE': 'SKEW',
  'KURT': 'KURT',
  'ARCTAN2': 'ATAN2',
  'SINUSHYP': 'SINH',
  'ARCCOSHYP': 'ACOSH',
  'ARCSINHYP': 'ASINH',
  'ARCTANHYP': 'ATANH',
  'KOTANGENS': 'COT',
  'COSEC': 'CSC',
  'SEKANS': 'SEC',
  'ZSATZINVEST': 'RRI',
  'ZZR2': 'PDURATION',
  'ZAHLENWERT': 'NUMBERVALUE',
  'ISPMT': 'ISPMT',
  'KUMZINSZ': 'CUMIPMT',
  'KUMKAPITAL': 'CUMPRINC',
  'KOSINUSHYP': 'COSH',
  'TANGENSHYP': 'TANH',
  'ZWEIFAKULTÄT': 'FACTDOUBLE',
  'ZWEIFAKULTAET': 'FACTDOUBLE',
  'RÖMISCH': 'ROMAN',
  'ARABISCH': 'ARABIC',
  'BASIS': 'BASE',
  'DEZIMAL': 'DECIMAL',
  'BININDEZ': 'BIN2DEC',
  'DEZINBIN': 'DEC2BIN',
  'DEZINHEX': 'DEC2HEX',
  'HEXINDEZ': 'HEX2DEC',
  'FEST': 'FIXED',
  'UNICODE': 'UNICODE',
  'UNIZEICHEN': 'UNICHAR',
  'ISOKALENDERWOCHE': 'ISOWEEKNUM',
  'TAGE360': 'DAYS360',
  'BRTEILJAHRE': 'YEARFRAC',
  'ZEITWERT': 'TIMEVALUE',
  'EFFEKTIV': 'EFFECT',
  'NOMINALZINS': 'NOMINAL',
  'ZW2': 'FVSCHEDULE',
  'DM': 'DOLLAR',
  'WERTALSTEXT': 'VALUETOTEXT',
  'BLATT': 'SHEET',
  'DBSUMME': 'DSUM',
  'DBANZAHL': 'DCOUNT',
  'DBANZAHL2': 'DCOUNTA',
  'DBMITTELWERT': 'DAVERAGE',
  'DBMAX': 'DMAX',
  'DBMIN': 'DMIN',
  'DBAUSZUG': 'DGET',
  'DBPRODUKT': 'DPRODUCT',
  'DBSTDABW': 'DSTDEV',
  'DBSTDABWN': 'DSTDEVP',
  'DBVARIANZ': 'DVAR',
  'DBVARIANZEN': 'DVARP',
  'GDA2': 'DB',
  'GDA': 'DDB',
  'QIKV': 'MIRR',
  'XKAPITALWERT': 'XNPV',
  'XINTZINSFUSS': 'XIRR',
  'NOTIERUNGDEZ': 'DOLLARDE',
  'NOTIERUNGBRU': 'DOLLARFR',
  'ZINSTERMTAGVA': 'COUPDAYBS',
  'ZINSTERMTAGE': 'COUPDAYS',
  'ZINSTERMTAGNZ': 'COUPDAYSNC',
  'ZINSTERMNZ': 'COUPNCD',
  'ZINSTERMZAHL': 'COUPNUM',
  'ZINSTERMVZ': 'COUPPCD',
  'AUFGELZINS': 'ACCRINT',
  'AUFGELZINSF': 'ACCRINTM',
  'KURS': 'PRICE',
  'UNREGER.KURS': 'ODDFPRICE',
  'UNREGER.REND': 'ODDFYIELD',
  'UNREGLE.KURS': 'ODDLPRICE',
  'UNREGLE.REND': 'ODDLYIELD',
  'KURSDISAGIO': 'PRICEDISC',
  'KURSFÄLLIG': 'PRICEMAT',
  'RENDITE': 'YIELD',
  'RENDITEDIS': 'YIELDDISC',
  'RENDITEFÄLL': 'YIELDMAT',
  'DISAGIO': 'DISC',
  'ZINSSATZ': 'INTRATE',
  'AUSZAHLUNG': 'RECEIVED',
  'TBILLÄQUIV': 'TBILLEQ',
  'TBILLKURS': 'TBILLPRICE',
  'TBILLRENDITE': 'TBILLYIELD',
  'NV': 'NA',
  'ISTFEHL': 'ISERR',
  'INDIREKT': 'INDIRECT',
  'BEREICH.VERSCHIEBEN': 'OFFSET',
  'ADRESSE': 'ADDRESS',
  'VERWEIS': 'LOOKUP',
  'BITUND': 'BITAND',
  'BITODER': 'BITOR',
  'BITXODER': 'BITXOR',
  'BITLVERSCHIEB': 'BITLSHIFT',
  'BITRVERSCHIEB': 'BITRSHIFT',
  'DELTA': 'DELTA',
  'GGANZZAHL': 'GESTEP',
  'SUMMEX2MY2': 'SUMX2MY2',
  'SUMMEX2PY2': 'SUMX2PY2',
  'SUMMEXMY2': 'SUMXMY2',
  'POLYNOMIAL': 'MULTINOMIAL',
  'KOMBINATIONEN2': 'COMBINA',
  'STANDARDISIERUNG': 'STANDARDIZE',
  'FISHER': 'FISHER',
  'FISHERINV': 'FISHERINV',
  'PEARSON': 'PEARSON',
  'TEXTVOR': 'TEXTBEFORE',
  'TEXTNACH': 'TEXTAFTER',
  'TEXTTEILEN': 'TEXTSPLIT',
  'SUMQUADRAT': 'SUMSQ',
  'GEOMITTEL': 'GEOMEAN',
  'HARMITTEL': 'HARMEAN',
  'MITTELABW': 'AVEDEV',
  'SUMQUADABW': 'DEVSQ',
  'KORREL': 'CORREL',
  'STEIGUNG': 'SLOPE',
  'ACHSENABSCHNITT': 'INTERCEPT',
  'SCHÄTZER': 'FORECAST',
  'SCHAETZER': 'FORECAST',
  'GERADE': 'EVEN',
  'UNGERADE': 'ODD',
  'KOMBINATIONEN': 'COMBIN',
  'VARIATIONEN': 'PERMUT',
  'LOG10': 'LOG10',
  'WURZELPI': 'SQRTPI',
  'ISTLOGISCH': 'ISLOGICAL',
  'ISTKTEXT': 'ISNONTEXT',
  'T': 'T',
  'N': 'N',
  'SÄUBERN': 'CLEAN',
  'SAEUBERN': 'CLEAN',
  'ERSTERWERT': 'SWITCH',
  'LIA': 'SLN',
  'DIA': 'SYD',
  'IKV': 'IRR',
  'MODALWERT': 'MODE',
  'SUMME': 'SUM',
  'MITTELWERT': 'AVERAGE',
  'ANZAHL': 'COUNT',
  'ANZAHL2': 'COUNTA',
  'RUNDEN': 'ROUND',
  'AUFRUNDEN': 'ROUNDUP',
  'ABRUNDEN': 'ROUNDDOWN',
  'GANZZAHL': 'INT',
  'WURZEL': 'SQRT',
  'POTENZ': 'POWER',
  'REST': 'MOD',
  'WENN': 'IF',
  'UND': 'AND',
  'ODER': 'OR',
  'NICHT': 'NOT',
  'WENNFEHLER': 'IFERROR',
  'SUMMEWENN': 'SUMIF',
  'ZÄHLENWENN': 'COUNTIF',
  'ZAEHLENWENN': 'COUNTIF',
  'MITTELWERTWENN': 'AVERAGEIF',
  'HEUTE': 'TODAY',
  'JETZT': 'NOW',
  'VERKETTEN': 'CONCATENATE',
  'LÄNGE': 'LEN',
  'LAENGE': 'LEN',
  'GROSS': 'UPPER',
  'KLEIN': 'LOWER',
  'PRODUKT': 'PRODUCT',
  'SVERWEIS': 'VLOOKUP',
  'MAXWENNS': 'MAXIFS',
  'MINWENNS': 'MINIFS',
  'STABW': 'STDEV',
  'STABWN': 'STDEVP',
  'VARIANZ': 'VAR',
  'VARIANZEN': 'VARP',
  'QUANTIL': 'PERCENTILE',
  'ANZAHLLEEREZELLEN': 'COUNTBLANK',
  'TEILERGEBNIS': 'SUBTOTAL',
  'OBERGRENZE': 'CEILING',
  'UNTERGRENZE': 'FLOOR',
  'VRUNDEN': 'MROUND',
  'KÜRZEN': 'TRUNC',
  'KUERZEN': 'TRUNC',
  'FAKULTÄT': 'FACT',
  'FAKULTAET': 'FACT',
  'GGT': 'GCD',
  'KGV': 'LCM',
  'ZUFALLSZAHL': 'RAND',
  'ZUFALLSBEREICH': 'RANDBETWEEN',
  'BOGENMASS': 'RADIANS',
  'GRAD': 'DEGREES',
  'ARCUSSINUS': 'ASIN',
  'ARCUSKOSINUS': 'ACOS',
  'ARCUSTANGENS': 'ATAN',
  'KOSINUS': 'COS',
  'SINUS': 'SIN',
  'TANGENS': 'TAN',
  'ZEILE': 'ROW',
  'SPALTE': 'COLUMN',
  'ZEILEN': 'ROWS',
  'SPALTEN': 'COLUMNS',
  'XODER': 'XOR',
  'WENNNV': 'IFNA',
  'ISTNV': 'ISNA',
  'ISTGERADE': 'ISEVEN',
  'ISTUNGERADE': 'ISODD',
  'IDENTISCH': 'EXACT',
  'GROSS2': 'PROPER',
  'ERSETZEN': 'REPLACE',
  'ZEICHEN': 'CHAR',
  'TEXTKETTE': 'CONCAT',
  'STUNDE': 'HOUR',
  'SEKUNDE': 'SECOND',
  'ZEIT': 'TIME',
  'DATWERT': 'DATEVALUE',
  'KALENDERWOCHE': 'WEEKNUM',
  'NETTOARBEITSTAGE': 'NETWORKDAYS',
  'ARBEITSTAG': 'WORKDAY',
  'WVERWEIS': 'HLOOKUP',
  'XVERWEIS': 'XLOOKUP',
  'VERGLEICH': 'MATCH',
  'WAHL': 'CHOOSE',
  'WENNS': 'IFS',
  'SUMMEWENNS': 'SUMIFS',
  'ZÄHLENWENNS': 'COUNTIFS',
  'ZAEHLENWENNS': 'COUNTIFS',
  'MITTELWERTWENNS': 'AVERAGEIFS',
  'KGRÖSSTE': 'LARGE',
  'KGROESSTE': 'LARGE',
  'KKLEINSTE': 'SMALL',
  'RANG': 'RANK',
  'VORZEICHEN': 'SIGN',
  'WECHSELN': 'SUBSTITUTE',
  'FINDEN': 'FIND',
  'SUCHEN': 'SEARCH',
  'WERT': 'VALUE',
  'WIEDERHOLEN': 'REPT',
  'TEXTVERKETTEN': 'TEXTJOIN',
  'WOCHENTAG': 'WEEKDAY',
  'EDATUM': 'EDATE',
  'MONATSENDE': 'EOMONTH',
  'TAGE': 'DAYS',
  'RMZ': 'PMT',
  'BW': 'PV',
  'ZW': 'FV',
  'ZZR': 'NPER',
  'ZINS': 'RATE',
  'ZINSZ': 'IPMT',
  'KAPZ': 'PPMT',
  'NBW': 'NPV',
  'ISTLEER': 'ISBLANK',
  'ISTZAHL': 'ISNUMBER',
  'ISTTEXT': 'ISTEXT',
  'ISTFEHLER': 'ISERROR',
  'LINKS': 'LEFT',
  'RECHTS': 'RIGHT',
  'TEIL': 'MID',
  'GLÄTTEN': 'TRIM',
  'GLAETTEN': 'TRIM',
  'DATUM': 'DATE',
  'JAHR': 'YEAR',
  'MONAT': 'MONTH',
  'TAG': 'DAY',
  'SUMMENPRODUKT': 'SUMPRODUCT',
  'WAHR': 'TRUE',
  'FALSCH': 'FALSE',
  'BINOM.VERT': 'BINOM.DIST',
  'BINOM.INV': 'BINOM.INV',
  'BINOM.VERT.BEREICH': 'BINOM.DIST.RANGE',
  'POISSON.VERT': 'POISSON.DIST',
  'EXPON.VERT': 'EXPON.DIST',
  'GAMMA.VERT': 'GAMMA.DIST',
  'GAMMA.INV': 'GAMMA.INV',
  'CHIQU.VERT': 'CHISQ.DIST',
  'CHIQU.VERT.RE': 'CHISQ.DIST.RT',
  'CHIQU.INV': 'CHISQ.INV',
  'CHIQU.INV.RE': 'CHISQ.INV.RT',
  'T.VERT': 'T.DIST',
  'T.VERT.2S': 'T.DIST.2T',
  'T.VERT.RE': 'T.DIST.RT',
  'T.INV': 'T.INV',
  'T.INV.2S': 'T.INV.2T',
  'TVERT': 'TDIST',
  'F.VERT': 'F.DIST',
  'F.VERT.RE': 'F.DIST.RT',
  'F.INV': 'F.INV',
  'F.INV.RE': 'F.INV.RT',
  'BETA.VERT': 'BETA.DIST',
  'BETA.INV': 'BETA.INV',
  'BETAVERT': 'BETADIST',
  'LOGNORM.VERT': 'LOGNORM.DIST',
  'LOGNORM.INV': 'LOGNORM.INV',
  'LOGNORMVERT': 'LOGNORMDIST',
  'WEIBULL.VERT': 'WEIBULL.DIST',
  'HYPGEOM.VERT': 'HYPGEOM.DIST',
  'HYPGEOMVERT': 'HYPGEOMDIST',
  'NEGBINOM.VERT': 'NEGBINOM.DIST',
  'NEGBINOMVERT': 'NEGBINOMDIST',
  'KONFIDENZ.NORM': 'CONFIDENCE.NORM',
  'KONFIDENZ.T': 'CONFIDENCE.T',
};


/// Moderne englische Excel-Namen (xlsx) auf die internen Namen abgebildet.
const Map<String, String> _enAlias = {
  'STDEV.S': 'STDEV', 'STDEV.P': 'STDEVP', 'VAR.S': 'VAR', 'VAR.P': 'VARP',
  'MODE.SNGL': 'MODE', 'COVARIANCE.P': 'COVAR', 'QUARTILE.INC': 'QUARTILE',
  'PERCENTILE.INC': 'PERCENTILE', 'RANK.EQ': 'RANK', 'NORMSDIST': 'NORM.S.DIST',
  'NORMSINV': 'NORM.S.INV', 'NORMDIST': 'NORM.DIST', 'NORMINV': 'NORM.INV',
  'BINOMDIST': 'BINOM.DIST',
  'CRITBINOM': 'BINOM.INV',
  'POISSON': 'POISSON.DIST',
  'EXPONDIST': 'EXPON.DIST',
  'GAMMADIST': 'GAMMA.DIST',
  'GAMMAINV': 'GAMMA.INV',
  'GAMMALN.PRECISE': 'GAMMALN',
  'CHIDIST': 'CHISQ.DIST.RT',
  'CHIINV': 'CHISQ.INV.RT',
  'TINV': 'T.INV.2T',
  'FDIST': 'F.DIST.RT',
  'FINV': 'F.INV.RT',
  'BETAINV': 'BETA.INV',
  'LOGINV': 'LOGNORM.INV',
  'WEIBULL': 'WEIBULL.DIST',
  'CONFIDENCE': 'CONFIDENCE.NORM',
};

/// Weitere deutsche Namen (Synonyme und neue Namen). Absichtlich getrennt von
/// [_deToEn], damit die Anzeige weiter den gewohnten Namen verwendet.
const Map<String, String> _deAlias = {
  'KURSFAELLIG': 'PRICEMAT',
  'RENDITEFAELL': 'YIELDMAT',
  'TBILLAEQUIV': 'TBILLEQ',
  'ARCSIN': 'ASIN', 'ARCCOS': 'ACOS', 'ARCTAN': 'ATAN', 'ARCSINH': 'ASINH',
  'ARCCOSH': 'ACOSH', 'ARCTANH': 'ATANH', 'QUADRATESUMME': 'SUMSQ',
  'STABW.S': 'STDEV', 'STABW.N': 'STDEVP', 'VAR.S': 'VAR', 'VAR.P': 'VARP',
  'MODUS.EINF': 'MODE', 'QUARTILE.INKL': 'QUARTILE', 'QUANTIL.INKL': 'PERCENTILE',
  'RANG.GLEICH': 'RANK', 'KOVARIANZ.P': 'COVAR', 'PROGNOSE.LINEAR': 'FORECAST',
  'PROGNOSE': 'FORECAST', 'BITVERSCHIEBLINKS': 'BITLSHIFT',
  'BITVERSCHIEBRECHTS': 'BITRSHIFT', 'ISTLOG': 'ISLOGICAL',
  'NORM.VERT': 'NORM.DIST', 'NORMVERT': 'NORM.DIST', 'NORM.INV': 'NORM.INV',
  'NORMINV': 'NORM.INV', 'NORM.S.VERT': 'NORM.S.DIST', 'NORMSVERT': 'NORM.S.DIST',
  'NORM.S.INV': 'NORM.S.INV', 'NORMSINV': 'NORM.S.INV', 'PHI': 'PHI',
  'GAUSS': 'GAUSS', 'COTH': 'COTH', 'CSCH': 'CSCH', 'SECH': 'SECH',
  'ARCCOT': 'ACOT', 'ARCCOTH': 'ACOTH', 'KOVARIANZ.S': 'COVARIANCE.S',
  'GESTUTZTMITTEL': 'TRIMMEAN', 'SCHIEFE.P': 'SKEW.P',
  'GAUSSFEHLER': 'ERF', 'GAUSSFEHLER.GENAU': 'ERF', 'GAUSSFKOMPL': 'ERFC',
  'GAUSSFKOMPL.GENAU': 'ERFC', 'DEZINOKT': 'DEC2OCT', 'OKTINDEZ': 'OCT2DEC',
  'BININHEX': 'BIN2HEX', 'BININOKT': 'BIN2OCT', 'HEXINBIN': 'HEX2BIN',
  'HEXINOKT': 'HEX2OCT', 'OKTINBIN': 'OCT2BIN', 'OKTINHEX': 'OCT2HEX',
  'BINOMVERT': 'BINOM.DIST',
  'KRITBINOM': 'BINOM.INV',
  'POISSON': 'POISSON.DIST',
  'EXPONVERT': 'EXPON.DIST',
  'GAMMAVERT': 'GAMMA.DIST',
  'GAMMAINV': 'GAMMA.INV',
  'GAMMALN.GENAU': 'GAMMALN',
  'CHIVERT': 'CHISQ.DIST.RT',
  'CHIINV': 'CHISQ.INV.RT',
  'TINV': 'T.INV.2T',
  'FVERT': 'F.DIST.RT',
  'FINV': 'F.INV.RT',
  'BETAINV': 'BETA.INV',
  'LOGINV': 'LOGNORM.INV',
  'WEIBULL': 'WEIBULL.DIST',
  'KONFIDENZ': 'CONFIDENCE.NORM',
};

final Map<String, String> _enToDe = () {
  final m = <String, String>{};
  for (final e in _deToEn.entries) {
    if (e.key.contains('AE') || e.key == 'KUERZEN' || e.key == 'KGROESSTE') continue;
    m[e.value] = e.key;
  }
  return m;
}();

/// Alle Funktionen (deutsch) für die Einfügehilfe, mit Kurzbeschreibung.
const List<(String, String)> sheetFunctionHelp = [
  ('SUMME', 'SUMME(Bereich; …) addiert Zahlen'),
  ('MITTELWERT', 'MITTELWERT(Bereich; …) Durchschnitt'),
  ('MIN', 'MIN(Bereich; …) kleinster Wert'),
  ('MAX', 'MAX(Bereich; …) größter Wert'),
  ('ANZAHL', 'ANZAHL(Bereich; …) zählt Zahlen'),
  ('ANZAHL2', 'ANZAHL2(Bereich; …) zählt nicht leere Zellen'),
  ('RUNDEN', 'RUNDEN(Zahl; Stellen)'),
  ('AUFRUNDEN', 'AUFRUNDEN(Zahl; Stellen)'),
  ('ABRUNDEN', 'ABRUNDEN(Zahl; Stellen)'),
  ('GANZZAHL', 'GANZZAHL(Zahl) rundet nach unten'),
  ('ABS', 'ABS(Zahl) Betrag'),
  ('WURZEL', 'WURZEL(Zahl)'),
  ('POTENZ', 'POTENZ(Basis; Exponent)'),
  ('REST', 'REST(Zahl; Divisor)'),
  ('PRODUKT', 'PRODUKT(Bereich; …) multipliziert'),
  ('SUMQUADRAT', 'SUMQUADRAT(Zahl; …) Summe der Quadrate'),
  ('GEOMITTEL', 'GEOMITTEL(Zahl; …) geometrisches Mittel'),
  ('HARMITTEL', 'HARMITTEL(Zahl; …) harmonisches Mittel'),
  ('MITTELABW', 'MITTELABW(Zahl; …) mittlere absolute Abweichung'),
  ('SUMQUADABW', 'SUMQUADABW(Zahl; …) Summe der quadrierten Abweichungen'),
  ('KORREL', 'KORREL(Bereich1; Bereich2) Korrelation'),
  ('STEIGUNG', 'STEIGUNG(Y-Werte; X-Werte)'),
  ('ACHSENABSCHNITT', 'ACHSENABSCHNITT(Y-Werte; X-Werte)'),
  ('SCHÄTZER', 'SCHÄTZER(x; Y-Werte; X-Werte) lineare Vorhersage'),
  ('GERADE', 'GERADE(Zahl) nächste gerade Zahl (von Null weg)'),
  ('UNGERADE', 'UNGERADE(Zahl) nächste ungerade Zahl (von Null weg)'),
  ('KOMBINATIONEN', 'KOMBINATIONEN(n; k) ohne Reihenfolge'),
  ('VARIATIONEN', 'VARIATIONEN(n; k) mit Reihenfolge'),
  ('LOG10', 'LOG10(Zahl)'),
  ('WURZELPI', 'WURZELPI(Zahl) Wurzel aus Zahl·π'),
  ('ISTLOGISCH', 'ISTLOGISCH(Wert)'),
  ('ISTKTEXT', 'ISTKTEXT(Wert) kein Text'),
  ('N', 'N(Wert) Zahl, sonst 0'),
  ('T', 'T(Wert) Text, sonst leer'),
  ('SÄUBERN', 'SÄUBERN(Text) entfernt nicht druckbare Zeichen'),
  ('ERSTERWERT', 'ERSTERWERT(Ausdruck; Wert1; Ergebnis1; …; Standard)'),
  ('LIA', 'LIA(Kosten; Restwert; Nutzungsdauer) lineare Abschreibung'),
  ('DIA', 'DIA(Kosten; Restwert; Nutzungsdauer; Periode) arithmetisch-degressiv'),
  ('IKV', 'IKV(Werte; Schätzwert) interner Zinsfuß'),
  ('MODALWERT', 'MODALWERT(Zahl; …) häufigster Wert'),
  ('MEDIAN', 'MEDIAN(Bereich; …)'),
  ('WENN', 'WENN(Prüfung; Dann; Sonst)'),
  ('UND', 'UND(Wahr1; Wahr2; …)'),
  ('ODER', 'ODER(Wahr1; Wahr2; …)'),
  ('NICHT', 'NICHT(Wahrheitswert)'),
  ('WENNFEHLER', 'WENNFEHLER(Wert; Ersatz)'),
  ('SUMMEWENN', 'SUMMEWENN(Bereich; Kriterium; Summenbereich)'),
  ('ZÄHLENWENN', 'ZÄHLENWENN(Bereich; Kriterium)'),
  ('MITTELWERTWENN', 'MITTELWERTWENN(Bereich; Kriterium; Mittelwertbereich)'),
  ('SVERWEIS', 'SVERWEIS(Suchkriterium; Matrix; Spalte; Bereich_Verweis)'),
  ('INDEX', 'INDEX(Matrix; Zeile; Spalte)'),
  ('SUMMENPRODUKT', 'SUMMENPRODUKT(Bereich1; Bereich2; …)'),
  ('HEUTE', 'HEUTE() aktuelles Datum'),
  ('JETZT', 'JETZT() Datum und Uhrzeit'),
  ('DATUM', 'DATUM(Jahr; Monat; Tag)'),
  ('JAHR', 'JAHR(Datum)'),
  ('MONAT', 'MONAT(Datum)'),
  ('TAG', 'TAG(Datum)'),
  ('TEXT', 'TEXT(Wert; "0,00")'),
  ('VERKETTEN', 'VERKETTEN(Text1; Text2; …)'),
  ('LÄNGE', 'LÄNGE(Text)'),
  ('LINKS', 'LINKS(Text; Anzahl)'),
  ('RECHTS', 'RECHTS(Text; Anzahl)'),
  ('TEIL', 'TEIL(Text; Start; Anzahl)'),
  ('GROSS', 'GROSS(Text)'),
  ('KLEIN', 'KLEIN(Text)'),
  ('GLÄTTEN', 'GLÄTTEN(Text)'),
  ('ISTLEER', 'ISTLEER(Zelle)'),
  ('ISTZAHL', 'ISTZAHL(Wert)'),
  ('ISTTEXT', 'ISTTEXT(Wert)'),
  ('ISTFEHLER', 'ISTFEHLER(Wert)'),
  ('PI', 'PI()'),
  ('SUMMEWENNS', 'SUMMEWENNS(Summenbereich; Bereich1; Kriterium1; …)'),
  ('ZÄHLENWENNS', 'ZÄHLENWENNS(Bereich1; Kriterium1; …)'),
  ('MITTELWERTWENNS', 'MITTELWERTWENNS(Mittelwertbereich; Bereich1; Kriterium1; …)'),
  ('WENNS', 'WENNS(Prüfung1; Wert1; Prüfung2; Wert2; …)'),
  ('WAHL', 'WAHL(Index; Wert1; Wert2; …)'),
  ('WVERWEIS', 'WVERWEIS(Suchkriterium; Matrix; Zeile; Bereich_Verweis)'),
  ('VERGLEICH', 'VERGLEICH(Suchkriterium; Bereich; Typ) Position'),
  ('XVERWEIS', 'XVERWEIS(Suchkriterium; Suchbereich; Rückgabebereich; Wenn_nicht_gefunden)'),
  ('KGRÖSSTE', 'KGRÖSSTE(Bereich; k)'),
  ('KKLEINSTE', 'KKLEINSTE(Bereich; k)'),
  ('RANG', 'RANG(Wert; Bereich; Reihenfolge)'),
  ('VORZEICHEN', 'VORZEICHEN(Zahl)'),
  ('EXP', 'EXP(Zahl)'),
  ('LN', 'LN(Zahl)'),
  ('LOG', 'LOG(Zahl; Basis)'),
  ('WECHSELN', 'WECHSELN(Text; Alt; Neu; Nr)'),
  ('FINDEN', 'FINDEN(Suchtext; Text; Start) mit Groß/Klein'),
  ('SUCHEN', 'SUCHEN(Suchtext; Text; Start) ohne Groß/Klein'),
  ('WERT', 'WERT(Text) Text in Zahl'),
  ('WIEDERHOLEN', 'WIEDERHOLEN(Text; Anzahl)'),
  ('TEXTVERKETTEN', 'TEXTVERKETTEN(Trenner; Leere_ignorieren; Text1; …)'),
  ('WOCHENTAG', 'WOCHENTAG(Datum; Typ)'),
  ('EDATUM', 'EDATUM(Datum; Monate)'),
  ('MONATSENDE', 'MONATSENDE(Datum; Monate)'),
  ('TAGE', 'TAGE(Enddatum; Startdatum)'),
  ('RMZ', 'RMZ(Zins; Zzr; Bw; Zw; Typ) Rate'),
  ('BW', 'BW(Zins; Zzr; Rmz; Zw; Typ) Barwert'),
  ('ZW', 'ZW(Zins; Zzr; Rmz; Bw; Typ) Endwert'),
  ('ZZR', 'ZZR(Zins; Rmz; Bw; Zw; Typ) Laufzeit'),
  ('ZINS', 'ZINS(Zzr; Rmz; Bw; Zw; Typ; Schätzwert)'),
  ('ZINSZ', 'ZINSZ(Zins; Zr; Zzr; Bw; Zw; Typ) Zinsanteil'),
  ('KAPZ', 'KAPZ(Zins; Zr; Zzr; Bw; Zw; Typ) Tilgungsanteil'),
  ('NBW', 'NBW(Zins; Wert1; Wert2; …) Nettobarwert'),
  ('MAXWENNS', 'MAXWENNS(Maxbereich; Bereich1; Kriterium1; …)'),
  ('MINWENNS', 'MINWENNS(Minbereich; Bereich1; Kriterium1; …)'),
  ('STABW', 'STABW(Bereich; …) Standardabweichung (Stichprobe)'),
  ('STABWN', 'STABWN(Bereich; …) Standardabweichung (Grundgesamtheit)'),
  ('VARIANZ', 'VARIANZ(Bereich; …) Varianz (Stichprobe)'),
  ('QUANTIL', 'QUANTIL(Bereich; k) mit k von 0 bis 1'),
  ('ANZAHLLEEREZELLEN', 'ANZAHLLEEREZELLEN(Bereich)'),
  ('TEILERGEBNIS', 'TEILERGEBNIS(Funktion 1-9; Bereich) z. B. 9 = Summe'),
  ('OBERGRENZE', 'OBERGRENZE(Zahl; Vielfaches)'),
  ('UNTERGRENZE', 'UNTERGRENZE(Zahl; Vielfaches)'),
  ('VRUNDEN', 'VRUNDEN(Zahl; Vielfaches)'),
  ('KÜRZEN', 'KÜRZEN(Zahl; Stellen)'),
  ('QUOTIENT', 'QUOTIENT(Zähler; Nenner) ganzzahlig'),
  ('FAKULTÄT', 'FAKULTÄT(Zahl)'),
  ('GGT', 'GGT(Zahl1; Zahl2; …)'),
  ('KGV', 'KGV(Zahl1; Zahl2; …)'),
  ('ZUFALLSZAHL', 'ZUFALLSZAHL() zwischen 0 und 1'),
  ('ZUFALLSBEREICH', 'ZUFALLSBEREICH(Von; Bis)'),
  ('ZEILE', 'ZEILE(Bezug) Zeilennummer'),
  ('SPALTE', 'SPALTE(Bezug) Spaltennummer'),
  ('ZEILEN', 'ZEILEN(Bereich) Anzahl'),
  ('SPALTEN', 'SPALTEN(Bereich) Anzahl'),
  ('XODER', 'XODER(Wahr1; Wahr2; …)'),
  ('WENNNV', 'WENNNV(Wert; Ersatz) bei #NV'),
  ('ISTNV', 'ISTNV(Wert)'),
  ('ISTGERADE', 'ISTGERADE(Zahl)'),
  ('ISTUNGERADE', 'ISTUNGERADE(Zahl)'),
  ('IDENTISCH', 'IDENTISCH(Text1; Text2) mit Groß/Klein'),
  ('GROSS2', 'GROSS2(Text) Wortanfänge groß'),
  ('ERSETZEN', 'ERSETZEN(Text; Start; Anzahl; Neu)'),
  ('ZEICHEN', 'ZEICHEN(Code)'),
  ('CODE', 'CODE(Text) Code des ersten Zeichens'),
  ('TEXTKETTE', 'TEXTKETTE(Text1; Text2; …)'),
  ('STUNDE', 'STUNDE(Zeit)'),
  ('MINUTE', 'MINUTE(Zeit)'),
  ('SEKUNDE', 'SEKUNDE(Zeit)'),
  ('ZEIT', 'ZEIT(Stunde; Minute; Sekunde)'),
  ('DATWERT', 'DATWERT(Text) Text in Datum'),
  ('KALENDERWOCHE', 'KALENDERWOCHE(Datum; 21) ISO-Woche'),
  ('NETTOARBEITSTAGE', 'NETTOARBEITSTAGE(Start; Ende; Feiertage)'),
  ('ARBEITSTAG', 'ARBEITSTAG(Start; Tage; Feiertage)'),
  ('DATEDIF', 'DATEDIF(Start; Ende; "Y"/"M"/"D"/"YM"/"MD"/"YD")'),
  ('SINUS', 'SINUS(Zahl im Bogenmaß)'),
  ('KOSINUS', 'KOSINUS(Zahl im Bogenmaß)'),
  ('TANGENS', 'TANGENS(Zahl im Bogenmaß)'),
  ('BOGENMASS', 'BOGENMASS(Grad)'),
  ('GRAD', 'GRAD(Bogenmaß)'),
  ('QUARTILE', 'QUARTILE(Bereich; 0–4)'),
  ('BESTIMMTHEITSMASS', 'BESTIMMTHEITSMASS(Y; X) R²'),
  ('STFEHLERYX', 'STFEHLERYX(Y; X) Standardfehler'),
  ('KOVAR', 'KOVAR(Y; X) Kovarianz (Grundgesamtheit)'),
  ('SCHIEFE', 'SCHIEFE(Bereich)'),
  ('KURT', 'KURT(Bereich) Wölbung'),
  ('ARCTAN2', 'ARCTAN2(X; Y)'),
  ('SINUSHYP', 'SINUSHYP(Zahl)'),
  ('ARCCOSHYP', 'ARCCOSHYP(Zahl) Zahl ≥ 1'),
  ('ARCSINHYP', 'ARCSINHYP(Zahl)'),
  ('ARCTANHYP', 'ARCTANHYP(Zahl) −1 < Zahl < 1'),
  ('KOTANGENS', 'KOTANGENS(Winkel im Bogenmaß)'),
  ('COSEC', 'COSEC(Winkel im Bogenmaß)'),
  ('SEKANS', 'SEKANS(Winkel im Bogenmaß)'),
  ('ZSATZINVEST', 'ZSATZINVEST(Zzr; Bw; Zw) Zins je Periode'),
  ('ZZR2', 'ZZR2(Zins; Bw; Zw) Perioden bis Zielwert'),
  ('ZAHLENWERT', 'ZAHLENWERT(Text; Dezimaltrenner; Gruppentrenner)'),
  ('ISPMT', 'ISPMT(Zins; Periode ab 0; Zzr; Bw)'),
  ('KUMZINSZ', 'KUMZINSZ(Zins; Zzr; Bw; Start; Ende; Typ)'),
  ('KUMKAPITAL', 'KUMKAPITAL(Zins; Zzr; Bw; Start; Ende; Typ)'),
  ('KOSINUSHYP', 'KOSINUSHYP(Zahl)'),
  ('TANGENSHYP', 'TANGENSHYP(Zahl)'),
  ('ZWEIFAKULTÄT', 'ZWEIFAKULTÄT(n) n·(n−2)·…'),
  ('RÖMISCH', 'RÖMISCH(Zahl) 1–3999'),
  ('ARABISCH', 'ARABISCH(Text) römisch → Zahl'),
  ('BASIS', 'BASIS(Zahl; Basis; Mindestlänge)'),
  ('DEZIMAL', 'DEZIMAL(Text; Basis)'),
  ('BININDEZ', 'BININDEZ(Text)'),
  ('DEZINBIN', 'DEZINBIN(Zahl; Stellen)'),
  ('DEZINHEX', 'DEZINHEX(Zahl; Stellen)'),
  ('HEXINDEZ', 'HEXINDEZ(Text)'),
  ('FEST', 'FEST(Zahl; Dezimalen; ohne Tausenderpunkt) als Text'),
  ('UNICODE', 'UNICODE(Text) Codepunkt'),
  ('UNIZEICHEN', 'UNIZEICHEN(Code)'),
  ('ISOKALENDERWOCHE', 'ISOKALENDERWOCHE(Datum)'),
  ('TAGE360', 'TAGE360(Start; Ende; Europäisch)'),
  ('BRTEILJAHRE', 'BRTEILJAHRE(Start; Ende; Basis 0–4)'),
  ('ZEITWERT', 'ZEITWERT("hh:mm:ss")'),
  ('EFFEKTIV', 'EFFEKTIV(Nominalzins; Perioden)'),
  ('NOMINALZINS', 'NOMINALZINS(Effektivzins; Perioden)'),
  ('ZW2', 'ZW2(Kapital; Zinssätze)'),
  ('DM', 'DM(Zahl; Dezimalen) als Euro-Text'),
  ('REGEXTEST', 'REGEXTEST(Text; Muster; Groß/Klein 0/1) passt das Muster?'),
  ('REGEXEXTRACT', 'REGEXEXTRACT(Text; Muster; 0; Groß/Klein 0/1) erster Treffer'),
  ('REGEXREPLACE', 'REGEXREPLACE(Text; Muster; Ersatz; Vorkommen; Groß/Klein) mit \$1 für Gruppen'),
  ('WERTALSTEXT', 'WERTALSTEXT(Wert; Format 0/1)'),
  ('BLATT', 'BLATT() Nummer des aktuellen Blatts'),
  ('DBSUMME', 'DBSUMME(Datenbank; Feld; Suchkriterien) Summe der passenden Datensätze'),
  ('DBANZAHL', 'DBANZAHL(Datenbank; Feld; Suchkriterien) zählt Zahlen'),
  ('DBANZAHL2', 'DBANZAHL2(Datenbank; Feld; Suchkriterien) zählt nicht leere Zellen'),
  ('DBMITTELWERT', 'DBMITTELWERT(Datenbank; Feld; Suchkriterien) Mittelwert'),
  ('DBMAX', 'DBMAX(Datenbank; Feld; Suchkriterien) Maximum'),
  ('DBMIN', 'DBMIN(Datenbank; Feld; Suchkriterien) Minimum'),
  ('DBAUSZUG', 'DBAUSZUG(Datenbank; Feld; Suchkriterien) genau ein Treffer'),
  ('DBPRODUKT', 'DBPRODUKT(Datenbank; Feld; Suchkriterien) Produkt'),
  ('DBSTDABW', 'DBSTDABW(Datenbank; Feld; Suchkriterien) Standardabweichung Stichprobe'),
  ('DBSTDABWN', 'DBSTDABWN(Datenbank; Feld; Suchkriterien) Standardabweichung Grundgesamtheit'),
  ('DBVARIANZ', 'DBVARIANZ(Datenbank; Feld; Suchkriterien) Varianz Stichprobe'),
  ('DBVARIANZEN', 'DBVARIANZEN(Datenbank; Feld; Suchkriterien) Varianz Grundgesamtheit'),
  ('GDA2', 'GDA2(Ansch; Rest; Dauer; Periode; Monate) geometrisch-degressiv'),
  ('GDA', 'GDA(Ansch; Rest; Dauer; Periode; Faktor) degressiv'),
  ('VDB', 'VDB(Ansch; Rest; Dauer; Start; Ende; Faktor; Kein_Wechsel) variabel degressiv'),
  ('QIKV', 'QIKV(Werte; Investition; Reinvestition) modifizierter Zinsfuß'),
  ('XKAPITALWERT', 'XKAPITALWERT(Zins; Werte; Daten) unregelmäßige Zeitpunkte'),
  ('XINTZINSFUSS', 'XINTZINSFUSS(Werte; Daten) unregelmäßige Zeitpunkte'),
  ('NOTIERUNGDEZ', 'NOTIERUNGDEZ(Bruchzahl; Nenner)'),
  ('NOTIERUNGBRU', 'NOTIERUNGBRU(Dezimalzahl; Nenner)'),
  ('ZINSTERMTAGVA', 'ZINSTERMTAGVA(Abrechnung; Fälligkeit; Häufigkeit; Basis) Tage seit letztem Zins'),
  ('ZINSTERMTAGE', 'ZINSTERMTAGE(Abrechnung; Fälligkeit; Häufigkeit; Basis) Tage der Zinsperiode'),
  ('ZINSTERMTAGNZ', 'ZINSTERMTAGNZ(Abrechnung; Fälligkeit; Häufigkeit; Basis) Tage bis nächsten Zins'),
  ('ZINSTERMNZ', 'ZINSTERMNZ(Abrechnung; Fälligkeit; Häufigkeit; Basis) nächster Zinstermin'),
  ('ZINSTERMZAHL', 'ZINSTERMZAHL(Abrechnung; Fälligkeit; Häufigkeit; Basis) Anzahl Zinstermine'),
  ('ZINSTERMVZ', 'ZINSTERMVZ(Abrechnung; Fälligkeit; Häufigkeit; Basis) letzter Zinstermin'),
  ('AUFGELZINS', 'AUFGELZINS(Ausgabe; Erster_Zins; Abrechnung; Satz; Nennwert; Häufigkeit; Basis; Methode) Stückzinsen'),
  ('AUFGELZINSF', 'AUFGELZINSF(Ausgabe; Abrechnung; Satz; Nennwert; Basis) Stückzinsen bei Fälligkeit'),
  ('KURS', 'KURS(Abrechnung; Fälligkeit; Satz; Rendite; Rückzahlung; Häufigkeit; Basis)'),
  ('KURSDISAGIO', 'KURSDISAGIO(Abrechnung; Fälligkeit; Disagio; Rückzahlung; Basis)'),
  ('KURSFÄLLIG', 'KURSFÄLLIG(Abrechnung; Fälligkeit; Ausgabe; Satz; Rendite; Basis)'),
  ('RENDITE', 'RENDITE(Abrechnung; Fälligkeit; Satz; Kurs; Rückzahlung; Häufigkeit; Basis)'),
  ('RENDITEDIS', 'RENDITEDIS(Abrechnung; Fälligkeit; Kurs; Rückzahlung; Basis)'),
  ('RENDITEFÄLL', 'RENDITEFÄLL(Abrechnung; Fälligkeit; Ausgabe; Satz; Kurs; Basis)'),
  ('DURATION', 'DURATION(Abrechnung; Fälligkeit; Satz; Rendite; Häufigkeit; Basis) Macaulay'),
  ('MDURATION', 'MDURATION(Abrechnung; Fälligkeit; Satz; Rendite; Häufigkeit; Basis) modifiziert'),
  ('DISAGIO', 'DISAGIO(Abrechnung; Fälligkeit; Kurs; Rückzahlung; Basis)'),
  ('ZINSSATZ', 'ZINSSATZ(Abrechnung; Fälligkeit; Anlage; Rückzahlung; Basis)'),
  ('AUSZAHLUNG', 'AUSZAHLUNG(Abrechnung; Fälligkeit; Anlage; Disagio; Basis)'),
  ('TBILLÄQUIV', 'TBILLÄQUIV(Abrechnung; Fälligkeit; Disagio)'),
  ('TBILLKURS', 'TBILLKURS(Abrechnung; Fälligkeit; Disagio)'),
  ('TBILLRENDITE', 'TBILLRENDITE(Abrechnung; Fälligkeit; Kurs)'),
  ('AMORLINC', 'AMORLINC(Ansch; Kaufdatum; Erste_Periode; Rest; Periode; Satz; Basis) französisch linear'),
  ('AMORDEGRC', 'AMORDEGRC(Ansch; Kaufdatum; Erste_Periode; Rest; Periode; Satz; Basis) französisch degressiv'),
  ('BITUND', 'BITUND(Zahl1; Zahl2)'),
  ('BITODER', 'BITODER(Zahl1; Zahl2)'),
  ('BITXODER', 'BITXODER(Zahl1; Zahl2)'),
  ('BITLVERSCHIEB', 'BITLVERSCHIEB(Zahl; Stellen)'),
  ('BITRVERSCHIEB', 'BITRVERSCHIEB(Zahl; Stellen)'),
  ('DELTA', 'DELTA(Zahl1; Zahl2) 1 wenn gleich'),
  ('GGANZZAHL', 'GGANZZAHL(Zahl; Schritt) 1 wenn Zahl ≥ Schritt'),
  ('SUMMEX2MY2', 'SUMMEX2MY2(Bereich1; Bereich2)'),
  ('SUMMEX2PY2', 'SUMMEX2PY2(Bereich1; Bereich2)'),
  ('SUMMEXMY2', 'SUMMEXMY2(Bereich1; Bereich2)'),
  ('POLYNOMIAL', 'POLYNOMIAL(Zahl1; Zahl2; …)'),
  ('KOMBINATIONEN2', 'KOMBINATIONEN2(n; k) mit Wiederholung'),
  ('STANDARDISIERUNG', 'STANDARDISIERUNG(x; Mittelwert; Standardabw.)'),
  ('FISHER', 'FISHER(x) für −1 < x < 1'),
  ('FISHERINV', 'FISHERINV(y)'),
  ('PEARSON', 'PEARSON(Bereich1; Bereich2)'),
  ('NV', 'NV() erzeugt #NV'),
  ('ISTFEHL', 'ISTFEHL(Wert) Fehler außer #NV'),
  ('INDIREKT', 'INDIREKT("A1:B3") Bezug aus Text'),
  ('BEREICH.VERSCHIEBEN', 'BEREICH.VERSCHIEBEN(Bezug; Zeilen; Spalten; Höhe; Breite)'),
  ('ADRESSE', 'ADRESSE(Zeile; Spalte; Abs 1–4; WAHR; Blatt)'),
  ('VERWEIS', 'VERWEIS(Suchwert; Suchbereich; Ergebnisbereich) sortiert'),
  ('TEXTVOR', 'TEXTVOR(Text; Trenner; Vorkommen)'),
  ('TEXTNACH', 'TEXTNACH(Text; Trenner; Vorkommen)'),
  ('NORM.VERT', 'NORM.VERT(x; Mittelwert; Standabw; Kumuliert)'),
  ('NORM.S.VERT', 'NORM.S.VERT(z; Kumuliert)'),
  ('NORM.INV', 'NORM.INV(Wahrsch; Mittelwert; Standabw)'),
  ('NORM.S.INV', 'NORM.S.INV(Wahrsch)'),
  ('PHI', 'PHI(x) Dichte der Standardnormalverteilung'),
  ('GAUSS', 'GAUSS(z) = NORM.S.VERT(z) − 0,5'),
  ('COTH', 'COTH(Zahl) Hyperbelkotangens'),
  ('CSCH', 'CSCH(Zahl) Hyperbelkosekans'),
  ('SECH', 'SECH(Zahl) Hyperbelsekans'),
  ('ARCCOT', 'ARCCOT(Zahl) Arkuskotangens'),
  ('ARCCOTH', 'ARCCOTH(Zahl) inverser Hyperbelkotangens'),
  ('KOVARIANZ.S', 'KOVARIANZ.S(Bereich1; Bereich2) Stichprobe'),
  ('KOVARIANZ.P', 'KOVARIANZ.P(Bereich1; Bereich2) Grundgesamtheit'),
  ('GESTUTZTMITTEL', 'GESTUTZTMITTEL(Bereich; Prozent)'),
  ('SCHIEFE.P', 'SCHIEFE.P(Bereich) Grundgesamtheit'),
  ('STABW.S', 'STABW.S(Bereich; …) Stichprobe'),
  ('STABW.N', 'STABW.N(Bereich; …) Grundgesamtheit'),
  ('VAR.S', 'VAR.S(Bereich; …) Stichprobe'),
  ('VAR.P', 'VAR.P(Bereich; …) Grundgesamtheit'),
  ('MODUS.EINF', 'MODUS.EINF(Bereich; …) häufigster Wert'),
  ('QUARTILE.INKL', 'QUARTILE.INKL(Bereich; Quartil)'),
  ('QUANTIL.INKL', 'QUANTIL.INKL(Bereich; k)'),
  ('RANG.GLEICH', 'RANG.GLEICH(Wert; Bereich; Reihenfolge)'),
  ('PROGNOSE.LINEAR', 'PROGNOSE.LINEAR(x; Y; X)'),
  ('GAUSSFEHLER', 'GAUSSFEHLER(Untergrenze; Obergrenze)'),
  ('GAUSSFKOMPL', 'GAUSSFKOMPL(Zahl)'),
  ('DEZINOKT', 'DEZINOKT(Zahl; Stellen)'),
  ('OKTINDEZ', 'OKTINDEZ(Text)'),
  ('BININHEX', 'BININHEX(Text; Stellen)'),
  ('BININOKT', 'BININOKT(Text; Stellen)'),
  ('HEXINBIN', 'HEXINBIN(Text; Stellen)'),
  ('HEXINOKT', 'HEXINOKT(Text; Stellen)'),
  ('OKTINBIN', 'OKTINBIN(Text; Stellen)'),
  ('OKTINHEX', 'OKTINHEX(Text; Stellen)'),
  ('ARCSIN', 'ARCSIN(Zahl)'),
  ('ARCCOS', 'ARCCOS(Zahl)'),
  ('ARCTAN', 'ARCTAN(Zahl)'),
  ('ARCSINH', 'ARCSINH(Zahl)'),
  ('ARCCOSH', 'ARCCOSH(Zahl)'),
  ('ARCTANH', 'ARCTANH(Zahl)'),
  ('QUADRATESUMME', 'QUADRATESUMME(Zahl1; …)'),
  ('BITVERSCHIEBLINKS', 'BITVERSCHIEBLINKS(Zahl; Verschiebung)'),
  ('BITVERSCHIEBRECHTS', 'BITVERSCHIEBRECHTS(Zahl; Verschiebung)'),
  ('BINOM.VERT', 'BINOM.VERT(Erfolge; Versuche; p; Kumuliert)'),
  ('BINOM.INV', 'BINOM.INV(Versuche; p; Alpha) kleinster Wert mit Verteilung ≥ Alpha'),
  ('BINOM.VERT.BEREICH', 'BINOM.VERT.BEREICH(Versuche; p; Erfolge; Erfolge2)'),
  ('POISSON.VERT', 'POISSON.VERT(x; Mittelwert; Kumuliert)'),
  ('EXPON.VERT', 'EXPON.VERT(x; Lambda; Kumuliert)'),
  ('GAMMA.VERT', 'GAMMA.VERT(x; Alpha; Beta; Kumuliert)'),
  ('GAMMA.INV', 'GAMMA.INV(Wahrsch; Alpha; Beta)'),
  ('GAMMA', 'GAMMA(Zahl) Gammafunktion'),
  ('GAMMALN', 'GAMMALN(Zahl) natürlicher Logarithmus der Gammafunktion'),
  ('CHIQU.VERT', 'CHIQU.VERT(x; Freiheitsgrade; Kumuliert)'),
  ('CHIQU.VERT.RE', 'CHIQU.VERT.RE(x; Freiheitsgrade) rechter Rand'),
  ('CHIQU.INV', 'CHIQU.INV(Wahrsch; Freiheitsgrade)'),
  ('CHIQU.INV.RE', 'CHIQU.INV.RE(Wahrsch; Freiheitsgrade) rechter Rand'),
  ('T.VERT', 'T.VERT(x; Freiheitsgrade; Kumuliert)'),
  ('T.VERT.2S', 'T.VERT.2S(x; Freiheitsgrade) zweiseitig'),
  ('T.VERT.RE', 'T.VERT.RE(x; Freiheitsgrade) rechter Rand'),
  ('T.INV', 'T.INV(Wahrsch; Freiheitsgrade)'),
  ('T.INV.2S', 'T.INV.2S(Wahrsch; Freiheitsgrade) zweiseitig'),
  ('TVERT', 'TVERT(x; Freiheitsgrade; Seiten) ältere Form'),
  ('F.VERT', 'F.VERT(x; FG1; FG2; Kumuliert)'),
  ('F.VERT.RE', 'F.VERT.RE(x; FG1; FG2) rechter Rand'),
  ('F.INV', 'F.INV(Wahrsch; FG1; FG2)'),
  ('F.INV.RE', 'F.INV.RE(Wahrsch; FG1; FG2) rechter Rand'),
  ('BETA.VERT', 'BETA.VERT(x; Alpha; Beta; Kumuliert; A; B)'),
  ('BETA.INV', 'BETA.INV(Wahrsch; Alpha; Beta; A; B)'),
  ('LOGNORM.VERT', 'LOGNORM.VERT(x; Mittelwert; Standabw; Kumuliert)'),
  ('LOGNORM.INV', 'LOGNORM.INV(Wahrsch; Mittelwert; Standabw)'),
  ('WEIBULL.VERT', 'WEIBULL.VERT(x; Alpha; Beta; Kumuliert)'),
  ('HYPGEOM.VERT', 'HYPGEOM.VERT(Erfolge Stichprobe; Stichprobe; Erfolge Gesamt; Gesamt; Kumuliert)'),
  ('NEGBINOM.VERT', 'NEGBINOM.VERT(Misserfolge; Erfolge; p; Kumuliert)'),
  ('KONFIDENZ.NORM', 'KONFIDENZ.NORM(Alpha; Standabw; Umfang)'),
  ('KONFIDENZ.T', 'KONFIDENZ.T(Alpha; Standabw; Umfang)'),
];


/// Funktionen, die der Rechner kennt (interne, englische Namen).
const Set<String> sheetFunctionNames = {
  'SUM', 'AVERAGE', 'MIN', 'MAX', 'PRODUCT', 'MEDIAN', 'COUNT', 'COUNTA',
  'ROUND', 'ROUNDUP', 'ROUNDDOWN', 'INT', 'ABS', 'SQRT', 'POWER', 'MOD', 'PI',
  'IF', 'AND', 'OR', 'NOT', 'IFERROR', 'SUMIF', 'AVERAGEIF', 'COUNTIF',
  'VLOOKUP', 'INDEX', 'SUMPRODUCT', 'TODAY', 'NOW', 'DATE', 'YEAR', 'MONTH',
  'SUMIFS', 'COUNTIFS', 'AVERAGEIFS', 'IFS', 'CHOOSE', 'HLOOKUP', 'MATCH',
  'XLOOKUP', 'LARGE', 'SMALL', 'RANK', 'SIGN', 'EXP', 'LN', 'LOG', 'SUBSTITUTE',
  'FIND', 'SEARCH', 'VALUE', 'REPT', 'TEXTJOIN', 'WEEKDAY', 'EDATE', 'EOMONTH',
  'MAXIFS', 'MINIFS', 'STDEV', 'STDEVP', 'VAR', 'VARP', 'PERCENTILE', 'COUNTBLANK',
  'SUBTOTAL', 'CEILING', 'FLOOR', 'MROUND', 'TRUNC', 'QUOTIENT', 'FACT', 'GCD',
  'LCM', 'RAND', 'RANDBETWEEN', 'SIN', 'COS', 'TAN', 'ASIN', 'ACOS', 'ATAN',
  'RADIANS', 'DEGREES', 'ROW', 'COLUMN', 'ROWS', 'COLUMNS', 'XOR', 'IFNA', 'ISNA',
  'ISEVEN', 'ISODD', 'EXACT', 'PROPER', 'REPLACE', 'CHAR', 'CODE', 'CONCAT',
  'HOUR', 'MINUTE', 'SECOND', 'TIME', 'DATEVALUE', 'WEEKNUM', 'NETWORKDAYS',
  'WORKDAY', 'DATEDIF',
  'SUMSQ', 'GEOMEAN', 'HARMEAN', 'AVEDEV', 'DEVSQ', 'CORREL', 'SLOPE', 'INTERCEPT',
  'FORECAST', 'EVEN', 'ODD', 'COMBIN', 'PERMUT', 'LOG10', 'SQRTPI', 'ISLOGICAL',
  'ISNONTEXT', 'T', 'N', 'CLEAN', 'SWITCH', 'SLN', 'SYD', 'IRR', 'MODE',
  'DAYS', 'PMT', 'PV', 'FV', 'NPER', 'RATE', 'IPMT', 'PPMT', 'NPV',
  'DAY', 'TEXT', 'CONCATENATE', 'LEN', 'UPPER', 'LOWER', 'TRIM', 'LEFT',
  'RIGHT', 'MID', 'ISBLANK', 'ISNUMBER', 'ISTEXT', 'ISERROR', 'TRUE', 'FALSE',
  'ADDRESS', 'ARABIC', 'ATAN2', 'BASE', 'BIN2DEC', 'COSH', 'COVAR', 'DAYS360', 'DEC2BIN', 'DEC2HEX', 'DECIMAL', 'EFFECT', 'FACTDOUBLE', 'FIXED', 'FVSCHEDULE', 'HEX2DEC', 'INDIRECT', 'ISERR', 'ISOWEEKNUM', 'KURT', 'LOOKUP', 'NA', 'NOMINAL', 'OFFSET', 'QUARTILE', 'ROMAN', 'RSQ', 'SINH', 'SKEW', 'STEYX', 'TANH', 'TEXTAFTER', 'TEXTBEFORE', 'TEXTSPLIT', 'TIMEVALUE', 'UNICHAR', 'UNICODE', 'YEARFRAC',
  'BITAND', 'BITOR', 'BITXOR', 'BITLSHIFT', 'BITRSHIFT', 'DELTA', 'GESTEP', 'SUMX2MY2', 'SUMX2PY2', 'SUMXMY2',
  'MULTINOMIAL', 'COMBINA', 'STANDARDIZE', 'FISHER', 'FISHERINV', 'PEARSON',
  'ACOSH', 'ASINH', 'ATANH', 'COT', 'CSC', 'SEC', 'RRI', 'PDURATION', 'ISPMT', 'NUMBERVALUE',
  'CUMIPMT', 'CUMPRINC',
  'DOLLAR', 'REGEXTEST', 'REGEXEXTRACT', 'REGEXREPLACE', 'VALUETOTEXT', 'SHEET',
  'DSUM', 'DCOUNT', 'DCOUNTA', 'DAVERAGE', 'DMAX', 'DMIN', 'DGET', 'DPRODUCT', 'DSTDEV', 'DSTDEVP', 'DVAR', 'DVARP',
  'ACCRINT', 'ACCRINTM', 'AMORDEGRC', 'AMORLINC', 'COUPDAYBS', 'COUPDAYS', 'COUPDAYSNC', 'COUPNCD', 'COUPNUM', 'COUPPCD', 'DB', 'DDB', 'DISC', 'DOLLARDE', 'DOLLARFR', 'DURATION', 'INTRATE', 'MDURATION', 'MIRR', 'ODDFPRICE', 'ODDFYIELD', 'ODDLPRICE', 'ODDLYIELD', 'PRICE', 'PRICEDISC', 'PRICEMAT', 'RECEIVED', 'TBILLEQ', 'TBILLPRICE', 'TBILLYIELD', 'VDB', 'XIRR', 'XNPV', 'YIELD', 'YIELDDISC', 'YIELDMAT',
  'NORM.DIST', 'NORM.S.DIST', 'NORM.INV', 'NORM.S.INV', 'PHI', 'GAUSS', 'COTH',
  'CSCH', 'SECH', 'ACOT', 'ACOTH', 'COVARIANCE.S', 'TRIMMEAN', 'SKEW.P', 'ERF',
  'ERFC', 'DEC2OCT', 'OCT2DEC', 'BIN2HEX', 'BIN2OCT', 'HEX2BIN', 'HEX2OCT',
  'OCT2BIN', 'OCT2HEX',
  'BETA.DIST', 'BETA.INV', 'BETADIST', 'BINOM.DIST', 'BINOM.DIST.RANGE', 'BINOM.INV', 'CHISQ.DIST', 'CHISQ.DIST.RT', 'CHISQ.INV', 'CHISQ.INV.RT', 'CONFIDENCE.NORM', 'CONFIDENCE.T', 'EXPON.DIST', 'F.DIST', 'F.DIST.RT', 'F.INV', 'F.INV.RT', 'GAMMA', 'GAMMA.DIST', 'GAMMA.INV', 'GAMMALN', 'HYPGEOM.DIST', 'HYPGEOMDIST', 'LOGNORM.DIST', 'LOGNORM.INV', 'LOGNORMDIST', 'NEGBINOM.DIST', 'NEGBINOMDIST', 'POISSON.DIST', 'T.DIST', 'T.DIST.2T', 'T.DIST.RT', 'T.INV', 'T.INV.2T', 'TDIST', 'WEIBULL.DIST',
};

/// Ob alle Funktionen und Namen der Formel bekannt sind (für den Import).
bool formulaSupported(Node n, {Set<String> names = const {}}) {
  if (n is NameNode) return names.contains(n.name.toUpperCase());
  if (n is CallNode) {
    return sheetFunctionNames.contains(n.name) && n.args.every((a) => formulaSupported(a, names: names));
  }
  if (n is ParenNode) return formulaSupported(n.e, names: names);
  if (n is UnaryNode) return formulaSupported(n.e, names: names);
  if (n is PercentNode) return formulaSupported(n.e, names: names);
  if (n is BinaryNode) return formulaSupported(n.l, names: names) && formulaSupported(n.r, names: names);
  return true;
}

// ---------------------------------------------------------------- Parser

class FormulaParseException implements Exception {
  FormulaParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _identStart = RegExp(r'[\p{L}_$]', unicode: true);
final _identPart = RegExp(r'[\p{L}\p{N}_$.]', unicode: true);

class FormulaParser {
  FormulaParser._(this.src, this.english);

  final String src;
  final bool english;
  int _i = 0;

  /// Formel ohne führendes `=`. Deutsch: `;` trennt Argumente, `,` ist das
  /// Dezimalzeichen. Englisch (xlsx): `,` trennt, `.` ist das Dezimalzeichen.
  static Node parse(String text, {bool english = false}) {
    final p = FormulaParser._(text, english);
    final n = p._expr();
    p._ws();
    if (p._i < p.src.length) {
      throw FormulaParseException('Unerwartetes Zeichen „${p.src[p._i]}“');
    }
    return n;
  }

  String get _sep => english ? ',' : ';';

  void _ws() {
    while (_i < src.length) {
      final c = src[_i];
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
        _i++;
      } else {
        break;
      }
    }
  }

  bool _eat(String t) {
    _ws();
    if (src.startsWith(t, _i)) {
      _i += t.length;
      return true;
    }
    return false;
  }

  String _peek() {
    _ws();
    return _i < src.length ? src[_i] : '';
  }

  Node _expr() {
    var l = _concat();
    while (true) {
      _ws();
      String? op;
      for (final c in const ['<>', '<=', '>=', '=', '<', '>']) {
        if (src.startsWith(c, _i)) {
          op = c;
          break;
        }
      }
      if (op == null) return l;
      _i += op.length;
      l = BinaryNode(op, l, _concat());
    }
  }

  Node _concat() {
    var l = _add();
    while (_eat('&')) {
      l = BinaryNode('&', l, _add());
    }
    return l;
  }

  Node _add() {
    var l = _mul();
    while (true) {
      final c = _peek();
      if (c == '+' || c == '-') {
        _i++;
        l = BinaryNode(c, l, _mul());
      } else {
        return l;
      }
    }
  }

  Node _mul() {
    var l = _pow();
    while (true) {
      final c = _peek();
      if (c == '*' || c == '/') {
        _i++;
        l = BinaryNode(c, l, _pow());
      } else {
        return l;
      }
    }
  }

  Node _pow() {
    var l = _unary();
    while (_eat('^')) {
      l = BinaryNode('^', l, _unary());
    }
    return l;
  }

  Node _unary() {
    final c = _peek();
    if (c == '-') {
      _i++;
      return UnaryNode('-', _unary());
    }
    if (c == '+') {
      _i++;
      return _unary();
    }
    return _postfix();
  }

  Node _postfix() {
    var e = _primary();
    while (_peek() == '%') {
      _i++;
      e = PercentNode(e);
    }
    return e;
  }

  bool _isDigit(String c) => c.isNotEmpty && c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;

  Node _primary() {
    final c = _peek();
    if (c.isEmpty) throw FormulaParseException('Die Formel ist unvollständig');
    if (c == '(') {
      _i++;
      final e = _expr();
      if (!_eat(')')) throw FormulaParseException('Schließende Klammer fehlt');
      return ParenNode(e);
    }
    if (c == '"') return _string();
    final next = _i + 1 < src.length ? src[_i + 1] : '';
    if (_isDigit(c) || ((c == '.' || (!english && c == ',')) && _isDigit(next))) {
      return _number();
    }
    if (c == '#') return _errorLiteral();
    if (c == "'" || _identStart.hasMatch(c)) return _ident();
    throw FormulaParseException('Unerwartetes Zeichen „$c“');
  }

  Node _number() {
    final re = english
        ? RegExp(r'(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?')
        : RegExp(r'(?:\d+(?:[.,]\d+)?|[.,]\d+)(?:[eE][+-]?\d+)?');
    final m = re.matchAsPrefix(src, _i);
    if (m == null) throw FormulaParseException('Zahl erwartet');
    _i = m.end;
    final v = double.tryParse(m.group(0)!.replaceAll(',', '.'));
    if (v == null) throw FormulaParseException('Ungültige Zahl');
    return NumNode(v);
  }

  Node _string() {
    _i++;
    final b = StringBuffer();
    while (true) {
      if (_i >= src.length) throw FormulaParseException('Anführungszeichen fehlt');
      final c = src[_i];
      if (c == '"') {
        if (_i + 1 < src.length && src[_i + 1] == '"') {
          b.write('"');
          _i += 2;
          continue;
        }
        _i++;
        break;
      }
      b.write(c);
      _i++;
    }
    return StrNode(b.toString());
  }

  Node _errorLiteral() {
    final m = RegExp(
      r'#(?:DIV/0!|WERT!|BEZUG!|NAME\?|ZAHL!|NV|ZIRKEL!|FORMEL!|VALUE!|REF!|N/A|NUM!|NULL!)',
    ).matchAsPrefix(src, _i);
    if (m == null) throw FormulaParseException('Unbekannter Fehlerwert');
    _i = m.end;
    switch (m.group(0)) {
      case '#DIV/0!':
        return const ErrNode(SheetError.div0);
      case '#WERT!' || '#VALUE!':
        return const ErrNode(SheetError.value);
      case '#BEZUG!' || '#REF!':
        return const ErrNode(SheetError.ref);
      case '#NAME?':
        return const ErrNode(SheetError.name);
      case '#ZAHL!' || '#NUM!':
        return const ErrNode(SheetError.number);
      case '#ZIRKEL!':
        return const ErrNode(SheetError.circular);
      case '#FORMEL!':
        return const ErrNode(SheetError.formula);
      default:
        return const ErrNode(SheetError.na);
    }
  }

  String _word() {
    final start = _i;
    while (_i < src.length && _identPart.hasMatch(src[_i])) {
      _i++;
    }
    return src.substring(start, _i);
  }

  String _canonical(String word) {
    final up = word.toUpperCase();
    if (english) return _enAlias[up] ?? up;
    return _deToEn[up] ?? _deAlias[up] ?? up;
  }

  Node _ident() {
    if (src[_i] == "'") {
      _i++;
      final b = StringBuffer();
      while (true) {
        if (_i >= src.length) throw FormulaParseException('Tabellenname nicht beendet');
        final ch = src[_i];
        if (ch == "'") {
          if (_i + 1 < src.length && src[_i + 1] == "'") {
            b.write("'");
            _i += 2;
            continue;
          }
          _i++;
          break;
        }
        b.write(ch);
        _i++;
      }
      if (_i >= src.length || src[_i] != '!') {
        throw FormulaParseException('„!“ nach dem Tabellennamen erwartet');
      }
      _i++;
      return _refTail(_word(), b.toString());
    }
    final word = _word();
    if (_i < src.length && src[_i] == '!') {
      _i++;
      return _refTail(_word(), word);
    }
    if (_i < src.length && src[_i] == '(') {
      _i++;
      return CallNode(_canonical(word), _args());
    }
    final up = word.toUpperCase();
    if (up == 'WAHR' || up == 'TRUE') return const BoolNode(true);
    if (up == 'FALSCH' || up == 'FALSE') return const BoolNode(false);
    if (parseCellRef(word) != null) return _refTail(word, null);
    return NameNode(word);
  }

  List<Node> _args() {
    final args = <Node>[];
    _ws();
    if (_i < src.length && src[_i] == ')') {
      _i++;
      return args;
    }
    while (true) {
      _ws();
      if (_i >= src.length) throw FormulaParseException('Schließende Klammer fehlt');
      if (src[_i] == _sep || src[_i] == ')') {
        args.add(const EmptyNode());
      } else {
        args.add(_expr());
      }
      _ws();
      if (_i >= src.length) throw FormulaParseException('Schließende Klammer fehlt');
      if (src[_i] == _sep) {
        _i++;
        continue;
      }
      if (src[_i] == ')') {
        _i++;
        return args;
      }
      throw FormulaParseException('Unerwartetes Zeichen „${src[_i]}“');
    }
  }

  RefNode _toRef(String word, String? sheet) {
    final r = parseCellRef(word);
    if (r == null) throw FormulaParseException('Ungültiger Bezug „$word“');
    return RefNode(r.col, r.row, sheet: sheet, absCol: r.absCol, absRow: r.absRow);
  }

  Node _refTail(String word, String? sheet) {
    final a = _toRef(word, sheet);
    if (_i < src.length && src[_i] == ':') {
      _i++;
      final w2 = _word();
      return RangeNode(a, _toRef(w2, sheet));
    }
    return a;
  }
}

// ---------------------------------------------------------- Text aus AST

String _numText(double v, bool english) {
  final s = v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();
  return english ? s : s.replaceAll('.', ',');
}

String _refText(RefNode r) {
  final sheet = r.sheet == null ? '' : '${quoteSheetName(r.sheet!)}!';
  return '$sheet${r.absCol ? r'$' : ''}${colNameOf(r.col)}${r.absRow ? r'$' : ''}${r.row + 1}';
}

/// Formel als Text (deutsch oder englisch/xlsx), ohne führendes `=`.
String formulaText(Node n, {bool english = false}) {
  final sep = english ? ',' : ';';
  String go(Node n) {
    if (n is NumNode) return _numText(n.v, english);
    if (n is StrNode) return '"${n.v.replaceAll('"', '""')}"';
    if (n is BoolNode) return english ? (n.v ? 'TRUE' : 'FALSE') : (n.v ? 'WAHR' : 'FALSCH');
    if (n is ErrNode) return n.err.code;
    if (n is EmptyNode) return '';
    if (n is NameNode) return n.name;
    if (n is ParenNode) return '(${go(n.e)})';
    if (n is RefNode) return _refText(n);
    if (n is RangeNode) {
      final b = n.b.withSheet(null);
      return '${_refText(n.a)}:${_refText(b)}';
    }
    if (n is UnaryNode) return '${n.op}${go(n.e)}';
    if (n is PercentNode) return '${go(n.e)}%';
    if (n is BinaryNode) return '${go(n.l)}${n.op}${go(n.r)}';
    if (n is CallNode) {
      final name = english ? n.name : (_enToDe[n.name] ?? n.name);
      return '$name(${n.args.map(go).join(sep)})';
    }
    return '';
  }

  return go(n);
}

/// Wendet [f] auf jeden Bezug an; `null` als Ergebnis macht daraus `#BEZUG!`.
Node mapRefs(Node n, RefNode? Function(RefNode r) f) {
  Node go(Node n) {
    if (n is RefNode) {
      final r = f(n);
      return r ?? const ErrNode(SheetError.ref);
    }
    if (n is RangeNode) {
      final a = f(n.a);
      final b = f(n.b);
      if (a == null || b == null) return const ErrNode(SheetError.ref);
      return RangeNode(a, b);
    }
    if (n is ParenNode) return ParenNode(go(n.e));
    if (n is UnaryNode) return UnaryNode(n.op, go(n.e));
    if (n is PercentNode) return PercentNode(go(n.e));
    if (n is BinaryNode) return BinaryNode(n.op, go(n.l), go(n.r));
    if (n is CallNode) return CallNode(n.name, [for (final a in n.args) go(a)]);
    return n;
  }

  return go(n);
}

/// Vertauscht in den Formatcodes von TEXT() Punkt und Komma (englisch <-> deutsch).
/// Datumsformate bleiben unberührt. Die Umkehrung ist dieselbe Funktion.
Node swapTextFormatSeparators(Node n) {
  String swap(String f) {
    final bare = f.replaceAll(RegExp(r'"[^"]*"'), '').replaceAll(RegExp(r'\\.'), '');
    if (RegExp(r'[ymdhsjt]', caseSensitive: false).hasMatch(bare)) return f;
    final b = StringBuffer();
    var quoted = false;
    for (final ch in f.split('')) {
      if (ch == '"') quoted = !quoted;
      b.write(quoted ? ch : (ch == '.' ? ',' : (ch == ',' ? '.' : ch)));
    }
    return b.toString();
  }

  Node go(Node n) {
    if (n is ParenNode) return ParenNode(go(n.e));
    if (n is UnaryNode) return UnaryNode(n.op, go(n.e));
    if (n is PercentNode) return PercentNode(go(n.e));
    if (n is BinaryNode) return BinaryNode(n.op, go(n.l), go(n.r));
    if (n is CallNode) {
      final a = [for (final x in n.args) go(x)];
      if (n.name == 'TEXT' && a.length == 2 && a[1] is StrNode) a[1] = StrNode(swap((a[1] as StrNode).v));
      return CallNode(n.name, a);
    }
    return n;
  }

  return go(n);
}

/// Passt Bezüge an, wenn im Blatt [target] Zeilen/Spalten eingefügt
/// ([delta] > 0) oder gelöscht ([delta] < 0) werden, ab Position [at].
/// [own] ist das Blatt der Formel (für Bezüge ohne Blattnamen).
Node restructureFormula(
  Node n, {
  required String own,
  required String target,
  required bool rows,
  required int at,
  required int delta,
  required void Function() onChange,
}) {
  final tl = target.toLowerCase();
  bool hits(RefNode r) => (r.sheet ?? own).toLowerCase() == tl;
  int axis(RefNode r) => rows ? r.row : r.col;
  RefNode withAxis(RefNode r, int v) => RefNode(
    rows ? r.col : v,
    rows ? v : r.row,
    sheet: r.sheet,
    absCol: r.absCol,
    absRow: r.absRow,
  );

  Node go(Node n) {
    if (n is RefNode) {
      if (!hits(n)) return n;
      final v = axis(n);
      if (delta > 0) {
        if (v < at) return n;
        onChange();
        final nv = v + delta;
        if (nv >= (rows ? maxSheetRows : maxSheetCols)) return const ErrNode(SheetError.ref);
        return withAxis(n, nv);
      }
      final k = -delta;
      if (v < at) return n;
      onChange();
      if (v >= at + k) return withAxis(n, v - k);
      return const ErrNode(SheetError.ref);
    }
    if (n is RangeNode) {
      if (!hits(n.a)) return n;
      final av = axis(n.a);
      final bv = axis(n.b);
      final lo = math.min(av, bv);
      final hi = math.max(av, bv);
      int nlo;
      int nhi;
      if (delta > 0) {
        if (hi < at) return n;
        nlo = lo >= at ? lo + delta : lo;
        nhi = hi + delta;
        if (nhi >= (rows ? maxSheetRows : maxSheetCols)) nhi = (rows ? maxSheetRows : maxSheetCols) - 1;
      } else {
        final k = -delta;
        if (hi < at) return n;
        if (lo >= at + k) {
          nlo = lo - k;
          nhi = hi - k;
        } else {
          nlo = lo < at ? lo : at;
          nhi = hi >= at + k ? hi - k : at - 1;
          if (nhi < nlo) {
            onChange();
            return const ErrNode(SheetError.ref);
          }
        }
      }
      onChange();
      return av <= bv ? RangeNode(withAxis(n.a, nlo), withAxis(n.b, nhi)) : RangeNode(withAxis(n.a, nhi), withAxis(n.b, nlo));
    }
    if (n is ParenNode) return ParenNode(go(n.e));
    if (n is UnaryNode) return UnaryNode(n.op, go(n.e));
    if (n is PercentNode) return PercentNode(go(n.e));
    if (n is BinaryNode) return BinaryNode(n.op, go(n.l), go(n.r));
    if (n is CallNode) return CallNode(n.name, [for (final a in n.args) go(a)]);
    return n;
  }

  return go(n);
}

/// Verschiebt die relativen Bezüge (Kopieren, Ausfüllen).
Node shiftFormula(Node n, int dc, int dr) => mapRefs(n, (r) {
  final c = r.absCol ? r.col : r.col + dc;
  final w = r.absRow ? r.row : r.row + dr;
  if (c < 0 || w < 0 || c >= maxSheetCols || w >= maxSheetRows) return null;
  return RefNode(c, w, sheet: r.sheet, absCol: r.absCol, absRow: r.absRow);
});

// ------------------------------------------------------------ Auswertung

/// Ein Zellbereich als Argument.
class RangeVal {
  const RangeVal(this.sheet, this.c1, this.r1, this.c2, this.r2);
  final int sheet, c1, r1, c2, r2;
  int get rows => r2 - r1 + 1;
  int get cols => c2 - c1 + 1;
}

/// Ergebnis mit mehreren Zellen (zum Beispiel TEXTTEILEN); die Arbeitsmappe lässt es in die Nachbarzellen überlaufen.
class ArrayVal {
  const ArrayVal(this.rows);
  final List<List<Object?>> rows;
}

/// Was der Rechner von der Arbeitsmappe braucht.
abstract interface class EvalHost {
  int? sheetIndexByName(String name);
  Object? valueAt(int sheet, int col, int row);
  int maxRow(int sheet);
  int maxCol(int sheet);
  DateTime now();

  /// Definition eines benannten Bereichs (Bezug oder Konstante), sonst null.
  Node? namedNode(String name);
}

class EvalCtx {
  const EvalCtx(this.host, this.sheet, {this.array = false});
  final EvalHost host;
  final int sheet;

  /// In Matrix-Argumenten (SUMMENPRODUKT) wird zellweise gerechnet.
  final bool array;
}

class SheetEx implements Exception {
  SheetEx(this.err);
  final SheetError err;
}

double _num(Object? v) {
  if (v == null) return 0;
  if (v is double) return v;
  if (v is bool) return v ? 1 : 0;
  if (v is SheetError) throw SheetEx(v);
  if (v is String) {
    final p = parseNumber(v);
    if (p == null) throw SheetEx(SheetError.value);
    return p;
  }
  throw SheetEx(SheetError.value);
}

String _str(Object? v) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is double) return formatGeneral(v);
  if (v is bool) return v ? 'WAHR' : 'FALSCH';
  if (v is SheetError) throw SheetEx(v);
  throw SheetEx(SheetError.value);
}

bool _bool(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is double) return v != 0;
  if (v is SheetError) throw SheetEx(v);
  if (v is String) {
    final u = v.toUpperCase();
    if (u == 'WAHR' || u == 'TRUE') return true;
    if (u == 'FALSCH' || u == 'FALSE') return false;
  }
  throw SheetEx(SheetError.value);
}

int _rank(Object? v) => v is double ? 1 : (v is String ? 2 : 3);

int _compare(Object? a, Object? b) {
  if (a is SheetError) throw SheetEx(a);
  if (b is SheetError) throw SheetEx(b);
  var x = a;
  var y = b;
  if (x == null) x = (y is String) ? '' : (y is bool ? false : 0.0);
  if (y == null) y = (x is String) ? '' : (x is bool ? false : 0.0);
  final rx = _rank(x);
  final ry = _rank(y);
  if (rx != ry) return rx.compareTo(ry);
  if (x is double && y is double) return x.compareTo(y);
  if (x is String && y is String) return x.toLowerCase().compareTo(y.toLowerCase());
  if (x is bool && y is bool) return (x ? 1 : 0).compareTo(y ? 1 : 0);
  return 0;
}

Object? _scalar(Object? v, EvalCtx x) {
  if (v is RangeVal) {
    if (v.rows == 1 && v.cols == 1) return x.host.valueAt(v.sheet, v.c1, v.r1);
    throw SheetEx(SheetError.value);
  }
  return v;
}

int _sheetOf(RefNode r, EvalCtx x) {
  if (r.sheet == null) return x.sheet;
  final i = x.host.sheetIndexByName(r.sheet!);
  if (i == null) throw SheetEx(SheetError.ref);
  return i;
}

/// Wertet [n] aus; Fehler als [SheetEx]. Das Ergebnis ist null, double,
/// String, bool, [SheetError] (als Zellwert) oder [RangeVal].
Object? evalNode(Node n, EvalCtx x) {
  if (n is NumNode) return n.v;
  if (n is StrNode) return n.v;
  if (n is BoolNode) return n.v;
  if (n is ErrNode) throw SheetEx(n.err);
  if (n is EmptyNode) return null;
  if (n is NameNode) {
    final t = x.host.namedNode(n.name);
    if (t == null) throw SheetEx(SheetError.name);
    return evalNode(t, x);
  }
  if (n is ParenNode) return evalNode(n.e, x);
  if (n is RefNode) return x.host.valueAt(_sheetOf(n, x), n.col, n.row);
  if (n is RangeNode) {
    final si = _sheetOf(n.a, x);
    return RangeVal(
      si,
      math.min(n.a.col, n.b.col),
      math.min(n.a.row, n.b.row),
      math.max(n.a.col, n.b.col),
      math.max(n.a.row, n.b.row),
    );
  }
  if (n is UnaryNode) {
    return _each(evalNode(n.e, x), x, (v) => -_num(v));
  }
  if (n is PercentNode) {
    return _each(evalNode(n.e, x), x, (v) => _num(v) / 100);
  }
  if (n is BinaryNode) return _binary(n, x);
  if (n is CallNode) return _call(n, x);
  throw SheetEx(SheetError.formula);
}

/// Größte Zahl an Zellen, die eine Matrixrechnung anfassen darf.
const _maxArrayCells = 200000;

/// Bereich oder Matrix als Zeilenliste; null bei Einzelwerten.
List<List<Object?>>? _matrix(Object? v, EvalCtx x) {
  if (v is ArrayVal) return v.rows;
  if (v is! RangeVal || (v.rows == 1 && v.cols == 1)) return null;
  // Ganze Spalten nur bis zum Ende der Daten.
  final end = math.min(v.r2, math.max(v.r1, x.host.maxRow(v.sheet)));
  if ((end - v.r1 + 1) * v.cols > _maxArrayCells) {
    throw SheetEx(SheetError.value);
  }
  return [
    for (var r = v.r1; r <= end; r++)
      [for (var c = v.c1; c <= v.c2; c++) x.host.valueAt(v.sheet, c, r)],
  ];
}

Object? _each(Object? v, EvalCtx x, Object? Function(Object?) f) {
  final m = x.array ? _matrix(v, x) : null;
  if (m == null) return f(_scalar(v, x));
  return ArrayVal([
    for (final row in m) [for (final e in row) f(e)],
  ]);
}

Object? _binary(BinaryNode n, EvalCtx x) {
  final va = evalNode(n.l, x);
  final vb = evalNode(n.r, x);
  if (x.array) {
    final ma = _matrix(va, x);
    final mb = _matrix(vb, x);
    if (ma != null || mb != null) {
      final shape = ma ?? mb!;
      if (ma != null &&
          mb != null &&
          (ma.length != mb.length || ma.first.length != mb.first.length)) {
        throw SheetEx(SheetError.value);
      }
      final sa = ma == null ? _scalar(va, x) : null;
      final sb = mb == null ? _scalar(vb, x) : null;
      return ArrayVal([
        for (var r = 0; r < shape.length; r++)
          [
            for (var c = 0; c < shape.first.length; c++)
              _apply(
                n.op,
                ma == null ? sa : ma[r][c],
                mb == null ? sb : mb[r][c],
              ),
          ],
      ]);
    }
  }
  return _apply(n.op, _scalar(va, x), _scalar(vb, x));
}

Object _apply(String op, Object? a, Object? b) {
  switch (op) {
    case '&':
      return _str(a) + _str(b);
    case '=':
      return _compare(a, b) == 0;
    case '<>':
      return _compare(a, b) != 0;
    case '<':
      return _compare(a, b) < 0;
    case '>':
      return _compare(a, b) > 0;
    case '<=':
      return _compare(a, b) <= 0;
    case '>=':
      return _compare(a, b) >= 0;
  }
  final p = _num(a);
  final q = _num(b);
  double r;
  switch (op) {
    case '+':
      r = p + q;
    case '-':
      r = p - q;
    case '*':
      r = p * q;
    case '/':
      if (q == 0) throw SheetEx(SheetError.div0);
      r = p / q;
    case '^':
      r = math.pow(p, q).toDouble();
    default:
      throw SheetEx(SheetError.formula);
  }
  if (r.isNaN || r.isInfinite) throw SheetEx(SheetError.number);
  return r;
}

Iterable<Object?> _cells(RangeVal r, EvalHost h) sync* {
  final mr = math.min(r.r2, h.maxRow(r.sheet));
  final mc = math.min(r.c2, h.maxCol(r.sheet));
  for (var row = r.r1; row <= mr; row++) {
    for (var col = r.c1; col <= mc; col++) {
      yield h.valueAt(r.sheet, col, row);
    }
  }
}

/// Zahlen aus Argumenten (Bereiche: nur Zahlenzellen; Einzelwerte: umgewandelt).
List<double> _numbers(List<Object?> vals, EvalCtx x) {
  final out = <double>[];
  for (final v in vals) {
    if (v is RangeVal) {
      for (final c in _cells(v, x.host)) {
        if (c is SheetError) throw SheetEx(c);
        if (c is double) out.add(c);
      }
    } else if (v == null) {
      continue;
    } else {
      out.add(_num(v));
    }
  }
  return out;
}

bool Function(Object?) _criteria(Object? c) {
  if (c is String) {
    var op = '=';
    var rest = c;
    for (final o in const ['<>', '<=', '>=', '=', '<', '>']) {
      if (c.startsWith(o)) {
        op = o;
        rest = c.substring(o.length);
        break;
      }
    }
    final nrest = parseNumber(rest);
    bool test(int cmp) => switch (op) {
      '=' => cmp == 0,
      '<>' => cmp != 0,
      '<' => cmp < 0,
      '>' => cmp > 0,
      '<=' => cmp <= 0,
      _ => cmp >= 0,
    };
    if (nrest != null) {
      return (v) {
        if (v is double) return test(v.compareTo(nrest));
        return op == '<>';
      };
    }
    final re = RegExp(
      '^${RegExp.escape(rest).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$',
      caseSensitive: false,
    );
    return (v) {
      final s = v is String ? v : (v == null ? '' : null);
      if (op == '=') return s != null && re.hasMatch(s);
      if (op == '<>') return s == null || !re.hasMatch(s);
      if (s == null) return false;
      return test(s.toLowerCase().compareTo(rest.toLowerCase()));
    };
  }
  if (c is double) return (v) => v is double && v == c;
  if (c is bool) return (v) => v is bool && v == c;
  return (v) => v == null;
}

String _textFormat(double v, String f) {
  final lower = f.toLowerCase();
  if (RegExp(r'jj|yy|tt|dd').hasMatch(lower)) {
    if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
    final d = serialToDate(v);
    String two(int n) => n.toString().padLeft(2, '0');
    return f.replaceAllMapped(
      RegExp(r'jjjj|yyyy|jj|yy|mm|tt|dd|t|d|m', caseSensitive: false),
      (m) {
        switch (m.group(0)!.toLowerCase()) {
          case 'jjjj' || 'yyyy':
            return d.year.toString().padLeft(4, '0');
          case 'jj' || 'yy':
            return two(d.year % 100);
          case 'mm':
            return two(d.month);
          case 'tt' || 'dd':
            return two(d.day);
          case 't' || 'd':
            return '${d.day}';
          default:
            return '${d.month}';
        }
      },
    );
  }
  final firstDigit = f.indexOf(RegExp(r'[0#]'));
  if (firstDigit < 0) return f;
  var lastDigit = firstDigit;
  for (var i = firstDigit; i < f.length; i++) {
    if ('0#.,%'.contains(f[i])) lastDigit = i;
  }
  final prefix = f.substring(0, firstDigit);
  final suffix = f.substring(lastDigit + 1);
  final core = f.substring(firstDigit, lastDigit + 1);
  final percent = core.contains('%');
  final comma = core.indexOf(',');
  final dec = comma < 0 ? 0 : core.substring(comma + 1).replaceAll('%', '').length;
  final intPart = comma < 0 ? core : core.substring(0, comma);
  final thousands = intPart.contains('.');
  final out = formatFixed(percent ? v * 100 : v, dec, thousands: thousands);
  return '$prefix$out${percent ? '%' : ''}$suffix';
}

bool _truthy(Object? v) {
  if (v is bool) return v;
  if (v is double) return v != 0;
  if (v is String) {
    final u = v.toUpperCase();
    return u == 'WAHR' || u == 'TRUE';
  }
  return false;
}

int _days360(DateTime a, DateTime b, bool euro) {
  var d1 = a.day, d2 = b.day;
  bool lastFeb(DateTime d) => d.month == 2 && d.day == DateTime.utc(d.year, 3, 0).day;
  if (euro) {
    if (d1 == 31) d1 = 30;
    if (d2 == 31) d2 = 30;
  } else {
    if (lastFeb(a)) {
      if (lastFeb(b)) d2 = 30;
      d1 = 30;
    }
    if (d2 == 31 && d1 >= 30) d2 = 30;
    if (d1 == 31) d1 = 30;
  }
  return (b.year - a.year) * 360 + (b.month - a.month) * 30 + (d2 - d1);
}


/// Verteilungsfunktion der Standardnormalverteilung (Genauigkeit ca. 1e-16).
double _normCdf(double x) {
  final xa = x.abs();
  double c;
  if (xa > 37) {
    c = 0;
  } else {
    final e = math.exp(-xa * xa / 2);
    if (xa < 7.07106781186547) {
      var b = 0.0352624965998911 * xa + 0.700383064443688;
      b = b * xa + 6.37396220353165;
      b = b * xa + 33.912866078383;
      b = b * xa + 112.079291497871;
      b = b * xa + 221.213596169931;
      b = b * xa + 220.206867912376;
      c = e * b;
      b = 0.0883883476483184 * xa + 1.75566716318264;
      b = b * xa + 16.064177579207;
      b = b * xa + 86.7807322029461;
      b = b * xa + 296.564248779674;
      b = b * xa + 637.333633378831;
      b = b * xa + 793.826512519948;
      b = b * xa + 440.413735824752;
      c = c / b;
    } else {
      var b = xa + 0.65;
      b = xa + 4 / b;
      b = xa + 3 / b;
      b = xa + 2 / b;
      b = xa + 1 / b;
      c = e / b / 2.506628274631;
    }
  }
  return x > 0 ? 1 - c : c;
}

/// Umkehrfunktion der Standardnormalverteilung (p zwischen 0 und 1, ausschließlich).
double _normInv(double p) {
  const a = [-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02, 1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00];
  const b = [-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02, 6.680131188771972e+01, -1.328068155288572e+01];
  const c = [-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00, -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00];
  const d = [7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00];
  const pl = 0.02425;
  double x;
  if (p < pl) {
    final q = math.sqrt(-2 * math.log(p));
    x = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  } else if (p > 1 - pl) {
    final q = math.sqrt(-2 * math.log(1 - p));
    x = -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  } else {
    final q = p - 0.5;
    final r = q * q;
    x = (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q /
        (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
  }
  // Ein Halley-Schritt bringt die Genauigkeit auf Rechnerniveau.
  final e = _normCdf(x) - p;
  final u = e * math.sqrt(2 * math.pi) * math.exp(x * x / 2);
  return x - u / (1 + x * u / 2);
}

double _erf(double x) => 2 * _normCdf(x * math.sqrt2) - 1;

/// Datenbankfunktionen: Werte der Feldspalte aller Datensätze, die das Kriterium erfüllen.
/// [field] null = ganze Datensätze zählen (nur DCOUNT/DCOUNTA).
List<Object?> _dbMatches(RangeVal db, Object? field, RangeVal crit, EvalCtx x) {
  final h = x.host;
  final last = math.min(db.r2, h.maxRow(db.sheet));
  final cols = db.c2 - db.c1 + 1;
  String head(int c) => _str(h.valueAt(db.sheet, db.c1 + c, db.r1)).trim().toLowerCase();
  int fc = -1;
  if (field != null) {
    if (field is String) {
      final t = field.trim().toLowerCase();
      for (var c = 0; c < cols; c++) {
        if (head(c) == t) {
          fc = c;
          break;
        }
      }
    } else if (field is double) {
      final i = field.truncate();
      if (i >= 1 && i <= cols) fc = i - 1;
    }
    if (fc < 0) throw SheetEx(SheetError.value);
  }
  // Kriterien: je Zeile UND über die Spalten, Zeilen ODER-verknüpft.
  final rows = <List<(int, bool Function(Object?))>>[];
  final cLast = math.min(crit.r2, h.maxRow(crit.sheet));
  for (var r = crit.r1 + 1; r <= cLast; r++) {
    final conds = <(int, bool Function(Object?))>[];
    var impossible = false;
    for (var c = crit.c1; c <= crit.c2; c++) {
      final hv = h.valueAt(crit.sheet, c, crit.r1);
      final cv = h.valueAt(crit.sheet, c, r);
      if (cv == null || (cv is String && cv.isEmpty)) continue;
      if (hv == null) continue;
      final name = _str(hv).trim().toLowerCase();
      var di = -1;
      for (var k = 0; k < cols; k++) {
        if (head(k) == name) {
          di = k;
          break;
        }
      }
      if (di < 0) {
        impossible = true;
        break;
      }
      var cr = cv;
      if (cv is String && !RegExp(r'^(<>|<=|>=|=|<|>)').hasMatch(cv)) cr = '$cv*';
      conds.add((di, _criteria(cr)));
    }
    if (impossible) continue;
    rows.add(conds);
  }
  final out = <Object?>[];
  for (var r = db.r1 + 1; r <= last; r++) {
    var ok = rows.isEmpty;
    for (final conds in rows) {
      var all = true;
      for (final (di, test) in conds) {
        if (!test(h.valueAt(db.sheet, db.c1 + di, r))) {
          all = false;
          break;
        }
      }
      if (all) {
        ok = true;
        break;
      }
    }
    if (!ok) continue;
    out.add(fc < 0 ? 1.0 : h.valueAt(db.sheet, db.c1 + fc, r));
  }
  return out;
}

Object? _call(CallNode n, EvalCtx x) {
  final args = n.args;
  void need(int lo, [int? hi]) {
    if (args.length < lo || (hi != null && args.length > hi)) {
      throw SheetEx(SheetError.value);
    }
  }

  Object? av(int i) => i < args.length ? evalNode(args[i], x) : null;
  Object? sv(int i) => _scalar(av(i), x);
  double nv(int i) => _num(sv(i));
  bool has(int i) => i < args.length && args[i] is! EmptyNode;
  List<Object?> all() => [for (final a in args) evalNode(a, x)];
  RangeVal rv(int i) {
    final v = av(i);
    if (v is RangeVal) return v;
    throw SheetEx(SheetError.value);
  }

  double ok(double r) {
    if (r.isNaN || r.isInfinite) throw SheetEx(SheetError.number);
    return r;
  }

  switch (n.name) {
    case 'SUM':
      need(1);
      return _numbers(all(), x).fold<double>(0, (a, b) => a + b);
    case 'AVERAGE':
      need(1);
      final l = _numbers(all(), x);
      if (l.isEmpty) throw SheetEx(SheetError.div0);
      return l.fold<double>(0, (a, b) => a + b) / l.length;
    case 'MIN':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : l.reduce(math.min);
    case 'MAX':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : l.reduce(math.max);
    case 'PRODUCT':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : ok(l.fold<double>(1, (a, b) => a * b));
    case 'SUMSQ':
      need(1);
      return _numbers(all(), x).fold<double>(0, (a, b) => a + b * b);
    case 'GEOMEAN' || 'HARMEAN':
      need(1);
      final l = _numbers(all(), x);
      if (l.isEmpty || l.any((e) => e <= 0)) throw SheetEx(SheetError.number);
      if (n.name == 'HARMEAN') return l.length / l.fold<double>(0, (a, b) => a + 1 / b);
      return ok(math.exp(l.fold<double>(0, (a, b) => a + math.log(b)) / l.length));
    case 'AVEDEV' || 'DEVSQ':
      need(1);
      final l = _numbers(all(), x);
      if (l.isEmpty) throw SheetEx(SheetError.number);
      final mean = l.reduce((a, b) => a + b) / l.length;
      if (n.name == 'DEVSQ') return l.fold<double>(0, (a, b) => a + (b - mean) * (b - mean));
      return l.fold<double>(0, (a, b) => a + (b - mean).abs()) / l.length;
    case 'CORREL' || 'SLOPE' || 'INTERCEPT' || 'FORECAST':
      final f = n.name == 'FORECAST';
      need(f ? 3 : 2, f ? 3 : 2);
      final ys = _cells(rv(f ? 1 : 0), x.host).toList();
      final xs = _cells(rv(f ? 2 : 1), x.host).toList();
      if (ys.length != xs.length) throw SheetEx(SheetError.na);
      final px = <double>[];
      final py = <double>[];
      for (var i = 0; i < ys.length; i++) {
        final a = xs[i];
        final b = ys[i];
        if (a is double && b is double) {
          px.add(a);
          py.add(b);
        }
      }
      if (px.length < 2) throw SheetEx(SheetError.div0);
      final mx = px.reduce((a, b) => a + b) / px.length;
      final my = py.reduce((a, b) => a + b) / py.length;
      var sxy = 0.0, sxx = 0.0, syy = 0.0;
      for (var i = 0; i < px.length; i++) {
        sxy += (px[i] - mx) * (py[i] - my);
        sxx += (px[i] - mx) * (px[i] - mx);
        syy += (py[i] - my) * (py[i] - my);
      }
      if (sxx == 0 || (n.name == 'CORREL' && syy == 0)) throw SheetEx(SheetError.div0);
      final slope = sxy / sxx;
      return switch (n.name) {
        'CORREL' => sxy / math.sqrt(sxx * syy),
        'SLOPE' => slope,
        'INTERCEPT' => my - slope * mx,
        _ => my - slope * mx + slope * nv(0),
      };
    case 'QUARTILE':
      need(2, 2);
      final qn = _numbers([av(0)], x)..sort();
      final q = nv(1).truncate();
      if (qn.isEmpty || q < 0 || q > 4) throw SheetEx(SheetError.number);
      final qpos = q / 4 * (qn.length - 1);
      final qlo = qpos.floor();
      final qhi = qpos.ceil();
      return qn[qlo] + (qn[qhi] - qn[qlo]) * (qpos - qlo);
    case 'RSQ' || 'STEYX' || 'COVAR' || 'COVARIANCE.S':
      need(2, 2);
      final ys = _cells(rv(0), x.host).toList();
      final xs = _cells(rv(1), x.host).toList();
      if (ys.length != xs.length) throw SheetEx(SheetError.na);
      final px = <double>[];
      final py = <double>[];
      for (var i = 0; i < ys.length; i++) {
        final a = xs[i];
        final b = ys[i];
        if (a is double && b is double) {
          px.add(a);
          py.add(b);
        }
      }
      if (px.length < 2) throw SheetEx(SheetError.div0);
      final mx = px.reduce((a, b) => a + b) / px.length;
      final my = py.reduce((a, b) => a + b) / py.length;
      var sxy = 0.0, sxx = 0.0, syy = 0.0;
      for (var i = 0; i < px.length; i++) {
        sxy += (px[i] - mx) * (py[i] - my);
        sxx += (px[i] - mx) * (px[i] - mx);
        syy += (py[i] - my) * (py[i] - my);
      }
      if (n.name == 'COVAR') return sxy / px.length;
      if (n.name == 'COVARIANCE.S') return sxy / (px.length - 1);
      if (sxx == 0) throw SheetEx(SheetError.div0);
      if (n.name == 'RSQ') {
        if (syy == 0) throw SheetEx(SheetError.div0);
        return sxy * sxy / (sxx * syy);
      }
      if (px.length < 3) throw SheetEx(SheetError.div0);
      return math.sqrt(math.max(0.0, (syy - sxy * sxy / sxx) / (px.length - 2)));
    case 'SKEW' || 'KURT':
      need(1);
      final l = _numbers(all(), x);
      final cnt = l.length;
      final isSkew = n.name == 'SKEW';
      if (cnt < (isSkew ? 3 : 4)) throw SheetEx(SheetError.div0);
      final mean = l.reduce((a, b) => a + b) / cnt;
      final sd = math.sqrt(l.fold<double>(0, (a, b) => a + (b - mean) * (b - mean)) / (cnt - 1));
      if (sd == 0) throw SheetEx(SheetError.div0);
      if (isSkew) {
        final sum = l.fold<double>(0, (a, b) => a + math.pow((b - mean) / sd, 3));
        return cnt / ((cnt - 1) * (cnt - 2)) * sum;
      }
      final sum4 = l.fold<double>(0, (a, b) => a + math.pow((b - mean) / sd, 4));
      return cnt * (cnt + 1) / ((cnt - 1) * (cnt - 2) * (cnt - 3)) * sum4 -
          3.0 * (cnt - 1) * (cnt - 1) / ((cnt - 2) * (cnt - 3));
    case 'BITAND' || 'BITOR' || 'BITXOR':
      need(2, 2);
      final b1 = nv(0), b2 = nv(1);
      if (b1 < 0 || b2 < 0 || b1 != b1.truncate() || b2 != b2.truncate() || b1 > 281474976710655 || b2 > 281474976710655) {
        throw SheetEx(SheetError.number);
      }
      final i1 = b1.toInt(), i2 = b2.toInt();
      return ok((switch (n.name) {
        'BITAND' => i1 & i2,
        'BITOR' => i1 | i2,
        _ => i1 ^ i2,
      }).toDouble());
    case 'BITLSHIFT' || 'BITRSHIFT':
      need(2, 2);
      final bv = nv(0);
      final sh = nv(1).truncate();
      if (bv < 0 || bv != bv.truncate() || bv > 281474976710655 || sh.abs() > 53) throw SheetEx(SheetError.number);
      final left = n.name == 'BITLSHIFT' ? sh >= 0 : sh < 0;
      final amt = sh.abs();
      final res = left ? bv.toInt() << amt : bv.toInt() >> amt;
      if (res > 281474976710655) throw SheetEx(SheetError.number);
      return ok(res.toDouble());
    case 'DELTA':
      need(1, 2);
      return nv(0) == (n.args.length > 1 ? nv(1) : 0.0) ? 1.0 : 0.0;
    case 'GESTEP':
      need(1, 2);
      return nv(0) >= (n.args.length > 1 ? nv(1) : 0.0) ? 1.0 : 0.0;
    case 'SUMX2MY2' || 'SUMX2PY2' || 'SUMXMY2':
      need(2, 2);
      final ca = _cells(rv(0), x.host).toList();
      final cb = _cells(rv(1), x.host).toList();
      if (ca.length != cb.length) throw SheetEx(SheetError.na);
      var acc = 0.0;
      for (var i = 0; i < ca.length; i++) {
        final a = ca[i], b = cb[i];
        if (a is double && b is double) {
          acc += switch (n.name) {
            'SUMX2MY2' => a * a - b * b,
            'SUMX2PY2' => a * a + b * b,
            _ => (a - b) * (a - b),
          };
        }
      }
      return ok(acc);
    case 'PEARSON':
      need(2, 2);
      final pa = _cells(rv(0), x.host).toList();
      final pb = _cells(rv(1), x.host).toList();
      if (pa.length != pb.length) throw SheetEx(SheetError.na);
      final qa = <double>[], qb = <double>[];
      for (var i = 0; i < pa.length; i++) {
        final a = pa[i], b = pb[i];
        if (a is double && b is double) {
          qa.add(a);
          qb.add(b);
        }
      }
      if (qa.length < 2) throw SheetEx(SheetError.div0);
      final ma = qa.reduce((a, b) => a + b) / qa.length;
      final mb = qb.reduce((a, b) => a + b) / qb.length;
      var sab = 0.0, saa = 0.0, sbb = 0.0;
      for (var i = 0; i < qa.length; i++) {
        sab += (qa[i] - ma) * (qb[i] - mb);
        saa += (qa[i] - ma) * (qa[i] - ma);
        sbb += (qb[i] - mb) * (qb[i] - mb);
      }
      if (saa == 0 || sbb == 0) throw SheetEx(SheetError.div0);
      return sab / math.sqrt(saa * sbb);
    case 'MULTINOMIAL':
      need(1);
      final ml = _numbers(all(), x);
      if (ml.any((v) => v < 0)) throw SheetEx(SheetError.number);
      final ti = ml.map((v) => v.truncate()).toList();
      final total = ti.fold<int>(0, (a, b) => a + b);
      if (total > 170) throw SheetEx(SheetError.number);
      // (Summe)! / Produkt(ai!) als Produkt von Binomialkoeffizienten
      var mres = 1.0;
      var acc2 = 0;
      for (final t in ti) {
        acc2 += t;
        var bin = 1.0;
        for (var i = 1; i <= t; i++) {
          bin = bin * (acc2 - t + i) / i;
        }
        mres *= bin;
      }
      return ok(mres.roundToDouble());
    case 'COMBINA':
      need(2, 2);
      final cn = nv(0).truncate();
      final ck = nv(1).truncate();
      if (cn < 0 || ck < 0) throw SheetEx(SheetError.number);
      if (cn == 0) return ok(ck == 0 ? 1.0 : 0.0);
      var cr = 1.0;
      final top = cn + ck - 1;
      for (var i = 0; i < ck; i++) {
        cr = cr * (top - i) / (i + 1);
      }
      return ok(cr.roundToDouble());
    case 'STANDARDIZE':
      need(3, 3);
      final sd0 = nv(2);
      if (sd0 <= 0) throw SheetEx(SheetError.number);
      return (nv(0) - nv(1)) / sd0;
    case 'FISHER':
      need(1, 1);
      final fx = nv(0);
      if (fx <= -1 || fx >= 1) throw SheetEx(SheetError.number);
      return 0.5 * math.log((1 + fx) / (1 - fx));
    case 'FISHERINV':
      need(1, 1);
      final fy = nv(0);
      final e2 = math.exp(2 * fy);
      return fy > 20 ? 1.0 : (fy < -20 ? -1.0 : (e2 - 1) / (e2 + 1));
    case 'ATAN2':
      need(2, 2);
      final ax = nv(0), ay = nv(1);
      if (ax == 0 && ay == 0) throw SheetEx(SheetError.div0);
      return math.atan2(ay, ax);
    case 'SINH' || 'COSH' || 'TANH':
      need(1, 1);
      final h = nv(0);
      final ep = math.exp(h), en = math.exp(-h);
      return ok(switch (n.name) {
        'SINH' => (ep - en) / 2,
        'COSH' => (ep + en) / 2,
        _ => h > 20 ? 1.0 : (h < -20 ? -1.0 : (ep - en) / (ep + en)),
      });
    case 'FACTDOUBLE':
      need(1, 1);
      final fd = nv(0).truncate();
      if (fd < 0 || fd > 300) throw SheetEx(SheetError.number);
      var fr = 1.0;
      for (var i = fd; i > 1; i -= 2) {
        fr *= i;
      }
      return ok(fr);
    case 'ROMAN':
      need(1, 2);
      var rn = nv(0).truncate();
      if (rn < 0 || rn > 3999) throw SheetEx(SheetError.value);
      const rv_ = [
        (1000, 'M'), (900, 'CM'), (500, 'D'), (400, 'CD'), (100, 'C'), (90, 'XC'),
        (50, 'L'), (40, 'XL'), (10, 'X'), (9, 'IX'), (5, 'V'), (4, 'IV'), (1, 'I'),
      ];
      final rb = StringBuffer();
      for (final e in rv_) {
        while (rn >= e.$1) {
          rb.write(e.$2);
          rn -= e.$1;
        }
      }
      return rb.toString();
    case 'ARABIC':
      need(1, 1);
      var at = _str(sv(0)).trim().toUpperCase();
      var neg = false;
      if (at.startsWith('-')) {
        neg = true;
        at = at.substring(1);
      }
      const rmap = {'I': 1, 'V': 5, 'X': 10, 'L': 50, 'C': 100, 'D': 500, 'M': 1000};
      var total = 0;
      for (var i = 0; i < at.length; i++) {
        final cur = rmap[at[i]];
        if (cur == null) throw SheetEx(SheetError.value);
        final nxt = i + 1 < at.length ? rmap[at[i + 1]] : null;
        if (nxt == null && i + 1 < at.length) throw SheetEx(SheetError.value);
        total += nxt != null && nxt > cur ? -cur : cur;
      }
      return neg ? -total.toDouble() : total.toDouble();
    case 'BASE':
      need(2, 3);
      final bn = nv(0).truncate();
      final radix = nv(1).truncate();
      if (bn < 0 || radix < 2 || radix > 36 || bn > 9007199254740991) throw SheetEx(SheetError.number);
      final minLen = has(2) ? nv(2).truncate() : 0;
      return bn.toRadixString(radix).toUpperCase().padLeft(minLen.clamp(0, 255), '0');
    case 'DECIMAL':
      need(2, 2);
      final radix = nv(1).truncate();
      if (radix < 2 || radix > 36) throw SheetEx(SheetError.number);
      final dt = _str(sv(0)).trim();
      final dv = dt.isEmpty ? null : int.tryParse(dt, radix: radix);
      if (dv == null) throw SheetEx(SheetError.number);
      return dv.toDouble();
    case 'BIN2DEC' || 'HEX2DEC':
      need(1, 1);
      final isBin = n.name == 'BIN2DEC';
      final bt = _str(sv(0)).trim();
      final maxLen = isBin ? 10 : 10;
      if (bt.isEmpty || bt.length > maxLen) throw SheetEx(SheetError.number);
      var bv = int.tryParse(bt, radix: isBin ? 2 : 16);
      if (bv == null) throw SheetEx(SheetError.number);
      final bits = isBin ? 10 : 40;
      if (bt.length == 10 && bv >= (1 << (bits - 1))) bv -= 1 << bits;
      return bv.toDouble();
    case 'DEC2BIN' || 'DEC2HEX':
      need(1, 2);
      final isBin = n.name == 'DEC2BIN';
      var dn = nv(0).truncate();
      final lim = isBin ? 512 : 549755813888;
      if (dn < -lim || dn > lim - 1) throw SheetEx(SheetError.number);
      final places = has(1) ? nv(1).truncate() : 0;
      if (dn < 0) {
        return (dn + (isBin ? 1024 : 1099511627776)).toRadixString(isBin ? 2 : 16).toUpperCase();
      }
      final txt = dn.toRadixString(isBin ? 2 : 16).toUpperCase();
      if (places < 0 || places > 10 || (has(1) && txt.length > places)) throw SheetEx(SheetError.number);
      return txt.padLeft(places, '0');
    case 'FIXED':
      need(1, 3);
      final fv = nv(0);
      final dec = has(1) ? nv(1).truncate() : 2;
      final noCommas = has(2) && _truthy(sv(2));
      if (dec >= 0) return formatFixed(fv, dec.clamp(0, 15), thousands: !noCommas);
      return formatFixed(roundTo(fv, dec), 0, thousands: !noCommas);
    case 'UNICODE':
      need(1, 1);
      final ut = _str(sv(0));
      if (ut.isEmpty) throw SheetEx(SheetError.value);
      return ut.runes.first.toDouble();
    case 'UNICHAR':
      need(1, 1);
      final uc = nv(0).truncate();
      if (uc < 1 || uc > 0x10FFFF || (uc >= 0xD800 && uc <= 0xDFFF)) throw SheetEx(SheetError.value);
      return String.fromCharCode(uc);
    case 'DAYS360':
      need(2, 3);
      var d360a = nv(0), d360b = nv(1);
      if (d360a < 0 || d360b < 0 || d360a > 2958465 || d360b > 2958465) throw SheetEx(SheetError.number);
      final euro = has(2) && _truthy(sv(2));
      var swap = 1;
      if (d360a > d360b) {
        final t = d360a;
        d360a = d360b;
        d360b = t;
        swap = -1;
      }
      return (_days360(serialToDate(d360a), serialToDate(d360b), euro) * swap).toDouble();
    case 'YEARFRAC':
      need(2, 3);
      var ya = nv(0), yb = nv(1);
      if (ya < 0 || yb < 0 || ya > 2958465 || yb > 2958465) throw SheetEx(SheetError.number);
      final basis = has(2) ? nv(2).truncate() : 0;
      if (basis < 0 || basis > 4) throw SheetEx(SheetError.number);
      if (ya > yb) {
        final t = ya;
        ya = yb;
        yb = t;
      }
      ya = ya.floorToDouble();
      yb = yb.floorToDouble();
      final da = serialToDate(ya), db = serialToDate(yb);
      switch (basis) {
        case 0:
          return _days360(da, db, false) / 360;
        case 4:
          return _days360(da, db, true) / 360;
        case 2:
          return (yb - ya) / 360;
        case 3:
          return (yb - ya) / 365;
        default:
          bool leap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
          double den;
          if (da.year == db.year) {
            den = leap(da.year) ? 366 : 365;
          } else if (db.year == da.year + 1 &&
              (db.month < da.month || (db.month == da.month && db.day <= da.day))) {
            final feb1 = leap(da.year) && !da.isAfter(DateTime.utc(da.year, 2, 29));
            final feb2 = leap(db.year) && !db.isBefore(DateTime.utc(db.year, 2, 29));
            den = feb1 || feb2 ? 366 : 365;
          } else {
            var sum = 0;
            for (var y = da.year; y <= db.year; y++) {
              sum += leap(y) ? 366 : 365;
            }
            den = sum / (db.year - da.year + 1);
          }
          return (yb - ya) / den;
      }
    case 'TIMEVALUE':
      need(1, 1);
      final tm = RegExp(r'^\s*(\d{1,2}):(\d{2})(?::(\d{2}))?\s*$').firstMatch(_str(sv(0)));
      if (tm == null) throw SheetEx(SheetError.value);
      final th = int.parse(tm[1]!), tmi = int.parse(tm[2]!), ts = int.parse(tm[3] ?? '0');
      if (th > 23 || tmi > 59 || ts > 59) throw SheetEx(SheetError.value);
      return (th * 3600 + tmi * 60 + ts) / 86400;
    case 'EFFECT' || 'NOMINAL':
      need(2, 2);
      final er = nv(0);
      final np = nv(1).truncate();
      if (er <= 0 || np < 1) throw SheetEx(SheetError.number);
      if (n.name == 'EFFECT') return ok(math.pow(1 + er / np, np).toDouble() - 1.0);
      return ok(np * (math.pow(1 + er, 1.0 / np).toDouble() - 1.0));
    case 'ACOSH' || 'ASINH' || 'ATANH':
      need(1, 1);
      final hx = nv(0);
      switch (n.name) {
        case 'ACOSH':
          if (hx < 1) throw SheetEx(SheetError.number);
          return ok(math.log(hx + math.sqrt(hx * hx - 1)));
        case 'ASINH':
          return ok(hx == 0 ? 0.0 : (hx < 0 ? -1 : 1) * math.log(hx.abs() + math.sqrt(hx * hx + 1)));
        default:
          if (hx <= -1 || hx >= 1) throw SheetEx(SheetError.number);
          return ok(0.5 * math.log((1 + hx) / (1 - hx)));
      }
    case 'COT' || 'CSC' || 'SEC':
      need(1, 1);
      final ta = nv(0);
      final den = n.name == 'SEC' ? math.cos(ta) : (n.name == 'CSC' ? math.sin(ta) : math.tan(ta));
      if (den == 0) throw SheetEx(SheetError.div0);
      return ok(1 / den);
    case 'NORM.DIST':
      need(4, 4);
      final nmu = nv(1), nsd = nv(2);
      if (nsd <= 0) throw SheetEx(SheetError.number);
      final nz = (nv(0) - nmu) / nsd;
      if (_truthy(sv(3))) return _normCdf(nz);
      return math.exp(-nz * nz / 2) / (nsd * math.sqrt(2 * math.pi));
    case 'NORM.S.DIST':
      need(1, 2);
      final nsz = nv(0);
      if (has(1) && !_truthy(sv(1))) return math.exp(-nsz * nsz / 2) / math.sqrt(2 * math.pi);
      return _normCdf(nsz);
    case 'NORM.INV':
      need(3, 3);
      final ip = nv(0), imu = nv(1), isd = nv(2);
      if (ip <= 0 || ip >= 1 || isd <= 0) throw SheetEx(SheetError.number);
      return ok(imu + isd * _normInv(ip));
    case 'NORM.S.INV':
      need(1, 1);
      final sp = nv(0);
      if (sp <= 0 || sp >= 1) throw SheetEx(SheetError.number);
      return ok(_normInv(sp));
    case 'PHI':
      need(1, 1);
      final phx = nv(0);
      return math.exp(-phx * phx / 2) / math.sqrt(2 * math.pi);
    case 'GAUSS':
      need(1, 1);
      return _normCdf(nv(0)) - 0.5;
    case 'COTH' || 'CSCH' || 'SECH':
      need(1, 1);
      final hy = nv(0);
      final hep = math.exp(hy), hen = math.exp(-hy);
      final hs = (hep - hen) / 2, hc = (hep + hen) / 2;
      final hden = n.name == 'SECH' ? hc : (n.name == 'CSCH' ? hs : (hy.abs() > 20 ? (hy > 0 ? 1.0 : -1.0) : hs / hc));
      if (n.name == 'COTH') {
        if (hy == 0) throw SheetEx(SheetError.div0);
        return ok(1 / hden);
      }
      if (hden == 0) throw SheetEx(SheetError.div0);
      return ok(1 / hden);
    case 'ACOT':
      need(1, 1);
      return math.pi / 2 - math.atan(nv(0));
    case 'ACOTH':
      need(1, 1);
      final ah = nv(0);
      if (ah.abs() <= 1) throw SheetEx(SheetError.number);
      return ok(0.5 * math.log((ah + 1) / (ah - 1)));
    case 'TRIMMEAN':
      need(2, 2);
      final tl = _numbers([av(0)], x)..sort();
      final tp = nv(1);
      if (tl.isEmpty || tp < 0 || tp >= 1) throw SheetEx(SheetError.number);
      final tk = (tl.length * tp / 2).floor();
      final rest = tl.sublist(tk, tl.length - tk);
      return rest.reduce((a, b) => a + b) / rest.length;
    case 'SKEW.P':
      need(1);
      final sl = _numbers(all(), x);
      if (sl.isEmpty) throw SheetEx(SheetError.div0);
      final sm = sl.reduce((a, b) => a + b) / sl.length;
      final ssd = math.sqrt(sl.fold<double>(0, (a, b) => a + (b - sm) * (b - sm)) / sl.length);
      if (ssd == 0) throw SheetEx(SheetError.div0);
      return sl.fold<double>(0, (a, b) => a + math.pow((b - sm) / ssd, 3)) / sl.length;
    case 'ERF':
      need(1, 2);
      final elo = nv(0);
      if (has(1)) return _erf(nv(1)) - _erf(elo);
      return _erf(elo);
    case 'ERFC':
      need(1, 1);
      return 2 * _normCdf(-nv(0) * math.sqrt2);
    case 'OCT2DEC':
      need(1, 1);
      final ot = _str(sv(0)).trim();
      var ov = int.tryParse(ot, radix: 8);
      if (ot.isEmpty || ot.length > 10 || ov == null) throw SheetEx(SheetError.number);
      if (ot.length == 10 && ov >= (1 << 29)) ov -= 1 << 30;
      return ov.toDouble();
    case 'DEC2OCT' || 'BIN2HEX' || 'BIN2OCT' || 'HEX2BIN' || 'HEX2OCT' || 'OCT2BIN' || 'OCT2HEX':
      need(1, 2);
      final bc = switch (n.name) {
        'DEC2OCT' => (10, 8),
        'BIN2HEX' => (2, 16),
        'BIN2OCT' => (2, 8),
        'HEX2BIN' => (16, 2),
        'HEX2OCT' => (16, 8),
        'OCT2BIN' => (8, 2),
        _ => (8, 16),
      };
      int bval;
      if (bc.$1 == 10) {
        bval = nv(0).truncate();
        if (bval < -(1 << 29) || bval > (1 << 29) - 1) throw SheetEx(SheetError.number);
      } else {
        final bt = _str(sv(0)).trim();
        final parsed = int.tryParse(bt, radix: bc.$1);
        if (bt.isEmpty || bt.length > 10 || parsed == null) throw SheetEx(SheetError.number);
        final inBits = bc.$1 == 2 ? 10 : (bc.$1 == 8 ? 30 : 40);
        bval = parsed;
        if (bt.length == 10 && bval >= (1 << (inBits - 1))) bval -= 1 << inBits;
      }
      final outBits = bc.$2 == 2 ? 10 : (bc.$2 == 8 ? 30 : 40);
      if (bval < -(1 << (outBits - 1)) || bval > (1 << (outBits - 1)) - 1) throw SheetEx(SheetError.number);
      if (bval < 0) return (bval + (1 << outBits)).toRadixString(bc.$2).toUpperCase();
      final btxt = bval.toRadixString(bc.$2).toUpperCase();
      final bpl = has(1) ? nv(1).truncate() : 0;
      if (bpl < 0 || bpl > 10 || (has(1) && btxt.length > bpl)) throw SheetEx(SheetError.number);
      return btxt.padLeft(bpl, '0');
    case 'RRI':
      need(3, 3);
      final rn = nv(0), rpv = nv(1), rfv = nv(2);
      if (rn <= 0 || rpv == 0 || rfv / rpv < 0) throw SheetEx(SheetError.number);
      return ok(math.pow(rfv / rpv, 1 / rn).toDouble() - 1);
    case 'PDURATION':
      need(3, 3);
      final pr = nv(0), ppv = nv(1), pfv = nv(2);
      if (pr <= 0 || ppv <= 0 || pfv <= 0) throw SheetEx(SheetError.number);
      return ok((math.log(pfv) - math.log(ppv)) / math.log(1 + pr));
    case 'ISPMT':
      need(4, 4);
      final ir = nv(0), iper = nv(1), inper = nv(2), ipv = nv(3);
      if (inper == 0) throw SheetEx(SheetError.div0);
      return ok(ipv * ir * (iper / inper - 1));
    case 'NUMBERVALUE':
      need(1, 3);
      final dtxt = has(1) ? _str(sv(1)) : '';
      final gtxt = has(2) ? _str(sv(2)) : '';
      final dsep = dtxt.isNotEmpty ? dtxt[0] : ',';
      final gsep = gtxt.isNotEmpty ? gtxt[0] : '.';
      if (dsep == gsep) throw SheetEx(SheetError.value);
      var nt = _str(sv(0)).replaceAll(RegExp(r'\s'), '');
      var pct = 0;
      while (nt.endsWith('%')) {
        pct++;
        nt = nt.substring(0, nt.length - 1);
      }
      if (nt.isEmpty) return 0.0;
      final dpos = nt.indexOf(dsep);
      if (dpos >= 0 && nt.indexOf(gsep, dpos) >= 0) throw SheetEx(SheetError.value);
      nt = nt.replaceAll(gsep, '').replaceAll(dsep, '.');
      var nres = double.tryParse(nt);
      if (nres == null) throw SheetEx(SheetError.value);
      for (var i = 0; i < pct; i++) {
        nres = nres! / 100;
      }
      return ok(nres!);
    case 'CUMIPMT' || 'CUMPRINC':
      need(6, 6);
      final cr = nv(0), cn = nv(1), cpv = nv(2);
      final cs = nv(3).truncate(), ce = nv(4).truncate(), ct = nv(5).truncate();
      if (cr <= 0 || cn <= 0 || cpv <= 0 || cs < 1 || ce < cs || ce > cn || (ct != 0 && ct != 1)) {
        throw SheetEx(SheetError.number);
      }
      // Nur Typ 0 (Zahlung am Periodenende); Typ 1 wird bewusst nicht geraten.
      if (ct != 0) throw SheetEx(SheetError.number);
      final g = math.pow(1 + cr, cn).toDouble();
      final cpmt = -(cr * cpv * g) / (g - 1);
      var bal = cpv;
      var sumInt = 0.0, sumPay = 0.0;
      for (var k = 1; k <= ce; k++) {
        final interest = -bal * cr;
        bal = bal - interest + cpmt;
        if (k >= cs) {
          sumInt += interest;
          sumPay += cpmt;
        }
      }
      return ok(n.name == 'CUMIPMT' ? sumInt : sumPay - sumInt);
    case 'FVSCHEDULE':
      need(2, 2);
      var fp = nv(0);
      for (final r in _numbers([av(1)], x)) {
        fp *= 1 + r;
      }
      return ok(fp);
    case 'NA':
      need(0, 0);
      throw SheetEx(SheetError.na);
    case 'ISERR':
      need(1, 1);
      try {
        final ev = sv(0);
        return ev is SheetError && ev != SheetError.na;
      } on SheetEx catch (e) {
        return e.err != SheetError.na;
      }
    case 'INDIRECT':
      need(1, 2);
      Node tn;
      try {
        tn = FormulaParser.parse(_str(sv(0)).trim());
      } catch (_) {
        throw SheetEx(SheetError.ref);
      }
      if (tn is! RefNode && tn is! RangeNode && tn is! NameNode) throw SheetEx(SheetError.ref);
      return evalNode(tn, x);
    case 'OFFSET':
      need(3, 5);
      var on = args[0];
      while (on is ParenNode || on is NameNode) {
        on = on is ParenNode ? on.e : (x.host.namedNode((on as NameNode).name) ?? const ErrNode(SheetError.name));
      }
      final RefNode oa;
      final RefNode ob;
      if (on is RefNode) {
        oa = ob = on;
      } else if (on is RangeNode) {
        oa = on.a;
        ob = on.b;
      } else {
        throw SheetEx(SheetError.value);
      }
      final osi = _sheetOf(oa, x);
      final oc = math.min(oa.col, ob.col) + nv(2).truncate();
      final orow = math.min(oa.row, ob.row) + nv(1).truncate();
      final oh = has(3) ? nv(3).truncate() : (oa.row - ob.row).abs() + 1;
      final ow = has(4) ? nv(4).truncate() : (oa.col - ob.col).abs() + 1;
      if (oc < 0 || orow < 0 || oh < 1 || ow < 1 || oc + ow > maxSheetCols || orow + oh > maxSheetRows) {
        throw SheetEx(SheetError.ref);
      }
      if (oh == 1 && ow == 1) return x.host.valueAt(osi, oc, orow);
      return RangeVal(osi, oc, orow, oc + ow - 1, orow + oh - 1);
    case 'ADDRESS':
      need(2, 5);
      final arow = nv(0).truncate();
      final acol = nv(1).truncate();
      final abs = has(2) ? nv(2).truncate() : 1;
      if (arow < 1 || acol < 1 || arow > maxSheetRows || acol > maxSheetCols || abs < 1 || abs > 4) {
        throw SheetEx(SheetError.value);
      }
      if (has(3) && !_truthy(sv(3))) throw SheetEx(SheetError.value);
      final cs = '${abs == 1 || abs == 3 ? r'$' : ''}${colNameOf(acol - 1)}';
      final rs = '${abs == 1 || abs == 2 ? r'$' : ''}$arow';
      if (!has(4)) return '$cs$rs';
      final sn = _str(sv(4));
      final plain = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(sn);
      return "${plain ? sn : "'${sn.replaceAll("'", "''")}'"}!$cs$rs";
    case 'LOOKUP':
      need(2, 3);
      final lv = sv(0);
      final vec = _cells(rv(1), x.host).toList();
      final res = has(2) ? _cells(rv(2), x.host).toList() : vec;
      var hit = -1;
      for (var i = 0; i < vec.length; i++) {
        final e = vec[i];
        if (e == null || (e is String) != (lv is String)) continue;
        if (_compare(e, lv) <= 0) hit = i;
      }
      if (hit < 0 || hit >= res.length) throw SheetEx(SheetError.na);
      return res[hit];
    case 'DOLLAR':
      need(1, 2);
      final dlv = nv(0);
      final dld = has(1) ? nv(1).truncate() : 2;
      return '${dld >= 0 ? formatFixed(dlv, dld.clamp(0, 15), thousands: true) : formatFixed(roundTo(dlv, dld), 0, thousands: true)} €';
    case 'REGEXTEST' || 'REGEXEXTRACT' || 'REGEXREPLACE':
      final isRep = n.name == 'REGEXREPLACE';
      need(2, isRep ? 5 : 4);
      final rtext = _str(sv(0));
      final rpat = _str(sv(1));
      final rci = switch (n.name) {
        'REGEXTEST' => has(2) && nv(2) == 1,
        'REGEXEXTRACT' => has(3) && nv(3) == 1,
        _ => has(4) && nv(4) == 1,
      };
      RegExp re;
      try {
        re = RegExp(rpat, caseSensitive: !rci, unicode: true);
      } catch (_) {
        throw SheetEx(SheetError.value);
      }
      if (n.name == 'REGEXTEST') return re.hasMatch(rtext);
      if (n.name == 'REGEXEXTRACT') {
        final mode = has(2) ? nv(2).truncate() : 0;
        if (mode != 0) throw SheetEx(SheetError.value);
        final mt = re.firstMatch(rtext);
        if (mt == null) throw SheetEx(SheetError.na);
        return mt.group(0) ?? '';
      }
      final rrep = has(2) ? _str(sv(2)) : '';
      final occ = has(3) ? nv(3).truncate() : 0;
      var idx = 0;
      return rtext.replaceAllMapped(re, (m) {
        idx++;
        if (occ != 0 && idx != occ) return m.group(0) ?? '';
        return rrep.replaceAllMapped(RegExp(r'\$(\d)'), (g) => m.group(int.parse(g.group(1)!)) ?? '');
      });
    case 'VALUETOTEXT':
      need(1, 2);
      final vt = sv(0);
      if (vt is String && has(1) && nv(1).truncate() == 1) return '"${vt.replaceAll('"', '""')}"';
      return _str(vt);
    case 'SHEET':
      need(0, 1);
      return (x.sheet + 1).toDouble();
    case 'TEXTSPLIT':
      need(2, 6);
      final tsText = _str(sv(0));
      List<String> tsDelims(int i) {
        if (!has(i)) return const [];
        final v = av(i);
        final l = v is RangeVal ? _cells(v, x.host).toList() : [v];
        final out = <String>[];
        for (final e in l) {
          if (e is SheetError) throw SheetEx(e);
          final t = _str(e);
          if (t.isNotEmpty) out.add(t);
        }
        out.sort((a, b) => b.length.compareTo(a.length));
        return out;
      }

      final cd = tsDelims(1), rd = tsDelims(2);
      if (cd.isEmpty && rd.isEmpty) throw SheetEx(SheetError.value);
      final ign = has(3) && _bool(sv(3));
      final ci = has(4) && nv(4).truncate() == 1;
      final padV = has(5) ? sv(5) : SheetError.na;
      List<String> cut(String t, List<String> ds) {
        if (ds.isEmpty) return [t];
        final hay = ci ? t.toLowerCase() : t;
        final dl = ci ? [for (final d in ds) d.toLowerCase()] : ds;
        final parts = <String>[];
        var st = 0, i = 0;
        while (i < t.length) {
          String? hit;
          for (final d in dl) {
            if (hay.startsWith(d, i)) {
              hit = d;
              break;
            }
          }
          if (hit != null) {
            parts.add(t.substring(st, i));
            i += hit.length;
            st = i;
          } else {
            i++;
          }
        }
        parts.add(t.substring(st));
        return ign ? [for (final p in parts) if (p.isNotEmpty) p] : parts;
      }

      final grid = <List<String>>[];
      for (final r in cut(tsText, rd)) {
        final cells = cut(r, cd);
        if (cells.isEmpty) continue;
        grid.add(cells);
      }
      if (grid.isEmpty) return '';
      final width = grid.fold<int>(0, (a, r) => math.max(a, r.length));
      if (grid.length == 1 && width == 1) return grid[0][0];
      return ArrayVal([
        for (final r in grid) [...r, for (var k = r.length; k < width; k++) padV],
      ]);
    case 'TEXTBEFORE' || 'TEXTAFTER':
      need(2, 3);
      final tt = _str(sv(0));
      final dl = _str(sv(1));
      final inst = has(2) ? nv(2).truncate() : 1;
      if (dl.isEmpty || inst == 0) throw SheetEx(SheetError.value);
      final idxs = <int>[];
      for (var i = tt.indexOf(dl); i >= 0; i = tt.indexOf(dl, i + dl.length)) {
        idxs.add(i);
      }
      final pick = inst > 0 ? inst - 1 : idxs.length + inst;
      if (pick < 0 || pick >= idxs.length) throw SheetEx(SheetError.na);
      return n.name == 'TEXTBEFORE' ? tt.substring(0, idxs[pick]) : tt.substring(idxs[pick] + dl.length);
    case 'EVEN' || 'ODD':
      need(1, 1);
      final v = nv(0);
      final a = v.abs().ceil();
      final isEven = n.name == 'EVEN';
      final r = isEven ? (a.isEven ? a : a + 1) : (a.isOdd ? a : a + 1);
      return v < 0 ? -r.toDouble() : r.toDouble();
    case 'COMBIN' || 'PERMUT':
      need(2, 2);
      final nn = nv(0).truncate();
      final kk = nv(1).truncate();
      if (nn < 0 || kk < 0 || kk > nn) throw SheetEx(SheetError.number);
      var r = 1.0;
      for (var i = 0; i < kk; i++) {
        r = r * (nn - i) / (n.name == 'COMBIN' ? i + 1 : 1);
      }
      return ok(r.roundToDouble());
    case 'LOG10':
      need(1, 1);
      final v = nv(0);
      if (v <= 0) throw SheetEx(SheetError.number);
      return math.log(v) / math.ln10;
    case 'SQRTPI':
      need(1, 1);
      final v = nv(0);
      if (v < 0) throw SheetEx(SheetError.number);
      return math.sqrt(v * math.pi);
    case 'ISLOGICAL':
      need(1, 1);
      return sv(0) is bool;
    case 'ISNONTEXT':
      need(1, 1);
      return sv(0) is! String;
    case 'N':
      need(1, 1);
      final v = sv(0);
      if (v is SheetError) throw SheetEx(v);
      return v is double ? v : (v is bool ? (v ? 1.0 : 0.0) : 0.0);
    case 'T':
      need(1, 1);
      final v = sv(0);
      if (v is SheetError) throw SheetEx(v);
      return v is String ? v : '';
    case 'CLEAN':
      need(1, 1);
      return _str(sv(0)).replaceAll(RegExp(r'[\u0000-\u001f]'), '');
    case 'SWITCH':
      need(3);
      final key = sv(0);
      var i = 1;
      for (; i + 1 < args.length; i += 2) {
        if (_compare(key, sv(i)) == 0) return sv(i + 1);
      }
      if (i < args.length) return sv(i);
      throw SheetEx(SheetError.na);
    case 'SLN':
      need(3, 3);
      if (nv(2) == 0) throw SheetEx(SheetError.div0);
      return (nv(0) - nv(1)) / nv(2);
    case 'SYD':
      need(4, 4);
      final life = nv(2);
      final per = nv(3);
      if (life <= 0 || per < 1 || per > life) throw SheetEx(SheetError.number);
      return (nv(0) - nv(1)) * (life - per + 1) * 2 / (life * (life + 1));
    case 'IRR':
      need(1, 2);
      final cf = _numbers([av(0)], x);
      if (cf.length < 2 || !cf.any((e) => e > 0) || !cf.any((e) => e < 0)) throw SheetEx(SheetError.number);
      var rate = has(1) ? nv(1) : 0.1;
      for (var it = 0; it < 100; it++) {
        var f = 0.0, d = 0.0;
        for (var t = 0; t < cf.length; t++) {
          final p = math.pow(1 + rate, t).toDouble();
          f += cf[t] / p;
          d -= t * cf[t] / (p * (1 + rate));
        }
        if (d == 0) break;
        final next = rate - f / d;
        if ((next - rate).abs() < 1e-10) return ok(next);
        rate = next;
      }
      throw SheetEx(SheetError.number);
    case 'MODE':
      need(1);
      final l = _numbers(all(), x);
      final counts = <double, int>{};
      for (final v in l) {
        counts[v] = (counts[v] ?? 0) + 1;
      }
      double? best;
      var bc = 1;
      for (final v in l) {
        if (counts[v]! > bc) {
          bc = counts[v]!;
          best = v;
        }
      }
      if (best == null) throw SheetEx(SheetError.na);
      return best;
    case 'MEDIAN':
      need(1);
      final l = _numbers(all(), x)..sort();
      if (l.isEmpty) throw SheetEx(SheetError.number);
      final m = l.length ~/ 2;
      return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) / 2;
    case 'COUNT':
      need(1);
      var c = 0;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e is double) c++;
          }
        } else if (v is double || v is bool || (v is String && parseNumber(v) != null)) {
          c++;
        }
      }
      return c.toDouble();
    case 'COUNTA':
      need(1);
      var c = 0;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e != null) c++;
          }
        } else if (v != null) {
          c++;
        }
      }
      return c.toDouble();
    case 'ROUND':
      need(1, 2);
      return roundTo(nv(0), has(1) ? nv(1).truncate() : 0);
    case 'ROUNDUP' || 'ROUNDDOWN':
      need(1, 2);
      final d = has(1) ? nv(1).truncate() : 0;
      final v = nv(0);
      final f = math.pow(10, d).toDouble();
      final s = round15(v.abs() * f);
      final r = (n.name == 'ROUNDUP' ? s.ceilToDouble() : s.floorToDouble()) / f;
      return v < 0 ? -r : r;
    case 'INT':
      need(1, 1);
      return nv(0).floorToDouble();
    case 'ABS':
      need(1, 1);
      return nv(0).abs();
    case 'SQRT':
      need(1, 1);
      final v = nv(0);
      if (v < 0) throw SheetEx(SheetError.number);
      return math.sqrt(v);
    case 'POWER':
      need(2, 2);
      return ok(math.pow(nv(0), nv(1)).toDouble());
    case 'MOD':
      need(2, 2);
      final a = nv(0);
      final b = nv(1);
      if (b == 0) throw SheetEx(SheetError.div0);
      return a - b * (a / b).floorToDouble();
    case 'PI':
      return math.pi;
    case 'IF':
      need(2, 3);
      if (_bool(sv(0))) return has(1) ? sv(1) : 0.0;
      return args.length > 2 ? (has(2) ? sv(2) : 0.0) : false;
    case 'AND' || 'OR':
      need(1);
      final isAnd = n.name == 'AND';
      var res = isAnd;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e == null || e is String) continue;
            final b = _bool(e);
            res = isAnd ? (res && b) : (res || b);
          }
        } else {
          final b = _bool(v);
          res = isAnd ? (res && b) : (res || b);
        }
      }
      return res;
    case 'NOT':
      need(1, 1);
      return !_bool(sv(0));
    case 'IFERROR':
      need(2, 2);
      try {
        final v = sv(0);
        if (v is SheetError) return sv(1);
        return v;
      } on SheetEx {
        return sv(1);
      }
    case 'SUMIF' || 'AVERAGEIF':
      need(2, 3);
      final r = rv(0);
      final test = _criteria(sv(1));
      final sum = has(2) ? rv(2) : r;
      var total = 0.0;
      var count = 0;
      final mr = math.min(r.r2, x.host.maxRow(r.sheet));
      final mc = math.min(r.c2, x.host.maxCol(r.sheet));
      for (var row = r.r1; row <= mr; row++) {
        for (var col = r.c1; col <= mc; col++) {
          if (test(x.host.valueAt(r.sheet, col, row))) {
            final v = x.host.valueAt(sum.sheet, sum.c1 + col - r.c1, sum.r1 + row - r.r1);
            if (v is SheetError) throw SheetEx(v);
            if (v is double) {
              total += v;
              count++;
            }
          }
        }
      }
      if (n.name == 'SUMIF') return total;
      if (count == 0) throw SheetEx(SheetError.div0);
      return total / count;
    case 'COUNTIF':
      need(2, 2);
      final r = rv(0);
      final test = _criteria(sv(1));
      var c = 0;
      for (final v in _cells(r, x.host)) {
        if (test(v)) c++;
      }
      return c.toDouble();
    case 'VLOOKUP':
      need(3, 4);
      final key = sv(0);
      final r = rv(1);
      final col = nv(2).truncate();
      if (col < 1 || col > r.cols) throw SheetEx(SheetError.ref);
      final exact = has(3) && !_bool(sv(3));
      final last = math.min(r.r2, x.host.maxRow(r.sheet));
      int? hit;
      for (var row = r.r1; row <= last; row++) {
        final v = x.host.valueAt(r.sheet, r.c1, row);
        if (v is SheetError) continue;
        if (exact) {
          if (v != null && _rank(v) == _rank(key) && _compare(v, key) == 0) {
            hit = row;
            break;
          }
        } else {
          if (v == null || _rank(v) != _rank(key)) continue;
          if (_compare(v, key) <= 0) {
            hit = row;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      final res = x.host.valueAt(r.sheet, r.c1 + col - 1, hit);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'INDEX':
      need(2, 3);
      final r = rv(0);
      final row = nv(1).truncate();
      final col = has(2) ? nv(2).truncate() : 1;
      final rr = (r.rows == 1 && !has(2)) ? 1 : row;
      final cc = (r.rows == 1 && !has(2)) ? row : col;
      if (rr < 1 || cc < 1 || rr > r.rows || cc > r.cols) throw SheetEx(SheetError.ref);
      final v = x.host.valueAt(r.sheet, r.c1 + cc - 1, r.r1 + rr - 1);
      if (v is SheetError) throw SheetEx(v);
      return v ?? 0.0;
    case 'SUMPRODUCT':
      need(1);
      final inner = EvalCtx(x.host, x.sheet, array: true);
      final ms = <List<List<Object?>>>[];
      for (final a in args) {
        final v = evalNode(a, inner);
        ms.add(_matrix(v, inner) ?? [
          [_scalar(v, inner)],
        ]);
      }
      final h = ms.first.length;
      final w = ms.first.first.length;
      for (final m in ms) {
        if (m.length != h || m.first.length != w) {
          throw SheetEx(SheetError.value);
        }
      }
      var total = 0.0;
      for (var dr = 0; dr < h; dr++) {
        for (var dc = 0; dc < w; dc++) {
          var p = 1.0;
          for (final m in ms) {
            final v = m[dr][dc];
            if (v is SheetError) throw SheetEx(v);
            p *= v is double ? v : 0.0;
          }
          total += p;
        }
      }
      return total;
    case 'SUMIFS' || 'AVERAGEIFS' || 'COUNTIFS' || 'MAXIFS' || 'MINIFS':
      final isCount = n.name == 'COUNTIFS';
      need(isCount ? 2 : 3);
      final first = isCount ? 0 : 1;
      if ((args.length - first).isOdd) throw SheetEx(SheetError.value);
      final base = rv(0);
      final crit = <(RangeVal, bool Function(Object?))>[];
      for (var i = first; i < args.length; i += 2) {
        final r = rv(i);
        if (r.rows != base.rows || r.cols != base.cols) throw SheetEx(SheetError.value);
        crit.add((r, _criteria(sv(i + 1))));
      }
      final h = math.min(base.rows, math.max(0, x.host.maxRow(base.sheet) - base.r1 + 1));
      var total = 0.0;
      var count = 0;
      double? mx, mn;
      for (var dr = 0; dr < h; dr++) {
        for (var dc = 0; dc < base.cols; dc++) {
          var match = true;
          for (final (r, t) in crit) {
            if (!t(x.host.valueAt(r.sheet, r.c1 + dc, r.r1 + dr))) {
              match = false;
              break;
            }
          }
          if (!match) continue;
          if (isCount) {
            count++;
            continue;
          }
          final v = x.host.valueAt(base.sheet, base.c1 + dc, base.r1 + dr);
          if (v is SheetError) throw SheetEx(v);
          if (v is double) {
            total += v;
            count++;
            if (mx == null || v > mx) mx = v;
            if (mn == null || v < mn) mn = v;
          }
        }
      }
      if (isCount) return count.toDouble();
      if (n.name == 'MAXIFS') return mx ?? 0.0;
      if (n.name == 'MINIFS') return mn ?? 0.0;
      if (n.name == 'SUMIFS') return total;
      if (count == 0) throw SheetEx(SheetError.div0);
      return total / count;
    case 'IFS':
      need(2);
      if (args.length.isOdd) throw SheetEx(SheetError.value);
      for (var i = 0; i < args.length; i += 2) {
        if (_bool(sv(i))) return sv(i + 1);
      }
      throw SheetEx(SheetError.na);
    case 'CHOOSE':
      need(2);
      final k = nv(0).truncate();
      if (k < 1 || k >= args.length) throw SheetEx(SheetError.value);
      return sv(k);
    case 'HLOOKUP':
      need(3, 4);
      final key = sv(0);
      final r = rv(1);
      final rowIdx = nv(2).truncate();
      if (rowIdx < 1 || rowIdx > r.rows) throw SheetEx(SheetError.ref);
      final exact = has(3) && !_bool(sv(3));
      final lastCol = math.min(r.c2, x.host.maxCol(r.sheet));
      int? hit;
      for (var col = r.c1; col <= lastCol; col++) {
        final v = x.host.valueAt(r.sheet, col, r.r1);
        if (v is SheetError) continue;
        if (exact) {
          if (v != null && _rank(v) == _rank(key) && _compare(v, key) == 0) {
            hit = col;
            break;
          }
        } else {
          if (v == null || _rank(v) != _rank(key)) continue;
          if (_compare(v, key) <= 0) {
            hit = col;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      final res = x.host.valueAt(r.sheet, hit, r.r1 + rowIdx - 1);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'MATCH':
      need(2, 3);
      final key = sv(0);
      final r = rv(1);
      if (r.rows != 1 && r.cols != 1) throw SheetEx(SheetError.na);
      final mode = has(2) ? nv(2).truncate() : 1;
      final items = _cells(r, x.host).toList();
      int? hit;
      for (var i = 0; i < items.length; i++) {
        final v = items[i];
        if (v is SheetError || v == null || _rank(v) != _rank(key)) continue;
        final c = _compare(v, key);
        if (mode == 0) {
          if (c == 0) {
            hit = i;
            break;
          }
        } else if (mode > 0) {
          if (c <= 0) {
            hit = i;
          } else {
            break;
          }
        } else {
          if (c >= 0) {
            hit = i;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      return (hit + 1).toDouble();
    case 'XLOOKUP':
      need(3, 5);
      final key = sv(0);
      final look = rv(1);
      final ret = rv(2);
      if ((look.rows != 1 && look.cols != 1) || (ret.rows != 1 && ret.cols != 1)) {
        throw SheetEx(SheetError.value);
      }
      final mode = has(4) ? nv(4).truncate() : 0;
      final items = _cells(look, x.host).toList();
      int? hit;
      for (var i = 0; i < items.length; i++) {
        final v = items[i];
        if (v is SheetError || v == null || _rank(v) != _rank(key)) continue;
        final c = _compare(v, key);
        if (c == 0) {
          hit = i;
          break;
        }
        if (mode < 0 && c < 0 && (hit == null || _compare(v, items[hit]) > 0)) hit = i;
        if (mode > 0 && c > 0 && (hit == null || _compare(v, items[hit]) < 0)) hit = i;
      }
      if (hit == null) {
        if (has(3)) return sv(3);
        throw SheetEx(SheetError.na);
      }
      final rc = ret.rows == 1 ? ret.c1 + hit : ret.c1;
      final rr = ret.rows == 1 ? ret.r1 : ret.r1 + hit;
      if (rc > ret.c2 || rr > ret.r2) throw SheetEx(SheetError.ref);
      final res = x.host.valueAt(ret.sheet, rc, rr);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'LARGE' || 'SMALL':
      need(2, 2);
      final nums = _numbers([av(0)], x)..sort();
      final k = nv(1).truncate();
      if (k < 1 || k > nums.length) throw SheetEx(SheetError.number);
      return n.name == 'LARGE' ? nums[nums.length - k] : nums[k - 1];
    case 'RANK':
      need(2, 3);
      final v = nv(0);
      final nums = _numbers([av(1)], x);
      if (!nums.contains(v)) throw SheetEx(SheetError.na);
      final asc = has(2) && nv(2) != 0;
      final better = nums.where((e) => asc ? e < v : e > v).length;
      return (better + 1).toDouble();
    case 'SIGN':
      need(1, 1);
      final v = nv(0);
      return v > 0 ? 1.0 : (v < 0 ? -1.0 : 0.0);
    case 'EXP':
      need(1, 1);
      return ok(math.exp(nv(0)));
    case 'LN':
      need(1, 1);
      final v = nv(0);
      if (v <= 0) throw SheetEx(SheetError.number);
      return math.log(v);
    case 'LOG':
      need(1, 2);
      final v = nv(0);
      final b = has(1) ? nv(1) : 10.0;
      if (v <= 0 || b <= 0 || b == 1) throw SheetEx(SheetError.number);
      return math.log(v) / math.log(b);
    case 'SUBSTITUTE':
      need(3, 4);
      final s = _str(sv(0));
      final old = _str(sv(1));
      final neu = _str(sv(2));
      if (old.isEmpty) return s;
      if (!has(3)) return s.replaceAll(old, neu);
      final inst = nv(3).truncate();
      if (inst < 1) throw SheetEx(SheetError.value);
      var idx = -1;
      for (var i = 0; i < inst; i++) {
        idx = s.indexOf(old, idx + 1);
        if (idx < 0) return s;
      }
      return s.replaceRange(idx, idx + old.length, neu);
    case 'FIND' || 'SEARCH':
      need(2, 3);
      final what = _str(sv(0));
      final within = _str(sv(1));
      final start = has(2) ? nv(2).truncate() : 1;
      if (start < 1 || start > within.length + 1) throw SheetEx(SheetError.value);
      final i = n.name == 'FIND'
          ? within.indexOf(what, start - 1)
          : within.toLowerCase().indexOf(what.toLowerCase(), start - 1);
      if (i < 0) throw SheetEx(SheetError.value);
      return (i + 1).toDouble();
    case 'VALUE':
      need(1, 1);
      final v = sv(0);
      if (v is double) return v;
      final p = parseLiteral(_str(v)).value;
      if (p is double) return p;
      throw SheetEx(SheetError.value);
    case 'REPT':
      need(2, 2);
      final k = nv(1).truncate();
      if (k < 0 || k > 10000) throw SheetEx(SheetError.value);
      return _str(sv(0)) * k;
    case 'TEXTJOIN':
      need(3);
      final delim = _str(sv(0));
      final skip = _bool(sv(1));
      final parts = <String>[];
      for (var i = 2; i < args.length; i++) {
        final v = av(i);
        final vals = v is RangeVal ? _cells(v, x.host).toList() : [v];
        for (final e in vals) {
          if (e is SheetError) throw SheetEx(e);
          final t = _str(e);
          if (skip && t.isEmpty) continue;
          parts.add(t);
        }
      }
      return parts.join(delim);
    case 'WEEKDAY':
      need(1, 2);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final wd = serialToDate(v).weekday; // Mo=1 … So=7
      final type = has(1) ? nv(1).truncate() : 1;
      return switch (type) {
        1 => (wd % 7 + 1).toDouble(),
        2 => wd.toDouble(),
        3 => (wd - 1).toDouble(),
        _ => throw SheetEx(SheetError.number),
      };
    case 'EDATE' || 'EOMONTH':
      need(2, 2);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final d = serialToDate(v);
      final months = nv(1).truncate();
      final total = d.year * 12 + (d.month - 1) + months;
      final ny = total ~/ 12;
      final nm = total % 12 + 1;
      final last = DateTime.utc(ny, nm + 1, 0).day;
      final day = n.name == 'EOMONTH' ? last : math.min(d.day, last);
      return dateToSerial(DateTime.utc(ny, nm, day));
    case 'DAYS':
      need(2, 2);
      return (nv(0).floor() - nv(1).floor()).toDouble();
    case 'PMT' || 'PV' || 'FV' || 'NPER':
      need(3, 5);
      final rate = nv(0);
      final a = nv(1); // nper bzw. rmz
      final b = nv(2);
      final c = has(3) ? nv(3) : 0.0;
      final type = has(4) && nv(4) != 0 ? 1.0 : 0.0;
      switch (n.name) {
        case 'PMT':
          // a = nper, b = pv, c = fv
          if (rate == 0) return ok(-(b + c) / a);
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c + b * p) * rate / ((1 + rate * type) * (p - 1)));
        case 'PV':
          // a = nper, b = pmt, c = fv
          if (rate == 0) return ok(-(c + b * a));
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c + b * (1 + rate * type) * (p - 1) / rate) / p);
        case 'FV':
          // a = nper, b = pmt, c = pv
          if (rate == 0) return ok(-(c + b * a));
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c * p + b * (1 + rate * type) * (p - 1) / rate));
        default:
          // NPER: a = pmt, b = pv, c = fv
          if (rate == 0) {
            if (a == 0) throw SheetEx(SheetError.number);
            return ok(-(b + c) / a);
          }
          final nu = a * (1 + rate * type) - c * rate;
          final de = a * (1 + rate * type) + b * rate;
          if (de == 0 || nu / de <= 0) throw SheetEx(SheetError.number);
          return ok(math.log(nu / de) / math.log(1 + rate));
      }
    case 'RATE':
      need(3, 6);
      final nper = nv(0);
      final pmt = nv(1);
      final pv = nv(2);
      final fv = has(3) ? nv(3) : 0.0;
      final type = has(4) && nv(4) != 0 ? 1.0 : 0.0;
      var r = has(5) ? nv(5) : 0.1;
      double f(double r) {
        if (r.abs() < 1e-12) return pv + pmt * nper + fv;
        final p = math.pow(1 + r, nper).toDouble();
        return pv * p + pmt * (1 + r * type) * (p - 1) / r + fv;
      }
      var found = false;
      for (var i = 0; i < 100; i++) {
        final y = f(r);
        final h = 1e-7;
        final d = (f(r + h) - y) / h;
        if (d == 0 || d.isNaN) break;
        final nr = r - y / d;
        if (nr.isNaN || nr.isInfinite || nr <= -1) break;
        if ((nr - r).abs() < 1e-11) {
          r = nr;
          found = true;
          break;
        }
        r = nr;
      }
      if (!found) throw SheetEx(SheetError.number);
      return r;
    case 'IPMT' || 'PPMT':
      need(4, 6);
      final rate = nv(0);
      final per = nv(1).truncate();
      final nper = nv(2);
      final pv = nv(3);
      final fv = has(4) ? nv(4) : 0.0;
      final type = has(5) && nv(5) != 0 ? 1 : 0;
      if (per < 1 || per > nper) throw SheetEx(SheetError.number);
      double fvAfter(int k, double pmt) {
        if (rate == 0) return -(pv + pmt * k);
        final p = math.pow(1 + rate, k).toDouble();
        return -(pv * p + pmt * (1 + rate * type) * (p - 1) / rate);
      }
      final double pmt;
      if (rate == 0) {
        pmt = -(pv + fv) / nper;
      } else {
        final p = math.pow(1 + rate, nper).toDouble();
        pmt = -(fv + pv * p) * rate / ((1 + rate * type) * (p - 1));
      }
      double interest;
      if (type == 1) {
        interest = per == 1 ? 0.0 : (fvAfter(per - 2, pmt) - pmt) * rate;
      } else {
        interest = fvAfter(per - 1, pmt) * rate;
      }
      return ok(n.name == 'IPMT' ? interest : pmt - interest);
    case 'NPV':
      need(2);
      final rate = nv(0);
      if (rate == -1) throw SheetEx(SheetError.div0);
      final flows = _numbers([for (var i = 1; i < args.length; i++) av(i)], x);
      var total = 0.0;
      for (var i = 0; i < flows.length; i++) {
        total += flows[i] / math.pow(1 + rate, i + 1);
      }
      return ok(total);
    case 'STDEV' || 'STDEVP' || 'VAR' || 'VARP':
      need(1);
      final nums = _numbers(all(), x);
      final sample = n.name == 'STDEV' || n.name == 'VAR';
      if (nums.length < (sample ? 2 : 1)) throw SheetEx(SheetError.div0);
      final mean = nums.reduce((a, b) => a + b) / nums.length;
      var ss = 0.0;
      for (final e in nums) {
        ss += (e - mean) * (e - mean);
      }
      final varr = ss / (sample ? nums.length - 1 : nums.length);
      return n.name.startsWith('STDEV') ? math.sqrt(varr) : varr;
    case 'PERCENTILE':
      need(2, 2);
      final nums = _numbers([av(0)], x)..sort();
      final k = nv(1);
      if (nums.isEmpty || k < 0 || k > 1) throw SheetEx(SheetError.number);
      final pos = k * (nums.length - 1);
      final lo = pos.floor();
      final hi = pos.ceil();
      return nums[lo] + (nums[hi] - nums[lo]) * (pos - lo);
    case 'COUNTBLANK':
      need(1, 1);
      var c = 0;
      for (final e in _cells(rv(0), x.host)) {
        if (e == null || (e is String && e.isEmpty)) c++;
      }
      return c.toDouble();
    case 'SUBTOTAL':
      need(2);
      final code = nv(0).truncate() % 100;
      final vals = [for (var i = 1; i < args.length; i++) av(i)];
      if (code == 3) {
        var c = 0;
        for (final v in vals) {
          if (v is RangeVal) {
            for (final e in _cells(v, x.host)) {
              if (e != null) c++;
            }
          } else if (v != null) {
            c++;
          }
        }
        return c.toDouble();
      }
      final nums = _numbers(vals, x);
      switch (code) {
        case 1:
          if (nums.isEmpty) throw SheetEx(SheetError.div0);
          return nums.reduce((a, b) => a + b) / nums.length;
        case 2:
          return nums.length.toDouble();
        case 4:
          return nums.isEmpty ? 0.0 : nums.reduce(math.max);
        case 5:
          return nums.isEmpty ? 0.0 : nums.reduce(math.min);
        case 6:
          return nums.fold<double>(1.0, (a, b) => a * b);
        case 9:
          return nums.fold<double>(0.0, (a, b) => a + b);
        default:
          throw SheetEx(SheetError.value);
      }
    case 'CEILING' || 'FLOOR' || 'MROUND':
      need(2, 2);
      final v = nv(0);
      final sg = nv(1);
      if (sg == 0) return 0.0;
      if (n.name == 'MROUND' && v * sg < 0) throw SheetEx(SheetError.number);
      final q = round15(v / sg);
      final r = switch (n.name) {
        'CEILING' => q.ceilToDouble(),
        'FLOOR' => q.floorToDouble(),
        _ => q.roundToDouble(),
      };
      return round15(r * sg);
    case 'TRUNC':
      need(1, 2);
      final d = has(1) ? nv(1).truncate() : 0;
      final f = math.pow(10, d).toDouble();
      return (round15(nv(0) * f)).truncateToDouble() / f;
    case 'QUOTIENT':
      need(2, 2);
      final b = nv(1);
      if (b == 0) throw SheetEx(SheetError.div0);
      return (nv(0) / b).truncateToDouble();
    case 'FACT':
      need(1, 1);
      final k = nv(0).truncate();
      if (k < 0 || k > 170) throw SheetEx(SheetError.number);
      var f = 1.0;
      for (var i = 2; i <= k; i++) {
        f *= i;
      }
      return f;
    case 'GCD' || 'LCM':
      need(1);
      final vals = _numbers(all(), x).map((e) => e.truncate().abs()).toList();
      if (vals.isEmpty) throw SheetEx(SheetError.value);
      int gcd(int a, int b) {
        while (b != 0) {
          final t = a % b;
          a = b;
          b = t;
        }
        return a;
      }
      var acc = vals.first;
      for (final e in vals.skip(1)) {
        if (n.name == 'GCD') {
          acc = gcd(acc, e);
        } else {
          acc = acc == 0 || e == 0 ? 0 : acc ~/ gcd(acc, e) * e;
        }
      }
      return acc.toDouble();
    case 'RAND':
      return math.Random().nextDouble();
    case 'RANDBETWEEN':
      need(2, 2);
      final lo = nv(0).ceil();
      final hi = nv(1).floor();
      if (hi < lo) throw SheetEx(SheetError.number);
      return (lo + math.Random().nextInt(hi - lo + 1)).toDouble();
    case 'SIN' || 'COS' || 'TAN' || 'ASIN' || 'ACOS' || 'ATAN' || 'RADIANS' || 'DEGREES':
      need(1, 1);
      final v = nv(0);
      return switch (n.name) {
        'SIN' => ok(math.sin(v)),
        'COS' => ok(math.cos(v)),
        'TAN' => ok(math.tan(v)),
        'ASIN' => ok(math.asin(v)),
        'ACOS' => ok(math.acos(v)),
        'ATAN' => math.atan(v),
        'RADIANS' => v * math.pi / 180,
        _ => v * 180 / math.pi,
      };
    case 'ROW' || 'COLUMN' || 'ROWS' || 'COLUMNS':
      need(1, 1);
      var node = args[0];
      while (node is ParenNode || node is NameNode) {
        node = node is ParenNode ? node.e : (x.host.namedNode((node as NameNode).name) ?? const ErrNode(SheetError.name));
      }
      final RefNode ra;
      final RefNode rb;
      if (node is RefNode) {
        ra = rb = node;
      } else if (node is RangeNode) {
        ra = node.a;
        rb = node.b;
      } else {
        throw SheetEx(SheetError.value);
      }
      return switch (n.name) {
        'ROW' => math.min(ra.row, rb.row) + 1.0,
        'COLUMN' => math.min(ra.col, rb.col) + 1.0,
        'ROWS' => (ra.row - rb.row).abs() + 1.0,
        _ => (ra.col - rb.col).abs() + 1.0,
      };
    case 'XOR':
      need(1);
      var t = 0;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e != null && e is! String && _bool(e)) t++;
          }
        } else if (_bool(v)) {
          t++;
        }
      }
      return t.isOdd;
    case 'IFNA':
      need(2, 2);
      try {
        final v = sv(0);
        if (v is SheetError && v == SheetError.na) return sv(1);
        return v;
      } on SheetEx catch (e) {
        if (e.err == SheetError.na) return sv(1);
        rethrow;
      }
    case 'ISNA':
      need(1, 1);
      try {
        final v = sv(0);
        return v is SheetError && v == SheetError.na;
      } on SheetEx catch (e) {
        return e.err == SheetError.na;
      }
    case 'ISEVEN' || 'ISODD':
      need(1, 1);
      final even = nv(0).truncate().isEven;
      return n.name == 'ISEVEN' ? even : !even;
    case 'EXACT':
      need(2, 2);
      return _str(sv(0)) == _str(sv(1));
    case 'PROPER':
      need(1, 1);
      return _str(sv(0)).toLowerCase().replaceAllMapped(
        RegExp(r'(^|[^\p{L}])(\p{L})', unicode: true),
        (m) => '${m[1]}${m[2]!.toUpperCase()}',
      );
    case 'REPLACE':
      need(4, 4);
      final s = _str(sv(0));
      final start = nv(1).truncate();
      final len = nv(2).truncate();
      if (start < 1 || len < 0) throw SheetEx(SheetError.value);
      final a = math.min(start - 1, s.length);
      final b = math.min(a + len, s.length);
      return s.replaceRange(a, b, _str(sv(3)));
    case 'CHAR':
      need(1, 1);
      final k = nv(0).truncate();
      if (k < 1 || k > 1114111) throw SheetEx(SheetError.value);
      return String.fromCharCode(k);
    case 'CODE':
      need(1, 1);
      final s = _str(sv(0));
      if (s.isEmpty) throw SheetEx(SheetError.value);
      return s.runes.first.toDouble();
    case 'HOUR' || 'MINUTE' || 'SECOND':
      need(1, 1);
      final v = nv(0);
      final secs = (((v - v.floorToDouble()) * 86400).round()) % 86400;
      return switch (n.name) {
        'HOUR' => (secs ~/ 3600).toDouble(),
        'MINUTE' => (secs ~/ 60 % 60).toDouble(),
        _ => (secs % 60).toDouble(),
      };
    case 'TIME':
      need(3, 3);
      final t = nv(0).truncate() * 3600 + nv(1).truncate() * 60 + nv(2).truncate();
      if (t < 0) throw SheetEx(SheetError.number);
      return (t % 86400) / 86400;
    case 'DATEVALUE':
      need(1, 1);
      final txt = _str(sv(0)).trim();
      final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T]\d{1,2}:\d{2}(?::\d{2})?)?$').firstMatch(txt);
      if (iso != null) {
        final y = int.parse(iso.group(1)!), mo = int.parse(iso.group(2)!), da = int.parse(iso.group(3)!);
        final d = DateTime.utc(y, mo, da);
        if (mo < 1 || mo > 12 || da < 1 || d.month != mo || d.day != da) throw SheetEx(SheetError.value);
        return dateToSerial(d).floorToDouble();
      }
      final p = parseLiteral(txt).value;
      if (p is double) return p.floorToDouble();
      throw SheetEx(SheetError.value);
    case 'WEEKNUM' || 'ISOWEEKNUM':
      need(1, 2);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final d = serialToDate(v);
      final type = n.name == 'ISOWEEKNUM' ? 21 : (has(1) ? nv(1).truncate() : 1);
      final yday = d.difference(DateTime.utc(d.year, 1, 1)).inDays + 1;
      if (type == 21) {
        var wk = (yday - d.weekday + 10) ~/ 7;
        int weeksIn(int y) {
          final p = DateTime.utc(y, 12, 28); // 28.12. liegt immer in der letzten ISO-Woche
          return (p.difference(DateTime.utc(y, 1, 1)).inDays + 1 - p.weekday + 10) ~/ 7;
        }
        if (wk < 1) {
          wk = weeksIn(d.year - 1);
        } else if (wk > weeksIn(d.year)) {
          wk = 1;
        }
        return wk.toDouble();
      }
      if (type != 1 && type != 2) throw SheetEx(SheetError.number);
      final jan1 = DateTime.utc(d.year, 1, 1).weekday;
      final off = type == 1 ? jan1 % 7 : jan1 - 1;
      return ((yday - 1 + off) ~/ 7 + 1).toDouble();
    case 'NETWORKDAYS' || 'WORKDAY':
      need(2, 3);
      final a = nv(0).floor();
      final b = nv(1).floor();
      final hol = has(2) ? _numbers([av(2)], x).map((e) => e.floor()).toSet() : <int>{};
      bool work(int s) {
        final wd = serialToDate(s.toDouble()).weekday;
        return wd < 6 && !hol.contains(s);
      }
      if (n.name == 'NETWORKDAYS') {
        final lo = math.min(a, b);
        final hi = math.max(a, b);
        if (hi - lo > 100000) throw SheetEx(SheetError.number);
        var c = 0;
        for (var s = lo; s <= hi; s++) {
          if (work(s)) c++;
        }
        return (a <= b ? c : -c).toDouble();
      }
      var cur = a;
      var left = b.abs();
      if (left > 100000) throw SheetEx(SheetError.number);
      final step = b < 0 ? -1 : 1;
      while (left > 0) {
        cur += step;
        if (work(cur)) left--;
      }
      return cur.toDouble();
    case 'DATEDIF':
      need(3, 3);
      final s = nv(0).floor();
      final e = nv(1).floor();
      if (e < s) throw SheetEx(SheetError.number);
      final d1 = serialToDate(s.toDouble());
      final d2 = serialToDate(e.toDouble());
      final unit = _str(sv(2)).toUpperCase();
      final months = (d2.year - d1.year) * 12 + d2.month - d1.month - (d2.day < d1.day ? 1 : 0);
      switch (unit) {
        case 'Y':
          return (months ~/ 12).toDouble();
        case 'M':
          return months.toDouble();
        case 'D':
          return (e - s).toDouble();
        case 'YM':
          return (months % 12).toDouble();
        case 'MD':
          final diff = d2.day - d1.day;
          return (diff >= 0 ? diff : DateTime.utc(d2.year, d2.month, 0).day + diff).toDouble();
        case 'YD':
          var y = d2.year;
          DateTime anchor(int yy) {
            final last = DateTime.utc(yy, d1.month + 1, 0).day;
            return DateTime.utc(yy, d1.month, math.min(d1.day, last));
          }
          if (anchor(y).isAfter(d2)) y--;
          return d2.difference(anchor(y)).inDays.toDouble();
        default:
          throw SheetEx(SheetError.number);
      }
    case 'TODAY':
      return dateToSerial(x.host.now());
    case 'NOW':
      final t = x.host.now();
      return dateToSerial(t) + (t.hour * 3600 + t.minute * 60 + t.second) / 86400;
    case 'DATE':
      need(3, 3);
      final y = nv(0).truncate();
      final m = nv(1).truncate();
      final d = nv(2).truncate();
      return dateToSerial(DateTime.utc(y < 100 ? y + 1900 : y, m, d));
    case 'YEAR' || 'MONTH' || 'DAY':
      need(1, 1);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final d = serialToDate(v);
      return (n.name == 'YEAR' ? d.year : (n.name == 'MONTH' ? d.month : d.day)).toDouble();
    case 'TEXT':
      need(2, 2);
      final v = sv(0);
      if (v is String) return v;
      return _textFormat(_num(v), _str(sv(1)));
    case 'CONCATENATE' || 'CONCAT':
      need(1);
      final b = StringBuffer();
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            b.write(_str(e));
          }
        } else {
          b.write(_str(v));
        }
      }
      return b.toString();
    case 'LEN':
      need(1, 1);
      return _str(sv(0)).length.toDouble();
    case 'UPPER':
      need(1, 1);
      return _str(sv(0)).toUpperCase();
    case 'LOWER':
      need(1, 1);
      return _str(sv(0)).toLowerCase();
    case 'TRIM':
      need(1, 1);
      return _str(sv(0)).trim().replaceAll(RegExp(r' {2,}'), ' ');
    case 'LEFT' || 'RIGHT':
      need(1, 2);
      final s = _str(sv(0));
      final k = has(1) ? nv(1).truncate() : 1;
      if (k < 0) throw SheetEx(SheetError.value);
      final c = math.min(k, s.length);
      return n.name == 'LEFT' ? s.substring(0, c) : s.substring(s.length - c);
    case 'MID':
      need(3, 3);
      final s = _str(sv(0));
      final start = nv(1).truncate();
      final k = nv(2).truncate();
      if (start < 1 || k < 0) throw SheetEx(SheetError.value);
      if (start > s.length) return '';
      return s.substring(start - 1, math.min(s.length, start - 1 + k));
    case 'ISBLANK':
      need(1, 1);
      return sv(0) == null;
    case 'ISNUMBER':
      need(1, 1);
      return sv(0) is double;
    case 'ISTEXT':
      need(1, 1);
      return sv(0) is String;
    case 'ISERROR':
      need(1, 1);
      try {
        return sv(0) is SheetError;
      } on SheetEx {
        return true;
      }
    case 'TRUE':
      return true;
    case 'FALSE':
      return false;
    case 'LOGNORM.DIST' || 'LOGNORMDIST':
      need(n.name == 'LOGNORM.DIST' ? 4 : 3, n.name == 'LOGNORM.DIST' ? 4 : 3);
      final lgx = nv(0), lgmu = nv(1), lgsd = nv(2);
      if (lgx <= 0 || lgsd <= 0) throw SheetEx(SheetError.number);
      final lgz = (math.log(lgx) - lgmu) / lgsd;
      if (n.name == 'LOGNORMDIST' || _truthy(sv(3))) return _normCdf(lgz);
      return ok(math.exp(-lgz * lgz / 2) / (lgx * lgsd * math.sqrt(2 * math.pi)));
    case 'LOGNORM.INV':
      need(3, 3);
      final lip = nv(0), limu = nv(1), lisd = nv(2);
      if (lip <= 0 || lip >= 1 || lisd <= 0) throw SheetEx(SheetError.number);
      return ok(math.exp(limu + lisd * _normInv(lip)));
    case 'CONFIDENCE.NORM':
      need(3, 3);
      final cna = nv(0), cns = nv(1);
      final cnn = nv(2).truncate();
      if (cna <= 0 || cna >= 1 || cns <= 0 || cnn < 1) throw SheetEx(SheetError.number);
      return ok(_normInv(1 - cna / 2) * cns / math.sqrt(cnn));
    case 'CONFIDENCE.T':
      need(3, 3);
      final cta = nv(0), cts = nv(1);
      final ctn = nv(2).truncate();
      if (cta <= 0 || cta >= 1 || cts <= 0 || ctn < 1) throw SheetEx(SheetError.number);
      if (ctn == 1) throw SheetEx(SheetError.div0);
      return ok(tInv2T(cta, ctn - 1.0) * cts / math.sqrt(ctn));
    case 'DSUM' || 'DCOUNT' || 'DCOUNTA' || 'DAVERAGE' || 'DMAX' || 'DMIN' || 'DGET' || 'DPRODUCT' || 'DSTDEV' || 'DSTDEVP' || 'DVAR' || 'DVARP':
      need(3, 3);
      final dbm = _dbMatches(rv(0), has(1) ? sv(1) : null, rv(2), x);
      for (final e in dbm) {
        if (e is SheetError && n.name != 'DGET' && n.name != 'DCOUNTA') throw SheetEx(e);
      }
      final dnums = [for (final e in dbm) if (e is double) e];
      switch (n.name) {
        case 'DCOUNT':
          return has(1) ? dnums.length.toDouble() : dbm.length.toDouble();
        case 'DCOUNTA':
          return has(1) ? dbm.where((e) => e != null && e != '').length.toDouble() : dbm.length.toDouble();
        case 'DGET':
          if (dbm.isEmpty) throw SheetEx(SheetError.value);
          if (dbm.length > 1) throw SheetEx(SheetError.number);
          final g = dbm.first;
          if (g is SheetError) throw SheetEx(g);
          return g ?? 0.0;
        case 'DSUM':
          return dnums.fold<double>(0, (a, b) => a + b);
        case 'DPRODUCT':
          return ok(dnums.isEmpty ? 0.0 : dnums.fold<double>(1, (a, b) => a * b));
        case 'DMAX':
          return dnums.isEmpty ? 0.0 : dnums.reduce(math.max);
        case 'DMIN':
          return dnums.isEmpty ? 0.0 : dnums.reduce(math.min);
        case 'DAVERAGE':
          if (dnums.isEmpty) throw SheetEx(SheetError.div0);
          return dnums.fold<double>(0, (a, b) => a + b) / dnums.length;
        default:
          final sample = n.name == 'DSTDEV' || n.name == 'DVAR';
          if (dnums.length < (sample ? 2 : 1)) throw SheetEx(SheetError.div0);
          final mean = dnums.fold<double>(0, (a, b) => a + b) / dnums.length;
          final ss = dnums.fold<double>(0, (a, b) => a + (b - mean) * (b - mean));
          final variance = ss / (sample ? dnums.length - 1 : dnums.length);
          return n.name.contains('STDEV') ? math.sqrt(variance) : variance;
      }
    case 'MIRR':
      need(3, 3);
      final mv = _numbers([av(0)], x);
      return ok(sheetMirr(mv, nv(1), nv(2)));
    case 'XNPV' || 'XIRR':
      final xi = n.name == 'XNPV' ? 1 : 0;
      need(xi + 2, xi + 3);
      final xv = _numbers([av(xi)], x);
      final xd = _numbers([av(xi + 1)], x);
      return ok(n.name == 'XNPV' ? sheetXnpv(nv(0), xv, xd) : sheetXirr(xv, xd));
    case _ when sheetFinSpec.containsKey(n.name):
      final fspec = sheetFinSpec[n.name]!;
      need(fspec.$1, fspec.$2);
      final fa = <double?>[
        for (var i = 0; i < args.length; i++)
          has(i) ? (i == fspec.$3 ? (_truthy(sv(i)) ? 1.0 : 0.0) : nv(i)) : null,
      ];
      for (var i = 0; i < fspec.$1; i++) {
        if (fa[i] == null) throw SheetEx(SheetError.value);
      }
      return ok(sheetFin(n.name, fa));
    case _ when sheetDistSpec.containsKey(n.name):
      final spec = sheetDistSpec[n.name]!;
      need(spec.$1, spec.$2);
      final da = <double?>[
        for (var i = 0; i < args.length; i++)
          has(i) ? (i == spec.$3 ? (_truthy(sv(i)) ? 1.0 : 0.0) : nv(i)) : null,
      ];
      for (var i = 0; i < spec.$1; i++) {
        if (da[i] == null) throw SheetEx(SheetError.value);
      }
      return ok(sheetDist(n.name, da));
  }
  throw SheetEx(SheetError.name);
}
