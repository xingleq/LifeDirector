import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:record/record.dart';

String durationText(Duration duration) {
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

Future<File?> recordVoice(
  BuildContext context,
  File destination, {
  String? prompt,
}) => showModalBottomSheet<File>(
  context: context,
  isDismissible: false,
  enableDrag: false,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _RecorderSheet(destination, prompt),
);

class _RecorderSheet extends StatefulWidget {
  const _RecorderSheet(this.destination, this.prompt);
  final String? prompt;
  final File destination;

  @override
  State<_RecorderSheet> createState() => _RecorderState();
}

class _RecorderState extends State<_RecorderSheet> with WidgetsBindingObserver {
  final _recorder = AudioRecorder();
  final _clock = Stopwatch();
  Timer? _ticker;
  StreamSubscription<RecordState>? _state;
  StreamSubscription<RecordStop>? _stops;
  bool _busy = true;
  bool _closing = false;
  bool _background = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        _fail('未获得麦克风权限，请在系统设置中允许麦克风后重试。');
        return;
      }
      if (!mounted || _background) return _fail('请返回应用后重试');
      _state = _recorder.onStateChanged().listen((state) {
        if (!mounted || _closing) return;
        if (state == RecordState.pause) _clock.stop();
        if (state == RecordState.record) {
          _clock.start();
          if (_background) _pauseOrResume();
        }
        setState(() {});
      }, onError: (_) => _fail('录音中断，请重试'));
      _stops = _recorder.onStopped().listen((stop) {
        if (!mounted || _closing) return;
        if (stop.path != null && stop.reason != RecordStopReason.error) {
          _closing = true;
          Navigator.pop(context, File(stop.path!));
        } else {
          _fail('录音中断，未能生成完整音频');
        }
      });
      await _recorder.start(
        const RecordConfig(numChannels: 1),
        path: widget.destination.path,
      );
      if (!mounted) return;
      _clock.start();
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_clock.isRunning) setState(() {});
      });
      setState(() => _busy = false);
      if (_background) await _pauseOrResume();
    } catch (_) {
      _fail('无法开始录音，请检查麦克风和存储空间');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    _clock.stop();
    _ticker?.cancel();
    setState(() {
      _error = message;
      _busy = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _background = false;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _background = true;
      if (!_busy && _clock.isRunning) _pauseOrResume();
    }
  }

  Future<void> _pauseOrResume() async {
    if (_busy || _closing) return;
    setState(() => _busy = true);
    try {
      if (_clock.isRunning) {
        await _recorder.pause();
        _clock.stop();
      } else if (!_background) {
        await _recorder.resume();
        _clock.start();
        if (_background) {
          await _recorder.pause();
          _clock.stop();
        }
      }
    } catch (_) {
      _fail('无法切换录音状态，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close(bool save) async {
    if (_busy || _closing) return;
    _closing = true;
    setState(() => _busy = true);
    try {
      if (save) {
        final path = await _recorder.stop();
        if (path == null) throw StateError('录音未完成');
        if (mounted) Navigator.pop(context, File(path));
      } else {
        if (_error == null) await _recorder.cancel();
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {
      _closing = false;
      _fail('无法结束录音，请检查麦克风和存储空间');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state?.cancel();
    _stops?.cancel();
    _ticker?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<File>(
      canPop: false,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.mic_rounded,
                size: 36,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 14),
              if (_error != null) ...[
                Text(_error!, textAlign: TextAlign.center),
                TextButton(
                  onPressed: () => _close(false),
                  child: const Text('关闭'),
                ),
              ] else ...[
                if (widget.prompt != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      widget.prompt!,
                      style: theme.textTheme.titleMedium?.copyWith(
                        height: 1.65,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                Text(
                  _busy
                      ? '处理中…'
                      : _clock.isRunning
                      ? '正在录音'
                      : '已暂停',
                ),
                Text(
                  durationText(_clock.elapsed),
                  style: theme.textTheme.displayMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => _close(false),
                      child: const Text('取消'),
                    ),
                    IconButton.outlined(
                      tooltip: _clock.isRunning ? '暂停录音' : '继续录音',
                      onPressed: _busy ? null : _pauseOrResume,
                      icon: Icon(_clock.isRunning ? Icons.pause : Icons.mic),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _close(true),
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('结束并保存'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
