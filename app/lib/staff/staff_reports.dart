import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/session.dart';
import '../core/data.dart';
import '../core/errors.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../core/school_docs.dart' show openReportCardPdf, openReportCardsPdf;
import '../core/data3.dart' show appSettingsProvider;
import '../core/marks_rules.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/royal_extras.dart' show ShimmerPage;
import 'staff_data.dart';
import 'staff_shell.dart';
import '../core/cache.dart';
import '../widgets/hub_tabs.dart';

/// Class teachers fill in everything on the report card except marks (marks come from Marks entry):
/// attendance, height and weight, co-scholastic grades and remarks. Then preview the PDF and publish to families.
/// Office / principal can do it for any section. Families see nothing until it is published.

/// Report card names for a grade: one card for each exam of the year (Periodic Test 1, Half Yearly …), in order.
final _termsProvider = FutureProvider.autoDispose.family<List<(String, String)>, String>((ref, gradeId) async {
  ref.cacheFor();
  final yearId = await gradeYearId(gradeId);
  final ex = await db.from('exam').select('name,term,kind,sort,starts_on').eq('grade_id', gradeId).eq('academic_year_id', yearId).order('sort', ascending: true);
  final out = <(String, String)>[];
  for (final e in ex) {
    final key = e['kind'] == 'term' && '${e['term']}'.toLowerCase().startsWith('term ') ? '${e['term']}' : '${e['name']}';
    if (!out.any((x) => x.$1 == key)) out.add((key, '${e['kind']}'));
  }
  return out.isEmpty ? const [('Half Yearly', 'term')] : out;
});

final _cardsProvider = FutureProvider.autoDispose.family<Map<String, Map<String, dynamic>>, (String, String)>((ref, key) async {
  ref.cacheFor();
  final (sectionId, term) = key;
  final yearId = await sectionYearId(sectionId);
  final studs = await ref.watch(sectionStudentsProvider(sectionId).future);
  final ids = [for (final s in studs) s['student']['id'] as String];
  if (ids.isEmpty) return {};
  final rows = await db.from('report_card').select('id,student_id,status,working_days,days_present,height_cm,weight_kg,remarks,participation,co_scholastic,published_at')
      .eq('academic_year_id', yearId).eq('term', term).inFilter('student_id', ids);
  return {for (final r in rows) r['student_id'] as String: Map<String, dynamic>.from(r)};
});

/// Days present from daily attendance for this report card's period (null when there is nothing to go on).
final _reportAttendanceProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, (String, String)>((ref, key) async {
  ref.cacheFor();
  final (sectionId, term) = key;
  final r = await db.rpc('attendance_for_report', params: {'p_section': sectionId, 'p_term': term});
  return r == null ? null : Map<String, dynamic>.from(r as Map);
});

const _remarkIdeas = [
  'A sincere and hardworking student. Keep it up!',
  'Participates actively in class and is helpful to classmates.',
  'Shows good understanding. Regular revision at home will help even more.',
  'Neat and organised work. Should read more to build confidence.',
  'Creative and confident. Needs to focus on completing work on time.',
  'Well-behaved and attentive. Aim higher in Mathematics next term.',
];

String _dm(Object? iso) => iso == null ? '' : DateFormat('d MMM').format(DateTime.parse('$iso'));

class StaffReportsScreen extends ConsumerStatefulWidget {
  const StaffReportsScreen({super.key});
  @override
  ConsumerState<StaffReportsScreen> createState() => _StaffReportsScreenState();
}

class _Row {
  final present = TextEditingController(), height = TextEditingController(), weight = TextEditingController(), remarks = TextEditingController(), part = TextEditingController();
  final co = <String, String>{};
  String? id; String status = 'new';
  void dispose() { present.dispose(); height.dispose(); weight.dispose(); remarks.dispose(); part.dispose(); }
}

class _StaffReportsScreenState extends ConsumerState<StaffReportsScreen> {
  String? sectionId; String term = 'Half Yearly';
  final workingDays = TextEditingController();
  final rows = <String, _Row>{};
  String? loadedFor; bool busy = false;
  bool? withHeader;   // print with the school's header (off = pre-printed paper)

  @override
  void dispose() { for (final r in rows.values) { r.dispose(); } workingDays.dispose(); super.dispose(); }

