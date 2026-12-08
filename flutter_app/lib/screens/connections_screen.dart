import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/quorum_models.dart';
import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';
import '../widgets/emil_motion.dart';

/// Connections & Engineering Center — STRICT separation between:
/// 0. Local Agent CLIs (binary path, real login/quota, official plugins/MCP, install/fix cmds)
/// 1. Model HTTP APIs (Base URL, API Key config, direct model inference, zero CLI bloat)
/// 2. Git Review & Commit
/// 3. Task Kanban Board
class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({
    super.key,
    required this.store,
    this.embeddedSection,
  });

  final QuorumStore store;

  /// When embedded inside SettingsScreen: 'cli' | 'api'. Null renders standalone with tabs.
  final String? embeddedSection;

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  int _tab = 0; // 0=本地 Agent CLI, 1=模型 API 接口
  String _cliFilter = '已安装'; // 已安装 | 立即可用 | 需修复 | 未安装
  String _apiFilter = '全部'; // 全部 | 已连通 | 待配置
  final Set<String> _testingIds = {};

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final c = context.qc;
    if (widget.embeddedSection == 'cli') {
      return _buildCliView(context, c, s);
    }
    if (widget.embeddedSection == 'api') {
      return _buildApiView(context, c, s);
    }
    final cliUsable = s.usableCliProviders.length;
    final cliInstalled = s.installedCliProviders.length;
    final apiUsable = s.usableHttpProviders.length;
    final apiTotal = s.httpApiProviders.length;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('引擎与接口中心',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 3),
                  Text(
                    '本地 Agent CLI（带工具/插件/沙箱）与 模型 HTTP API（纯云端/本地推理）独立管理，互不混淆。',
                    style: TextStyle(fontSize: 12.2, color: c.textSecondary),
                  ),
                ],
              ),
              QuorumSegmentedControl<int>(
                value: _tab,
                items: [
                  (value: 0, label: '本地 CLI ($cliUsable/$cliInstalled)'),
                  (value: 1, label: '模型 API ($apiUsable/$apiTotal)'),
                ],
                onChanged: (v) => setState(() => _tab = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0
              ? _buildCliView(context, c, s)
              : _buildApiView(context, c, s),
        ),
      ],
    );
  }

  // ─── TAB 0: Local Agent CLIs ONLY ──────────────────────────────────────────

  Widget _buildCliView(BuildContext context, QuorumColors c, QuorumStore s) {
    final clis = s.cliProviders;
    final installed = clis.where((p) => p.available).toList();
    final usable = clis.where((p) => p.usable).toList();
    final needFix = clis.where((p) => p.available && !p.usable).toList();
    final uninstalled = clis.where((p) => !p.available).toList();

    final visible = switch (_cliFilter) {
      '立即可用' => usable,
      '需修复' => needFix,
      '未安装' => uninstalled,
      _ => installed,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Capability Explanation Strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.terminal_rounded, size: 15, color: c.brandTeal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '本地 Agent CLI 可直接读写工作区文件、执行构建命令并调用本机官方插件 / MCP（PowerShell 仅在右侧工程抽屉）。',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              QuorumSegmentedControl<String>(
                value: _cliFilter,
                compact: true,
                items: [
                  (value: '已安装', label: '本机已装 (${installed.length})'),
                  (value: '立即可用', label: '立即可用 (${usable.length})'),
                  (value: '需修复', label: '需修复 (${needFix.length})'),
                  (value: '未安装', label: '未安装配方 (${uninstalled.length})'),
                ],
                onChanged: (v) => setState(() => _cliFilter = v),
              ),
              QuorumButton(
                label: '重新探测全部 CLI',
                icon: Icons.refresh_rounded,
                compact: true,
                onTap: s.rescanProviders,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.md),
                border: Border.all(color: c.border),
              ),
              child: Center(
                child: Text(
                  '当前筛选下暂无本地 CLI，可切换「未安装配方」查看安装指引，或切到「模型 API」直连云端大模型。',
                  style: TextStyle(fontSize: 12.5, color: c.textMuted),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (ctx, box) {
                final cols = box.maxWidth >= 820 ? 2 : 1;
                final cardW =
                    cols == 2 ? (box.maxWidth - 14) / 2 : box.maxWidth;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: visible
                      .map((p) => SizedBox(
                            key: ValueKey('cli-${p.id}'),
                            width: cardW,
                            child: _buildCliCard(c, s, p),
                          ))
                      .toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCliCard(QuorumColors c, QuorumStore s, AgentProvider p) {
    final stColor = statusColorFor(p.onlineStatus, c);
    final stLabel = onlineStatusLabel(p.onlineStatus);
    final isTesting = _testingIds.contains(p.id);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(
          color: p.usable
              ? c.success.withValues(alpha: 0.35)
              : (p.available ? c.warning.withValues(alpha: 0.35) : c.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              QuorumStatusDot(
                color: stColor,
                pulse: p.onlineStatus == 'probing',
                size: 8,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary),
                ),
              ),
              QuorumPill(
                label:
                    '$stLabel${p.latencyMs != null ? ' · ${p.latencyMs}ms' : ''}',
                bg: stColor.withValues(alpha: 0.12),
                fg: stColor,
              ),
              const SizedBox(width: 5),
              const QuorumPill(label: 'CLI', mono: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            p.onlineDetail.isNotEmpty
                ? p.onlineDetail
                : (p.statusNote.isNotEmpty ? p.statusNote : p.description),
            style: TextStyle(
                fontSize: 12, height: 1.48, color: c.textSecondary),
          ),
          if (p.accountPlan.isNotEmpty || p.version.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (p.accountPlan.isNotEmpty) QuorumPill(label: p.accountPlan),
                if (p.version.isNotEmpty)
                  QuorumPill(label: 'v${p.version}', mono: true),
              ],
            ),
          ],
          if (p.resolvedPath.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              p.resolvedPath,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: kMonoStyle.copyWith(fontSize: 10.8, color: c.textMuted),
            ),
          ],

          // Actionable Setup Command Bar when installed but NOT usable
          if (p.available && !p.usable && p.setupCommand.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: c.warningSoft,
                borderRadius: BorderRadius.circular(QuorumRadius.sm),
                border: Border.all(color: c.warning.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Text('修复命令：',
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
                  Expanded(
                    child: Text(
                      p.setupCommand,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kMonoStyle.copyWith(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  QuorumButton(
                    label: '复制',
                    compact: true,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: p.setupCommand));
                      s.showToast('已复制修复命令', p.setupCommand, 'info');
                    },
                  ),
                ],
              ),
            ),
          ],

          // Real Subscription Quota Bars (CLI only)
          if (p.quotaItems.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.bgSubtle,
                borderRadius: BorderRadius.circular(QuorumRadius.sm),
                border: Border.all(color: c.border),
              ),
              child: Column(
                children: p.quotaItems.map((q) {
                  final rem = q.remainingPercent?.clamp(0.0, 100.0);
                  final reset = formatResetIso(q.resetAt);
                  final barCol = rem == null
                      ? c.success
                      : (rem <= 15
                          ? c.danger
                          : (rem <= 40 ? c.warning : c.success));
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3.5),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                q.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11.5, color: c.textPrimary),
                              ),
                            ),
                            Text(
                              rem != null ? '${rem.round()}%' : q.detail,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                                fontFeatures: kTabularNums,
                              ),
                            ),
                            if (reset.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              Text(
                                '($reset)',
                                style: TextStyle(
                                    fontSize: 10.5,
                                    color: c.textMuted,
                                    fontFeatures: kTabularNums),
                              ),
                            ],
                          ],
                        ),
                        if (rem != null) ...[
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(QuorumRadius.pill),
                            child: LinearProgressIndicator(
                              value: rem / 100.0,
                              minHeight: 5,
                              backgroundColor: c.borderStrong,
                              valueColor: AlwaysStoppedAnimation(barCol),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          // Installed Official Plugins & MCP Servers (CLI only)
          if (p.enabledPlugins.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('已启用官方插件 / MCP (${p.enabledPlugins.length})',
                style: TextStyle(fontSize: 11, color: c.textMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final pl in p.enabledPlugins.take(10))
                  Tooltip(
                    message: pl.detail.isNotEmpty ? pl.detail : pl.kind,
                    child: QuorumPill(
                      label: pl.name,
                      bg: pl.kind == 'mcp' ? c.accentSoft : c.bgSubtle,
                      fg: pl.kind == 'mcp' ? c.accent : c.textPrimary,
                    ),
                  ),
                if (p.enabledPlugins.length > 10)
                  QuorumPill(label: '+${p.enabledPlugins.length - 10}'),
              ],
            ),
          ],

          if (p.available && p.cleanModels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('可用纯净模型 (${p.cleanModels.length})',
                style: TextStyle(fontSize: 11, color: c.textMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final m in p.cleanModels.take(6))
                  QuorumPill(label: m.displayName),
                if (p.cleanModels.length > 6)
                  QuorumPill(label: '+${p.cleanModels.length - 6}'),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Divider(height: 1, color: c.border),
          const SizedBox(height: 10),
          Row(
            children: [
              if (p.available)
                QuorumButton(
                  label: '实测可用性与额度',
                  icon: Icons.refresh_rounded,
                  style: QuorumButtonStyle.primary,
                  compact: true,
                  loading: isTesting,
                  onTap: () async {
                    setState(() => _testingIds.add(p.id));
                    await s.testProvider(p.id);
                    if (mounted) setState(() => _testingIds.remove(p.id));
                  },
                )
              else ...[
                if (p.installHint.isNotEmpty)
                  QuorumButton(
                    label: '复制安装命令',
                    icon: Icons.content_copy_rounded,
                    compact: true,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: p.installHint));
                      s.showToast('已复制安装命令', p.installHint, 'info');
                    },
                  ),
                const SizedBox(width: 6),
                QuorumButton(
                  label: '检测是否已装',
                  icon: Icons.search_rounded,
                  style: QuorumButtonStyle.ghost,
                  compact: true,
                  loading: isTesting,
                  onTap: () async {
                    setState(() => _testingIds.add(p.id));
                    await s.testProvider(p.id);
                    if (mounted) setState(() => _testingIds.remove(p.id));
                  },
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ─── TAB 1: Model HTTP APIs ONLY (Dedicated Key/URL Config, ZERO CLI Mixing!) ──

  Widget _buildApiView(BuildContext context, QuorumColors c, QuorumStore s) {
    final apis = s.httpApiProviders;
    final usable = apis.where((p) => p.usable).toList();
    final pending = apis.where((p) => !p.usable).toList();

    final visible = switch (_apiFilter) {
      '已连通' => usable,
      '待配置' => pending,
      _ => apis,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Icon(Icons.cloud_outlined, size: 15, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '模型 HTTP API 无需安装本地 CLI，配置 Base URL 与 API Key 即可使用；适合担任圆桌顾问、团队 Leader 规划官或纯代码块生成 Worker。',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              QuorumSegmentedControl<String>(
                value: _apiFilter,
                compact: true,
                items: [
                  (value: '全部', label: '全部 API (${apis.length})'),
                  (value: '已连通', label: '已连通 (${usable.length})'),
                  (value: '待配置', label: '待配置 Key (${pending.length})'),
                ],
                onChanged: (v) => setState(() => _apiFilter = v),
              ),
              QuorumButton(
                label: '新增自定义 API',
                icon: Icons.add_rounded,
                style: QuorumButtonStyle.primary,
                compact: true,
                onTap: () => _openConfigureHttpDialog(context, s, null),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (ctx, box) {
              final cols = box.maxWidth >= 820 ? 2 : 1;
              final cardW = cols == 2 ? (box.maxWidth - 14) / 2 : box.maxWidth;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: visible
                    .map((p) => SizedBox(
                          key: ValueKey('api-${p.id}'),
                          width: cardW,
                          child: _buildHttpApiCard(context, c, s, p),
                        ))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHttpApiCard(
      BuildContext context, QuorumColors c, QuorumStore s, AgentProvider p) {
    final isTesting = _testingIds.contains(p.id);
    final proto =
        p.protocol == 'anthropic_http' ? 'Anthropic API' : 'OpenAI 兼容 API';
    final statusText = p.usable
        ? '已连通${p.latencyMs != null ? ' · ${p.latencyMs}ms' : ''}'
        : (p.isLocalHttp ? '本地服务未启动' : '待配置 API Key');
    final stColor = p.usable
        ? c.success
        : (p.isLocalHttp ? c.textMuted : c.warning);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(
          color: p.usable ? c.success.withValues(alpha: 0.35) : c.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              QuorumStatusDot(color: stColor, size: 8),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary),
                ),
              ),
              QuorumPill(
                label: statusText,
                bg: stColor.withValues(alpha: 0.12),
                fg: stColor,
              ),
              const SizedBox(width: 5),
              QuorumPill(label: proto),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            p.description.isNotEmpty ? p.description : p.statusNote,
            style: TextStyle(
                fontSize: 12, height: 1.45, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: c.bgApp,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.httpBaseUrl.isNotEmpty ? p.httpBaseUrl : '未填写 Base URL',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      kMonoStyle.copyWith(fontSize: 11.2, color: c.textPrimary),
                ),
                const SizedBox(height: 3),
                Text(
                  p.isLocalHttp
                      ? '本地接口 · 无需密钥'
                      : (p.httpApiKey.isNotEmpty
                          ? 'API Key：已填写 (${p.httpApiKey.length} 字符)'
                          : 'API Key：未填写${p.httpApiKeyEnv.isNotEmpty ? '（或读取环境变量 ${p.httpApiKeyEnv}）' : ''}'),
                  style: TextStyle(fontSize: 11, color: c.textMuted),
                ),
              ],
            ),
          ),
          if (p.cleanModels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('预设模型 (${p.cleanModels.length})',
                style: TextStyle(fontSize: 11, color: c.textMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final m in p.cleanModels.take(6))
                  QuorumPill(label: m.displayName),
                if (p.cleanModels.length > 6)
                  QuorumPill(label: '+${p.cleanModels.length - 6}'),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: c.border),
          const SizedBox(height: 10),
          Row(
            children: [
              QuorumButton(
                label: p.usable || p.isLocalHttp ? '编辑地址与密钥' : '配置 API Key',
                icon: Icons.key_rounded,
                style: p.usable || p.isLocalHttp
                    ? QuorumButtonStyle.secondary
                    : QuorumButtonStyle.primary,
                compact: true,
                onTap: () => _openConfigureHttpDialog(context, s, p),
              ),
              const SizedBox(width: 8),
              QuorumButton(
                label: '测试连通',
                icon: Icons.refresh_rounded,
                style: p.usable || p.isLocalHttp
                    ? QuorumButtonStyle.primary
                    : QuorumButtonStyle.ghost,
                compact: true,
                loading: isTesting,
                onTap: () async {
                  setState(() => _testingIds.add(p.id));
                  await s.testProvider(p.id);
                  if (mounted) setState(() => _testingIds.remove(p.id));
                },
              ),
              const Spacer(),
              if (!p.builtin)
                QuorumButton(
                  label: '删除',
                  style: QuorumButtonStyle.danger,
                  compact: true,
                  onTap: () async {
                    s.providers = await s.api.deleteProvider(p.id);
                    s.touch();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Edit Built-in OR Create Custom HTTP API Provider Dialog ───────────────

  Future<void> _openConfigureHttpDialog(
      BuildContext context, QuorumStore s, AgentProvider? existing) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(
        text: existing?.httpBaseUrl.isNotEmpty == true
            ? existing!.httpBaseUrl
            : 'https://api.openai.com/v1');
    final keyCtrl = TextEditingController(text: existing?.httpApiKey ?? '');
    final envCtrl = TextEditingController(text: existing?.httpApiKeyEnv ?? '');
    final modelCtrl = TextEditingController(
        text: existing?.defaultModel.isNotEmpty == true
            ? existing!.defaultModel
            : (existing?.cleanModels.isNotEmpty == true
                ? existing!.cleanModels.first.slug
                : ''));
    String proto = existing?.protocol ?? 'openai_http';

    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) {
          final c = ctx.qc;
          return Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 500,
                margin: const EdgeInsets.all(24),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.lg),
                  border: Border.all(color: c.borderStrong),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEdit
                                ? '配置模型 API · ${existing.name}'
                                : '新增自定义模型 HTTP API',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        QuorumButton(
                          label: '',
                          icon: Icons.close_rounded,
                          compact: true,
                          style: QuorumButtonStyle.ghost,
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    QuorumSegmentedControl<String>(
                      value: proto,
                      items: const [
                        (value: 'openai_http', label: 'OpenAI 兼容接口'),
                        (value: 'anthropic_http', label: 'Anthropic Messages'),
                      ],
                      onChanged: (v) => setDState(() => proto = v),
                    ),
                    const SizedBox(height: 12),
                    _field(c, nameCtrl, '显示名称', '例如：DeepSeek / OpenRouter / 中转站'),
                    const SizedBox(height: 8),
                    _field(c, urlCtrl, 'Base URL', 'https://api.deepseek.com/v1'),
                    const SizedBox(height: 8),
                    _field(c, keyCtrl, 'API Key（留空则回退读取下方环境变量）', 'sk-...',
                        obscure: true),
                    const SizedBox(height: 8),
                    _field(c, envCtrl, '环境变量名（可选）', 'DEEPSEEK_API_KEY'),
                    const SizedBox(height: 8),
                    _field(
                        c, modelCtrl, '默认模型 Slug', 'deepseek-reasoner / gpt-4.1'),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        QuorumButton(
                            label: '取消',
                            onTap: () => Navigator.of(ctx).pop()),
                        const SizedBox(width: 8),
                        QuorumButton(
                          label: '保存并测试连通',
                          style: QuorumButtonStyle.primary,
                          onTap: () async {
                            final id = isEdit
                                ? existing.id
                                : 'custom-${DateTime.now().millisecondsSinceEpoch}';
                            final name = nameCtrl.text.trim();
                            if (name.isEmpty) return;
                            final defModel = modelCtrl.text.trim();
                            final existingModels = existing?.models
                                    .map((m) => {
                                          'slug': m.slug,
                                          'displayName': m.displayName,
                                          'defaultEffort': m.defaultEffort,
                                          'supportedEfforts':
                                              m.supportedEfforts,
                                        })
                                    .toList() ??
                                <Map<String, dynamic>>[];
                            if (defModel.isNotEmpty &&
                                !existingModels
                                    .any((m) => m['slug'] == defModel)) {
                              existingModels.insert(0, {
                                'slug': defModel,
                                'displayName': defModel,
                                'defaultEffort': '',
                                'supportedEfforts': <String>[],
                              });
                            }
                            try {
                              s.providers = await s.api.saveProvider({
                                if (isEdit) ...existing.rawJson,
                                'id': id,
                                'name': name,
                                'protocol': proto,
                                'category': '直连 HTTP API',
                                'builtin': existing?.builtin ?? false,
                                'enabled': true,
                                'version': '',
                                'defaultModel': defModel,
                                'models': existingModels,
                                'http': {
                                  'baseUrl': urlCtrl.text.trim(),
                                  'apiKey': keyCtrl.text.trim(),
                                  'apiKeyEnv': envCtrl.text.trim(),
                                  'extraHeaders': <String, String>{},
                                },
                              });
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              await s.testProvider(id);
                            } catch (e) {
                              s.showToast('保存失败', e.toString(), 'error');
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _field(QuorumColors c, TextEditingController ctrl, String label,
      String hint,
      {bool obscure = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
        const SizedBox(height: 4),
        SizedBox(
          height: 34,
          child: TextField(
            controller: ctrl,
            obscureText: obscure,
            style: TextStyle(fontSize: 12.5, color: c.textPrimary),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: 12, color: c.textMuted),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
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
      ],
    );
  }
}
