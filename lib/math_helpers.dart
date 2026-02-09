
import 'package:decimal/decimal.dart';

Decimal D(String? x) {
  if (x == null || x.trim().isEmpty) return Decimal.zero;
  try { return Decimal.parse(x.trim()); } catch (_) { return Decimal.zero; }
}
String fmt2(Decimal d) => d.toStringAsFixed(2);
Decimal volFromStrap(Decimal cm) => Decimal.fromInt(1227) - (cm * Decimal.parse('10.66'));
Decimal asDec(dynamic v) => (v is Decimal) ? v : Decimal.parse(v.toString());