  String _n(num? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  /// Fill the boxes from what is saved (once per section + term). Empty "days present" / "working days" boxes are filled
  /// from daily attendance (the teacher can still change them).
  void _load(List<Map<String, dynamic>> studs, Map<String, Map<String, dynamic>> cards, List<String> areas, Map<String, dynamic>? att) {
    final key = '$sectionId|$term';
    if (loadedFor == key) return;
    loadedFor = key;
    for (final r in rows.values) { r.dispose(); }
    rows.clear();
    workingDays.text = '';
    for (final s in studs) {
      final id = s['student']['id'] as String;
      final c = cards[id];
      final r = _Row();
      if (c != null) {
        r.id = c['id']; r.status = c['status'];
        r.present.text = _n(c['days_present'] as num?);
        r.height.text = _n(c['height_cm'] as num?);
        r.weight.text = _n(c['weight_kg'] as num?);
        r.remarks.text = c['remarks'] ?? '';
        r.part.text = c['participation'] ?? '';
        if (c['co_scholastic'] is Map) { (c['co_scholastic'] as Map).forEach((k, v) => r.co['$k'] = '$v'); }
        if (workingDays.text.isEmpty && c['working_days'] != null) workingDays.text = _n(c['working_days'] as num?);
      }
      final fromAtt = att?['present']?[id];
      if (r.present.text.isEmpty && fromAtt != null && (r.status == 'new' || r.status == 'draft')) r.present.text = '$fromAtt';
      rows[id] = r;
    }
    final wd = att?['working_days'];
    if (workingDays.text.isEmpty && wd is num && wd > 0) workingDays.text = '$wd';
  }

  num? _num(String t) => t.trim().isEmpty ? null : num.tryParse(t.trim());

  Future<bool> _save(List<String> areas, {bool quiet = false}) async {
    final wd = _num(workingDays.text);
    for (final e in rows.entries) {
      final p = _num(e.value.present.text);
      if (p != null && wd != null && p > wd) { toast(context, 'Days present cannot be more than working days.'); return false; }
    }
    setState(() => busy = true);
    try {
      final yearId = await sectionYearId(sectionId!);
      final payload = [
        for (final e in rows.entries) if (e.value.status != 'locked') {
          'academic_year_id': yearId, 'student_id': e.key, 'term': term,
          'status': e.value.status == 'new' ? 'draft' : e.value.status,
          'working_days': wd, 'days_present': _num(e.value.present.text),
          'height_cm': _num(e.value.height.text), 'weight_kg': _num(e.value.weight.text),
          'remarks': e.value.remarks.text.trim().isEmpty ? null : e.value.remarks.text.trim(),
          'participation': e.value.part.text.trim().isEmpty ? null : e.value.part.text.trim(),
          'co_scholastic': {for (final a in areas) if ((e.value.co[a] ?? '').isNotEmpty) a: e.value.co[a]},
        },
      ];
      if (payload.isNotEmpty) await db.from('report_card').upsert(payload, onConflict: 'academic_year_id,student_id,term');
      loadedFor = null;
      ref.invalidate(_cardsProvider((sectionId!, term)));
      if (mounted && !quiet) toast(context, 'Saved. Families cannot see it until you publish.');
      return true;
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _publish(List<String> areas) async {
    List<Map<String, dynamic>> missing = const [];
    try { missing = [for (final x in (await db.rpc('report_missing', params: {'p_section': sectionId, 'p_key': term})) as List? ?? const []) Map<String, dynamic>.from(x as Map)]; } catch (_) {}
    if (!mounted) return;
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: Text(missing.isEmpty ? 'Publish $term report cards?' : 'Some marks are still missing'),
      content: SizedBox(width: 480, child: missing.isEmpty
          ? const Text('Every family in this section can then open and download the report card, and gets a notification. Please check a few with “Preview PDF” first.')
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${missing.length} ${missing.length == 1 ? 'student has' : 'students have'} a subject without marks. Their card will show “Not assessed” there.'),
              const SizedBox(height: 10),
              ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: ListView(shrinkWrap: true, children: [
                for (final m in missing) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${m['name']}  ', style: const TextStyle(fontWeight: FontWeight.w800)), TextSpan(text: '${m['subjects']}', style: TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant))]))),
              ])),
            ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(missing.isEmpty ? 'Not yet' : 'Go back and fill them')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(missing.isEmpty ? 'Publish' : 'Publish anyway'))],
    ));
    if (ok != true) return;
    if (!await _save(areas, quiet: true)) return;
    setState(() => busy = true);
    try {
      final yearId = await sectionYearId(sectionId!);
      final s = ref.read(sessionProvider).value!;
      await db.from('report_card').update({'status': 'published', 'published_at': nowIso(), 'published_by': s.staff!['id']})
          .eq('academic_year_id', yearId).eq('term', term).inFilter('student_id', rows.keys.toList()).inFilter('status', ['draft', 'ready']);
      loadedFor = null;
      ref.invalidate(_cardsProvider((sectionId!, term)));
      if (mounted) toast(context, 'Published. Families are being notified.');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider).value!;
    final cs = Theme.of(context).colorScheme;
    final secsAll = ref.watch(mySectionsProvider).value ?? const <Map<String, dynamic>>[];
    final secs = s.isOffice ? secsAll : secsAll.where((x) => x['class_teacher_id'] == s.staff?['id']).toList();
    if (sectionId == null && secs.isNotEmpty) sectionId = secs.first['id'];
    final sec = secs.where((x) => x['id'] == sectionId).firstOrNull;
    // the areas of this class (School rules): co-scholastic, and for VI – VIII the ten life skills too
    final settings = ref.watch(appSettingsProvider).value;
    final gno = gradeNoOf('${sec?['grade']?['code'] ?? ''}');
    final life = lifeSkillsFor(settings, gno);
    final areas = [...coAreasFor(settings, gno), ...life];
    final scale = gno >= 11 ? coGrades3 : coGrades;
    final header = withHeader ?? (settings?['rc_header'] != 'off');
    final termKinds = sec == null ? const <(String, String)>[] : (ref.watch(_termsProvider(sec['grade']['id'])).value ?? const <(String, String)>[]);
    final terms = termKinds.isEmpty ? const <String>['Half Yearly'] : [for (final t in termKinds) t.$1];
    final isTestCard = termKinds.any((t) => t.$1 == term && t.$2 == 'test');

