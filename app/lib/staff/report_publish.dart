import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/session.dart';
import '../core/data.dart';
import '../core/errors.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/hub_tabs.dart';
import '../widgets/royal_extras.dart' show ShimmerPage;
import 'exams_marks.dart' show examsYearProvider;
import 'staff_data.dart';
import 'staff_shell.dart';

/// Publish report cards (Exams & marks → Report cards → Publish report cards) — the Principal, Vice Principal and IT.
/// Pick the report card; every class shows green (all marks entered) or red (marks pending, and where).
/// One button publishes all the green classes. Families see a report card only after it is published.
/// Class teachers can still publish their own class from the Report cards page.

/// The report card an exam belongs to (the same rule as the Report cards page).
String cardKeyOf(Map<String, dynamic> e) =>
    e['kind'] == 'term' && '${e['term']}'.toLowerCase().startsWith('term ') ? '${e['term']}' : '${e['name']}';

class _Sec {
  final Map<String, dynamic> sec; final List<String> students; final List<String> pending; final bool hasMarks; final int cards, published;
  const _Sec(this.sec, this.students, this.pending, this.hasMarks, this.cards, this.published);
  bool get done => students.isNotEmpty && published >= students.length;
  bool get ready => !done && students.isNotEmpty && hasMarks && pending.isEmpty;
}

/// Every row of a table read (the server gives at most 1,000 rows at a time).
Future<List<Map<String, dynamic>>> _allRows(Future<List<dynamic>> Function(int from, int to) page) async {
  final out = <Map<String, dynamic>>[];
  for (var from = 0; ; from += 1000) {
    final rows = await page(from, from + 999);
    out.addAll([for (final r in rows) Map<String, dynamic>.from(r as Map)]);
    if (rows.length < 1000) break;
  }
  return out;
}

final _overviewProvider = FutureProvider.autoDispose.family<List<_Sec>, String>((ref, term) async {
  final exams = await ref.watch(examsYearProvider.future);
  final secs = await ref.watch(mySectionsProvider.future);
  final examOf = <String, String>{};   // grade id → exam id for this report card
  for (final e in exams) { if (cardKeyOf(e) == term) examOf['${e['grade']?['id']}'] = '${e['id']}'; }
  final mine = [for (final s in secs) if (examOf.containsKey('${s['grade']?['id']}')) s];
  if (mine.isEmpty) return const [];
  // marks: for each class, which subjects are still to be entered
  final pending = <String, List<String>>{}; final hasMarks = <String>{};
  for (final g in examOf.entries) {
    Map<String, dynamic> d;
    try { d = Map<String, dynamic>.from(await db.rpc('marks_status', params: {'p_exam': g.value}) as Map); } catch (_) { continue; }
    for (final r in List<Map<String, dynamic>>.from(d['rows'] ?? const [])) {
      Map<String, dynamic>.from(r['cells'] ?? const {}).forEach((sid, c) {
        final dn = ((c as Map)['done'] ?? 0) as int, tt = (c['total'] ?? 0) as int;
        if (tt == 0) return;
        hasMarks.add(sid);
        if (dn < tt) (pending[sid] ??= []).add(dn == 0 ? '${r['subject']}: not entered' : '${r['subject']}: ${tt - dn} pending');
      });
    }
  }
  // students of each class, and their report cards so far
  final ids = [for (final s in mine) s['id'] as String];
  final enrol = await _allRows((a, b) => db.from('enrolment').select('student_id,section_id,student:student_id(active)').inFilter('section_id', ids).range(a, b));
  final bySec = <String, List<String>>{};
  for (final e in enrol) { if (e['student']?['active'] != false) (bySec['${e['section_id']}'] ??= []).add('${e['student_id']}'); }
  final years = {for (final s in mine) '${s['academic_year_id']}'}.toList();
  final cards = await _allRows((a, b) => db.from('report_card').select('student_id,status').eq('term', term).inFilter('academic_year_id', years).range(a, b));
  final status = {for (final c in cards) '${c['student_id']}': '${c['status']}'};
  return [
    for (final s in mine) () {
      final st = bySec[s['id']] ?? const <String>[];
      return _Sec(s, st, pending[s['id']] ?? const [], hasMarks.contains(s['id']),
          st.where(status.containsKey).length, st.where((x) => status[x] == 'published' || status[x] == 'locked').length);
    }(),
  ];
});

class PublishReportCardsPage extends ConsumerStatefulWidget {
  const PublishReportCardsPage({super.key});
  @override
  ConsumerState<PublishReportCardsPage> createState() => _PublishReportCardsPageState();
}

class _PublishReportCardsPageState extends ConsumerState<PublishReportCardsPage> {
  String? term; bool busy = false; String progress = '';

