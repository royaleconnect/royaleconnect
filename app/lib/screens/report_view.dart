import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/errors.dart';
import '../core/marks_rules.dart' show fmtMark;
import '../core/school_docs.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/royal_extras.dart' show GoldLoading;

/// A report card that reads cleanly on a phone: the total, one line for each subject with its grade,
/// attendance and remarks. The PDF (the official copy, one page) is one tap away.
final cardSummaryProvider = FutureProvider.autoDispose.family<CardSummary, String>((ref, id) => loadCardSummary(id));

class ReportCardViewScreen extends ConsumerWidget {
  final String id, term, student;
  const ReportCardViewScreen({super.key, required this.id, required this.term, this.student = ''});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    void pdf() => openReportCardPdf(context, id, name: term);
    return Scaffold(body: Column(children: [
      BrandHeader(padding: const EdgeInsets.fromLTRB(8, 10, 20, 16), child: Row(children: [
        IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(term, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
          if (student.isNotEmpty) Text(student, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13)),
        ])),
      ])),
      Expanded(child: ref.watch(cardSummaryProvider(id)).when(
        loading: () => const GoldLoading(),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(friendlyError(e), textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 14),
          PrimaryButton('Open the PDF', icon: Icons.picture_as_pdf_rounded, onPressed: pdf),
        ]))),
        data: (c) => ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 28), children: [
          if (c.grade != null && c.max > 0) _box(context, Column(children: [
            Text('TOTAL', style: TextStyle(fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: c.got.toDouble()), duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text('${fmtMark(v.round() >= c.got ? c.got : v.round())} / ${fmtMark(c.max)}',
                  style: TextStyle(fontFamily: Theme.of(context).textTheme.headlineMedium?.fontFamily, fontSize: 32, fontWeight: FontWeight.w800, color: context.tone(Brand.crimsonDeep)))),
            const SizedBox(height: 6),
            Pill('Grade ${c.grade}', fg: Brand.green, bg: Brand.greenTint),
          ])),
          if (c.main.isEmpty && c.other.isEmpty) _box(context, Text('Marks for this ${c.isTest ? 'test' : 'exam'} have not been entered yet.', style: TextStyle(color: cs.onSurfaceVariant))),
          for (final (i, l) in c.main.indexed) _Subject(l, delay: i * 60),
          if (c.other.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 6), child: Text('NOT IN THE TOTAL', style: TextStyle(fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant))),
          for (final (i, l) in c.other.indexed) _Subject(l, delay: (c.main.length + i) * 60),
          if (c.co.isNotEmpty) _box(context, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('CO-SCHOLASTIC', style: TextStyle(fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
            for (final x in c.co) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
              Expanded(child: Text(x.$1)), Text(x.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
            ])),
          ])),
          if (c.workingDays != null || c.remarks.isNotEmpty) _box(context, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (c.workingDays != null) ...[
              Text('ATTENDANCE', style: TextStyle(fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
              Text('${c.daysPresent == null ? '—' : fmtMark(c.daysPresent)} of ${fmtMark(c.workingDays)} days', style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
            if (c.workingDays != null && c.remarks.isNotEmpty) const SizedBox(height: 10),
            if (c.remarks.isNotEmpty) ...[
              Text('REMARKS', style: TextStyle(fontSize: 11, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
              Text(c.remarks, style: const TextStyle(height: 1.45)),
            ],
          ])),
          const SizedBox(height: 6),
          PrimaryButton('Open the PDF', icon: Icons.picture_as_pdf_rounded, onPressed: pdf),
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('The PDF is the school’s official report card. Tap a subject to see its parts.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
        ]),
      )),
    ]));
  }
}

Widget _box(BuildContext c, Widget child) => Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Theme.of(c).colorScheme.surface, borderRadius: BorderRadius.circular(18)), child: child);

/// One subject: marks, grade and a bar that fills in; tap to see the parts (PA, MA … and the written paper).
class _Subject extends StatefulWidget {
  final CardLine l; final int delay;
  const _Subject(this.l, {this.delay = 0});
  @override
  State<_Subject> createState() => _SubjectState();
}

class _SubjectState extends State<_Subject> {
  bool open = false, go = false;
  @override
  void initState() { super.initState(); Future.delayed(Duration(milliseconds: 120 + widget.delay), () { if (mounted) setState(() => go = true); }); }

  @override
  Widget build(BuildContext context) {
    final l = widget.l;
    final cs = Theme.of(context).colorScheme;
    final pct = l.got == null || l.max <= 0 ? 0.0 : (l.got! / l.max).clamp(0, 1).toDouble();
    final assessed = l.got != null && !l.absent;
    return GestureDetector(
      onTap: l.parts.isEmpty ? null : () => setState(() => open = !open),
      child: Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(l.subject, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5))),
            if (l.got != null) Text('${fmtMark(l.got)} / ${fmtMark(l.max)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
            Pill(l.grade, fg: assessed ? Brand.green : Brand.amber, bg: assessed ? Brand.greenTint : Brand.amberTint),
          ]),
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(99), child: Stack(children: [
            Container(height: 6, color: cs.surfaceContainerHighest),
            AnimatedFractionallySizedBox(duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic, widthFactor: go ? pct : 0, alignment: Alignment.centerLeft,
                child: Container(height: 6, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Brand.gold, Brand.crimson])))),
          ])),
          AnimatedSize(duration: const Duration(milliseconds: 220), alignment: Alignment.topCenter, child: !open ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 14, runSpacing: 6, children: [
              for (final p in l.parts) Text.rich(TextSpan(children: [
                TextSpan(text: '${p.$1} ', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                TextSpan(text: p.$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                TextSpan(text: ' /${p.$3}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ])),
            ]))),
        ]),
      ),
    );
  }
}
