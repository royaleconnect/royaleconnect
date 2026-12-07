import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../core/data.dart';
import '../core/errors.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'staff_data.dart';
import 'staff_shell.dart';

/// Fee due dates for the whole school (School setup → Classes & fees → Fees).
/// One date for each fee of the year; IT sets them at the start of the year and can change any of them later.
/// Saving moves the date for every student who has not paid that fee. Paid fees are never touched.

/// This year's fee lines of every class, grouped by the fee's name.
final feeDueDatesProvider = FutureProvider.autoDispose<List<_FeeDue>>((ref) async {
  final grades = await ref.watch(gradesProvider.future);
  final rows = List<Map<String, dynamic>>.from(await db.from('fee_plan')
      .select('id,amount,due_on,optional,grade_id,academic_year_id,fee_head:fee_head_id(name,kind,sort_order)'));
  // each class's own school year (X and XII can start earlier than the others)
  final gradeIds = {for (final r in rows) '${r['grade_id']}'};
  final years = <String, String>{};
  await Future.wait([for (final g in gradeIds) gradeYearId(g).then((y) => years[g] = y).catchError((_) => '')]);
  final byHead = <String, _FeeDue>{};
  for (final r in rows) {
    final g = '${r['grade_id']}';
    if (years[g] == null || years[g] != '${r['academic_year_id']}') continue;
    final name = '${r['fee_head']?['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final code = '${grades.where((x) => x['id'] == g).firstOrNull?['code'] ?? ''}';
    byHead.putIfAbsent(name.toLowerCase(), () => _FeeDue(name, ((r['fee_head']?['sort_order'] ?? 0) as num).toInt())).lines.add(
        (gradeId: g, grade: code, kind: '${r['fee_head']?['kind'] ?? 'tuition'}', amount: num.tryParse('${r['amount']}') ?? 0, optional: r['optional'] == true, due: r['due_on'] as String?));
  }
  final out = byHead.values.toList()
    ..sort((a, b) { final x = (a.first ?? '9').compareTo(b.first ?? '9'); return x != 0 ? x : a.sort.compareTo(b.sort); });
  return out;
});

typedef _Line = ({String gradeId, String grade, String kind, num amount, bool optional, String? due});

class _FeeDue {
  final String name; final int sort; final lines = <_Line>[];
  _FeeDue(this.name, this.sort);
  /// the earliest due date among the classes (for ordering)
  String? get first { final d = [for (final l in lines) if (l.due != null) l.due!]..sort(); return d.isEmpty ? null : d.first; }
  /// the one date all classes share, or null when classes differ
  String? get common { final d = {for (final l in lines) l.due}; return d.length == 1 ? d.first : null; }
}

class FeeDueDatesPanel extends ConsumerStatefulWidget {
  const FeeDueDatesPanel({super.key});
  @override
  ConsumerState<FeeDueDatesPanel> createState() => _FeeDueDatesPanelState();
}

class _FeeDueDatesPanelState extends ConsumerState<FeeDueDatesPanel> {
  final changed = <String, DateTime>{};   // fee name → new date
  bool busy = false; String progress = '';

  Future<void> _pick(_FeeDue f) async {
    final now = changed[f.name] ?? (f.common != null ? DateTime.parse(f.common!) : (f.first != null ? DateTime.parse(f.first!) : DateTime.now()));
    final d = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 2), helpText: 'Due date · ${f.name}');
    if (d != null && mounted) setState(() => changed[f.name] = d);
  }

  Future<void> _save(List<_FeeDue> all) async {
    final todo = [for (final f in all) if (changed[f.name] != null) f];
    if (todo.isEmpty) return;
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(todo.length == 1 ? 'Change this due date?' : 'Change ${todo.length} due dates?'),
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final f in todo) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${f.name}  →  ${DateFormat('EEE, d MMM yyyy').format(changed[f.name]!)}', style: const TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(height: 6),
        const Text('The new date applies to every class and to every student who has not paid that fee yet. Paid fees are not changed. Reminders follow the new date.'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save dates'))],
    ));
    if (ok != true || !mounted) return;
    setState(() { busy = true; progress = 'Saving…'; });
    final iso = DateFormat('yyyy-MM-dd');
    final grades = <String>{}; var moved = 0;
    try {
      for (final f in todo) {
        for (final l in f.lines) {
          await db.rpc('admin_save_fee_plan', params: {'p_grade': l.gradeId, 'p_head_name': f.name, 'p_kind': l.kind, 'p_amount': l.amount, 'p_due': iso.format(changed[f.name]!), 'p_optional': l.optional});
          grades.add(l.gradeId);
        }
      }
      var n = 0;
      for (final g in grades) {
        n++;
        if (mounted) setState(() => progress = 'Updating students · class $n of ${grades.length}');
        final r = await db.rpc('admin_apply_fee_plan', params: {'p_grade': g});
        if (r is Map) moved += ((r['updated'] ?? 0) as num).toInt();
      }
      changed.clear();
      ref.invalidate(feeDueDatesProvider);
      if (mounted) toast(context, 'Dates saved ✓ · $moved unpaid fee lines moved to the new dates');
    } catch (e) {
      ref.invalidate(feeDueDatesProvider);
      if (mounted) toast(context, friendlyError(e));
    }
    if (mounted) setState(() { busy = false; progress = ''; });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fmt = DateFormat('EEE, d MMM yyyy');
    return Panel(title: 'Fee due dates · all classes', child: ref.watch(feeDueDatesProvider).when(
      loading: () => const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
      error: (e, _) => Text(friendlyError(e), style: const TextStyle(color: Brand.crimsonDeep)),
      data: (all) {
        if (all.isEmpty) return Text('No fees are set yet. Add the fee lines for each class below; their due dates then show here.', style: TextStyle(color: cs.onSurfaceVariant));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('One date for each fee, for every class. Set them at the start of the year; change any date whenever needed.', style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 6),
          for (final f in all) Builder(builder: (_) {
            final nw = changed[f.name];
            final same = f.common;
            final label = nw != null ? fmt.format(nw) : same != null ? fmt.format(DateTime.parse(same)) : 'Set one date';
            return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(nw != null ? 'New date · not saved yet' : same != null ? '${f.lines.length} ${f.lines.length == 1 ? 'class' : 'classes'}' : 'Classes have different dates now',
                    style: TextStyle(fontSize: 12.5, fontWeight: nw != null ? FontWeight.w700 : FontWeight.w400, color: nw != null ? context.tone(Brand.amber) : cs.onSurfaceVariant)),
              ])),
              OutlinedButton.icon(onPressed: busy ? null : () => _pick(f), icon: const Icon(Icons.event_rounded, size: 18), label: Text(label)),
            ]));
          }),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(busy ? progress : 'Changing a date moves it for every student who has not paid that fee. Paid fees are not touched.', style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant))),
            const SizedBox(width: 10),
            FilledButton.icon(onPressed: busy || changed.isEmpty ? null : () => _save(all), icon: const Icon(Icons.save_rounded, size: 18), label: Text(busy ? 'Saving…' : 'Save dates')),
          ]),
        ]);
      },
    ));
  }
}
