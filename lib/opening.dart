import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The selected artwork comes as paired panels. Keep the handwritten
/// lettering in frame, including on shorter phones and landscape screens.
class CoverPanel extends StatelessWidget {
  const CoverPanel(
    this.name, {
    super.key,
    this.right = false,
    this.tide = false,
    this.label,
  });
  final String name;
  final bool right, tide;
  final String? label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    image: label != null,
    child: FittedBox(
      fit: tide ? BoxFit.cover : BoxFit.contain,
      clipBehavior: Clip.hardEdge,
      child: ClipRect(
        child: Align(
          widthFactor: .496,
          heightFactor: tide ? .38 : 1,
          alignment: Alignment(right ? 1 : -1, tide ? (right ? .59 : .94) : 0),
          child: Image.asset(
            'assets/brand/$name.png',
            width: 1254,
            height: 1254,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => SizedBox.square(
              dimension: 1254,
              child: Align(
                alignment: Alignment(right ? 1 : -1, 0),
                child: SizedBox(
                  width: 610,
                  child: Text(
                    label ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 40),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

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
            Padding(
              padding: EdgeInsets.only(
                bottom: welcome ? MediaQuery.paddingOf(context).bottom + 49 : 0,
              ),
              child: Align(
                alignment: welcome
                    ? Alignment.topCenter
                    : const Alignment(0, -.58),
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
                    stops: [0, .075, .95, 1],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: CoverPanel(
                    welcome ? 'welcome' : 'launch',
                    right: !welcome,
                    label: welcome
                        ? '生活没有剧本，但你可以决定，哪些瞬间值得被留下。'
                        : 'Life Director，做自己人生的导演',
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
                    padding: const EdgeInsets.only(bottom: 10),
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
