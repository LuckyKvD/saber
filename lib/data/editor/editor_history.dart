import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/page.dart';
import 'package:sbn/canvas_background_pattern.dart';
import 'package:sbn/change.dart';

class EditorHistory {
  static const maxHistoryLength = 100;

  /// A stack of the changes that have been made in the editor.
  /// The last element is used when undoing.
  ///
  /// See also: [_future]
  final List<Historic> _past = [];

  /// A stack of the changes that have been undone in the editor.
  /// The last element is used when redoing.
  ///
  /// See also: [_past]
  final List<Historic> _future = [];

  /// The last saved state in the history.
  /// This is used to determine whether an autosave is needed.
  Historic? _lastSaved;

  /// True if redo is possible.
  /// We don't directly clear [_future] because we sometimes need to
  /// reject strokes (i.e. accidental strokes when zooming).
  var _isRedoPossible = false;

  /// Removes an element from the [_past] stack,
  /// adds it to the [_future] stack, and returns it.
  ///
  /// Please check [canUndo] first: this method will
  /// throw an exception if there is nothing to undo.
  Historic undo() {
    if (_past.isEmpty) throw Exception('Nothing to undo');
    final item = _past.removeLast();
    _future.add(item);
    return item;
  }

  /// Removes an element from the [_future] stack,
  /// adds it to the [_past] stack, and returns it.
  ///
  /// Please check [canRedo] first: this method will
  /// throw an exception if there is nothing to redo.
  Historic redo() {
    if (_future.isEmpty) throw Exception('Nothing to redo');
    final item = _future.removeLast();
    _past.add(item);
    return item;
  }

  /// Allows you to see the last item in the [_past] stack
  /// without removing it.
  ///
  /// Please check [canUndo] first: this method will
  /// throw an exception if there is nothing to undo.
  Historic peekUndo() {
    if (_past.isEmpty) throw Exception('Nothing to undo');
    return _past.last;
  }

  /// Allows you to see the last item in the [_future] stack
  /// without removing it.
  ///
  /// Please check [canRedo] first: this method will
  /// throw an exception if there is nothing to redo.
  Historic peekRedo() {
    if (_future.isEmpty) throw Exception('Nothing to redo');
    return _future.last;
  }

  /// Adds an item to the [_past] stack.
  void recordChange(Historic item) {
    assert(
      item is! HistoricQuillReverseChange,
      'HistoricQuillReverseChange is just a hack to make undoing quill changes easier. It should just be recorded as a quill change.',
    );

    _past.add(item);
    if (_past.length > maxHistoryLength) _past.removeAt(0);
    _isRedoPossible = false;
  }

  /// Marks the last change as saved to disk.
  /// This does not modify the history stacks, but allows us to know
  /// whether the current state is saved or not.
  void markLastChangeAsSaved() {
    _lastSaved = _past.lastOrNull;
  }

  /// Whether the current state is saved to disk.
  ///
  /// Note that this explicitly checks the last change in the history,
  /// not whether _past is empty. This is because _past items can be discarded
  /// if the history exceeds [maxHistoryLength].
  bool get isCurrentStateSaved {
    return _past.lastOrNull == _lastSaved;
  }

  /// Removes the last history item due to a rejected stroke.
  /// This does essentially the opposite of [recordChange].
  Historic? removeAccidentalStroke() {
    _isRedoPossible = true;
    if (_past.isEmpty) return null;
    assert(
      _past.last is HistoricAdd,
      'No accidental stroke, found ${_past.last}',
    );
    assert(
      (_past.last as HistoricAdd).strokes.length == 1,
      'Accidental strokes should be single-stroke',
    );
    assert(
      (_past.last as HistoricAdd).images.isEmpty,
      'Accidental strokes should not contain images',
    );
    return _past.removeLast();
  }

  /// Returns true if there is something to undo.
  bool get canUndo {
    return _past.isNotEmpty;
  }

  /// Returns true if there is something to redo.
  bool get canRedo {
    return _isRedoPossible && _future.isNotEmpty;
  }

  set canRedo(bool isRedoPossible) {
    _isRedoPossible = isRedoPossible;
  }

  void clearRedo() {
    _future.clear();
  }
}

/// A history item representing a change in the editor state.
sealed class Historic {
  @protected
  const new();

  /// The reverse of this change,
  /// e.g. switching between [HistoricAdd] and [HistoricDelete].
  Historic reverse();
}

/// Feder: Änderung an der Mindmap; [removed]/[added] ist die mitgewanderte Tinte.
class HistoricMind extends Historic {
  const HistoricMind({required this.page, required this.before, required this.after, required this.removed, required this.added, this.boxes = const [], this.taken = const [], this.put = const [], this.other});
  final EditorPage page;
  final Map<String, dynamic>? before, after;
  final List<Stroke> removed, added;

  /// Mitgewanderte Textfelder: Lage vorher und nachher.
  final List<(FreeTextBox, Rect, Rect)> boxes;

  /// Beim Seitenwechsel: Textfelder, die die Seite verlassen bzw. erhalten hat.
  final List<(FreeTextBox, Rect)> taken, put;

  /// Die zweite Seite eines Seitenwechsels; wird gemeinsam zurückgenommen.
  final HistoricMind? other;

  @override
  HistoricMind reverse() => HistoricMind(
    page: page,
    before: after,
    after: before,
    removed: added,
    added: removed,
    boxes: [for (final (b, from, to) in boxes) (b, to, from)],
    taken: put,
    put: taken,
    other: other?.reverse(),
  );
}

/// A stroke or image was drawn/added.
class const HistoricAdd({
  required final List<Stroke> strokes,
  required final List<EditorImage> images,
}) extends Historic {
  @override
  HistoricDelete reverse() => .new(strokes: strokes, images: images);
}

