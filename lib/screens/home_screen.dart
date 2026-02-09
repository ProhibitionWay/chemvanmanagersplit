import 'dart:convert' as convert;
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models.dart';
import '../math_helpers.dart';
import 'config_screen.dart';
import 'logs_screen.dart';
import 'pid_tuning_screen.dart';
import 'ppu_advisor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.darkMode,
    required this.onSetDarkMode,
  });
  final bool darkMode;
  final ValueChanged<bool> onSetDarkMode;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final wellController = TextEditingController();
  final stageController = TextEditingController();

  List<ChemCfg> _config = <ChemCfg>[];
  bool liveEnabled = false; // global on/off

  late TabController _tabs;
  bool _tabsInitialized = false;

  bool _settingsOpen = false;

  // Per-chemical controllers (dynamic)
  final Map<String, _ChemCtrls> _chemCtrls = {}; // inputs
  final Map<String, Map<String, String>> _chemOutputs =
      {}; // outputs per chemical
  final Map<String, Map<String, bool>> _liveMap =
      {}; // per chem: toteIndex -> selected

  // Logs
  List<LogEntry> _logs = [];

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  @override
  void dispose() {
    if (_tabsInitialized) _tabs.dispose();
    for (final c in _chemCtrls.values) {
      c.dispose();
    }
    wellController.dispose();
    stageController.dispose();
    super.dispose();
  }

  Future<void> _initAll() async {
    await _loadConfig();
    await _loadLiveSettings();
    if (_config.isNotEmpty) _rebuildTabs();
    await _restoreAllIO();
    await _loadLogs();
    setState(() {});
  }

  Future<void> _loadConfig() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(Prefs.configJson);
    _config = [];
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = convert.jsonDecode(raw) as List<dynamic>;
        _config = list
            .map((e) => ChemCfg.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        for (final c in _config) c.normalize();
      } catch (_) {}
    }
  }

  Future<void> _loadLiveSettings() async {
    final p = await SharedPreferences.getInstance();
    liveEnabled = p.getBool(Prefs.liveEnabled) ?? false;
    for (final chem in _config) {
      final s = p.getString(Prefs.liveMapKey(chem.name));
      Map<String, bool> map = {};
      if (s != null && s.isNotEmpty) {
        try {
          final raw = Map<String, dynamic>.from(
            convert.jsonDecode(s) as Map<String, dynamic>,
          );
          raw.forEach((k, v) => map[k] = (v == true));
        } catch (_) {}
      }
      for (int i = 0; i < chem.toteCount; i++) {
        map.putIfAbsent('t$i', () => false);
      }
      _liveMap[chem.name] = map;
    }
  }

  Future<void> _syncLiveMapWithConfig() async {
    for (final chem in _config) {
      _liveMap.putIfAbsent(chem.name, () => {});
      for (int i = 0; i < chem.toteCount; i++) {
        _liveMap[chem.name]!.putIfAbsent('t$i', () => false);
      }
      final keys = List<String>.from(_liveMap[chem.name]!.keys);
      for (final k in keys) {
        final idx = int.tryParse(k.replaceFirst('t', '')) ?? 0;
        if (idx >= chem.toteCount)
          _liveMap[chem.name]!.remove(k); // auto-deselect removed totes
      }
    }
    final p = await SharedPreferences.getInstance();
    for (final e in _liveMap.entries) {
      await p.setString(Prefs.liveMapKey(e.key), convert.jsonEncode(e.value));
    }
  }

  void _rebuildTabs() {
    _tabs = TabController(length: _config.length, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
    _tabsInitialized = true;

    for (final chem in _config) {
      _chemCtrls.putIfAbsent(chem.name, () => _ChemCtrls(chem.toteCount));
      _chemCtrls[chem.name]!.resize(chem.toteCount);
      _chemOutputs.putIfAbsent(chem.name, () => <String, String>{});
      final ctrls = _chemCtrls[chem.name]!;
      ctrls.listen(
        () => _saveInputs(Prefs.inputsKey(chem.name), ctrls.toMap()),
      );
    }
  }

  Future<void> _restoreAllIO() async {
    final p = await SharedPreferences.getInstance();
    for (final chem in _config) {
      final ctrls = _chemCtrls[chem.name]!;
      _loadInputs(Prefs.inputsKey(chem.name), ctrls.toMap(), p);
      _chemOutputs[chem.name]!.clear();
      _chemOutputs[chem.name]!.addAll(
        _loadOutputs(Prefs.outputsKey(chem.name), p),
      );
    }
  }

  Future<void> _saveInputs(
    String key,
    Map<String, TextEditingController> inputs,
  ) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      key,
      convert.jsonEncode(inputs.map((k, v) => MapEntry(k, v.text))),
    );
  }

  Map<String, String> _loadOutputs(String key, SharedPreferences p) {
    final s = p.getString(key);
    if (s == null || s.isEmpty) return {};
    try {
      final raw = convert.jsonDecode(s) as Map<String, dynamic>;
      return raw.map((k, v) => MapEntry(k, v?.toString() ?? ''));
    } catch (_) {
      return {};
    }
  }

  void _loadInputs(
    String key,
    Map<String, TextEditingController> ctrls,
    SharedPreferences p,
  ) {
    final s = p.getString(key);
    if (s == null || s.isEmpty) return;
    try {
      final raw = Map<String, dynamic>.from(
        convert.jsonDecode(s) as Map<String, dynamic>,
      );
      raw.forEach((k, v) {
        final c = ctrls[k];
        if (c != null) c.text = (v?.toString() ?? '');
      });
    } catch (_) {}
  }

  Future<void> _loadLogs() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(Prefs.logsJson);
    if (raw == null || raw.isEmpty) {
      _logs = [];
      return;
    }
    try {
      final list = (convert.jsonDecode(raw) as List)
          .map((e) => LogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      _logs = list;
    } catch (_) {
      _logs = [];
    }
  }

  Future<void> _saveLogs() async {
    final p = await SharedPreferences.getInstance();
    final payload = _logs.map((e) => e.toJson()).toList();
    await p.setString(Prefs.logsJson, convert.jsonEncode(payload));
  }

  String _buildLogBodySnapshot() {
    final now = DateTime.now().toIso8601String();
    final well = wellController.text.trim();
    final stage = stageController.text.trim();

    final buf = StringBuffer();
    buf.writeln('Date/Timestamp: $now');
    buf.writeln('Well: ${well.isEmpty ? '-' : well}');
    buf.writeln('Stage: ${stage.isEmpty ? '-' : stage}');
    buf.writeln('');

    if (_config.isEmpty) {
      buf.writeln('No chemicals configured.');
      return buf.toString();
    }

    // Live-load settings summary
    buf.writeln('Live Load (global): ${liveEnabled ? "ON" : "OFF"}');

    // *** FIX: Always iterate chemicals; per-chem "anyLive" already accounts for global flag.
    for (final chem in _config) {
      buf.writeln('=== ${chem.name} ===');

      final ctrls = _chemCtrls[chem.name]!;
      final liveMap = _liveMap[chem.name] ?? {};
      final anyLive = liveEnabled && liveMap.values.any((v) => v);

      // Determine pumps used in this chemical
      final usedPumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
        if (pump.isNotEmpty) usedPumps.add(pump);
      }
      final perPumpMode = usedPumps.isNotEmpty;

      // --- INPUTS (ordered to match Home) ---

      // 1) All START straps
      for (int i = 0; i < chem.toteCount; i++) {
        final tIdx = i + 1;
        final sTxt = ctrls.toteStart[i].text.trim();
        buf.writeln('Inputs — Tote $tIdx:');
        buf.writeln('  Start Strap (CM): ${sTxt.isEmpty ? '-' : sTxt}');
      }

      // 2) All PRE straps (live totes only)
      if (anyLive) {
        for (int i = 0; i < chem.toteCount; i++) {
          final tIdx = i + 1;
          if (liveMap['t$i'] == true) {
            final pTxt = ctrls.totePre[i].text.trim();
            buf.writeln('Inputs — Tote $tIdx:');
            buf.writeln(
              '  Pre-transfer Strap (CM): ${pTxt.isEmpty ? '-' : pTxt}',
            );
          }
        }
      }

      // 2b) Computer PRE totals (legacy vs per-pump)
      if (anyLive) {
        if (!perPumpMode) {
          buf.writeln(
            '  Computer Total (pre) (L): ${ctrls.computerPre.text.trim().isEmpty ? '-' : ctrls.computerPre.text.trim()}',
          );
        } else {
          // Only pumps with live totes
          final livePumps = <String>{};
          for (int i = 0; i < chem.toteCount; i++) {
            final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
            if (pump.isEmpty) continue;
            if (liveMap['t$i'] == true) livePumps.add(pump);
          }
          for (final p in kPumpNumbers) {
            if (livePumps.contains(p)) {
              final pre = ctrls.pumpComputerPre[p]!.text.trim();
              buf.writeln(
                '  Computer Total Pump $p (pre) (L): ${pre.isEmpty ? '-' : pre}',
              );
            }
          }
        }
      }

      // 3) All END straps
      for (int i = 0; i < chem.toteCount; i++) {
        final tIdx = i + 1;
        final eTxt = ctrls.toteEnd[i].text.trim();
        buf.writeln('Inputs — Tote $tIdx:');
        buf.writeln('  End Strap (CM): ${eTxt.isEmpty ? '-' : eTxt}');
      }

      // 3b) Computer END totals (legacy vs per-pump)
      if (!perPumpMode) {
        buf.writeln(
          '  Computer Total (end) (L): ${ctrls.computerEnd.text.trim().isEmpty ? '-' : ctrls.computerEnd.text.trim()}',
        );
      } else {
        for (final p in kPumpNumbers) {
          bool used = false;
          for (int i = 0; i < chem.toteCount; i++) {
            final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
            if (pump == p) {
              used = true;
              break;
            }
          }
          if (used) {
            final endT = ctrls.pumpComputerEnd[p]!.text.trim();
            buf.writeln(
              '  Computer Total Pump $p (end) (L): ${endT.isEmpty ? '-' : endT}',
            );
          }
        }
      }

      // 4) PPUs (legacy vs per-pump)
      if (!perPumpMode) {
        buf.writeln(
          '  PPUs: ${ctrls.ppus.text.trim().isEmpty ? '-' : ctrls.ppus.text.trim()}',
        );
      } else {
        for (final p in kPumpNumbers) {
          bool used = false;
          for (int i = 0; i < chem.toteCount; i++) {
            final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
            if (pump == p) {
              used = true;
              break;
            }
          }
          if (used) {
            final val = ctrls.pumpPPUs[p]!.text.trim();
            buf.writeln('  PPUs — Pump $p: ${val.isEmpty ? '-' : val}');
          }
        }
      }

      // --- OUTPUTS ---
      final outs = _chemOutputs[chem.name] ?? const <String, String>{};
      if (outs.isEmpty) {
        buf.writeln('Outputs: (none yet)');
      } else {
        buf.writeln('Outputs:');
        for (int i = 0; i < chem.toteCount; i++) {
          final t = i + 1;
          final vs = outs['t${i}_vol_start'];
          final ve = outs['t${i}_vol_end'];
          final est = outs['t${i}_est_transfer']; // only for live totes
          if (vs != null) buf.writeln('  T$t Vol Start (L): $vs');
          if (est != null) buf.writeln('  T$t Estimated Transfer (L): $est');
          if (ve != null) buf.writeln('  T$t Vol End (L): $ve');
        }
        // Per-pump computer totals present in outputs
        bool anyPumpTotals = false;
        for (final p in kPumpNumbers) {
          final key = 'pump_p${p}_computer_total';
          final val = outs[key];
          if (val != null) {
            anyPumpTotals = true;
            buf.writeln('  Computer Total Pump $p (L): $val');
          }
        }
        if (outs['sum_volume_pumped'] != null) {
          buf.writeln('  Σ Volume Pumped (L): ${outs['sum_volume_pumped']}');
        }
        if (outs['computer_total'] != null) {
          buf.writeln(
            anyPumpTotals
                ? '  Computer Total (Σ pumps) (L): ${outs['computer_total']}'
                : '  Computer Total (L): ${outs['computer_total']}',
          );
        }
        if (outs['difference'] != null) {
          buf.writeln(
            '  Difference (Σ − Computer Total) (L): ${outs['difference']}',
          );
        }
      }

      buf.writeln('');
    }

    return buf.toString().trimRight();
  }

  // --- PPU/PID snapshot builders (read persisted screen state) ---

  Future<String> _buildPpuLogBodySnapshot() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(Prefs.ppuAdvisorJson);

    final buf = StringBuffer();
    buf.writeln('PPU Calibration Snapshot');
    buf.writeln('Date/Timestamp: ${DateTime.now().toIso8601String()}');
    buf.writeln('');

    if (raw == null || raw.isEmpty) {
      buf.writeln('No PPU calibration data saved yet.');
      return buf.toString().trimRight();
    }

    try {
      final decoded = convert.jsonDecode(raw);
      if (decoded is! Map) {
        buf.writeln('PPU data present but not in expected format.');
        return buf.toString().trimRight();
      }

      final pumps = decoded['pumps'];
      if (pumps is! Map) {
        buf.writeln('No per-pump PPU data found.');
        return buf.toString().trimRight();
      }

      bool any = false;

      for (final entry in pumps.entries) {
        final pump = entry.key.toString();
        final v = entry.value;
        if (v is! Map) continue;

        final m = v.map(
          (k, vv) => MapEntry(k.toString(), (vv ?? '').toString()),
        );

        final ppu = (m['ppu'] ?? '').trim();
        final vol = (m['volL'] ?? '').trim();
        final rate = (m['rateLpm'] ?? '').trim();
        final t = (m['tMeasSec'] ?? '').trim();
        final resultText = (m['resultText'] ?? '').trim();
        final warnText = (m['warnText'] ?? '').trim();

        final hasAny =
            ppu.isNotEmpty ||
            vol.isNotEmpty ||
            rate.isNotEmpty ||
            t.isNotEmpty ||
            resultText.isNotEmpty ||
            warnText.isNotEmpty;

        if (!hasAny) continue;

        any = true;
        buf.writeln('--- Pump $pump ---');
        if (ppu.isNotEmpty) buf.writeln('Current PPU: $ppu');
        if (vol.isNotEmpty) buf.writeln('Test Volume (L): $vol');
        if (rate.isNotEmpty) buf.writeln('Set Rate (L/min): $rate');
        if (t.isNotEmpty) buf.writeln('Measured Time (s): $t');

        if (resultText.isNotEmpty) {
          buf.writeln('');
          buf.writeln(resultText);
        }
        if (warnText.isNotEmpty) {
          buf.writeln('');
          buf.writeln('WARNING: $warnText');
        }
        buf.writeln('');
      }

      if (!any) {
        buf.writeln('No PPU calibration values have been entered yet.');
      }

      return buf.toString().trimRight();
    } catch (_) {
      buf.writeln('Failed to parse PPU calibration data.');
      return buf.toString().trimRight();
    }
  }

  Future<String> _buildPidLogBodySnapshot() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('pid_tuning_v1');

    final buf = StringBuffer();
    buf.writeln('PID Calibration Snapshot');
    buf.writeln('Date/Timestamp: ${DateTime.now().toIso8601String()}');
    buf.writeln('');

    if (raw == null || raw.isEmpty) {
      buf.writeln('No PID calibration data saved yet.');
      return buf.toString().trimRight();
    }

    try {
      final decoded = convert.jsonDecode(raw);
      if (decoded is! Map) {
        buf.writeln('PID data present but not in expected format.');
        return buf.toString().trimRight();
      }

      bool any = false;

      for (int i = 1; i <= 8; i++) {
        final key = 'p$i';
        final v = decoded[key];
        if (v is! Map) continue;

        final m = v.map(
          (kk, vv) => MapEntry(kk.toString(), (vv ?? '').toString()),
        );

        final dead = (m['dead'] ?? '').trim();
        final rate = (m['rate'] ?? '').trim();
        final out = (m['out'] ?? '').trim();
        final span = (m['span'] ?? '').trim();
        final pg = (m['pg'] ?? '').trim();
        final ig = (m['ig'] ?? '').trim();

        final hasAny =
            dead.isNotEmpty ||
            rate.isNotEmpty ||
            out.isNotEmpty ||
            span.isNotEmpty ||
            pg.isNotEmpty ||
            ig.isNotEmpty;

        if (!hasAny) continue;

        any = true;
        buf.writeln('--- Pump $i ---');
        if (dead.isNotEmpty) buf.writeln('Dead Band: $dead');
        if (rate.isNotEmpty) buf.writeln('Max Rate (INPUT): $rate');
        if (out.isNotEmpty) buf.writeln('Max Output (INTGRT): $out');
        if (span.isNotEmpty) buf.writeln('SPAN: $span');
        if (pg.isNotEmpty) buf.writeln('P_GAIN: $pg');
        if (ig.isNotEmpty) buf.writeln('I_GAIN: $ig');
        buf.writeln('');
      }

      if (!any) {
        buf.writeln('No PID calibration values have been entered yet.');
      }

      return buf.toString().trimRight();
    } catch (_) {
      buf.writeln('Failed to parse PID calibration data.');
      return buf.toString().trimRight();
    }
  }

  // --- end snapshot builders ---

  Future<void> _openConfigDirect() async {
    final result = await Navigator.of(context).push<List<ChemCfg>>(
      MaterialPageRoute(builder: (_) => ConfigScreen(initialConfig: _config)),
    );
    if (result != null) {
      final pr = await SharedPreferences.getInstance();
      final payload = result.map((c) => c.toJson()).toList();
      await pr.setString(Prefs.configJson, convert.jsonEncode(payload));

      _config = result;
      for (final c in _config) {
        c.normalize();
      }

      await _syncLiveMapWithConfig();

      if (_tabsInitialized) {
        _tabs.dispose();
        _tabsInitialized = false;
      }
      if (_config.isNotEmpty) {
        _rebuildTabs();
      }
      await _restoreAllIO();

      // Ensure logs survive config changes from empty-state flow
      await _loadLogs();

      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasChem = _config.isNotEmpty;
    final tabs = hasChem
        ? _config.map((c) => Tab(text: c.name)).toList()
        : const <Tab>[];

    return Scaffold(
      body: SafeArea(
        child: hasChem
            ? Column(
                children: [
                  _buildHeader(), // with Logs + Settings
                  const SizedBox(height: 8),
                  TabBar(controller: _tabs, tabs: tabs),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TabBarView(
                      controller: _tabs,
                      children: _config.map((chem) => _chemTab(chem)).toList(),
                    ),
                  ),
                ],
              )
            : _emptyState(),
      ),
      bottomNavigationBar: (!hasChem || _settingsOpen) ? null : _stickyFooter(),
    );
  }

  Widget _emptyState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  'Chemvan Calculator',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'No chemicals are configured yet.\n\n'
                  'Tap the button below to open the Configuration page. '
                  'Add one or more chemicals (e.g., Biocide, Scale, FR, Surfactant), choose the number of totes (0–4) and assign pump numbers (1–8). '
                  'You can enable live-load per tote later in Settings.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _openConfigDirect,
                  icon: const Icon(Icons.settings_suggest_outlined),
                  label: const Text('Open Configuration'),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _openSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Open Settings'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final compact = w < 680;
          final logoHeight = compact ? 40.0 : 64.0;

          final titleStyle = Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold);

          const fieldWidth = 240.0; // equal widths

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Chemvan Calculator', style: titleStyle),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _labeled(
                          'Well',
                          wellController,
                          width: fieldWidth,
                          keyboardType: TextInputType.text,
                        ),
                        _labeled('Stage', stageController, width: fieldWidth),
                      ],
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Image.asset(
                  'assets/hardy_logo.png',
                  height: logoHeight,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),

              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: _openLogs,
                    icon: const Icon(Icons.note_alt_outlined),
                    tooltip: 'Logs',
                  ),
                  IconButton(
                    onPressed: _openSettings,
                    icon: const Icon(Icons.settings),
                    tooltip: 'Settings',
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openLogs() async {
    final result = await Navigator.of(context).push<List<LogEntry>>(
      MaterialPageRoute(
        builder: (_) => LogsScreen(
          initialLogs: _logs,

          // ✅ your chemical snapshot: unchanged logic, just wrapped as Future
          onCreateFromSnapshot: () async {
            final body = _buildLogBodySnapshot();
            final id = DateTime.now().microsecondsSinceEpoch.toString();
            final ts = DateTime.now().toIso8601String();
            return LogEntry(id: id, timestamp: ts, body: body);
          },

          // ✅ PPU snapshot uses persisted PPU Advisor state
          onCreatePpuLog: () async {
            final body = await _buildPpuLogBodySnapshot();
            final id = DateTime.now().microsecondsSinceEpoch.toString();
            final ts = DateTime.now().toIso8601String();
            return LogEntry(id: id, timestamp: ts, body: body);
          },

          // ✅ PID snapshot uses persisted PID Tuning state
          onCreatePidLog: () async {
            final body = await _buildPidLogBodySnapshot();
            final id = DateTime.now().microsecondsSinceEpoch.toString();
            final ts = DateTime.now().toIso8601String();
            return LogEntry(id: id, timestamp: ts, body: body);
          },
        ),
      ),
    );

    if (result != null) {
      _logs = result;
      await _saveLogs();
      if (mounted) setState(() {});
    }
  }

  Widget _chemTab(ChemCfg chem) {
    final ctrls = _chemCtrls[chem.name]!;
    final outs = _chemOutputs[chem.name]!;
    final liveMap = _liveMap[chem.name] ?? {};
    final anyLive = liveEnabled && liveMap.values.any((v) => v);

    // legacy insertion flag removed

    return _scrollableTab([
      _card('Inputs', [
        _grid([
          // 1) All START straps
          for (int i = 0; i < chem.toteCount; i++) ...[
            _field(
              '${chem.name} Tote ${i + 1} Start Strap (CM)',
              ctrls.toteStart[i],
            ),
          ],
          // 2) All PRE straps (only for live totes when live is enabled)
          if (anyLive) ...[
            for (int i = 0; i < chem.toteCount; i++)
              if (liveMap['t$i'] == true)
                _field(
                  'Pre-transfer Strap (CM) - ${chem.name} T${i + 1}',
                  ctrls.totePre[i],
                ),
          ],
          // 2b) Computer PRE totals (legacy or per-pump live pumps)
          _buildComputerPreInputs(chem, ctrls, anyLive, liveMap),
          // 3) All END straps
          for (int i = 0; i < chem.toteCount; i++) ...[
            _field(
              '${chem.name} Tote ${i + 1} End Strap (CM)',
              ctrls.toteEnd[i],
            ),
          ],
          // 3b) Computer END totals (legacy or per-pump)
          _buildComputerEndInputs(chem, ctrls, anyLive),
          _buildPPUInputs(chem, ctrls),
        ]),
        if (liveEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    anyLive
                        ? 'Live load for ${chem.name}: Start→Pre (straps) per live tote; Pre→End (Computer Total) split across live totes.'
                        : 'Live load is ON globally. Enable per-tote in Settings to use hybrid math.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
      ]),
      _card('Outputs', [
        _grid([
          for (int i = 0; i < chem.toteCount; i++) ...[
            _ro(
              '${chem.name} T${i + 1} Vol Start (L)',
              outs['t${i}_vol_start'],
            ),
            if (anyLive && (liveMap['t$i'] ?? false))
              _ro(
                'Estimated Transfer - ${chem.name} T${i + 1} (L)',
                outs['t${i}_est_transfer'],
              ),
            _ro('${chem.name} T${i + 1} Vol End (L)', outs['t${i}_vol_end']),
          ],
          _ro(
            '${chem.name} Volume Pumped (Σ totes) (L)',
            outs['sum_volume_pumped'],
          ),
          _buildComputerOutputs(chem, outs),
          _ro('Difference (Σ − Computer Total) (L)', outs['difference']),
        ]),
      ]),
    ]);
  }

  Widget _buildComputerOutputs(ChemCfg chem, Map<String, String> outs) {
    // Detect if per-pump computer totals exist in outs
    final items = <Widget>[];
    final pumpKeys = <String>[];
    for (final p in kPumpNumbers) {
      final key = 'pump_p${p}_computer_total';
      if (outs.containsKey(key)) {
        pumpKeys.add(p);
      }
    }
    if (pumpKeys.isNotEmpty) {
      for (final p in pumpKeys) {
        items.add(
          _ro(
            'Computer Total (${chem.name}) Pump $p (L)',
            outs['pump_p${p}_computer_total'],
          ),
        );
      }
      items.add(
        _ro(
          'Computer Total (${chem.name}) (Σ pumps) (L)',
          outs['computer_total'],
        ),
      );
      return _grid(items);
    }
    // Legacy single total
    return _ro('Computer Total (${chem.name}) (L)', outs['computer_total']);
  }

  // Build computer PRE inputs (placed after Pre-strap section)
  Widget _buildComputerPreInputs(
    ChemCfg chem,
    _ChemCtrls ctrls,
    bool anyLive,
    Map<String, bool> liveMap,
  ) {
    // Determine used pumps
    final usedPumps = <String>{};
    for (int i = 0; i < chem.toteCount; i++) {
      final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
      if (pump.isNotEmpty) usedPumps.add(pump);
    }
    final perPumpMode = usedPumps.isNotEmpty;
    if (!anyLive) {
      // No pre totals when live is OFF
      return const SizedBox.shrink();
    }
    if (!perPumpMode) {
      // Legacy: show chemical-level pre once
      return _field(
        'Computer Total ${chem.name} (pre-transfer) (L)',
        ctrls.computerPre,
      );
    } else {
      // Per-pump: only for pumps that have live totes
      final livePumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
        if (pump.isEmpty) continue;
        if (liveMap['t$i'] == true) livePumps.add(pump);
      }
      if (livePumps.isEmpty) return const SizedBox.shrink();
      final widgets = <Widget>[];
      for (final p in kPumpNumbers) {
        if (livePumps.contains(p)) {
          widgets.add(
            _field(
              'Computer Total ${chem.name} Pump $p (pre) (L)',
              ctrls.pumpComputerPre[p]!,
            ),
          );
        }
      }
      return _grid(widgets);
    }
  }

  // Build computer END inputs (placed after End-strap section)
  Widget _buildComputerEndInputs(ChemCfg chem, _ChemCtrls ctrls, bool anyLive) {
    // Determine used pumps
    final usedPumps = <String>{};
    for (int i = 0; i < chem.toteCount; i++) {
      final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
      if (pump.isNotEmpty) usedPumps.add(pump);
    }
    final perPumpMode = usedPumps.isNotEmpty;
    if (!perPumpMode) {
      // Legacy chemical end
      return _field('Computer Total ${chem.name} (end) (L)', ctrls.computerEnd);
    } else {
      final widgets = <Widget>[];
      // Live ON or OFF: show end fields for all used pumps when OFF, but when ON we still accept end per live pump (others can be omitted)
      for (final p in kPumpNumbers) {
        if (usedPumps.contains(p)) {
          widgets.add(
            _field(
              'Computer Total ${chem.name} Pump $p (end) (L)',
              ctrls.pumpComputerEnd[p]!,
            ),
          );
        }
      }
      if (widgets.isEmpty) return const SizedBox.shrink();
      return _grid(widgets);
    }
  }

  // Build PPU inputs: per-pump when pumps are assigned, else legacy single PPUs
  Widget _buildPPUInputs(ChemCfg chem, _ChemCtrls ctrls) {
    final usedPumps = <String>{};
    for (int i = 0; i < chem.toteCount; i++) {
      final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
      if (pump.isNotEmpty) usedPumps.add(pump);
    }
    if (usedPumps.isEmpty) {
      // Legacy single PPU
      return _labeled('PPUs', ctrls.ppus);
    }
    final widgets = <Widget>[];
    for (final p in kPumpNumbers) {
      if (usedPumps.contains(p)) {
        widgets.add(_labeled('PPUs — Pump $p', ctrls.pumpPPUs[p]!));
      }
    }
    return _grid(widgets);
  }

  Widget _stickyFooter() {
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.12),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
          border: Border(
            top: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Row(
          children: [
            OutlinedButton.icon(
              onPressed: _onClearPressed,
              icon: const Icon(Icons.clear),
              label: const Text('Clear'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _onCalculatePressed,
                icon: const Icon(Icons.calculate),
                label: Text(
                  _tabsInitialized
                      ? 'Calculate ${_config[_tabs.index].name}'
                      : 'Calculate',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onClearPressed() async {
    final chem = _config[_tabs.index].name;
    final ctrls = _chemCtrls[chem]!;
    ctrls.clear();
    _chemOutputs[chem]!.clear();
    final p = await SharedPreferences.getInstance();
    await p.remove(Prefs.inputsKey(chem));
    await p.remove(Prefs.outputsKey(chem));
    if (mounted) setState(() {});
  }

  Future<void> _onCalculatePressed() async {
    final chem = _config[_tabs.index];
    final out = _computeFor(chem);
    _chemOutputs[chem.name] = out;
    final p = await SharedPreferences.getInstance();
    await p.setString(Prefs.outputsKey(chem.name), convert.jsonEncode(out));
    if (mounted) setState(() {});
  }

  Map<String, String> _computeFor(ChemCfg chem) {
    final ctrls = _chemCtrls[chem.name]!;
    final liveMap = _liveMap[chem.name] ?? {};

    // Determine per-pump mode for this chemical
    final usedPumps = <String>{};
    for (int i = 0; i < chem.toteCount; i++) {
      final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
      if (pump.isNotEmpty) usedPumps.add(pump);
    }
    final perPumpMode = usedPumps.isNotEmpty;
    final anyLive = liveEnabled && liveMap.values.any((v) => v);

    // Per-tote volumes from straps
    final volStart = <int, Decimal>{};
    final volEnd = <int, Decimal>{};
    for (int i = 0; i < chem.toteCount; i++) {
      volStart[i] = (ctrls.toteStart[i].text.trim().isEmpty)
          ? Decimal.zero
          : volFromStrap(D(ctrls.toteStart[i].text));

      volEnd[i] = (ctrls.toteEnd[i].text.trim().isEmpty)
          ? Decimal.zero
          : volFromStrap(D(ctrls.toteEnd[i].text));
    }

    final out = <String, String>{};

    // Per-tote start/end outputs
    for (int i = 0; i < chem.toteCount; i++) {
      out['t${i}_vol_start'] = fmt2(volStart[i]!);
      out['t${i}_vol_end'] = fmt2(volEnd[i]!);
    }

    // ---- Computer totals & hybrid math ----
    Decimal sumPumped = Decimal.zero;
    Decimal cumulativeComputerTotal = Decimal.zero;

    if (!perPumpMode) {
      // Legacy behavior (no pumps assigned)
      final compPre = anyLive ? D(ctrls.computerPre.text) : Decimal.zero;
      final compEnd = D(ctrls.computerEnd.text);
      final compAfter = anyLive ? asDec(compEnd - compPre) : Decimal.zero;
      final compDelta = compAfter > Decimal.zero ? compAfter : Decimal.zero;

      // Live tote indices (all totes considered within chem)
      final liveIndices = <int>[];
      if (anyLive) {
        for (int i = 0; i < chem.toteCount; i++) {
          if (liveMap['t$i'] == true) liveIndices.add(i);
        }
      }

      final inc = <int, Decimal>{};
      Decimal sumInc = Decimal.zero;
      if (anyLive && liveIndices.isNotEmpty) {
        for (final i in liveIndices) {
          final vPre = volFromStrap(D(ctrls.totePre[i].text));
          final gain = asDec(volEnd[i]! - vPre);
          final posGain = gain > Decimal.zero ? gain : Decimal.zero;
          inc[i] = posGain;
          sumInc += posGain;
        }
      }

      final Map<int, Decimal> est = {};
      if (anyLive && liveIndices.isNotEmpty) {
        if (sumInc > Decimal.zero) {
          for (final i in liveIndices) {
            est[i] = asDec(compDelta * asDec(inc[i]! / sumInc));
          }
        } else {
          final share = liveIndices.isNotEmpty
              ? asDec(compDelta / Decimal.fromInt(liveIndices.length))
              : Decimal.zero;
          for (final i in liveIndices) {
            est[i] = share;
          }
        }
      }

      for (int i = 0; i < chem.toteCount; i++) {
        final isLive = anyLive && liveIndices.contains(i);
        if (isLive) {
          final vPre = volFromStrap(D(ctrls.totePre[i].text));
          final before = asDec(volStart[i]! - vPre);
          final beforePos = before > Decimal.zero ? before : Decimal.zero;
          final add = est[i] ?? Decimal.zero;
          sumPumped += beforePos + add;

          // Estimated transfer display: computer share + tote volume change (Vend - Vpre)
          final deltaVol = asDec(volEnd[i]! - vPre);
          final estTransfer = asDec(add + deltaVol);
          out['t${i}_est_transfer'] = fmt2(estTransfer);
        } else {
          final pumped = asDec(volStart[i]! - volEnd[i]!);
          sumPumped += (pumped > Decimal.zero ? pumped : Decimal.zero);
        }
      }

      cumulativeComputerTotal = compEnd;
    } else {
      // Per-pump behavior
      // Group totes by assigned pump
      final Map<String, List<int>> pumpToTotes = {};
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
        if (pump.isEmpty) continue;
        pumpToTotes.putIfAbsent(pump, () => <int>[]).add(i);
      }

      // For each pump, compute live math within that group only
      for (final pump in pumpToTotes.keys) {
        final totes = pumpToTotes[pump]!;
        final compEndP = D(ctrls.pumpComputerEnd[pump]!.text);
        Decimal compDeltaP = Decimal.zero;
        if (anyLive) {
          final compPreP = D(ctrls.pumpComputerPre[pump]!.text);
          final after = asDec(compEndP - compPreP);
          compDeltaP = after > Decimal.zero ? after : Decimal.zero;
        }

        // Live indices within this pump
        final liveIndicesP = <int>[];
        if (anyLive) {
          for (final i in totes) {
            if (liveMap['t$i'] == true) liveIndicesP.add(i);
          }
        }

        final incP = <int, Decimal>{};
        Decimal sumIncP = Decimal.zero;
        if (anyLive && liveIndicesP.isNotEmpty) {
          for (final i in liveIndicesP) {
            final vPre = volFromStrap(D(ctrls.totePre[i].text));
            final gain = asDec(volEnd[i]! - vPre);
            final posGain = gain > Decimal.zero ? gain : Decimal.zero;
            incP[i] = posGain;
            sumIncP += posGain;
          }
        }

        final Map<int, Decimal> estP = {};
        if (anyLive && liveIndicesP.isNotEmpty) {
          if (sumIncP > Decimal.zero) {
            for (final i in liveIndicesP) {
              estP[i] = asDec(compDeltaP * asDec(incP[i]! / sumIncP));
            }
          } else {
            final share = liveIndicesP.isNotEmpty
                ? asDec(compDeltaP / Decimal.fromInt(liveIndicesP.length))
                : Decimal.zero;
            for (final i in liveIndicesP) {
              estP[i] = share;
            }
          }
        }

        for (final i in totes) {
          final isLive = anyLive && liveIndicesP.contains(i);
          if (isLive) {
            final vPre = volFromStrap(D(ctrls.totePre[i].text));
            final before = asDec(volStart[i]! - vPre);
            final beforePos = before > Decimal.zero ? before : Decimal.zero;
            final add = estP[i] ?? Decimal.zero;
            sumPumped += beforePos + add;

            final deltaVol = asDec(volEnd[i]! - vPre);
            final estTransfer = asDec(add + deltaVol);
            out['t${i}_est_transfer'] = fmt2(estTransfer);
          } else {
            final pumped = asDec(volStart[i]! - volEnd[i]!);
            sumPumped += (pumped > Decimal.zero ? pumped : Decimal.zero);
          }
        }

        // Track per-pump computer total (end)
        out['pump_p${pump}_computer_total'] = fmt2(compEndP);
        cumulativeComputerTotal += compEndP;
      }

      // Unassigned totes (if any) contribute via strap-only math
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
        if (pump.isNotEmpty) continue; // already handled
        final pumped = asDec(volStart[i]! - volEnd[i]!);
        sumPumped += (pumped > Decimal.zero ? pumped : Decimal.zero);
      }
    }

    final computerTotal = cumulativeComputerTotal;
    final difference = sumPumped - computerTotal;

    out.addAll({
      'sum_volume_pumped': fmt2(sumPumped),
      'computer_total': fmt2(computerTotal),
      'difference': fmt2(difference),
    });

    return out;
  }

  Future<void> _openSettings() async {
    setState(() => _settingsOpen = true);
    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _SettingsSheet(
        darkMode: widget.darkMode,
        onSetDarkMode: widget.onSetDarkMode,
        liveEnabled: liveEnabled,
        liveMap: _liveMap.map((k, v) => MapEntry(k, Map<String, bool>.from(v))),
        config: _config.map((c) => ChemCfg.fromJson(c.toJson())).toList(),
        onOpenConfiguration: () async {
          final result = await Navigator.of(ctx).push<List<ChemCfg>>(
            MaterialPageRoute(
              builder: (_) => ConfigScreen(initialConfig: _config),
            ),
          );
          if (result != null) {
            final pr = await SharedPreferences.getInstance();
            final payload = result.map((c) => c.toJson()).toList();
            await pr.setString(Prefs.configJson, convert.jsonEncode(payload));

            _config = result;
            for (final c in _config) {
              c.normalize();
            }
            await _syncLiveMapWithConfig();

            if (_config.isNotEmpty) {
              if (_tabsInitialized) {
                _tabs.dispose();
                _tabsInitialized = false;
              }
              _rebuildTabs();
            }
            await _restoreAllIO();

            await _loadLogs();

            if (mounted) setState(() {});

            final copiedConfig = _config
                .map((c) => ChemCfg.fromJson(c.toJson()))
                .toList();
            final copiedLiveMap = _liveMap.map(
              (k, v) => MapEntry(k, Map<String, bool>.from(v)),
            );
            return _SettingsReturn(copiedConfig, copiedLiveMap);
          }
          return null;
        },
        onAutoSaveLive: (newLiveEnabled, newLiveMap) async {
          final pr = await SharedPreferences.getInstance();
          liveEnabled = newLiveEnabled;
          _liveMap
            ..clear()
            ..addAll(
              newLiveMap.map((k, v) => MapEntry(k, Map<String, bool>.from(v))),
            );
          await pr.setBool(Prefs.liveEnabled, liveEnabled);
          for (final e in _liveMap.entries) {
            await pr.setString(
              Prefs.liveMapKey(e.key),
              convert.jsonEncode(e.value),
            );
          }
          if (mounted) setState(() {});
        },
      ),
    );
    if (mounted) setState(() => _settingsOpen = false);
  }

  Widget _scrollableTab(List<Widget> sections) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final footerSpace = _settingsOpen ? 0.0 : 80.0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(10, 10, 10, footerSpace + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children:
            sections.expand((w) => [w, const SizedBox(height: 10)]).toList()
              ..removeLast(),
      ),
    );
  }

  Widget _card(String title, List<Widget> children) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildComputerInputs(
    ChemCfg chem,
    _ChemCtrls ctrls,
    bool anyLive,
    Map<String, bool> liveMap,
  ) {
    // Collect assigned pumps for this chemical
    final usedPumps = <String>{};
    for (int i = 0; i < chem.toteCount; i++) {
      final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
      if (pump.isNotEmpty) usedPumps.add(pump);
    }
    if (usedPumps.isEmpty) {
      // Legacy single-computer fields
      return _field('Computer Total ${chem.name} (end) (L)', ctrls.computerEnd);
    }

    // When live load is active, show pre/end ONLY for pumps that have at least one live tote
    final livePumps = <String>{};
    if (anyLive) {
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = (i < chem.totes.length) ? chem.totes[i].pump : '';
        if (pump.isEmpty) continue;
        if (liveMap['t$i'] == true) livePumps.add(pump);
      }
    }

    final widgets = <Widget>[];
    if (anyLive) {
      final sortedLive = kPumpNumbers
          .where((p) => livePumps.contains(p))
          .toList();
      for (final p in sortedLive) {
        widgets.add(
          _field(
            'Computer Total ${chem.name} Pump $p (pre) (L)',
            ctrls.pumpComputerPre[p]!,
          ),
        );
        widgets.add(
          _field(
            'Computer Total ${chem.name} Pump $p (end) (L)',
            ctrls.pumpComputerEnd[p]!,
          ),
        );
      }
      if (widgets.isEmpty) {
        // No pumps have live totes selected — show nothing here.
        return const SizedBox.shrink();
      }
      return _grid(widgets);
    } else {
      // Live load is OFF: show per-pump END fields for visibility
      final sorted = kPumpNumbers.where((p) => usedPumps.contains(p)).toList();
      for (final p in sorted) {
        widgets.add(
          _field(
            'Computer Total ${chem.name} Pump $p (end) (L)',
            ctrls.pumpComputerEnd[p]!,
          ),
        );
      }
      return _grid(widgets);
    }
  }

  bool _perPumpMode(ChemCfg chem) {
    for (int i = 0; i < chem.toteCount; i++) {
      if (i < chem.totes.length && (chem.totes[i].pump.isNotEmpty)) return true;
    }
    return false;
  }

  Widget _grid(List<Widget> children) {
    return LayoutBuilder(
      builder: (context, cons) {
        final isWide = cons.maxWidth > 520;
        return Wrap(
          spacing: 8,
          runSpacing: 6,
          children: children
              .map(
                (w) => SizedBox(
                  width: isWide ? (cons.maxWidth - 8) / 2 : cons.maxWidth,
                  child: w,
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _labeled(
    String label,
    TextEditingController c, {
    double? width,
    TextInputType? keyboardType,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: c,
        decoration: InputDecoration(labelText: label),
        keyboardType:
            keyboardType ??
            const TextInputType.numberWithOptions(decimal: true),
        textCapitalization: keyboardType == TextInputType.text
            ? TextCapitalization.words
            : TextCapitalization.none,
      ),
    );
  }

  Widget _field(String label, TextEditingController c) {
    return TextField(
      controller: c,
      decoration: InputDecoration(labelText: label),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  Widget _ro(String label, String? value) {
    return TextField(
      controller: TextEditingController(text: value ?? ''),
      readOnly: true,
      enableInteractiveSelection: true,
      decoration: const InputDecoration().copyWith(labelText: label),
    );
  }
}

// ---------- Simple return payload for settings sheet ----------
class _SettingsReturn {
  final List<ChemCfg> config;
  final Map<String, Map<String, bool>> liveMap;
  _SettingsReturn(this.config, this.liveMap);
}

// ---------------- Per-chemical Controllers ----------------
class _ChemCtrls {
  List<TextEditingController> toteStart = [];
  List<TextEditingController> toteEnd = [];
  List<TextEditingController> totePre = [];
  final computerPre =
      TextEditingController(); // (L) pre-transfer (chemical-level)
  final computerEnd = TextEditingController(); // (L) end (chemical-level)
  // Per-pump computer totals (pre/end) keyed by pump '1'..'8'
  final Map<String, TextEditingController> pumpComputerPre = {
    for (var p in kPumpNumbers) p: TextEditingController(),
  };
  final Map<String, TextEditingController> pumpComputerEnd = {
    for (var p in kPumpNumbers) p: TextEditingController(),
  };
  // Per-pump PPUs
  final Map<String, TextEditingController> pumpPPUs = {
    for (var p in kPumpNumbers) p: TextEditingController(),
  };
  final ppus = TextEditingController();

  _ChemCtrls(int toteCount) {
    resize(toteCount);
  }

  void resize(int n) {
    void _syncList(List<TextEditingController> list) {
      if (list.length < n) {
        list.addAll(
          List.generate(n - list.length, (_) => TextEditingController()),
        );
      } else if (list.length > n) {
        final removed = list.sublist(n);
        for (final c in removed) c.dispose();
        list.removeRange(n, list.length);
      }
    }

    _syncList(toteStart);
    _syncList(toteEnd);
    _syncList(totePre);
  }

  Map<String, TextEditingController> toMap() {
    final m = <String, TextEditingController>{};
    for (int i = 0; i < toteStart.length; i++) {
      m['t${i}_start'] = toteStart[i];
      m['t${i}_end'] = toteEnd[i];
      m['t${i}_pre'] = totePre[i];
    }
    m['computer_pre'] = computerPre;
    m['computer_end'] = computerEnd;
    // per-pump inputs
    for (final p in kPumpNumbers) {
      m['pump_${p}_computer_pre'] = pumpComputerPre[p]!;
      m['pump_${p}_computer_end'] = pumpComputerEnd[p]!;
      m['pump_${p}_ppus'] = pumpPPUs[p]!;
    }
    m['ppus'] = ppus;
    return m;
  }

  void listen(VoidCallback onAnyChange) {
    for (final c in toMap().values) {
      c.addListener(onAnyChange);
    }
  }

  void clear() {
    for (final e in toMap().entries) {
      e.value.clear();
    }
  }

  void dispose() {
    for (final e in toMap().entries) {
      e.value.dispose();
    }
  }
}

// ---------------- Settings Sheet ----------------
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({
    required this.darkMode,
    required this.onSetDarkMode,
    required this.liveEnabled,
    required this.liveMap,
    required this.config,
    required this.onOpenConfiguration,
    required this.onAutoSaveLive,
  });

  final bool darkMode;
  final ValueChanged<bool> onSetDarkMode;

  final bool liveEnabled;
  final Map<String, Map<String, bool>> liveMap;

  final List<ChemCfg> config;

  final Future<_SettingsReturn?> Function() onOpenConfiguration;

  final Future<void> Function(
    bool liveEnabled,
    Map<String, Map<String, bool>> newLiveMap,
  )
  onAutoSaveLive;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late bool _liveEnabled;
  late Map<String, Map<String, bool>> _liveMap;
  late List<ChemCfg> _configLocal;

  @override
  void initState() {
    super.initState();
    _liveEnabled = widget.liveEnabled;
    _liveMap = widget.liveMap.map(
      (k, v) => MapEntry(k, Map<String, bool>.from(v)),
    );
    _configLocal = widget.config
        .map((c) => ChemCfg.fromJson(c.toJson()))
        .toList();
    _ensureShapeMatches();
  }

  void _ensureShapeMatches() {
    for (final c in _configLocal) {
      _liveMap.putIfAbsent(c.name, () => {});
      for (int i = 0; i < c.toteCount; i++) {
        _liveMap[c.name]!.putIfAbsent('t$i', () => false);
      }
      final keys = List<String>.from(_liveMap[c.name]!.keys);
      for (final k in keys) {
        final idx = int.tryParse(k.replaceFirst('t', '')) ?? 0;
        if (idx >= c.toteCount) _liveMap[c.name]!.remove(k);
      }
    }
  }

  Future<void> _persistLive() async {
    await widget.onAutoSaveLive(_liveEnabled, _liveMap);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Settings',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    title: const Text('Dark Mode'),
                    subtitle: const Text(
                      'Use a darker theme throughout the app',
                    ),
                    value: widget.darkMode,
                    onChanged: widget.onSetDarkMode,
                    secondary: const Icon(Icons.brightness_6),
                  ),
                  const Divider(height: 0),

                  ListTile(
                    leading: const Icon(Icons.settings_suggest_outlined),
                    title: const Text('Open Configuration'),
                    subtitle: const Text(
                      'Manage chemicals, totes, labels, and pump numbers (1–8)',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final ret = await widget.onOpenConfiguration();
                      if (ret != null) {
                        setState(() {
                          _configLocal = ret.config
                              .map((c) => ChemCfg.fromJson(c.toJson()))
                              .toList();
                          _liveMap
                            ..clear()
                            ..addAll(
                              ret.liveMap.map(
                                (k, v) =>
                                    MapEntry(k, Map<String, bool>.from(v)),
                              ),
                            );
                          _ensureShapeMatches();
                        });
                      }
                    },
                  ),
                  const Divider(height: 0),

                  // PID Tuning entry
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: const Text('PID Tuning'),
                    subtitle: const Text('Calibrate pump PID parameters'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => PidTuningScreen()),
                      );
                    },
                  ),
                  // keep a divider before the next section
                  const Divider(height: 0),

                  // ...existing tiles like Live Load, PID Tuning, Configuration...
                  ListTile(
                    leading: const Icon(Icons.calculate_outlined),
                    title: const Text('PPU Advisor'),
                    subtitle: const Text(
                      'Set up per-pump calibration guidance',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(
                        context,
                      ).pop(); // close the settings sheet first, same as others
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const PpuAdvisorScreen(),
                        ),
                      );
                    },
                  ),

                  SwitchListTile.adaptive(
                    title: const Text('Live load (global)'),
                    subtitle: const Text(
                      'Enable Live Loading, which helps you calculate totals if you are transferring while pumping',
                    ),
                    value: _liveEnabled,
                    onChanged: (v) async {
                      setState(() => _liveEnabled = v);
                      await _persistLive();
                    },
                    secondary: const Icon(Icons.bolt),
                  ),
                  if (_liveEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ..._configLocal.map((chem) {
                            final m = _liveMap[chem.name] ?? {};
                            if (chem.toteCount == 0) {
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${chem.name} — no totes configured',
                                ),
                              );
                            }
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    chem.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 12,
                                    children: List<Widget>.generate(
                                      chem.toteCount,
                                      (i) {
                                        final key = 't$i';
                                        return FilterChip(
                                          label: Text('Tote ${i + 1}'),
                                          selected: m[key] == true,
                                          onSelected: (sel) async {
                                            setState(
                                              () => _liveMap[chem.name]![key] =
                                                  sel,
                                            );
                                            await _persistLive();
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'About',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const SelectableText(
                      'A full work tote contains 1227L of chemical. Measuring from the top rail downwards, '
                      'each centimeter represents 10.66L less chemical (1227 − 10.66 × StrapCM).\n\n'
                      'This app assists with standardized calculations but is not a substitute for operator judgment.',
                    ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.public),
                      title: const Text('Website: hardycomputing.ca'),
                      onTap: () async => launchUrl(
                        Uri.parse('https://hardycomputing.ca'),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.email),
                      title: const Text('Email: nick@hardycomputing.ca'),
                      onTap: () async => launchUrl(
                        Uri(scheme: 'mailto', path: 'nick@hardycomputing.ca'),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.check),
                        label: const Text('Done'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // === Local helpers for Settings sheet (fix for _field/_ro not found) ===
  Widget _field(String label, TextEditingController c) {
    return TextField(
      controller: c,
      decoration: InputDecoration(labelText: label),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  Widget _ro(String label, String? value) {
    return TextField(
      controller: TextEditingController(text: value ?? ''),
      readOnly: true,
      enableInteractiveSelection: true,
      decoration: const InputDecoration().copyWith(labelText: label),
    );
  }
  // === end local helpers ===

  // ---------------- Helper: does this chemical have any pump assigned? ----------------
  bool _chemHasAnyPumpAssigned(ChemCfg chem) {
    try {
      for (int i = 0; i < chem.toteCount; i++) {
        final pump = chem.totes[i].pump;
        if (pump != null && pump.toString().trim().isNotEmpty) return true;
      }
    } catch (_) {}
    return false; // typo will be corrected below
  }

  // ---------------- UI builders for Computer Totals (pre/end) & PPUs ----------------
  List<Widget> _buildComputerPreInputs(
    ChemCfg chem,
    _ChemCtrls ctrls,
    bool anyLive,
    Map<String, bool> liveMap,
  ) {
    final hasPump = _chemHasAnyPumpAssigned(chem);
    if (!anyLive) return const <Widget>[];
    if (hasPump) {
      // Show pre-transfer only for pumps that have at least one live tote selected
      final pumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        if ((liveMap['t$i'] ?? false)) {
          final p = chem.totes[i].pump.toString();
          if (p.isNotEmpty) pumps.add(p);
        }
      }
      if (pumps.isEmpty) return const <Widget>[];
      final list = <Widget>[];
      final sorted = pumps.toList()..sort();
      for (final p in sorted) {
        final c = ctrls.pumpComputerPre[p]!;
        list.add(_field('Computer Total ${chem.name} Pump $p (pre) (L)', c));
      }
      return list;
    } else {
      return <Widget>[
        _field(
          'Computer Total ${chem.name} (pre-transfer) (L)',
          ctrls.computerPre,
        ),
      ];
    }
  }

  List<Widget> _buildComputerEndInputs(
    ChemCfg chem,
    _ChemCtrls ctrls,
    bool anyLive,
  ) {
    final hasPump = _chemHasAnyPumpAssigned(chem);
    if (hasPump) {
      final pumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        final p = chem.totes[i].pump.toString();
        if (p.isNotEmpty) pumps.add(p);
      }
      final list = <Widget>[];
      final sorted = pumps.toList()..sort();
      for (final p in sorted) {
        final c = ctrls.pumpComputerEnd[p]!;
        list.add(_field('Computer Total ${chem.name} Pump $p (end) (L)', c));
      }
      return list;
    } else {
      return <Widget>[
        _field('Computer Total ${chem.name} (end) (L)', ctrls.computerEnd),
      ];
    }
  }

  List<Widget> _buildPPUInputs(ChemCfg chem, _ChemCtrls ctrls) {
    final hasPump = _chemHasAnyPumpAssigned(chem);
    if (hasPump) {
      final pumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        final p = chem.totes[i].pump.toString();
        if (p.isNotEmpty) pumps.add(p);
      }
      final list = <Widget>[];
      final sorted = pumps.toList()..sort();
      for (final p in sorted) {
        final c = ctrls.pumpPPUs[p]!;
        list.add(_field('PPUs Pump $p', c));
      }
      return list;
    } else {
      return <Widget>[_field('PPUs', ctrls.ppus)];
    }
  }

  List<Widget> _buildComputerOutputs(ChemCfg chem, Map<String, String> outs) {
    final widgets = <Widget>[];
    final hasPump = _chemHasAnyPumpAssigned(chem);
    if (hasPump) {
      final pumps = <String>{};
      for (int i = 0; i < chem.toteCount; i++) {
        final p = chem.totes[i].pump.toString();
        if (p.isNotEmpty) pumps.add(p);
      }
      final sorted = pumps.toList()..sort();
      for (final p in sorted) {
        final key = 'computer_total_pump_$p';
        if (outs[key] != null) {
          widgets.add(
            _ro('Computer Total ${chem.name} Pump $p (L)', outs[key]),
          );
        }
      }
      if (outs['computer_total_all_pumps'] != null) {
        widgets.add(
          _ro('Computer Total (Σ pumps) (L)', outs['computer_total_all_pumps']),
        );
      }
    } else {
      if (outs['computer_total'] != null) {
        widgets.add(
          _ro('Computer Total (${chem.name}) (L)', outs['computer_total']),
        );
      }
    }
    return widgets;
  }
}
