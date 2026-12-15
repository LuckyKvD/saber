import 'dart:ui';

/// Größenfaktor der schwebenden Knöpfe: Auf dem Handy 1,0, auf Tablets 1,2 (ca. 20 % größer).
double federButtonScale(Size screen) => screen.shortestSide >= 520 ? 1.2 : 1.0;
