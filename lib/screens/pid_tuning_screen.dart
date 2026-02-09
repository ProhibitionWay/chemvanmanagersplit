// lib/screens/pid_tuning_screen.dart
import 'dart:convert' as convert;
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// === Local helpers (kept as-is) ===
Decimal pidD(String s) {
  final t = s.trim();
  if (t.isEmpty) return Decimal.zero;
  try { return Decimal.parse(t); } catch (_) { return Decimal.zero; }
}

String pidFmt2(Decimal d) {
  final s = d.toString();
  if (!s.contains('.')) return s;
  final asDouble = double.tryParse(s) ?? 0.0;
  return asDouble.toStringAsFixed(2);
}

/// Decimal-safe division
Decimal _decDiv(Decimal a, Decimal b) {
  if (b == Decimal.zero) return Decimal.zero;
  final d = a.toDouble() / b.toDouble();
  return Decimal.parse(d.toStringAsFixed(6));
}

/// Storage keys (unchanged)
class _PidPrefs {
  static const String storeKey = 'pid_tuning_v1';
}

/// One pump’s controllers (unchanged)
class _PumpCtrls {
  final deadBand = TextEditingController();
  final maxRate  = TextEditingController();
  final maxOut   = TextEditingController();

  // Computed (read-only)
  final span     = TextEditingController();
  final pGain    = TextEditingController();
  final iGain    = TextEditingController();

  Map<String, String> toJson() => {
    'dead': deadBand.text,
    'rate': maxRate.text,
    'out' : maxOut.text,
    'span': span.text,
    'pg'  : pGain.text,
    'ig'  : iGain.text,
  };

  void fromJson(Map<String, dynamic> m) {
    deadBand.text = (m['dead'] ?? '').toString();
    maxRate.text  = (m['rate'] ?? '').toString();
    maxOut.text   = (m['out']  ?? '').toString();
    span.text     = (m['span'] ?? '').toString();
    pGain.text    = (m['pg']   ?? '').toString();
    iGain.text    = (m['ig']   ?? '').toString();
  }

  void clearAll() {
    deadBand.clear(); maxRate.clear(); maxOut.clear();
    span.clear();     pGain.clear();  iGain.clear();
  }

  void dispose() {
    deadBand.dispose();
    maxRate.dispose();
    maxOut.dispose();
    span.dispose();
    pGain.dispose();
    iGain.dispose();
  }
}

class PidTuningScreen extends StatefulWidget {
  const PidTuningScreen({super.key});
  @override
  State<PidTuningScreen> createState() => _PidTuningScreenState();
}

class _PidTuningScreenState extends State<PidTuningScreen> {
  // 8 pumps (1–8)
  final List<_PumpCtrls> _pumps = List.generate(8, (_) => _PumpCtrls());

  // NEW: selected pump: null => None, otherwise '1'..'8'
  String? _selectedPump;

  @override
  void initState() {
    super.initState();
    _restore();
    _selectedPump = null; // Default to None per your requirement
  }

  @override
  void dispose() {
    for (final p in _pumps) { p.dispose(); }
    super.dispose();
  }

