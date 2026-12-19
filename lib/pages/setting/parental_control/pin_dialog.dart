import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const int kParentalPinLength = 4;

/// 弹出 4 位家长密码校验弹窗，校验通过返回 true。
Future<bool> showVerifyParentalPinDialog(
  BuildContext context, {
  String title = '请输入家长密码',
  String? subtitle,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => _PinDialog(
      title: title,
      subtitle: subtitle,
      onComplete: (pin) {
        if (ParentalControlService.instance.verifyPin(pin)) {
          Navigator.of(ctx).pop(true);
          return null;
        }
        return '密码错误，请重试';
      },
    ),
  );
  return result == true;
}

/// 引导家长输入并确认 4 位新密码，成功返回明文 PIN（供调用方哈希保存）。
Future<String?> showCreateParentalPinDialog(
  BuildContext context, {
  String title = '设置 4 位家长密码',
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _CreatePinDialog(title: title),
  );
}

/// 修改家长密码：先校验旧密码，再输入并确认新密码。
Future<bool> showChangeParentalPinDialog(BuildContext context) async {
  final verified = await showVerifyParentalPinDialog(
    context,
    title: '验证当前家长密码',
    subtitle: '验证通过后可设置新密码',
  );
  if (!verified || !context.mounted) return false;
  final newPin = await showCreateParentalPinDialog(
    context,
    title: '设置新的 4 位家长密码',
  );
  if (newPin == null) return false;
  await ParentalControlService.instance.savePin(newPin);
  return true;
}

/// 可复用的 4 位数字键盘输入组件（用于弹窗、设置页门禁以及全屏锁定遮罩内联解锁）。
class ParentalPinPad extends StatefulWidget {
  const ParentalPinPad({
    super.key,
    required this.title,
    this.subtitle,
    this.errorText,
    required this.onPinCompleted,
    this.onCancel,
    this.cancelLabel = '取消',
  });

  final String title;
  final String? subtitle;
  final String? errorText;
  final void Function(String pin) onPinCompleted;
  final VoidCallback? onCancel;
  final String cancelLabel;

  @override
  State<ParentalPinPad> createState() => ParentalPinPadState();
}

class ParentalPinPadState extends State<ParentalPinPad> {
  String _pin = '';

  void clear() {
    if (mounted) {
      setState(() => _pin = '');
    }
  }

  void _onDigit(String digit) {
    if (_pin.length >= kParentalPinLength) return;
    HapticFeedback.selectionClick();
    final next = '$_pin$digit';
    setState(() => _pin = next);
    if (next.length == kParentalPinLength) {
      widget.onPinCompleted(next);
    }
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Widget _buildKey(
    ThemeData theme, {
    String? label,
    IconData? icon,
    VoidCallback? onTap,
  }) {
    final cs = theme.colorScheme;
    return SizedBox.square(
      dimension: 60,
      child: Material(
        color: label != null
            ? cs.surfaceContainerHighest.withValues(alpha: 0.65)
            : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(
            child: label != null
                ? Text(
                    label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : icon != null
                ? Icon(icon, size: 22, color: cs.onSurfaceVariant)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline_rounded, size: 32, color: cs.primary),
        const SizedBox(height: 10),
        Text(
          widget.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            widget.subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 16,
          children: List.generate(kParentalPinLength, (index) {
            final filled = index < _pin.length;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filled ? cs.primary : Colors.transparent,
                border: Border.all(
                  color: widget.errorText != null
                      ? cs.error
                      : filled
                      ? cs.primary
                      : cs.outline,
                  width: 1.6,
                ),
              ),
            );
          }),
        ),
        SizedBox(
          height: 24,
          child: Center(
            child: widget.errorText != null
                ? Text(
                    widget.errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 6),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ]) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 20,
            children: [
              for (final d in row)
                _buildKey(theme, label: d, onTap: () => _onDigit(d)),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 20,
          children: [
            SizedBox.square(
              dimension: 60,
              child: widget.onCancel != null
                  ? TextButton(
                      onPressed: widget.onCancel,
                      child: Text(
                        widget.cancelLabel,
                        style: TextStyle(color: cs.outline, fontSize: 13),
                      ),
                    )
                  : null,
            ),
            _buildKey(theme, label: '0', onTap: () => _onDigit('0')),
            _buildKey(
              theme,
              icon: Icons.backspace_outlined,
              onTap: _onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({
    required this.title,
    this.subtitle,
    required this.onComplete,
  });

  final String title;
  final String? subtitle;
  final String? Function(String pin) onComplete;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _padKey = GlobalKey<ParentalPinPadState>();
  String? _errorText;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: ParentalPinPad(
            key: _padKey,
            title: widget.title,
            subtitle: widget.subtitle,
            errorText: _errorText,
            onCancel: () => Navigator.of(context).pop(false),
            onPinCompleted: (pin) {
              final err = widget.onComplete(pin);
              if (err != null) {
                HapticFeedback.heavyImpact();
                setState(() => _errorText = err);
                _padKey.currentState?.clear();
              }
            },
          ),
        ),
      ),
    );
  }
}

class _CreatePinDialog extends StatefulWidget {
  const _CreatePinDialog({required this.title});

  final String title;

  @override
  State<_CreatePinDialog> createState() => _CreatePinDialogState();
}

class _CreatePinDialogState extends State<_CreatePinDialog> {
  final _padKey = GlobalKey<ParentalPinPadState>();
  String? _firstPin;
  String? _errorText;

  @override
  Widget build(BuildContext context) {
    final confirming = _firstPin != null;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: ParentalPinPad(
            key: _padKey,
            title: confirming ? '请再次输入确认密码' : widget.title,
            subtitle: confirming ? '确保两次输入的 4 位数字一致' : '用于解锁设置和延长观看时间',
            errorText: _errorText,
            onCancel: () => Navigator.of(context).pop(),
            onPinCompleted: (pin) {
              if (!confirming) {
                setState(() {
                  _firstPin = pin;
                  _errorText = null;
                });
                _padKey.currentState?.clear();
              } else if (pin == _firstPin) {
                Navigator.of(context).pop(pin);
              } else {
                HapticFeedback.heavyImpact();
                setState(() {
                  _firstPin = null;
                  _errorText = '两次输入不一致，请重新设置';
                });
                _padKey.currentState?.clear();
              }
            },
          ),
        ),
      ),
    );
  }
}