    if (secs.isEmpty && ref.watch(mySectionsProvider).hasValue) {
      return StaffPage(title: 'Report cards', body: Panel(child: Text('Report cards are filled in by class teachers. You are not class teacher of any section this year.', style: TextStyle(color: cs.onSurfaceVariant))));
    }
    final studs = sectionId == null ? null : ref.watch(sectionStudentsProvider(sectionId!));
    final cards = sectionId == null ? null : ref.watch(_cardsProvider((sectionId!, term)));
    final att = sectionId == null ? null : ref.watch(_reportAttendanceProvider((sectionId!, term)));
    final attReady = att != null && !att.isLoading;
    if (studs?.value != null && cards?.value != null && attReady) _load(studs!.value!, cards!.value!, areas, att.value);
    final attInfo = att?.value;
    final published = rows.values.where((r) => r.status == 'published' || r.status == 'locked').length;

    return StaffPage(
      title: 'Report cards', hub: Hub.staffExams,
      subtitle: 'Attendance, height & weight, co-scholastic grades, remarks and participation. Marks come from Marks entry. Families see nothing until you publish.',
      actions: [
        if (staffCanOpen(s, settings, '/staff/reports/publish')) FilledButton.icon(onPressed: () => context.go('/staff/reports/publish'), icon: const Icon(Icons.send_rounded, size: 18), label: const Text('Publish report cards')),
      ],
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Panel(padding: const EdgeInsets.all(12), child: PickRow(children: [
          Expanded(child: PickField<String>(label: 'Section', value: sectionId, items: [for (final x in secs) DropdownMenuItem(value: x['id'] as String, child: Text(sectionLabel(x)))], onChanged: (v) => setState(() { sectionId = v; loadedFor = null; }))),
          const SizedBox(width: 12),
          Expanded(child: PickField<String>(label: 'Report card', value: terms.contains(term) ? term : terms.first, items: [for (final t in terms) DropdownMenuItem(value: t, child: Text(t))], onChanged: (v) => setState(() { term = v ?? terms.first; loadedFor = null; }))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: workingDays, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Working days this term'))),
        ])),
        if (attInfo != null && (attInfo['working_days'] ?? 0) > 0) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(
            'Days present are filled in from daily attendance (${_dm(attInfo['from'])} – ${_dm(attInfo['to'])} · ${attInfo['working_days']} days taken). You can change any number.',
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant))),
        if (studs == null || cards == null || !attReady || studs.isLoading || cards.isLoading) const ShimmerPage()
        else if (studs.hasError || cards.hasError) Text(friendlyError(studs.error ?? cards.error), style: const TextStyle(color: Brand.crimsonDeep))
        else ...[
          Panel(padding: const EdgeInsets.all(12), child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${rows.length} students · $published published', style: const TextStyle(fontWeight: FontWeight.w800)),
            FilledButton.icon(onPressed: busy ? null : () => _save(areas), icon: const Icon(Icons.save_rounded, size: 18), label: const Text('Save all')),
            OutlinedButton.icon(onPressed: busy || rows.isEmpty ? null : () => _publish(areas), icon: const Icon(Icons.send_rounded, size: 18), label: const Text('Publish to families')),
            Builder(builder: (_) {
              final ids = [for (final st in studs.value!) if (rows[st['student']['id']]?.id != null) rows[st['student']['id']]!.id!];
              return OutlinedButton.icon(onPressed: ids.isEmpty ? null : () => openReportCardsPdf(context, ids, label: '${sec == null ? '' : sectionLabel(sec)} $term', header: header),
                  icon: const Icon(Icons.print_rounded, size: 18), label: Text('Print the whole class (${ids.length})'));
            }),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(value: header, onChanged: (v) => setState(() => withHeader = v)),
              Text(header ? 'With the school’s header' : 'No header (pre-printed paper)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ])),
          for (final st in studs.value!) Builder(builder: (_) {
            final id = st['student']['id'] as String;
            final r = rows[id];
            if (r == null) return const SizedBox.shrink();
            final locked = r.status == 'locked';
            final (fg, bg, label) = switch (r.status) {
              'published' => (Brand.green, Brand.greenTint, 'Published'),
              'locked' => (Brand.muted, Brand.surface2, 'Locked'),
              'new' => (Brand.muted, Brand.surface2, 'Not started'),
              _ => (Brand.amber, Brand.amberTint, 'Draft'),
            };
            Widget numBox(TextEditingController c, String l, {double w = 120}) => SizedBox(width: w, child: TextField(controller: c, enabled: !locked, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: l, isDense: true)));
            return Panel(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${st['roll_no'] ?? ''}${st['roll_no'] == null ? '' : '. '}${st['student']['full_name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                Pill(label, fg: fg, bg: bg),
                if (r.id != null) IconButton(onPressed: () => openReportCardPdf(context, r.id!, name: '${st['student']['full_name']} $term', header: header), icon: const Icon(Icons.picture_as_pdf_rounded), tooltip: 'Preview PDF'),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 10, runSpacing: 10, children: [
                numBox(r.present, 'Days present'), if (!isTestCard) numBox(r.height, 'Height (cm)'), if (!isTestCard) numBox(r.weight, 'Weight (kg)'),
                if (!isTestCard) for (final a in areas) SizedBox(width: life.contains(a) ? 400 : 190, child: DropdownButtonFormField<String>(
                  value: scale.containsKey(r.co[a]) ? r.co[a] : null,
                  isDense: true, isExpanded: true,
                  decoration: InputDecoration(labelText: a, isDense: true),
                  items: [for (final e in scale.entries) DropdownMenuItem(value: e.key, child: Text('${e.key} · ${e.value}'))],
                  onChanged: locked ? null : (v) => setState(() => r.co[a] = v ?? ''),
                )),
              ]),
              const SizedBox(height: 10),
              TextField(controller: r.remarks, enabled: !locked, minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(
                labelText: 'Class teacher’s remarks', isDense: true,
                suffixIcon: locked ? null : PopupMenuButton<String>(
                  tooltip: 'Remark ideas', icon: const Icon(Icons.lightbulb_outline_rounded),
                  onSelected: (v) => setState(() => r.remarks.text = v),
                  itemBuilder: (_) => [for (final x in _remarkIdeas) PopupMenuItem(value: x, child: Text(x))],
                ),
              )),
              if (!isTestCard) Padding(padding: const EdgeInsets.only(top: 10), child: TextField(controller: r.part, enabled: !locked, textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Specific participation (optional)', hintText: 'e.g. First place in the inter-house quiz', isDense: true))),
            ]));
          }),
          if (rows.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Tip: “Save all” keeps your work as a draft. Preview a few PDFs, then “Publish to families”. Changes after publishing are saved straight to the published card.', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
        ],
      ]),
    );
  }
}
