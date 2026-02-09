import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models.dart';

enum LogKind { chemical, ppu, pid }

enum _ChemicalViewKind { full, engineer }

enum _ShareKind { full, engineer }

class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    required this.initialLogs,
    required this.onCreateFromSnapshot,
    this.onCreatePpuLog,
    this.onCreatePidLog,
  });

  final List<LogEntry> initialLogs;

  // Chemical snapshot (existing flow, now async in your integration)
  final Future<LogEntry> Function() onCreateFromSnapshot;

  // Optional snapshot creators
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

  // -------------------- Timestamp (human readable) --------------------
  // NOTE: This only affects NEW logs created from this screen.
  // It does NOT change how data is captured; it only formats the timestamp field.
  String _humanTimestampNow() {
    final dt = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }
  // -------------------------------------------------------------------

  // -------------------- Engineer filtering (presentation only) --------------------

  bool _isChemicalTotalsLog(LogEntry e) {
    final b = e.body;
    // Chemical snapshot contains these; PPU/PID snapshots do not.
    return b.contains('Live Load (global):') &&
        b.contains('Well:') &&
        b.contains('Stage:') &&
        b.contains('=== ');
  }

  String _asEngineerLog(String body) {
    // Engineer log requires:
    // - Well/Stage (kept at top)
    // - Total volume pumped for each chemical
    // - Computer total for each chemical (Σ pumps preferred, else Computer Total (L))
    // We do NOT change capture—only parse/filter existing body text.

    String? well;
    String? stage;

    final lines = body.split('\n');

    // Pull Well/Stage
    for (final line in lines) {
      final t = line.trimRight();
      if (t.startsWith('Well:')) {
        well = t.substring('Well:'.length).trim();
      } else if (t.startsWith('Stage:')) {
        stage = t.substring('Stage:'.length).trim();
      }
      if (well != null && stage != null) break;
    }

    final Map<String, String?> sumPumpedByChem = {};
    final Map<String, String?> computerTotalByChem = {};

    String? currentChem;

    for (final rawLine in lines) {
      final line = rawLine.trimRight();

      // Section header: === CHEM ===
      if (line.startsWith('=== ') && line.endsWith(' ===')) {
        currentChem = line.substring(4, line.length - 4).trim();
        sumPumpedByChem.putIfAbsent(currentChem, () => null);
        computerTotalByChem.putIfAbsent(currentChem, () => null);
        continue;
      }

      if (currentChem == null) continue;

      final trimmedLeft = line.trimLeft();

      // Σ Volume Pumped (clamped)
      if (trimmedLeft.startsWith('Σ Volume Pumped (L):')) {
        final val = trimmedLeft.substring('Σ Volume Pumped (L):'.length).trim();
        if (val.isNotEmpty) sumPumpedByChem[currentChem] = val;
        continue;
      }

      // Computer Total (clamped):
      // Accept ONLY:
      //   - "Computer Total (Σ pumps) (L): X"   (preferred)
      //   - "Computer Total (L): X"            (fallback)
      // Ignore:
      //   - "Difference (Σ − Computer Total) (L): X"
      //   - "Computer Total Pump 1 (L): X" etc.

      if (trimmedLeft.startsWith('Computer Total (Σ pumps) (L):')) {
        final val = trimmedLeft
            .substring('Computer Total (Σ pumps) (L):'.length)
            .trim();
        if (val.isNotEmpty) computerTotalByChem[currentChem] = val;
        continue;
      }

      if (trimmedLeft.startsWith('Computer Total (L):')) {
        final existing = computerTotalByChem[currentChem];
        if (existing == null || existing.trim().isEmpty) {
          final val = trimmedLeft
              .substring('Computer Total (L):'.length)
              .trim();
          if (val.isNotEmpty) computerTotalByChem[currentChem] = val;
        }
        continue;
      }
    }

    // ---- NEW engineer layout (clean per-chemical blocks) ----
    final buf = StringBuffer();
    // Keep well/stage visible at top (still minimal + useful)
    buf.writeln('Well: ${(well == null || well.isEmpty) ? '-' : well}');
    buf.writeln('Stage: ${(stage == null || stage.isEmpty) ? '-' : stage}');
    buf.writeln('');

    final allChems = <String>{
      ...sumPumpedByChem.keys,
      ...computerTotalByChem.keys,
    }.toList();

    if (allChems.isEmpty) {
      buf.writeln('No chemical totals found in this log.');
      return buf.toString().trimRight();
    }

    for (final chem in allChems) {
      final sum = sumPumpedByChem[chem];
      final comp = computerTotalByChem[chem];

      // Requested style:
      // ====FR====
      // Total volume pumped: 3200
      // Computer total: 3317
      buf.writeln('====${chem.toUpperCase()}====');
      buf.writeln('Total volume pumped: ${sum ?? '-'}');
      buf.writeln('Computer total: ${comp ?? '-'}');
      buf.writeln('');
    }

    return buf.toString().trimRight();
  }

  // -------------------------------------------------------------------------------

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

    // -------------------- Timestamp fix applied here --------------------
    // Keep ID + body exactly as produced; only override timestamp formatting.
    final updatedEntry = LogEntry(
      id: entry.id,
      timestamp: _humanTimestampNow(),
      body: entry.body,
    );
    // -------------------------------------------------------------------

    if (!mounted) return;
    setState(() => _logs.insert(0, updatedEntry));
  }

  Future<void> _openLog(LogEntry e) async {
    if (_selectMode) {
      _toggleSelect(e.id);
      return;
    }

    // Only chemical totals logs get the view-choice dialog.
    if (_isChemicalTotalsLog(e)) {
      final choice = await showDialog<_ChemicalViewKind>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('View log'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(_ChemicalViewKind.full),
              child: const Text('View log (full)'),
            ),
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(ctx).pop(_ChemicalViewKind.engineer),
              child: const Text('View engineer log'),
            ),
          ],
        ),
      );

      if (!mounted) return;
      if (choice == null) return;

      if (choice == _ChemicalViewKind.full) {
        await _edit(e);
      } else {
        final filtered = _asEngineerLog(e.body);
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _EngineerLogViewScreen(
              title: 'Engineer Log',
              timestamp: e.timestamp,
              text: filtered,
            ),
          ),
        );
      }
      return;
    }

    // Non-chemical logs open as-is
    await _edit(e);
  }

  Future<void> _edit(LogEntry e) async {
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

  String _formatLogsPlaintextEngineer(List<LogEntry> entries) {
    if (entries.isEmpty) return 'No logs.';
    final buf = StringBuffer();
    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      buf.writeln('=== Log ${i + 1} ===');
      buf.writeln('Timestamp: ${e.timestamp}');

      if (_isChemicalTotalsLog(e)) {
        buf.writeln(_asEngineerLog(e.body));
      } else {
        // Engineer format unnecessary for PPU/PID: keep unmodified.
        buf.writeln(e.body.trimRight());
      }

      if (i < entries.length - 1) buf.writeln('\n');
    }
    return buf.toString();
  }

  Future<_ShareKind?> _chooseShareKind() async {
    return showDialog<_ShareKind>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Share logs as'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(_ShareKind.full),
            child: const Text('Full logs (unmodified)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(_ShareKind.engineer),
            child: const Text('Engineer logs (filtered)'),
          ),
        ],
      ),
    );
  }

  Future<void> _shareEntries(
    List<LogEntry> entries, {
    required String subject,
  }) async {
    if (entries.isEmpty) return;

    final kind = await _chooseShareKind();
    if (!mounted) return;
    if (kind == null) return;

    final text = (kind == _ShareKind.engineer)
        ? _formatLogsPlaintextEngineer(entries)
        : _formatLogsPlaintext(entries);

    if (text.trim().isEmpty) return;

    try {
      await Share.share(
        text,
        subject: kind == _ShareKind.engineer ? '$subject (Engineer)' : subject,
      );
    } catch (_) {}
  }

  Future<void> _shareAll() async {
    await _shareEntries(_logs, subject: 'Chemvan Logs');
  }

  Future<void> _shareSelected() async {
    if (_selectedIds.isEmpty) return;
    final selected = _logs.where((e) => _selectedIds.contains(e.id)).toList();
    await _shareEntries(selected, subject: 'Chemvan Logs (Selected)');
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
                          _openLog(e);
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

class _EngineerLogViewScreen extends StatelessWidget {
  const _EngineerLogViewScreen({
    required this.title,
    required this.timestamp,
    required this.text,
  });

  final String title;
  final String timestamp;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            Text(timestamp, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: SelectableText(text, style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}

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
