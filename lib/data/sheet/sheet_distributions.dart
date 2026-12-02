import 'dart:math' as math;

/// Rechenkern für die Verteilungsfunktionen der Tabellenformeln
/// (Binomial, Poisson, Exponential, Gamma, Chi-Quadrat, t, F, Beta,
/// Weibull, hypergeometrisch, negativ binomial).
///
/// Alle Funktionen liefern bei ungültigen Eingaben `double.nan`; die
/// Formelauswertung macht daraus `#ZAHL!`.

const double _nan = double.nan;

/// Name -> (kleinste Argumentzahl, größte Argumentzahl, Index des
/// Wahrheitswerts "kumuliert" oder -1).
const Map<String, (int, int, int)> sheetDistSpec = {
  'BINOM.DIST': (4, 4, 3),
  'BINOM.INV': (3, 3, -1),
  'BINOM.DIST.RANGE': (3, 4, -1),
  'POISSON.DIST': (3, 3, 2),
  'EXPON.DIST': (3, 3, 2),
  'GAMMA.DIST': (4, 4, 3),
  'GAMMA.INV': (3, 3, -1),
  'GAMMA': (1, 1, -1),
  'GAMMALN': (1, 1, -1),
  'CHISQ.DIST': (3, 3, 2),
  'CHISQ.DIST.RT': (2, 2, -1),
  'CHISQ.INV': (2, 2, -1),
  'CHISQ.INV.RT': (2, 2, -1),
  'T.DIST': (3, 3, 2),
  'T.DIST.2T': (2, 2, -1),
  'T.DIST.RT': (2, 2, -1),
  'T.INV': (2, 2, -1),
  'T.INV.2T': (2, 2, -1),
  'TDIST': (3, 3, -1),
  'F.DIST': (4, 4, 3),
  'F.DIST.RT': (3, 3, -1),
  'F.INV': (3, 3, -1),
  'F.INV.RT': (3, 3, -1),
  'BETA.DIST': (4, 6, 3),
  'BETADIST': (3, 5, -1),
  'BETA.INV': (3, 5, -1),
  'WEIBULL.DIST': (4, 4, 3),
  'HYPGEOM.DIST': (5, 5, 4),
  'HYPGEOMDIST': (4, 4, -1),
  'NEGBINOM.DIST': (4, 4, 3),
  'NEGBINOMDIST': (3, 3, -1),
};

// ------------------------------------------------------------ Grundfunktionen

const _lanczos = [
  0.99999999999980993,
  676.5203681218851,
  -1259.1392167224028,
  771.32342877765313,
  -176.61502916214059,
  12.507343278686905,
  -0.13857109526572012,
  9.9843695780195716e-6,
  1.5056327351493116e-7,
];

/// Natürlicher Logarithmus von |Gamma(x)| (Lanczos, Genauigkeit ca. 1e-15).
double lgammaFn(double x) {
  if (x < 0.5) {
    return math.log(math.pi / math.sin(math.pi * x).abs()) - lgammaFn(1 - x);
  }
  final y = x - 1;
  var a = _lanczos[0];
  final t = y + 7.5;
  for (var i = 1; i < 9; i++) {
    a += _lanczos[i] / (y + i);
  }
  return 0.5 * math.log(2 * math.pi) + (y + 0.5) * math.log(t) - t + math.log(a);
}

/// Gamma-Funktion; bei 0 und negativen ganzen Zahlen nan.
double gammaFn(double x) {
  if (x == x.truncateToDouble()) {
    if (x <= 0) return _nan;
    if (x <= 171) {
      var f = 1.0;
      for (var i = 2; i < x; i++) {
        f *= i;
      }
      return f;
    }
    return _nan;
  }
  final r = math.exp(lgammaFn(x));
  if (x < 0 && x.floor().isOdd) return -r;
  return r;
}

double _log1p(double x) {
  final u = 1 + x;
  if (u == 1) return x;
  return math.log(u) * x / (u - 1);
}

double _expm1(double x) {
  final u = math.exp(x);
  if (u == 1) return x;
  final um1 = u - 1;
  if (um1 == -1) return -1;
  return um1 * x / math.log(u);
}

double _lchoose(num n, num k) => lgammaFn(n + 1.0) - lgammaFn(k + 1.0) - lgammaFn(n - k + 1.0);

