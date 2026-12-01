import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/prefs.dart';

class const SyncingButton({super.key, final Color? color}) extends HookWidget {
  /// The number of files transferred this session.
  static final filesTransferred = ValueNotifier(0);

  static var _counting = false;

  /// Zählt Übertragungen genau einmal (nicht pro Widget-Instanz) und nie
  /// während des Bauens eines Widgets.
  static void _ensureCounting() {
    if (_counting) return;
    _counting = true;
    syncer.downloader.transferStream.listen((_) => filesTransferred.value++);
    syncer.uploader.transferStream.listen((_) => filesTransferred.value++);
  }

  /// Whether to force the button to look tappable (for screenshots).
  @visibleForTesting
  static var debugForceButtonActive = false;

  /// Returns a value between 0-1 representing the progress of the sync,
  /// or null if we're still refreshing.
  double? getPercentage() {
    if (syncer.downloader.isRefreshing || syncer.uploader.isRefreshing) {
      return null;
    }
    final pending = syncer.downloader.numPending + syncer.uploader.numPending;
    return (0.2 + filesTransferred.value) /
        (0.2 + filesTransferred.value + pending);
  }

  void onPressed() {
    assert(stows.loggedIn);

    // Don't refresh if we're already refreshing.
    if (syncer.downloader.isRefreshing || syncer.uploader.isRefreshing) return;

    // Reset progress indicator (nur wenn nichts mehr ansteht, sonst
    // verschwindet die Fortschrittsanzeige mitten im Sync)
    if (syncer.downloader.numPending + syncer.uploader.numPending == 0) {
      filesTransferred.value = 0;
    }

    syncer.downloader.refresh();
    syncer.uploader.refresh();
  }

  @override
  Widget build(BuildContext context) {
    useListenable(filesTransferred);

    useStream(syncer.downloader.queueStream);
    useStream(syncer.uploader.queueStream);

    useEffect(() {
      _ensureCounting();
      return null;
    }, const []);

    useOnListenableChange(stows.username, () {
      // Reset count when the username changes
      filesTransferred.value = 0;
    });

    final percentage = getPercentage();
    final pending = syncer.downloader.numPending + syncer.uploader.numPending;
    final syncing = stows.loggedIn && (percentage == null || percentage < 1);
    // Feder: Prozentzahl neben dem Sync-Symbol, solange synchronisiert wird.
    final label = percentage == null
        ? '…'
        : '${(percentage * 100).floor()} % · $pending offen';

    final button = IconButton(
      color: color,
      onPressed: stows.loggedIn
          ? onPressed
          : (debugForceButtonActive ? () {} : null),
      padding: const .all(4),
      constraints: const BoxConstraints(
        minWidth: kMinInteractiveDimension,
        minHeight: kMinInteractiveDimension,
      ),
      icon: Stack(
        alignment: .center,
        children: [
          Positioned.fill(
            child: AnimatedOpacity(
              opacity: (stows.loggedIn && (percentage ?? 0) < 1) ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: _AnimatedCircularProgressIndicator(
                duration: const Duration(milliseconds: 200),
                percentage: percentage,
                color: color,
              ),
            ),
          ),
          const Padding(
            padding: .all(4),
            child: AspectRatio(
              aspectRatio: 1,
              child: AdaptiveIcon(
                icon: Icons.sync,
                cupertinoIcon: CupertinoIcons.arrow_2_circlepath,
              ),
            ),
          ),
        ],
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (syncing)
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
          ),
        button,
      ],
    );
  }
}

class _AnimatedCircularProgressIndicator extends ImplicitlyAnimatedWidget {
  const new({required super.duration, required this.percentage, this.color});

  final double? percentage;
  final Color? color;

  @override
  ImplicitlyAnimatedWidgetState<ImplicitlyAnimatedWidget> createState() =>
      _AnimatedCircularProgressIndicatorState();
}

class _AnimatedCircularProgressIndicatorState
    extends AnimatedWidgetBaseState<_AnimatedCircularProgressIndicator> {
  Tween<double>? _valueTween;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _valueTween = visitor(
      _valueTween,
      widget.percentage ?? 0.0,
      (dynamic value) => Tween<double>(begin: (value ?? 0.0) as double),
    ) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    double? percentage = _valueTween?.evaluate(animation);
    if (percentage == 0 && widget.percentage == null) {
      percentage = null;
    }
    return CircularProgressIndicator(
      semanticsLabel: 'Syncing progress',
      value: percentage,
      color: widget.color,
    );
  }
}
