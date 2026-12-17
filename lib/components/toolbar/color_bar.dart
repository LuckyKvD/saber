import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/toolbar/color_option.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

typedef NamedColor = ({String name, Color color});

class ColorBar extends StatefulWidget {
  const new({
    super.key,
    required this.axis,
    required this.setColor,
    required this.currentColor,
    required this.invert,
  });

  final Axis axis;
  final ValueChanged<Color> setColor;
  final Color? currentColor;
  final bool invert;

  static List<NamedColor> get colorPresets =>
      stows.preferGreyscale.value ? greyScaleColorOptions : normalColorOptions;
  static final List<NamedColor> normalColorOptions = [
    (name: t.editor.colors.black, color: Colors.black),
    (name: t.editor.colors.red, color: Colors.red),
    (name: t.editor.colors.orange, color: Colors.orange),
    (name: t.editor.colors.yellow, color: Colors.yellow),
    (name: t.editor.colors.green, color: Colors.green),
    (name: t.editor.colors.cyan, color: Colors.cyan),
    (name: t.editor.colors.blue, color: Colors.blue),
    (name: t.editor.colors.purple, color: Colors.purple),
    (name: t.editor.colors.pink, color: Colors.pink),
    (name: t.editor.colors.white, color: Colors.white),
    ..._pastelColorOptions,
  ];
  static final List<NamedColor> _pastelColorOptions = [
    (
      name: t.editor.colors.pastelRed,
      color: const Color.fromRGBO(255, 173, 173, 1),
    ),
    (
      name: t.editor.colors.pastelOrange,
      color: const Color.fromRGBO(255, 214, 165, 1),
    ),
    (
      name: t.editor.colors.pastelYellow,
      color: const Color.fromRGBO(253, 255, 182, 1),
    ),
    (
      name: t.editor.colors.pastelGreen,
      color: const Color.fromRGBO(202, 255, 191, 1),
    ),
    (
      name: t.editor.colors.pastelCyan,
      color: const Color.fromRGBO(155, 246, 255, 1),
    ),
    (
      name: t.editor.colors.pastelBlue,
      color: const Color.fromRGBO(160, 196, 255, 1),
    ),
    (
      name: t.editor.colors.pastelPurple,
      color: const Color.fromRGBO(189, 178, 255, 1),
    ),
    (
      name: t.editor.colors.pastelPink,
      color: const Color.fromRGBO(255, 198, 255, 1),
    ),
  ];
  static final List<NamedColor> greyScaleColorOptions = [
    (name: t.editor.colors.black, color: Colors.black),
    (name: t.editor.colors.darkGrey, color: Colors.grey[800] ?? Colors.black54),
    (name: t.editor.colors.grey, color: Colors.grey),
    (
      name: t.editor.colors.lightGrey,
      color: Colors.grey[200] ?? Colors.black12,
    ),
    (name: t.editor.colors.white, color: Colors.white),
  ];
  static final List<NamedColor> _allColors = [
    ...normalColorOptions,
    ...greyScaleColorOptions,
  ];
  static String findColorName(Color searchColor) {
    for (final namedColor in _allColors) {
      if (namedColor.color == searchColor) {
        return namedColor.name;
      }
    }
    return describeColor(searchColor);
  }

  @visibleForTesting
  static String describeColor(Color color) {
    final hsl = HSLColor.fromColor(color);

    final String hueName;
    if (hsl.saturation < 0.1 || hsl.lightness < 0.05 || hsl.lightness > 0.95) {
      hueName = t.editor.colors.grey.toLowerCase();
    } else {
      hueName = switch (hsl.hue) {
        < 10 => t.editor.colors.red.toLowerCase(),
        < 35 => t.editor.colors.orange.toLowerCase(),
        < 70 => t.editor.colors.yellow.toLowerCase(),
        < 150 => t.editor.colors.green.toLowerCase(),
        < 200 => t.editor.colors.cyan.toLowerCase(),
        < 250 => t.editor.colors.blue.toLowerCase(),
        < 285 => t.editor.colors.purple.toLowerCase(),
        < 340 => t.editor.colors.pink.toLowerCase(),
        _ => t.editor.colors.red.toLowerCase(),
      };
    }

    final lightnessName = switch (hsl.lightness) {
      < 0.35 => t.editor.colors.dark,
      < 0.65 => null,
      _ => t.editor.colors.light,
    };

    if (lightnessName == null) {
      return t.editor.colors.customHue(h: hueName);
    } else {
      return t.editor.colors.customBrightnessHue(b: lightnessName, h: hueName);
    }
  }

  /// Returns whether the color is now pinned.
  static bool toggleColorPinned(String colorString) {
    if (stows.pinnedColors.value.contains(colorString)) {
      stows.pinnedColors.value.remove(colorString);
      stows.recentColorsChronological.value.remove(colorString);
      stows.recentColorsPositioned.value.remove(colorString);
      if (stows.recentColorsChronological.value.length >=
          stows.recentColorsLength.value) {
        // if full, replace oldest
        final oldestColor = stows.recentColorsChronological.value.removeAt(0);
        stows.recentColorsChronological.value.add(colorString);
        final int oldestColorPosition = stows.recentColorsPositioned.value
            .indexOf(oldestColor);
        stows.recentColorsPositioned.value[oldestColorPosition] = colorString;
      } else {
        // not full, add to end
        stows.recentColorsChronological.value.add(colorString);
        stows.recentColorsPositioned.value.insert(0, colorString);
      }
      return false;
    } else {
      // add to pinned and remove from recent colors
      stows.pinnedColors.value.add(colorString);
      stows.recentColorsChronological.value.remove(colorString);
      stows.recentColorsPositioned.value.remove(colorString);
      return true;
    }
  }