double _lbeta(double a, double b) => lgammaFn(a) + lgammaFn(b) - lgammaFn(a + b);

/// Regularisierte untere unvollständige Gammafunktion P(a, x).
double gammaP(double a, double x) {
  if (x <= 0) return 0;
  if (x.isInfinite) return 1;
  if (x < a + 1) return _gser(a, x);
  return 1 - _gcf(a, x);
}

/// Regularisierte obere unvollständige Gammafunktion Q(a, x) = 1 - P(a, x).
double gammaQ(double a, double x) {
  if (x <= 0) return 1;
  if (x.isInfinite) return 0;
  if (x < a + 1) return 1 - _gser(a, x);
  return _gcf(a, x);
}

double _gser(double a, double x) {
  var ap = a;
  var sum = 1 / a;
  var del = sum;
  for (var n = 0; n < 200000; n++) {
    ap += 1;
    del *= x / ap;
    sum += del;
    if (del.abs() < sum.abs() * 1e-17) break;
  }
  return sum * math.exp(-x + a * math.log(x) - lgammaFn(a));
}

double _gcf(double a, double x) {
  const fpmin = 1e-300;
  var b = x + 1 - a;
  var c = 1 / fpmin;
  var d = 1 / b;
  var h = d;
  for (var i = 1; i < 200000; i++) {
    final an = -i * (i - a);
    b += 2;
    d = an * d + b;
    if (d.abs() < fpmin) d = fpmin;
    c = b + an / c;
    if (c.abs() < fpmin) c = fpmin;
    d = 1 / d;
    final del = d * c;
    h *= del;
    if ((del - 1).abs() < 2.5e-16) break;
  }
  return math.exp(-x + a * math.log(x) - lgammaFn(a)) * h;
}

/// Regularisierte unvollständige Betafunktion I_x(a, b).
double betaI(double a, double b, double x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  final bt = math.exp(lgammaFn(a + b) - lgammaFn(a) - lgammaFn(b) + a * math.log(x) + b * _log1p(-x));
  if (x < (a + 1) / (a + b + 2)) return bt * _betacf(a, b, x) / a;
  return 1 - bt * _betacf(b, a, 1 - x) / b;
}

double _betacf(double a, double b, double x) {
  const fpmin = 1e-300;
  final qab = a + b, qap = a + 1, qam = a - 1;
  var c = 1.0;
  var d = 1 - qab * x / qap;
  if (d.abs() < fpmin) d = fpmin;
  d = 1 / d;
  var h = d;
  for (var m = 1; m <= 20000; m++) {
    final m2 = 2 * m;
    var aa = m * (b - m) * x / ((qam + m2) * (a + m2));
    d = 1 + aa * d;
    if (d.abs() < fpmin) d = fpmin;
    c = 1 + aa / c;
    if (c.abs() < fpmin) c = fpmin;
    d = 1 / d;
    h *= d * c;
    aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2));
    d = 1 + aa * d;
    if (d.abs() < fpmin) d = fpmin;
    c = 1 + aa / c;
    if (c.abs() < fpmin) c = fpmin;
    d = 1 / d;
    final del = d * c;
    h *= del;
    if ((del - 1).abs() < 2.5e-16) break;
  }
  return h;
}

