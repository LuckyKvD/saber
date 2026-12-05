import 'dart:io';

import 'package:saber/data/voice_notes.dart';

/// Ein Video oder eine Sprachnotiz, die in der Tagebuchliste unter einem Eintrag steht.
class DiaryMedia {
  const DiaryMedia.video(File this.file, this.time) : voice = null;
  DiaryMedia.voice(VoiceNote note) : voice = note, file = null, time = note.time;

  final File? file;
  final VoiceNote? voice;
  final DateTime time;

  bool get isVideo => file != null;
}
