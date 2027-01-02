import 'package:saber/data/diary_typing.dart';
import 'package:saber/components/canvas/mind_layer.dart';
import 'package:saber/data/editor/mind_map.dart';
import 'package:saber/data/diary_export.dart';
import 'package:saber/components/day_line.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/editor_activity.dart';
import 'package:saber/components/page_jump.dart';
import 'package:saber/components/second_screen/screen_mirror.dart';
import 'package:saber/data/app_restart.dart';
import 'package:saber/components/pdf_import_range.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collapsible/collapsible.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as flutter_quill;
import 'package:keybinder/keybinder.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:go_router/go_router.dart';
import 'package:saber/data/phone_number.dart';
import 'package:saber/data/phone.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas.dart';
import 'package:saber/components/canvas/text_box_widget.dart';
import 'package:saber/components/canvas/guide_tools.dart';
import 'package:saber/components/toolbar/text_stamp.dart';
import 'package:saber/components/math/math_solve_dialog.dart';
import 'package:saber/components/tables/table_dialog.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/data/templates/custom_templates.dart';
import 'package:saber/data/templates/note_templates.dart';
import 'package:saber/data/tables/table_builder.dart';
import 'package:saber/data/math/handwriting_text.dart';
import 'package:saber/components/tasks/create_task_dialog.dart';
import 'package:saber/data/tasks/ink_recognition.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/note_cover.dart';
import 'package:saber/data/quick_note.dart';
import 'package:saber/data/tools/extra_pens.dart';
import 'package:saber/components/canvas/image/image_clip.dart';
import 'package:saber/data/photo_sources.dart';
import 'package:saber/data/diary_media.dart';
import 'package:saber/pages/camera/feder_camera_page.dart';
import 'package:saber/pages/home/diary_video_page.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/editor/read_only_banner.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/editor_bottom_sheet.dart';
import 'package:saber/components/toolbar/editor_page_manager.dart';
import 'package:saber/components/toolbar/page_overview.dart';
import 'package:saber/components/toolbar/pick_notebook_dialog.dart';
import 'package:saber/data/page_transfer.dart';
import 'package:saber/components/toolbar/toolbar.dart';
import 'package:material_symbols_icons/symbols.dart' show Symbols;
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/search/correction_dictionary.dart';
import 'package:saber/data/search/line_grouper.dart';
import 'package:saber/data/extensions/change_notifier_extensions.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';
import 'package:saber/components/canvas/diary_photo_layer.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/file_manager/decrypted_file_image.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/components/voice/voice_sheet.dart';
import 'package:saber/data/voice_notes.dart';
import 'package:saber/data/audio_marker.dart';
import 'package:saber/data/nextcloud/own_versions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/tape_pen.dart';
import 'package:saber/components/toolbar/writing_pad.dart';
import 'package:saber/components/toolbar/writing_pad_guide.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/change.dart';
import 'package:super_clipboard/super_clipboard.dart';

class const _PhotoInfo(final Uint8List bytes, final String extension);

class Editor extends StatefulWidget {
  new({
    super.key,
    String? path,
    this.customTitle,
    this.pdfPath,
    this.initialPage,
    this.initialY,
    this.inSplit = false,
  })
    : initialPath = path != null
          ? Future.value(path)
          : FileManager.newFilePath('/'),
      needsNaming = path == null;

  final Future<String> initialPath;
  final bool needsNaming;

  final String? customTitle;
  final String? pdfPath;

  /// Feder: Seite (ab 0), bei der die Notiz geöffnet wird (z. B. aus der Suche).
  final int? initialPage;

  /// Feder: Höhe auf der Seite (Seitenmaße), zu der gescrollt wird (aus Notiz-Erinnerungen).
  final double? initialY;

  /// Feder: Der Editor sitzt in der Zwei-Notizen-Ansicht.
  final bool inSplit;

  /// The file extension used by the app.
  /// Files with this extension are
  /// encoded in BSON format.
  static const extension = '.sbn2';

  /// The old file extension used by the app.
  /// Files with this extension are
  /// encoded in JSON format.
  static const extensionOldJson = '.sbn';

  static const double gapBetweenPages = 16;

  /// Returns true if [path] belongs to a hidden file
  /// used by other functions of the app
  static bool isReservedPath(String path) {
    return _reservedFilePaths.any((regex) => regex.hasMatch(path));
  }

  static final _reservedFilePaths = <RegExp>[
    RegExp(RegExp.escape('/_whiteboard')),
  ];

  /// Whether the platform can rasterize a pdf
  static var canRasterPdf = true;

  @override
  State<Editor> createState() => EditorState();
}

class EditorState extends State<Editor> {
  final _mirror = ScreenMirror();

  final log = Logger('EditorState');

  late var coreInfo = EditorCoreInfo.placeholder;

  final _canvasGestureDetectorKey = GlobalKey<CanvasGestureDetectorState>();
  final _transformationController = TransformationController();
  double get scrollY {
    final transformation = _transformationController.value;
    final scale = transformation.approxScale;
    final translation = transformation.getTranslation();
    final gestureDetector = _canvasGestureDetectorKey.currentState;

    if (gestureDetector == null) {
      log.warning('scrollY: Could not find CanvasGestureDetectorState');
      return translation.y / scale;
    } else {
      final middle = gestureDetector.containerBounds.maxHeight / 2;
      return (translation.y - middle) / scale + middle;
    }
  }

  /// Feder: Blättern wie im Buch (Seiten nebeneinander) für dieses Notizbuch.
  bool get horizontalPaging =>
      coreInfo.filePath.isNotEmpty &&
      stows.horizontalPagingFiles.value.contains(coreInfo.filePath);

  /// Scrollt zur Seite, egal ob vertikal oder horizontal geblättert wird.
  void scrollToPageIndex(int pageIndex) {
    if (horizontalPaging) {
      CanvasGestureDetector.scrollToPageHorizontal(
        pageIndex: pageIndex,
        pages: coreInfo.pages,
        containerWidth:
            _canvasGestureDetectorKey.currentState?.containerBounds.maxWidth ??
            MediaQuery.sizeOf(context).width,
        containerHeight:
            _canvasGestureDetectorKey.currentState?.containerBounds.maxHeight ??
            MediaQuery.sizeOf(context).height * 0.85,
        transformationController: _transformationController,
      );
    } else {
      // Sprung zu einer Seite: Ansicht mit einer Seite pro Zeile (Zoom 1).
      _canvasGestureDetectorKey.currentState?.forceSingleColumn();
      CanvasGestureDetector.scrollToPage(
        pageIndex: pageIndex,
        pages: coreInfo.pages,
        screenWidth: MediaQuery.sizeOf(context).width,
        transformationController: _transformationController,
      );
    }
  }

  /// Springt zu einer Stelle auf einer Seite (Erinnerung). Die Ansicht begrenzt die Verschiebung auf die
  /// Höhe des bisher aufgebauten Inhalts und stellt gemerkte Zoomstände wieder her; bei langen Notizen
  /// landete der Sprung deshalb zu weit oben (Seite 30 -> 13). Darum wird das Ziel wiederholt gesetzt,
  /// bis die Ansicht wirklich dort steht (höchstens ca. 6 Sekunden).
  void _jumpToY(int page, double? y) {
    var tries = 0;
    void attempt() {
      if (!mounted || horizontalPaging || page >= coreInfo.pages.length) return;
      _canvasGestureDetectorKey.currentState?.forceSingleColumn();
      final sw = MediaQuery.sizeOf(context).width;
      final size = coreInfo.pages[page].size;
      final fit = sw >= size.width ? 1.0 : sw / size.width;
      final top = CanvasGestureDetector.getTopOfPage(pageIndex: page, pages: coreInfo.pages, screenWidth: sw);
      final want = y == null ? -top + 50 : -(top + y * fit) + 80;
      final dy = want > 0 ? 0.0 : want;
      final cur = _transformationController.value;
      final reached = (cur.getTranslation().y - dy).abs() < 3 && (cur.approxScale - 1).abs() < 0.01;
      if (reached) {
        if (tries > 1) return; // zweimal bestätigt: fertig
      } else {
        _transformationController.value = Matrix4.translationValues(0, dy, 0);
      }
      if (++tries < 15) Future<void>.delayed(const Duration(milliseconds: 400), attempt);
    }

    Future<void>.delayed(const Duration(milliseconds: 600), attempt);
  }

  /// Erinnerung für die aktuelle Lasso-Auswahl anlegen.
  void _remindSelection() {
    final select = currentTool as Select;
    if (!select.doneSelecting || coreInfo.filePath.isEmpty) return;
    final b = select.selectResult.path.getBounds();
    showNoteReminderDialog(
      context,
      path: coreInfo.filePath,
      page: select.selectResult.pageIndex,
      y: b.top,
    );
  }