  Future<void> _restore() async {
    final pr = await SharedPreferences.getInstance();
    final raw = pr.getString(_PidPrefs.storeKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final m = convert.jsonDecode(raw) as Map<String, dynamic>;
      for (var i = 0; i < _pumps.length; i++) {
        final k = 'p${i+1}';
        if (m.containsKey(k)) {
          _pumps[i].fromJson(Map<String, dynamic>.from(m[k] as Map));
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _persist() async {
    final pr = await SharedPreferences.getInstance();
    final payload = <String, dynamic>{};
    for (var i = 0; i < _pumps.length; i++) {
      payload['p${i+1}'] = _pumps[i].toJson();
    }
    await pr.setString(_PidPrefs.storeKey, convert.jsonEncode(payload));
  }

  void _calcPump(_PumpCtrls pc) {
    try {
      // Inputs
      final db = pidD(pc.deadBand.text); // 0..4096
      final mr = pidD(pc.maxRate.text);  // INPUT at max rate
      final mo = pidD(pc.maxOut.text);   // INTGRT at max rate

      // SPAN = Max Output − Dead Band
      final span = (mo - db);

      // P_GAIN = (SPAN / Max Rate) × 0.67
      final ratio = _decDiv(span, mr);
      final pGain = ratio * Decimal.parse('0.67');

      // I_GAIN = ½ × P_GAIN
      final iGain = _decDiv(pGain, Decimal.fromInt(2));

      pc.span.text  = pidFmt2(span);
      pc.pGain.text = pidFmt2(pGain);
      pc.iGain.text = pidFmt2(iGain);
    } catch (_) {
      pc.span.text  = '0';
      pc.pGain.text = '0';
      pc.iGain.text = '0';
    }
  }

  Future<void> _calcSelected() async {
    final idx = _selectedIndex();
    if (idx == null) return;
    _calcPump(_pumps[idx]);
    setState(() {});
    await _persist();
  }

  Future<void> _clearSelected() async {
    final idx = _selectedIndex();
    if (idx == null) return;
    _pumps[idx].clearAll();
    setState(() {});
    await _persist();
  }

  int? _selectedIndex() {
    if (_selectedPump == null) return null;
    final n = int.tryParse(_selectedPump!);
    if (n == null || n < 1 || n > 8) return null;
    return n - 1;
    }

  void _showInstructions() {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
            Text('PID Tuning Instructions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            SizedBox(height: 12),
            Text(
              '1) Dead Band\n'
              '   • Select the pump you are calibrating.\n'
              '   • Select MANUAL pump speed control on the controller.\n'
              '   • Slowly increase speed until flow just begins.\n'
              '   • Read the PID “INPUT/INTGRT” value at that moment. If it’s < 100, use 0. If > 100, subtract 50.\n'
              '   • Enter that value as Dead Band (0–4096).\n\n'
              '2) Max Output / Max Rate\n'
              '   • In MANUAL, increase speed until flow stops increasing.\n'
              '   • Max Rate is the INPUT value of the PID window at that point.\n'
              '   • Max Output is the INTGRT value observed at Max Rate.\n\n'
              '3) Calculations (performed by the app when you tap Calculate)\n'
              '   • SPAN = Max Output − Dead Band\n'
              '   • P_GAIN = (SPAN / Max Rate) × 0.67\n'
              '   • I_GAIN = ½ × P_GAIN\n\n'
              'Enter the three inputs for each pump, tap Calculate, then copy the resulting P_GAIN and I_GAIN into the pump controller.',
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tip(String text) {
    return Tooltip(message: text, triggerMode: TooltipTriggerMode.tap, child: const Icon(Icons.help_outline));
  }

  Widget _numField(String label, TextEditingController c, {String? help, bool readOnly=false}) {
    return TextField(
      controller: c,
      readOnly: readOnly,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: (help == null) ? null : _tip(help),
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  // Single-pump card shown when a pump is selected
  Widget _selectedPumpCard(int idx, _PumpCtrls pc) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pump ${idx + 1}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),

          // Inputs
          _numField(
            'Dead Band',
            pc.deadBand,
            help: 'From sheet: value to start flow (0..4096). If value < 100 use 0; if > 100 subtract 50.',
          ),
          const SizedBox(height: 8),
          _numField(
            'Max Rate (INPUT value)',
            pc.maxRate,
            help: 'In MANUAL, increase speed until flow stops increasing. This INPUT reading is the Max Rate.',
          ),
          const SizedBox(height: 8),
          _numField(
            'Max Output (INTGRT)',
            pc.maxOut,
            help: 'The INTGRT value observed at the Max Rate.',
          ),

          const SizedBox(height: 12),
          // Buttons row under inputs (PID page now follows PPU style)
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _clearSelected,
                icon: const Icon(Icons.clear),
                label: const Text('Clear'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _calcSelected,
                  icon: const Icon(Icons.calculate),
                  label: const Text('Calculate'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          Divider(color: Theme.of(context).dividerColor, height: 1),
          const SizedBox(height: 12),

          // Computed (read-only)
          _numField('SPAN = Max Output − Dead Band', pc.span, readOnly: true),
          const SizedBox(height: 8),
          _numField('P_GAIN = (SPAN / Max Rate) × 0.67', pc.pGain, readOnly: true),
          const SizedBox(height: 8),
          _numField('I_GAIN = ½ × P_GAIN', pc.iGain, readOnly: true),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _persist();
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('PID Tuning'),
          actions: [
            IconButton(
              tooltip: 'View instructions',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: _showInstructions,
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            children: [
              const Text(
                'Select a Pump',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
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
                    onChanged: (val) async {
                      setState(() {
                        _selectedPump = (val == null || val == 'None') ? null : val;
                      });
                      await _persist(); // keep selection & any typed data synced
                    },
                  ),
                ),
              ),

              if (_selectedIndex() != null) ...[
                const SizedBox(height: 8),
                _selectedPumpCard(_selectedIndex()!, _pumps[_selectedIndex()!]),
              ],
            ],
          ),
        ),
        // Footer removed (per your request to move Calculate under inputs). Nothing else changed.
      ),
    );
  }
}
