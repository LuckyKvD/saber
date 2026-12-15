import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_import.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/pages/pptx/pptx_viewer_page.dart';

const _ns =
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';

Uint8List _deck() {
  final z = Archive();
  void add(String name, String xml) {
    final b = utf8.encode(xml);
    z.addFile(ArchiveFile(name, b.length, b));
  }

  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  add('ppt/presentation.xml',
      '<p:presentation $_ns><p:sldIdLst><p:sldId id="256" r:id="rId1"/><p:sldId id="257" r:id="rId2"/></p:sldIdLst><p:sldSz cx="9144000" cy="5143500"/></p:presentation>');
  add('ppt/_rels/presentation.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$rel/slide" Target="slides/slide1.xml"/>'
      '<Relationship Id="rId2" Type="$rel/slide" Target="slides/slide2.xml"/></Relationships>');
  add('ppt/theme/theme1.xml',
      '<a:theme $_ns><a:themeElements><a:clrScheme name="x">'
      '<a:dk1><a:srgbClr val="111111"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
      '<a:dk2><a:srgbClr val="222222"/></a:dk2><a:lt2><a:srgbClr val="EEEEEE"/></a:lt2>'
      '<a:accent1><a:srgbClr val="FF0000"/></a:accent1></a:clrScheme></a:themeElements></a:theme>');
  add('ppt/slideMasters/slideMaster1.xml',
      '<p:sldMaster $_ns><p:cSld><p:spTree>'
      '<p:sp><p:nvSpPr><p:cNvPr id="2" name="T"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="914400" y="228600"/><a:ext cx="7315200" cy="857250"/></a:xfrm></p:spPr>'
      '<p:txBody><a:bodyPr anchor="ctr"/><a:lstStyle/><a:p><a:endParaRPr/></a:p></p:txBody></p:sp>'
      '</p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2"/>'
      '<p:txStyles><p:titleStyle><a:lvl1pPr algn="ctr"><a:defRPr sz="4000" b="1"/></a:lvl1pPr></p:titleStyle>'
      '<p:bodyStyle><a:lvl1pPr><a:buChar char="•"/><a:defRPr sz="2400"/></a:lvl1pPr></p:bodyStyle></p:txStyles></p:sldMaster>');
  add('ppt/slideMasters/_rels/slideMaster1.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$rel/theme" Target="../theme/theme1.xml"/></Relationships>');
  add('ppt/slideLayouts/slideLayout1.xml', '<p:sldLayout $_ns><p:cSld><p:spTree/></p:cSld></p:sldLayout>');
  add('ppt/slideLayouts/_rels/slideLayout1.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$rel/slideMaster" Target="../slideMasters/slideMaster1.xml"/></Relationships>');
  add('ppt/slides/slide1.xml',
      '<p:sld $_ns><p:cSld><p:spTree>'
      // Titel nur als Platzhalter: Lage, Größe, fett kommen aus dem Master.
      '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Titel"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr/>'
      '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="de-DE"/><a:t>Quartalsbericht</a:t></a:r></a:p></p:txBody></p:sp>'
      // Gruppe mit verschobenem Kind
      '<p:grpSp><p:nvGrpSpPr><p:cNvPr id="5" name="G"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
      '<p:grpSpPr><a:xfrm><a:off x="1270000" y="2540000"/><a:ext cx="2540000" cy="1270000"/><a:chOff x="0" y="0"/><a:chExt cx="2540000" cy="1270000"/></a:xfrm></p:grpSpPr>'
      '<p:sp><p:nvSpPr><p:cNvPr id="6" name="K"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="1270000" cy="635000"/></a:xfrm><a:prstGeom prst="rect"/>'
      '<a:solidFill><a:schemeClr val="accent1"/></a:solidFill></p:spPr>'
      '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz="1400"/><a:t>Kasten</a:t></a:r></a:p></p:txBody></p:sp></p:grpSp>'
      // Tabelle
      '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="7" name="Tab"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
      '<p:xfrm><a:off x="4572000" y="2540000"/><a:ext cx="3048000" cy="762000"/></p:xfrm>'
      '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl>'
      '<a:tblGrid><a:gridCol w="1524000"/><a:gridCol w="1524000"/></a:tblGrid>'
      '<a:tr h="381000"><a:tc><a:txBody><a:bodyPr/><a:p><a:r><a:t>Zelle A</a:t></a:r></a:p></a:txBody><a:tcPr/></a:tc>'
      '<a:tc><a:txBody><a:bodyPr/><a:p><a:r><a:t>Zelle B</a:t></a:r></a:p></a:txBody><a:tcPr/></a:tc></a:tr>'
      '</a:tbl></a:graphicData></a:graphic></p:graphicFrame>'
      // Diagramm: nicht darstellbar
      '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="8" name="C"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
      '<p:xfrm><a:off x="0" y="0"/><a:ext cx="100" cy="100"/></p:xfrm>'
      '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart"/></a:graphic></p:graphicFrame>'
      '</p:spTree></p:cSld></p:sld>');
  add('ppt/slides/_rels/slide1.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$rel/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
      '<Relationship Id="rId2" Type="$rel/notesSlide" Target="../notesSlides/notesSlide1.xml"/></Relationships>');
  add('ppt/notesSlides/notesSlide1.xml',
      '<p:notes $_ns><p:cSld><p:spTree><p:sp><p:nvSpPr><p:cNvPr id="2" name="N"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr/>'
      '<p:txBody><a:bodyPr/><a:p><a:r><a:t>Zahlen vorher prüfen</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:notes>');
  add('ppt/slides/slide2.xml',
      '<p:sld $_ns><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="003366"/></a:solidFill></p:bgPr></p:bg><p:spTree>'
      '<p:sp><p:nvSpPr><p:cNvPr id="2" name="B"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
      '<p:spPr><a:xfrm><a:off x="914400" y="914400"/><a:ext cx="5000000" cy="1500000"/></a:xfrm></p:spPr>'
      '<p:txBody><a:bodyPr/><a:p><a:pPr><a:buChar char="–"/></a:pPr><a:r><a:rPr sz="2000"><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill></a:rPr><a:t>Erster Punkt</a:t></a:r></a:p>'
      '<a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>Zweiter Punkt</a:t></a:r></a:p></p:txBody></p:sp>'
      '</p:spTree></p:cSld></p:sld>');
  add('ppt/slides/_rels/slide2.xml.rels',
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="$rel/slideLayout" Target="../slideLayouts/slideLayout1.xml"/></Relationships>');
  return Uint8List.fromList(ZipEncoder().encode(z));
}

void main() {
  test('Folien, Platzhalter, Gruppe, Tabelle, Notizen', () {
    final deck = PptxImport.parse(_deck());
    expect(deck.slides.length, 2);
    expect(deck.width, 720);
    expect(deck.height, closeTo(405, 0.01));

    final s1 = deck.slides[0];
    expect(s1.title, 'Quartalsbericht');
    final title = s1.shapes.firstWhere((s) => s.hasText && s.paras.first.text == 'Quartalsbericht');
    // Lage, Größe und Fettdruck stammen aus dem Master.
    expect(title.x, 72);
    expect(title.y, 18);
    expect(title.paras.first.runs.first.size, 40);
    expect(title.paras.first.runs.first.bold, isTrue);
    expect(title.paras.first.align, 1);
    expect(title.anchor, 'ctr');
    expect(title.paras.first.runs.first.color, 0xFF111111);

    final box = s1.shapes.firstWhere((s) => s.paras.isNotEmpty && s.paras.first.text == 'Kasten');
    expect(box.x, 100);
    expect(box.y, 200);
    expect(box.fill, 0xFFFF0000);

    final tbl = s1.shapes.firstWhere((s) => s.kind == PptxKind.table);
    expect(tbl.table!.rows.single.cells.map((c) => c.paras.first.text), ['Zelle A', 'Zelle B']);
    expect(tbl.table!.colWidths.first, closeTo(120, 0.01));

    expect(s1.notes, 'Zahlen vorher prüfen');
    expect(deck.notes.any((n) => n.contains('Diagramm')), isTrue);

    final s2 = deck.slides[1];
    expect(s2.background, 0xFF003366);
    final body = s2.shapes.single;
    expect(body.paras[0].bullet, '–');
    expect(body.paras[1].bullet, '1.');
    expect(body.paras[0].runs.first.size, 20);
  });

  test('Ungültige Datei und alte ppt-Dateien', () {
    expect(() => PptxImport.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<PptxException>()));
    final z = Archive()..addFile(ArchiveFile('x.txt', 1, [1]));
    expect(() => PptxImport.parse(Uint8List.fromList(ZipEncoder().encode(z))), throwsA(isA<PptxException>()));
  });

  testWidgets('Betrachter blättert und zeigt Notizen', (tester) async {
    final deck = PptxImport.parse(_deck());
    await tester.binding.setSurfaceSize(const Size(900, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PptxViewerPage(deck: deck, title: 'Test')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('Quartalsbericht', findRichText: true), findsOneWidget);
    expect(find.text('Zelle A', findRichText: true), findsOneWidget);

    await tester.tap(find.byKey(const Key('pptx-notes')));
    await tester.pumpAndSettle();
    expect(find.text('Zahlen vorher prüfen'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pptx-next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('Erster Punkt', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('pptx-next')).evaluate().isNotEmpty, isTrue);
  });
}