  Future<void> _publish(List<_Sec> ready) async {
    final noCards = ready.where((x) => x.cards < x.students.length).length;
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text('Publish $term for ${ready.length} ${ready.length == 1 ? 'class' : 'classes'}?'),
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text([for (final x in ready) sectionLabel(x.sec)].join(' · '), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        const Text('Every family in these classes can then open the report card, and gets a notification.'),
        if (noCards > 0) Padding(padding: const EdgeInsets.only(top: 10), child: Text(
            'In $noCards of them the class teacher has not filled in attendance and remarks yet. Those cards will go out without them.', style: TextStyle(color: context.tone(Brand.amber), fontWeight: FontWeight.w700))),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not yet')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Publish'))],
    ));
    if (ok != true || !mounted) return;
    final me = ref.read(sessionProvider).value!;
    setState(() { busy = true; progress = 'Publishing…'; });
    var n = 0;
    try {
      for (final x in ready) {
        n++;
        if (mounted) setState(() => progress = 'Publishing ${sectionLabel(x.sec)} · $n of ${ready.length}');
        final year = '${x.sec['academic_year_id']}';
        // a card for every student first (kept as a draft if it is already there), then publish the drafts
        await db.from('report_card').upsert([for (final id in x.students) {'academic_year_id': year, 'student_id': id, 'term': term, 'status': 'draft'}],
            onConflict: 'academic_year_id,student_id,term', ignoreDuplicates: true);
        await db.from('report_card').update({'status': 'published', 'published_at': nowIso(), 'published_by': me.staff!['id']})
            .eq('academic_year_id', year).eq('term', term!).inFilter('student_id', x.students).inFilter('status', ['draft', 'ready']);
      }
      if (mounted) toast(context, 'Published ✓ · ${ready.length} ${ready.length == 1 ? 'class' : 'classes'}. Families are being notified.');
    } catch (e) {
      if (mounted) toast(context, n > 1 ? '${n - 1} published, then: ${friendlyError(e)}' : friendlyError(e));
    }
    ref.invalidate(_overviewProvider(term!));
    if (mounted) setState(() { busy = false; progress = ''; });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider).value!;
    final cs = Theme.of(context).colorScheme;
    final can = (s.hasRole('principal') || s.hasRole('vice_principal') || s.hasRole('it_admin')) && !s.viewOnly;
    final exams = ref.watch(examsYearProvider).value ?? const <Map<String, dynamic>>[];
    final terms = <String>[];
    for (final e in exams) { final k = cardKeyOf(e); if (!terms.contains(k)) terms.add(k); }
    if (term == null || !terms.contains(term)) term = terms.isEmpty ? null : terms.first;
    return StaffPage(title: 'Publish report cards', hub: Hub.staffExams,
      subtitle: 'Families see a report card only after it is published. Green classes are ready; red ones show what is still pending.',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (terms.isEmpty) Panel(child: Text(ref.watch(examsYearProvider).isLoading ? 'Loading…' : 'No exams this year yet.', style: TextStyle(color: cs.onSurfaceVariant)))
        else ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in terms) ChoiceChip(label: Text(t), selected: t == term, showCheckmark: false, selectedColor: Brand.ink,
                labelStyle: TextStyle(fontWeight: FontWeight.w800, color: t == term ? Colors.white : null), onSelected: busy ? null : (_) => setState(() => term = t)),
          ]),
          const SizedBox(height: 12),
          ref.watch(_overviewProvider(term!)).when(
            loading: () => const ShimmerPage(),
            error: (e, _) => Panel(child: Text(friendlyError(e), style: const TextStyle(color: Brand.crimsonDeep))),
            data: (rows) {
              if (rows.isEmpty) return Panel(child: Text('No class has this report card.', style: TextStyle(color: cs.onSurfaceVariant)));
              final ready = rows.where((x) => x.ready).toList();
              final done = rows.where((x) => x.done).length;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Panel(padding: const EdgeInsets.all(14), child: Row(children: [
                  Expanded(child: Text(busy ? progress : '$done of ${rows.length} classes published · ${ready.length} ready · ${rows.length - done - ready.length} with marks pending',
                      style: const TextStyle(fontWeight: FontWeight.w800))),
                  const SizedBox(width: 10),
                  if (can) FilledButton.icon(onPressed: busy || ready.isEmpty ? null : () => _publish(ready), icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(busy ? 'Publishing…' : ready.isEmpty ? 'Nothing to publish' : 'Publish ${ready.length} ready ${ready.length == 1 ? 'class' : 'classes'}')),
                ])),
                Panel(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), child: Column(children: [
                  for (final (i, x) in rows.indexed) Container(
                    decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: .5)))),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(sectionLabel(x.sec), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        Text(x.students.isEmpty ? 'No students'
                            : x.done ? '${x.students.length} students'
                            : !x.hasMarks ? 'No marks entered yet'
                            : x.pending.isEmpty ? 'All marks entered${x.cards < x.students.length ? ' · attendance and remarks not filled in yet' : ''}'
                            : x.pending.take(3).join(' · ') + (x.pending.length > 3 ? ' · +${x.pending.length - 3} more' : ''),
                            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                      ])),
                      const SizedBox(width: 8),
                      x.done ? const Pill('Published', fg: Brand.green, bg: Brand.greenTint)
                          : x.ready ? const Pill('Ready', fg: Brand.green, bg: Brand.greenTint)
                          : const Pill('Marks pending', fg: Brand.crimsonDeep, bg: Brand.crimsonTint),
                    ]),
                  ),
                ])),
                const NoteBox('Classes with marks pending stay unpublished. Publish them later from here, once their marks are in. A class teacher can also publish their own class from Report cards.', icon: Icons.info_outline_rounded),
              ]);
            },
          ),
        ],
      ]),
    );
  }
}