  void toggleHorizontalPaging() {
    final pageIndex = currentPageIndex;
    final files = [...stows.horizontalPagingFiles.value];
    if (!files.remove(coreInfo.filePath)) files.add(coreInfo.filePath);
    stows.horizontalPagingFiles.value = files;
    _transformationController.value = Matrix4.identity();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scrollToPageIndex(pageIndex);
    });
  }

  var history = EditorHistory();

  /// Schreibfeld (Easy-Writing) sichtbar?
  bool showWritingPad = false;
  final writingPadController = WritingPadController();
  bool _placingWritingPad = false;
  bool _draggingWritingPad = false;
  bool _resizingWritingPad = false;
  double _resizeStartWidth = 0;
  Offset _resizeStartPosition = Offset.zero;
  Offset _guideDragLast = Offset.zero;

  /// Stift, mit dem der aktuelle Strich im Schreibfeld entsteht.
  Pen? _writingStrokePen;

  /// Stift für das Schreibfeld: der aktuelle Stift, sonst der letzte normale.
  Pen get _writingPadPen {
    final tool = currentTool;
    if (tool is Pen &&
        tool is! Highlighter &&
        tool is! TapePen &&
        tool is! ShapePen) {
      return tool;
    }
    final pen = Pen.currentPen;
    return pen is ShapePen ? Pen.fountainPen() : pen;
  }

  void _writingStrokeStart(int pageIndex, Offset position, double? pressure) {
    if (coreInfo.readOnly) return;
    final pen = _writingPadPen;
    _writingStrokePen = pen;
    history.canRedo = false;
    Select.currentSelect.unselect();
    pen.onDragStart(position, coreInfo.pages[pageIndex], pageIndex, pressure);
    // setState, damit die Seite den laufenden Strich kennt
    setState(() {});
  }

  void _writingStrokeUpdate(Offset position, double? pressure) {
    final pen = _writingStrokePen;
    if (pen == null) return;
    pen.onDragUpdate(position, pressure);
    final index = Pen.currentStroke?.pageIndex;
    if (index != null && index < coreInfo.pages.length) {
      coreInfo.pages[index].redrawStrokes();
    }
  }

  void _writingStrokeEnd() {
    final pen = _writingStrokePen;
    _writingStrokePen = null;
    if (pen == null) return;

    final newStroke = pen.onDragEnd();
    if (newStroke == null || newStroke.isEmpty) {
      setState(() {});
      return;
    }
    if (stows.autoStraightenLines.value &&
        pen is! ShapePen &&
        newStroke.isStraightLine()) {
      newStroke.convertToLine();
    }
    setState(() {
      createPage(newStroke.pageIndex);
      coreInfo.pages[newStroke.pageIndex].insertStroke(newStroke);
      history.recordChange(HistoricAdd(strokes: [newStroke], images: []));
    });
    autosaveAfterDelay();
  }

  void _attachWritingPad() {
    writingPadController.attach(
      pages: coreInfo.pages,
      ensurePage: (index) => setState(() => createPage(index)),
      cell: coreInfo.lineHeight.toDouble(),
      owner: coreInfo,
    );
  }

  GuideEdge? _guideEdge;

  int? _guideSyncPage;

  /// Hilfsmittel folgen der Seite, zu der man scrollt (nur beim Seitenwechsel
  /// durch Scrollen, nicht nach einem Ziehen des Hilfsmittels selbst).
  void _syncGuidesToPage() {
    if (!mounted || !Guides.anyVisible || !identical(Guides.owner, coreInfo)) {
      return;
    }
    _prepareGuides();
    final index = currentPageIndex;
    if (index == _guideSyncPage) return;
    _guideSyncPage = index;
    if (index == Guides.pageIndex || Guides.grabbing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !Guides.grabbing) Guides.moveToPage(index);
    });
  }

  void _prepareGuides() {
    Guides.pageSizes = [for (final p in coreInfo.pages) p.size];
    Guides.verticalPages = !horizontalPaging;
    final bounds = _canvasGestureDetectorKey.currentState?.containerBounds;
    Guides.spread =
        horizontalPaging &&
        bounds != null &&
        CanvasGestureDetector.isSpread(bounds.maxWidth, bounds.maxHeight);
  }

  /// Seite, auf der Lineal/Winkelmesser gerade liegen (Doppelblatt: auch die
  /// Partnerseite), sonst die aktuelle Seite.
  int _guideTargetPage() {
    final current = currentPageIndex;
    if (Guides.anyVisible &&
        identical(Guides.owner, coreInfo) &&
        Guides.partnerOf(current) == Guides.pageIndex) {
      return Guides.pageIndex;
    }
    return current;
  }

  void _toggleGuide(GuideKind kind) {
    _prepareGuides();
    final target = _guideTargetPage();
    _guideSyncPage = target;
    final index = target.clamp(0, coreInfo.pages.length - 1);
    final size = coreInfo.pages[index].size;
    setState(() {
      switch (kind) {
        case GuideKind.ruler:
          Guides.toggleRuler(coreInfo, index, size);
        case GuideKind.protractor:
          Guides.cycleProtractor(coreInfo, index, size);
        case GuideKind.triangle:
          Guides.toggleTriangle(coreInfo, index, size);
        case GuideKind.compass:
          Guides.toggleCompass(coreInfo, index, size);
      }
    });
  }

  void _toggleWritingPad() {
    if (showWritingPad) {
      _closeWritingPad();
    } else {
      showWritingPad = true;
      _attachWritingPad();
      // meldet sich über den Listener: Rahmen zeichnen und Blatt mitscrollen
      writingPadController.openAt(currentPageIndex);
    }
  }

  /// Schließt das Schreibfeld und nimmt den Rahmen im selben Schritt vom Blatt.
  void _closeWritingPad() {
    showWritingPad = false;
    writingPadController.close();
  }

  void _onWritingPadChanged() {
    if (!mounted) return;
    setState(() {});
    // Beim Ziehen mit dem Finger nicht mitscrollen, sonst läuft der Rahmen weg.
    if (showWritingPad && !_draggingWritingPad && !_resizingWritingPad) {
      _revealWritingWindow();
    }
  }

  /// Scrollt das Blatt so, dass der Rahmen sichtbar bleibt
  /// (das Schreibfeld nimmt unten Platz weg).
  void _revealWritingWindow({bool retry = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !showWritingPad) return;
      final controller = writingPadController;
      if (controller.pageIndex >= coreInfo.pages.length) return;
      final pageBox = coreInfo.pages[controller.pageIndex].renderBox;
      final viewBox =
          _canvasGestureDetectorKey.currentContext?.findRenderObject()
              as RenderBox?;
      if (pageBox == null ||
          viewBox == null ||
          !pageBox.attached ||
          !viewBox.attached) {
        // Seite ist noch nicht aufgebaut (z. B. neue Seite): dorthin scrollen
        // und es danach noch einmal versuchen.
        if (retry && viewBox != null) {
          scrollToPageIndex(controller.pageIndex);
          _revealWritingWindow(retry: false);
        }
        return;
      }

      final rect = controller.rect;
      final top = viewBox
          .globalToLocal(pageBox.localToGlobal(rect.topLeft))
          .dy;
      final bottom = viewBox
          .globalToLocal(pageBox.localToGlobal(rect.bottomRight))
          .dy;
      const gap = 12.0;
      var dy = 0.0;
      if (bottom > viewBox.size.height - gap) {
        dy = viewBox.size.height - gap - bottom;
      }
      if (top + dy < gap) dy = gap - top;
      if (dy.abs() < 0.5) return;

      _transformationController.value =
          Matrix4.translationValues(0, dy, 0) * _transformationController.value;
    });
  }

  Widget _buildWritingPad() {
    _attachWritingPad();
    return WritingPad(
      key: const ValueKey('writingPad'),
      controller: writingPadController,
      coreInfo: coreInfo,
      enabled: !coreInfo.readOnly,
      onStrokeStart: _writingStrokeStart,
      onStrokeUpdate: _writingStrokeUpdate,
      onStrokeEnd: _writingStrokeEnd,
    );
  }

  late bool needsNaming = widget.needsNaming && stows.editorPromptRename.value;

  late Tool _currentTool = () {
    switch (stows.lastTool.value) {
      case .fountainPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.fountainPen();
        }
        return Pen.currentPen;
      case .ballpointPen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = Pen.ballpointPen();
        }
        return Pen.currentPen;
      case .shapePen:
        if (Pen.currentPen.toolId != stows.lastTool.value) {
          Pen.currentPen = ShapePen();
        }
        return Pen.currentPen;
      case .highlighter:
        return Highlighter.currentHighlighter;
      case .tape:
        return TapePen.currentTape;
      case .pencil:
        return Pencil.currentPencil;
      case .eraser:
        return Eraser();
      case .select:
        return Select.currentSelect;
      case .textEditing:
        return Tool.textEditing;
      case .laserPointer:
        return LaserPointer.currentLaserPointer;
    }
  }();
  Tool get currentTool => _currentTool;
  set currentTool(Tool tool) {
    _currentTool = tool;
    if (tool is! Eraser) _lastNonEraserTool = tool;
    stows.lastTool.value = tool.toolId;
  }

  ValueNotifier<SavingState> savingState = ValueNotifier(SavingState.saved);
  Timer? _delayedSaveTimer;
  Timer? _watchServerTimer;

  // used to prevent accidentally drawing when pinch zooming
  var lastSeenPointerCount = 0;
  Timer? _lastSeenPointerCountTimer;

  ValueNotifier<QuillStruct?> quillFocus = ValueNotifier(null);

  /// The last non-Eraser [currentTool] value.
  late Tool _lastNonEraserTool = Pen.currentPen;

  /// If the stylus button is pressed, or was pressed, during the current draw gesture.
  ///
  /// For now, this also includes when an [PointerDeviceKind.inverseStylus] is
  /// used since the stylus rear-end and stylus button currently act the same.
  /// If we add customized button bindings, we may have to separate this again.
  var stylusButtonWasPressed = false;

  @override
  void initState() {
    EditorActivity.opened();
    NavGuard.add(_navGuard);
    AppRestart.addSaver(_saveBeforeRestart);
    DynamicMaterialApp.addFullscreenListener(_setState);
    Pen.onHoldShapeDetected = _setState;
    writingPadController.addListener(_onWritingPadChanged);
    _transformationController.addListener(_syncGuidesToPage);
    StampPen.onPlaceText = _placeTextStamp;
    EditorImage.dropHandler = _onDropImage;
    EditorImage.targetHandler = _startImageTarget;

    _initAsync();
    _assignKeybindings();

    super.initState();
  }

  void _initAsync() async {
    final filePath = await widget.initialPath;
    filenameTextEditingController.text = p.basename(filePath);

    if (needsNaming) {
      filenameTextEditingController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: filenameTextEditingController.text.length,
      );
    }

    // Feder: Liegt auf dem Server ein neuerer Stand (anderes Gerät), erst den holen.
    await SaberSyncInterface.pullIfNewer(filePath + Editor.extension);
    await _loadCoreInfo(filePath);
    await _rememberDiskState(filePath + Editor.extension);
    unawaited(_reloadDiaryMedia());
    unawaited(_reloadDayLog());

    if (widget.pdfPath != null) {
      await importPdfFromFilePath(widget.pdfPath!);
    }
  }

  /// Feder: Gesten-Sperren (Zoom, Ein-Finger-Verschieben, Achsen) fürs ⋮-Menü.
  List<GestureLockItem> _gestureLocks() {
    final d = _canvasGestureDetectorKey.currentState;
    if (d == null) return const [];
    return [
      GestureLockItem(
        tooltip: stows.lastZoomLock.value ? 'Zoom entsperren' : 'Zoom sperren',
        icon: stows.lastZoomLock.value ? Icons.lock : Icons.lock_open,
        selected: stows.lastZoomLock.value,
        onTap: () {
          d.toggleZoomLock();
          _setState();
        },
      ),
      GestureLockItem(
        tooltip: stows.lastSingleFingerPanLock.value
            ? 'Ein-Finger-Verschieben freigeben'
            : 'Ein-Finger-Verschieben sperren',
        icon: stows.lastSingleFingerPanLock.value ? Icons.pinch : Icons.swipe_up,
        selected: stows.lastSingleFingerPanLock.value,
        onTap: () {
          d.toggleSingleFingerPanLock();
          _setState();
        },
      ),
      GestureLockItem(
        tooltip: stows.lastAxisAlignedPanLock.value
            ? 'Verschieben in alle Richtungen'
            : 'Verschieben nur waagerecht/senkrecht',
        icon: Symbols.drag_pan,
        selected: stows.lastAxisAlignedPanLock.value,
        onTap: () {
          d.toggleAxisAlignedPanLock();
          _setState();
        },
      ),
    ];
  }

  /// Feder: Prüfsumme der Notiz auf dem Datenträger, wie wir sie zuletzt geladen
  /// oder gespeichert haben. Ändert der Abgleich die Datei, während sie offen ist
  /// (anderes Gerät), weicht sie ab: vor dem Speichern wird diese Fassung als
  /// Konfliktkopie gesichert, damit nichts verloren geht.
  String? _diskHash;

  Future<void> _rememberDiskState(String relativePath) async {
    try {
      final file = FileManager.getFile(relativePath);
      _diskHash = file.existsSync() ? OwnVersions.hash(await FileManager.readBytes(file)) : null;
    } catch (e, st) {
      log.warning('Dateistand nicht lesbar: $e', e, st);
      _diskHash = null;
    }
  }

  /// Gibt true zurück, wenn eine fremde Fassung als Kopie gesichert wurde.
  Future<bool> _protectForeignChange(String relativePath) async {
    final known = _diskHash;
    if (known == null) return false;
    try {
      final file = FileManager.getFile(relativePath);
      if (!file.existsSync()) return false;
      final bytes = await FileManager.readBytes(file);
      if (bytes.isEmpty || OwnVersions.hash(bytes) == known) return false;
      await FileManager.writeFile(
        KnownMtimes.conflictPath(relativePath),
        bytes,
        awaitWrite: true,
      );
      return true;
    } catch (e, st) {
      log.severe('Fremde Änderung nicht gesichert: $e', e, st);
      return false;
    }
  }

  Future _loadCoreInfo(String filePath) async {
    coreInfo = await EditorCoreInfo.loadFromFilePath(filePath);
    if (coreInfo.readOnly) {
      log.info('Loaded file as read-only: ${coreInfo.readOnlyReason}');
    }

    for (int pageIndex = 0; pageIndex < coreInfo.pages.length; pageIndex++) {
      listenToQuillChanges(coreInfo.pages[pageIndex].quill, pageIndex);
      for (final box in coreInfo.pages[pageIndex].textBoxes) {
        listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      }
    }

    if (coreInfo.isEmpty) {
      createPage(-1);
    } else {
      for (final page in coreInfo.pages) {
        page.backgroundImage?.onMoveImage = onMoveImage;
        page.backgroundImage?.onDeleteImage = onDeleteImage;
        page.backgroundImage?.onMiscChange = autosaveAfterDelay;
        for (final image in page.images) {
          image.onMoveImage = onMoveImage;
          image.onDeleteImage = onDeleteImage;
          image.onMiscChange = autosaveAfterDelay;
        }
      }
    }

    // Feder: Anrufnotiz – die Seite am Lesezeichen suchen, falls Seiten verschoben wurden.
    final jump = CallNotes.takeJump(coreInfo.filePath, [for (final p in coreInfo.pages) p.bookmark]) ?? widget.initialPage;
    if (jump != null && jump >= 0 && jump < coreInfo.pages.length) {
      coreInfo.initialPageIndex = jump;
      _jumpToY(jump, widget.initialY);
    }

    // Feder: Notizbuch „Anrufnotizen“ – wartet ein Gespräch, bekommt es eine eigene Seite.
    CallNotes.attach(coreInfo.filePath, this, addCallPage, jump: scrollToPageIndex);
    final waitingCall = CallNotes.takePending(coreInfo.filePath);
    if (waitingCall != null) addCallPage(waitingCall);

    // Feder: Tagebuch im Tipp-Modus. Nicht als „zuletzt benutztes Werkzeug“ merken,
    // sonst öffneten auch normale Notizbücher zum Tippen.
    final typing = _typingDiary;
    if (typing) _currentTool = Tool.textEditing;

    if (currentTool == Tool.textEditing) {
      int pageIndex;
      if (coreInfo.initialPageIndex != null) {
        pageIndex = coreInfo.initialPageIndex!;
      } else if (typing) {
        // Weiterschreiben: letzte Seite mit Text.
        pageIndex = math.max(0, coreInfo.pages.lastIndexWhere((p) => !p.quill.controller.document.isEmpty()));
      } else {
        pageIndex = 0;
      }
      assert(pageIndex < coreInfo.pages.length);

      final legacy = coreInfo.pages[pageIndex].quill;
      if (typing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          legacy.controller.moveCursorToPosition(math.max(0, legacy.controller.document.length - 1));
          quillFocus.value = legacy..focusNode.requestFocus();
        });
      } else if (!legacy.controller.document.isEmpty()) {
        quillFocus.value = legacy..focusNode.requestFocus();
      }
    }

    setState(() {});
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlZ, _ctrlY, _ctrlShiftZ;
  void _assignKeybindings() {
    _ctrlZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    _ctrlY = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyY),
    ], inclusive: true);
    _ctrlShiftZ = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyZ),
    ], inclusive: true);
    Keybinder.bind(_ctrlZ!, undo);
    Keybinder.bind(_ctrlY!, redo);
    Keybinder.bind(_ctrlShiftZ!, redo);
  }

  void _removeKeybindings() {
    if (_ctrlZ != null) Keybinder.remove(_ctrlZ!);
    if (_ctrlY != null) Keybinder.remove(_ctrlY!);
    if (_ctrlShiftZ != null) Keybinder.remove(_ctrlShiftZ!);
  }

  /// Creates pages until the given page index exists,
  /// plus an extra blank page
  void createPage(int pageIndex) {
    while (pageIndex >= coreInfo.pages.length - 1) {
      final page = EditorPage();
      coreInfo.pages.add(page);
      listenToQuillChanges(page.quill, coreInfo.pages.length - 1);
    }
  }

  void removeExcessPages() {
    bool removedAPage = false;

    // remove excess pages if all pages >= this one are empty
    for (int i = coreInfo.pages.length - 1; i >= 1; --i) {
      final thisPage = coreInfo.pages[i];
      final prevPage = coreInfo.pages[i - 1];
      if (thisPage.isEmpty && prevPage.isEmpty) {
        final page = coreInfo.pages.removeAt(i);
        page.dispose();
        removedAPage = true;
      } else {
        break;
      }
    }

    if (removedAPage && !horizontalPaging) {
      // scroll to the last page (only if we're below the last page)

      final scrollY = this.scrollY;
      _canvasGestureDetectorKey.currentState?.forceSingleColumn();
      const twoUp = false;
      late final topOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length - 1,
        pages: coreInfo.pages,
        screenWidth: MediaQuery.sizeOf(context).width,
        twoUp: twoUp,
      );
      final bottomOfLastPage = -CanvasGestureDetector.getTopOfPage(
        pageIndex: coreInfo.pages.length,
        pages: coreInfo.pages,
        screenWidth: MediaQuery.sizeOf(context).width,
        twoUp: twoUp,
      );

      if (scrollY < bottomOfLastPage) {
        _transformationController.value = Matrix4.translationValues(
          0,
          // Slight upwards offset so that the page is not flush with the top of the screen
          topOfLastPage + 50,
          0,
        );
      }
    }
  }

  void undo([Historic? historic]) {
    if (historic == null) {
      if (!history.canUndo) return;

      // if we disabled redo, re-enable it
      if (!history.canRedo) {
        // no redo is possible, so clear the redo stack
        history.clearRedo();
        // don't disable redoing anymore
        history.canRedo = true;
      }

      historic = history.undo();
    }

    switch (historic) {
      case (final HistoricAdd historic):
        for (final stroke in historic.strokes) {
          coreInfo.pages[stroke.pageIndex].strokes.remove(stroke);
        }
        for (final image in historic.images) {
          coreInfo.pages[image.pageIndex].images.remove(image);
        }
        removeExcessPages();

      case (final HistoricDelete historic):
        for (final stroke in historic.strokes) {
          createPage(stroke.pageIndex);
          coreInfo.pages[stroke.pageIndex].insertStroke(stroke);
        }
        for (final image in historic.images) {
          createPage(image.pageIndex);
          coreInfo.pages[image.pageIndex].images.add(image);
          image.newImage = true;
        }

      case (final HistoricReplace historic):
        // Rückgängig: neue Teilstriche entfernen, alte Striche wieder einsetzen
        for (final stroke in historic.added) {
          coreInfo.pages[stroke.pageIndex].strokes.remove(stroke);
        }
        for (final stroke in historic.removed) {
          createPage(stroke.pageIndex);
          coreInfo.pages[stroke.pageIndex].insertStroke(stroke);
        }
        for (final image in historic.addedImages) {
          coreInfo.pages[image.pageIndex].images.remove(image);
        }
        for (final image in historic.removedImages) {
          createPage(image.pageIndex);
          coreInfo.pages[image.pageIndex].images.add(image);
        }
        removeExcessPages();

      case (final HistoricPageDelete historic):
        // make sure we already have a (blank/otherwise) page at this index
        createPage(historic.pageIndex - 1);

        // insert the page at the correct index
        coreInfo.pages.insert(historic.pageIndex, historic.page);

        // fix the page indices of all pages after this one
        for (int i = historic.pageIndex + 1; i < coreInfo.pages.length; ++i) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }

      case (final HistoricPageInsert historic):
        // remove the page at the given index
        coreInfo.pages.removeAt(historic.pageIndex);

        // fix the page indices of all pages after this one
        for (int i = historic.pageIndex; i < coreInfo.pages.length; ++i) {
          final page = coreInfo.pages[i];
          page.updatePageIndex(i);
        }

      case (final HistoricPageReorder historic):
        // rückgängig: Seite von [to] zurück nach [from]
        _movePage(historic.to, historic.from);

      case (final HistoricMove historic):
        for (final stroke in historic.strokes) {
          stroke.shift(Offset(-historic.offset.left, -historic.offset.top));
          if (historic.pageIndex != historic.prevPageIndex) {
            moveStrokeToPage(
              stroke,
              historic.pageIndex,
              historic.prevPageIndex,
            );
          }
        }
        final select = Select.currentSelect;
        if (select.doneSelecting) {
          select.selectResult.path = select.selectResult.path.shift(
            Offset(-historic.offset.left, -historic.offset.top),
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            select.selectResult.pageIndexStart = historic.prevPageIndex;
            select.selectResult.pageIndex = historic.prevPageIndex;
          }
        }
        for (final image in historic.images) {
          image.dstRect = .fromLTRB(
            image.dstRect.left - historic.offset.left,
            image.dstRect.top - historic.offset.top,
            image.dstRect.right - historic.offset.right,
            image.dstRect.bottom - historic.offset.bottom,
          );
          if (historic.pageIndex != historic.prevPageIndex) {
            moveImageToPage(image, historic.pageIndex, historic.prevPageIndex);
          }
        }

      case (final HistoricQuillChange historic):
        final quill =
            historic.quill ?? coreInfo.pages[historic.pageIndex].quill;
        quill.controller.undo();

      case (final HistoricQuillReverseChange historic):
        final quill =
            historic.quill ?? coreInfo.pages[historic.pageIndex].quill;
        quill.controller.redo();

      case (final HistoricMind historic):
        _undoMind(historic);
        _mind.clear();

      case (final HistoricTextBoxAdd historic):
        // rückgängig: Textfeld wieder entfernen
        coreInfo.pages[historic.pageIndex].textBoxes.remove(historic.box);
        if (quillFocus.value == historic.box.quill) quillFocus.value = null;

      case (final HistoricTextBoxRemove historic):
        createPage(historic.pageIndex);
        final boxes = coreInfo.pages[historic.pageIndex].textBoxes;
        if (!boxes.contains(historic.box)) boxes.add(historic.box);

      case (final HistoricTextBoxRect historic):
        historic.box.rect = historic.before;

      case (final HistoricTextBoxBackground historic):
        historic.box.whiteBackground = historic.before;

      case (final HistoricTextBoxMove historic):
        coreInfo.pages[historic.toPage].textBoxes.remove(historic.box);
        historic.box.rect = historic.before;
        coreInfo.pages[historic.fromPage].textBoxes.add(historic.box);

      case (final HistoricBookmark historic):
        coreInfo.pages[historic.pageIndex].bookmark = historic.before;

      case (final HistoricColorChange historic):
        for (final entry in historic.colorChanges.entries) {
          entry.key.color = entry.value.previous;
        }

      case (final HistoricBackgroundPatternChange historic):
        coreInfo.backgroundPattern = historic.change.previous;
    }

    if (historic is! HistoricMove) {
      Select.currentSelect.unselect();
    }

    if (mounted) setState(() {});

    autosaveAfterDelay();
  }

  void redo() {
    if (!history.canRedo) return;
    final historic = history.redo();
    undo(historic.reverse());
  }

  int? onWhichPageIsFocalPoint(Offset focalPoint) {
    for (int i = 0; i < coreInfo.pages.length; ++i) {
      if (coreInfo.pages[i].renderBox == null) continue;
      final pageBounds = Offset.zero & coreInfo.pages[i].size;
      if (pageBounds.contains(
        coreInfo.pages[i].renderBox!.globalToLocal(focalPoint),
      ))
        return i;
    }
    return null;
  }

  /// The position of the previous draw gesture event.
  /// Used to move a selection.
  Offset previousPosition = .zero;

  /// The total offset of the current move gesture.
  /// Used to record a move in the history.
  Offset moveOffset = .zero;

  var isHovering = true;
  int? dragPageIndex;
  PointerDeviceKind? currentPointerKind;
  double? currentPressure;
  bool _focalPointInWritingGuide(Offset focalPoint, int pageIndex) {
    final rect = WritingPadGuide.rectFor(coreInfo, pageIndex);
    final box = coreInfo.pages[pageIndex].renderBox;
    if (rect == null || box == null) return false;
    return rect.inflate(12).contains(box.globalToLocal(focalPoint));
  }

  bool _focalPointOnWritingHandle(Offset focalPoint, int pageIndex) {
    final rect = WritingPadGuide.rectFor(coreInfo, pageIndex);
    final box = coreInfo.pages[pageIndex].renderBox;
    if (rect == null || box == null) return false;
    return (box.globalToLocal(focalPoint) - rect.bottomRight).distance < 34;
  }

  bool isDrawGesture(ScaleStartDetails details) {
    if (coreInfo.readOnly) return false;

    CanvasImage.activeListener
        .notifyListenersPlease(); // un-select active image

    _lastSeenPointerCountTimer?.cancel();
    if (lastSeenPointerCount >= 2) {
      // was a zoom gesture, ignore
      lastSeenPointerCount = lastSeenPointerCount;
      return false;
    } else if (details.pointerCount >= 2) {
      // is a zoom gesture, remove accidental stroke
      if (lastSeenPointerCount == 1 &&
          stows.editorFingerDrawing.value &&
          (currentTool is Pen || currentTool is Eraser)) {
        final item = history.removeAccidentalStroke();
        if (item != null) undo(item);
      }
      lastSeenPointerCount = details.pointerCount;
      return false;
    } else {
      // is a stroke
      lastSeenPointerCount = details.pointerCount;
    }

    dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);
    if (dragPageIndex == null) return false;

    // Feder: Beim Bearbeiten der Mindmap wird nicht gezeichnet.
    if (_mind.editing) return false;

    // Feder: Auf einem Audiosymbol wird nicht gezeichnet, dort wird es verschoben.
    final touched = coreInfo.pages[dragPageIndex!];
    final local = touched.renderBox?.globalToLocal(details.focalPoint);
    if (local != null && touched.textBoxes.any((b) => AudioMarker.isMarker(b) && b.rect.contains(local))) return false;

    if (currentTool == Tool.textEditing) {
      // Feder: Mit Stift (oder Fingerzeichnen) ein Textfeld aufziehen.
      return stows.editorFingerDrawing.value ||
          currentPointerKind == PointerDeviceKind.stylus ||
          currentPointerKind == PointerDeviceKind.invertedStylus ||
          currentPressure != null;
    } else if (showWritingPad &&
        currentPointerKind == PointerDeviceKind.touch &&
        (_focalPointOnWritingHandle(details.focalPoint, dragPageIndex!) ||
            _focalPointInWritingGuide(details.focalPoint, dragPageIndex!))) {
      // Finger auf dem Rahmen des Schreibfelds: Rahmen verschieben.
      return true;
    } else if (stows.editorFingerDrawing.value ||
        currentPointerKind == PointerDeviceKind.stylus ||
        currentPointerKind == PointerDeviceKind.invertedStylus ||
        currentPressure != null) {
      return true;
    } else {
      log.fine('Non-stylus found, rejected stroke');
      return false;
    }
  }

  static const changePageThreshold = 50.0;

  /// Nimmt eine Mindmap-Änderung zurück, bei einem Seitenwechsel auf beiden Seiten.
  void _undoMind(HistoricMind historic) {
    final page = historic.page;
    page.mind = MindMap.fromJson(historic.before);
    // Paarweise zurücktauschen; Eingefügtes verschwindet, Entferntes kommt wieder.
    for (var i = 0; i < historic.added.length || i < historic.removed.length; i++) {
      final at = i < historic.added.length ? page.strokes.indexOf(historic.added[i]) : -1;
      if (i >= historic.removed.length) {
        if (at >= 0) page.strokes.removeAt(at);
      } else if (at >= 0) {
        page.strokes[at] = historic.removed[i];
      } else {
        page.insertStroke(historic.removed[i]);
      }
    }
    // Die Seite kann inzwischen eine andere Nummer haben.
    final index = coreInfo.pages.indexOf(page);
    if (index >= 0) {
      for (final stroke in page.strokes) {
        stroke.pageIndex = index;
      }
    }
    for (final (box, before, _) in historic.boxes) {
      box.rect = before;
    }
    for (final (box, _) in historic.put) {
      page.textBoxes.remove(box);
    }
    for (final (box, rect) in historic.taken) {
      box.rect = rect;
      if (!page.textBoxes.contains(box)) page.textBoxes.add(box);
    }
    page.redrawStrokes();
    final other = historic.other;
    if (other != null) _undoMind(other);
  }

  late final MindController _mind = MindController(
    record: (page, before, removed, added, boxes) {
      history.recordChange(HistoricMind(page: page, before: before, after: page.mind?.toJson(), removed: removed, added: added, boxes: boxes));
      autosaveAfterDelay();
      if (mounted) setState(() {});
    },
  )
    ..pages = (() => coreInfo.pages)
    ..onTransfer = (change) {
      history.recordChange(change);
      // Hinter der neuen Seite wieder eine leere anhängen.
      final to = change.other == null ? -1 : coreInfo.pages.indexOf(change.other!.page);
      if (to >= 0) createPage(to);
      autosaveAfterDelay();
      if (mounted) setState(() {});
    };

  void _toggleMind() {
    if (coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    setState(() {
      _mind.editing = !_mind.editing;
      if (!_mind.editing) return;
      if (currentTool == Tool.textEditing) currentTool = Pen.currentPen;
      final page = coreInfo.pages[currentPageIndex.clamp(0, coreInfo.pages.length - 1).toInt()];
      _mind.select(page, null);
    });
  }

  /// Feder: Textfeld, das gerade aufgezogen wird.
  FreeTextBox? _drawingTextBox;
  Offset _drawingTextStart = Offset.zero;

  void onDrawStart(ScaleStartDetails details) {
    final page = coreInfo.pages[dragPageIndex!];
    var position = page.renderBox!.globalToLocal(details.focalPoint);

    if (currentTool == Tool.textEditing) {
      _drawingTextStart = position;
      final box = FreeTextBox(
        rect: Rect.fromLTWH(position.dx, position.dy, 1, 1),
      );
      _drawingTextBox = box;
      setState(() => page.textBoxes.add(box));
      return;
    }

    _guideEdge = null;
    if (currentTool is Pen &&
        currentPointerKind != PointerDeviceKind.touch &&
        Guides.isActiveFor(coreInfo, dragPageIndex!)) {
      final edge = Guides.edgeNear(position, page.size);
      if (edge != null) {
        _guideEdge = edge;
        position = Guides.project(edge, position, page.size);
      }
    }

    if (showWritingPad &&
        currentPointerKind == PointerDeviceKind.touch &&
        _focalPointOnWritingHandle(details.focalPoint, dragPageIndex!)) {
      // Eckgriff: Rahmen breiter oder schmaler ziehen.
      _placingWritingPad = true;
      _resizingWritingPad = true;
      _resizeStartPosition = position;
      _resizeStartWidth = writingPadController.width;
      return;
    }
    if (showWritingPad &&
        currentPointerKind == PointerDeviceKind.touch &&
        _focalPointInWritingGuide(details.focalPoint, dragPageIndex!)) {
      // Finger im Rahmen: Rahmen verschieben.
      _placingWritingPad = true;
      _draggingWritingPad = true;
      _guideDragLast = position;
      return;
    }
    history.canRedo = false;

    if (currentTool is Pen) {
      (currentTool as Pen).onDragStart(
        position,
        page,
        dragPageIndex!,
        currentPressure,
      );
    } else if (currentTool is Eraser) {
      final eraser = currentTool as Eraser;
      if (eraser.partial) {
        for (final (old, pieces) in eraser.erasePartially(
          position,
          page.strokes,
        )) {
          page.strokes.remove(old);
          pieces.forEach(page.insertStroke);
        }
      } else {
        for (final stroke in eraser.checkForOverlappingStrokes(
          position,
          page.strokes,
        )) {
          page.strokes.remove(stroke);
        }
      }
      removeExcessPages();
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting &&
          select.selectResult.pageIndex == dragPageIndex! &&
          select.selectResult.path.contains(position)) {
        // drag selection in onDrawUpdate
      } else {
        select.onDragStart(position, dragPageIndex!);
        history.canRedo = true; // selection doesn't affect history
      }
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragStart(position, page, dragPageIndex!);
    }

    previousPosition = position;
    moveOffset = .zero;

    if (currentTool is! Select) {
      Select.currentSelect.unselect();
    }

    // setState to let canvas know about currentStroke
    setState(() {});
  }

  void onDrawUpdate(ScaleUpdateDetails details) {
    final drawingBox = _drawingTextBox;
    if (drawingBox != null && dragPageIndex != null) {
      final page = coreInfo.pages[dragPageIndex!];
      final now = page.renderBox?.globalToLocal(details.focalPoint);
      if (now == null) return;
      final clamped = Offset(
        now.dx.clamp(0.0, page.size.width).toDouble(),
        now.dy.clamp(0.0, page.size.height).toDouble(),
      );
      setState(
        () => drawingBox.rect = Rect.fromPoints(_drawingTextStart, clamped),
      );
      return;
    }
    if (_resizingWritingPad && dragPageIndex != null) {
      final box = coreInfo.pages[dragPageIndex!].renderBox;
      if (box != null) {
        final now = box.globalToLocal(details.focalPoint);
        final controller = writingPadController;
        final dx = now.dx - _resizeStartPosition.dx;
        final dy = now.dy - _resizeStartPosition.dy;
        // Diagonal ziehen: Breite und Höhe (über das feste Seitenverhältnis) mitteln.
        controller.setWidth(
          _resizeStartWidth + (dx + dy / controller.aspect) / 2,
        );
      }
      return;
    }
    if (_draggingWritingPad && dragPageIndex != null) {
      final box = coreInfo.pages[dragPageIndex!].renderBox;
      if (box != null) {
        final now = box.globalToLocal(details.focalPoint);
        writingPadController.moveBy(now - _guideDragLast);
        _guideDragLast = now;
      }
      return;
    }
    if (dragPageIndex == null || _placingWritingPad) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    Offset position = page.renderBox!.globalToLocal(details.focalPoint);
    if (_guideEdge != null && currentTool is Pen) {
      position = Guides.project(_guideEdge!, position, page.size);
    }
    Offset offset = position - previousPosition;

    if (currentTool is Pen) {
      (currentTool as Pen).onDragUpdate(position, currentPressure);
      page.redrawStrokes();
    } else if (currentTool is Eraser) {
      final eraser = currentTool as Eraser;
      if (eraser.partial) {
        for (final (old, pieces) in eraser.erasePartially(
          position,
          page.strokes,
        )) {
          page.strokes.remove(old);
          pieces.forEach(page.insertStroke);
        }
      } else {
        for (final stroke in eraser.checkForOverlappingStrokes(
          position,
          page.strokes,
        )) {
          page.strokes.remove(stroke);
        }
      }
      page.redrawStrokes();
      removeExcessPages();
    } else if (currentTool is Select) {
      final select = currentTool as Select;
      if (select.doneSelecting) {
        // Between -1 and 1
        int pageOffset = 0;
        if (position.dy > page.size.height + changePageThreshold) {
          // Selection is dragged past the bottom of the original page
          if (coreInfo.pages.length > select.selectResult.pageIndex + 1) {
            offset = Offset(
              offset.dx,
              offset.dy - (page.size.height + changePageThreshold),
            );
            pageOffset = 1;
          }
        } else if (position.dy < -changePageThreshold) {
          // Selection is dragged past the top of the original page
          if (select.selectResult.pageIndex > 0) {
            offset = Offset(
              offset.dx,
              offset.dy + (page.size.height + changePageThreshold),
            );
            pageOffset = -1;
          }
        }
        for (final stroke in select.selectResult.strokes) {
          stroke.shift(offset);
        }
        for (final image in select.selectResult.images) {
          image.dstRect = image.dstRect.shift(offset);
        }
        select.selectResult.path = select.selectResult.path.shift(offset);

        if (pageOffset != 0) {
          offset = position - previousPosition;
          selectionOffsetPage(select, pageOffset);
          dragPageIndex = onWhichPageIsFocalPoint(details.focalPoint);

          if (dragPageIndex == null) {
            return;
          }
          final pageNew = coreInfo.pages[dragPageIndex!];
          // Recalculate position according new drag page
          position = pageNew.renderBox!.globalToLocal(details.focalPoint);
          // Recalculate the offset as if the selection were always moving to one page. Important for undo/redo
          offset = Offset(
            offset.dx,
            offset.dy - pageOffset * (page.size.height + changePageThreshold),
          );
          pageNew.redrawStrokes();
        }
      } else {
        select.onDragUpdate(position);
      }
      page.redrawStrokes();
    } else if (currentTool is LaserPointer) {
      (currentTool as LaserPointer).onDragUpdate(position);
      page.redrawStrokes();
    }
    previousPosition = position;
    moveOffset += offset;
  }

  bool moveStrokeToPage(Stroke stroke, int pageIndexOrig, int pageIndexDest) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.strokes.remove(stroke);
    stroke.pageIndex = pageIndexDest;
    stroke.page = pageDest;
    pageDest.insertStroke(stroke);
    return true;
  }

  bool moveImageToPage(
    EditorImage image,
    int pageIndexOrig,
    int pageIndexDest,
  ) {
    if (pageIndexOrig == pageIndexDest ||
        pageIndexOrig == -1 ||
        pageIndexDest == -1) {
      return false;
    }
    if (pageIndexOrig < 0 || pageIndexOrig > coreInfo.pages.length - 1) {
      return false;
    }
    if (pageIndexDest < 0 || pageIndexDest > coreInfo.pages.length - 1) {
      return false;
    }
    final pageOrig = coreInfo.pages[pageIndexOrig];
    final pageDest = coreInfo.pages[pageIndexDest];

    pageOrig.images.remove(image);
    image.pageIndex = pageIndexDest;
    pageDest.images.add(image);
    return true;
  }

  void selectionOffsetPage(Select select, int pageOffset) {
    final int oldPage = select.selectResult.pageIndex;
    final int newPage = select.selectResult.pageIndex + pageOffset;
    if (oldPage < 0 || oldPage > coreInfo.pages.length - 1) {
      return;
    }
    if (newPage < 0 || newPage > coreInfo.pages.length - 1) {
      return;
    }
    final strokes = select.selectResult.strokes;
    final images = select.selectResult.images;

    setState(() {
      for (final stroke in strokes) {
        moveStrokeToPage(stroke, oldPage, newPage);
      }
      for (final image in images) {
        moveImageToPage(image, oldPage, newPage);
      }
      select.selectResult.pageIndex += pageOffset;
    });
  }

  void onDrawEnd(ScaleEndDetails details) {
    final drawingBox = _drawingTextBox;
    if (drawingBox != null && dragPageIndex != null) {
      _drawingTextBox = null;
      final pageIndex = dragPageIndex!;
      final page = coreInfo.pages[pageIndex];
      var rect = drawingBox.rect;
      if (rect.width < 40 && rect.height < 40) {
        // nur angetippt statt aufgezogen: Standardgröße an dieser Stelle
        rect = Rect.fromLTWH(rect.left, rect.top, 420, 160);
      }
      final w = rect.width.clamp(140.0, page.size.width).toDouble();
      final h = rect.height.clamp(70.0, page.size.height).toDouble();
      final left = rect.left.clamp(0.0, page.size.width - w).toDouble();
      final top = rect.top.clamp(0.0, page.size.height - h).toDouble();
      drawingBox.rect = Rect.fromLTWH(left, top, w, h);
      listenToQuillChanges(drawingBox.quill, pageIndex, isTextBox: true);
      history.recordChange(
        HistoricTextBoxAdd(pageIndex: pageIndex, box: drawingBox),
      );
      setState(() {});
      autosaveAfterDelay();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        quillFocus.value = drawingBox.quill;
        drawingBox.quill.focusNode.requestFocus();
      });
      return;
    }
    _guideEdge = null;
    if (_placingWritingPad) {
      if (_draggingWritingPad) writingPadController.endMove();
      if (_resizingWritingPad) writingPadController.endResize();
      _placingWritingPad = false;
      _draggingWritingPad = false;
      _resizingWritingPad = false;
      _revealWritingWindow();
      return;
    }
    if (dragPageIndex == null) {
      return;
    }
    final page = coreInfo.pages[dragPageIndex!];
    bool shouldSave = true;
    setState(() {
      if (currentTool is Pen) {
        final newStroke = (currentTool as Pen).onDragEnd();
        if (newStroke == null) return;
        if (newStroke.isEmpty) return;

        if (stows.autoStraightenLines.value &&
            currentTool is! ShapePen &&
            newStroke.isStraightLine()) {
          newStroke.convertToLine();
        }

        createPage(newStroke.pageIndex);
        page.insertStroke(newStroke);
        history.recordChange(HistoricAdd(strokes: [newStroke], images: []));
      } else if (currentTool is Eraser) {
        final partialChange = (currentTool as Eraser).onDragEndPartial();
        final erased = (currentTool as Eraser).onDragEnd();
        if (stylusButtonWasPressed || stows.disableEraserAfterUse.value) {
          // restore previous tool
          stylusButtonWasPressed = false;
          currentTool = _lastNonEraserTool;
        }
        if (partialChange != null) {
          history.recordChange(partialChange);
        } else {
          if (erased.isEmpty) return;
          history.recordChange(HistoricDelete(strokes: erased, images: []));
        }
      } else if (currentTool is Select) {
        if (moveOffset == .zero) return;
        final select = currentTool as Select;
        if (select.doneSelecting) {
          history.recordChange(
            HistoricMove(
              pageIndex: select.selectResult.pageIndex,
              prevPageIndex: select.selectResult.pageIndexStart!,
              strokes: select.selectResult.strokes,
              images: select.selectResult.images,
              offset: .fromLTRB(
                moveOffset.dx,
                moveOffset.dy,
                moveOffset.dx,
                moveOffset.dy,
              ),
            ),
          );
          select.selectResult.pageIndexStart = select.selectResult.pageIndex;
        } else if (MindController.inside(page, select.selectResult.path..close()) case final found when found.isNotEmpty) {
          // Feder: Lasso um Mindmap-Kästchen öffnet sie mit dieser Auswahl.
          shouldSave = false;
          Select.currentSelect.unselect();
          _mind.editing = true;
          _mind.mark(page, found);
        } else {
          shouldSave = false;
          select.onDragEnd(page.strokes, [
            for (final i in page.images)
              if (!(i.inStrip && Diary.isDiaryPath(coreInfo.filePath))) i,
          ]);

          // Linien und Fotos, die nur teilweise im Lasso liegen, am Rand abschneiden.
          final cuts = select.cutStrokes(List.of(page.strokes));
          final removed = <Stroke>[];
          final added = <Stroke>[];
          for (final (old, inside, outside) in cuts) {
            page.strokes.remove(old);
            removed.add(old);
            for (final piece in [...inside, ...outside]) {
              page.insertStroke(piece);
              added.add(piece);
            }
          }
          final removedImages = <EditorImage>[];
          final addedImages = <EditorImage>[];
          _cutImages(select, page, removedImages, addedImages);
          if (removed.isNotEmpty || removedImages.isNotEmpty) {
            history.recordChange(
              HistoricReplace(
                removed: removed,
                added: added,
                removedImages: removedImages,
                addedImages: addedImages,
              ),
            );
            shouldSave = true;
          }

          if (select.selectResult.isEmpty) {
            // Feder: Lasso um Textfelder. Handschrift wird nicht gewählt, aber der
            // Text darin lässt sich an Nextcloud senden.
            final boxText = _textInLasso(select, page);
            Select.currentSelect.unselect();
            if (boxText.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) unawaited(_offerTextToNextcloud(boxText));
              });
            }
          }
        }
      } else if (currentTool is LaserPointer) {
        shouldSave = false;
        final newStroke = (currentTool as LaserPointer).onDragEnd(
          page.redrawStrokes,
          (Stroke stroke) {
            page.laserStrokes.remove(stroke);
          },
        );
        if (newStroke != null) page.laserStrokes.add(newStroke);
      }
    });

    if (shouldSave) autosaveAfterDelay();
  }

  void onInteractionEnd(ScaleEndDetails details) {
    // reset after 1ms to keep track of the same gesture only
    _lastSeenPointerCountTimer?.cancel();
    _lastSeenPointerCountTimer = Timer(const Duration(milliseconds: 10), () {
      lastSeenPointerCount = 0;
    });
  }

  void updatePointerData(PointerDeviceKind kind, double? pressure) {
    currentPointerKind = kind;
    currentPressure = pressure;
  }

  void onHovering() {
    isHovering = true;
  }

  void onHoveringEnd() {
    isHovering = false;
  }

  void onStylusButtonChanged(bool buttonIsPressed) {
    stylusButtonWasPressed |= buttonIsPressed;

    if (!isHovering) return;
    if (buttonIsPressed) {
      // button pressed while hovering, switch to Eraser
      if (currentTool is! Eraser) {
        currentTool = Eraser();
      }
    } else {
      // button was released while hovering, switch back to non-Eraser
      if (currentTool is Eraser) {
        currentTool = _lastNonEraserTool;
      }
    }

    if (mounted) setState(() {});
  }

  void onMoveImage(EditorImage image, Rect offset) {
    history.recordChange(
      HistoricMove(
        pageIndex: image.pageIndex,
        prevPageIndex: image.pageIndex,
        strokes: [],
        images: [image],
        offset: offset,
      ),
    );
    // setState to update undo button
    setState(() {});
    autosaveAfterDelay();
  }

  /// Videos und Sprachnotizen dieses Tagebucheintrags (für die Leiste oben).
  List<DiaryMedia> _diaryMedia = const [];
  DayLog? _dayLog;

  Future<void> _reloadDayLog() async {
    if (!Diary.isDiaryPath(coreInfo.filePath)) return;
    final day = Diary.parseName(Diary.baseName(coreInfo.filePath))?.day;
    final log = day == null ? null : await DayLogs.read(day);
    if (mounted && log != null) setState(() => _dayLog = log);
  }

  Future<void> _reloadDiaryMedia() async {
    if (!Diary.isDiaryPath(coreInfo.filePath)) return;
    final list = await Diary.mediaOfEntry(coreInfo.filePath);
    if (mounted) setState(() => _diaryMedia = list);
  }

  Future<void> _openDiaryMedia(DiaryMedia m) async {
    if (m.isVideo) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DiaryVideoPlayerPage(file: m.file!)));
    } else {
      final note = m.voice!.note;
      await showVoiceSheet(context, noteName: note.isEmpty ? null : note, onInsertText: _insertTranscript, onRecorded: _addAudioMarker);
    }
    await _reloadDiaryMedia();
  }

  Future<void> _deleteDiaryMedia(DiaryMedia m) async {
    if (m.isVideo) {
      await Diary.deleteVideo(m.file!);
    } else {
      await VoiceNotes.delete(m.voice!);
    }
    await _reloadDiaryMedia();
  }

  /// Sprachaufnahme zu diesem Tagebucheintrag.
  Future<void> _recordDiaryAudio() async {
    await showVoiceSheet(context, noteName: p.basename(coreInfo.filePath), onInsertText: _insertTranscript, onRecorded: _addAudioMarker);
    await _reloadDiaryMedia();
  }

  /// Nimmt ein kurzes Video (Frontkamera, bis 120 s) auf und legt es neben den Eintrag.
  Future<void> _recordDiaryVideo() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final tmp = await FederCameraPage.open(context, video: true);
      if (tmp == null || !mounted) return;
      await Diary.addVideo(coreInfo.filePath, File(tmp));
      messenger.showSnackBar(const SnackBar(content: Text('Video gespeichert (verschlüsselt).')));
      await _reloadDiaryMedia();
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Video konnte nicht gespeichert werden: $e')));
    }
  }

  /// Verschiebt ein Foto der Tagebuch-Leiste. Die Reihenfolge steckt in den Bild-IDs:
  /// die vorhandenen IDs werden in neuer Reihenfolge verteilt. Das erste Foto ist das
  /// Vorschaubild in der Tagebuchliste.
  void onReorderStrip(int oldIndex, int newIndex) {
    setState(() {
      EditorImage.reorderStrip([for (final pg in coreInfo.pages) ...pg.images], oldIndex, newIndex);
      for (final pg in coreInfo.pages) {
        EditorImage.layoutStrip(pg.images, pg.size);
      }
    });
    autosaveAfterDelay();
  }

  void onDeleteImage(EditorImage image) {
    history.recordChange(HistoricDelete(strokes: [], images: [image]));
    setState(() {
      final page = coreInfo.pages[image.pageIndex];
      page.images.remove(image);
      if (image.inStrip) EditorImage.layoutStrip(page.images, page.size);
    });
    autosaveAfterDelay();
  }

  void listenToQuillChanges(
    QuillStruct quill,
    int pageIndex, {
    bool isTextBox = false,
  }) {
    quill.changeSubscription?.cancel();
    quill.changeSubscription = quill.controller.changes.listen((event) {
      final undoRedoButtonsNeedUpdating = !history.canUndo || history.canRedo;
      _addQuillChangeToHistory(
        quill: quill,
        pageIndex: pageIndex,
        event: event,
        isTextBox: isTextBox,
      );
      createPage(pageIndex); // create empty last page
      if (!isTextBox && _typingDiary) _hintPageFull(quill, pageIndex);
      if (undoRedoButtonsNeedUpdating) {
        setState(() {});
      }
      autosaveAfterDelay();
    });
    quill.focusNode.addListener(_onQuillFocusChange);
  }

  bool get _typingDiary => stows.diaryTyping.value && Diary.isDiaryPath(coreInfo.filePath) && !coreInfo.readOnly;

  final _fullPages = <int>{};

  /// Feder: Der Seitentext bricht nicht selbst um – rechtzeitig zur nächsten Seite einladen.
  void _hintPageFull(QuillStruct quill, int pageIndex) {
    if (!DiaryTyping.isFull(quill.controller.document.toPlainText())) {
      _fullPages.remove(pageIndex);
      return;
    }
    if (!mounted || !_fullPages.add(pageIndex) || pageIndex + 1 >= coreInfo.pages.length) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('diary-page-full'),
        persist: false,
        duration: const Duration(seconds: 8),
        content: const Text('Die Seite ist gleich voll.'),
        action: SnackBarAction(
          label: 'Nächste Seite',
          onPressed: () {
            if (!mounted || pageIndex + 1 >= coreInfo.pages.length) return;
            final next = coreInfo.pages[pageIndex + 1].quill;
            scrollToPageIndex(pageIndex + 1);
            quillFocus.value = next..focusNode.requestFocus();
          },
        ),
      ),
    );
  }

  void _onQuillFocusChange() {
    for (final page in coreInfo.pages) {
      if (page.quill.focusNode.hasFocus) quillFocus.value = page.quill;
      for (final box in page.textBoxes) {
        if (box.quill.focusNode.hasFocus) quillFocus.value = box.quill;
      }
    }
  }

  void _addQuillChangeToHistory({
    required QuillStruct quill,
    required int pageIndex,
    required flutter_quill.DocChange event,
    bool isTextBox = false,
  }) {
    final eventWasUndo = quill.controller.hasRedo;
    if (eventWasUndo) return;

    // the change subscription sometimes fires multiple times for the same change
    // so compare the "before" of each change to merge them
    if (history.canUndo && !history.canRedo) {
      final lastChange = history.peekUndo();
      if (lastChange is HistoricQuillChange &&
          lastChange.pageIndex == pageIndex &&
          lastChange.quill == (isTextBox ? quill : null) &&
          lastChange.quillChange.before == event.before) {
        // Remove the last change, to be replaced.
        // This only pops it from the list; [this.undo] is not called.
        history.undo();
      }
    }

    history.recordChange(
      HistoricQuillChange(
        pageIndex: pageIndex,
        quillChange: event,
        quill: isTextBox ? quill : null,
      ),
    );
  }

  void _refreshCurrentNote() async {
    if (coreInfo.readOnlyReason != .watchingServer) return;
    if (!stows.loggedIn) return;

    final relativeFilePath = coreInfo.filePath;
    assert(relativeFilePath.isNotEmpty, 'Cannot refresh unnamed file');
    final syncFile = await SaberSyncFile.relative(
      relativeFilePath + Editor.extension,
    );

    final bestFile = await SaberSyncInterface.getBestFile(
      syncFile,
      onLocalFileNotFound: .local,
      onEqualFiles: .local,
      preferCache: false,
    );
    if (bestFile != .remote) return;

    late final StreamSubscription<SaberSyncFile> subscription;
    void listener(SaberSyncFile transferred) {
      if (transferred != syncFile) return;
      subscription.cancel();
      _loadCoreInfo(relativeFilePath)
          .then((_) => coreInfo.readOnlyReason = .watchingServer);
    }

    subscription = syncer.downloader.transferStream.listen(listener);

    await syncer.downloader.enqueue(syncFile: syncFile);
    syncer.downloader.bringToFront(syncFile);
  }

  void autosaveAfterDelay() {
    if (history.isCurrentStateSaved) return cancelAutosaveAndMarkSaved();

    late final void Function() callback;

    void startTimer() {
      _delayedSaveTimer?.cancel();
      if (stows.autosaveDelay.value < 0) return;
      _delayedSaveTimer = Timer(
        Duration(milliseconds: stows.autosaveDelay.value),
        callback,
      );
    }

    callback = () {
      if (Pen.currentStroke != null) {
        // don't save yet if the pen is currently drawing
        startTimer();
        return;
      }
      saveToFile();
    };

    savingState.value = .waitingToSave;
    startTimer();
  }

  void cancelAutosaveAndMarkSaved() {
    _delayedSaveTimer?.cancel();
    savingState.value = .saved;
    history.markLastChangeAsSaved();
  }

  Future<void>? _inFlightSave;

  /// Speichert; läuft schon ein Speichern, wartet der Aufruf auf dessen Ende.
  Future<void> saveToFile() {
    if (savingState.value == .saving && _inFlightSave != null) return _inFlightSave!;
    final f = _saveToFileImpl();
    _inFlightSave = f;
    return f.whenComplete(() {
      if (identical(_inFlightSave, f)) _inFlightSave = null;
    });
  }

  /// Vor einem Neustart von Feder: speichern (null = ok, sonst der Name der Notiz).
  Future<String?> _saveBeforeRestart() async {
    if (coreInfo.readOnly) return null;
    try {
      await saveToFile();
      return savingState.value == .saved ? null : coreInfo.filePath.split('/').last;
    } catch (_) {
      return coreInfo.filePath.split('/').last;
    }
  }

  /// Vor einem Wechsel über die obere Leiste: erst speichern (false = Speichern misslungen).
  Future<bool> _navGuard() async {
    if (coreInfo.readOnly) return true;
    await saveToFile();
    return savingState.value == .saved;
  }

  bool _leaving = false;

  /// Zurück-Taste bei ungespeicherten Änderungen: speichern und danach selbst zurückgehen
  /// (früher: Meldung und ein zweiter Tipp nötig).
  Future<void> _saveThenLeave() async {
    if (_leaving) return;
    _leaving = true;
    try {
      await saveToFile();
      if (!mounted) return;
      if (savingState.value == .saved) {
        // Direkt schließen: PopScope kennt den neuen Zustand erst im nächsten Frame,
        // maybePop() würde sonst noch abgewiesen (Pfeil blieb hängen).
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
      } else {
        snackBarNeedsToSaveBeforeExiting();
      }
    } finally {
      _leaving = false;
    }
  }

  Future<void> _saveToFileImpl() async {
    if (coreInfo.readOnly) return;

    switch (savingState.value) {
      case .saved:
        // avoid saving if nothing has changed
        return;
      case .saving:
        // avoid saving if already saving
        log.warning('saveToFile() called while already saving');
        return;
      case .waitingToSave:
        // continue
        _delayedSaveTimer?.cancel();
        savingState.value = .saving;
    }
    if (history.isCurrentStateSaved) return cancelAutosaveAndMarkSaved();

    await _renameFileNow();

    final filePath = coreInfo.filePath + Editor.extension;
    final foreignChange = await _protectForeignChange(filePath);
    if (foreignChange && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Diese Notiz wurde auf einem anderen Gerät geändert. '
            'Die andere Fassung liegt als „Konflikt“-Kopie daneben.',
          ),
          duration: Duration(seconds: 8),
        ),
      );
    }
    // Fotos, die noch auf eine Datei zeigen, werden vor dem Speichern in den
    // Arbeitsspeicher geholt. Sonst koennen sich die Dateinummern beim
    // Speichern verschieben und ein Foto zeigt auf das Bild eines anderen.
    for (final page in coreInfo.pages) {
      for (final image in page.images) {
        if (image is PngEditorImage && image.imageProvider is FileImage) {
          final file = (image.imageProvider as FileImage).file;
          try {
            image.imageProvider = MemoryImage(await FileManager.readBytes(file));
            image.notifyListeners();
          } catch (e, st) {
            log.severe('Foto konnte nicht eingelesen werden: $e', e, st);
          }
        }
      }
    }
    // PDF-Seiten merken sich die Anhangsdatei der Notiz (…sbn2.N). Fehlt sie
    // (Nummern haben sich verschoben, Notiz umbenannt), die Bytes im Speicher nehmen.
    for (final page in coreInfo.pages) {
      for (final image in [?page.backgroundImage, ...page.images]) {
        if (image is PdfEditorImage &&
            image.pdfFile != null &&
            image.pdfBytes != null &&
            !image.pdfFile!.existsSync()) {
          image.pdfFile = null;
        }
      }
    }
    final Uint8List bson;
    final OrderedAssetCache assets;
    coreInfo.assetCache.allowRemovingAssets = false;
    try {
      (bson, assets) = coreInfo.saveToBinary(
        currentPageIndex: currentPageIndex,
      );
    } finally {
      coreInfo.assetCache.allowRemovingAssets = true;
    }
    // Welche Nummer jede PDF-Seite nach dem Speichern hat (sonst zeigt sie beim
    // nächsten Speichern auf eine verschobene oder gelöschte Datei).
    final pdfRemaps = <(PdfEditorImage, int)>[];
    for (final page in coreInfo.pages) {
      for (final image in [?page.backgroundImage, ...page.images]) {
        if (image is! PdfEditorImage) continue;
        final idx = image.pdfFile != null
            ? assets.findFile(image.pdfFile!)
            : (image.pdfBytes != null ? assets.findBytes(image.pdfBytes!) : null);
        if (idx != null) pdfRemaps.add((image, idx));
      }
    }
    try {
      // Erst alles lesen, dann schreiben (sonst werden Dateien ueberschrieben,
      // die noch gelesen werden muessen).
      final assetBytes = [
        for (int i = 0; i < assets.length; ++i) await assets.getBytes(i),
      ];
      await Future.wait([
        FileManager.writeFile(filePath, bson, awaitWrite: true),
        for (int i = 0; i < assetBytes.length; ++i)
          FileManager.writeFile('$filePath.$i', assetBytes[i], awaitWrite: true),
        FileManager.removeUnusedAssets(filePath, numAssets: assets.length),
      ]);
      for (final (image, idx) in pdfRemaps) {
        image.pdfFile = FileManager.getFile('$filePath.$idx');
      }
      savingState.value = .saved;
      history.markLastChangeAsSaved();
      await _rememberDiskState(filePath);
    } catch (e, st) {
      log.severe('Failed to save file: $e', e, st);
      savingState.value = .waitingToSave;
      if (mounted) {
        // Feder: den echten Grund zeigen (das Protokoll geht beim Beenden der App verloren).
        final mb = (bson.length / 1048576).toStringAsFixed(1);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text('Speichern fehlgeschlagen ($mb MB Notiz, ${assets.length} Anhänge): $e'),
            duration: const Duration(seconds: 15),
          ),
        );
      }
      if (kDebugMode) rethrow;
      return;
    }

    if (!mounted) return;
    // Tagebuch: Ist ein Foto im Eintrag, wird es die Vorschau (statt der Textseite).
    final diaryPhoto = Diary.isDiaryPath(coreInfo.filePath) ? await Diary.photoPreview(coreInfo) : null;
    final Uint8List previewBytes;
    if (diaryPhoto != null) {
      previewBytes = diaryPhoto;
    } else {
      final page = coreInfo.pages.first;
      final previewHeight = page.previewHeight(lineHeight: coreInfo.lineHeight);
      final thumbnailSize = Size(720, 720 * previewHeight / page.size.width);
      final thumbnail = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: 0,
        rasterizeAllStrokes: true,
        targetSize: thumbnailSize,
        cropHeight: previewHeight,
        pixelRatio: 1,
      );
      final thumbnailPng = await thumbnail.toByteData(format: .png);
      thumbnail.dispose();
      previewBytes = thumbnailPng!.buffer.asUint8List();
    }
    if (coreInfo.filePath == QuickNote.path) {
      unawaited(QuickNote.updatePreview(previewBytes));
    }
    await FileManager.writeFile(
      // Note that this ends with .sbn2.p
      '$filePath.p',
      previewBytes,
      awaitWrite: true,
    );
    // Die Listen laden die Vorschau per Dateipfad aus dem Bildspeicher; ohne
    // Verwerfen bliebe dort das alte Bild stehen.
    PaintingBinding.instance.imageCache.evict(
      DecryptedFileImage(FileManager.getFile('$filePath.p')),
    );
    // Feder: Suchindex dieser Notiz im Hintergrund nachziehen.
    if (coreInfo.filePath != QuickNote.path) {
      SearchIndex.noteSaved(coreInfo.filePath);
    }
  }

  late final _filenameFormKey = GlobalKey<FormState>();
  late final filenameTextEditingController = TextEditingController();
  Timer? _renameTimer;
  void renameFile([String? _]) {
    _renameTimer?.cancel();
    _renameTimer = Timer(const Duration(seconds: 5), _renameFileNow);
  }

  Future<void> _renameFileNow() async {
    final newName = filenameTextEditingController.text.trim();
    if (newName == coreInfo.fileName) return;

    // Feder-Tagebuch: Der Titel beginnt mit dem Datum (TT.MM.JJJJ oder
    // JJJJ-MM-TT), danach darf eine Beschriftung folgen. Der Eintrag wird
    // an den passenden Tag verschoben; ungültige Eingaben werden zurückgesetzt.
    if (Diary.isDiaryPath(coreInfo.filePath)) {
      final parsed = Diary.parseName(newName);
      if (parsed != null &&
          FileManager.validateFilename(Diary.baseName(newName)) == null) {
        coreInfo.filePath = await Diary.moveEntry(
          coreInfo.filePath,
          parsed.day,
          parsed.rest,
        );
        needsNaming = false;
      }
      final actual = coreInfo.fileName;
      filenameTextEditingController.value = filenameTextEditingController.value
          .copyWith(
            text: actual,
            selection: TextSelection.fromPosition(
              TextPosition(offset: actual.length),
            ),
            composing: TextRange.empty,
          );
      return;
    }

    if (_filenameFormKey.currentState?.validate() ??
        _validateFilenameTextField(newName) == null) {
      coreInfo.filePath = await FileManager.moveFile(
        coreInfo.filePath + Editor.extension,
        newName.trim() + Editor.extension,
      );
      coreInfo.filePath = coreInfo.filePath.substring(
        0,
        coreInfo.filePath.lastIndexOf(Editor.extension),
      );
      needsNaming = false;
    }

    final actualName = coreInfo.fileName;
    if (actualName != newName) {
      // update text field if renamed differently
      filenameTextEditingController.value = filenameTextEditingController.value
          .copyWith(
            text: actualName,
            selection: TextSelection.fromPosition(
              TextPosition(offset: actualName.length),
            ),
            composing: TextRange.empty,
          );
    }
  }

  String? _validateFilenameTextField(String? newName) {
    if (newName == null) return null;
    return FileManager.validateFilename(newName);
  }

  void updateColorBar(Color color) {
    if (stows.recentColorsDontSavePresets.value) {
      if (ColorBar.colorPresets.any(
        (colorPreset) => colorPreset.color == color,
      )) {
        return;
      }
    }

    final newColorString = color.toARGB32().toString();

    // migrate from old pref format
    if (stows.recentColorsChronological.value.length !=
        stows.recentColorsPositioned.value.length) {
      log.info(
        'MIGRATING recentColors: ${stows.recentColorsChronological.value.length} vs ${stows.recentColorsPositioned.value.length}',
      );
      stows.recentColorsChronological.value = List.of(
        stows.recentColorsPositioned.value,
      );
    }

    if (stows.pinnedColors.value.contains(newColorString)) {
      // do nothing, color is already pinned
    } else if (stows.recentColorsPositioned.value.contains(newColorString)) {
      // if it's already a recent color, move it to the top
      stows.recentColorsChronological.value.remove(newColorString);
      stows.recentColorsChronological.value.add(newColorString);
      stows.recentColorsChronological.notifyListeners();
    } else {
      if (stows.recentColorsPositioned.value.length >=
          stows.recentColorsLength.value) {
        // if full, replace the oldest color with the new one
        final removedColorString = stows.recentColorsChronological.value
            .removeAt(0);
        stows.recentColorsChronological.value.add(newColorString);
        final int removedColorPosition = stows.recentColorsPositioned.value
            .indexOf(removedColorString);
        stows.recentColorsPositioned.value[removedColorPosition] =
            newColorString;
      } else {
        // if not full, add the new color to the end
        stows.recentColorsChronological.value.add(newColorString);
        stows.recentColorsPositioned.value.insert(0, newColorString);
      }
      stows.recentColorsChronological.notifyListeners();
      stows.recentColorsPositioned.notifyListeners();
    }
  }

  /// Feder: Jeder Stift merkt sich seine zuletzt benutzte Farbe.
  void _savePenColor(Pen pen) {
    try {
      final map = Map<String, dynamic>.from(
        jsonDecode(stows.penColors.value) as Map,
      );
      map[pen.name] = pen.color.toARGB32();
      stows.penColors.value = jsonEncode(map);
    } catch (_) {}
  }

  void _restorePenColor(Tool tool) {
    if (tool is! Pen || tool is Highlighter || tool is TapePen) return;
    try {
      final map = jsonDecode(stows.penColors.value) as Map;
      final saved = map[tool.name];
      if (saved is int) tool.color = Color(saved);
    } catch (_) {}
  }

  /// Feder: Handschrift der Lasso-Auswahl erkennen und als Aufgabe, Termin
  /// oder Kontakt an Nextcloud senden (Erkennung auf dem Gerät, Bestätigungsfenster).
  Future<void> _sendSelectionToNextcloud(NcKind kind) async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting) return;
    final messenger = ScaffoldMessenger.of(context);
    final strokes = [...select.selectResult.strokes];
    if (strokes.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Im Lasso ist keine Handschrift.')),
      );
      return;
    }
    final notReady = NextcloudDav.notReadyReason();
    if (notReady != null) {
      messenger.showSnackBar(SnackBar(content: Text(notReady)));
      return;
    }

    messenger.showSnackBar(
      const SnackBar(
        content: Text('Handschrift wird gelesen …'),
        duration: Duration(seconds: 20),
      ),
    );
    var candidates = <String>[];
    String? problem;
    try {
      candidates = await InkRecognition.recognize(strokes);
      if (candidates.isEmpty) {
        problem = 'Es wurde kein Text erkannt. Bitte selbst eintippen.';
      }
    } catch (e) {
      problem = 'Erkennung nicht möglich: $e';
    }
    messenger.hideCurrentSnackBar();
    if (!mounted) return;

    final created = await showSendToNextcloudDialog(
      context,
      kind: kind,
      candidates: candidates,
      problem: problem,
    );
    if (created == true) {
      messenger.showSnackBar(
        SnackBar(content: Text('${kind.label} in Nextcloud angelegt.')),
      );
    }
  }

  /// Feder: Text der Textfelder, die zu mindestens der Hälfte im Lasso liegen.
  String _textInLasso(Select select, EditorPage page) {
    final parts = <String>[];
    for (final box in page.textBoxes) {
      final t = box.quill.controller.document.toPlainText().trim();
      if (t.isEmpty || box.linkPath != null) continue;
      if (Select.rectPercentInside(select.selectResult.path, box.rect) >= 0.5) {
        parts.add(t);
      }
    }
    return parts.join('\n');
  }

  /// Feder: Nach dem Lasso um Text fragen, was daraus werden soll.
  Future<void> _offerTextToNextcloud(String text) async {
    final kind = await showModalBottomSheet<NcKind>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Text im Lasso an Nextcloud senden')),
            ListTile(
              leading: const Icon(Icons.task_alt),
              title: const Text('Als Aufgabe'),
              onTap: () => Navigator.pop(c, NcKind.task),
            ),
            ListTile(
              leading: const Icon(Icons.event),
              title: const Text('Als Termin'),
              onTap: () => Navigator.pop(c, NcKind.event),
            ),
            ListTile(
              leading: const Icon(Icons.person_add),
              title: const Text('Als Kontakt'),
              onTap: () => Navigator.pop(c, NcKind.contact),
            ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    await _sendPlainTextToNextcloud(kind, text);
  }

  Future<void> _sendPlainTextToNextcloud(NcKind kind, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final notReady = NextcloudDav.notReadyReason();
    if (notReady != null) {
      messenger.showSnackBar(SnackBar(content: Text(notReady)));
      return;
    }
    final created = await showSendToNextcloudDialog(
      context,
      kind: kind,
      candidates: [text.trim()],
      problem: null,
    );
    if (created == true && mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text('${kind.label} in Nextcloud angelegt.')),
      );
    }
  }

  /// Feder: Text aus einem Textfeld an Nextcloud senden. Ist Text markiert,
  /// wird nur dieser gesendet, sonst der ganze Inhalt des aktiven Textfelds.
  Future<void> _sendTextToNextcloud(NcKind kind) async {
    final messenger = ScaffoldMessenger.of(context);
    final quill = quillFocus.value;
    if (quill == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Bitte erst in ein Textfeld tippen.')),
      );
      return;
    }
    final notReady = NextcloudDav.notReadyReason();
    if (notReady != null) {
      messenger.showSnackBar(SnackBar(content: Text(notReady)));
      return;
    }
    final controller = quill.controller;
    final sel = controller.selection;
    final plain = controller.document.toPlainText();
    var text = sel.isValid && !sel.isCollapsed
        ? plain.substring(
            sel.start.clamp(0, plain.length).toInt(),
            sel.end.clamp(0, plain.length).toInt(),
          )
        : plain;
    text = text.trim();
    if (text.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Das Textfeld ist leer.')),
      );
      return;
    }
    final created = await showSendToNextcloudDialog(
      context,
      kind: kind,
      candidates: [text],
      problem: null,
    );
    if (created == true && mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text('${kind.label} in Nextcloud angelegt.')),
      );
    }
  }

  /// Feder: Handschrift der Lasso-Auswahl in ein Textfeld umwandeln
  /// (Erkennung auf dem Gerät, Zeile für Zeile).
  /// Feder: Markierte Handschrift als Rufnummer lesen; die erkannte Nummer wird vor dem
  /// Wählen angezeigt und lässt sich korrigieren (Handschrift-Erkennung irrt bei Ziffern).
  Future<void> _callSelection() async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting) return;
    final messenger = ScaffoldMessenger.of(context);
    final strokes = [...select.selectResult.strokes];
    if (strokes.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Im Lasso ist keine Handschrift.')));
      return;
    }
    messenger.showSnackBar(const SnackBar(content: Text('Nummer wird gelesen …'), duration: Duration(seconds: 30)));
    var numbers = <String>[];
    var raw = '';
    String? problem;
    try {
      final candidates = await InkRecognition.recognize(strokes);
      for (final c in candidates) {
        raw = raw.isEmpty ? c : raw;
        for (final n in PhoneNumber.fromHandwriting(c)) {
          if (!numbers.contains(n)) numbers = [...numbers, n];
        }
      }
      if (numbers.isEmpty) problem = 'Keine Rufnummer erkannt.';
    } catch (e) {
      problem = 'Erkennung nicht möglich: $e';
    }
    messenger.hideCurrentSnackBar();
    if (!mounted) return;
    final controller = TextEditingController(text: numbers.isEmpty ? '' : numbers.first);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rufnummer wählen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(problem)),
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('selection-call-number'),
              controller: controller,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Erkannte Nummer (bitte prüfen)', border: OutlineInputBorder()),
            ),
            if (numbers.length > 1) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [for (final n in numbers) ActionChip(label: Text(n), onPressed: () => controller.text = n)],
              ),
            ],
            if (raw.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Gelesen: $raw', style: Theme.of(dialogContext).textTheme.bodySmall)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Abbrechen')),
          FilledButton.icon(
            key: const Key('selection-call-go'),
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.call),
            label: const Text('Anrufen'),
          ),
        ],
      ),
    );
    final number = controller.text.trim();
    controller.dispose();
    if (ok == true && number.isNotEmpty) await Phone.call(number);
  }

  Future<void> _convertSelectionToText() async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting || coreInfo.readOnly) return;
    final messenger = ScaffoldMessenger.of(context);
    final strokes = [...select.selectResult.strokes];
    if (strokes.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Im Lasso ist keine Handschrift.')),
      );
      return;
    }
    final pageIndex = select.selectResult.pageIndex;
    final page = coreInfo.pages[pageIndex];

    Rect boundsOf(Stroke s) {
      var l = double.infinity, t = double.infinity;
      var r = -double.infinity, b = -double.infinity;
      for (final p in s.pointsAsOffsets()) {
        l = math.min(l, p.dx);
        t = math.min(t, p.dy);
        r = math.max(r, p.dx);
        b = math.max(b, p.dy);
      }
      return Rect.fromLTRB(l, t, r, b);
    }

    final boxes = [for (final s in strokes) boundsOf(s)];
    var area = boxes.first;
    for (final b in boxes) {
      area = area.expandToInclude(b);
    }

    messenger.showSnackBar(
      const SnackBar(
        content: Text('Handschrift wird gelesen …'),
        duration: Duration(seconds: 30),
      ),
    );
    final lines = <String>[];
    final rawLines = <String>[];
    String? problem;
    try {
      final groups = LineGrouper.group(
        boxes,
        cell: coreInfo.lineHeight.toDouble(),
      );
      for (final g in groups) {
        final candidates = await InkRecognition.recognize([
          for (final i in g) strokes[i],
        ]);
        final raw = candidates.isEmpty ? '' : candidates.first;
        rawLines.add(raw);
        lines.add(CorrectionDictionary.apply(raw));
      }
      if (lines.every((l) => l.isEmpty)) {
        problem = 'Es wurde kein Text erkannt.';
      }
    } catch (e) {
      problem = 'Erkennung nicht möglich: $e';
    }
    messenger.hideCurrentSnackBar();
    if (!mounted) return;

    final controller = TextEditingController(text: lines.join('\n'));
    var deleteInk = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Handschrift in Text'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(problem),
                  ),
                const Text('Erkannter Text (zum Korrigieren antippen):'),
                const SizedBox(height: 8),
                TextField(contextMenuBuilder: federContextMenu, 
                  controller: controller,
                  minLines: 3,
                  maxLines: 12,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteInk,
                  onChanged: (v) =>
                      setDialogState(() => deleteInk = v ?? true),
                  title: const Text('Handschrift danach löschen'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Als Text einfügen'),
            ),
          ],
        ),
      ),
    );
    final text = controller.text.trim();
    controller.dispose();
    if (ok != true || text.isEmpty || !mounted) return;

    // Korrekturwörterbuch: aus deinen Änderungen lernen.
    final learned = CorrectionDictionary.learn(rawLines.join('\n'), text);
    if (learned > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            learned == 1
                ? 'Gemerkt: 1 Wort wird künftig automatisch korrigiert.'
                : 'Gemerkt: $learned Wörter werden künftig automatisch korrigiert.',
          ),
        ),
      );
    }

    final margin = coreInfo.lineHeight * 0.4;
    var rect = area.inflate(margin);
    final w = math.max(rect.width, 220.0).clamp(140.0, page.size.width).toDouble();
    final h = math.max(rect.height, 90.0).clamp(70.0, page.size.height).toDouble();
    final left = rect.left.clamp(0.0, page.size.width - w).toDouble();
    final top = rect.top.clamp(0.0, page.size.height - h).toDouble();
    rect = Rect.fromLTWH(left, top, w, h);

    final box = FreeTextBox(rect: rect);
    box.quill.controller.document.insert(0, text);
    // etwas größer als der Standardtext, damit es zur Handschrift passt
    box.quill.controller.formatText(
      0,
      text.length,
      flutter_quill.SizeAttribute('${(coreInfo.lineHeight * 1.0).round()}'),
    );
    box.quill.controller.updateSelection(
      const TextSelection.collapsed(offset: 0),
      flutter_quill.ChangeSource.local,
    );

    setState(() {
      if (deleteInk) {
        for (final stroke in strokes) {
          page.strokes.remove(stroke);
        }
        history.recordChange(HistoricDelete(strokes: strokes, images: const []));
      }
      select.unselect();
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          deleteInk
              ? 'Als Textfeld eingefügt. Rückgängig macht erst das Textfeld, dann die Löschung der Handschrift rückgängig.'
              : 'Als Textfeld eingefügt.',
        ),
      ),
    );
  }

  /// Feder: Handschrift der Lasso-Auswahl als Matheaufgabe lesen und lösen
  /// (Erkennung und Rechnen auf dem Gerät).
  Future<void> _solveMathFromSelection() async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting) return;
    final messenger = ScaffoldMessenger.of(context);
    final strokes = [...select.selectResult.strokes];
    if (strokes.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Im Lasso ist keine Handschrift.')),
      );
      return;
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Handschrift wird gelesen …'),
        duration: Duration(seconds: 20),
      ),
    );
    var candidates = <String>[];
    String? problem;
    try {
      candidates = await InkRecognition.recognize(strokes);
      if (candidates.isEmpty) {
        problem = 'Es wurde nichts erkannt. Bitte selbst eintippen.';
      }
    } catch (e) {
      problem = 'Erkennung nicht möglich: $e';
    }
    messenger.hideCurrentSnackBar();
    if (!mounted) return;

    // Lage der Handschrift merken, bevor sich die Auswahl ändert.
    final pageIndex = select.selectResult.pageIndex;
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    for (final stroke in strokes) {
      for (final p in stroke.points) {
        minX = math.min(minX, p.dx);
        maxX = math.max(maxX, p.dx);
        minY = math.min(minY, p.dy);
        maxY = math.max(maxY, p.dy);
      }
    }
    final color = strokes.first.color;

    final text = await showMathSolveDialog(
      context,
      candidates: candidates,
      problem: problem,
    );
    if (text == null || !mounted) return;
    if (!minX.isFinite || pageIndex < 0 || pageIndex >= coreInfo.pages.length) {
      return;
    }
    await _writeHandwrittenResult(
      text,
      color,
      Rect.fromLTRB(minX, minY, maxX, maxY),
      pageIndex,
    );
  }

  /// Feder: Ergebnis in Handschrift-Optik rechts hinter die Aufgabe setzen
  /// (passt nichts mehr daneben, dann darunter).
  Future<void> _writeHandwrittenResult(
    String text,
    Color color,
    Rect task,
    int pageIndex,
  ) async {
    if (coreInfo.readOnly) return;
    final fontSize = (task.height * 0.9).clamp(28.0, 110.0).toDouble();
    final img = await renderHandwriting(text, color, fontSize);
    if (!mounted) return;

    final page = coreInfo.pages[pageIndex];
    final gap = fontSize * 0.4;
    var left = task.right + gap;
    var top = task.center.dy - img.size.height / 2;
    if (page.size.isFinite && left + img.size.width > page.size.width) {
      left = task.left;
      top = task.bottom + gap;
    }
    if (page.size.isFinite) {
      left = left.clamp(0, math.max(0, page.size.width - img.size.width)).toDouble();
      top = top.clamp(0, math.max(0, page.size.height - img.size.height)).toDouble();
    }

    final image = PngEditorImage(
      id: coreInfo.nextImageId++,
      extension: '.png',
      imageProvider: MemoryImage(img.bytes),
      pageIndex: pageIndex,
      pageSize: page.size,
      onMoveImage: onMoveImage,
      onDeleteImage: onDeleteImage,
      onMiscChange: autosaveAfterDelay,
      onLoad: () => setState(() {}),
      assetCache: coreInfo.assetCache,
      dstRect: Rect.fromLTWH(left, top, img.size.width, img.size.height),
    );
    history.recordChange(HistoricAdd(strokes: const [], images: [image]));
    setState(() {
      createPage(pageIndex);
      coreInfo.pages[pageIndex].images.add(image);
    });
    autosaveAfterDelay();
  }

  /// Feder: Tabelle mit handgemalt wirkenden Linien in die Bildmitte setzen.
  Future<void> _insertTable() async {
    if (coreInfo.readOnly) return;
    final spec = await showTableDialog(context);
    if (spec == null || !mounted) return;
    final (pageIndex, center) = _visibleTarget();
    final page = coreInfo.pages[pageIndex];
    final cell = coreInfo.lineHeight.toDouble();
    var cellW = spec.cellWidth * cell;
    final cellH = spec.cellHeight * cell;
    if (page.size.isFinite && spec.cols * cellW > page.size.width - 2 * cell) {
      cellW = (page.size.width - 2 * cell) / spec.cols;
    }
    final w = spec.cols * cellW;
    final h = spec.rows * cellH;
    var left = ((center.dx - w / 2) / cell).round() * cell;
    var top = ((center.dy - h / 2) / cell).round() * cell;
    if (page.size.isFinite) {
      left = left.clamp(cell, math.max(cell, page.size.width - w - cell)).toDouble();
      top = top.clamp(cell, math.max(cell, page.size.height - h - cell)).toDouble();
    }
    top = _freeTop(pageIndex, top, h, cell) ?? top;
    final lines = TableBuilder.grid(
      origin: Offset(left, top),
      cols: spec.cols,
      rows: spec.rows,
      cellW: cellW,
      cellH: cellH,
      rng: math.Random(),
    );
    _addTableStrokes(pageIndex, lines);
  }

  /// Feder: ausgewählte Tabelle (Lasso) um Zeilen unten / Spalten rechts erweitern.
  void _extendTable(int rows, int cols) {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting || coreInfo.readOnly) return;
    final existing = [
      for (final s in select.selectResult.strokes)
        if (s.tableAxis != null) TableLine(s.tableAxis!, s.pointsAsOffsets()),
    ];
    final extra = TableBuilder.extend(
      existing,
      addRows: rows,
      addCols: cols,
      rng: math.Random(),
    );
    if (extra.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tabelle nicht erkannt. Lasso um die ganze Tabelle ziehen.'),
        ),
      );
      return;
    }
    if (rows > 0) _shiftContentBelowTable(select, existing, extra);
    final added = _addTableStrokes(select.selectResult.pageIndex, extra);
    select.selectResult = select.selectResult.copyWith(
      strokes: [...select.selectResult.strokes, ...added],
    );
    setState(() {});
  }

  /// Feder: Beim Erweitern um Zeilen alles unterhalb der Tabelle nach unten
  /// schieben (ein eigener Rückgängig-Schritt), damit Platz entsteht.
  void _shiftContentBelowTable(
    Select select,
    List<TableLine> existing,
    List<TableLine> extra,
  ) {
    double maxY(Iterable<TableLine> lines) => lines
        .expand((l) => l.points)
        .map((p) => p.dy)
        .fold<double>(-double.infinity, math.max);
    final oldBottom = maxY(existing);
    _shiftContentBelow(select, oldBottom, maxY(extra) - oldBottom);
  }

  /// Feder: Alles unterhalb von [oldBottom] (außer der Auswahl) um [delta]
  /// nach unten (oder bei negativem Wert nach oben) schieben, mit Rückgängig.
  void _shiftContentBelow(Select select, double oldBottom, double delta) {
    if (delta.abs() <= 1) return;
    final pageIndex = select.selectResult.pageIndex;
    final page = coreInfo.pages[pageIndex];
    final selected = {...select.selectResult.strokes};
    final selectedImages = {...select.selectResult.images};
    const tolerance = 4.0;

    final strokes = [
      for (final s in page.strokes)
        if (!selected.contains(s) &&
            s.pointsAsOffsets().isNotEmpty &&
            s.pointsAsOffsets().map((p) => p.dy).reduce(math.min) >
                oldBottom + tolerance)
          s,
    ];
    final images = [
      for (final i in page.images)
        if (!selectedImages.contains(i) &&
            i.dstRect.top > oldBottom + tolerance)
          i,
    ];
    if (strokes.isEmpty && images.isEmpty) return;

    final pageBottom = page.size.height;
    for (final s in delta > 0 ? strokes : <Stroke>[]) {
      if (s.pointsAsOffsets().map((p) => p.dy).reduce(math.max) + delta >
          pageBottom) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unterhalb ragt Inhalt über das Seitenende hinaus. '
              'Neue Seite anlegen und dort weiterschreiben.',
            ),
          ),
        );
        break;
      }
    }

    for (final s in strokes) {
      s.shift(Offset(0, delta));
    }
    for (final i in images) {
      i.dstRect = i.dstRect.shift(Offset(0, delta));
    }
    history.recordChange(
      HistoricMove(
        pageIndex: pageIndex,
        prevPageIndex: pageIndex,
        strokes: strokes,
        images: images,
        offset: Rect.fromLTRB(0, delta, 0, delta),
      ),
    );
  }

  /// Wandelt Tabellenlinien in Striche mit dem aktuellen Stift um.
  List<Stroke> _addTableStrokes(int pageIndex, List<TableLine> lines) {
    final pen = Pen.currentPen;
    final page = coreInfo.pages[pageIndex];
    final strokes = [
      for (final line in lines)
        Stroke(
          color: pen.color,
          pressureEnabled: pen.pressureEnabled,
          options: pen.options.copyWith(isComplete: true),
          pageIndex: pageIndex,
          page: page,
          toolId: pen.toolId,
          tableAxis: line.axis,
        )..addPoints(line.points),
    ];
    setState(() => page.strokes.addAll(strokes));
    history.recordChange(HistoricAdd(strokes: strokes, images: const []));
    autosaveAfterDelay();
    return strokes;
  }

  /// Feder: Strichdicke und/oder Größe der Lasso-Auswahl ändern (mit Rückgängig).
  void _adjustSelection({double thickness = 1, double scale = 1}) {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting || coreInfo.readOnly) return;
    final old = [...select.selectResult.strokes];
    if (old.isEmpty) return;
    final pageIndex = select.selectResult.pageIndex;
    final page = coreInfo.pages[pageIndex];

    var minX = double.infinity, minY = double.infinity;
    for (final s in old) {
      for (final p in s.pointsAsOffsets()) {
        minX = math.min(minX, p.dx);
        minY = math.min(minY, p.dy);
      }
    }
    final origin = Offset(minX, minY);
    final updated = <Stroke>[];
    for (final s in old) {
      var n = s;
      if (thickness != 1) n = n.withSizeFactor(thickness);
      if (scale != 1) n = n.scaledAbout(origin, scale);
      updated.add(n);
    }

    setState(() {
      for (final s in old) {
        page.strokes.remove(s);
      }
      for (final s in updated) {
        page.insertStroke(s);
      }
      select.selectResult = select.selectResult.copyWith(strokes: updated);
    });
    history.recordChange(HistoricReplace(removed: old, added: updated));
    // Tabelle skaliert: Inhalt darunter um die Höhenänderung mitnehmen.
    if (scale != 1 && old.any((s) => s.tableAxis != null)) {
      double bottom(Iterable<Stroke> list) => list
          .expand((s) => s.pointsAsOffsets())
          .map((p) => p.dy)
          .fold<double>(-double.infinity, math.max);
      final oldBottom = bottom(old);
      _shiftContentBelow(select, oldBottom, bottom(updated) - oldBottom);
    }
    autosaveAfterDelay();
  }

  /// Feder: Lasso-Auswahl als eigene Vorlage speichern (nur lokal auf dem Gerät).
  Future<void> _saveSelectionAsTemplate() async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting) return;
    final strokes = [...select.selectResult.strokes];
    final images = [...select.selectResult.images];
    if (strokes.isEmpty && images.isEmpty) return;

    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Als Vorlage speichern'),
        content: TextField(contextMenuBuilder: federContextMenu, 
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Name der Vorlage',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;

    if (await CustomTemplates.exists(name)) {
      if (!mounted) return;
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('„$name" gibt es schon'),
          content: const Text('Die vorhandene Vorlage ersetzen?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Ersetzen'),
            ),
          ],
        ),
      );
      if (overwrite != true) return;
    }

    try {
      final skipped = await CustomTemplates.save(
        name,
        strokes: strokes,
        images: images,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            skipped == 0
                ? 'Vorlage „$name" gespeichert.'
                : 'Vorlage „$name" gespeichert, $skipped Bild(er) konnten nicht übernommen werden.',
          ),
        ),
      );
    } catch (e, st) {
      log.severe('Vorlage speichern fehlgeschlagen: $e', e, st);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Vorlage konnte nicht gespeichert werden: $e')),
      );
    }
  }

  /// Feder: Eigene Vorlage an der sichtbaren, freien Stelle der Seite einfügen.
  Future<void> _applyCustomTemplate(String name) async {
    if (coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final template = await CustomTemplates.load(name);
    if (template == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Vorlage „$name" konnte nicht geladen werden.')),
        );
      }
      return;
    }
    final (pageIndex, center) = _visibleTarget();
    final page = coreInfo.pages[pageIndex];
    final cell = coreInfo.lineHeight.toDouble();
    var top = ((center.dy - 6 * cell) / cell).round() * cell;
    top = top
        .clamp(cell, math.max(cell, page.size.height - template.size.height - cell))
        .toDouble();
    top = _freeTop(pageIndex, top, template.size.height, cell) ?? top;
    var left = (page.size.width - template.size.width) / 2;
    if (page.size.isFinite) {
      left = left.clamp(0, math.max(0, page.size.width - template.size.width)).toDouble();
    }
    final shift = Offset(left, top);

    final strokes = [
      for (final s in template.strokes)
        s.copy()
          ..shift(shift)
          ..pageIndex = pageIndex
          ..page = page,
    ];
    final images = <EditorImage>[
      for (final (ext, bytes, rect) in template.images)
        PngEditorImage(
          id: coreInfo.nextImageId++,
          extension: ext,
          imageProvider: MemoryImage(bytes),
          pageIndex: pageIndex,
          pageSize: page.size,
          onMoveImage: onMoveImage,
          onDeleteImage: onDeleteImage,
          onMiscChange: autosaveAfterDelay,
          onLoad: () => setState(() {}),
          assetCache: coreInfo.assetCache,
          dstRect: rect.shift(shift),
        ),
    ];

    setState(() {
      createPage(pageIndex);
      page.strokes.addAll(strokes);
      page.images.addAll(images);
    });
    history.recordChange(HistoricAdd(strokes: strokes, images: images));
    autosaveAfterDelay();
  }

  /// Feder: Sucht auf der Seite einen waagerechten Streifen der Höhe [height],
  /// in dem noch nichts steht – zuerst ab [preferred] nach unten, dann nach oben.
  /// Gibt null zurück, wenn kein freier Streifen existiert.
  double? _freeTop(int pageIndex, double preferred, double height, double cell) {
    final page = coreInfo.pages[pageIndex];
    final spans = <(double, double)>[];
    for (final s in page.strokes) {
      final ys = s.pointsAsOffsets().map((p) => p.dy);
      if (ys.isEmpty) continue;
      spans.add((ys.reduce(math.min), ys.reduce(math.max)));
    }
    for (final i in page.images) {
      spans.add((i.dstRect.top, i.dstRect.bottom));
    }
    final pad = cell * 0.5;
    bool free(double top) => !spans.any(
      (s) => s.$1 < top + height + pad && s.$2 > top - pad,
    );
    final maxTop = page.size.height - height - cell;
    for (var t = preferred; t <= maxTop; t += cell) {
      if (free(t)) return t;
    }
    for (var t = preferred - cell; t >= cell; t -= cell) {
      if (free(t)) return t;
    }
    return null;
  }

  /// Feder: Vorlage wählen und an der sichtbaren Stelle der geöffneten Seite
  /// einfügen (ein Rückgängig-Schritt). Vorhandener Inhalt bleibt unberührt.
  Future<void> _insertTemplate() async {
    if (coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final custom = await CustomTemplates.list();  // Namen
    if (!mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final mine = [...custom];
        return StatefulBuilder(
          builder: (context, setSheet) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.7,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(title: Text('Vorlage einfügen')),
                  for (final t in NoteTemplate.values)
                    ListTile(
                      leading: const Icon(Icons.assignment_outlined),
                      title: Text(t.label),
                      onTap: () => Navigator.of(context).pop(t),
                    ),
                  if (mine.isNotEmpty)
                    const ListTile(
                      dense: true,
                      title: Text('Eigene Vorlagen'),
                    ),
                  for (final t in mine)
                    ListTile(
                      leading: const Icon(Icons.bookmark_outline),
                      title: Text(t),
                      onTap: () => Navigator.of(context).pop(t),
                      trailing: IconButton(
                        tooltip: 'Vorlage löschen',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: Text('„$t" löschen?'),
                              content: const Text(
                                'Die Vorlage wird endgültig gelöscht, auch auf deinen '
                                'anderen Geräten (Nextcloud). '
                                'Bereits eingefügte Inhalte in Notizen bleiben.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(context).pop(false),
                                  child: const Text('Abbrechen'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.of(context).pop(true),
                                  child: const Text('Löschen'),
                                ),
                              ],
                            ),
                          );
                          if (ok != true) return;
                          await CustomTemplates.delete(t);
                          setSheet(() => mine.remove(t));
                        },
                      ),
                    ),
                  if (mine.isEmpty)
                    const ListTile(
                      dense: true,
                      title: Text(
                        'Eigene Vorlagen: im Lasso-Menü „Als Vorlage speichern".',
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (choice is String) {
      await _applyCustomTemplate(choice);
      return;
    }
    final template = choice is NoteTemplate ? choice : null;
    if (template == null || !mounted) return;

    final (pageIndex, center) = _visibleTarget();
    final page = coreInfo.pages[pageIndex];
    final cell = coreInfo.lineHeight.toDouble();
    // Oberkante: etwas oberhalb der Bildschirmmitte, auf Kästchen gerastert.
    var top = ((center.dy - 6 * cell) / cell).round() * cell;
    top = top.clamp(2 * cell, math.max(2 * cell, page.size.height - 8 * cell)).toDouble();
    var content = NoteTemplates.build(
      template,
      page: page.size,
      cell: cell,
      date: DateTime.now(),
      rng: math.Random(),
      top: top,
    );
    final height = content.maxY - top;
    final freeTop = _freeTop(pageIndex, top, height, cell);
    if (freeTop != null && (freeTop - top).abs() > 1) {
      content = NoteTemplates.build(
        template,
        page: page.size,
        cell: cell,
        date: DateTime.now(),
        rng: math.Random(),
        top: freeTop,
      );
    }
    if (content.skipped > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${content.skipped} Abschnitt(e) passten nicht mehr auf die Seite '
            'und wurden weggelassen. Tipp: weiter oben einfügen oder neue Seite.',
          ),
        ),
      );
    }

    // Fester, einfacher Strich: Spezialstifte (Feder, Glitzer …) würden Linien
    // doppeln oder verfälschen.
    final pen = Pen.ballpointPen();
    const ink = Color(0xFF263238);
    Stroke makeStroke(List<Offset> points, int? axis) => Stroke(
      color: ink,
      pressureEnabled: pen.pressureEnabled,
      options: pen.options.copyWith(isComplete: true),
      pageIndex: pageIndex,
      page: page,
      toolId: pen.toolId,
      tableAxis: axis,
    )..addPoints(points);

    final strokes = [
      for (final u in content.underlines) makeStroke(u, null),
      for (final l in content.tableLines) makeStroke(l.points, l.axis),
    ];

    final images = <EditorImage>[];
    for (final text in content.texts) {
      final img = await renderHandwriting(text.text, ink, text.fontSize);
      if (!mounted) return;
      images.add(
        PngEditorImage(
          id: coreInfo.nextImageId++,
          extension: '.png',
          imageProvider: MemoryImage(img.bytes),
          pageIndex: pageIndex,
          pageSize: page.size,
          onMoveImage: onMoveImage,
          onDeleteImage: onDeleteImage,
          onMiscChange: autosaveAfterDelay,
          onLoad: () => setState(() {}),
          assetCache: coreInfo.assetCache,
          dstRect: Rect.fromLTWH(
            text.topLeft.dx,
            text.topLeft.dy,
            img.size.width,
            img.size.height,
          ),
        ),
      );
    }

    setState(() {
      createPage(pageIndex);
      page.strokes.addAll(strokes);
      page.images.addAll(images);
    });
    history.recordChange(HistoricAdd(strokes: strokes, images: images));
    autosaveAfterDelay();
  }

  /// Feder: Text-Stempel als Bild in die Bildmitte legen.
  Future<void> _placeTextStamp(String text, Color color, {bool plain = false, bool diary = false}) async {
    final bytes = await renderTextStamp(text, color, plain: plain, diary: diary);
    // Dialog erst ganz schließen lassen, sonst deaktiviert dessen
    // Abschlussgeste den neuen Rahmen sofort wieder.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    _lastPickedImages = const [];
    _topStampPlacement = diary;
    try {
      await _pickPhotos([_PhotoInfo(bytes, '.png')]);
    } finally {
      _topStampPlacement = false;
    }
    for (final image in _lastPickedImages) {
      image.stamp = true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    for (final image in _lastPickedImages) {
      image.reactivate = true;
      image.notifyListenersPlease();
    }
  }

  List<EditorImage> _lastPickedImages = const [];

  /// Tagebuch-Zeitstempel: oben mittig auf der Seite statt in Bildmitte/Fotoleiste.
  bool _topStampPlacement = false;

  /// Prompts the user to pick photos from their device.
  /// Returns the number of photos picked.
  ///
  /// If [photoInfos] is provided, it will be used instead of the file picker.
  Future<int> _pickPhotos([List<_PhotoInfo>? photoInfos]) async {
    if (coreInfo.readOnly) return 0;

    photoInfos ??= await _pickPhotosFromChosenSource();
    if (photoInfos.isEmpty) return 0;

    // Neue Bilder erscheinen in der Mitte des sichtbaren Bereichs.
    final (currentPageIndex, visibleCenter) = _visibleTarget();
    var staggerCount = 0;

    /// Some Android platforms allow selecting a pdf here.
    /// Tell user to use the Import PDF function instead.
    var triedToPickPdf = false;

    final images = <EditorImage>[];
    for (final _PhotoInfo photoInfo in photoInfos) {
      if (photoInfo.extension.toLowerCase() == '.pdf') {
        triedToPickPdf = true;
        continue;
      } else if (photoInfo.extension.toLowerCase() == '.svg') {
        images.add(
          SvgEditorImage(
            id: coreInfo.nextImageId++,
            svgString: utf8.decode(photoInfo.bytes),
            svgFile: null,
            pageIndex: currentPageIndex,
            pageSize: coreInfo.pages[currentPageIndex].size,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          )..centerHint = (_topStampPlacement && coreInfo.pages[currentPageIndex].size.isFinite
                  ? Offset(coreInfo.pages[currentPageIndex].size.width / 2, coreInfo.pages[currentPageIndex].size.height * 0.05)
                  : visibleCenter) + Offset(24.0, 24.0) * (staggerCount++).toDouble(),
        );
      } else {
        images.add(
          PngEditorImage(
            id: coreInfo.nextImageId++,
            extension: photoInfo.extension,
            imageProvider: MemoryImage(photoInfo.bytes),
            pageIndex: currentPageIndex,
            pageSize: coreInfo.pages[currentPageIndex].size,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          )..centerHint = (_topStampPlacement && coreInfo.pages[currentPageIndex].size.isFinite
                  ? Offset(coreInfo.pages[currentPageIndex].size.width / 2, coreInfo.pages[currentPageIndex].size.height * 0.05)
                  : visibleCenter) + Offset(24.0, 24.0) * (staggerCount++).toDouble(),
        );
      }
    }

    // Feder-Tagebuch: Fotos kommen in die Fotoleiste am unteren Seitenrand.
    if (Diary.isDiaryPath(coreInfo.filePath) && images.isNotEmpty && !_topStampPlacement) {
      final ps = coreInfo.pages[currentPageIndex].size;
      if (ps.isFinite) {
        var slot = coreInfo.pages[currentPageIndex].images
            .where((i) => i.inStrip)
            .length;
        for (final image in images) {
          image
            ..inStrip = true
            ..rowSlot = slot++;
        }
      }
    }

    _lastPickedImages = images;
    if (images.isNotEmpty) {
      // use the Select tool so that the user can move the new image
      currentTool = Select.currentSelect;

      history.recordChange(HistoricAdd(strokes: const [], images: images));
      setState(() {
        createPage(currentPageIndex);
        coreInfo.pages[currentPageIndex].images.addAll(images);
      });
      autosaveAfterDelay();
    }

    if (triedToPickPdf && mounted) {
      await showDialog(
        context: context,
        builder: (context) => AdaptiveAlertDialog(
          title: Text(t.editor.photoPdfError.title),
          content: Text(t.editor.photoPdfError.message),
          actions: [
            CupertinoDialogAction(
              child: Text(t.common.done),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }

    return images.length;
  }

  /// Schneidet Fotos am Lassorand: ganz innen = ausgewählt, teilweise =
  /// in zwei Fotos geteilt (innen ausgewählt, außen bleibt), außen = unberührt.
  void _cutImages(
    Select select,
    EditorPage page,
    List<EditorImage> removedImages,
    List<EditorImage> addedImages,
  ) {
    final path = select.selectResult.path;
    final lasso = select.lassoPoints;
    if (lasso.length < 3) return;
    for (final image in List.of(page.images)) {
      if (image.inStrip && Diary.isDiaryPath(coreInfo.filePath)) continue;
      final rect = image.dstRect;
      if (rect.isEmpty) continue;
      // Anteil der Abtastpunkte des Fotos, die im Lasso liegen.
      const n = 14;
      var inside = 0;
      for (int ix = 0; ix < n; ix++) {
        for (int iy = 0; iy < n; iy++) {
          final p = Offset(
            rect.left + rect.width * (ix + 0.5) / n,
            rect.top + rect.height * (iy + 0.5) / n,
          );
          if (path.contains(p)) inside++;
        }
      }
      if (inside == 0) continue;
      if (inside == n * n) {
        select.selectResult.images.add(image);
        continue;
      }
      // Das ganze (ungeschnittene) Foto in Seitenkoordinaten.
      final fullW = rect.width / image.crop.width;
      final fullH = rect.height / image.crop.height;
      final fullLeft = rect.left - image.crop.left * fullW;
      final fullTop = rect.top - image.crop.top * fullH;
      final fractions = [
        for (final p in lasso)
          Offset((p.dx - fullLeft) / fullW, (p.dy - fullTop) / fullH),
      ];
      EditorImage? piece(bool isInside) {
        final layers = [
          ...image.clip,
          ImageClip(inside: isInside, points: fractions),
        ];
        final visible = ImageClip.pathFor(layers, Size(fullW, fullH)).getBounds();
        final cropNew = Rect.fromLTRB(
          visible.left / fullW,
          visible.top / fullH,
          visible.right / fullW,
          visible.bottom / fullH,
        ).intersect(image.crop);
        if (cropNew.isEmpty || cropNew.width < 0.005 || cropNew.height < 0.005) {
          return null;
        }
        return image.clone()
          ..id = coreInfo.nextImageId++
          ..newImage = false
          ..clip = layers
          ..crop = cropNew
          ..dstRect = Rect.fromLTWH(
            fullLeft + cropNew.left * fullW,
            fullTop + cropNew.top * fullH,
            cropNew.width * fullW,
            cropNew.height * fullH,
          );
      }

      final inner = piece(true);
      final outer = piece(false);
      page.images.remove(image);
      final pieces = [?outer, ?inner];
      page.images.addAll(pieces);
      removedImages.add(image);
      addedImages.addAll(pieces);
      if (inner != null) select.selectResult.images.add(inner);
    }
  }

  /// Seite und Mitte (Seitenkoordinaten) des gerade sichtbaren Bereichs.
  (int, Offset) _visibleTarget() {
    final size = MediaQuery.sizeOf(context);
    final screenCenter = Offset(size.width / 2, size.height / 2);
    final index = (onWhichPageIsFocalPoint(screenCenter) ?? currentPageIndex)
        .clamp(0, coreInfo.pages.length - 1);
    final page = coreInfo.pages[index];
    final box = page.renderBox;
    var local = box != null
        ? box.globalToLocal(screenCenter)
        : Offset(page.size.width / 2, page.size.height / 2);
    local = Offset(
      local.dx.clamp(0, page.size.width).toDouble(),
      local.dy.clamp(0, page.size.height).toDouble(),
    );
    return (index, local);
  }

  /// Fragt, woher die Fotos kommen sollen.
  Future<List<_PhotoInfo>> _pickPhotosFromChosenSource() async {
    final source = await showModalBottomSheet<PhotoSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Foto einfügen aus …')),
            for (final s in PhotoSource.values)
              ListTile(
                leading: Icon(switch (s) {
                  PhotoSource.gallery => Icons.photo_library,
                  PhotoSource.camera => Icons.photo_camera,
                  PhotoSource.googlePhotos => Icons.cloud,
                  PhotoSource.ente => Icons.lock,
                  PhotoSource.files => Icons.folder_open,
                }),
                title: Text(s.label),
                onTap: () => Navigator.of(context).pop(s),
              ),
          ],
        ),
      ),
    );
    if (source == null) return const [];
    if (source == PhotoSource.files) return _pickPhotosWithFilePicker();

    // Tagebuch: eigene Kamera, startet mit der Selfie-Kamera (manche Hersteller-Kameras ignorieren die Vorgabe).
    if (source == PhotoSource.camera && Diary.isDiaryPath(coreInfo.filePath)) {
      final tmp = await FederCameraPage.open(context, video: false);
      if (tmp == null) return const [];
      final file = File(tmp);
      try {
        return [_PhotoInfo(await file.readAsBytes(), '.jpg')];
      } finally {
        try {
          await file.delete();
        } on Object {
          // Zwischenspeicher wird von Android geleert
        }
      }
    }

    if (!stows.maxImageSize.loaded) await stows.maxImageSize.waitUntilRead();
    try {
      final picked = await PhotoSources.pick(
        source,
        maxSize: stows.maxImageSize.value.round(),
        // Tagebuch: Selfie-Kamera vorwählen (Umschalten bleibt möglich).
        frontCamera: Diary.isDiaryPath(coreInfo.filePath),
      );
      return [for (final p in picked) _PhotoInfo(p.bytes, p.extension)];
    } on PhotoSourceUnavailable {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${source.label} ist nicht installiert oder bietet keine '
              'Bildauswahl für andere Apps an. Nimm "Galerie (System)" oder '
              '"Dateien durchsuchen".',
            ),
          ),
        );
      }
      return const [];
    }
  }

  // ---- Foto auf andere Seite: Loslassen und Ziel antippen ----

  /// Wird nach dem Ziehen eines Fotos aufgerufen. Liegt die Mitte des Fotos
  /// auf einer anderen Seite, wechselt es dorthin.
  bool _onDropImage(EditorImage image, Rect startRect) {
    final from = image.pageIndex;
    if (from < 0 || from >= coreInfo.pages.length) return false;
    final fromBox = coreInfo.pages[from].renderBox;
    if (fromBox == null) return false;
    final globalCenter = fromBox.localToGlobal(image.dstRect.center);
    final to = onWhichPageIsFocalPoint(globalCenter);
    if (to == null || to == from) {
      // Ins Leere gezogen: zurück an den Rand der eigenen Seite.
      final size = coreInfo.pages[from].size;
      final r = image.dstRect;
      final fixed = Rect.fromLTWH(
        r.left.clamp(0, math.max(0, size.width - r.width)).toDouble(),
        r.top.clamp(0, math.max(0, size.height - r.height)).toDouble(),
        r.width,
        r.height,
      );
      if (fixed != r) {
        image.dstRect = fixed;
        onMoveImage(
          image,
          Rect.fromLTRB(
            fixed.left - startRect.left,
            fixed.top - startRect.top,
            fixed.right - startRect.right,
            fixed.bottom - startRect.bottom,
          ),
        );
        return true;
      }
      return false;
    }
    final toBox = coreInfo.pages[to].renderBox;
    if (toBox == null) return false;
    final newTopLeft = toBox.globalToLocal(
      fromBox.localToGlobal(image.dstRect.topLeft),
    );
    _transferImage(image, from, to, startRect, newTopLeft);
    return true;
  }

  void _transferImage(
    EditorImage image,
    int from,
    int to,
    Rect startRect,
    Offset newTopLeft,
  ) {
    final size = coreInfo.pages[to].size;
    final w = image.dstRect.width;
    final h = image.dstRect.height;
    final left = newTopLeft.dx.clamp(0, math.max(0, size.width - w)).toDouble();
    final top = newTopLeft.dy.clamp(0, math.max(0, size.height - h)).toDouble();
    setState(() {
      moveImageToPage(image, from, to);
      image.dstRect = Rect.fromLTWH(left, top, w, h);
    });
    final dx = left - startRect.left;
    final dy = top - startRect.top;
    history.recordChange(
      HistoricMove(
        pageIndex: to,
        prevPageIndex: from,
        strokes: const [],
        images: [image],
        offset: Rect.fromLTRB(dx, dy, dx, dy),
      ),
    );
    autosaveAfterDelay();
  }

  EditorImage? _targetImage;
  Offset? _targetDownPosition;
  int? _targetDownTime;

  void _startImageTarget(EditorImage image) {
    _targetImage = image;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(persist: false, 
        duration: const Duration(days: 1),
        content: const Text('Tippe auf die Stelle, an der das Foto stehen soll.'),
        action: SnackBarAction(label: 'Abbrechen', onPressed: _cancelImageTarget),
      ),
    );
  }

  void _cancelImageTarget() {
    _targetImage = null;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  void _targetPointerDown(PointerDownEvent e) {
    if (_targetImage == null) return;
    _targetDownPosition = e.position;
    _targetDownTime = DateTime.now().millisecondsSinceEpoch;
  }

  void _targetPointerUp(PointerUpEvent e) {
    final image = _targetImage;
    final down = _targetDownPosition;
    final time = _targetDownTime;
    _targetDownPosition = null;
    _targetDownTime = null;
    if (image == null || down == null || time == null) return;
    // nur ein kurzer Tipp zählt, kein Wischen
    if ((e.position - down).distance > 24) return;
    if (DateTime.now().millisecondsSinceEpoch - time > 700) return;
    final to = onWhichPageIsFocalPoint(e.position);
    if (to == null) return;
    final from = image.pageIndex;
    final box = coreInfo.pages[to].renderBox;
    if (box == null) return;
    final local = box.globalToLocal(e.position);
    final start = image.dstRect;
    final newTopLeft = Offset(
      local.dx - start.width / 2,
      local.dy - start.height / 2,
    );
    _cancelImageTarget();
    if (to == from) {
      final size = coreInfo.pages[to].size;
      final left = newTopLeft.dx
          .clamp(0, math.max(0, size.width - start.width))
          .toDouble();
      final top = newTopLeft.dy
          .clamp(0, math.max(0, size.height - start.height))
          .toDouble();
      setState(() {
        image.dstRect = Rect.fromLTWH(left, top, start.width, start.height);
      });
      onMoveImage(
        image,
        Rect.fromLTRB(
          left - start.left,
          top - start.top,
          left + start.width - start.right,
          top + start.height - start.bottom,
        ),
      );
    } else {
      _transferImage(image, from, to, start, newTopLeft);
    }
  }

  Future<List<_PhotoInfo>> _pickPhotosWithFilePicker() async {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      type: FileType.custom,
      // Taken from
      // https://github.com/brendan-duncan/image/blob/main/doc/formats.md
      // (plus .svg)
      allowedExtensions: [
        'jpg',
        'jpeg',
        'png',
        'gif',
        'tiff',
        'bmp',
        'tga',
        'ico',
        'pvrtc',
        'svg',
        'webp',
        'psd',
        'exr',
      ],
    );
    if (files.isEmpty) return const [];

    return Future.wait([
      for (final file in files)
        () async {
          final extension = p.extension(file.path ?? file.name);
          if (extension.isEmpty) return null;
          final bytes = await file.readAsBytes();
          return _PhotoInfo(bytes, extension);
        }(),
    ]).then((list) => list.nonNulls.toList());
  }

  /// Prompts the user to pick a PDF to import.
  /// Returns whether a PDF was picked.
  Future<bool> importPdf() async {
    if (coreInfo.readOnly) return false;
    if (!Editor.canRasterPdf) return false;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (file == null) return false;

    return importPdfFromFilePath(file.path!);
  }

  Future<bool> importPdfFromFilePath(String path) async {
    final pdfDocument = await coreInfo.assetCache.pdfDocumentCache.load(path);
    final total = pdfDocument.pages.length;

    // Feder: Bei sehr großen PDFs erst nach dem Seitenbereich fragen (jede Seite wird eine Notizseite).
    PdfImportRange? range = PdfImportRange.clamp(total, 1, total);
    if (range == null) return false;
    if (total > PdfImportRange.askAbove) {
      if (!mounted) {
        range = PdfImportRange.suggest(total); // ohne Fenster: nur die ersten Seiten
      } else {
        range = await askPdfImportRange(context, total);
        if (range == null) return false;
      }
    }

    final r = range;
    final watch = Stopwatch()..start();
    final rssBefore = ProcessInfo.currentRss;
    final progress = ValueNotifier<int>(0);
    final showProgress = r.count > 30 && mounted;
    if (showProgress) {
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (c) => PopScope(
            canPop: false,
            child: AlertDialog(
              title: const Text('Seiten werden angelegt'),
              content: ValueListenableBuilder<int>(
                valueListenable: progress,
                builder: (c, v, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(value: v / r.count),
                    const SizedBox(height: 8),
                    Text('$v von ${r.count}'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }

    final recordHistory = r.count <= PdfImportRange.undoUpTo;
    final emptyPage = coreInfo.pages.removeLast();
    assert(emptyPage.isEmpty);

    try {
      for (var n = r.from; n <= r.to; n++) {
        final pdfPage = pdfDocument.pages[n - 1];
        assert(pdfPage.pageNumber >= 1, 'pdfrx page numbers start at 1');

        // resize to [defaultWidth] to keep pen sizes consistent
        final pageSize = Size(
          EditorPage.defaultWidth,
          EditorPage.defaultWidth * pdfPage.height / pdfPage.width,
        );

        final page = EditorPage(
          size: pageSize,
          backgroundImage: PdfEditorImage(
            id: coreInfo.nextImageId++,
            pdfBytes: null,
            pdfFile: File(path),
            pdfPage: pdfPage.pageNumber - 1,
            pageIndex: coreInfo.pages.length,
            pageSize: pageSize,
            naturalSize: pdfPage.size,
            onMoveImage: onMoveImage,
            onDeleteImage: onDeleteImage,
            onMiscChange: autosaveAfterDelay,
            onLoad: () => setState(() {}),
            assetCache: coreInfo.assetCache,
          ),
        );
        coreInfo.pages.add(page);
        if (recordHistory) {
          history.recordChange(
            HistoricPageInsert(pageIndex: coreInfo.pages.length - 1, page: page),
          );
        }
        if (showProgress && (n - r.from) % 25 == 0) {
          progress.value = n - r.from + 1;
          await Future<void>.delayed(Duration.zero); // Oberfläche zwischendurch bedienen lassen
        }
      }
    } finally {
      coreInfo.pages.add(emptyPage);
      if (showProgress && mounted) Navigator.of(context, rootNavigator: true).pop();
      progress.dispose();
    }
    if (mounted) setState(() {});

    log.info(
      'PDF-Import: ${r.count} von $total Seiten in ${watch.elapsedMilliseconds} ms, '
      'Speicher ${(rssBefore / 1048576).round()} -> ${(ProcessInfo.currentRss / 1048576).round()} MB, '
      'Rückgängig ${recordHistory ? "ja" : "nein (zu viele Seiten)"}',
    );

    autosaveAfterDelay();

    return true;
  }

  Future paste() async {
    /// Maps image formats to their file extension.
    const Map<SimpleFileFormat, String> formats = {
      Formats.jpeg: '.jpeg',
      Formats.png: '.png',
      Formats.gif: '.gif',
      Formats.tiff: '.tiff',
      Formats.bmp: '.bmp',
      Formats.ico: '.ico',
      Formats.svg: '.svg',
      Formats.webp: '.webp',
    };

    final reader = await SystemClipboard.instance?.read();
    if (reader == null) return;

    final List<_PhotoInfo> photoInfos = [];
    final List<ReadProgress> progresses = [];

    for (final format in formats.keys) {
      if (!reader.canProvide(format)) continue;
      final progress = reader.getFile(format, (file) async {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in file.getStream()) {
          builder.add(chunk);
        }

        final bytes = builder.takeBytes();
        if (bytes.isEmpty) {
          log.warning('Pasted empty file: $file (${formats[format]})');
          return;
        }

        final String extension;
        if (file.fileName != null) {
          extension = file.fileName!.substring(file.fileName!.lastIndexOf('.'));
        } else {
          extension = formats[format]!;
        }

        photoInfos.add(_PhotoInfo(bytes, extension));
      });
      if (progress != null) progresses.add(progress);
    }

    while (progresses.isNotEmpty) {
      progresses.removeWhere((progress) => progress.fraction.value == 1);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    await _pickPhotos(photoInfos);
  }

  Future exportAsPdf(BuildContext context) async {
    final pdf = await DiaryExport.notePdf(coreInfo, context);
    final bytes = await pdf.save();
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.pdf',
      bytes,
      context: context,
    );
  }

  /// Feder: Notiz drucken. Erst die Seiten wählen (alle, aktuelle oder ein Bereich), dann der Android-Druckdialog.
  Future<void> _printNote(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final pdf = await DiaryExport.notePdf(coreInfo, context);
      final bytes = await pdf.save();
      if (!context.mounted) return;
      await PdfPrint.printPdf(context, bytes, coreInfo.fileName, current: currentPageIndex);
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Drucken fehlgeschlagen: $e')));
    }
  }

  /// Feder: Nur die markierten Seiten als PDF exportieren.
  Future<void> _exportPagesAsPdf(List<int> pageIndexes) async {
    if (pageIndexes.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final subset = coreInfo.copyWith(
        pages: [
          for (final i in pageIndexes)
            if (i >= 0 && i < coreInfo.pages.length) coreInfo.pages[i],
        ],
      );
      final pdf = await DiaryExport.notePdf(
        coreInfo,
        context,
        pages: subset,
        dropEmptyLastPage: false,
      );
      final bytes = await pdf.save();
      if (!mounted) return;
      await FileManager.exportFile(
        '${coreInfo.fileName}.pdf',
        bytes,
        context: context,
      );
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(content: Text('PDF-Export fehlgeschlagen: $e')),
      );
    }
  }

  /// Exports the current note as an SBA (Saber Archive) file.
  Future exportAsSba(BuildContext context) async {
    final sba = await coreInfo.saveToSba(currentPageIndex: currentPageIndex);
    if (!context.mounted) return;
    await FileManager.exportFile(
      '${coreInfo.fileName}.fba',
      Uint8List.fromList(sba),
      context: context,
    );
  }

  /// Exports the current page as a PNG image file.
  ///
  /// This captures the canvas natively via [EditorExporter.screenshotPage],
  /// which guarantees the correct background color and omits UI elements
  /// like selection bounds or the text cursor. It computes a dynamic [pixelRatio]
  /// to ensure high quality while averting Out-Of-Memory exceptions on large canvases.
  Future exportAsPng(BuildContext context) async {
    final page = coreInfo.pages[currentPageIndex];

    const maxRasterizableSize = 3000.0;
    var targetPixelRatio = maxRasterizableSize / page.size.longestSide;
    if (targetPixelRatio > 1) targetPixelRatio = 1;

    try {
      final image = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: currentPageIndex,
        rasterizeAllStrokes: true,
        pixelRatio: targetPixelRatio,
      );
      final pngBytes = await image.toByteData(format: .png);
      image.dispose();

      if (!context.mounted) return;
      await FileManager.exportFile(
        '${coreInfo.fileName}_page_${currentPageIndex + 1}.png',
        pngBytes!.buffer.asUint8List(),
        isImage: true,
        context: context,
      );
    } catch (e, st) {
      log.severe('Failed to export PNG', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final platform = Theme.of(context).platform;
    final isToolbarVertical =
        stows.editorToolbarAlignment.value == .left ||
        stows.editorToolbarAlignment.value == .right;

    final Widget canvas = CanvasGestureDetector(
      key: _canvasGestureDetectorKey,
      filePath: coreInfo.filePath,
      isDrawGesture: isDrawGesture,
      onInteractionEnd: onInteractionEnd,
      onDrawStart: onDrawStart,
      onDrawUpdate: onDrawUpdate,
      onDrawEnd: onDrawEnd,
      onHovering: onHovering,
      onHoveringEnd: onHoveringEnd,
      onStylusButtonChanged: onStylusButtonChanged,
      updatePointerData: updatePointerData,
      undo: undo,
      redo: redo,
      pages: coreInfo.pages,
      horizontal: horizontalPaging,
      initialPageIndex: coreInfo.initialPageIndex,
      pageBuilder: pageBuilder,
      isTextEditing: () => currentTool == Tool.textEditing,
      placeholderPageBuilder: (BuildContext context, int pageIndex) {
        return Canvas(
          path: coreInfo.filePath,
          page: coreInfo.pages[pageIndex],
          pageIndex: 0,
          textEditing: false,
          coreInfo: EditorCoreInfo.placeholder,
          currentStroke: null,
          currentStrokeDetectedShape: null,
          currentSelection: null,
          placeholder: true,
          setAsBackground: null,
          currentTool: currentTool,
          currentScale: double.minPositive,
        );
      },
      transformationController: _transformationController,
    );

    final readonlyBanner = ReadOnlyBanner(
      coreInfo.readOnlyReason,
      action: coreInfo.readOnlyReason == .versionTooNew
          ? showVersionTooNewDialog
          : null,
    );

    final Widget toolbar = Collapsible(
      axis: isToolbarVertical ? .horizontal : .vertical,
      collapsed:
          _toolbarHidden ||
          (DynamicMaterialApp.isFullscreen &&
              !stows.editorToolbarShowInFullscreen.value),
      maintainState: true,
      child: SafeArea(
        bottom: stows.editorToolbarAlignment.value != .up,
        child: Toolbar(
          readOnly: coreInfo.readOnly,
          setTool: (tool) {
            // Ein anderes Werkzeug beendet die Mindmap-Bearbeitung, sonst bliebe das Zeichnen gesperrt.
            _mind.editing = false;
            if (tool is Eraser && currentTool is Eraser) {
              // setTool(Eraser) is a special case to toggle the eraser on/off
              tool = _lastNonEraserTool;
            }

            _restorePenColor(tool);
            currentTool = tool;

            if (tool is Highlighter) {
              Highlighter.currentHighlighter = tool;
            } else if (tool is TapePen) {
              TapePen.currentTape = tool;
            } else if (tool is Pencil) {
              Pencil.currentPencil = tool;
            } else if (tool is Pen) {
              Pen.currentPen = tool;
            }

            if (mounted) setState(() {});
          },
          currentTool: currentTool,
          sendToNextcloud: _sendSelectionToNextcloud,
          solveMath: _solveMathFromSelection,
          convertToText: _convertSelectionToText,
          callSelection: _callSelection,
          linkSelection: _linkSelection,
          insertTable: _insertTable,
          insertTemplate: _insertTemplate,
          addTextBox: _addTextBox,
          mindMap: _toggleMind,
          mindMapActive: _mind.editing,
          addLink: _addLinkBox,
          sendTextToNextcloud: _sendTextToNextcloud,
          extendTable: _extendTable,
          adjustSelection: _adjustSelection,
          saveAsTemplate: _saveSelectionAsTemplate,
          remindSelection: _remindSelection,
          duplicateSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) return;

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              const duplicationFeedbackOffset = Offset(25, -25);

              final duplicatedStrokes = strokes.map((stroke) {
                return stroke.copy()..shift(duplicationFeedbackOffset);
              }).toList();

              final duplicatedImages = images.map((image) {
                return image.clone()
                  ..id = coreInfo.nextImageId++
                  ..dstRect.shift(duplicationFeedbackOffset);
              }).toList();

              page.strokes.addAll(duplicatedStrokes);
              page.images.addAll(duplicatedImages);

              select.selectResult = select.selectResult.copyWith(
                strokes: duplicatedStrokes,
                images: duplicatedImages,
                path: select.selectResult.path.shift(duplicationFeedbackOffset),
              );

              history.recordChange(
                HistoricAdd(
                  strokes: duplicatedStrokes,
                  images: duplicatedImages,
                ),
              );
              autosaveAfterDelay();
            });
          },
          deleteSelection: () {
            final select = currentTool as Select;
            if (!select.doneSelecting) {
              return;
            }

            setState(() {
              final page = coreInfo.pages[select.selectResult.pageIndex];
              final strokes = select.selectResult.strokes;
              final images = select.selectResult.images;

              for (final stroke in strokes) {
                page.strokes.remove(stroke);
              }
              for (final image in images) {
                page.images.remove(image);
              }

              select.unselect();

              history.recordChange(
                HistoricDelete(strokes: strokes, images: images),
              );
              autosaveAfterDelay();
            });
          },
          setColor: (color) {
            // Feder: Im Textmodus färbt die Farbleiste den markierten Text.
            final textQuill = quillFocus.value;
            if (currentTool == Tool.textEditing && textQuill != null) {
              updateColorBar(color);
              final hex =
                  '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
              textQuill.controller.formatSelection(flutter_quill.ColorAttribute(hex));
              setState(() {});
              return;
            }
            setState(() {
              updateColorBar(color);

              if (currentTool is Highlighter) {
                (currentTool as Highlighter).color = color.withAlpha(
                  Highlighter.alpha,
                );
              } else if (currentTool is TapePen) {
                (currentTool as TapePen).color = color.withAlpha(
                  TapePen.alpha,
                );
                stows.lastTapePattern.value = -1; // Farbe gewählt = einfarbig
              } else if (currentTool is Pen) {
                (currentTool as Pen).color = color;
                _savePenColor(currentTool as Pen);
              } else if (currentTool is Select) {
                // Changes color of selected strokes
                final select = currentTool as Select;
                if (select.doneSelecting) {
                  final strokes = select.selectResult.strokes;

                  final colorChanges = <Stroke, Change<Color>>{};
                  for (final stroke in strokes) {
                    colorChanges[stroke] = Change(
                      previous: stroke.color,
                      current: color,
                    );
                    stroke.color = color;
                  }

                  history.recordChange(
                    HistoricColorChange(
                      pageIndex: strokes.first.pageIndex,
                      colorChanges: colorChanges,
                    ),
                  );
                  autosaveAfterDelay();
                }
              }
            });
          },
          quillFocus: quillFocus,
          textEditing: currentTool == Tool.textEditing,
          toggleTextEditing: () => setState(() {
            if (currentTool == Tool.textEditing) {
              currentTool = Pen.currentPen;
              for (final page in coreInfo.pages) {
                // unselect text, but maintain cursor position
                page.quill.controller.moveCursorToPosition(
                  page.quill.controller.selection.extentOffset,
                );
                page.quill.focusNode.unfocus();
                for (final box in page.textBoxes) {
                  box.quill.focusNode.unfocus();
                }
              }
            } else {
              currentTool = Tool.textEditing;
              // Feder: nur alten Seitentext fokussieren, wenn er existiert;
              // sonst wartet die Textfunktion auf ein aufgezogenes Feld.
              final legacy = coreInfo.pages[currentPageIndex].quill;
              if (!legacy.controller.document.isEmpty()) {
                quillFocus.value = legacy..focusNode.requestFocus();
              } else {
                quillFocus.value = null;
              }
            }
          }),
          undo: undo,
          isUndoPossible: history.canUndo,
          redo: redo,
          isRedoPossible: history.canRedo,
          toggleFingerDrawing: () {
            setState(() {
              stows.editorFingerDrawing.value =
                  !stows.editorFingerDrawing.value;
              lastSeenPointerCount = 0;
            });
          },
          gestureLocks: _gestureLocks(),
          // Im Tagebuch steht die Sprachaufnahme als Knopf oben in der Leiste, nicht im ⋮-Menü.
          onVoice: VoiceNotes.supported && !Diary.isDiaryPath(coreInfo.filePath)
              ? () => showVoiceSheet(context, noteName: p.basename(coreInfo.filePath), onInsertText: _insertTranscript, onRecorded: _addAudioMarker)
              : null,
          pickPhoto: _pickPhotos,
          toggleWritingPad: _toggleWritingPad,
          toggleGuide: _toggleGuide,
          writingPadVisible: showWritingPad,
          paste: paste,
          exportAsSba: exportAsSba,
          exportAsPdf: exportAsPdf,
          exportAsPng: exportAsPng,
          printNote: _printNote,
        ),
      ),
    );

    final diaryStrip = <EditorImage>[
      if (Diary.isDiaryPath(coreInfo.filePath))
        for (final pg in coreInfo.pages)
          for (final im in pg.images)
            if (im.inStrip) im,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final canvasShown = !Diary.isDiaryPath(coreInfo.filePath)
        ? canvas
        : DiaryPhotoLayer(
            images: diaryStrip,
            readOnly: coreInfo.readOnly,
            onDelete: onDeleteImage,
            onReorder: onReorderStrip,
            media: _diaryMedia,
            onOpenMedia: _openDiaryMedia,
            onDeleteMedia: _deleteDiaryMedia,
            child: canvas,
          );

    // Auf den zweiten Bildschirm geht nur die Schreibfläche, ohne Werkzeuge.
    // Die Tagesbilanz steht über der Schreibfläche, nicht auf dem zweiten Bildschirm.
    final log = _dayLog;
    final shownArea = _mirror.area(
      ListenableBuilder(
        listenable: _mind,
        child: canvasShown,
        builder: (context, child) => Column(
          children: [
            if (_mind.editing) MindBar(controller: _mind, pageIndex: coreInfo.pages.indexOf, currentPage: () => coreInfo.pages[currentPageIndex.clamp(0, coreInfo.pages.length - 1).toInt()]),
            Expanded(child: child!),
          ],
        ),
      ),
    );
    final mirrored = log == null
        ? shownArea
        : Column(
            children: [
              ValueListenableBuilder(valueListenable: stows.healthShow, builder: (_, show, _) => DayLine(log, health: show, single: true, day: Diary.parseName(Diary.baseName(coreInfo.filePath))?.day)),
              Expanded(child: shownArea),
            ],
          );

    Widget body;
    if (isToolbarVertical) {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Row(
        textDirection: editorToolbarAlignment == .left ? .ltr : .rtl,
        children: [
          toolbar,
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: SafeArea(
                    left: editorToolbarAlignment != .left,
                    right: editorToolbarAlignment != .right,
                    child: mirrored,
                  ),
                ),
                if (showWritingPad) _buildWritingPad(),
                readonlyBanner,
              ],
            ),
          ),
        ],
      );
    } else {
      final editorToolbarAlignment = stows.editorToolbarAlignment.value;
      body = Column(
        verticalDirection: editorToolbarAlignment == .up ? .up : .down,
        children: [
          // Bei Leiste oben läuft die Spalte von unten nach oben: Das Schreibfeld
          // steht dann als Erstes und damit ganz unten. Es ist immer unten.
          if (showWritingPad && editorToolbarAlignment == .up)
            _buildWritingPad(),
          Expanded(
            child: SafeArea(
              top: editorToolbarAlignment != .up,
              bottom: editorToolbarAlignment != .down,
              child: mirrored,
            ),
          ),
          if (showWritingPad && editorToolbarAlignment != .up)
            _buildWritingPad(),
          toolbar,
          readonlyBanner,
        ],
      );
    }

    body = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _targetPointerDown,
      onPointerUp: _targetPointerUp,
      child: body,
    );

    return ValueListenableBuilder(
      valueListenable: savingState,
      builder: (context, savingState, child) {
        // don't allow user to go back until saving is done
        return PopScope(
          canPop: savingState == .saved,
          onPopInvokedWithResult: (didPop, _) {
            switch (savingState) {
              case .waitingToSave:
              case .saving:
                assert(!didPop);
                unawaited(_saveThenLeave());
              case .saved:
                break;
            }
          },
          child: child!,
        );
      },
      child: Scaffold(
        appBar: DynamicMaterialApp.isFullscreen
            ? null
            : AppBar(
                toolbarHeight: kToolbarHeight,
                title: widget.customTitle != null
                    ? Text(widget.customTitle!)
                    : Form(
                        key: _filenameFormKey,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        child: TextFormField(contextMenuBuilder: federContextMenu, 
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                          ),
                          controller: filenameTextEditingController,
                          onChanged: renameFile,
                          autofocus: needsNaming,
                          validator: _validateFilenameTextField,
                        ),
                      ),
                leading: SaveIndicator(
                  savingState: savingState,
                  triggerSave: saveToFile,
                ),
                actions: [
                  ScrollActions(children: [
                  _mirror.button(),
                  IconButton(
                    icon: const AdaptiveIcon(
                      icon: Icons.insert_page_break,
                      cupertinoIcon: CupertinoIcons.add,
                    ),
                    tooltip: t.editor.menu.insertPage,
                    onPressed: () => setState(() {
                      final currentPageIndex = this.currentPageIndex;
                      insertPageAfter(currentPageIndex);
                      scrollToPageIndex(currentPageIndex + 1);
                    }),
                  ),
                  IconButton(
                    icon: Icon(
                      _toolbarHidden
                          ? Icons.edit_outlined
                          : Icons.keyboard_hide_outlined,
                    ),
                    tooltip: _toolbarHidden
                        ? 'Werkzeugleiste einblenden'
                        : 'Werkzeugleiste ausblenden',
                    onPressed: () => setState(() {
                      _toolbarHidden = !_toolbarHidden;
                    }),
                  ),
                  IconButton(
                    icon: Icon(
                      horizontalPaging ? Icons.swap_vert : Icons.swap_horiz,
                    ),
                    tooltip: horizontalPaging
                        ? 'Seiten untereinander (vertikal blättern)'
                        : 'Seiten nebeneinander (wie ein Buch blättern)',
                    onPressed: toggleHorizontalPaging,
                  ),
                  if (!widget.inSplit)
                    IconButton(
                      icon: const Icon(Icons.vertical_split),
                      tooltip: 'Zwei Notizen nebeneinander',
                      onPressed: coreInfo.filePath.isEmpty ? null : _openSplit,
                    ),
                  IconButton(
                    icon: const Icon(Icons.notifications_active_outlined),
                    tooltip: 'Erinnerung an diese Notiz',
                    onPressed: coreInfo.filePath.isEmpty
                        ? null
                        : () => showNoteReminderDialog(
                            context,
                            path: coreInfo.filePath,
                            page: currentPageIndex,
                          ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search),
                    tooltip: 'In dieser Notiz suchen',
                    onPressed: coreInfo.filePath.isEmpty
                        ? null
                        : () => context.push(
                            RoutePaths.searchIn(coreInfo.filePath),
                          ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.pageview_outlined),
                    tooltip: 'Zu Seite springen',
                    onPressed: () async {
                      final i = await askPageJump(
                        context,
                        total: coreInfo.pages.length,
                        current: currentPageIndex,
                      );
                      if (i != null) scrollToPageIndex(i);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.bookmarks_outlined),
                    tooltip: 'Inhaltsverzeichnis',
                    onPressed: _showToc,
                  ),
                  IconButton(
                    icon: const AdaptiveIcon(
                      icon: Icons.grid_view,
                      cupertinoIcon: CupertinoIcons.rectangle_grid_2x2,
                    ),
                    tooltip: t.editor.pages,
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (context) => PageOverview(
                            coreInfo: coreInfo,
                            currentPageIndex: currentPageIndex,
                            scrollToPage: scrollToPageIndex,
                            insertPageAfter: insertPageAfter,
                            duplicatePage: _duplicatePage,
                            deletePage: _deletePage,
                            reorderPage: _reorderPage,
                            redrawAndSave: () => setState(() {
                              if (coreInfo.readOnly) return;
                              autosaveAfterDelay();
                            }),
                            onTransfer: (pages, move) =>
                                transferPages(context, pages, move),
                            exportPdf: _exportPagesAsPdf,
                            showToc: _showToc,
                          ),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    icon: const AdaptiveIcon(
                      icon: Icons.more_vert,
                      cupertinoIcon: CupertinoIcons.ellipsis_vertical,
                    ),
                    onPressed: () {
                      showModalBottomSheet(
                        context: context,
                        builder: (context) => bottomSheet(context),
                        isScrollControlled: true,
                        showDragHandle: true,
                        backgroundColor: colorScheme.surface,
                        constraints: const BoxConstraints(maxWidth: 500),
                      );
                    },
                  ),
                                  if (Diary.isDiaryPath(coreInfo.filePath) && !coreInfo.readOnly)
                    IconButton(
                      key: const Key('diary-editor-video'),
                      icon: const Icon(Icons.videocam),
                      tooltip: 'Video aufnehmen (bis 2 Minuten)',
                      onPressed: _recordDiaryVideo,
                    ),
                  if (Diary.isDiaryPath(coreInfo.filePath) && !coreInfo.readOnly && VoiceNotes.supported)
                    IconButton(
                      key: const Key('diary-editor-audio'),
                      icon: const Icon(Icons.mic),
                      tooltip: 'Sprachaufnahme',
                      onPressed: _recordDiaryAudio,
                    ),
]),
                ],
              ),
        body: body,
        floatingActionButton:
            (DynamicMaterialApp.isFullscreen &&
                !stows.editorToolbarShowInFullscreen.value)
            ? FloatingActionButton(
                shape: platform.isCupertino ? const CircleBorder() : null,
                onPressed: () {
                  DynamicMaterialApp.setFullscreen(false, updateSystem: true);
                },
                child: const Icon(Icons.fullscreen_exit),
              )
            : null,
      ),
    );
  }

  /// Feder: Werkzeugleiste manuell ausblenden (mehr Platz im Quermodus).
  bool _toolbarHidden = false;

  void snackBarNeedsToSaveBeforeExiting() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(t.editor.needsToSaveBeforeExiting)));
  }

  Widget bottomSheet(BuildContext context) {
    final Brightness brightness = Theme.brightnessOf(context);
    final invert = stows.editorAutoInvert.value && brightness == .dark;
    final int currentPageIndex = this.currentPageIndex;

    return EditorBottomSheet(
      invert: invert,
      coreInfo: coreInfo,
      currentPageIndex: currentPageIndex,
      setBackgroundPattern: (pattern) => setState(() {
        if (coreInfo.readOnly) return;
        final previous = coreInfo.backgroundPattern;
        coreInfo.backgroundPattern = pattern;
        stows.lastBackgroundPattern.value = pattern;
        history.recordChange(
          HistoricBackgroundPatternChange(
            pageIndex: currentPageIndex,
            change: Change(previous: previous, current: pattern),
          ),
        );
        autosaveAfterDelay();
      }),
      setPaperImage: (imageId, opacity) => setState(() {
        if (Diary.isDiaryPath(coreInfo.filePath)) {
          stows.diaryPaperImage.value = imageId;
          stows.diaryPaperOpacity.value = opacity;
          return;
        }
        if (coreInfo.readOnly) return;
        coreInfo.paperImage = imageId;
        coreInfo.paperOpacity = opacity;
        autosaveAfterDelay();
      }),
      setLineHeight: (lineHeight) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineHeight = lineHeight;
        stows.lastLineHeight.value = lineHeight;
        autosaveAfterDelay();
      }),
      setLineThickness: (lineThickness) => setState(() {
        if (coreInfo.readOnly) return;
        coreInfo.lineThickness = lineThickness;
        stows.lastLineThickness.value = lineThickness;
        autosaveAfterDelay();
      }),
      removeBackgroundImage: () => setState(() {
        if (coreInfo.readOnly) return;

        final page = coreInfo.pages[currentPageIndex];
        if (page.backgroundImage == null) return;
        page.images.add(page.backgroundImage!);
        page.backgroundImage = null;

        autosaveAfterDelay();
      }),
      redrawImage: () => setState(() {}),
      clearPage: () {
        clearPage(currentPageIndex);
      },
      clearAllPages: clearAllPages,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        autosaveAfterDelay();
      }),
      pickPhotos: _pickPhotos,
      importPdf: importPdf,
      canRasterPdf: Editor.canRasterPdf,
      getIsWatchingServer: () => _watchServerTimer?.isActive ?? false,
      setIsWatchingServer: (bool watch) {
        if (watch) {
          _watchServerTimer ??= Timer.periodic(
            const Duration(seconds: 5),
            (_) => _refreshCurrentNote(),
          );
          if (coreInfo.readOnlyReason != .watchingServer) {
            assert(coreInfo.readOnlyReason == null);
            coreInfo.readOnlyReason = .watchingServer;
            if (mounted) setState(() {});
          }
        } else {
          _watchServerTimer?.cancel();
          _watchServerTimer = null;
          if (coreInfo.readOnlyReason == .watchingServer) {
            coreInfo.readOnlyReason = null;
            if (mounted) setState(() {});
          }
        }
      },
    );
  }

  Widget pageBuilder(BuildContext context, int pageIndex) {
    final page = coreInfo.pages[pageIndex];
    final currentStroke = Pen.currentStroke?.pageIndex == pageIndex
        ? Pen.currentStroke
        : null;
    return Canvas(
      path: coreInfo.filePath,
      page: page,
      pageIndex: pageIndex,
      textEditing: currentTool == Tool.textEditing,
      coreInfo: coreInfo,
      currentStroke: currentStroke,
      currentStrokeDetectedShape:
          (currentTool is ShapePen ||
              (currentTool is Pen && stows.autoShape.value)) &&
              currentStroke != null
          ? ShapePen.detectedShape
          : null,
      currentSelection: () {
        if (currentTool is! Select) return null;
        final selectResult = (currentTool as Select).selectResult;
        if (selectResult.pageIndex != pageIndex) return null;
        return selectResult;
      }(),
      setAsBackground: (EditorImage image) {
        if (page.backgroundImage != null) {
          // restore previous background image as normal image
          page.images.add(page.backgroundImage!);
        }
        page.images.remove(image);
        page.backgroundImage = image;

        CanvasImage.activeListener
            .notifyListenersPlease(); // un-select active image

        autosaveAfterDelay();
        setState(() {});
      },
      currentTool: currentTool,
      currentScale: _transformationController.value.approxScale,
      textBoxActions: _textBoxActions,
      mind: _mind,
    );
  }

  /// Kopiert oder verschiebt Seiten in ein anderes Notizbuch.
  Future<bool> transferPages(
    BuildContext context,
    List<int> pageIndexes,
    bool move,
  ) async {
    if (coreInfo.readOnly && move) return false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final target = await pickNotebook(
      context,
      title: move ? 'Seiten verschieben nach' : 'Seiten kopieren nach',
      excludePath: coreInfo.filePath,
    );
    if (target == null) return false;

    try {
      final count = await copyPagesToNote(
        source: coreInfo,
        pageIndexes: pageIndexes,
        targetPath: target,
      );
      if (move && mounted) {
        setState(() {
          for (final pageIndex in [...pageIndexes]..sort((a, b) => b - a)) {
            final page = coreInfo.pages.removeAt(pageIndex);
            createPage(pageIndex - 1);
            history.recordChange(
              HistoricPageDelete(pageIndex: pageIndex, page: page),
            );
          }
          autosaveAfterDelay();
        });
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            move ? '$count Seite(n) verschoben' : '$count Seite(n) kopiert',
          ),
        ),
      );
      return true;
    } catch (e, st) {
      log.severe('Seiten übertragen fehlgeschlagen: $e', e, st);
      messenger?.showSnackBar(
        const SnackBar(content: Text('Übertragen fehlgeschlagen')),
      );
      return false;
    }
  }

  Widget pageManager(BuildContext context) {
    return EditorPageManager(
      coreInfo: coreInfo,
      onTransfer: (pages, move) => transferPages(context, pages, move),
      scrollToPageOverride: scrollToPageIndex,
      currentPageIndex: currentPageIndex,
      redrawAndSave: () => setState(() {
        if (coreInfo.readOnly) return;
        autosaveAfterDelay();
      }),
      insertPageAfter: insertPageAfter,
      duplicatePage: _duplicatePage,
      clearPage: clearPage,
      deletePage: _deletePage,
      transformationController: _transformationController,
    );
  }

  // ---------------------------------------------------------------------
  // Feder: Textfelder und Inhaltsverzeichnis
  // ---------------------------------------------------------------------

  late final TextBoxActions _textBoxActions = TextBoxActions(
    onRectChanged: (box, before, after) {
      history.recordChange(
        HistoricTextBoxRect(box: box, before: before, after: after),
      );
      setState(() {});
      autosaveAfterDelay();
    },
    onDelete: _removeTextBox,
    onOpenLink: _openLink,
    neighborPage: _neighborPage,
    onTransfer: _transferTextBox,
    onBackgroundChanged: (box, before, after) {
      history.recordChange(
        HistoricTextBoxBackground(box: box, before: before, after: after),
      );
      setState(() {});
      autosaveAfterDelay();
    },
  );

  /// Nachbarseite links/rechts, wenn zwei Seiten nebeneinander stehen
  /// (Buch-Doppelblatt oder Zwei-Seiten-Ansicht), sonst null.
  int? _neighborPage(int index, bool toRight) {
    final detector = _canvasGestureDetectorKey.currentState;
    if (detector == null) return null;
    final n = coreInfo.pages.length;
    final bool leftOfPair;
    if (horizontalPaging) {
      final b = detector.containerBounds;
      if (!CanvasGestureDetector.isSpread(b.maxWidth, b.maxHeight) ||
          index <= 0) {
        return null;
      }
      leftOfPair = index.isOdd;
    } else if (detector.twoUp) {
      leftOfPair = index.isEven;
    } else {
      return null;
    }
    if (toRight) return leftOfPair && index + 1 < n ? index + 1 : null;
    return !leftOfPair && index - 1 >= 0 ? index - 1 : null;
  }

  /// Textfeld auf die Nachbarseite legen (Rückgängig möglich).
  void _transferTextBox(
    FreeTextBox box,
    int from,
    int to,
    Rect before,
    Rect overflow,
  ) {
    if (from < 0 ||
        to < 0 ||
        from >= coreInfo.pages.length ||
        to >= coreInfo.pages.length) {
      return;
    }
    final fromPage = coreInfo.pages[from];
    final toPage = coreInfo.pages[to];
    final toRight = to > from;
    var after = toRight
        ? overflow.shift(Offset(-fromPage.size.width, 0))
        : overflow.shift(Offset(toPage.size.width, 0));
    after = Rect.fromLTWH(
      after.left.clamp(0.0, math.max(0.0, toPage.size.width - after.width)).toDouble(),
      after.top.clamp(0.0, math.max(0.0, toPage.size.height - after.height)).toDouble(),
      after.width,
      after.height,
    );
    setState(() {
      fromPage.textBoxes.remove(box);
      box.rect = after;
      toPage.textBoxes.add(box);
      history.recordChange(
        HistoricTextBoxMove(
          box: box,
          fromPage: from,
          toPage: to,
          before: before,
          after: after,
        ),
      );
    });
    autosaveAfterDelay();
  }

  /// Feder: Nach einer Aufnahme ein verschiebbares, löschbares Audiosymbol auf die aktuelle Seite setzen.
  void _addAudioMarker(VoiceNote recording) {
    if (!mounted || coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final pageIndex = currentPageIndex.clamp(0, coreInfo.pages.length - 1).toInt();
    final page = coreInfo.pages[pageIndex];
    // oben rechts im sichtbaren Teil der Seite, weitere Symbole darunter
    var visibleTop = 0.0;
    if (!horizontalPaging) {
      final screenWidth = MediaQuery.sizeOf(context).width;
      final fit = math.min(page.size.width, screenWidth) / page.size.width;
      if (!(_canvasGestureDetectorKey.currentState?.twoUp ?? false)) {
        final pageTop = CanvasGestureDetector.getTopOfPage(pageIndex: pageIndex, pages: coreInfo.pages, screenWidth: screenWidth);
        visibleTop = ((-scrollY - pageTop) / fit).clamp(0.0, page.size.height).toDouble();
      }
    }
    final count = page.textBoxes.where(AudioMarker.isMarker).length;
    final left = math.max(0.0, page.size.width - AudioMarker.width - 24);
    final top = (visibleTop + 24 + count * (AudioMarker.height + 12)).clamp(0.0, math.max(0.0, page.size.height - AudioMarker.height)).toDouble();
    final box = FreeTextBox(rect: Rect.fromLTWH(left, top, AudioMarker.width, AudioMarker.height), linkPath: AudioMarker.linkFor(recording.time));
    box.quill.controller.document.insert(0, 'Aufnahme ${AudioMarker.label(recording.time)}');
    setState(() {
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      createPage(pageIndex);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
  }

  /// Feder: Audiosymbol angetippt: anhören oder Symbol entfernen.
  Future<void> _openAudioMarker(FreeTextBox box) async {
    final found = VoiceNotes.supported ? AudioMarker.find(box, VoiceNotes.listAll()) : null;
    final choice = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (context) => SimpleDialog(
        title: Text('Aufnahme ${AudioMarker.label(AudioMarker.timeOf(box) ?? DateTime.now())}'),
        children: [
          if (found != null)
            SimpleDialogOption(onPressed: () => Navigator.of(context).pop('play'), child: const Text('Anhören'))
          else
            const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text('Die Aufnahme ist auf diesem Gerät nicht vorhanden.')),
          if (!coreInfo.readOnly)
            SimpleDialogOption(onPressed: () => Navigator.of(context).pop('remove'), child: const Text('Symbol entfernen (Aufnahme bleibt)')),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'remove') _removeTextBox(box);
    if (choice == 'play' && found != null) {
      await showVoiceSheet(context, noteName: found.note.isEmpty ? null : found.note);
    }
  }

  /// Neues Textfeld auf der aktuellen Seite.
  /// Hängt [text] als verschiebbares Textfeld an die gerade sichtbare Stelle der aktuellen Seite. Im Tagebuch (und nur dort)
  /// in Schreibschrift. Nichts davon passiert von selbst: Es wird nur auf Wunsch aufgerufen.
  void _insertTranscript(String text) {
    final clean = text.trim();
    if (coreInfo.readOnly || coreInfo.pages.isEmpty || clean.isEmpty) return;
    final handwriting = Diary.isDiaryPath(coreInfo.filePath);
    final pageIndex = currentPageIndex.clamp(0, coreInfo.pages.length - 1).toInt();
    final page = coreInfo.pages[pageIndex];
    final fontSize = handwriting ? 22.0 : 18.0;
    final w = page.size.width * 0.84;
    // grobe Höhe aus der Textlänge (ca. 28 Zeichen je Zeile bei Schreibschrift 22, 36 bei 18)
    final perLine = (w / (fontSize * 0.55)).floor().clamp(10, 200);
    final lines = clean.split('\n').fold<int>(0, (a, l) => a + (l.length / perLine).ceil().clamp(1, 1000));
    final h = (lines * fontSize * 1.5 + 48).clamp(100.0, page.size.height * 0.7).toDouble();
    final n = page.textBoxes.length;
    final left = (page.size.width * 0.08).clamp(0.0, page.size.width - w).toDouble();
    // an die Stelle, die gerade im Bild ist (oberer sichtbarer Rand der Seite), sonst oben
    var visibleTop = 0.0;
    if (!horizontalPaging && mounted) {
      final screenWidth = MediaQuery.sizeOf(context).width;
      final fit = math.min(page.size.width, screenWidth) / page.size.width;
      final twoUp = _canvasGestureDetectorKey.currentState?.twoUp ?? false;
      if (!twoUp) {
        final pageTop = CanvasGestureDetector.getTopOfPage(
          pageIndex: pageIndex,
          pages: coreInfo.pages,
          screenWidth: screenWidth,
        );
        visibleTop = ((-scrollY - pageTop) / fit).clamp(0.0, page.size.height).toDouble();
      }
    }
    final top = (visibleTop + 40.0 + 30.0 * (page.textBoxes.length % 4))
        .clamp(0.0, math.max(0.0, page.size.height - h))
        .toDouble();
    final box = FreeTextBox(rect: Rect.fromLTWH(left, top, w, h), whiteBackground: false);
    box.quill.controller.document.insert(0, clean);
    box.quill.controller.formatText(0, clean.length, flutter_quill.Attribute.fromKeyValue('size', fontSize.toInt().toString()));
    if (handwriting) {
      box.quill.controller.formatText(0, clean.length, flutter_quill.Attribute.fromKeyValue('font', 'Neucha'));
    }
    setState(() {
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
  }

  void _addTextBox() {
    if (coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final pageIndex = currentPageIndex
        .clamp(0, coreInfo.pages.length - 1)
        .toInt();
    final page = coreInfo.pages[pageIndex];
    final w = page.size.width * 0.6;
    const h = 220.0;
    // jedes weitere Feld etwas versetzt, damit es nicht verdeckt wird
    final n = page.textBoxes.length;
    final left = (page.size.width * 0.12 + 40.0 * (n % 5))
        .clamp(0.0, page.size.width - w)
        .toDouble();
    final top = (page.size.height * 0.12 + 60.0 * (n % 8))
        .clamp(0.0, page.size.height - h)
        .toDouble();
    final box = FreeTextBox(rect: Rect.fromLTWH(left, top, w, h));
    setState(() {
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      quillFocus.value = box.quill;
      box.quill.focusNode.requestFocus();
    });
  }

  void _removeTextBox(FreeTextBox box) {
    if (coreInfo.readOnly) return;
    for (int i = 0; i < coreInfo.pages.length; i++) {
      final page = coreInfo.pages[i];
      if (!page.textBoxes.contains(box)) continue;
      box.quill.focusNode.unfocus();
      setState(() {
        page.textBoxes.remove(box);
        if (quillFocus.value == box.quill) quillFocus.value = null;
        history.recordChange(HistoricTextBoxRemove(pageIndex: i, box: box));
      });
      autosaveAfterDelay();
      return;
    }
  }

  void _setBookmark(int pageIndex, String? name) {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages[pageIndex];
    final cleaned = (name == null || name.trim().isEmpty) ? null : name.trim();
    if (page.bookmark == cleaned) return;
    history.recordChange(
      HistoricBookmark(
        pageIndex: pageIndex,
        before: page.bookmark,
        after: cleaned,
      ),
    );
    setState(() => page.bookmark = cleaned);
    autosaveAfterDelay();
  }

  Future<String?> _askBookmarkName(String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lesezeichen'),
        content: TextField(contextMenuBuilder: federContextMenu, 
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  /// Inhaltsverzeichnis: alle Seiten mit Lesezeichen.
  Future<void> _showToc() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final entries = <int>[
            for (int i = 0; i < coreInfo.pages.length; i++)
              if (coreInfo.pages[i].bookmark != null) i,
          ];
          final current = currentPageIndex
              .clamp(0, coreInfo.pages.length - 1)
              .toInt();
          final currentName = coreInfo.pages[current].bookmark;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Text(
                      'Inhaltsverzeichnis',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                      child: Text(
                        'Noch keine Lesezeichen. Setze unten eines für die aktuelle Seite.',
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final i in entries)
                            ListTile(
                              leading: const Icon(Icons.bookmark),
                              title: Text(coreInfo.pages[i].bookmark!),
                              subtitle: Text('Seite ${i + 1}'),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                scrollToPageIndex(i);
                              },
                              trailing: coreInfo.readOnly
                                  ? null
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.edit_outlined),
                                          tooltip: 'Umbenennen',
                                          onPressed: () async {
                                            final name = await _askBookmarkName(
                                              coreInfo.pages[i].bookmark ?? '',
                                            );
                                            if (name == null) return;
                                            _setBookmark(i, name);
                                            setSheetState(() {});
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline),
                                          tooltip: 'Lesezeichen entfernen',
                                          onPressed: () {
                                            _setBookmark(i, null);
                                            setSheetState(() {});
                                          },
                                        ),
                                      ],
                                    ),
                            ),
                        ],
                      ),
                    ),
                  if (!coreInfo.readOnly)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: FilledButton.icon(
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: Text(
                          currentName == null
                              ? 'Lesezeichen auf Seite ${current + 1} setzen'
                              : 'Lesezeichen von Seite ${current + 1} umbenennen',
                        ),
                        onPressed: () async {
                          final name = await _askBookmarkName(
                            currentName ?? 'Seite ${current + 1}',
                          );
                          if (name == null) return;
                          _setBookmark(current, name);
                          setSheetState(() {});
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Feder: Verknüpfung (Textfeld mit Ziel-Notiz) anlegen.
  /// Fragt Ziel-Notiz und Zielseite ab (null bei Abbruch).
  Future<(String, int)?> _askLinkTarget() async {
    final target = await pickNotebook(
      context,
      title: 'Verknüpfen mit Notiz',
      excludePath: coreInfo.filePath,
    );
    if (target == null || !mounted) return null;
    final pageController = TextEditingController(text: '1');
    final pageText = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ziel-Seite'),
        content: TextField(contextMenuBuilder: federContextMenu, 
          controller: pageController,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Seitennummer'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(pageController.text),
            child: const Text('Verknüpfen'),
          ),
        ],
      ),
    );
    pageController.dispose();
    if (pageText == null || !mounted) return null;
    final targetPage = ((int.tryParse(pageText.trim()) ?? 1) - 1).clamp(0, 9999).toInt();
    return (target, targetPage);
  }

  Future<void> _addLinkBox() async {
    if (coreInfo.readOnly || coreInfo.pages.isEmpty) return;
    final picked = await _askLinkTarget();
    if (picked == null || !mounted) return;
    final (target, targetPage) = picked;
    final pageIndex = currentPageIndex
        .clamp(0, coreInfo.pages.length - 1)
        .toInt();
    final page = coreInfo.pages[pageIndex];
    final n = page.textBoxes.length;
    final w = math.min(420.0, page.size.width * 0.5);
    const h = 90.0;
    final left = (page.size.width * 0.12 + 40.0 * (n % 5))
        .clamp(0.0, page.size.width - w)
        .toDouble();
    final top = (page.size.height * 0.12 + 60.0 * (n % 8))
        .clamp(0.0, page.size.height - h)
        .toDouble();
    final name = target.split('/').where((e) => e.isNotEmpty).lastOrNull ?? target;
    final box = FreeTextBox(
      rect: Rect.fromLTWH(left, top, w, h),
      linkPath: target,
      linkPage: targetPage,
    );
    box.quill.controller.document.insert(
      0,
      targetPage == 0 ? '→ $name' : '→ $name (Seite ${targetPage + 1})',
    );
    setState(() {
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
  }

  /// Feder: Lasso-Auswahl (z. B. Handschrift) mit einer anderen Notiz
  /// verknüpfen. Über der Auswahl liegt ein unsichtbarer, leicht getönter
  /// Link-Bereich; Antippen öffnet die Ziel-Notiz.
  Future<void> _linkSelection() async {
    final select = currentTool;
    if (select is! Select || !select.doneSelecting || coreInfo.readOnly) return;
    final pageIndex = select.selectResult.pageIndex;
    final area = select.selectResult.path.getBounds().inflate(8);
    final picked = await _askLinkTarget();
    if (picked == null || !mounted) return;
    final (target, targetPage) = picked;
    final page = coreInfo.pages[pageIndex];
    final box = FreeTextBox(
      rect: area,
      linkPath: target,
      linkPage: targetPage,
    );
    setState(() {
      page.textBoxes.add(box);
      listenToQuillChanges(box.quill, pageIndex, isTextBox: true);
      history.recordChange(HistoricTextBoxAdd(pageIndex: pageIndex, box: box));
    });
    autosaveAfterDelay();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Link gesetzt. Antippen öffnet die Notiz.')),
      );
    }
  }

  /// Feder: Verknüpfung antippen = Ziel-Notiz öffnen.
  Future<void> _openLink(FreeTextBox box) async {
    final target = box.linkPath;
    if (target == null || !mounted) return;
    if (AudioMarker.isMarker(box)) return _openAudioMarker(box);
    if (!FileManager.doesFileExist(target + Editor.extension)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Die verknüpfte Notiz gibt es nicht mehr.')),
      );
      return;
    }
    await saveToFile();
    if (!mounted) return;
    context.push(RoutePaths.editFilePathPage(target, box.linkPage));
  }

  /// Feder: Diese Notiz und eine zweite nebeneinander anzeigen.
  Future<void> _openSplit() async {
    if (coreInfo.filePath.isEmpty) return;
    final other = await pickNotebook(
      context,
      title: 'Zweite Notiz daneben öffnen',
      excludePath: coreInfo.filePath,
    );
    if (other == null || !mounted) return;
    await saveToFile();
    if (!mounted) return;
    context.pushReplacement(RoutePaths.splitPaths(coreInfo.filePath, other));
  }

  void _duplicatePage(int pageIndex) => setState(() {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages[pageIndex];
    final newPage = page.copyWith(
      strokes: page.strokes
          .map((stroke) => stroke.copy()..pageIndex += 1)
          .toList(),
      images: page.images
          .map((image) => image.clone()..pageIndex += 1)
          .toList(),
      quill: QuillStruct(
        controller: flutter_quill.QuillController(
          document: flutter_quill.Document.fromDelta(
            page.quill.controller.document.toDelta(),
          ),
          selection: const TextSelection.collapsed(offset: 0),
        ),
        focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
      ),
      textBoxes: page.textBoxes.map((b) => b.copy()).toList(),
      mind: MindMap.fromJson(page.mind?.toJson()),
      backgroundImage: page.backgroundImage?.copy()?..pageIndex += 1,
    );
    coreInfo.pages.insert(pageIndex + 1, newPage);
    listenToQuillChanges(newPage.quill, pageIndex + 1);
    for (final box in newPage.textBoxes) {
      listenToQuillChanges(box.quill, pageIndex + 1, isTextBox: true);
    }
    history.recordChange(
      HistoricPageInsert(pageIndex: pageIndex + 1, page: newPage),
    );
    autosaveAfterDelay();
  });

  void _deletePage(int pageIndex) => setState(() {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages.removeAt(pageIndex);
    createPage(pageIndex - 1);
    history.recordChange(
      HistoricPageDelete(pageIndex: pageIndex, page: page),
    );
    autosaveAfterDelay();
  });

  /// Feder: Seite verschieben und Seitennummern der Inhalte neu setzen.
  void _movePage(int from, int to) {
    final pages = coreInfo.pages;
    if (from == to || from < 0 || to < 0 || from >= pages.length || to >= pages.length) {
      return;
    }
    pages.insert(to, pages.removeAt(from));
    for (var i = 0; i < pages.length; i++) {
      pages[i].updatePageIndex(i);
    }
  }

  /// Feder: Seite in der Übersicht umsortieren (mit Rückgängig).
  void _reorderPage(int from, int to) {
    if (coreInfo.readOnly || from == to) return;
    setState(() => _movePage(from, to));
    history.recordChange(HistoricPageReorder(from: from, to: to));
    autosaveAfterDelay();
  }

  /// Feder: Seite für ein Gespräch im Notizbuch „Anrufnotizen“: Kopfzeile („Anruf von …“) als Textfeld oben,
  /// Lesezeichen für das Inhaltsverzeichnis, Verbindung zur Anrufliste. Gibt es die Seite schon, springt der Editor nur hin.
  void addCallPage(CallInfo info) {
    if (coreInfo.readOnly || !mounted) return;
    final bookmark = CallNotes.bookmarkFor(info);
    var index = -1;
    final known = CallNotes.existing(info);
    if (known != null && known.page < coreInfo.pages.length && coreInfo.pages[known.page].bookmark == bookmark) {
      index = known.page;
    }
    if (index < 0) index = coreInfo.pages.indexWhere((p) => p.bookmark == bookmark);
    if (index < 0) {
      // Erste Seite der leeren Seiten am Ende nehmen, sonst eine neue anhängen.
      var i = coreInfo.pages.length;
      while (i > 0 && coreInfo.pages[i - 1].isEmpty) {
        i--;
      }
      if (i >= coreInfo.pages.length) {
        final page = EditorPage();
        coreInfo.pages.add(page);
        listenToQuillChanges(page.quill, coreInfo.pages.length - 1);
      }
      index = i;
      final page = coreInfo.pages[index];
      final header = CallNotes.headerFor(info);
      final box = FreeTextBox(
        rect: Rect.fromLTWH(40, 40, page.size.width - 80, 130),
      );
      box.quill.controller.document.insert(0, header);
      // Kopfzeile: fett, rot und etwas größer als der Standardtext.
      box.quill.controller.document.format(0, header.length, flutter_quill.Attribute.bold);
      box.quill.controller.document.format(0, header.length, const flutter_quill.ColorAttribute('#d32f2f'));
      box.quill.controller.document.format(0, header.length, flutter_quill.SizeAttribute('${(coreInfo.lineHeight * 1.2).round()}'));
      page.textBoxes.add(box);
      page.bookmark = bookmark;
      listenToQuillChanges(box.quill, index, isTextBox: true);
      createPage(index);
      unawaited(_ensureCallCover());
      unawaited(CallNotes.record(info, index, bookmark));
      autosaveAfterDelay();
    }
    coreInfo.initialPageIndex = index;
    _jumpToY(index, null);
    setState(() {});
  }

  /// Feder: Das Notizbuch „Anrufnotizen“ bekommt beim ersten Mal den Einband mit Telefonhörer. Einen später gewählten Einband lässt Feder in Ruhe.
  Future<void> _ensureCallCover() async {
    try {
      if (FileManager.doesFileExist('${CallNotes.notebook}${Editor.extension}.c')) return;
      await const NoteCover(color: 0xFF1F4D3A, material: 1, motif: NoteCover.phoneMotif).save(CallNotes.notebook);
    } on Object {
      // Einband ist nur Zierde; ohne ihn bleibt die Standardfarbe.
    }
  }

  void insertPageAfter(int pageIndex) => setState(() {
    if (coreInfo.readOnly) return;
    final page = EditorPage();
    coreInfo.pages.insert(pageIndex + 1, page);
    listenToQuillChanges(page.quill, pageIndex + 1);
    history.recordChange(
      HistoricPageInsert(pageIndex: pageIndex + 1, page: page),
    );
    autosaveAfterDelay();
  });

  void clearPage(int pageIndex) {
    if (coreInfo.readOnly) return;
    final page = coreInfo.pages[pageIndex];
    setState(() {
      final removedStrokes = page.strokes.toList();
      final removedImages = page.images.toList();
      page.strokes.clear();
      page.images.clear();
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
      autosaveAfterDelay();
    });
  }

  void clearAllPages() {
    if (coreInfo.readOnly) return;
    setState(() {
      final removedStrokes = <Stroke>[];
      final removedImages = <EditorImage>[];
      for (final page in coreInfo.pages) {
        removedStrokes.addAll(page.strokes);
        removedImages.addAll(page.images);
        page.strokes.clear();
        page.images.clear();
      }
      removeExcessPages();
      history.recordChange(
        HistoricDelete(strokes: removedStrokes, images: removedImages),
      );
    });
    autosaveAfterDelay();
  }

  Future<void> showVersionTooNewDialog() async {
    final disableReadOnly =
        await showDialog(
          context: context,
          builder: (context) => AdaptiveAlertDialog(
            title: Text(t.editor.versionTooNew.title),
            content: Text(t.editor.versionTooNew.subtitle),
            actions: [
              CupertinoDialogAction(
                child: Text(t.common.cancel),
                onPressed: () => Navigator.pop(context, false),
              ),
              CupertinoDialogAction(
                child: Text(t.editor.versionTooNew.allowEditing),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ) ??
        false;

    if (!mounted) return;
    if (!disableReadOnly) return;

    if (coreInfo.readOnlyReason == .versionTooNew) {
      coreInfo.readOnlyReason = null;
      if (mounted) setState(() {});
    }
  }

  late int _lastCurrentPageIndex = coreInfo.initialPageIndex ?? 0;

  /// The index of the page that is currently centered on screen.
  int get currentPageIndex {
    if (!mounted) return _lastCurrentPageIndex;

    final screenWidth = MediaQuery.sizeOf(context).width;

    if (horizontalPaging) {
      final detector = _canvasGestureDetectorKey.currentState;
      if (detector == null) return _lastCurrentPageIndex;
      return _lastCurrentPageIndex = detector.horizontalPageIndex
          .clamp(0, math.max(0, coreInfo.pages.length - 1))
          .toInt();
    }

    return _lastCurrentPageIndex = getPageIndexFromScrollPosition(
      scrollY: -scrollY,
      screenWidth: screenWidth,
      pages: coreInfo.pages,
      twoUp: _canvasGestureDetectorKey.currentState?.twoUp ?? false,
    );
  }

  @visibleForTesting
  static int getPageIndexFromScrollPosition({
    required double scrollY,
    required double screenWidth,
    required List<EditorPage> pages,
    bool twoUp = false,
  }) {
    for (int pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      final bottomOfPage = CanvasGestureDetector.getTopOfPage(
        pageIndex: pageIndex + 1, // top of next page
        pages: pages,
        screenWidth: screenWidth,
        twoUp: twoUp,
      );

      if (scrollY < bottomOfPage) {
        return pageIndex;
      }
    }
    // below the last page
    return pages.length - 1;
  }

  @override
  void dispose() {
    EditorActivity.closed();
    _mirror.dispose();
    CallNotes.detach(this);
    AppRestart.removeSaver(_saveBeforeRestart);
    unawaited(_cleanUpAsync());

    DynamicMaterialApp.removeFullscreenListener(_setState);
    if (Pen.onHoldShapeDetected == _setState) Pen.onHoldShapeDetected = null;
    writingPadController.removeListener(_onWritingPadChanged);
    _transformationController.removeListener(_syncGuidesToPage);
    StampPen.onPlaceText = null;
    WritingPadGuide.clear();
    Guides.clear();
    if (EditorImage.dropHandler == _onDropImage) EditorImage.dropHandler = null;
    if (EditorImage.targetHandler == _startImageTarget) {
      EditorImage.targetHandler = null;
    }
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    writingPadController.dispose();

    NavGuard.remove(_navGuard);
    _delayedSaveTimer?.cancel();
    _watchServerTimer?.cancel();
    _lastSeenPointerCountTimer?.cancel();

    _removeKeybindings();

    // manually save pen properties since the listeners don't fire if a property is changed
    stows.lastFountainPenOptions.notifyListeners();
    stows.lastBallpointPenOptions.notifyListeners();
    stows.lastHighlighterOptions.notifyListeners();
    stows.lastTapeOptions.notifyListeners();
    stows.lastPencilOptions.notifyListeners();
    stows.lastShapePenOptions.notifyListeners();

    super.dispose();
  }

  Future<void> _cleanUpAsync() async {
    try {
      if (_renameTimer?.isActive ?? false) {
        _renameTimer!.cancel();
        await _renameFileNow();
        filenameTextEditingController.dispose();
      }
      await saveToFile();
    } finally {
      coreInfo.dispose();
    }
  }
}
