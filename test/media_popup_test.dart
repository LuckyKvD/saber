import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/launcher/media_popup.dart';

void main() {
  test('Musik-Fenster: Seiten melden sich an und ab, der Zähler wird nie negativ', () async {
    MediaPopup.suppress.value = 0;
    MediaPopup.hide();
    MediaPopup.hide();
    await Future<void>.delayed(Duration.zero);
    expect(MediaPopup.suppress.value, 2);
    MediaPopup.unhide();
    await Future<void>.delayed(Duration.zero);
    expect(MediaPopup.suppress.value, 1);
    MediaPopup.unhide();
    MediaPopup.unhide();
    await Future<void>.delayed(Duration.zero);
    expect(MediaPopup.suppress.value, 0);
  });
}
