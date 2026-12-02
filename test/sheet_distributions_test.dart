import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Erwartungswerte: LibreOffice (Referenzrechnung der Testliste), die
/// Bereichsfunktion BINOM.DIST.RANGE mit SciPy; Fehlerfälle nach Excel-Doku.
void main() {
  final fall = <(String, Object)>[
    ('BINOM.DIST(3,10,0.4,TRUE)', 0.3822806016),
    ('BINOM.DIST(3,10,0.4,FALSE)', 0.214990848),
    ('BINOM.DIST(0,10,0.4,FALSE)', 0.0060466176),
    ('BINOM.DIST(10,10,0.4,TRUE)', 1),
    ('BINOM.DIST(3.9,10,0.4,TRUE)', 0.3822806016),
    ('BINOM.DIST(11,10,0.4,TRUE)', SheetError.number),
    ('BINOM.DIST(2,5,1,FALSE)', 0),
    ('BINOM.DIST(5,5,1,FALSE)', 1),
    ('BINOMDIST(3,10,0.4,TRUE)', 0.3822806016),
    ('BINOM.DIST(500,1000,0.5,TRUE)', 0.512612509089179),
    ('BINOM.INV(10,0.4,0.5)', 4),
    ('BINOM.INV(100,0.5,0.9)', 56),
    ('CRITBINOM(10,0.4,0.95)', 7),
    ('BINOM.INV(10,0.4,0)', 0),
    ('BINOM.INV(10,0.4,1)', 10),
    ('POISSON.DIST(3,2.5,TRUE)', 0.757576133133066),
    ('POISSON.DIST(3,2.5,FALSE)', 0.213763017249736),
    ('POISSON(5,4,TRUE)', 0.785130387030405),
    ('POISSON.DIST(40,30,TRUE)', 0.967690425834126),
    ('EXPON.DIST(1.5,0.8,TRUE)', 0.698805788087798),
    ('EXPON.DIST(1.5,0.8,FALSE)', 0.240955369529762),
    ('EXPONDIST(2,1,TRUE)', 0.864664716763387),
    ('EXPON.DIST(0,2,FALSE)', 2),
    ('GAMMA.DIST(5,3,2,TRUE)', 0.456186884116671),
    ('GAMMA.DIST(5,3,2,FALSE)', 0.128257810349842),
    ('GAMMADIST(2,1.5,1,TRUE)', 0.73853587005089),
    ('GAMMA.DIST(0,3,2,TRUE)', 0),
    ('GAMMA.INV(0.7,3,2)', 7.23113533173198),
    ('GAMMAINV(0.5,2,1)', 1.67834699001666),
    ('GAMMA.INV(0,3,2)', 0),
    ('GAMMA.INV(1,3,2)', SheetError.number),
    ('GAMMA(5)', 24),
    ('GAMMA(0.5)', 1.77245385090552),
    ('GAMMA(-1.5)', 2.36327180120735),
    ('GAMMA(0)', SheetError.number),
    ('GAMMA(-2)', SheetError.number),
    ('GAMMA(171)', 7.257415615308e+306),
    ('GAMMALN(10)', 12.8018274800815),
    ('GAMMALN.PRECISE(3.5)', 1.20097360234707),
    ('GAMMALN(0)', SheetError.number),
    ('GAMMALN(0.5)', 0.5723649429247),
    ('CHISQ.DIST(3,4,TRUE)', 0.442174599628925),
    ('CHISQ.DIST(3,4,FALSE)', 0.167347620111322),
    ('CHISQ.DIST.RT(3,4)', 0.557825400371075),
    ('CHISQ.INV(0.9,4)', 7.77944033973486),
    ('CHISQ.INV.RT(0.05,4)', 9.48772903678116),
    ('CHIDIST(3,4)', 0.557825400371075),
    ('CHIINV(0.05,4)', 9.48772903678116),
    ('CHISQ.DIST(0,4,FALSE)', 0),
    ('CHISQ.INV(0,4)', 0),
    ('CHISQ.INV(1,4)', SheetError.number),
    ('CHISQ.INV.RT(1,4)', 0),
    ('CHISQ.INV.RT(0,4)', SheetError.number),
    ('CHISQ.DIST(3,0,TRUE)', SheetError.number),
    ('CHISQ.DIST(3,4.9,TRUE)', 0.442174599628925),
    ('CHISQ.DIST.RT(-1,4)', SheetError.number),
    ('T.DIST(1.5,10,TRUE)', 0.91774633677728),
    ('T.DIST(-1.5,10,TRUE)', 0.0822536632227202),
    ('T.DIST(1.5,10,FALSE)', 0.127444794287092),
    ('T.DIST(0,1,TRUE)', 0.5),
    ('T.DIST(1,1,TRUE)', 0.75),
    ('T.DIST(2,0,TRUE)', SheetError.number),
    ('T.DIST.2T(2,12)', 0.068655014038086),
    ('T.DIST.2T(-2,12)', SheetError.number),
    ('T.DIST.RT(2,12)', 0.034327507019043),
    ('T.DIST.RT(-2,12)', 0.965672492980957),
    ('T.INV(0.95,10)', 1.81246112281168),
    ('T.INV(0.3,5)', -0.55942964446936),
    ('T.INV(0.5,5)', 0),
    ('T.INV(1,5)', SheetError.number),
    ('T.INV.2T(0.05,12)', 2.17881282966723),
    ('T.INV.2T(1,12)', 0),
    ('TDIST(2,12,1)', 0.034327507019043),
    ('TDIST(2,12,2)', 0.068655014038086),
    ('TDIST(-2,12,2)', SheetError.number),
    ('TDIST(2,12,3)', SheetError.number),
    ('TINV(0.05,12)', 2.17881282966723),
    ('F.DIST(2.5,4,10,TRUE)', 0.890625),
    ('F.DIST(2.5,4,10,FALSE)', 0.09375),
    ('F.DIST.RT(2.5,4,10)', 0.109375),
    ('F.INV(0.95,4,10)', 3.47804969076523),
    ('F.INV.RT(0.05,4,10)', 3.47804969076523),
    ('FDIST(2.5,4,10)', 0.109375),
    ('FINV(0.05,4,10)', 3.47804969076523),
    ('F.DIST(0,4,10,TRUE)', 0),
    ('F.DIST(-1,4,10,TRUE)', SheetError.number),
    ('BETA.DIST(0.4,2,3,TRUE)', 0.5248),
    ('BETA.DIST(0.4,2,3,FALSE)', 1.728),
    ('BETA.DIST(2,2,3,TRUE,1,3)', 0.6875),
    ('BETADIST(0.4,2,3)', 0.5248),
    ('BETADIST(2,2,3,1,3)', 0.6875),
    ('BETA.INV(0.6,2,3)', 0.444500002083767),
    ('BETAINV(0.6,2,3)', 0.444500002083767),
    ('BETA.INV(0.6,2,3,1,3)', 1.88900000416753),
    ('BETA.INV(0,2,3)', 0),
    ('BETA.INV(1,2,3)', 1),
    ('BETA.DIST(1.5,2,3,TRUE)', SheetError.number),
    ('BETA.DIST(0,1,1,FALSE)', 1),
    ('LOGNORM.DIST(4,3.5,1.2,TRUE)', 0.0390835557068005),
    ('LOGNORM.DIST(4,3.5,1.2,FALSE)', 0.0176175966818192),
    ('LOGNORMDIST(4,3.5,1.2)', 0.0390835557068005),
    ('LOGNORM.INV(0.9,3.5,1.2)', 154.140092222556),
    ('LOGINV(0.9,3.5,1.2)', 154.140092222556),
    ('LOGNORM.DIST(0,1,1,TRUE)', 0),
    ('WEIBULL.DIST(105,20,100,TRUE)', 0.929581390069277),
    ('WEIBULL.DIST(105,20,100,FALSE)', 0.0355888640245043),
    ('WEIBULL(2,1.5,3,TRUE)', 0.419770204025327),
    ('WEIBULL.DIST(0,2,3,FALSE)', 0),
    ('WEIBULL.DIST(0,1,3,FALSE)', 0.333333333333333),
    ('HYPGEOM.DIST(1,4,8,20,TRUE)', 0.465428276573787),
    ('HYPGEOM.DIST(1,4,8,20,FALSE)', 0.363261093911249),
    ('HYPGEOMDIST(1,4,8,20)', 0.363261093911249),
    ('HYPGEOM.DIST(5,4,8,20,TRUE)', SheetError.number),
    ('NEGBINOM.DIST(10,5,0.25,TRUE)', 0.313514058478177),
    ('NEGBINOM.DIST(10,5,0.25,FALSE)', 0.0550486603751779),
    ('NEGBINOMDIST(10,5,0.25)', 0.0550486603751779),
    ('NEGBINOM.DIST(0,1,0.5,FALSE)', 0.5),
    ('NEGBINOM.DIST(3,0,0.5,FALSE)', SheetError.number),
    ('NEGBINOM.DIST(3,2,1,FALSE)', 0),
    ('CONFIDENCE.NORM(0.05,2.5,50)', 0.692951912174839),
    ('CONFIDENCE(0.05,2.5,50)', 0.692951912174839),
    ('CONFIDENCE.T(0.05,2.5,50)', 0.710492138739324),
    ('CONFIDENCE.T(0.05,2.5,1)', SheetError.div0),
    ('CONFIDENCE.NORM(0.05,2.5,0)', SheetError.number),
    ('BINOM.DIST.RANGE(10,0.4,2,5)', 0.7874039808),
    ('BINOM.DIST.RANGE(10,0.4,3)', 0.21499084799999976),
  ];

  test('Verteilungsfunktionen stimmen mit den Referenzwerten überein', () {
    final w = Workbook();
    final fehler = <String>[];
    for (final (src, erwartet) in fall) {
      final node = FormulaParser.parse(src, english: true);
      w.setInput(0, 0, 0, '=${formulaText(node)}');
      final ist = w.valueAt(0, 0, 0);
      if (erwartet is SheetError) {
        if (ist != erwartet) fehler.add('$src: erwartet $erwartet, erhalten $ist');
      } else {
        final e = (erwartet as num).toDouble();
        if (ist is! num || (ist.toDouble() - e).abs() > math.max(1e-9, e.abs() * 1e-9)) {
          fehler.add('$src: erwartet $e, erhalten $ist');
        }
      }
    }
    expect(fehler, isEmpty, reason: fehler.join('\n'));
  });

  test('deutsche Namen und Schreibweisen', () {
    final w = Workbook();
    double f(String s) {
      w.setInput(0, 0, 0, s);
      return (w.valueAt(0, 0, 0) as num).toDouble();
    }

    expect(f('=BINOM.VERT(3;10;0,4;WAHR)'), closeTo(0.3822806016, 1e-12));
    expect(f('=BINOM.VERT(3;10;0,4;FALSCH)'), closeTo(0.214990848, 1e-12));
    expect(f('=KRITBINOM(10;0,4;0,95)'), 7);
    expect(f('=CHIQU.VERT.RE(3;4)'), closeTo(0.557825400371075, 1e-12));
    expect(f('=CHIVERT(3;4)'), closeTo(0.557825400371075, 1e-12));
    expect(f('=T.INV.2S(0,05;12)'), closeTo(2.17881282966723, 1e-9));
    expect(f('=TINV(0,05;12)'), closeTo(2.17881282966723, 1e-9));
    expect(f('=T.VERT.2S(2;12)'), closeTo(0.068655014038086, 1e-12));
    expect(f('=F.VERT.RE(2,5;4;10)'), closeTo(0.109375, 1e-12));
    expect(f('=POISSON(5;4;WAHR)'), closeTo(0.785130387030405, 1e-12));
    expect(f('=KONFIDENZ.NORM(0,05;2,5;50)'), closeTo(0.692951912174839, 1e-9));
    expect(f('=GAMMA(5)'), 24);
  });
}
