import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../aggregator/aggregator_models.dart';
import '../../aggregator/aggregator_provider.dart';
import '../../library_cloud/cloud_api_client.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/dialogs.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/desktop_top_bar.dart';
import '../ttplay_admin/ttplay_admin_guard.dart';

/// Management screen for Aggregator VOD sources (PDF categorized presets + custom TVBox/CMS URLs).
class AggregatorSourcesScreen extends StatefulWidget {
  const AggregatorSourcesScreen({super.key});

  @override
  State<AggregatorSourcesScreen> createState() => _AggregatorSourcesScreenState();
}

class _AggregatorSourcesScreenState extends State<AggregatorSourcesScreen> {
  bool _syncing = false;

  Future<void> _syncNow() async {
    final binder = maybeReadTtplayBinder(context);
    if (binder == null || _syncing) return;
    setState(() => _syncing = true);
    try {
      await binder.syncCloudProjection(full: false, refreshConfig: true);
      if (!mounted) return;
      showSuccessSnackBar(context, '聚合源配置已同步');
    } catch (e) {
      if (!mounted) return;
      showErrorSnackBar(context, e is CloudApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openEditor({AggregatorSource? existing}) async {
    final provider = context.read<AggregatorProvider>();
    final saved = await showScopedDialog<AggregatorSource>(
      context: context,
      builder: (_) => _AggregatorSourceEditDialog(provider: provider, existing: existing),
    );
    if (saved == null || !mounted) return;
    await provider.upsertCustomSource(saved);
    if (!mounted) return;
    showSuccessSnackBar(context, existing == null ? '已添加聚合源「${saved.name}」' : '已更新聚合源「${saved.name}」');
  }

  Future<void> _confirmDelete(AggregatorSource source) async {
    final ok = await showConfirmDialog(
      context,
      title: '删除自定义聚合源',
      message: '确定要移除「${source.name}」吗？登录账号下将同步移除该源配置。',
      confirmText: '删除',
      isDestructive: true,
    );
    if (!ok || !mounted) return;
    await context.read<AggregatorProvider>().removeCustomSource(source.id);
    if (!mounted) return;
    showSuccessSnackBar(context, '已删除「${source.name}」');
  }

  Future<void> _restoreDefaults() async {
    await context.read<AggregatorProvider>().restoreAllPresets();
    if (!mounted) return;
    showSuccessSnackBar(context, '已恢复全部内置 TVBox 预设分类与源');
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AggregatorProvider>();
    final appSession = maybeWatchAppSession(context);
    final binder = maybeWatchTtplayBinder(context);
    final isSelfHosted = (appSession?.isSelfHosted ?? false) || provider.isCloudMode;
    final inDesktopTopBar = DesktopTopBarScope.isActive(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final th = maybeTokens(context);

    final all = provider.allSources;
    final grouped = <AggregatorSourceCategory, List<AggregatorSource>>{
      for (final cat in AggregatorSourceCategory.values) cat: [],
    };
    for (final src in all) {
      grouped[src.category]!.add(src);
    }

    return Scaffold(
      appBar: inDesktopTopBar
          ? null
          : AppBar(
              title: const Text('管理聚合源'),
              actions: [
                if (isSelfHosted && binder != null)
                  IconButton(
                    tooltip: '立即云同步',
                    onPressed: _syncing ? null : _syncNow,
                    icon: _syncing
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const AppIcon(Symbols.sync_rounded),
                  ),
                IconButton(
                  tooltip: '恢复全部内置预设',
                  onPressed: _restoreDefaults,
                  icon: const AppIcon(Symbols.restart_alt_rounded),
                ),
                IconButton(
                  tooltip: '添加自定义聚合源',
                  onPressed: () => unawaited(_openEditor()),
                  icon: const AppIcon(Symbols.add_rounded),
                ),
              ],
            ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
            if (inDesktopTopBar) ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('聚合点播源配置', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          '独立于媒体库，支持 TVBox 多仓 / 单仓与标准 MacCMS 采集接口，配置随账号自动同步。',
                          style: theme.textTheme.bodySmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (isSelfHosted && binder != null) ...[
                    OutlinedButton.icon(
                      onPressed: _syncing ? null : _syncNow,
                      icon: _syncing
                          ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const AppIcon(Symbols.sync_rounded, size: 17),
                      label: const Text('立即同步'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: _restoreDefaults,
                    icon: const AppIcon(Symbols.restart_alt_rounded, size: 17),
                    label: const Text('恢复默认预设'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => unawaited(_openEditor()),
                    icon: const AppIcon(Symbols.add_rounded, size: 18),
                    label: const Text('添加自定义源'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            for (final category in AggregatorSourceCategory.values) ...[
              if (grouped[category]!.isNotEmpty || category == AggregatorSourceCategory.custom)
                _CategorySection(
                  category: category,
                  sources: grouped[category]!,
                  activeSourceId: provider.activeSource?.id,
                  onToggleCategory: category == AggregatorSourceCategory.custom
                      ? null
                      : (enabled) => unawaited(provider.setCategoryEnabled(category, enabled)),
                  onTogglePreset: (src, enabled) => unawaited(provider.setPresetEnabled(src.id, enabled)),
                  onToggleCustom: (src, enabled) => unawaited(provider.upsertCustomSource(src.copyWith(enabled: enabled))),
                  onSelectSource: (src) {
                    unawaited(provider.selectSource(src.id));
                    Navigator.of(context).maybePop();
                  },
                  onEditCustom: (src) => unawaited(_openEditor(existing: src)),
                  onDeleteCustom: (src) => unawaited(_confirmDelete(src)),
                  onAddCustom: () => unawaited(_openEditor()),
                ),
              const SizedBox(height: 16),
            ],
          ],
        ),
          ),
        ),
      ),
    );
  }
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.category,
    required this.sources,
    required this.activeSourceId,
    required this.onToggleCategory,
    required this.onTogglePreset,
    required this.onToggleCustom,
    required this.onSelectSource,
    required this.onEditCustom,
    required this.onDeleteCustom,
    required this.onAddCustom,
  });

  final AggregatorSourceCategory category;
  final List<AggregatorSource> sources;
  final String? activeSourceId;
  final ValueChanged<bool>? onToggleCategory;
  final void Function(AggregatorSource source, bool enabled) onTogglePreset;
  final void Function(AggregatorSource source, bool enabled) onToggleCustom;
  final ValueChanged<AggregatorSource> onSelectSource;
  final ValueChanged<AggregatorSource> onEditCustom;
  final ValueChanged<AggregatorSource> onDeleteCustom;
  final VoidCallback onAddCustom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final th = maybeTokens(context);
    final enabledCount = sources.where((s) => s.enabled).length;
    final allEnabled = sources.isNotEmpty && enabledCount == sources.length;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: th?.outline ?? scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  switch (category) {
                    AggregatorSourceCategory.primary => Symbols.hub_rounded,
                    AggregatorSourceCategory.multiSubRepo => Symbols.layers_rounded,
                    AggregatorSourceCategory.backupRaw => Symbols.backup_rounded,
                    AggregatorSourceCategory.custom => Symbols.tune_rounded,
                  },
                  size: 18,
                  color: th?.accent ?? scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${category.label}（$enabledCount/${sources.length}）',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (onToggleCategory != null && sources.isNotEmpty)
                  TextButton(
                    onPressed: () => onToggleCategory!(!allEnabled),
                    child: Text(allEnabled ? '全部停用' : '全部启用'),
                  ),
                if (category == AggregatorSourceCategory.custom)
                  TextButton.icon(
                    onPressed: onAddCustom,
                    icon: const AppIcon(Symbols.add_rounded, size: 16),
                    label: const Text('新增'),
                  ),
              ],
            ),
            if (sources.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '尚未添加自定义聚合源。支持粘贴 TVBox 多仓 / 单仓 JSON 订阅或直接 MacCMS 采集接口地址。',
                  style: theme.textTheme.bodySmall?.copyWith(color: th?.textMuted ?? scheme.onSurfaceVariant),
                ),
              )
            else ...[
              const Divider(height: 16),
              for (var i = 0; i < sources.length; i++) ...[
                if (i > 0) Divider(height: 1, color: (th?.outline ?? scheme.outlineVariant).withValues(alpha: 0.5)),
                _SourceRow(
                  source: sources[i],
                  isActive: sources[i].id == activeSourceId,
                  onToggle: (v) => sources[i].isPreset
                      ? onTogglePreset(sources[i], v)
                      : onToggleCustom(sources[i], v),
                  onUseNow: sources[i].enabled ? () => onSelectSource(sources[i]) : null,
                  onEdit: sources[i].isPreset ? null : () => onEditCustom(sources[i]),
                  onDelete: sources[i].isPreset ? null : () => onDeleteCustom(sources[i]),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.source,
    required this.isActive,
    required this.onToggle,
    this.onUseNow,
    this.onEdit,
    this.onDelete,
  });

  final AggregatorSource source;
  final bool isActive;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onUseNow;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final th = maybeTokens(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Switch.adaptive(value: source.enabled, onChanged: onToggle),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: (th?.accent ?? scheme.primary).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '当前使用',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: th?.accent ?? scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  source.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: th?.textMuted ?? scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onUseNow != null && !isActive)
            TextButton(onPressed: onUseNow, child: const Text('切换')),
          if (onEdit != null)
            IconButton(
              tooltip: '编辑',
              onPressed: onEdit,
              icon: const AppIcon(Symbols.edit_rounded, size: 19),
            ),
          if (onDelete != null)
            IconButton(
              tooltip: '删除',
              onPressed: onDelete,
              icon: const AppIcon(Symbols.delete_rounded, size: 19),
            ),
        ],
      ),
    );
  }
}

