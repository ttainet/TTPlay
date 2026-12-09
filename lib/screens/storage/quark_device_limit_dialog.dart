import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_icon.dart';
import 'storage_visuals.dart';

/// Explains why Quark PC mode returned `device limit` (`code 32009`) and how
/// to resolve it. Returns `true` when [allowSwitchToFn] is enabled and the user
/// chooses to switch to Feiniu FN OAuth.
Future<bool> showQuarkDeviceLimitDialog(BuildContext context, {String? rawDetail, bool allowSwitchToFn = false}) async {
  final result = await showScopedDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      final colors = storageThemeColors(dialogContext);
      final cleanedDetail = rawDetail?.trim();
      final showRawDetail = cleanedDetail != null && cleanedDetail.isNotEmpty;

      Widget section(String heading, List<String> lines) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(heading, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (var i = 0; i < lines.length; i++) ...[
              if (i > 0) const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: theme.textTheme.bodyMedium?.copyWith(color: colors.textMuted)),
                  Expanded(child: Text(lines[i], style: theme.textTheme.bodyMedium)),
                ],
              ),
            ],
          ],
        );
      }

      return AlertDialog(
        title: Row(
          children: [
            AppIcon(Symbols.warning_rounded, fill: 1, color: scheme.error),
            const SizedBox(width: 10),
            const Flexible(child: Text('夸克 PC 端设备数已达上限')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section('为什么会报错？', const [
                  '当前账号在夸克 PC 客户端绑定的设备数量已达到官方上限（服务端错误码 32009）。',
                  '虽然上方能正常获取账号信息并显示「已登录」，但夸克会拒绝新 PC 设备的目录读取请求。',
                  '常见原因：该账号登录过多台电脑客户端或第三方播放器，或历史上残留了较多未解绑的旧设备记录。',
                ]),
                const SizedBox(height: 14),
                section('如何解决？', const [
                  '推荐：改用「飞牛 FN 授权」：通过夸克开放平台 OAuth 授权访问，不占用夸克 PC 客户端设备名额。',
                  '清理旧设备：打开夸克手机 App 或官网，进入「设置 → 账号与安全 → 设备管理」移除不常用的旧 PC 设备后再重试（夸克对设备解绑通常有冷却期，如 7 天一次）。',
                ]),
                if (showRawDetail) ...[
                  const SizedBox(height: 14),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.outline),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: SelectableText(
                        '原始报错：$cleanedDetail',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (allowSwitchToFn) ...[
            FocusableButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('我知道了')),
            ),
            FocusableButton(
              autofocus: true,
              useBackgroundFocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('改用飞牛 FN 授权'),
              ),
            ),
          ] else
            FocusableButton(
              autofocus: true,
              useBackgroundFocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: FilledButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('我知道了')),
            ),
        ],
      );
    },
  );
  return result ?? false;
}
