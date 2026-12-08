import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';
import 'emil_motion.dart';

/// Orca-inspired Resizable Right Engineering Drawer:
/// 原始流 | 本地终端 | Git 变更 (+ 批注回发 AI) | Worktrees 沙箱 | AGENTS.md
class EngineeringDrawer extends StatefulWidget {
  const EngineeringDrawer({super.key, required this.store});

  final QuorumStore store;

  @override
  State<EngineeringDrawer> createState() => _EngineeringDrawerState();
}

class _EngineeringDrawerState extends State<EngineeringDrawer> {
  final TextEditingController _shellCtrl = TextEditingController();
  final TextEditingController _diffNoteCtrl = TextEditingController();
  final TextEditingController _commitCtrl = TextEditingController();
  final TextEditingController _wtLabelCtrl = TextEditingController();
  final TextEditingController _specCtrl = TextEditingController();
  int _histIdx = -1;
  String _lastSyncedSpec = '';
  String _selectedDiffFile = '';

  @override
  void dispose() {
    _shellCtrl.dispose();
    _diffNoteCtrl.dispose();
    _commitCtrl.dispose();
    _wtLabelCtrl.dispose();
    _specCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final c = context.qc;

    if (s.specText != _lastSyncedSpec) {
      _lastSyncedSpec = s.specText;
      _specCtrl.text = s.specText;
    }

    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: reduce ? Duration.zero : QuorumMotion.drawerDuration,
      curve: QuorumMotion.drawer,
      width: s.drawerOpen ? s.drawerWidth : 0,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: c.bgSurface,
        border: s.drawerOpen
            ? Border(left: BorderSide(color: c.border))
            : null,
      ),
      child: OverflowBox(
        maxWidth: s.drawerWidth,
        minWidth: s.drawerWidth,
        alignment: Alignment.topLeft,
        child: Row(
          children: [
            // 1:1 Pointer drag resizer
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) =>
                    s.resizeDrawer(s.drawerWidth - d.delta.dx),
                child: Container(
                  width: 5,
                  color: Colors.transparent,
                ),
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  _buildTabHeader(c, s),
                  Divider(height: 1, color: c.border),
                  Expanded(child: _buildBody(c, s)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabHeader(QuorumColors c, QuorumStore s) {
    const tabs = <(DrawerTab, String)>[
      (DrawerTab.logs, '原始流'),
      (DrawerTab.shell, '终端'),
      (DrawerTab.diff, 'Git 变更'),
      (DrawerTab.worktrees, 'Worktrees'),
      (DrawerTab.spec, 'AGENTS.md'),
    ];
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: tabs.map((t) {
                  final active = s.drawerTab == t.$1;
                  return QuorumPressable(
                    onTap: () => s.openDrawer(t.$1),
                    scaleDown: 0.98,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: active ? c.textPrimary : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        t.$2,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.w500,
                          color: active ? c.textPrimary : c.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          QuorumPressable(
            onTap: () => s.toggleDrawer(),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.close_rounded, size: 16, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(QuorumColors c, QuorumStore s) {
    switch (s.drawerTab) {
      case DrawerTab.logs:
        return _buildLogsTab(c, s);
      case DrawerTab.shell:
        return _buildShellTab(c, s);
      case DrawerTab.diff:
        return _buildDiffTab(c, s);
      case DrawerTab.worktrees:
        return _buildWorktreesTab(c, s);
      case DrawerTab.spec:
        return _buildSpecTab(c, s);
    }
  }

  Widget _buildLogsTab(QuorumColors c, QuorumStore s) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Text('CLI / HTTP 实时原始输出流',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
              const Spacer(),
              QuorumButton(
                label: '复制',
                compact: true,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: s.rawLogText));
                  s.showToast('已复制原始日志', '', 'info');
                },
              ),
              const SizedBox(width: 6),
              QuorumButton(
                label: '清空',
                compact: true,
                onTap: () {
                  s.rawLogText = '';
                  s.showToast('已清空原始流', '', 'info');
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.terminalBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  s.rawLogText.isEmpty ? '等待任务输出...' : s.rawLogText,
                  style: kMonoStyle.copyWith(
                    fontSize: 11.5,
                    height: 1.5,
                    color: c.terminalFg,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShellTab(QuorumColors c, QuorumStore s) {
    void runCmd() {
      final cmd = _shellCtrl.text.trim();
      if (cmd.isEmpty) return;
      _shellCtrl.clear();
      _histIdx = -1;
      s.runShellCommand(cmd);
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: KeyboardListener(
                  focusNode: FocusNode(),
                  onKeyEvent: (ev) {
                    if (ev is! KeyDownEvent || s.shellHistory.isEmpty) return;
                    if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
                      _histIdx = (_histIdx + 1).clamp(0, s.shellHistory.length - 1);
                      _shellCtrl.text = s.shellHistory[_histIdx];
                    } else if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
                      _histIdx = (_histIdx - 1).clamp(-1, s.shellHistory.length - 1);
                      _shellCtrl.text =
                          _histIdx >= 0 ? s.shellHistory[_histIdx] : '';
                    }
                  },
                  child: SizedBox(
                    height: 32,
                    child: TextField(
                      controller: _shellCtrl,
                      onSubmitted: (_) => runCmd(),
                      style: kMonoStyle.copyWith(
                          fontSize: 12, color: c.textPrimary),
                      decoration: InputDecoration(
                        hintText: '执行 PowerShell 命令 (↑↓ 历史，Enter 运行)...',
                        hintStyle: TextStyle(fontSize: 11.5, color: c.textMuted),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10),
                        filled: true,
                        fillColor: c.bgApp,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(color: c.borderStrong),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(color: c.borderStrong),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              QuorumButton(
                label: '运行',
                style: QuorumButtonStyle.primary,
                compact: true,
                onTap: runCmd,
              ),
            ],
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            children: [
              for (final chip in const [
                ('git status', 'git status -sb'),
                ('git log', 'git log --oneline -8'),
                ('worktrees', 'git worktree list'),
              ])
                QuorumPressable(
                  onTap: () => s.runShellCommand(chip.$2),
                  child: QuorumPill(label: chip.$1, mono: true),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.terminalBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  s.shellOutputText,
                  style: kMonoStyle.copyWith(
                    fontSize: 11.5,
                    height: 1.5,
                    color: c.terminalFg,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiffTab(QuorumColors c, QuorumStore s) {
    final g = s.activeGit;
    final cwd = s.activeWorkspaceDir;
    final files = g.changedFiles;
    if (_selectedDiffFile.isNotEmpty &&
        !files.any((f) => f.path == _selectedDiffFile)) {
      _selectedDiffFile = '';
    }
    final activeFile = _selectedDiffFile.isEmpty
        ? null
        : files.where((f) => f.path == _selectedDiffFile).firstOrNull;
    final rawDiff = activeFile != null && activeFile.diff.isNotEmpty
        ? activeFile.diff
        : g.diffText;
    final lines = rawDiff.isEmpty
        ? const <String>[]
        : rawDiff.replaceAll('\r\n', '\n').split('\n');

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  g.isRepo ? g.summary : '当前目录不是 Git 仓库',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ),
              QuorumButton(
                label: '刷新',
                icon: Icons.refresh_rounded,
                compact: true,
                onTap: s.refreshGit,
              ),
            ],
          ),
          if (files.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: QuorumPressable(
                      onTap: () => setState(() => _selectedDiffFile = ''),
                      child: QuorumPill(
                        label: '全部 (${files.length})',
                        bg: _selectedDiffFile.isEmpty ? c.inkBtn : c.bgSubtle,
                        fg: _selectedDiffFile.isEmpty
                            ? c.inkBtnFg
                            : c.textSecondary,
                      ),
                    ),
                  ),
                  for (final f in files)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: QuorumPressable(
                        onTap: () =>
                            setState(() => _selectedDiffFile = f.path),
                        child: QuorumPill(
                          label:
                              '${f.path.split('/').last} +${f.insertions} -${f.deletions}',
                          mono: true,
                          bg: _selectedDiffFile == f.path
                              ? c.inkBtn
                              : c.bgSubtle,
                          fg: _selectedDiffFile == f.path
                              ? c.inkBtnFg
                              : c.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (activeFile != null && cwd.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      activeFile.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          kMonoStyle.copyWith(fontSize: 11, color: c.textMuted),
                    ),
                  ),
                  QuorumButton(
                    label: activeFile.staged ? '取消暂存' : '暂存文件',
                    compact: true,
                    onTap: () async {
                      if (activeFile.staged) {
                        await s.api.gitUnstage(cwd, activeFile.path);
                      } else {
                        await s.api.gitStage(cwd, activeFile.path);
                      }
                      await s.refreshGit();
                    },
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),
          Expanded(
            child: !g.isRepo || g.clean || lines.isEmpty
                ? Center(
                    child: Text(
                      g.isRepo ? '工作区干净，暂无未提交变更' : '非 Git 仓库',
                      style: TextStyle(fontSize: 12.5, color: c.textMuted),
                    ),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: c.bgApp,
                      borderRadius: BorderRadius.circular(QuorumRadius.sm),
                      border: Border.all(color: c.border),
                    ),
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: lines.length,
                      itemBuilder: (ctx, i) {
                        final line = lines[i];
                        Color bg = Colors.transparent;
                        Color fg = c.textPrimary;
                        if (line.startsWith('+') && !line.startsWith('+++')) {
                          bg = c.successSoft;
                          fg = c.success;
                        } else if (line.startsWith('-') &&
                            !line.startsWith('---')) {
                          bg = c.dangerSoft;
                          fg = c.danger;
                        } else if (line.startsWith('@@')) {
                          bg = c.accentSoft;
                          fg = c.accent;
                        } else if (line.startsWith('diff ') ||
                            line.startsWith('+++') ||
                            line.startsWith('---')) {
                          bg = c.bgSubtle;
                          fg = c.textSecondary;
                        }
                        return Container(
                          color: bg,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 1),
                          child: SelectableText(
                            line,
                            style: kMonoStyle.copyWith(
                              fontSize: 11.2,
                              height: 1.45,
                              color: fg,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          // Orca-style File-Scoped Diff Review Feedback -> Send straight back to AI
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    controller: _diffNoteCtrl,
                    style: TextStyle(fontSize: 12, color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: activeFile != null
                          ? '针对 ${activeFile.path.split('/').last} 写审查意见，回发 AI...'
                          : '对当前 Diff 批注修改意见，一键回发 AI...',
                      hintStyle: TextStyle(fontSize: 11.5, color: c.textMuted),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      filled: true,
                      fillColor: c.bgApp,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        borderSide: BorderSide(color: c.borderStrong),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        borderSide: BorderSide(color: c.borderStrong),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              QuorumButton(
                label: '回发工作流',
                style: QuorumButtonStyle.teal,
                compact: true,
                onTap: () {
                  final note = _diffNoteCtrl.text.trim();
                  if (note.isEmpty) {
                    s.showToast('请先输入 Diff 审查意见', '', 'warning');
                    return;
                  }
                  final snippet = rawDiff.length > 1800
                      ? rawDiff.substring(0, 1800)
                      : rawDiff;
                  final targetLabel = activeFile != null
                      ? '文件：${activeFile.path}'
                      : '摘要：${g.summary}';
                  s.injectFeedbackToActiveView(
                    '[Git Diff 审查批注]\n$targetLabel\n修改要求：$note${snippet.isNotEmpty ? '\n\n```diff\n$snippet\n```' : ''}',
                  );
                  _diffNoteCtrl.clear();
                },
              ),
            ],
          ),
          if (g.isRepo && files.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: TextField(
                      controller: _commitCtrl,
                      style: TextStyle(fontSize: 12, color: c.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Git Commit 提交说明...',
                        hintStyle: TextStyle(fontSize: 11.5, color: c.textMuted),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10),
                        filled: true,
                        fillColor: c.bgApp,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(QuorumRadius.sm),
                          borderSide: BorderSide(color: c.borderStrong),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(QuorumRadius.sm),
                          borderSide: BorderSide(color: c.borderStrong),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                QuorumButton(
                  label: '提交',
                  icon: Icons.check_rounded,
                  style: QuorumButtonStyle.primary,
                  compact: true,
                  onTap: cwd.isEmpty
                      ? null
                      : () async {
                          final msg = _commitCtrl.text.trim();
                          if (msg.isEmpty) {
                            s.showToast('请输入提交说明', '', 'warning');
                            return;
                          }
                          try {
                            await s.api.gitCommit(cwd, msg);
                            _commitCtrl.clear();
                            await s.refreshGit();
                            s.showToast('Git 提交成功', msg, 'success');
                          } catch (e) {
                            s.showToast('提交失败', e.toString(), 'error');
                          }
                        },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWorktreesTab(QuorumColors c, QuorumStore s) {
    final proj = s.activeProject;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Orca 风格隔离工作区：每个并行 Agent 可在独立 Git 分支与目录编码，互不覆盖。',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 31,
                  child: TextField(
                    controller: _wtLabelCtrl,
                    style: TextStyle(fontSize: 12, color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: '新 Worktree 分支标签（如 feat-audio）',
                      hintStyle: TextStyle(fontSize: 11.5, color: c.textMuted),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      filled: true,
                      fillColor: c.bgApp,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: BorderSide(color: c.borderStrong),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: BorderSide(color: c.borderStrong),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              QuorumButton(
                label: '新建隔离沙箱',
                style: QuorumButtonStyle.primary,
                compact: true,
                onTap: proj == null
                    ? null
                    : () async {
                        final label = _wtLabelCtrl.text.trim().isEmpty
                            ? 'agent-task'
                            : _wtLabelCtrl.text.trim();
                        try {
                          await s.api.createWorktree(proj.path, label);
                          _wtLabelCtrl.clear();
                          await s.refreshWorktrees();
                          s.showToast('已创建 Worktree 沙箱', label, 'success');
                        } catch (e) {
                          s.showToast('创建失败', e.toString(), 'error');
                        }
                      },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: s.worktrees.isEmpty
                ? Center(
                    child: Text('暂无 Worktree（请确认项目为 Git 仓库）',
                        style: TextStyle(fontSize: 12, color: c.textMuted)),
                  )
                : ListView.separated(
                    itemCount: s.worktrees.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final wt = s.worktrees[i];
                      final isActiveWt = (wt.isMain &&
                              s.activeWorktreePath.isEmpty) ||
                          (!wt.isMain && s.activeWorktreePath == wt.path);
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: c.bgApp,
                          borderRadius: BorderRadius.circular(QuorumRadius.sm),
                          border: Border.all(
                            color: isActiveWt
                                ? c.brandTeal.withValues(alpha: 0.45)
                                : c.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                QuorumPill(
                                  label: wt.branch.isEmpty ? 'HEAD' : wt.branch,
                                  bg: isActiveWt ? c.brandTealSoft : c.bgSubtle,
                                  fg: isActiveWt ? c.brandTeal : c.textPrimary,
                                  mono: true,
                                ),
                                const SizedBox(width: 6),
                                if (isActiveWt)
                                  QuorumPill(
                                    label: wt.isMain ? '当前 · 主工作区' : '当前工作区',
                                    bg: c.successSoft,
                                    fg: c.success,
                                  )
                                else if (wt.isMain)
                                  const QuorumPill(label: '主工作区'),
                                const Spacer(),
                                if (!isActiveWt)
                                  QuorumButton(
                                    label: '设为工作区',
                                    compact: true,
                                    onTap: () => s.selectWorktree(wt),
                                  ),
                                const SizedBox(width: 4),
                                QuorumButton(
                                  label: '打开',
                                  compact: true,
                                  style: QuorumButtonStyle.ghost,
                                  onTap: () => s.api.openFolder(wt.path),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              wt.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: kMonoStyle.copyWith(
                                  fontSize: 10.8, color: c.textMuted),
                            ),
                            if (!wt.isMain && proj != null) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  QuorumButton(
                                    label: '合并到主分支',
                                    compact: true,
                                    onTap: () async {
                                      try {
                                        await s.api.mergeWorktree(
                                            proj.path, wt.branch, wt.path);
                                        await s.refreshWorktrees();
                                        await s.refreshGit();
                                        s.showToast('已合并分支', wt.branch, 'success');
                                      } catch (e) {
                                        s.showToast('合并失败', e.toString(), 'error');
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  QuorumButton(
                                    label: '清理移除',
                                    compact: true,
                                    style: QuorumButtonStyle.danger,
                                    onTap: () async {
                                      try {
                                        await s.api.removeWorktree(
                                            proj.path, wt.path, wt.branch);
                                        await s.refreshWorktrees();
                                        s.showToast('已清理 Worktree', wt.branch, 'info');
                                      } catch (e) {
                                        s.showToast('移除失败', e.toString(), 'error');
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpecTab(QuorumColors c, QuorumStore s) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Text('项目共享协作规范 (AGENTS.md)',
                  style: TextStyle(fontSize: 12, color: c.textSecondary)),
              const Spacer(),
              QuorumButton(
                label: '保存',
                style: QuorumButtonStyle.primary,
                compact: true,
                onTap: () => s.saveSpec(_specCtrl.text),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TextField(
              controller: _specCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: kMonoStyle.copyWith(
                  fontSize: 12, height: 1.5, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: '在此维护 AGENTS.md，所有圆桌与对话可自动注入...',
                hintStyle: TextStyle(fontSize: 12, color: c.textMuted),
                filled: true,
                fillColor: c.bgApp,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: c.borderStrong),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: c.borderStrong),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
