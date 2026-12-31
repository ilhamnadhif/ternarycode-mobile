import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/models/project_navigation.dart';
import 'package:ternarycode_mobile/screens/projects_screen.dart';
import 'package:ternarycode_mobile/services/companion_api.dart';
import 'package:ternarycode_mobile/services/notification_service.dart';
import 'package:ternarycode_mobile/services/storage_service.dart';
import 'package:ternarycode_mobile/state/app_controller.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';

CompanionPane pane(
  int id,
  String status, {
  bool? attention = true,
  bool child = false,
  int? parent,
  int project = 1,
  Map<String, dynamic>? chat,
}) => CompanionPane.fromJson({
  'id': id,
  'project_id': project,
  if (project != 1) 'parent_project_id': 1,
  'project_name': 'repo',
  'label': 'Codex',
  'task': 'Task $id',
  'profile': 'chatgpt$id',
  'status': status,
  'attention': attention,
  'read_only': child,
  'parent_pane': parent,
  'chat': chat,
});

const root = CompanionProject(
  id: 1,
  name: 'repo',
  branch: 'main',
  worktrees: [
    CompanionWorktree(
      id: 11,
      name: 'worker',
      branch: 'tc/worker',
      sessions: [
        CompanionSession(
          id: 'agent',
          title: 'Audit',
          agent: 'codex',
          livePane: 7,
        ),
      ],
    ),
    CompanionWorktree(id: 12, name: 'manual', branch: 'tc/manual'),
    CompanionWorktree(id: 13, name: 'inline', branch: 'tc/inline'),
  ],
);

class _Controller extends AppController {
  _Controller()
    : super(
        api: CompanionApi(),
        storage: InMemoryStorageService(),
        notifications: NoopNotificationService(),
      );
  List<CompanionProject> projects = const [root];
  List<CompanionPane> panes = [
    pane(1, 'running'),
    pane(2, 'done'),
    pane(3, 'needs_input'),
    pane(4, 'failed'),
    pane(5, 'done'),
  ];
  @override
  CompanionSnapshot get snapshot =>
      CompanionSnapshot(projects: projects, panes: panes);
  int? opened;
  @override
  void focusPane(int paneId) {
    opened = paneId;
  }

  @override
  Future<void> markSeen(CompanionPane result) async {
    panes = [
      for (final p in panes)
        if (p.id == result.id) p.copyWith(attention: false) else p,
    ];
    notifyListeners();
  }
}

Future<_Controller> _launch(WidgetTester t) async {
  final ctrl = _Controller();
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 844);
  addTearDown(t.view.reset);
  addTearDown(ctrl.dispose);
  await t.pumpWidget(
    MaterialApp(
      theme: SlateTheme.build(Brightness.dark),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) =>
              ProjectsScreen(controller: ctrl, onOpenHosts: () {}),
        ),
      ),
    ),
  );
  return ctrl;
}

