import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models.dart';

enum LogKind { chemical, ppu, pid }

class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    required this.initialLogs,
    required this.onCreateFromSnapshot,
    this.onCreatePpuLog,
    this.onCreatePidLog,
  });

  final List<LogEntry> initialLogs;

  // CHANGED: async so we can read SharedPreferences for PPU/PID when needed
  final Future<LogEntry> Function() onCreateFromSnapshot;
  final Future<LogEntry> Function()? onCreatePpuLog;
  final Future<LogEntry> Function()? onCreatePidLog;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  late List<LogEntry> _logs;

  // Multi-select state
  final Set<String> _selectedIds = <String>{};
  bool get _selectMode => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _logs = widget.initialLogs
        .map((e) => LogEntry(id: e.id, timestamp: e.timestamp, body: e.body))
        .toList();
  }

  // CHANGED: now async + shows dialog + awaits correct snapshot creator
  Future<void> _create() async {
    final choice = await showDialog<LogKind>(
      context: context,
      builder: (ctx) {
        final disabledColor = Theme.of(ctx).disabledColor;

        Widget option({
          required String label,
          required LogKind kind,
          required bool enabled,
        }) {
          return SimpleDialogOption(
            onPressed: enabled ? () => Navigator.of(ctx).pop(kind) : null,
            child: Text(
              label,
              style: TextStyle(color: enabled ? null : disabledColor),
            ),
          );
        }

        return SimpleDialog(
          title: const Text('Create log'),
          children: [
            option(
              label: 'Chemical totals',
              kind: LogKind.chemical,
              enabled: true,
            ),
            option(
              label: 'PPU calibration',
              kind: LogKind.ppu,
              enabled: widget.onCreatePpuLog != null,
            ),
            option(
              label: 'PID calibration',
              kind: LogKind.pid,
              enabled: widget.onCreatePidLog != null,
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (choice == null) return;

    late final LogEntry entry;
    switch (choice) {
      case LogKind.chemical:
        entry = await widget.onCreateFromSnapshot();
        break;
      case LogKind.ppu:
        if (widget.onCreatePpuLog == null) return;
        entry = await widget.onCreatePpuLog!();
        break;
      case LogKind.pid:
        if (widget.onCreatePidLog == null) return;
        entry = await widget.onCreatePidLog!();
        break;
    }

    if (!mounted) return;
    setState(() => _logs.insert(0, entry));
  }

  Future<void> _edit(LogEntry e) async {
    if (_selectMode) {
      _toggleSelect(e.id);
      return;
    }
    final updated = await Navigator.of(context).push<LogEntry>(
      MaterialPageRoute(builder: (_) => LogEditScreen(entry: e)),
    );
    if (updated != null) {
      setState(() {
        final idx = _logs.indexWhere((x) => x.id == updated.id);
        if (idx >= 0) _logs[idx] = updated;
      });
    }
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      if (_selectedIds.length == _logs.length) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(_logs.map((e) => e.id));
      }
    });
  }

  Future<void> _bulkDelete() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete $count log${count == 1 ? '' : 's'}?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _logs.removeWhere((e) => _selectedIds.contains(e.id));
        _selectedIds.clear();
      });
    }
  }

  String _formatLogsPlaintext(List<LogEntry> entries) {
    if (entries.isEmpty) return 'No logs.';
    final buf = StringBuffer();
    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      buf.writeln('=== Log ${i + 1} ===');
      buf.writeln('Timestamp: ${e.timestamp}');
      buf.writeln(e.body.trimRight());
      if (i < entries.length - 1) buf.writeln('\n');
    }
    return buf.toString();
  }

  Future<void> _shareAll() async {
    final text = _formatLogsPlaintext(_logs);
    if (text.trim().isEmpty) return;
    try {
      await Share.share(text, subject: 'Chemvan Logs');
    } catch (_) {}
  }

  Future<void> _shareSelected() async {
    if (_selectedIds.isEmpty) return;
    final selected = _logs.where((e) => _selectedIds.contains(e.id)).toList();
    final text = _formatLogsPlaintext(selected);
    if (text.trim().isEmpty) return;
    try {
      await Share.share(text, subject: 'Chemvan Logs (Selected)');
    } catch (_) {}
  }

  // --- Centralized finish: makes toolbar back, Done button, AND Android back consistent ---
  void _finish() {
    // Return the current logs payload to the caller (Home) for persistence.
    Navigator.of(context).pop(_logs);
  }
  // ----------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final title = _selectMode ? 'Selected ${_selectedIds.length}' : 'Logs';

    return PopScope(
      // Don’t let the framework auto-pop; we’ll set the result payload ourselves.
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) {
          // Route already popped (unlikely since canPop=false), nothing to do.
          return;
        }
        _finish(); // identical behavior to toolbar back and Done
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _finish),
          title: Text(title),
          actions: [
            if (!_selectMode) ...[
              IconButton(
                tooltip: 'Share all',
                onPressed: _logs.isEmpty ? null : _shareAll,
                icon: const Icon(Icons.ios_share),
              ),
              IconButton(
                tooltip: 'Create log',
                onPressed: _create,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ] else ...[
              IconButton(
                tooltip: _selectedIds.length == _logs.length
                    ? 'Clear selection'
                    : 'Select all',
                onPressed: _selectAll,
                icon: const Icon(Icons.select_all),
              ),
              IconButton(
                tooltip: 'Share selected',
                onPressed: _shareSelected,
                icon: const Icon(Icons.ios_share),
              ),
              IconButton(
                tooltip: 'Delete selected',
                onPressed: _bulkDelete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ],
        ),
        body: _logs.isEmpty
            ? const Center(child: Text('No logs yet. Tap + to create one.'))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                itemCount: _logs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final e = _logs[i];
                  final isSelected = _selectedIds.contains(e.id);
                  final preview = e.body
                      .split('\n')
                      .firstWhere((_) => true, orElse: () => '');

                  return Card(
                    color: isSelected
                        ? Theme.of(
                            context,
                          ).colorScheme.primary.withOpacity(0.10)
                        : null,
                    child: ListTile(
                      title: Text(
                        e.timestamp,
                        style: isSelected
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                      subtitle: Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: isSelected
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                              )
                            : null,
                      ),
                      onTap: () {
                        if (_selectMode) {
                          _toggleSelect(e.id);
                        } else {
                          _edit(e);
                        }
                      },
                      onLongPress: () => _toggleSelect(e.id),
                    ),
                  );
                },
              ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: FilledButton.icon(
              onPressed: _finish,
              icon: const Icon(Icons.check),
              label: const Text('Done'),
            ),
          ),
        ),
      ),
    );
  }
}