/// A stroke or image was erased/deleted.
class const HistoricDelete({
  required final List<Stroke> strokes,
  required final List<EditorImage> images,
}) extends Historic {
  @override
  HistoricAdd reverse() => .new(strokes: strokes, images: images);
}

/// Strokes were replaced by other strokes (partial erasing):
/// [removed] strokes disappeared, [added] strokes appeared.
class const HistoricReplace({
  required final List<Stroke> removed,
  required final List<Stroke> added,
  final List<EditorImage> removedImages = const [],
  final List<EditorImage> addedImages = const [],
}) extends Historic {
  @override
  HistoricReplace reverse() => .new(
    removed: added,
    added: removed,
    removedImages: addedImages,
    addedImages: removedImages,
  );
}

/// A stroke or image was moved.
///
/// If [pageIndex] does not equal [prevPageIndex],
/// they were moved across pages.
class const HistoricMove({
  required final int pageIndex,
  required final int prevPageIndex,
  required final List<Stroke> strokes,
  required final List<EditorImage> images,
  required final Rect offset,
}) extends Historic {
  @override
  HistoricMove reverse() => .new(
    pageIndex: prevPageIndex,
    prevPageIndex: pageIndex,
    strokes: strokes,
    images: images,
    offset: .fromLTRB(-offset.left, -offset.top, -offset.right, -offset.bottom),
  );
}

/// A [page] was inserted at [pageIndex].
class const HistoricPageInsert({
  required final int pageIndex,
  required final EditorPage page,
}) extends Historic {
  @override
  HistoricPageDelete reverse() => .new(pageIndex: pageIndex, page: page);
}

/// Feder: Eine Seite wurde von [from] nach [to] verschoben (Seitenübersicht).
class const HistoricPageReorder({
  required final int from,
  required final int to,
}) extends Historic {
  @override
  HistoricPageReorder reverse() => .new(from: to, to: from);
}

/// The [page] at [pageIndex] was deleted.
class const HistoricPageDelete({
  required final int pageIndex,
  required final EditorPage page,
}) extends Historic {
  @override
  HistoricPageInsert reverse() => .new(pageIndex: pageIndex, page: page);
}

/// A change in the Quill text editor.
class const HistoricQuillChange({
  required final int pageIndex,
  required final DocChange quillChange,
  final QuillStruct? quill,
}) extends Historic {
  @override
  HistoricQuillReverseChange reverse() =>
      .new(pageIndex: pageIndex, quillChange: quillChange, quill: quill);
}

/// A reversed change in the Quill text editor.
///
/// The [quillChange] is equivalent to the non-reversed class' [quillChange].
/// This class is just a hack to make interfacing with Quill easier.
class const HistoricQuillReverseChange({
  required final int pageIndex,
  required final DocChange quillChange,
  final QuillStruct? quill,
}) extends Historic {
  @override
  HistoricQuillChange reverse() =>
      .new(pageIndex: pageIndex, quillChange: quillChange, quill: quill);
}

/// Some strokes' colors were changed.
class const HistoricColorChange({
  required final int pageIndex,
  required final Map<Stroke, Change<Color>> colorChanges,
}) extends Historic {
  @override
  HistoricColorChange reverse() => .new(
    pageIndex: pageIndex,
    colorChanges: colorChanges.map(
      (key, value) => MapEntry(key, value.reverse()),
    ),
  );
}

/// A page's background pattern was changed.
class const HistoricBackgroundPatternChange({
  required final int pageIndex,
  required final Change<CanvasBackgroundPattern> change,
}) extends Historic {
  @override
  HistoricBackgroundPatternChange reverse() =>
      .new(pageIndex: pageIndex, change: change.reverse());
}

/// Feder: Textfeld hinzugefuegt (rueckgaengig = entfernen).
class const HistoricTextBoxAdd({
  required final int pageIndex,
  required final FreeTextBox box,
}) extends Historic {
  @override
  HistoricTextBoxRemove reverse() => .new(pageIndex: pageIndex, box: box);
}

/// Feder: Textfeld entfernt (rueckgaengig = wieder einfuegen).
class const HistoricTextBoxRemove({
  required final int pageIndex,
  required final FreeTextBox box,
}) extends Historic {
  @override
  HistoricTextBoxAdd reverse() => .new(pageIndex: pageIndex, box: box);
}

/// Feder: Textfeld verschoben oder in der Groesse geaendert.
class const HistoricTextBoxRect({
  required final FreeTextBox box,
  required final Rect before,
  required final Rect after,
}) extends Historic {
  @override
  HistoricTextBoxRect reverse() => .new(box: box, before: after, after: before);
}

/// Feder: Textfeld auf eine Nachbarseite verschoben (Doppelblatt/zwei Seiten).
class const HistoricTextBoxMove({
  required final FreeTextBox box,
  required final int fromPage,
  required final int toPage,
  required final Rect before,
  required final Rect after,
}) extends Historic {
  @override
  HistoricTextBoxMove reverse() => .new(
    box: box,
    fromPage: toPage,
    toPage: fromPage,
    before: after,
    after: before,
  );
}

/// Feder: Lesezeichen einer Seite geaendert.
class const HistoricBookmark({
  required final int pageIndex,
  required final String? before,
  required final String? after,
}) extends Historic {
  @override
  HistoricBookmark reverse() =>
      .new(pageIndex: pageIndex, before: after, after: before);
}

/// Feder: Hintergrund eines Textfelds (weiss oder Seitenhintergrund) geaendert.
class const HistoricTextBoxBackground({
  required final FreeTextBox box,
  required final bool before,
  required final bool after,
}) extends Historic {
  @override
  HistoricTextBoxBackground reverse() =>
      .new(box: box, before: after, after: before);
}
