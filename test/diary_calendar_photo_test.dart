import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';

void main() {
  test('Kalenderfoto: Vorschaubild mit Textseiten-Breite (720) ist kein Foto', () {
    expect(Diary.isPhotoPreviewWidth(Diary.pagePreviewWidth), isFalse);
    expect(Diary.isPhotoPreviewWidth(0), isFalse);
  });

  test('Kalenderfoto: Foto-Vorschau (höchstens 360 breit) wird als Foto erkannt', () {
    expect(Diary.isPhotoPreviewWidth(360), isTrue);
    expect(Diary.isPhotoPreviewWidth(200), isTrue);
    expect(Diary.isPhotoPreviewWidth(1), isTrue);
  });
}
