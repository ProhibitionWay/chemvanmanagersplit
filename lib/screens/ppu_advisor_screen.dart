import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../math_helpers.dart'; // D(...), fmt2(...)
import '../models.dart';       // Prefs.ppuAdvisorJson

class PpuAdvisorScreen extends StatefulWidget {
  const PpuAdvisorScreen({super.key});

  @override
  State<PpuAdvisorScreen> createState() => _PpuAdvisorScreenState();
}

class _PpuAdvisorScreenState extends State<PpuAdvisorScreen> {
  // ---- Controllers for the visible (current pump) form ----
  final _ppuCtr  = TextEditingController(text: '');
  final _volCtr  = TextEditingController(text: '');
  final _rateCtr = TextEditingController(text: '');
  final _timeCtr = TextEditingController(text: ''); // measured seconds (pail test)

  String? _resultText; // suggestion block (for current pump)
  String? _warnText;   // out-of-range warning banner (for current pump)

  // ---- New: pump selection ----
  // null or '' means "None" (no pump selected)
  String? _selectedPump; // '1'..'8' when selected

  // ---- Per-pump persisted state in-memory model ----
  // pumps['1'] = { 'ppu': '...', 'volL': '...', 'rateLpm': '...', 'tMeasSec': '...', 'resultText': '...', 'warnText': '...' }
  final Map<String, Map<String, String>> _pumps = <String, Map<String, String>>{};

  @override
  void initState() {
    super.initState();
    _loadPersisted();
  }

  @override
  void dispose() {
    _ppuCtr.dispose();
    _volCtr.dispose();
    _rateCtr.dispose();
    _timeCtr.dispose();
    super.dispose();
  }

