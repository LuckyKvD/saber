import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/whisper_models.dart';

void main() {
  test('Engine-Kennungen und Dateinamen der Whisper-Modelle', () {
    expect(WhisperModels.sizeOfEngine('android'), isNull);
    expect(WhisperModels.sizeOfEngine('whisper-base'), WhisperSize.base);
    expect(WhisperModels.sizeOfEngine('whisper-small'), WhisperSize.small);
    expect(WhisperModels.engineOf(WhisperSize.small), 'whisper-small');
    expect(WhisperModels.fileOf(WhisperSize.base), 'ggml-base-q5_1.bin');
    expect(WhisperModels.urlOf(WhisperSize.small), 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin');
    expect(WhisperModels.minBytes(WhisperSize.small) > WhisperModels.minBytes(WhisperSize.base), isTrue);
  });
}
