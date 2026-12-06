import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/credits.dart';
import 'package:saber/data/prefs.dart';

/// Kurze Einblendung beim Start: Feder, Fork von Saber, Urheber und Mitwirkende.
/// Die volle Einblendung kommt nur einmal am Tag; sonst erscheint nur Logo und Name, solange die
/// Entsperrung läuft, und verschwindet sofort danach. Per Tipp lässt sie sich jederzeit schließen.
class FederSplash extends StatefulWidget {
  const new({super.key, required this.child});

  final Widget child;

  static var _shown = false;

  @override
  State<FederSplash> createState() => _FederSplashState();
}

class _FederSplashState extends State<FederSplash> {
  var visible = false;
  var compact = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    if (FederSplash._shown) return;
    FederSplash._shown = true;
    final n = DateTime.now();
    final today = '${n.year}-${n.month}-${n.day}';
    compact = stows.splashDay.value == today;
    stows.splashDay.value = today;
    if (AppLock.isLocked.value) {
      // Bleibt stehen, bis entsperrt ist, danach sofort weg.
      visible = true;
      AppLock.isLocked.addListener(_onLockChanged);
    } else if (!compact) {
      visible = true;
      timer = Timer(const Duration(milliseconds: 3000), _hide);
    }
  }

  void _onLockChanged() {
    if (AppLock.isLocked.value) return;
    AppLock.isLocked.removeListener(_onLockChanged);
    timer?.cancel();
    timer = Timer(compact ? Duration.zero : const Duration(milliseconds: 600), _hide);
  }

  void _hide() {
    if (mounted && visible) setState(() => visible = false);
  }

  @override
  void dispose() {
    AppLock.isLocked.removeListener(_onLockChanged);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !visible,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: GestureDetector(
                onTap: _hide,
                child: _SplashContent(compact: compact),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SplashContent extends StatelessWidget {
  const _SplashContent({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFE3B84B);
    const textStyle = TextStyle(
      color: Color(0xFFD9DFEA),
      fontSize: 16,
      height: 1.5,
      decoration: TextDecoration.none,
      fontWeight: FontWeight.w400,
    );
    return ColoredBox(
      color: const Color(0xFF0B1A33),
      child: Directionality(
        textDirection: TextDirection.ltr,
        // Weiter oben, damit der Fingerabdruck-Dialog nichts verdeckt.
        child: Align(
          alignment: const Alignment(0, -0.75),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset('assets/icon/icon.svg', width: 140, height: 140),
                const SizedBox(height: 20),
                const Text(
                  'Feder',
                  style: TextStyle(
                    color: gold,
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.none,
                  ),
                ),
                if (compact) const SizedBox.shrink() else ...[
                const SizedBox(height: 4),
                const Text(
                  'Ein Fork von Saber',
                  style: textStyle,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Saber von Adil Hanney und allen Mitwirkenden\nMit großem Dank an das Saber-Team',
                  style: textStyle,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Idee & Veränderung: LuckyKvD\nAusführung: Claude',
                  style: TextStyle(
                    color: gold,
                    fontSize: 16,
                    height: 1.5,
                    decoration: TextDecoration.none,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                for (final c in federCredits)
                  Text(
                    '${c.name} · ${c.license}',
                    style: const TextStyle(
                      color: Color(0xFF8E9BB5),
                      fontSize: 12,
                      height: 1.35,
                      decoration: TextDecoration.none,
                      fontWeight: FontWeight.w400,
                    ),
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 14),
                const Text(
                  String.fromEnvironment(
                    'FEDER_BUILD',
                    defaultValue: 'lokaler Build',
                  ),
                  style: TextStyle(
                    color: Color(0xFF8E9BB5),
                    fontSize: 14,
                    decoration: TextDecoration.none,
                    fontWeight: FontWeight.w400,
                  ),
                  textAlign: TextAlign.center,
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
