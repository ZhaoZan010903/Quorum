import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quorum_app/main.dart';
import 'package:quorum_app/models/quorum_models.dart';
import 'package:quorum_app/screens/settings_screen.dart';
import 'package:quorum_app/screens/workbench_screen.dart';
import 'package:quorum_app/state/quorum_store.dart';
import 'package:quorum_app/theme/quorum_theme.dart';
import 'package:quorum_app/widgets/ai_chan_registry.dart';
import 'package:quorum_app/widgets/ai_chan_theater.dart';
import 'package:quorum_app/widgets/emil_motion.dart';
import 'package:quorum_app/widgets/flowchart_canvas.dart';
import 'package:quorum_app/widgets/team_stage_canvas.dart';

void main() {
  testWidgets('QuorumSelect keeps uninstalled recipes collapsed behind expand toggle',
      (tester) async {
    String selected = 'agy';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (ctx, setState) => QuorumSelect<String>(
                value: selected,
                width: 220,
                options: const [
                  QuorumSelectOption(
                    value: 'agy',
                    label: 'Antigravity CLI (agy)',
                    group: '本机立即可用',
                    badge: '剩余 82%',
                  ),
                  QuorumSelectOption(
                    value: 'hermes',
                    label: 'Hermes Agent CLI',
                    group: '已安装但不可用',
                    badge: '未配置密钥',
                  ),
                  QuorumSelectOption(
                    value: 'aider',
                    label: 'Aider CLI',
                    group: '其他配方',
                    secondary: true,
                  ),
                ],
                onChanged: (v) => setState(() => selected = v),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Antigravity CLI (agy)'), findsOneWidget);
    await tester.tap(find.text('Antigravity CLI (agy)'));
    await tester.pumpAndSettle();

    // Primary installed items are shown; uninstalled secondary item stays tucked away
    expect(find.text('Hermes Agent CLI'), findsOneWidget);
    expect(find.text('Aider CLI'), findsNothing);
    expect(find.textContaining('展开未安装配方 (1)'), findsOneWidget);

    // Expanding reveals secondary items cleanly
    await tester.tap(find.textContaining('展开未安装配方 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Aider CLI'), findsOneWidget);
  });

  testWidgets('QuorumLogoMark and QuorumSegmentedControl render cleanly in both themes',
      (tester) async {
    int tab = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.dark),
        home: Scaffold(
          body: Column(
            children: [
              const QuorumLogoMark(size: 36),
              StatefulBuilder(
                builder: (ctx, setState) => QuorumSegmentedControl<int>(
                  value: tab,
                  items: const [
                    (value: 0, label: '全部'),
                    (value: 1, label: '运行中'),
                  ],
                  onChanged: (v) => setState(() => tab = v),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(QuorumLogoMark), findsOneWidget);
    await tester.tap(find.text('运行中'));
    await tester.pumpAndSettle();
    expect(tab, 1);
  });

  testWidgets('QuorumPluginPicker allows fine-grained per-role plugin selection',
      (tester) async {
    bool enabled = true;
    List<String> picked = [];
    const plugins = [
      PluginSummary(name: 'figma', kind: 'plugin', detail: 'Figma design'),
      PluginSummary(name: 'chrome-devtools-plugin', kind: 'mcp', detail: 'DevTools'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (ctx, setState) => QuorumPluginPicker(
                enabled: enabled,
                availablePlugins: plugins,
                selectedPlugins: picked,
                onChanged: (en, sel) => setState(() {
                  enabled = en;
                  picked = sel;
                }),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('插件 2'), findsOneWidget);
    await tester.tap(find.text('插件 2'));
    await tester.pumpAndSettle();

    expect(find.text('figma'), findsOneWidget);
    expect(find.text('chrome-devtools-plugin'), findsOneWidget);

    // Unchecking one plugin narrows selection to the remaining one
    await tester.tap(find.text('chrome-devtools-plugin'));
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    expect(picked, ['figma']);
    expect(find.text('插件 1/2'), findsOneWidget);
  });

  test('Rust backend JSON payloads deserialize cleanly into Dart models', () {
    final msg = WishMessage.fromJson({
      'id': 'wm-1',
      'phase': 'roundtable',
      'nodeId': 'rt_node',
      'round': 2,
      'speakerRole': '界面与交互',
      'speakerName': 'agy / gemini-4-neon · high',
      'replyTo': '@产品与架构',
      'content': '已对齐视觉边界',
      'dispatchedPrompt': '【岗位分工契约】...',
      'elapsedMs': 420,
    });
    expect(msg.nodeId, 'rt_node');
    expect(msg.roleTitle, '界面与交互');
    expect(msg.personaName, 'agy / gemini-4-neon · high');
    expect(msg.replyTo, '@产品与架构');
    expect(msg.dispatchedPrompt, contains('岗位分工契约'));

    final mod = WishModule.fromJson({
      'id': 'ui_shell',
      'title': '界面壳层',
      'ownerRole': 'designer',
      'assignReason': 'Leader 指定视觉与交互专员负责壳层实现',
      'workerPrompt': '请实现高颜值音乐播放器壳层 index.html 与 styles.css',
      'personaName': 'agy / gemini-4-neon',
      'materializedFiles': ['index.html'],
      'touchedFiles': ['css/styles.css'],
      'dependsOn': ['spec'],
      'dispatchedPrompt': 'module prompt',
    });
    expect(mod.ownerRole, 'designer');
    expect(mod.assignReason, 'Leader 指定视觉与交互专员负责壳层实现');
    expect(mod.workerPrompt, contains('高颜值音乐播放器壳层'));
    expect(mod.assignedName, 'agy / gemini-4-neon');
    expect(mod.writtenFiles, containsAll(['index.html', 'css/styles.css']));
    expect(mod.dependsOn, ['spec']);

    final savedWf = SavedWishWorkflow.fromJson({
      'id': 'uwf-1',
      'name': '音乐软件研发流',
      'description': '含圆桌原型审阅与双人联调',
      'nodes': [
        {
          'id': 'rt1',
          'name': '圆桌选型',
          'kind': 'roundtable',
          'pauseForReview': true,
          'participantRoles': ['pm', 'designer', 'coder'],
        },
        {
          'id': 'collab1',
          'name': '双人联调',
          'kind': 'agent_step',
          'participantRoles': ['designer', 'coder'],
          'workerPrompt': '双人接力联调音频与界面',
          'assignReason': '视觉与音频需要联动',
        }
      ],
    });
    expect(savedWf.name, '音乐软件研发流');
    expect(savedWf.nodes.length, 2);
    expect(savedWf.nodes.first.pauseForReview, isTrue);
    expect(savedWf.nodes.last.participantRoles, ['designer', 'coder']);
    expect(savedWf.nodes.last.workerPrompt, contains('双人接力'));
    expect(savedWf.nodes.last.assignReason, contains('联动'));

    final wishRun = WishRun.fromJson({
      'id': 'w-auto-1',
      'title': '音乐软件',
      'wishPrompt': '制作一款音乐软件',
      'status': 'failed',
      'workflowMode': 'leader_auto',
      'workflowName': '音乐软件定制流',
      'workflowRationale': 'Leader 按成员能力动态划分圆桌、开发与双人联调',
    });
    expect(wishRun.workflowMode, 'leader_auto');
    expect(wishRun.workflowName, '音乐软件定制流');
    expect(wishRun.workflowRationale, contains('按成员能力'));

    final leader = WishTeamMember.fromJson({
      'roleKey': 'pm',
      'roleTitle': 'Leader · 总控架构',
      'providerId': 'agy',
      'isLeader': true,
      'responsibility': '拆解任务并派工',
    });
    expect(leader.isLeader, isTrue);
    expect(leader.toJson()['isLeader'], isTrue);

    final cliProv = AgentProvider.fromJson({
      'id': 'agy',
      'name': 'Antigravity CLI (agy)',
      'protocol': 'cli',
      'available': true,
      'usable': true,
      'onlineStatus': 'online',
      'version': '2.1.0',
    });
    expect(cliProv.isCli, isTrue);
    expect(cliProv.isHttpApi, isFalse);

    final httpProv = AgentProvider.fromJson({
      'id': 'deepseek-http',
      'name': 'DeepSeek HTTP API',
      'protocol': 'openai_http',
      'available': false,
      'usable': false,
      'onlineStatus': 'unconfigured',
      'version': '',
      'http': {
        'baseUrl': 'https://api.deepseek.com/v1',
        'apiKey': '',
        'apiKeyEnv': 'DEEPSEEK_API_KEY',
      },
      'defaultModel': 'deepseek-reasoner',
    });
    expect(httpProv.isCli, isFalse);
    expect(httpProv.isHttpApi, isTrue);
    expect(httpProv.version, isEmpty);
    expect(httpProv.httpBaseUrl, 'https://api.deepseek.com/v1');
    expect(httpProv.httpApiKeyEnv, 'DEEPSEEK_API_KEY');

    final savedTeam = SavedTeam.fromJson({
      'id': 'team-1',
      'name': '团队 1 · 全栈精锐 4 人组',
      'description': '含架构 Leader、前端、后端与 QA',
      'members': [
        {
          'roleKey': 'pm',
          'roleTitle': 'Leader · 总控架构',
          'providerId': 'agy',
          'isLeader': true,
        },
        {
          'roleKey': 'fe',
          'roleTitle': '前端界面工程',
          'providerId': 'agy',
          'isLeader': false,
        },
      ],
    });
    expect(savedTeam.name, '团队 1 · 全栈精锐 4 人组');
    expect(savedTeam.leader?.roleKey, 'pm');
    expect(savedTeam.members.length, 2);

    final wfNode = WishWorkflowNode.fromJson({
      'id': 'verify_1',
      'name': '质量检验与回环',
      'kind': 'verify_gate',
      'enabled': true,
      'dependsOn': ['fe_dev', 'be_dev'],
      'granularity': 'fine',
      'leaderAuthoredPrompt': true,
      'assigneeRole': 'qa',
      'runStaticChecks': true,
      'useAiJudge': true,
      'minScore': 90,
      'failStrategy': 'goto_node',
      'gotoNodeId': 'dev',
      'maxLoops': 3,
    });
    expect(wfNode.kind, 'verify_gate');
    expect(wfNode.dependsOn, ['fe_dev', 'be_dev']);
    expect(wfNode.granularity, 'fine');
    expect(wfNode.leaderAuthoredPrompt, isTrue);
    expect(wfNode.minScore, 90);
    expect(wfNode.failStrategy, 'goto_node');
    expect(wfNode.gotoNodeId, 'dev');
    expect(wfNode.toJson()['maxLoops'], 3);
    expect(wfNode.toJson()['dependsOn'], ['fe_dev', 'be_dev']);

    final wfRun = WishWorkflowNodeRun.fromJson({
      'nodeId': 'verify_1',
      'nodeName': '质量检验与回环',
      'kind': 'verify_gate',
      'status': 'looping',
      'attempts': 2,
      'score': 78,
      'verdict': '78 分未达标',
      'routedTo': '回跳至「并行模块开发」重做（第 1 轮）',
    });
    expect(wfRun.status, 'looping');
    expect(wfRun.score, 78);
    expect(wfRun.routedTo, contains('并行模块开发'));

    final qa = WishQaRound.fromJson({
      'round': 1,
      'passed': false,
      'score': 72,
      'summary': '发现 1 处引用缺失',
      'qaPersonaName': 'agy / claude-opus-5-5',
      'issues': [
        {
          'severity': 'critical',
          'file': 'index.html',
          'description': '缺少入口脚本',
          'fixHint': '补齐 js/app.js',
        }
      ],
      'fixSummary': '已补齐脚本',
    });
    expect(qa.score, 72);
    expect(qa.issues.length, 1);
    expect(qa.issues.first.file, 'index.html');
    expect(qa.fixSummary, '已补齐脚本');

    final file = DeliverableFile.fromJson({
      'path': 'src/main.js',
      'sizeBytes': 2048,
      'ext': 'js',
    });
    expect(file.relPath, 'src/main.js');
    expect(file.bytes, 2048);

    final git = GitStatusInfo.fromJson({
      'isRepo': true,
      'branch': 'main',
      'clean': false,
      'summary': '1 个文件变更',
      'changedFiles': ['src/app.rs'],
      'fileDiffs': [
        {
          'path': 'src/app.rs',
          'status': 'M',
          'staged': true,
          'added': 12,
          'removed': 3,
          'diff': '+fn ok() {}',
        }
      ],
    });
    expect(git.changedFiles.length, 1);
    expect(git.changedFiles.first.path, 'src/app.rs');
    expect(git.changedFiles.first.insertions, 12);
    expect(git.changedFiles.first.deletions, 3);
    expect(git.changedFiles.first.diff, '+fn ok() {}');
  });

  testWidgets(
      'WorkbenchScreen & ConnectionsScreen render with zero overflow at 1050x800 and support interactive node editing',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1050, 800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final store = QuorumStore()
      ..booting = false
      ..projects = const [
        Project(id: 'p1', name: 'music-app', path: r'D:\GeminiProject\plug-in'),
      ]
      ..activeProjectId = 'p1'
      ..providers = const [
        AgentProvider(
          id: 'agy',
          name: 'Antigravity CLI (agy)',
          protocol: 'cli',
          available: true,
          usable: true,
          onlineStatus: 'online',
          defaultModel: 'gemini-4-neon',
          models: [
            ModelOption(
              slug: 'gemini-4-neon',
              displayName: 'Gemini 4 Neon',
              defaultEffort: 'high',
              supportedEfforts: ['low', 'medium', 'high'],
            ),
          ],
        ),
        AgentProvider(
          id: 'deepseek-http',
          name: 'DeepSeek HTTP API',
          protocol: 'openai_http',
          available: false,
          usable: false,
          onlineStatus: 'unconfigured',
          defaultModel: 'deepseek-reasoner',
          rawJson: {
            'http': {
              'baseUrl': 'https://api.deepseek.com/v1',
              'apiKeyEnv': 'DEEPSEEK_API_KEY',
            },
          },
        ),
      ]
      ..buildDraftTeam = [
        WishTeamMember(
          roleKey: 'pm',
          roleTitle: 'Leader · 总控架构',
          isLeader: true,
          providerId: 'agy',
          model: 'gemini-4-neon',
          effort: 'high',
          permissionMode: 'read-only',
          responsibility: '拆解需求并分配并行任务',
        ),
        WishTeamMember(
          roleKey: 'coder',
          roleTitle: '核心代码开发',
          isLeader: false,
          providerId: 'agy',
          model: 'gemini-4-neon',
          effort: 'high',
          permissionMode: 'workspace-write',
          responsibility: '负责业务逻辑与模块实现',
        ),
        WishTeamMember(
          roleKey: 'qa',
          roleTitle: '测试与验收',
          isLeader: false,
          providerId: 'agy',
          model: 'gemini-4-neon',
          effort: 'high',
          permissionMode: 'read-only',
          responsibility: '执行质量校验并给出修复建议',
        ),
      ]
      ..buildDraftNodes = [
        WishWorkflowNode(
          id: 'roundtable',
          name: '圆桌共议',
          kind: 'roundtable',
          granularity: 'coarse',
          participantRoles: ['pm', 'coder', 'qa'],
          synthesizerRole: 'pm',
          consensusMode: 'unanimous',
          maxRounds: 4,
        ),
        WishWorkflowNode(
          id: 'fe_dev',
          name: '前端并行开发',
          kind: 'agent_step',
          dependsOn: ['roundtable'],
          granularity: 'standard',
          leaderAuthoredPrompt: true,
          assigneeRole: 'coder',
          participantRoles: ['coder'],
        ),
        WishWorkflowNode(
          id: 'be_dev',
          name: '后端并行开发',
          kind: 'agent_step',
          dependsOn: ['roundtable'],
          granularity: 'standard',
          leaderAuthoredPrompt: true,
          assigneeRole: 'coder',
          participantRoles: ['coder'],
        ),
        WishWorkflowNode(
          id: 'verify',
          name: '质量检验与回环',
          kind: 'verify_gate',
          dependsOn: ['fe_dev', 'be_dev'],
          granularity: 'fine',
          assigneeRole: 'qa',
          minScore: 85,
          failStrategy: 'by_owner',
          fixRole: 'coder',
          gotoNodeId: 'fe_dev',
          maxLoops: 2,
        ),
      ]
      ..savedTeams = [
        SavedTeam(
          id: 'team-1',
          name: '团队 1 · 全栈精锐组',
          description: '标准 3 人全栈编队',
          members: [
            WishTeamMember(
              roleKey: 'pm',
              roleTitle: 'Leader · 总控架构',
              isLeader: true,
              providerId: 'agy',
              model: 'gemini-4-neon',
              effort: 'high',
              permissionMode: 'read-only',
              responsibility: '拆解需求并分配并行任务',
            ),
            WishTeamMember(
              roleKey: 'coder',
              roleTitle: '核心代码开发',
              isLeader: false,
              providerId: 'agy',
              model: 'gemini-4-neon',
              effort: 'high',
              permissionMode: 'workspace-write',
              responsibility: '负责业务逻辑与模块实现',
            ),
            WishTeamMember(
              roleKey: 'qa',
              roleTitle: '测试与验收',
              isLeader: false,
              providerId: 'agy',
              model: 'gemini-4-neon',
              effort: 'high',
              permissionMode: 'read-only',
              responsibility: '执行质量校验并给出修复建议',
            ),
          ],
        ),
        SavedTeam(
          id: 'team-2',
          name: '团队 2 · 极速突击队',
          description: '2 人快速出原型',
          members: [
            WishTeamMember(
              roleKey: 'pm',
              roleTitle: 'Leader · 架构师',
              isLeader: true,
              providerId: 'agy',
              model: 'gemini-4-neon',
              effort: 'high',
              permissionMode: 'read-only',
              responsibility: '把控方向与收口',
            ),
            WishTeamMember(
              roleKey: 'coder',
              roleTitle: '全栈突击手',
              isLeader: false,
              providerId: 'agy',
              model: 'gemini-4-neon',
              effort: 'high',
              permissionMode: 'workspace-write',
              responsibility: '端到端开发交付',
            ),
          ],
        ),
      ]
      ..activeTeamId = 'team-1'
      ..savedWishWorkflows = [
        SavedWishWorkflow(
          id: 'uwf-music',
          name: '音乐软件研发流',
          description: '圆桌选型 + 双人联调',
          nodes: [
            WishWorkflowNode(
              id: 'rt_music',
              name: '圆桌选型与原型',
              kind: 'roundtable',
              participantRoles: ['pm', 'coder'],
              synthesizerRole: 'pm',
              pauseForReview: true,
            ),
          ],
        ),
      ]
      ..selectedDraftNodeId = 'roundtable';

    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: store,
          builder: (ctx, _) => QuorumShell(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Clean distraction-free Workbench home at 1050x800 with top-level rail: 工作台 -> 工作流 -> 团队
    expect(find.text('工作台'), findsWidgets);
    expect(find.text('工作流'), findsOneWidget);
    expect(find.text('团队'), findsWidgets);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('对话'), findsNothing);
    expect(find.text('新建圆桌'), findsNothing);
    expect(find.text('描述你想构建的软件'), findsOneWidget);
    expect(find.text('Leader 自主规划'), findsWidgets);
    expect(find.text('全自动只交成果'), findsOneWidget);
    expect(find.text('开始构建'), findsOneWidget);
    expect(find.text('自建工作流'), findsOneWidget);
    expect(find.text('角色配置'), findsOneWidget);
    expect(find.text('判定条件'), findsNothing);

    // 2. Click `自建工作流` -> jumps directly to full-width WorkflowStudioScreen under Workbench rail!
    await tester.tap(find.text('自建工作流'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkflowStudioScreen), findsOneWidget);
    expect(find.byType(QuorumFlowchartCanvas), findsOneWidget);
    expect(find.text('+ 新建自定义节点'), findsOneWidget);
    expect(find.text('新增节点'), findsOneWidget);
    expect(find.text('另存为新工作流'), findsOneWidget);
    expect(find.text('圆桌共议'), findsWidgets);
    expect(find.text('前端并行开发'), findsWidgets);
    expect(find.text('后端并行开发'), findsWidgets);
    expect(find.text('质量检验与回环'), findsWidgets);
    expect(find.text('上游连线（相同上游将同步并行）'), findsOneWidget);
    expect(find.text('节点颗粒度'), findsOneWidget);

    // 3. Scroll & tap verify_gate node -> judge criteria & fail routing inspector appear cleanly
    await tester.ensureVisible(find.text('质量检验与回环').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('质量检验与回环').first);
    await tester.pumpAndSettle();
    expect(find.text('判定条件'), findsOneWidget);
    expect(find.text('不通过处理'), findsOneWidget);

    // 4. Freely add custom nodes via 1-click palette, parallel branch, duplication & custom creator
    await tester.ensureVisible(find.text('+ 专员协作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 专员协作'));
    await tester.pumpAndSettle();
    expect(store.buildDraftNodes.length, 5);
    expect(find.text('参与成员（可多选同节点协作）'), findsOneWidget);

    await tester.ensureVisible(find.text('+ 独立并行起点'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 独立并行起点'));
    await tester.pumpAndSettle();
    expect(store.buildDraftNodes.length, 6);
    expect(store.buildDraftNodes.last.dependsOn, isEmpty);

    store.addCustomWorkflowNode(
      name: '性能与安全压测',
      kind: 'verify_gate',
      dependsOn: [store.buildDraftNodes.last.id],
      granularity: 'fine',
    );
    await tester.pumpAndSettle();
    expect(store.buildDraftNodes.length, 7);
    expect(find.text('性能与安全压测'), findsWidgets);

    // 5. Switch to standalone Teams tab directly on the left rail -> verify CC-haha Spatial Stage + Orca Inspector
    await tester.tap(find.text('团队').first);
    await tester.pumpAndSettle();
    expect(find.byType(TeamStudioScreen), findsOneWidget);
    expect(find.byType(TeamStageCanvas), findsOneWidget);
    expect(find.text('团队 1 · 全栈精锐组'), findsOneWidget);
    expect(find.text('团队 2 · 极速突击队'), findsOneWidget);
    expect(find.text('LEADER'), findsWidgets);
    expect(find.text('身份与接入模型'), findsOneWidget);
    expect(find.text('混编多模型'), findsOneWidget);
    // All 3 members in team-1 run gemini-4-neon -> MUST faithfully show Gemini 娘 (NEVER GPT/DeepSeek!)
    expect(find.text('Gemini 娘'), findsWidgets);
    expect(find.text('GPT 白龙娘'), findsNothing);
    expect(find.text('DeepSeek 鲸鱼娘'), findsNothing);

    await tester.tap(find.text('团队 2 · 极速突击队'));
    await tester.pumpAndSettle();
    expect(store.activeTeamId, 'team-2');
    expect(store.buildDraftTeam.length, 2);
    // Tap worker card on spatial canvas -> right Orca inspector switches to that worker
    await tester.tap(find.text('全栈突击手').first);
    await tester.pumpAndSettle();
    expect(find.text('设为 Leader'), findsOneWidget);

    // 6. Switch to Settings on the left rail -> clean infrastructure tabs (本地 CLI / 模型 API / 常规与外观)
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Antigravity CLI (agy)'), findsOneWidget);

    await tester.tap(find.textContaining('模型 API').first);
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek HTTP API'), findsOneWidget);

    await tester.tap(find.text('常规与外观').first);
    await tester.pumpAndSettle();
    expect(find.text('界面外观'), findsOneWidget);
    expect(find.text('AI 娘立绘剧场模式'), findsOneWidget);
    expect(find.textContaining('lmy414/ai-chan-sheets'), findsOneWidget);

    // 7. 1-click Back to Workbench and verify Ant Design X Welcome/Prompts + Live Run Monitor
    await tester.tap(find.text('返回工作台'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkbenchScreen), findsOneWidget);
    expect(find.text('灵感模板 · 点击一键填入需求'), findsOneWidget);

    store.wishes = [
      WishRun(
        id: 'w-live-1',
        title: '高颜值音乐播放器',
        wishPrompt: '制作一款音乐软件',
        status: 'failed',
        workflowMode: 'leader_auto',
        workflowName: '音乐软件定制流',
        workflowRationale: '由 Leader 按成员能力动态划分：先圆桌定案再派工联调',
        team: store.buildDraftTeam,
        workflowNodes: [
          WishWorkflowNode(
            id: 'rt_auto',
            name: '圆桌定案与契约',
            kind: 'roundtable',
            participantRoles: ['pm', 'coder'],
          ),
          WishWorkflowNode(
            id: 'plan_auto',
            name: 'Leader 拆解派工',
            kind: 'leader_plan',
            assigneeRole: 'pm',
          ),
        ],
        nodeRuns: const [
          WishWorkflowNodeRun(
            nodeId: 'rt_auto',
            nodeName: '圆桌定案与契约',
            kind: 'roundtable',
            status: 'passed',
            verdict: '🟢 全员亮绿灯（2/2）· Leader 已终局拍板',
          ),
          WishWorkflowNodeRun(
            nodeId: 'plan_auto',
            nodeName: 'Leader 拆解派工',
            kind: 'leader_plan',
            status: 'failed',
          ),
        ],
        messages: [
          WishMessage(
            id: 'm-1',
            phase: 'roundtable',
            nodeId: 'rt_auto',
            round: 2,
            kind: 'critique',
            roleTitle: '核心代码开发',
            personaName: 'agy / gemini-4-neon',
            content: '[GREEN] 亮绿灯同意方案，确认音频引擎接口边界。',
          ),
          WishMessage(
            id: 'm-2',
            phase: 'roundtable',
            nodeId: 'rt_auto',
            round: 3,
            kind: 'consensus',
            roleTitle: 'Leader · 架构师',
            personaName: 'agy / gemini-4-neon',
            content: '## 终局拍板总结\n1. 锁定目录结构\n2. 确认无冲突接口契约',
          ),
        ],
        modules: [
          WishModule(
            id: 'audio_core',
            title: '音频核心引擎',
            ownerRole: 'coder',
            assignReason: '核心开发擅长 Web Audio 状态管理',
            workerPrompt: '请基于 Web Audio API 实现播放、暂停与实时频谱分析。',
            status: 'pending',
          ),
        ],
      ),
    ];
    store.openBuild('w-live-1');
    await tester.pumpAndSettle();
    expect(find.textContaining('Leader 流程编排依据'), findsOneWidget);
    expect(find.text('从断点重试'), findsOneWidget);
    // Default AI-chan Theater mode renders the Visual-Novel Roundtable Stage + CC-haha feed filters
    expect(find.byType(AiChanRoundtableStage), findsOneWidget);
    expect(find.text('AI 娘圆桌剧场 · 绿灯表决台'), findsOneWidget);
    expect(find.text('✦ Leader 终局总结与工程契约'), findsOneWidget);
    expect(find.text('🟢 亮绿灯 · 同意定案'), findsOneWidget);
    expect(find.text('全部 (2)'), findsOneWidget);
    expect(find.text('🟢 绿灯表决'), findsOneWidget);
    expect(find.text('✦ Leader 拍板'), findsOneWidget);

    // Filter feed to Leader charter only, then reset to All
    await tester.ensureVisible(find.text('✦ Leader 拍板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('✦ Leader 拍板'));
    await tester.pumpAndSettle();
    expect(find.text('当前显示 1 / 2 条'), findsOneWidget);
    expect(find.text('✦ Leader 终局总结与工程契约'), findsOneWidget);
    await tester.tap(find.text('全部 (2)'));
    await tester.pumpAndSettle();

    // 1-click Topbar toggle: AI娘剧场 -> 极简模式 (compact Orca-style Green Light Board)
    await tester.tap(find.text('AI娘剧场'));
    await tester.pumpAndSettle();
    expect(store.aiChanTheaterMode, isFalse);
    expect(find.text('极简模式'), findsOneWidget);
    expect(find.byType(AiChanRoundtableStage), findsNothing);
    expect(find.text('圆桌绿灯表决台'), findsOneWidget);

    // Toggle back to AI娘剧场
    await tester.tap(find.text('极简模式'));
    await tester.pumpAndSettle();
    expect(store.aiChanTheaterMode, isTrue);
    expect(find.byType(AiChanRoundtableStage), findsOneWidget);

    // Switch to Ant Design X ThoughtChain tab and click Leader Plan node
    await tester.tap(find.textContaining('思维链'));
    await tester.pumpAndSettle();
    expect(find.byType(QuorumThoughtChain), findsOneWidget);
    await tester.tap(find.textContaining('02 · Leader 拆解派工'));
    await tester.pumpAndSettle();
    expect(find.text('Leader 编写的 Worker 专属提示词'), findsOneWidget);
    expect(find.text('编辑提示词'), findsOneWidget);

    // Flush toast & project-config debounce timers cleanly before teardown
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'QuorumThinkingIndicator animates smoothly and respects reduced motion',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.light),
        home: const Scaffold(
          body: Center(
            child: QuorumThinkingIndicator(
              label: 'Leader · 总控架构 正在深度思考并组织输出...',
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Leader · 总控架构 正在深度思考并组织输出...'), findsOneWidget);

    // Reduced-motion mode renders calmly with zero animation crashes
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: buildQuorumTheme(Brightness.dark),
          home: const Scaffold(
            body: Center(
              child: QuorumThinkingIndicator(label: '思考输出中...'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('思考输出中...'), findsOneWidget);
  });

  testWidgets(
      'AiChanRegistry resolves all 8 model families and AiChanRoundtableStage animates live flights',
      (tester) async {
    expect(AiChanRegistry.matchByHint('claude-opus-4-6')?.key, 'claude');
    expect(AiChanRegistry.matchByHint('gemini-4-neon')?.key, 'gemini');
    expect(AiChanRegistry.matchByHint('gpt-5.4')?.key, 'gpt');
    expect(AiChanRegistry.matchByHint('deepseek-reasoner')?.key, 'deepseek');
    expect(AiChanRegistry.matchByHint('grok-3')?.key, 'grok');
    expect(AiChanRegistry.matchByHint('qwen3-coder')?.key, 'qwen');
    expect(AiChanRegistry.matchByHint('glm-4.5')?.key, 'glm');
    expect(AiChanRegistry.matchByHint('kimi-k2')?.key, 'kimi');
    // Strict honest-match regression: same-model teammates NEVER get mislabeled as another AI brand!
    final allGeminiTeam = [
      WishTeamMember(
          roleKey: 'pm',
          roleTitle: 'Leader · 总控架构',
          isLeader: true,
          providerId: 'agy',
          model: 'gemini-4-neon'),
      WishTeamMember(
          roleKey: 'coder',
          roleTitle: '核心代码开发',
          providerId: 'agy',
          model: 'gemini-4-neon'),
      WishTeamMember(
          roleKey: 'qa',
          roleTitle: '测试与验收',
          providerId: 'agy',
          model: 'gemini-4-neon'),
    ];
    for (final m in allGeminiTeam) {
      expect(AiChanRegistry.forMember(m, team: allGeminiTeam).key, 'gemini');
    }
    expect(AiChanRegistry.formatLeaderTitle('Leader · 总控架构'), 'Leader · 总控架构');
    expect(AiChanRegistry.formatLeaderTitle('架构师'), 'Leader · 架构师');

    // Verify rich 8-expression automatic mood inference by state & content
    expect(AiChanRegistry.inferMood(stance: 'green'), AiChanMood.happy);
    expect(AiChanRegistry.inferMood(stance: 'object'), AiChanMood.pout);
    expect(AiChanRegistry.inferMood(stance: 'amend'), AiChanMood.shy);
    expect(AiChanRegistry.inferMood(stance: 'error'), AiChanMood.sad);
    expect(AiChanRegistry.inferMood(stance: 'thinking'), AiChanMood.serious);
    expect(
      AiChanRegistry.inferMood(
          stance: 'proposal', content: '核心隐患：AudioContext 存在自动播放阻塞风险'),
      AiChanMood.surprised,
    );
    expect(
      AiChanRegistry.inferMood(stance: 'proposal', content: '收到，赞同这个接口划分'),
      AiChanMood.smile,
    );
    expect(
      AiChanRegistry.inferMood(stance: 'waiting', isMentioned: true),
      AiChanMood.surprised,
    );

    final team = [
      WishTeamMember(
        roleKey: 'pm',
        roleTitle: 'Leader · 总控架构',
        isLeader: true,
        providerId: 'agy',
        model: 'claude-opus-4-6',
      ),
      WishTeamMember(
        roleKey: 'ui',
        roleTitle: '界面与交互',
        isLeader: false,
        providerId: 'agy',
        model: 'gemini-4-neon',
      ),
      WishTeamMember(
        roleKey: 'coder',
        roleTitle: '核心代码开发',
        isLeader: false,
        providerId: 'codex',
        model: 'gpt-5.4',
      ),
    ];
    String selected = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuorumTheme(Brightness.dark),
        home: Scaffold(
          body: SizedBox(
            width: 780,
            child: StatefulBuilder(
              builder: (ctx, setState) => AiChanRoundtableStage(
                members: team,
                allTeam: team,
                messages: [
                  WishMessage(
                    id: 'm-rt-1',
                    phase: 'roundtable',
                    round: 1,
                    kind: 'proposal',
                    roleTitle: '界面与交互',
                    replyTo: 'Leader · 总控架构',
                    content: '提案：采用圆桌立绘舞台与低噪点轨道视觉语言。',
                  ),
                ],
                runStatus: 'running',
                selectedRoleTitle: selected,
                onSelectRole: (r) => setState(() => selected = r),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('AI 娘圆桌剧场 · 绿灯表决台'), findsOneWidget);
    expect(find.text('Claude 娘'), findsOneWidget);
    expect(find.text('Gemini 娘'), findsOneWidget);
    expect(find.text('GPT 白龙娘'), findsOneWidget);
  });
}
