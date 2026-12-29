import 'dart:io';

import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/pages/import/open_special.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/data/browser/download_log.dart';
import 'package:share_plus/share_plus.dart';

/// Laufende und abgeschlossene Downloads des Browsers.
class BrowserDownloadsPage extends StatelessWidget {
  const BrowserDownloadsPage({super.key});

  static String size(int bytes) {
    if (bytes >= 1048576) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  File? _file(DownloadItem i) {
    if (i.path.isEmpty || i.path.contains('://')) return null;
    final f = File(i.path);
    return f.existsSync() ? f : null;
  }

  Future<void> _act(BuildContext context, DownloadItem i, String v) async {
    final log = DownloadLog.instance;
    final f = _file(i);
    switch (v) {
      case 'open':
        if (f != null) {
          if (SpecialFiles.handles(i.name)) {
            final bytes = await f.readAsBytes();
            if (context.mounted) await SpecialFiles.open(context, i.name, bytes);
          } else {
            await OpenFile.open(f.path);
          }
        }
      case 'share':
        if (f != null) await shareOrMail(context, ShareParams(files: [XFile(f.path)]));
      case 'print':
        if (f != null) {
          final bytes = await f.readAsBytes();
          if (!context.mounted) return;
          await PdfPrint.printPdf(context, bytes, i.name);
        }
      case 'remove':
        log.remove(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final log = DownloadLog.instance..ensureLoaded();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        actions: [
          IconButton(
            key: const Key('downloads-clear'),
            tooltip: 'Abgeschlossene aus der Liste entfernen',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: log.clearFinished,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: log,
        builder: (context, _) {
          if (log.items.isEmpty) return const Center(child: Text('Noch keine Downloads.'));
          return ListView.separated(
            key: const Key('downloads-list'),
            itemCount: log.items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, n) {
              final i = log.items[n];
              final f = _file(i);
              final t = i.time;
              final when = '${t.day}.${t.month}. ${_two(t.hour)}:${_two(t.minute)}';
              final String sub;
              switch (i.state) {
                case DownloadState.running:
                  sub = '${size(i.got)}${i.total == null ? '' : ' von ${size(i.total!)}'}';
                case DownloadState.done:
                  sub = '$when · ${size(i.got)}${i.path.isEmpty ? '' : ' · ${i.path}'}';
                case DownloadState.failed:
                  sub = '$when · ${i.error.isEmpty ? 'Fehlgeschlagen' : i.error}';
              }
              return ListTile(
                key: Key('download-${i.id}'),
                leading: Icon(switch (i.state) {
                  DownloadState.running => Icons.downloading,
                  DownloadState.done => Icons.download_done,
                  DownloadState.failed => Icons.error_outline,
                }),
                title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (i.state == DownloadState.running)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: LinearProgressIndicator(value: i.total == null || i.total == 0 ? null : i.got / i.total!),
                      ),
                  ],
                ),
                onTap: f == null ? null : () => _act(context, i, 'open'),
                trailing: i.state == DownloadState.running
                    ? null
                    : PopupMenuButton<String>(
                        key: Key('download-menu-${i.id}'),
                        onSelected: (v) => _act(context, i, v),
                        itemBuilder: (_) => [
                          if (f != null) const PopupMenuItem(value: 'open', child: Text('Öffnen')),
                          if (f != null) const PopupMenuItem(value: 'share', child: Text('Teilen …')),
                          if (f != null && i.isPdf) const PopupMenuItem(value: 'print', child: Text('Drucken …')),
                          const PopupMenuItem(value: 'remove', child: Text('Aus der Liste entfernen')),
                        ],
                      ),
              );
            },
          );
        },
      ),
    );
  }
}
