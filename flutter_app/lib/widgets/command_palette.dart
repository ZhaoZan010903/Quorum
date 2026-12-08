import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';

class _PaletteAction {
  const _PaletteAction({
    required this.label,
    required this.hint,
    required this.icon,
    required this.onRun,
  });

  final String label;
  final String hint;
  final IconData icon;
  final VoidCallback onRun;
}

/// Instant Ctrl+K Command Palette — strictly 0ms animation per Emil's rule
/// for 100+/day keyboard-triggered actions (Raycast-style instant response).
Future<void> showQuorumCommandPalette(
    BuildContext context, QuorumStore store) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '命令面板',
    barrierColor: Colors.black.withValues(alpha: 0.36),
    transitionDuration: Duration.zero, // 0ms instant!
    pageBuilder: (ctx, _, _) => _CommandPaletteDialog(store: store),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({required this.store});

  final QuorumStore store;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _selectedIdx = 0;

  List<_PaletteAction> _buildActions() {
    final s = widget.store;
    final list = <_PaletteAction>[
      _PaletteAction(
        label: '新建协同任务',
        hint: '工作台',
        icon: Icons.layers_outlined,
        onRun: s.startNewBuild,
      ),
      _PaletteAction(
        label: '设置：可视化工作流编排',
        hint: '设置',
        icon: Icons.account_tree_outlined,
        onRun: () => s.openSettings(SettingsTab.workflow),
      ),
      _PaletteAction(
        label: '设置：角色与团队编制（Leader / Workers）',
        hint: '设置',
        icon: Icons.groups_outlined,
        onRun: () => s.openSettings(SettingsTab.team),
      ),
      _PaletteAction(
        label: '设置：本地 Agent CLI 可用性与额度',
        hint: '设置',
        icon: Icons.terminal_rounded,
        onRun: () => s.openSettings(SettingsTab.cli),
      ),
      _PaletteAction(
        label: '设置：模型 HTTP API 与密钥配置',
        hint: '设置',
        icon: Icons.cloud_outlined,
        onRun: () => s.openSettings(SettingsTab.api),
      ),
      _PaletteAction(
        label: '打开本地 PowerShell 工程终端',
        hint: '终端',
        icon: Icons.terminal_rounded,
        onRun: () => s.openDrawer(DrawerTab.shell),
      ),
      _PaletteAction(
        label: '打开 Git 变更、Diff 批注与提交',
        hint: 'Diff',
        icon: Icons.difference_outlined,
        onRun: () => s.openDrawer(DrawerTab.diff),
      ),
      _PaletteAction(
        label: '管理 Git Worktree 隔离沙箱',
        hint: '沙箱',
        icon: Icons.call_split_rounded,
        onRun: () => s.openDrawer(DrawerTab.worktrees),
      ),
      _PaletteAction(
        label: '编辑当前项目规范 (AGENTS.md)',
        hint: '规范',
        icon: Icons.description_outlined,
        onRun: () => s.openDrawer(DrawerTab.spec),
      ),
      _PaletteAction(
        label: '重新探测本机 CLI 可用性与额度',
        hint: '扫描',
        icon: Icons.refresh_rounded,
        onRun: s.rescanProviders,
      ),
      _PaletteAction(
        label: '切换浅色 / 深色外观',
        hint: '外观',
        icon: Icons.contrast_rounded,
        onRun: s.toggleTheme,
      ),
    ];

    for (final w in s.wishes.take(12)) {
      list.add(_PaletteAction(
        label: '打开任务：${w.title}',
        hint: '#${w.iteration}',
        icon: Icons.layers_outlined,
        onRun: () => s.openBuild(w.id),
      ));
    }
    return list;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final q = _ctrl.text.trim().toLowerCase();
    final filtered = _buildActions().where((a) {
      if (q.isEmpty) return true;
      return a.label.toLowerCase().contains(q) ||
          a.hint.toLowerCase().contains(q);
    }).toList();
    if (_selectedIdx >= filtered.length) _selectedIdx = 0;

    return Align(
      alignment: const Alignment(0, -0.52),
      child: Material(
        color: Colors.transparent,
        child: KeyboardListener(
          focusNode: FocusNode(),
          onKeyEvent: (ev) {
            if (ev is! KeyDownEvent) return;
            if (ev.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).pop();
            } else if (ev.logicalKey == LogicalKeyboardKey.arrowDown &&
                filtered.isNotEmpty) {
              setState(
                  () => _selectedIdx = (_selectedIdx + 1) % filtered.length);
            } else if (ev.logicalKey == LogicalKeyboardKey.arrowUp &&
                filtered.isNotEmpty) {
              setState(() => _selectedIdx =
                  (_selectedIdx - 1 + filtered.length) % filtered.length);
            } else if (ev.logicalKey == LogicalKeyboardKey.enter &&
                filtered.isNotEmpty) {
              final act = filtered[_selectedIdx];
              Navigator.of(context).pop();
              act.onRun();
            }
          },
          child: Container(
            width: 560,
            constraints: const BoxConstraints(maxHeight: 420),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 36,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 17, color: c.textMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          focusNode: _focus,
                          onChanged: (_) => setState(() => _selectedIdx = 0),
                          style: TextStyle(fontSize: 13.5, color: c.textPrimary),
                          decoration: InputDecoration.collapsed(
                            hintText: '输入命令、视图或历史记录... (↑↓ 选择，Enter 执行)',
                            hintStyle:
                                TextStyle(fontSize: 13, color: c.textMuted),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: c.bgSubtle,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('ESC',
                            style: kMonoStyle.copyWith(
                                fontSize: 10, color: c.textMuted)),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.border),
                Flexible(
                  child: filtered.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('无匹配命令',
                              style:
                                  TextStyle(fontSize: 12.5, color: c.textMuted)),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(6),
                          itemCount: filtered.length,
                          itemBuilder: (ctx, i) {
                            final item = filtered[i];
                            final active = i == _selectedIdx;
                            return MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) => setState(() => _selectedIdx = i),
                              child: GestureDetector(
                                onTap: () {
                                  Navigator.of(context).pop();
                                  item.onRun();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? c.bgSubtle
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(item.icon,
                                          size: 15,
                                          color: active
                                              ? c.textPrimary
                                              : c.textSecondary),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.8,
                                            fontWeight: active
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: c.bgApp,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          item.hint,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: c.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