  @override
  State<ColorBar> createState() => _ColorBarState();
}

class _ColorBarState extends State<ColorBar> {
  static var pickedColor = const Color.fromRGBO(255, 0, 0, 1);

  /// Feder: Wie viele zuletzt benutzte Farben in der schmalen Leiste stehen.
  static const _quickRecentCount = 4;

  Widget _dot(Color color) {
    final colorScheme = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withInversion(widget.invert),
        shape: .circle,
        border: Border.all(
          color: colorScheme.onSurface.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
    );
  }

  bool _isCurrent(Color color) =>
      widget.currentColor?.withAlpha(255).toARGB32() == color.toARGB32();

  ColorOption _option(
    Color color, {
    VoidCallback? afterTap,
    VoidCallback? onLongPress,
  }) {
    return ColorOption(
      isSelected: _isCurrent(color),
      enabled: widget.currentColor != null,
      onTap: () {
        widget.setColor(color);
        afterTap?.call();
      },
      onLongPress: onLongPress,
      tooltip: ColorBar.findColorName(color),
      child: _dot(color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);

    final recent = [
      for (final c in stows.recentColorsChronological.value.reversed.take(
        _quickRecentCount,
      ))
        c,
    ];

    final children = <Widget>[
      // angeheftete Farben
      for (final colorString in stows.pinnedColors.value)
        _option(
          Color(int.parse(colorString)),
          onLongPress: () =>
              setState(() => ColorBar.toggleColorPinned(colorString)),
        ),
      if (stows.pinnedColors.value.isNotEmpty)
        const SizedBox(width: 6, height: 6),

      // zuletzt benutzte Farben (nur die letzten paar)
      for (final colorString in recent)
        _option(
          Color(int.parse(colorString)),
          onLongPress: () =>
              setState(() => ColorBar.toggleColorPinned(colorString)),
        ),
      for (int i = recent.length; i < _quickRecentCount; ++i)
        ColorOption(
          isSelected: false,
          enabled: widget.currentColor != null,
          onTap: null,
          tooltip: null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.transparent,
              shape: .circle,
              border: Border.all(
                color: colorScheme.onSurface.withValues(alpha: 0.2),
                width: 1,
              ),
            ),
          ),
        ),

      const SizedBox(width: 6, height: 6),

      // alle weiteren Farben
      ColorOption(
        isSelected: false,
        enabled: widget.currentColor != null,
        onTap: () => _openPalette(context),
        tooltip: 'Alle Farben',
        child: const Center(child: Icon(Icons.palette_outlined, size: 18)),
      ),
    ];

    return Center(
      child: Padding(
        padding: const .symmetric(horizontal: 8, vertical: 2),
        child: SingleChildScrollView(
          scrollDirection: widget.axis,
          child: Flex(direction: widget.axis, children: children),
        ),
      ),
    );
  }

  /// Feder: Fenster mit allen Farben (angeheftet, zuletzt, Vorgaben, frei wählbar).
  Future<void> _openPalette(BuildContext context) {
    return showDialog<void>(useRootNavigator: false, 
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          void close() => Navigator.of(dialogContext).pop();
          Widget section(String title, List<Widget> items) {
            if (items.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const .only(bottom: 12),
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Padding(
                    padding: const .only(left: 4, bottom: 6),
                    child: Text(
                      title,
                      style: Theme.of(dialogContext).textTheme.labelLarge,
                    ),
                  ),
                  Wrap(spacing: 4, runSpacing: 8, children: items),
                ],
              ),
            );
          }

          return Dialog(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: const .all(16),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .start,
                  children: [
                    section('Angeheftet (lange drücken zum Lösen)', [
                      for (final c in stows.pinnedColors.value)
                        _option(
                          Color(int.parse(c)),
                          afterTap: close,
                          onLongPress: () => setDialogState(
                            () => ColorBar.toggleColorPinned(c),
                          ),
                        ),
                    ]),
                    section('Zuletzt benutzt (lange drücken zum Anheften)', [
                      for (final c
                          in stows.recentColorsPositioned.value.reversed)
                        _option(
                          Color(int.parse(c)),
                          afterTap: close,
                          onLongPress: () => setDialogState(
                            () => ColorBar.toggleColorPinned(c),
                          ),
                        ),
                    ]),
                    section('Farben', [
                      ColorOption(
                        isSelected: _isCurrent(pickedColor),
                        enabled: true,
                        onTap: () {
                          close();
                          openColorPicker(context);
                        },
                        tooltip: t.editor.colors.colorPicker,
                        child: const Center(
                          child: FaIcon(FontAwesomeIcons.droplet, size: 16),
                        ),
                      ),
                      for (final namedColor in ColorBar.colorPresets)
                        _option(namedColor.color, afterTap: close),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void openColorPicker(BuildContext context) async {
    final bool? confirmChange = await showDialog(useRootNavigator: false, 
      context: context,
      builder: (BuildContext context) => _colorPickerDialog(context),
    );
    if (confirmChange ?? false) {
      widget.setColor(pickedColor.withInversion(widget.invert));
    }
  }

  Widget _colorPickerDialog(BuildContext context) => AdaptiveAlertDialog(
    title: Text(t.settings.accentColorPicker.pickAColor),
    content: SingleChildScrollView(
      child: ColorPicker(
        color: pickedColor,
        pickersEnabled: const {ColorPickerType.wheel: true},
        onColorChanged: (Color color) {
          pickedColor = color;
        },
      ),
    ),
    actions: [
      CupertinoDialogAction(
        child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        onPressed: () {
          Navigator.of(context).pop(true);
        },
      ),
    ],
  );
}
