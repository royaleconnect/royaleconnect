import 'staff/report_publish.dart';
import 'screens/part8_family.dart';
import 'staff/part8_pages.dart';
import 'staff/part8_fees.dart' show RecordPaymentPage, FeeDaySheetPage, ConcessionsPage;
import 'staff/staff_id_cards.dart' show StaffIdCardsPage;
import 'staff/school_rules.dart' show SchoolRulesPage;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'auth/login_screen.dart';
import 'auth/session.dart';
import 'screens/announcements_screen.dart';
import 'screens/diary_screen.dart';
import 'screens/fees_screen.dart';
import 'screens/home_screen.dart';
import 'screens/academics_screens.dart';
import 'screens/bus_screens.dart';
import 'screens/family_screens.dart';
import 'screens/messages_screen.dart';
import 'screens/pay_screen.dart';
import 'screens/placeholders.dart';
import 'screens/students_screen.dart';
import 'screens/verify_screen.dart';
import 'shell.dart';
import 'staff/albums_admin.dart' show StaffAlbumsScreen;
import 'staff/staff_screens_1.dart';
import 'staff/staff_screens_2.dart';
import 'staff/staff_calendar.dart';
import 'staff/staff_reports.dart';
import 'staff/school_setup.dart';
import 'screens/help_screen.dart';
import 'screens/toppers_screen.dart';
import 'screens/council_screen.dart';
import 'staff/council_admin.dart';
import 'staff/staff_shell.dart';
import 'staff/today_screen.dart';
import 'staff/students_page.dart';
import 'staff/new_sections.dart';
import 'staff/school_settings.dart';
import 'staff/toppers_admin.dart';
import 'staff/merged_pages.dart';
import 'screens/desk_screen.dart';
import 'staff/desk_admin.dart';
import 'screens/attendance_screen.dart';
import 'staff/attendance_page.dart';
import 'staff/bin_page.dart';
import 'widgets/hub_tabs.dart';
import 'screens/idcard_screen.dart';
import 'screens/houses_screen.dart';
import 'screens/thanks_screen.dart';
import 'screens/year_review_screen.dart';
import 'staff/houses_admin.dart';
import 'staff/thanks_wall.dart';
import 'staff/approvals_page.dart';
import 'staff/fees_office.dart' show StaffFeeReportsScreen;
import 'staff/office_reports.dart' show StrengthPage, LeavingCheckPage, NoticeReportPage, FeeDuesPage;
import 'staff/year_end.dart';
import 'staff/week_summary.dart';
import 'staff/id_cards_page.dart';
import 'staff/certificates_page.dart';
import 'staff/class_logins.dart';
import 'staff/transport_pins.dart';
import 'screens/privacy_screen.dart';
import 'screens/change_password_screen.dart';
import 'core/data3.dart' show appSettingsProvider;
import 'auth/crew_password_screen.dart';

