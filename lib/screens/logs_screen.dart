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

  // -------------------- Trends (charting) --------------------

  void _openTrends() {
    final points = _buildTrendPointsFromLogs(_logs);
    if (points.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No chemical totals logs found to chart.'),
        ),
      );
      return;
    }

    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => _TrendsScreen(points: points)));
  }

  List<_ChemTrendPoint> _buildTrendPointsFromLogs(List<LogEntry> logs) {
    // _logs is newest-first (insert(0, ...)).
    // We want oldest-left on chart, so iterate reverse (oldest -> newest).
    final out = <_ChemTrendPoint>[];
    for (final e in logs.reversed) {
      if (!_isChemicalTotalsLog(e)) continue;
      out.addAll(_parseChemicalTotalsLogForTrends(e));
    }
    return out;
  }

  List<_ChemTrendPoint> _parseChemicalTotalsLogForTrends(LogEntry entry) {
    final lines = entry.body.split('\n');

    String well = '-';
    String stage = '-';

    for (final line in lines) {
      final t = line.trimRight();
      if (t.startsWith('Well:')) {
        final v = t.substring('Well:'.length).trim();
        well = v.isEmpty ? '-' : v;
      } else if (t.startsWith('Stage:')) {
        final v = t.substring('Stage:'.length).trim();
        stage = v.isEmpty ? '-' : v;
      }
      if (well != '-' && stage != '-') break;
    }

    final points = <_ChemTrendPoint>[];

    String? currentChem;
    double? sumPumped;
    double? computerTotal;
    final Map<String, double> ppusByPump = {};

    void commitSection() {
      if (currentChem == null) return;

      // Only keep if we have at least something meaningful
      if (sumPumped == null && computerTotal == null && ppusByPump.isEmpty) {
        return;
      }

      double? ppuAvg;
      if (ppusByPump.isNotEmpty) {
        final vals = ppusByPump.values.toList();
        ppuAvg = vals.reduce((a, b) => a + b) / vals.length;
      }

      points.add(
        _ChemTrendPoint(
          chemical: currentChem!,
          timestampLabel: entry.timestamp,
          well: well,
          stage: stage,
          sumPumpedL: sumPumped,
          computerTotalL: computerTotal,
          differenceL: (sumPumped != null && computerTotal != null)
              ? (sumPumped! - computerTotal!)
              : null,
          ppuAvg: ppuAvg,
          ppusByPump: Map<String, double>.from(ppusByPump),
        ),
      );
    }

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final trimmedLeft = line.trimLeft();

      // Section header: === CHEM ===
      if (line.startsWith('=== ') && line.endsWith(' ===')) {
        // commit previous section
        commitSection();

        // start new section
        currentChem = line.substring(4, line.length - 4).trim();
        sumPumped = null;
        computerTotal = null;
        ppusByPump.clear();
        continue;
      }

      if (currentChem == null) continue;

      // Σ Volume Pumped (L): X
      if (trimmedLeft.startsWith('Σ Volume Pumped (L):')) {
        final v = trimmedLeft.substring('Σ Volume Pumped (L):'.length).trim();
        final d = double.tryParse(v);
        if (d != null) sumPumped = d;
        continue;
      }

      // Computer Total (Σ pumps) (L): X  (preferred)
      if (trimmedLeft.startsWith('Computer Total (Σ pumps) (L):')) {
        final v = trimmedLeft
            .substring('Computer Total (Σ pumps) (L):'.length)
            .trim();
        final d = double.tryParse(v);
        if (d != null) computerTotal = d;
        continue;
      }

      // Computer Total (L): X  (fallback, only if Σ pumps not present)
      if (trimmedLeft.startsWith('Computer Total (L):')) {
        if (computerTotal == null) {
          final v = trimmedLeft.substring('Computer Total (L):'.length).trim();
          final d = double.tryParse(v);
          if (d != null) computerTotal = d;
        }
        continue;
      }

      // Legacy PPU: "PPUs: 6000"
      if (trimmedLeft.startsWith('PPUs:')) {
        final v = trimmedLeft.substring('PPUs:'.length).trim();
        final d = double.tryParse(v);
        if (d != null) {
          ppusByPump['all'] = d;
        }
        continue;
      }

      // Per-pump PPU: "PPUs — Pump 3: 6120"
      if (trimmedLeft.startsWith('PPUs — Pump ')) {
        final after = trimmedLeft.substring('PPUs — Pump '.length);
        final parts = after.split(':');
        if (parts.length >= 2) {
          final pump = parts.first.trim(); // e.g., "3"
          final v = parts.sublist(1).join(':').trim();
          final d = double.tryParse(v);
          if (d != null) ppusByPump[pump] = d;
        }
        continue;
      }
    }

    // commit last section
    commitSection();

    return points;
  }

  // ----------------------------------------------------------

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
                tooltip: 'Trends',
                onPressed: _logs.isEmpty ? null : _openTrends,
                icon: const Icon(Icons.show_chart),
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

