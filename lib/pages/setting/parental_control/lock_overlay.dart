import 'package:PiliPlus/pages/setting/parental_control/pin_dialog.dart';
import 'package:PiliPlus/pages/setting/parental_control/view.dart';
import 'package:PiliPlus/services/parental_control_service.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

enum _OverlayStep { locked, enterPin, parentActions }

/// 全局温和防沉迷遮罩：挂在根部，屏蔽误触与返回键，内联提供家长密码解锁与续时。
class ParentalLockOverlay extends StatefulWidget {
  const ParentalLockOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<ParentalLockOverlay> createState() => _ParentalLockOverlayState();
}

class _ParentalLockOverlayState extends State<ParentalLockOverlay> {
  final _service = ParentalControlService.instance;
  final _pinPadKey = GlobalKey<ParentalPinPadState>();
  _OverlayStep _step = _OverlayStep.locked;
  String? _pinError;

  void _resetStep() {
    _step = _OverlayStep.locked;
    _pinError = null;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Obx(() {
          final visible = _service.isOverlayVisible;
          final reason = _service.activeLock.value;
          final restSec = _service.restRemainingSeconds.value;
          if (!visible) {
            if (_step != _OverlayStep.locked) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(_resetStep);
              });
            }
            return const SizedBox.shrink();
          }
          return Positioned.fill(
            child: PopScope(
              canPop: false,
              child: _buildLockSurface(context, reason, restSec),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildLockSurface(
    BuildContext context,
    ParentalLockReason reason,
    int restSec,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (IconData icon, String title, String desc) = switch (reason) {
      ParentalLockReason.curfew => (
        Icons.bedtime_rounded,
        '小电视去睡觉啦',
        '现在是作息休息时段（${ParentalControlService.formatMinutesOfDay(Pref.parentalCurfewStartMinutes)} - ${ParentalControlService.formatMinutesOfDay(Pref.parentalCurfewEndMinutes)}）\n早点休息才能长高高哦',
      ),
      ParentalLockReason.eyeRest => (
        Icons.spa_rounded,
        '眼睛休息一下吧',
        '连续看了一会儿啦，看看窗外远处、喝口水\n倒计时结束后就能继续看哦',
      ),
      ParentalLockReason.dailyLimit => (
        Icons.wb_sunny_rounded,
        '今天的视频看够啦',
        '今天已经看了 ${ParentalControlService.formatUsedSummary(_service.dailyUsedSeconds.value)}\n去玩玩积木、画画或休息一下，明天再来看吧',
      ),
      ParentalLockReason.none => (Icons.lock_clock, '休息时间', ''),
    };

    return Material(
      color: cs.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: switch (_step) {
                _OverlayStep.locked => _buildLockedContent(
                  theme,
                  icon,
                  title,
                  desc,
                  reason,
                  restSec,
                ),
                _OverlayStep.enterPin => ParentalPinPad(
                  key: _pinPadKey,
                  title: '家长密码验证',
                  subtitle: '输入 4 位家长密码以临时续时或管理设置',
                  errorText: _pinError,
                  cancelLabel: '返回',
                  onCancel: () => setState(_resetStep),
                  onPinCompleted: (pin) {
                    if (_service.verifyPin(pin)) {
                      setState(() {
                        _step = _OverlayStep.parentActions;
                        _pinError = null;
                      });
                    } else {
                      HapticFeedback.heavyImpact();
                      setState(() => _pinError = '密码错误，请重试');
                      _pinPadKey.currentState?.clear();
                    }
                  },
                ),
                _OverlayStep.parentActions => _buildParentActions(
                  theme,
                  reason,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLockedContent(
    ThemeData theme,
    IconData icon,
    String title,
    String desc,
    ParentalLockReason reason,
    int restSec,
  ) {
    final cs = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.7),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 44, color: cs.onPrimaryContainer),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          desc,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
            height: 1.6,
          ),
          textAlign: TextAlign.center,
        ),
        if (reason == ParentalLockReason.eyeRest) ...[
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            decoration: BoxDecoration(
              color: cs.secondaryContainer.withValues(alpha: 0.55),
              borderRadius: const BorderRadius.all(Radius.circular(16)),
            ),
            child: Text(
              ParentalControlService.formatDurationClock(restSec),
              style: theme.textTheme.displaySmall?.copyWith(
                color: cs.onSecondaryContainer,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
        const SizedBox(height: 36),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            _step = _OverlayStep.enterPin;
            _pinError = null;
          }),
          icon: const Icon(Icons.lock_open_outlined, size: 18),
          label: const Text('家长解锁'),
        ),
      ],
    );
  }

  Widget _buildParentActions(ThemeData theme, ParentalLockReason reason) {
    final cs = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '家长临时管理',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          '今日已看 ${ParentalControlService.formatUsedSummary(_service.dailyUsedSeconds.value)}',
          style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        if (reason == ParentalLockReason.eyeRest) ...[
          FilledButton.tonalIcon(
            onPressed: () {
              _service.skipCurrentEyeRest();
              setState(_resetStep);
            },
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('结束本次护眼休息'),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          spacing: 10,
          children: [
            for (final mins in const [10, 15, 30])
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () {
                    _service.grantExtraMinutes(mins);
                    setState(_resetStep);
                  },
                  child: Text('+$mins 分钟'),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () {
            _service.bypassForToday();
            setState(_resetStep);
          },
          icon: const Icon(Icons.today_outlined, size: 18),
          label: const Text('今日暂时解除限制（明日自动恢复）'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () {
            setState(_resetStep);
            Get.to(() => const ParentalControlPage());
          },
          icon: const Icon(Icons.shield_outlined, size: 18),
          label: const Text('打开家长控制设置'),
        ),
        const SizedBox(height: 14),
        TextButton(
          onPressed: () => setState(_resetStep),
          child: Text('返回锁定页', style: TextStyle(color: cs.outline)),
        ),
      ],
    );
  }
}
