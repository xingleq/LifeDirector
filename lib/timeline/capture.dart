import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/journal.dart';
import 'recorder.dart';

enum Source {
  camera('拍照', Icons.photo_camera_outlined, Capture.camera),
  gallery('相册', Icons.photo_library_outlined, Capture.gallery),
  voice('录音', Icons.mic_none_rounded, Capture.voice),
  video('录像', Icons.videocam_outlined, Capture.video),
  videoGallery('导入视频', Icons.video_library_outlined, Capture.videoGallery),
  text('文字', Icons.edit_note_rounded, null),
  letter('写给未来', Icons.mail_outline, null),
  album('整理过去的回忆', Icons.auto_awesome_motion_outlined, Capture.album);

  const Source(this.label, this.icon, this.kind);
  final String label;
  final IconData icon;
  final Capture? kind;
}

Future<Source?> selectSource(
  BuildContext context, {
  required bool append,
  bool draft = false,
}) {
  return showModalBottomSheet<Source>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 18),
                child: Text(
                  append ? '追加到这条记录' : '记录一个瞬间',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              LayoutBuilder(
                builder: (context, box) {
                  final columns =
                      box.maxWidth < 270 ||
                          MediaQuery.textScalerOf(context).scale(14) > 19
                      ? 2
                      : 3;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final source in Source.values)
                        if (source != Source.album &&
                            source != Source.letter &&
                            (!append || source != Source.text))
                          SizedBox(
                            width:
                                (box.maxWidth - 10 * (columns - 1)) / columns,
                            child: Material(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(16),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => Navigator.pop(sheet, source),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 15,
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        source.icon,
                                        color: theme.colorScheme.primary,
                                        size: 25,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        source == Source.text && draft
                                            ? '继续草稿'
                                            : source.label,
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              if (!append)
                ListTile(
                  leading: Icon(Source.album.icon),
                  title: Text(Source.album.label),
                  subtitle: const Text('按拍摄日期整理照片，导入前可预览'),
                  onTap: () => Navigator.pop(sheet, Source.album),
                ),
              if (!append)
                ListTile(
                  leading: Icon(Source.letter.icon),
                  title: Text(Source.letter.label),
                  subtitle: const Text('把今天的照片和声音，留给以后的自己'),
                  onTap: () => Navigator.pop(sheet, Source.letter),
                ),
              const SizedBox(height: 12),
              Text(
                append ? '保留原记录的时间和内容' : '相册支持多选，所选照片保存在同一条记录中',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<List<File>> pickSource(
  BuildContext context,
  PendingCapture op, {
  String? prompt,
}) async {
  switch (op.kind) {
    case Capture.video:
    case Capture.videoGallery:
      final video = await ImagePicker().pickVideo(
        source: op.kind == Capture.video
            ? ImageSource.camera
            : ImageSource.gallery,
      );
      return [if (video != null) File(video.path)];
    case Capture.voice:
      final file = await recordVoice(context, op.recording, prompt: prompt);
      return [?file];
    case Capture.album:
    case Capture.gallery:
      final files = await ImagePicker().pickMultiImage(
        requestFullMetadata: false,
      );
      return files.map((f) => File(f.path)).toList();
    case Capture.camera:
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );
      return [if (file != null) File(file.path)];
  }
}

// Only one external picker is allowed at a time. Its destination was persisted
// before Android left the activity. Never infer the target from the latest row.
Future<List<File>> recoverSource(PendingCapture op) async {
  if (op.kind == Capture.voice) {
    return [if (await op.recording.exists()) op.recording];
  }
  final response = await ImagePicker().retrieveLostData();
  if (response.exception != null) throw response.exception!;
  return [for (final file in response.files ?? <XFile>[]) File(file.path)];
}
