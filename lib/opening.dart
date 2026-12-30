import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Opening extends StatelessWidget {
  const Opening({super.key, this.onEnter, this.replay = false});
  final VoidCallback? onEnter;
  final bool replay;
  @override
  Widget build(BuildContext context) {
    final welcome = onEnter != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        systemNavigationBarColor: const Color(0xff0d0b2b),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xff0d0b2b),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: const Alignment(0, -.28),
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.white,
                    Colors.white,
                    Colors.transparent,
                  ],
                  stops: [0, .09, .91, 1],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: Image.asset(
                  'assets/brand/${welcome ? 'welcome' : 'launch'}.png',
                  fit: BoxFit.contain,
                  width: double.infinity,
                  semanticLabel: welcome
                      ? '生活没有剧本，但你可以决定，哪些瞬间值得被留下。'
                      : 'Life Director，做自己人生的导演',
                  errorBuilder: (_, _, _) => Center(
                    child: Text(
                      welcome
                          ? '生活没有剧本，\n但你可以决定，\n哪些瞬间值得被留下。'
                          : 'Life Director\n做自己人生的导演',
                      style: const TextStyle(
                        color: Color(0xffffdfab),
                        fontSize: 23,
                        height: 1.8,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (welcome)
              Align(
                alignment: Alignment.bottomCenter,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffffddad),
                        foregroundColor: const Color(0xff32213c),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 14,
                        ),
                      ),
                      onPressed: onEnter,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      iconAlignment: IconAlignment.end,
                      label: Text(replay ? '返回' : '开始记录'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