/// Sucht x mit f(x) = ziel für eine monotone Funktion f auf [lo, hi].
/// [steigend] gibt die Richtung an; [dehnen] vergrößert hi, bis ziel erreicht ist.
double _solve(double Function(double) f, double ziel, double lo, double hi, {required bool steigend, bool dehnen = false}) {
  if (dehnen) {
    for (var i = 0; i < 2000; i++) {
      final v = f(hi);
      if (steigend ? v >= ziel : v <= ziel) break;
      lo = hi;
      hi *= 2;
    }
  }
  for (var i = 0; i < 400; i++) {
    final mid = lo + (hi - lo) / 2;
    if (mid == lo || mid == hi) break;
    final v = f(mid);
    final tooSmall = steigend ? v < ziel : v > ziel;
    if (tooSmall) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo + (hi - lo) / 2;
}

// --------------------------------------------------------------- Binomial

double _binomPmf(int k, int n, double p) {
  if (p == 0) return k == 0 ? 1 : 0;
  if (p == 1) return k == n ? 1 : 0;
  return math.exp(_lchoose(n, k) + k * math.log(p) + (n - k) * _log1p(-p));
}

double _binomCdf(int k, int n, double p) {
  if (k < 0) return 0;
  if (k >= n) return 1;
  if (p == 0) return 1;
  if (p == 1) return 0;
  return betaI((n - k).toDouble(), k + 1.0, 1 - p);
}

// ------------------------------------------------------------ Student-t

double _tSf(double x, double df) {
  final half = 0.5 * betaI(df / 2, 0.5, df / (df + x * x));
  return x > 0 ? half : 1 - half;
}

double _tCdf(double x, double df) {
  final half = 0.5 * betaI(df / 2, 0.5, df / (df + x * x));
  return x > 0 ? 1 - half : half;
}

/// x > 0 mit P(T > x) = q (0 < q < 0,5).
double _tUpper(double q, double df) =>
    _solve((x) => _tSf(x, df), q, 0, 1, steigend: false, dehnen: true);

/// Quantil der zweiseitigen t-Verteilung, Grundlage von CONFIDENCE.T.
double tInv2T(double p, double df) {
  if (p <= 0 || p > 1 || df < 1) return _nan;
  if (p == 1) return 0;
  return _tUpper(p / 2, df);
}

// ------------------------------------------------------------- Hauptfunktion

/// Wertet eine Verteilungsfunktion aus. [a] enthält die Argumente in
/// Formelreihenfolge (fehlende optionale als null), Wahrheitswerte als 0/1.
double sheetDist(String name, List<double?> a) {
  double g(int i) => a[i]!;
  bool cum(int i) => a[i]! != 0;
  double opt(int i, double def) => i < a.length ? (a[i] ?? def) : def;

  switch (name) {
    case 'BINOM.DIST':
      final k = g(0).truncate(), n = g(1).truncate();
      final p = g(2);
      if (k < 0 || n < 0 || k > n || p < 0 || p > 1) return _nan;
      return cum(3) ? _binomCdf(k, n, p) : _binomPmf(k, n, p);
    case 'BINOM.INV':
      final n = g(0).truncate();
      final p = g(1), alpha = g(2);
      if (n < 0 || p < 0 || p > 1 || alpha < 0 || alpha > 1) return _nan;
      var lo = 0, hi = n;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (_binomCdf(mid, n, p) >= alpha) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      return lo.toDouble();
    case 'BINOM.DIST.RANGE':
      final n = g(0).truncate();
      final p = g(1);
      final s1 = g(2).truncate();
      final s2 = opt(3, g(2)).truncate();
      if (n < 0 || p < 0 || p > 1 || s1 < 0 || s1 > n || s2 < s1 || s2 > n) return _nan;
      if (s1 == s2) return _binomPmf(s1, n, p);
      return _binomCdf(s2, n, p) - _binomCdf(s1 - 1, n, p);
    case 'POISSON.DIST':
      final x = g(0).truncate();
      final m = g(1);
      if (x < 0 || m < 0) return _nan;
      if (m == 0) return cum(2) ? 1 : (x == 0 ? 1 : 0);
      if (cum(2)) return gammaQ(x + 1.0, m);
      return math.exp(-m + x * math.log(m) - lgammaFn(x + 1.0));
    case 'EXPON.DIST':
      final x = g(0), l = g(1);
      if (x < 0 || l <= 0) return _nan;
      return cum(2) ? -_expm1(-l * x) : l * math.exp(-l * x);
    case 'GAMMA.DIST':
      final x = g(0), al = g(1), be = g(2);
      if (x < 0 || al <= 0 || be <= 0) return _nan;
      if (cum(3)) return gammaP(al, x / be);
      if (x == 0) return al < 1 ? _nan : (al == 1 ? 1 / be : 0);
      return math.exp((al - 1) * math.log(x) - x / be - lgammaFn(al) - al * math.log(be));
    case 'GAMMA.INV':
      final p = g(0), al = g(1), be = g(2);
      if (p < 0 || p >= 1 || al <= 0 || be <= 0) return _nan;
      if (p == 0) return 0;
      return be * _solve((x) => gammaP(al, x), p, 0, al + 1, steigend: true, dehnen: true);
    case 'GAMMA':
      return gammaFn(g(0));
    case 'GAMMALN':
      return g(0) <= 0 ? _nan : lgammaFn(g(0));
    case 'CHISQ.DIST':
      final x = g(0);
      final df = g(1).truncate();
      if (x < 0 || df < 1 || df > 1e10) return _nan;
      if (cum(2)) return gammaP(df / 2, x / 2);
      if (x == 0) return df == 1 ? _nan : (df == 2 ? 0.5 : 0);
      return math.exp((df / 2 - 1) * math.log(x) - x / 2 - (df / 2) * math.log(2) - lgammaFn(df / 2));
    case 'CHISQ.DIST.RT':
      final x = g(0);
      final df = g(1).truncate();
      if (x < 0 || df < 1 || df > 1e10) return _nan;
      return gammaQ(df / 2, x / 2);
    case 'CHISQ.INV':
      final p = g(0);
      final df = g(1).truncate();
      if (p < 0 || p >= 1 || df < 1 || df > 1e10) return _nan;
      if (p == 0) return 0;
      return 2 * _solve((x) => gammaP(df / 2, x), p, 0, df / 2 + 1, steigend: true, dehnen: true);
    case 'CHISQ.INV.RT':
      final p = g(0);
      final df = g(1).truncate();
      if (p <= 0 || p > 1 || df < 1 || df > 1e10) return _nan;
      if (p == 1) return 0;
      return 2 * _solve((x) => gammaQ(df / 2, x), p, 0, df / 2 + 1, steigend: false, dehnen: true);
    case 'T.DIST':
      final x = g(0);
      final df = g(1).truncate().toDouble();
      if (df < 1 || df > 1e10) return _nan;
      if (cum(2)) return _tCdf(x, df);
      return math.exp(lgammaFn((df + 1) / 2) - lgammaFn(df / 2) - 0.5 * math.log(df * math.pi) - (df + 1) / 2 * math.log(1 + x * x / df));
    case 'T.DIST.2T':
      final x = g(0);
      final df = g(1).truncate().toDouble();
      if (x < 0 || df < 1 || df > 1e10) return _nan;
      return betaI(df / 2, 0.5, df / (df + x * x));
    case 'T.DIST.RT':
      final df = g(1).truncate().toDouble();
      if (df < 1 || df > 1e10) return _nan;
      return _tSf(g(0), df);
    case 'T.INV':
      final p = g(0);
      final df = g(1).truncate().toDouble();
      if (p <= 0 || p >= 1 || df < 1 || df > 1e10) return _nan;
      if (p == 0.5) return 0;
      return p < 0.5 ? -_tUpper(p, df) : _tUpper(1 - p, df);
    case 'T.INV.2T':
      final df = g(1).truncate().toDouble();
      if (df > 1e10) return _nan;
      return tInv2T(g(0), df);
    case 'TDIST':
      final x = g(0);
      final df = g(1).truncate().toDouble();
      final tails = g(2).truncate();
      if (x < 0 || df < 1 || df > 1e10 || (tails != 1 && tails != 2)) return _nan;
      final two = betaI(df / 2, 0.5, df / (df + x * x));
      return tails == 2 ? two : two / 2;
    case 'F.DIST':
      final x = g(0);
      final d1 = g(1).truncate().toDouble(), d2 = g(2).truncate().toDouble();
      if (x < 0 || d1 < 1 || d2 < 1 || d1 > 1e10 || d2 > 1e10) return _nan;
      if (cum(3)) return x == 0 ? 0 : betaI(d1 / 2, d2 / 2, d1 * x / (d1 * x + d2));
      if (x == 0) return d1 < 2 ? _nan : (d1 == 2 ? 1 : 0);
      return math.exp(0.5 * (d1 * math.log(d1 * x) + d2 * math.log(d2) - (d1 + d2) * math.log(d1 * x + d2)) - math.log(x) - _lbeta(d1 / 2, d2 / 2));
    case 'F.DIST.RT':
      final x = g(0);
      final d1 = g(1).truncate().toDouble(), d2 = g(2).truncate().toDouble();
      if (x < 0 || d1 < 1 || d2 < 1 || d1 > 1e10 || d2 > 1e10) return _nan;
      return betaI(d2 / 2, d1 / 2, d2 / (d2 + d1 * x));
    case 'F.INV':
      final p = g(0);
      final d1 = g(1).truncate().toDouble(), d2 = g(2).truncate().toDouble();
      if (p < 0 || p >= 1 || d1 < 1 || d2 < 1 || d1 > 1e10 || d2 > 1e10) return _nan;
      if (p == 0) return 0;
      return _solve((x) => betaI(d1 / 2, d2 / 2, d1 * x / (d1 * x + d2)), p, 0, 1, steigend: true, dehnen: true);
    case 'F.INV.RT':
      final p = g(0);
      final d1 = g(1).truncate().toDouble(), d2 = g(2).truncate().toDouble();
      if (p <= 0 || p > 1 || d1 < 1 || d2 < 1 || d1 > 1e10 || d2 > 1e10) return _nan;
      if (p == 1) return 0;
      return _solve((x) => betaI(d2 / 2, d1 / 2, d2 / (d2 + d1 * x)), p, 0, 1, steigend: false, dehnen: true);
    case 'BETA.DIST' || 'BETADIST':
      final isNew = name == 'BETA.DIST';
      final x = g(0), al = g(1), be = g(2);
      final lo = opt(isNew ? 4 : 3, 0), hi = opt(isNew ? 5 : 4, 1);
      if (al <= 0 || be <= 0 || x < lo || x > hi || lo == hi) return _nan;
      final z = (x - lo) / (hi - lo);
      if (!isNew || cum(3)) return betaI(al, be, z);
      if (z == 0) return al < 1 ? _nan : (al == 1 ? be / (hi - lo) : 0);
      if (z == 1) return be < 1 ? _nan : (be == 1 ? al / (hi - lo) : 0);
      return math.exp((al - 1) * math.log(z) + (be - 1) * math.log(1 - z) - _lbeta(al, be)) / (hi - lo);
    case 'BETA.INV':
      final p = g(0), al = g(1), be = g(2);
      final lo = opt(3, 0), hi = opt(4, 1);
      if (p <= 0 || p > 1 || al <= 0 || be <= 0 || lo >= hi) return _nan;
      if (p == 1) return hi;
      final z = _solve((x) => betaI(al, be, x), p, 0, 1, steigend: true);
      return lo + z * (hi - lo);
    case 'WEIBULL.DIST':
      final x = g(0), al = g(1), be = g(2);
      if (x < 0 || al <= 0 || be <= 0) return _nan;
      final t = math.pow(x / be, al).toDouble();
      if (cum(3)) return -_expm1(-t);
      if (x == 0) return al < 1 ? _nan : (al == 1 ? 1 / be : 0);
      return al / be * math.pow(x / be, al - 1) * math.exp(-t);
    case 'HYPGEOM.DIST' || 'HYPGEOMDIST':
      final s = g(0).truncate(), n = g(1).truncate();
      final kk = g(2).truncate(), nn = g(3).truncate();
      final cumul = name == 'HYPGEOM.DIST' && cum(4);
      if (nn <= 0 || n < 0 || n > nn || kk < 0 || kk > nn) return _nan;
      final minS = math.max(0, n - nn + kk);
      final maxS = math.min(n, kk);
      if (s < minS || s > maxS) return _nan;
      double pmf(int i) => math.exp(_lchoose(kk, i) + _lchoose(nn - kk, n - i) - _lchoose(nn, n));
      if (!cumul) return pmf(s);
      var sum = 0.0;
      for (var i = minS; i <= s; i++) {
        sum += pmf(i);
      }
      return sum > 1 ? 1.0 : sum;
    case 'NEGBINOM.DIST' || 'NEGBINOMDIST':
      final f = g(0).truncate(), s = g(1).truncate();
      final p = g(2);
      final cumul = name == 'NEGBINOM.DIST' && cum(3);
      if (f < 0 || s < 1 || p < 0 || p > 1) return _nan;
      if (cumul) {
        if (p == 0) return 0;
        if (p == 1) return 1;
        return betaI(s.toDouble(), f + 1.0, p);
      }
      if (p == 0) return 0;
      if (p == 1) return f == 0 ? 1 : 0;
      return math.exp(lgammaFn(f + s.toDouble()) - lgammaFn(s.toDouble()) - lgammaFn(f + 1.0) + s * math.log(p) + f * _log1p(-p));
  }
  return _nan;
}
