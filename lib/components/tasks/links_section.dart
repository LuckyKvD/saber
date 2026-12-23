import 'dart:async';
import 'package:saber/pages/ablage_feder_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/feder_link_picker.dart';
import 'package:saber/data/attachments.dart';
import 'package:saber/data/feder_link.dart';
import 'package:saber/pages/attachment_viewer.dart';

/// Feder: Liste von Verknüpfungen (`feder://`) mit Knöpfen zum Verknüpfen von Feder-Inhalten und zum
/// Anhängen einer Datei vom Gerät. Wird im Termin-Editor genutzt; [links] wird direkt geändert.
class LinksSection extends StatefulWidget {
  const LinksSection({super.key, required this.links, this.onChanged});

  final List<String> links;
  final VoidCallback? onChanged;

  @override
  State<LinksSection> createState() => _LinksSectionState();
}

class _LinksSectionState extends State<LinksSection> {
  bool _busy = false;
  String? _error;

  void _changed() {
    setState(() {});
    widget.onChanged?.call();
  }

  Future<void> _addLink() async {
    final l = await pickFederLink(context);
    if (l != null && !widget.links.contains(l.uri)) {
      widget.links.add(l.uri);
      _changed();
    }
  }

  Future<void> _attachFile() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.any);
      if (f == null) return;
      setState(() => _busy = true);
      final path = await Attachments.add(f.name, await f.readAsBytes());
      if (!mounted) return;
      _busy = false;
      widget.links.add(FederLink(path).uri);
      _changed();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _open(FederLink fl) async {
    if (fl.kind == FederLinkKind.file) {
      await openAttachment(context, fl.path);
    } else {
      unawaited(openFederLink(context, fl));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final u in List<String>.of(widget.links))
          Builder(
            builder: (c) {
              final fl = FederLink.tryParse(u);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(fl == null ? Icons.link : (fl.kind == FederLinkKind.file ? Icons.attach_file : Icons.open_in_new)),
                title: Text(fl?.label ?? u, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: fl == null ? null : Text(fl.path, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: fl == null ? null : () => _open(fl),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    widget.links.remove(u);
                    _changed();
                  },
                ),
              );
            },
          ),
        Wrap(
          children: [
            TextButton.icon(key: const Key('event-add-link'), icon: const Icon(Icons.add_link), label: const Text('Feder-Inhalt verknüpfen'), onPressed: _addLink),
            TextButton.icon(key: const Key('event-add-file'), icon: const Icon(Icons.attach_file), label: const Text('Datei anhängen'), onPressed: _busy ? null : _attachFile),
          ],
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}