// --- LogEditScreen unchanged below ---
class LogEditScreen extends StatefulWidget {
  const LogEditScreen({super.key, required this.entry});
  final LogEntry entry;
  @override
  State<LogEditScreen> createState() => _LogEditScreenState();
}

class _LogEditScreenState extends State<LogEditScreen> {
  late TextEditingController _ts;
  late TextEditingController _body;

  @override
  void initState() {
    super.initState();
    _ts = TextEditingController(text: widget.entry.timestamp);
    _body = TextEditingController(text: widget.entry.body);
  }

  @override
  void dispose() {
    _ts.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Log'),
        actions: [
          TextButton.icon(
            onPressed: () {
              final updated = LogEntry(
                id: widget.entry.id,
                timestamp: _ts.text.trim(),
                body: _body.text,
              );
              Navigator.of(context).pop(updated);
            },
            icon: const Icon(Icons.save, size: 18),
            label: const Text('Save'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          children: [
            TextField(
              controller: _ts,
              decoration: const InputDecoration(
                labelText: 'Date/Timestamp (ISO)',
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TextField(
                controller: _body,
                decoration: const InputDecoration(
                  labelText: 'Log Body',
                  alignLabelWithHint: true,
                ),
                keyboardType: TextInputType.multiline,
                maxLines: null,
                expands: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