// -------------------- Trends UI (index-based: oldest -> newest) --------------------

class _ChemTrendPoint {
  final String chemical;
  final String timestampLabel;
  final String well;
  final String stage;

  final double? sumPumpedL;
  final double? computerTotalL;
  final double? differenceL;

  final double? ppuAvg;
  final Map<String, double> ppusByPump;

  _ChemTrendPoint({
    required this.chemical,
    required this.timestampLabel,
    required this.well,
    required this.stage,
    required this.sumPumpedL,
    required this.computerTotalL,
    required this.differenceL,
    required this.ppuAvg,
    required this.ppusByPump,
  });
}

class _TrendsScreen extends StatefulWidget {
  const _TrendsScreen({required this.points});
  final List<_ChemTrendPoint> points;

  @override
  State<_TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<_TrendsScreen> {
  late final List<String> _chemicals;
  String? _selectedChem;
  bool _showDifference = true;

  @override
  void initState() {
    super.initState();
    final set = <String>{};
    for (final p in widget.points) {
      set.add(p.chemical);
    }
    _chemicals = set.toList()..sort();
    _selectedChem = _chemicals.isEmpty ? null : _chemicals.first;
  }

  @override
  Widget build(BuildContext context) {
    final chem = _selectedChem;
    final filtered = (chem == null)
        ? const <_ChemTrendPoint>[]
        : widget.points.where((p) => p.chemical == chem).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Trends')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedChem,
                    decoration: const InputDecoration(
                      labelText: 'Chemical',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _chemicals
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedChem = v),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Δ line'),
                  selected: _showDifference,
                  onSelected: (v) => setState(() => _showDifference = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'No chemical totals logs found for this chemical.',
                      ),
                    )
                  : ListView(
                      children: [
                        _ChartCard(
                          title: 'Straps Σ vs Computer Total (L)',
                          child: SizedBox(
                            height: 220,
                            child: _VolumeChart(
                              points: filtered,
                              showDifference: _showDifference,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ChartCard(
                          title: 'PPU Trend (avg)',
                          child: SizedBox(
                            height: 180,
                            child: _PpuChart(points: filtered),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ChartCard(
                          title: 'Latest snapshot (quick read)',
                          child: _LatestSummary(points: filtered),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _LatestSummary extends StatelessWidget {
  const _LatestSummary({required this.points});
  final List<_ChemTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final last = points.isEmpty ? null : points.last;
    if (last == null) return const Text('—');

    String fmt(double? v) => v == null ? '-' : v.toStringAsFixed(0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Well: ${last.well}   |   Stage: ${last.stage}'),
        const SizedBox(height: 6),
        Text('Σ Pumped (L): ${fmt(last.sumPumpedL)}'),
        Text('Computer Total (L): ${fmt(last.computerTotalL)}'),
        Text('Δ (Σ − Computer) (L): ${fmt(last.differenceL)}'),
        const SizedBox(height: 6),
        Text(
          'PPU avg: ${last.ppuAvg == null ? '-' : last.ppuAvg!.toStringAsFixed(0)}',
        ),
      ],
    );
  }
}

class _VolumeChart extends StatelessWidget {
  const _VolumeChart({required this.points, required this.showDifference});
  final List<_ChemTrendPoint> points;
  final bool showDifference;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LineChartPainter(
        series: [
          _Series(
            label: 'Σ Pumped',
            values: points.map((p) => p.sumPumpedL).toList(),
          ),
          _Series(
            label: 'Computer',
            values: points.map((p) => p.computerTotalL).toList(),
          ),
          if (showDifference)
            _Series(
              label: 'Δ',
              values: points.map((p) => p.differenceL).toList(),
              dashed: true,
            ),
        ],
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _PpuChart extends StatelessWidget {
  const _PpuChart({required this.points});
  final List<_ChemTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LineChartPainter(
        series: [
          _Series(
            label: 'PPU avg',
            values: points.map((p) => p.ppuAvg).toList(),
          ),
        ],
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _Series {
  final String label;
  final List<double?> values;
  final bool dashed;

  _Series({required this.label, required this.values, this.dashed = false});
}

/// Minimal dependency-free line chart.
/// X-axis is index-based (oldest -> newest).
class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.series});

  final List<_Series> series;

  @override
  void paint(Canvas canvas, Size size) {
    final padL = 36.0;
    final padR = 10.0;
    final padT = 10.0;
    final padB = 22.0;

    final plot = Rect.fromLTWH(
      padL,
      padT,
      (size.width - padL - padR).clamp(1, double.infinity),
      (size.height - padT - padB).clamp(1, double.infinity),
    );

    // Gather all values for scaling
    final all = <double>[];
    int maxLen = 0;
    for (final s in series) {
      if (s.values.length > maxLen) maxLen = s.values.length;
      for (final v in s.values) {
        if (v != null && v.isFinite) all.add(v);
      }
    }

    // Axes
    final axis = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(plot.left, plot.top),
      Offset(plot.left, plot.bottom),
      axis,
    );
    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      axis,
    );

    if (all.isEmpty || maxLen <= 1) {
      final tp = _tp('Not enough data to chart', 12);
      tp.layout(maxWidth: plot.width);
      tp.paint(canvas, Offset(plot.left + 8, plot.top + 8));
      return;
    }

    double minY = all.reduce((a, b) => a < b ? a : b);
    double maxY = all.reduce((a, b) => a > b ? a : b);
    if (minY == maxY) {
      minY -= 1;
      maxY += 1;
    }

    double yToPx(double y) {
      final t = (y - minY) / (maxY - minY);
      return plot.bottom - t * plot.height;
    }

    double xToPx(int i) {
      final t = i / (maxLen - 1);
      return plot.left + t * plot.width;
    }

    // Y labels: min/max
    final tpMax = _tp(maxY.toStringAsFixed(0), 10);
    tpMax.layout();
    tpMax.paint(canvas, Offset(2, plot.top - 2));

    final tpMin = _tp(minY.toStringAsFixed(0), 10);
    tpMin.layout();
    tpMin.paint(canvas, Offset(2, plot.bottom - tpMin.height));

    // Draw series
    for (final s in series) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      final path = Path();
      bool started = false;

      for (int i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null || !v.isFinite) continue;

        final x = xToPx(i);
        final y = yToPx(v);

        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
      }

      if (!started) continue;

      if (!s.dashed) {
        canvas.drawPath(path, paint);
      } else {
        _drawDashedPath(canvas, path, paint, dash: 6, gap: 4);
      }
    }

    // Legend
    final legend = series.map((s) => s.label).join('   ');
    final tpLegend = _tp(legend, 10);
    tpLegend.layout(maxWidth: plot.width);
    tpLegend.paint(canvas, Offset(plot.left, plot.bottom + 4));
  }

  TextPainter _tp(String text, double size) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    );
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final metrics = path.computeMetrics().toList();
    for (final m in metrics) {
      double dist = 0;
      while (dist < m.length) {
        final len = (dist + dash <= m.length) ? dash : (m.length - dist);
        final seg = m.extractPath(dist, dist + len);
        canvas.drawPath(seg, paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    // Painter is cheap; simple repaint condition
    return true;
  }
}