/// Makes go_router re-run `redirect` whenever the session changes.
class _SessionListenable extends ChangeNotifier {
  _SessionListenable(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
    ref.listen(splashDoneProvider, (_, __) => notifyListeners());
    ref.listen(childPickedProvider, (_, __) => notifyListeners());
    ref.listen(appSettingsProvider, (_, __) => notifyListeners());
    ref.listen(lockProvider, (_, __) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _SessionListenable(ref);
  ref.onDispose(refresh.dispose);
  String? pending;   // a link the app was opened with (e.g. the payment return page), kept through the splash
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      final loc = state.matchedLocation;
      if (s.isLoading || !ref.read(splashDoneProvider)) {
        if (loc != '/splash' && loc != '/') pending ??= state.uri.toString();
        return '/splash';
      }
      // the public "scan to verify" page (QR on receipts and report cards) opens for anyone, signed in or not
      if (pending != null && (pending!.startsWith('/verify') || pending!.startsWith('/vote')) && loc == '/splash') { final p = pending; pending = null; return p; }
      if (loc == '/verify') return null;
      if (loc == '/vote') return null;      // the Student Council voting link opens for anyone who has it
      if (loc == '/privacy') return null;   // privacy policy opens for anyone (link on the sign-in page)
      if (pending != null && loc == '/splash' && s.value != null && s.value!.kind == 'student' && (s.value!.students.length < 2 || ref.read(childPickedProvider))) { final p = pending; pending = null; return p; }
      final open = loc == '/splash' || loc.startsWith('/login') || loc == '/staff-login';
      final session = s.value;
      if (session == null) return open ? null : (loc.startsWith('/staff') ? '/staff-login' : '/login');   // not signed in
      if (session.kind == 'crew') { if (session.mustChangePassword) return loc == '/driver/set-password' ? null : '/driver/set-password'; return loc == '/driver' ? null : '/driver'; }
      if (session.isStaff) {
        if (session.mustChangePassword) return loc == '/staff/set-password' ? null : '/staff/set-password';
        if (!loc.startsWith('/staff')) return '/staff';                   // staff live under /staff
        return staffRouteRedirect(session, ref.read(appSettingsProvider).value, loc);   // same rule as the menu
      }
      if (loc.startsWith('/staff')) return '/';                               // a family login never sees the panel
      if (session.mustChangePassword) return loc == '/set-password' ? null : '/set-password';
      if (session.students.length > 1 && (!ref.read(childPickedProvider) || session.activeStudentId == null)) return loc == '/students' || loc == '/login/add' ? null : '/students';
      if (open) return '/';                                           // signed in, leave the public pages
      // the school has locked the app for this child: fees pending (some pages stay open) or another reason (none do)
      return lockRedirect(ref.read(lockProvider).value?[session.active?.id], loc);
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/vote', builder: (_, st) => VoteLinkScreen(linkKey: st.uri.queryParameters['k'] ?? '')),
      GoRoute(path: '/locked', builder: (_, __) => const LockedScreen()),
      GoRoute(path: '/verify', builder: (_, st) => VerifyScreen(kind: st.uri.queryParameters.containsKey('p') ? 'p' : 'c', id: st.uri.queryParameters['p'] ?? st.uri.queryParameters['c'] ?? '')),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen(), routes: [
        GoRoute(path: 'add', builder: (_, __) => const LoginScreen(addSibling: true)),
      ]),
      GoRoute(path: '/set-password', builder: (_, __) => const SetPasswordScreen()),
      GoRoute(path: '/staff-login', builder: (_, __) => const StaffLoginScreen()),
      GoRoute(path: '/staff/set-password', builder: (_, __) => const StaffSetPasswordScreen()),
      ShellRoute(builder: (_, __, child) => StaffShell(child: child), routes: [
        GoRoute(path: '/staff', builder: (_, __) => const TodayScreen()),
        GoRoute(path: '/staff/messages', builder: (_, __) => const StaffMessagesScreen()),
        GoRoute(path: '/staff/announcements', builder: (_, __) => const StaffAnnouncementsScreen()),
        GoRoute(path: '/staff/diary', builder: (_, __) => const StaffDiaryScreen()),
        GoRoute(path: '/staff/leave', builder: (_, __) => const StaffLeaveScreen()),
        GoRoute(path: '/staff/exams', builder: (_, __) => const StaffExamsScreen()),
        GoRoute(path: '/staff/marks', onExit: (_, __) => marksCanLeave(), builder: (_, st) => StaffMarksScreen(examId: st.uri.queryParameters['exam'])),
        GoRoute(path: '/staff/attendance', builder: (_, __) => const StaffAttendanceScreen()),
        GoRoute(path: '/staff/bin', builder: (_, __) => const StaffPage(title: 'Bin', hub: Hub.schoolSetup, subtitle: 'Everything deleted in the last 30 days. Bring anything back with one tap.', body: BinPanel())),
        GoRoute(path: '/staff/star', builder: (_, __) => const StaffStarScreen()),
        GoRoute(path: '/staff/moments', builder: (_, __) => const StaffMomentsScreen()),
        GoRoute(path: '/staff/albums', builder: (_, st) => StaffAlbumsScreen(albumId: st.uri.queryParameters['id'])),
        GoRoute(path: '/staff/feedback', builder: (_, __) => const StaffFeedbackScreen()),
        GoRoute(path: '/staff/fees', builder: (_, __) => const StaffFeesScreen()),
        GoRoute(path: '/staff/fees/reports', builder: (_, __) => const StaffFeeReportsScreen()),
        GoRoute(path: '/staff/fees/dues', builder: (_, __) => const FeeDuesPage()),
        GoRoute(path: '/staff/strength', builder: (_, __) => const StrengthPage()),
        GoRoute(path: '/staff/leaving', builder: (_, __) => const LeavingCheckPage()),
        GoRoute(path: '/staff/announcements/report', builder: (_, __) => const NoticeReportPage()),
        GoRoute(path: '/staff/calendar', builder: (_, __) => const StaffCalendarScreen()),
        GoRoute(path: '/staff/reports', builder: (_, __) => const StaffReportsScreen()),
        GoRoute(path: '/staff/reports/publish', builder: (_, __) => const PublishReportCardsPage()),
        GoRoute(path: '/staff/transport', builder: (_, __) => const TransportPage()),
        GoRoute(path: '/staff/students', builder: (_, __) => const StudentsPage()),
        GoRoute(path: '/staff/class-logins', builder: (_, __) => const ClassLoginsScreen()),
        GoRoute(path: '/staff/bus-pins', builder: (_, __) => const BusPinsPage()),
        GoRoute(path: '/staff/id-cards', builder: (_, __) => const StaffIdCardsScreen()),
        GoRoute(path: '/staff/certificates', builder: (_, __) => const StaffCertificatesScreen()),
        GoRoute(path: '/staff/sections', builder: (_, __) => const NewSectionsScreen()),
        GoRoute(path: '/staff/settings', builder: (_, __) => const SchoolSettingsScreen()),
        GoRoute(path: '/staff/toppers', builder: (_, __) => const StaffToppersScreen()),
        GoRoute(path: '/staff/toppers/edit', builder: (_, __) => const ToppersAdminScreen()),
        GoRoute(path: '/staff/council', builder: (_, __) => const StaffCouncilScreen()),
        GoRoute(path: '/staff/council/manage', builder: (_, __) => const CouncilAdminScreen()),
        GoRoute(path: '/staff/houses', builder: (_, __) => const StaffHousesScreen()),
        GoRoute(path: '/staff/thanks', builder: (_, __) => const StaffThanksScreen()),
        GoRoute(path: '/staff/year-end', builder: (_, __) => const YearEndScreen()),
        GoRoute(path: '/staff/week', builder: (_, __) => const WeekSummaryScreen()),
        GoRoute(path: '/staff/approvals', builder: (_, __) => const StaffApprovalsScreen()),
        GoRoute(path: '/staff/users', builder: (_, __) => const StaffPeopleScreen()),
        GoRoute(path: '/staff/setup', builder: (_, __) => const SchoolSetupScreen()),
        GoRoute(path: '/staff/help', builder: (_, st) => HelpScreen(staff: true, page: st.uri.queryParameters['page'])),
        GoRoute(path: '/staff/me', builder: (_, __) => const StaffMeScreen()),
        GoRoute(path: '/staff/desk', builder: (_, __) => const StaffDeskScreen()),
        // Part 8
        GoRoute(path: '/staff/marks-status', builder: (_, __) => const ExamReportsPage(tab: 'status')),   // Marks entered is the first report
        GoRoute(path: '/staff/exam-reports', builder: (_, __) => const ExamReportsPage()),
        GoRoute(path: '/staff/promotion', builder: (_, __) => const PromotionPage()),
        GoRoute(path: '/staff/attendance/register', builder: (_, __) => const AttendanceRegisterPage()),
        GoRoute(path: '/staff/diary-check', builder: (_, __) => const DiaryCheckPage()),
        GoRoute(path: '/staff/fees/record', builder: (_, __) => const RecordPaymentPage()),
        GoRoute(path: '/staff/fees/day', builder: (_, __) => const FeeDaySheetPage()),
        GoRoute(path: '/staff/fees/concessions', builder: (_, __) => const ConcessionsPage()),
        GoRoute(path: '/staff/staff-ids', builder: (_, __) => const StaffIdCardsPage()),
        GoRoute(path: '/staff/rules', builder: (_, __) => const SchoolRulesPage()),
      ]),
      GoRoute(path: '/students', pageBuilder: (_, st) => _grow(st, const StudentsScreen())),
      GoRoute(path: '/settings', pageBuilder: (_, st) => _grow(st, const SettingsScreen())),
      GoRoute(path: '/driver/set-password', builder: (_, __) => const CrewSetPasswordScreen()),
      GoRoute(path: '/privacy', pageBuilder: (_, st) => _grow(st, const PrivacyScreen())),
      GoRoute(path: '/change-password', pageBuilder: (_, st) => _grow(st, const ChangePasswordScreen())),
      GoRoute(path: '/driver', pageBuilder: (_, st) => _grow(st, const DriverScreen())),
      // tiles & secondary pages
      GoRoute(path: '/timetable', pageBuilder: (_, st) => _grow(st, const TimetableScreen())),
      GoRoute(path: '/star', pageBuilder: (_, st) => _grow(st, const StarScreen())),
      GoRoute(path: '/gallery', pageBuilder: (_, st) => _grow(st, const GalleryScreen())),
      GoRoute(path: '/leave', pageBuilder: (_, st) => _grow(st, const LeaveScreen())),
      GoRoute(path: '/attendance', pageBuilder: (_, st) => _grow(st, const AttendanceScreen())),
      GoRoute(path: '/idcard', pageBuilder: (_, st) => _grow(st, const IdCardScreen())),
      GoRoute(path: '/exams', pageBuilder: (_, st) => _grow(st, const ExamsScreen())),
      GoRoute(path: '/calendar', pageBuilder: (_, st) => _grow(st, const CalendarScreen())),
      GoRoute(path: '/messages', pageBuilder: (_, st) => _grow(st, const MessagesScreen())),
      GoRoute(path: '/chat/:id', pageBuilder: (_, st) => _grow(st, ChatScreen(conversationId: st.pathParameters['id']!, title: st.extra as String?))),
      GoRoute(path: '/profile', pageBuilder: (_, st) => _grow(st, const ProfileScreen())),
      GoRoute(path: '/feedback', pageBuilder: (_, st) => _grow(st, const FeedbackScreen())),
      GoRoute(path: '/help', pageBuilder: (_, st) => _grow(st, const HelpScreen(staff: false))),
      GoRoute(path: '/toppers', pageBuilder: (_, st) => _grow(st, const ToppersScreen())),
      GoRoute(path: '/fame', pageBuilder: (_, st) => _grow(st, const ToppersScreen(tab: 2))),
      GoRoute(path: '/council', pageBuilder: (_, st) => _grow(st, const CouncilScreen())),
      GoRoute(path: '/houses', pageBuilder: (_, st) => _grow(st, const HousesScreen())),
      GoRoute(path: '/thanks', pageBuilder: (_, st) => _grow(st, const ThanksScreen())),
      GoRoute(path: '/year-review', pageBuilder: (_, st) => _grow(st, YearReviewScreen(studentId: st.uri.queryParameters['student']))),
      GoRoute(path: '/desk', pageBuilder: (_, st) => _grow(st, const DeskListScreen())),
      GoRoute(path: '/pay', pageBuilder: (_, st) => _grow(st, const PayScreen()), routes: [
        GoRoute(path: 'done', pageBuilder: (_, st) => _grow(st, ReceiptScreen(paymentId: st.uri.queryParameters['payment_id'] ?? ''))),   // return URL of the web payment link
      ]),
      GoRoute(path: '/receipts', pageBuilder: (_, st) => _grow(st, const ReceiptsScreen())),
      GoRoute(path: '/notice/:id', pageBuilder: (_, st) => _grow(st, NoticeScreen(id: st.pathParameters['id']!))),
      GoRoute(path: '/receipt/:id', pageBuilder: (_, st) => _grow(st, ReceiptScreen(paymentId: st.pathParameters['id']!))),
      // main shell with bottom tabs
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/fees', builder: (_, __) => const FeesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/diary', builder: (_, __) => const DiaryScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/announcements', builder: (_, __) => const AnnouncementsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/bus', builder: (_, __) => const BusScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/reports', builder: (_, __) => const ReportsScreen())]),
        ],
      ),
    ],
  );
});


/// Secondary pages grow gently into place (and shrink back): a soft zoom with a fade.
Page<void> _grow(GoRouterState st, Widget child) => CustomTransitionPage<void>(
      key: st.pageKey, child: child,
      transitionDuration: const Duration(milliseconds: 420), reverseTransitionDuration: const Duration(milliseconds: 320),
      transitionsBuilder: (context, a, b, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(opacity: c, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(c),
            child: SlideTransition(position: Tween(begin: const Offset(0, .025), end: Offset.zero).animate(c), child: child)));
      },
    );