  // ---------- Persistence ----------
  Future<void> _loadPersisted() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(Prefs.ppuAdvisorJson);
    if (raw == null || raw.isEmpty) {
      setState(() {
        _selectedPump = null; // "None"
      });
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        // New schema (per-pump map)
        final pumps = decoded['pumps'];
        final sel = decoded['selectedPump'];
        if (pumps is Map) {
          // normalize to Map<String, Map<String,String>>
          pumps.forEach((k, v) {
            if (v is Map) {
              _pumps[k.toString()] = v.map((kk, vv) => MapEntry(kk.toString(), vv?.toString() ?? ''));
            }
          });
        }
        // start with "None" by default unless you want to restore last selection:
        // Requirement says default should say "None", so we ignore any persisted selectedPump here.
        _selectedPump = null;
      } else {
        // Back-compat: old flat payload (ignore; user will populate per pump going forward)
        _selectedPump = null;
      }
    } catch (_) {
      _selectedPump = null;
    }

    // With "None" selected initially, keep UI hidden.
    setState(() {
      _applySelectionToControllers(); // no-op when _selectedPump is null
    });
  }

  Future<void> _savePersisted() async {
    final sp = await SharedPreferences.getInstance();
    // If a pump is selected, sync current controllers into that pump's map before saving
    _commitControllersToCurrentPump();

    final payload = <String, dynamic>{
      'selectedPump': _selectedPump, // persisted but we will still default to None on load per requirement
      'pumps': _pumps,
    };
    await sp.setString(Prefs.ppuAdvisorJson, jsonEncode(payload));
  }
  // ----------------------------------

  // ---- Helpers to sync UI <-> per-pump maps ----

  Map<String, String> _pumpMapFor(String pump) {
    return _pumps[pump] ??= {
      'ppu': '',
      'volL': '',
      'rateLpm': '',
      'tMeasSec': '',
      'resultText': '',
      'warnText': '',
    };
  }

  void _applySelectionToControllers() {
    if (_selectedPump == null || _selectedPump!.isEmpty) {
      // None selected: clear visible controllers & messages but do not clear stored values
      _ppuCtr.text = '';
      _volCtr.text = '';
      _rateCtr.text = '';
      _timeCtr.text = '';
      _resultText = null;
      _warnText = null;
      return;
    }
    final m = _pumpMapFor(_selectedPump!);
    _ppuCtr.text  = m['ppu'] ?? '';
    _volCtr.text  = m['volL'] ?? '';
    _rateCtr.text = m['rateLpm'] ?? '';
    _timeCtr.text = m['tMeasSec'] ?? '';
    _resultText   = (m['resultText']?.isEmpty ?? true) ? null : m['resultText'];
    _warnText     = (m['warnText']?.isEmpty ?? true) ? null : m['warnText'];
  }

  void _commitControllersToCurrentPump() {
    if (_selectedPump == null || _selectedPump!.isEmpty) return; // None: nothing to commit
    final m = _pumpMapFor(_selectedPump!);
    m['ppu']      = _ppuCtr.text;
    m['volL']     = _volCtr.text;
    m['rateLpm']  = _rateCtr.text;
    m['tMeasSec'] = _timeCtr.text;
    m['resultText'] = _resultText ?? '';
    m['warnText']   = _warnText ?? '';
  }

  // Decimal-safe division (avoid Rational -> Decimal type issues).
  Decimal _decDiv(Decimal a, Decimal b) {
    final da = double.parse(a.toString());
    final db = double.parse(b.toString());
    final res = da / db;
    return Decimal.parse(res.toStringAsFixed(6));
  }

  // ---- Actions ----

  Future<void> _onPumpChanged(String? newValue) async {
    // First, commit current visible fields to the currently selected pump
    _commitControllersToCurrentPump();

    setState(() {
      _selectedPump = (newValue == null || newValue == 'None') ? null : newValue;
      _applySelectionToControllers();
    });

    await _savePersisted();
  }

  void _clear() async {
    if (_selectedPump == null) return;
    setState(() {
      _ppuCtr.clear();
      _volCtr.clear();
      _rateCtr.clear();
      _timeCtr.clear();
      _resultText = null;
      _warnText = null;
    });
    await _savePersisted();
  }

  void _calculate() async {
    if (_selectedPump == null) return;

    final Decimal ppu      = D(_ppuCtr.text);   // current setting
    final Decimal volL     = D(_volCtr.text);   // test volume (L)
    final Decimal rateLpm  = D(_rateCtr.text);  // set rate (L/min)
    final Decimal tMeasSec = D(_timeCtr.text);  // measured time (s)

    if (rateLpm == Decimal.zero || volL == Decimal.zero || tMeasSec == Decimal.zero) {
      setState(() {
        _resultText = 'Please enter non-zero Volume (L), Rate (L/min), and Measured Time (s).';
        _warnText = null;
      });
      await _savePersisted();
      return;
    }

    // Expected time at baseline 6000 PPU: T = 60 * V / R (seconds)
    final Decimal sixty = Decimal.fromInt(60);
    final Decimal tExpected = _decDiv(sixty * volL, rateLpm);

    // Ops rule: +100 PPU => +1 second (same job).
    // Suggested PPU = 6000 + 100 * (t_measured − t_expected)
    final Decimal dSec = tMeasSec - tExpected;
    final Decimal suggested = Decimal.fromInt(6000) + dSec * Decimal.fromInt(100);

    final Decimal dPpu = suggested - ppu;
    final String deltaStr =
        dPpu == Decimal.zero ? '±0' : '${dPpu > Decimal.zero ? '+' : ''}${fmt2(dPpu)}';

    String dir;
    if (dPpu > Decimal.zero) {
      dir = 'Increase PPU (decreases pump speed)';
    } else if (dPpu < Decimal.zero) {
      dir = 'Decrease PPU (increases pump speed)';
    } else {
      dir = 'No PPU change needed';
    }

    // Advisory band (5400–6600) from your latest version
    String? warn;
    if (suggested < Decimal.fromInt(5400) || suggested > Decimal.fromInt(6600)) {
      warn =
          'Micromotion or pump issue indicated. Please clean your micromotion. If this issue persists, pump replacement is recommended.';
    }

    setState(() {
      _resultText =
          'Suggested PPU: ${fmt2(suggested)}  ($deltaStr)\n'
          'Expected time @6000: ${fmt2(tExpected)} s   |   Measured: ${fmt2(tMeasSec)} s\n'
          '$dir';
      _warnText = warn;
    });

    await _savePersisted();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _savePersisted();
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () async {
              await _savePersisted();
              if (mounted) Navigator.of(context).maybePop();
            },
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          title: const Text('PPU Advisor'),
          centerTitle: false,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Pail Test',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            // --- Pump selector (None, 1-8) ---
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: DropdownButtonFormField<String>(
                  value: _selectedPump ?? 'None',
                  decoration: const InputDecoration(
                    labelText: 'Pump',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: <String>['None', '1', '2', '3', '4', '5', '6', '7', '8']
                      .map((v) => DropdownMenuItem<String>(
                            value: v,
                            child: Text(v == 'None' ? 'None' : 'Pump $v'),
                          ))
                      .toList(),
                  onChanged: _onPumpChanged,
                ),
              ),
            ),
            const SizedBox(height: 8),

            // --- Inputs + Buttons + Output: only show when a pump is selected ---
            if (_selectedPump != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _NumField(
                        controller: _ppuCtr,
                        label: 'Current PPU',
                        hint: 'e.g. 6000',
                        onChanged: (_) => _savePersisted(),
                      ),
                      const SizedBox(height: 12),
                      _NumField(
                        controller: _volCtr,
                        label: 'Test Volume (L)',
                        hint: 'e.g. 10',
                        onChanged: (_) => _savePersisted(),
                      ),
                      const SizedBox(height: 12),
                      _NumField(
                        controller: _rateCtr,
                        label: 'Set Rate (L/min)',
                        hint: 'e.g. 10',
                        onChanged: (_) => _savePersisted(),
                      ),
                      const SizedBox(height: 12),
                      _NumField(
                        controller: _timeCtr,
                        label: 'Measured Time (s)',
                        hint: 'e.g. 61',
                        onChanged: (_) => _savePersisted(),
                      ),

                      const SizedBox(height: 12),
                      // Buttons row (match PID style)
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _clear,
                            icon: const Icon(Icons.clear),
                            label: const Text('Clear'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _calculate,
                              icon: const Icon(Icons.calculate),
                              label: const Text('Calculate'),
                            ),
                          ),
                        ],
                      ),

                      if (_resultText != null) ...[
                        const SizedBox(height: 16),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(_resultText!, style: const TextStyle(fontSize: 14)),
                        ),
                      ],
                      if (_warnText != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.warning_amber_outlined),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _warnText!,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NumField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final ValueChanged<String>? onChanged;

  const _NumField({
    required this.controller,
    required this.label,
    required this.hint,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: false),
      decoration: const InputDecoration(
        labelText: '',
      ).copyWith(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: onChanged,
    );
  }
}
