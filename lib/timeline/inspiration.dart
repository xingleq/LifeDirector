import 'dart:math';
import 'package:flutter/material.dart';
import '../data/journal.dart';
import 'capture.dart';

typedef Prompt = ({String text, String action, Source source});
const _ideas = <Prompt>[
  (source: Source.camera, action: '拍一张', text: '光在房间里走了一整天。这一刻，它停在了哪里？'),
  (source: Source.video, action: '拍视频', text: '留十秒钟给路过的风，看看它把什么轻轻吹动了。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '有些谢谢，来不及当面说。趁还记得那一刻，把它说给未来的自己听。',
  ),
  (source: Source.camera, action: '拍一张', text: '选一件陪了你很久的东西，拍下岁月留在它身上的小小痕迹。'),
  (source: Source.video, action: '拍视频', text: '给今天留一小段原声。水开的咕嘟声，窗外的鸟鸣，都值得听一听。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '今天，有谁替你接住了一点疲惫？把那一刻说出来，再轻轻道声谢谢。',
  ),
  (source: Source.camera, action: '拍一张', text: '如果今天是一张明信片，你会把哪一幕放在正面？'),
  (source: Source.video, action: '拍视频', text: '把镜头停在窗边一会儿。让一朵云、一片树影，替今天写几行字。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '也给自己留一句谢谢吧。为了今天那件只有你知道、却认真做完的事。',
  ),
  (source: Source.camera, action: '拍一张', text: '在熟悉的角落找一种喜欢的颜色，留住它今天的样子。'),
  (source: Source.video, action: '拍视频', text: '一杯茶慢慢舒展，一盏灯刚刚亮起。把这段小小的变化留下来。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '想一想，有哪一句温柔的话，你到现在还记得？给说这句话的人留一段感谢。',
  ),
  (
    source: Source.camera,
    action: '拍一张',
    text: '抬头看看，今天的天空是什么颜色？拍一小片，留给忙得没空抬头的日子。',
  ),
  (source: Source.video, action: '拍视频', text: '走一小段你常走的路。多年以后，最想重走的也许就是这一段。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '有的人，把关心藏在一句「到了告诉我」里。想起谁了？给他留一句谢谢。',
  ),
  (
    source: Source.camera,
    action: '拍一张',
    text: '给今天的饭桌拍张照。过些年，也许还能从照片里闻见热汤的香气。',
  ),
  (source: Source.video, action: '拍视频', text: '拍一拍手上正在做的事。熟练也好，笨拙也好，这是今天的你。'),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '想起一个曾经耐心等你的人。那时没说出口的谢谢，今天可以慢慢说。',
  ),
  (source: Source.camera, action: '拍一张', text: '今天有什么让你停了一下脚步？让镜头也在那儿多停一会儿。'),
  (source: Source.video, action: '拍视频', text: '风吹书页，雨落窗台。找一段有节奏的声音，拍下它从哪里来。'),
  (source: Source.voice, action: '说声谢谢', text: '有些善意很小，小到只有你还记得。今天，替那一刻留一声谢谢。'),
  (source: Source.camera, action: '拍一张', text: '把镜头放低一点。看看平时匆匆走过的地方，藏着怎样的小风景。'),
  (
    source: Source.video,
    action: '拍视频',
    text: '拍下今天第一次让你笑起来的东西。留一点快乐，给以后偶然翻到它的你。',
  ),
  (
    source: Source.voice,
    action: '说声谢谢',
    text: '谁曾认真听你讲完一件小事？把那天的心情，和一句谢谢，一起留下。',
  ),
];

Prompt promptFor(DateTime day, int step) {
  final r = Random(day.year * 10000 + day.month * 100 + day.day);
  final order = <int>[0, 1, 2]..shuffle(r);
  final batch = r.nextInt(_ideas.length ~/ 3);
  return _ideas[((batch + step ~/ 3) * 3 + order[step % 3]) % _ideas.length];
}

class Inspiration extends StatelessWidget {
  const Inspiration({
    super.key,
    required this.idea,
    required this.onCapture,
    required this.onNext,
    required this.onHide,
  });
  final Prompt idea;
  final ValueChanged<Capture>? onCapture;
  final VoidCallback onNext, onHide;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.primaryContainer, colors.surfaceContainerLow],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 1, 7, 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '今日灵感',
                      style: TextStyle(
                        fontSize: 13,
                        letterSpacing: 1,
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onHide,
                    tooltip: '今天收起',
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topLeft,
                  child: Text(
                    idea.text,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.58,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: onCapture == null
                        ? null
                        : () => onCapture!(idea.source.kind!),
                    icon: Icon(idea.source.icon, size: 17),
                    label: Text(idea.action),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: onNext,
                    icon: const Icon(Icons.shuffle_rounded, size: 16),
                    label: const Text('换一句'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