void main() {
  test(
    'attention is authoritative for unread and seen failures, not history',
    () {
      expect(pane(1, 'done').signal, ProjectSignal.unread);
      expect(pane(1, 'done', attention: null).signal, isNull);
      expect(pane(1, 'done').copyWith(attention: false).signal, isNull);
      expect(pane(1, 'failed', attention: false).isUrgent, isFalse);
      expect(pane(1, 'failed', attention: null).isUrgent, isTrue);
      expect(pane(1, 'needs_input', attention: false).isUrgent, isTrue);
      expect(pane(1, 'rate_limited').signal, ProjectSignal.waiting);
    },
  );

  test(
    'inline jobs identified by session ID and exact branch, scoped per repository',
    () {
      final parent = pane(
        1,
        'running',
        chat: {
          'agents': [
            {'key': 'worker-7', 'native': false},
            {
              'key': 'worker-9',
              'branch': 'tc/inline',
              'workspace': 'Ruang kerja',
            },
            {'key': 'provider-a', 'native': true, 'branch': 'tc/manual'},
          ],
        },
      );
      final s = CompanionSnapshot(
        projects: const [
          root,
          CompanionProject(
            id: 2,
            name: 'other',
            worktrees: [
              CompanionWorktree(id: 99, name: 'inline', branch: 'tc/inline'),
            ],
          ),
        ],
        panes: [parent],
      ).forNavigation();
      expect(s.projects.first.worktrees.map((w) => w.id), [12]);
      expect(s.projects.last.worktrees.single.id, 99);
      expect(s.panes.single.chat?['agents'], hasLength(3));
      expect(root.worktrees, hasLength(3));
    },
  );

  test(
    'a writable branch is independent even with a parent; shared checkout keeps manual sessions',
    () {
      final s = CompanionSnapshot(
        projects: const [root],
        panes: [
          pane(
            1,
            'done',
            chat: {
              'agents': [
                {'key': 'worker-7', 'branch': 'tc/worker'},
              ],
            },
          ),
          pane(7, 'running', parent: 1, project: 11, child: true),
          pane(8, 'running', parent: 1, project: 11),
        ],
      ).forNavigation();
      expect(s.panes.map((p) => p.id), [1, 8]);
      expect(s.projects.single.worktrees.first.sessions, isEmpty);
      expect(s.panes.first.chat?['agents'], hasLength(1));
      expect(s.runningCount, 1);
    },
  );

  test(
    'child without task row appears in parent Agents only, terminal or orphan stays accessible',
    () {
      final child = pane(7, 'running', parent: 1, project: 11, child: true);
      final projected = CompanionSnapshot(
        projects: const [root],
        panes: [
          child,
          pane(1, 'active', chat: {}),
        ],
      ).forNavigation();
      expect(projected.panes.single.chat?['agents'].single['title'], 'Task 7');
      expect(projected.projects.single.worktrees.map((w) => w.id), [12, 13]);
      expect(
        CompanionSnapshot(
          panes: [child, pane(1, 'active')],
        ).forNavigation().panes,
        hasLength(2),
      );
      expect(
        CompanionSnapshot(panes: [child]).forNavigation().panes.single.readOnly,
        isTrue,
      );
    },
  );

  testWidgets(
    'shortcuts stay accessible above folded projects and navigate by exact ID',
    (t) async {
      final ctrl = await _launch(t);
      final dy =
          t.getTopLeft(find.text('Task 2')).dy -
          t.getTopLeft(find.text('Task 1')).dy;
      expect(dy, inInclusiveRange(46, 52));
      await t.tap(find.text('ACTIVE · 1'));
      await t.pump();
      expect(find.text('Task 1'), findsNothing);
      await t.tap(find.byTooltip('Running · 1'));
      expect(ctrl.opened, 1);
      await t.tap(find.byTooltip('Unread · 2'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      await t.pump();
      await t.tap(find.text('Task 5'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      await t.pump();
      expect(ctrl.opened, 5);
      await t.tap(find.byTooltip('Unread · 2'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      await t.pump();
      await t.tap(find.text('Mark all as read'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      await t.pump();
      expect(find.byTooltip('Unread · 2'), findsNothing);
      expect(find.byTooltip('Needs input · 1'), findsOneWidget);
      expect(find.byTooltip('Failed · 1'), findsOneWidget);
    },
  );

  testWidgets(
    'search reveals folded sessions and clearing restores the folder',
    (t) async {
      await _launch(t);
      await t.tap(find.bySemanticsLabel('repo').first);
      await t.pump();
      expect(find.text('Task 1'), findsNothing);
      await t.enterText(find.byType(TextField), 'Unread');
      await t.pump();
      expect(find.text('Task 2'), findsOneWidget);
      expect(find.text('Task 1'), findsNothing);
      await t.tap(find.byTooltip('Clear filter'));
      await t.pump();
      expect(find.text('Task 2'), findsNothing);
    },
  );

  testWidgets('active projects retain desktop order as urgency changes', (
    t,
  ) async {
    final ctrl = await _launch(t);
    ctrl.projects = const [
      CompanionProject(id: 1, name: 'zeta'),
      CompanionProject(id: 101, name: 'alpha'),
    ];
    ctrl.panes = [
      pane(1, 'active'),
      const CompanionPane(
        id: 2,
        projectId: 101,
        projectName: 'alpha',
        label: 'Task 2',
        status: 'failed',
        attention: true,
      ),
    ];
    ctrl.setProjectQuery(' ');
    await t.pump();
    expect(find.text('ACTIVE · 2'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Task 1')).dy,
      lessThan(t.getTopLeft(find.text('Task 2')).dy),
    );
  });

  testWidgets('small phone, large type, landscape keyboard and tablet', (
    t,
  ) async {
    await _launch(t);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in [
      const Size(320, 568),
      const Size(640, 360),
      const Size(800, 1100),
    ]) {
      t.view.physicalSize = size;
      t.view.viewInsets = FakeViewPadding(bottom: size.height < 400 ? 196 : 0);
      await t.pump();
      expect(t.takeException(), isNull);
    }
  });
}
