/// Demo numbers for the admin overview. Same definitions as the
/// success metrics board.
library;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

enum Period {
  today('Today'),
  week('7 days'),
  month('30 days');

  const Period(this.label);
  final String label;
}

class Kpi {
  const Kpi(this.icon, this.label, this.target, this.onTrack);
  final IconData icon;
  final String label;
  final String target;

  /// Whether each period is on target, in [Period] order.
  final List<bool> onTrack;
}

const kpis = [
  Kpi(Symbols.task_alt_rounded, 'Completed consults', 'Goal: up each week', [
    true,
    true,
    true,
  ]),
  Kpi(
    Symbols.credit_card_off_rounded,
    'Drop-off at payment',
    'Target under 15%',
    [false, false, false],
  ),
  Kpi(
    Symbols.hourglass_top_rounded,
    'Median wait to join',
    'Target under 5 min',
    [false, false, false],
  ),
  Kpi(Symbols.currency_exchange_rounded, 'Refund rate', 'Target under 3%', [
    true,
    true,
    true,
  ]),
  Kpi(Symbols.star_rounded, 'Average rating', 'Target 4.5 or more', [
    true,
    true,
    true,
  ]),
];

/// Values for [kpis], per period.
const kpiValues = <Period, List<String>>{
  Period.today: ['412', '18%', '6 min', '1.9%', '4.7'],
  Period.week: ['2,846', '21%', '7 min', '2.2%', '4.6'],
  Period.month: ['11,930', '23%', '8 min', '2.4%', '4.6'],
};

const funnelSteps = [
  'Started booking',
  'Picked a time',
  'Paid',
  'Joined the call',
  'Completed',
];

/// People at each [funnelSteps] step, per period.
const funnelCounts = <Period, List<int>>{
  Period.today: [520, 498, 408, 392, 381],
  Period.week: [3620, 3455, 2730, 2610, 2540],
  Period.month: [15400, 14600, 11240, 10790, 10480],
};

/// The step that loses the most people, as an index into [funnelSteps].
int biggestDrop(List<int> counts) {
  var at = 1;
  for (var i = 1; i < counts.length; i++) {
    final lost = 1 - counts[i] / counts[i - 1];
    final worst = 1 - counts[at] / counts[at - 1];
    if (lost > worst) at = i;
  }
  return at;
}

/// 15400 becomes "15,400".
String withCommas(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