class _AggregatorSourceEditDialog extends StatefulWidget {
  const _AggregatorSourceEditDialog({required this.provider, this.existing});

  final AggregatorProvider provider;
  final AggregatorSource? existing;

  @override
  State<_AggregatorSourceEditDialog> createState() => _AggregatorSourceEditDialogState();
}

class _AggregatorSourceEditDialogState extends State<_AggregatorSourceEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _uaCtrl;
  bool _validating = false;
  String? _error;
  String? _previewInfo;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _urlCtrl = TextEditingController(text: e?.url ?? '');
    _uaCtrl = TextEditingController(text: e?.userAgent ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _uaCtrl.dispose();
    super.dispose();
  }

  AggregatorSource _buildCandidate() {
    final url = _urlCtrl.text.trim();
    final uri = Uri.tryParse(url);
    final name = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()
        : (uri?.host.isNotEmpty == true ? uri!.host : '自定义聚合源');
    final ua = _uaCtrl.text.trim();
    return AggregatorSource(
      id: widget.existing?.id ?? AggregatorSource.customIdForUrl(url),
      name: name,
      url: url,
      category: AggregatorSourceCategory.custom,
      enabled: widget.existing?.enabled ?? true,
      sortOrder: widget.existing?.sortOrder ?? 500,
      userAgent: ua.isEmpty ? null : ua,
      isPreset: false,
    );
  }

  Future<void> _validateAndSave({required bool skipProbe}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final candidate = _buildCandidate();
    if (skipProbe) {
      Navigator.of(context).pop(candidate);
      return;
    }

    setState(() {
      _validating = true;
      _error = null;
      _previewInfo = null;
    });
    try {
      final resolved = await widget.provider.previewAndValidateSource(candidate);
      if (!mounted) return;
      if (resolved.allUniqueSites.isEmpty) {
        setState(() {
          _validating = false;
          _error = '已拉取配置，但未找到兼容的 JSON/XML 标准采集接口（跳过 ${resolved.totalSkippedIncompatible} 个插件项）。';
        });
        return;
      }
      _previewInfo = '解析成功：${resolved.totalUniqueSites} 个标准接口';
      Navigator.of(context).pop(candidate);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _validating = false;
        _error = e is FormatException ? e.message : '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isEditing = widget.existing != null;
    return AlertDialog(
      title: Text(isEditing ? '编辑自定义聚合源' : '添加自定义聚合源'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(8)),
                    child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer, fontSize: 13)),
                  ),
                ],
                if (_previewInfo != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(8)),
                    child: Text(_previewInfo!, style: TextStyle(color: scheme.onPrimaryContainer, fontSize: 13)),
                  ),
                ],
                TextFormField(
                  controller: _nameCtrl,
                  enabled: !_validating,
                  decoration: const InputDecoration(
                    labelText: '显示名称（可选）',
                    hintText: '留空将使用域名自动命名',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _urlCtrl,
                  enabled: !_validating,
                  decoration: const InputDecoration(
                    labelText: 'TVBox 多仓 / 单仓 / 采集 API 地址 *',
                    hintText: '例如：https://tvbox.souljian.cn/output/multi.json',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
                      return '请输入有效的 http:// 或 https:// 地址';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _uaCtrl,
                  enabled: !_validating,
                  decoration: const InputDecoration(
                    labelText: '自定义 User-Agent（可选，默认 okhttp/4.12.0）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _validating ? null : () => Navigator.of(context).pop(), child: const Text('取消')),
        TextButton(
          onPressed: _validating ? null : () => unawaited(_validateAndSave(skipProbe: true)),
          child: const Text('直接保存'),
        ),
        FilledButton.icon(
          onPressed: _validating ? null : () => unawaited(_validateAndSave(skipProbe: false)),
          icon: _validating
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const AppIcon(Symbols.check_rounded, size: 18),
          label: Text(_validating ? '校验中...' : '校验并保存'),
        ),
      ],
    );
  }
}
