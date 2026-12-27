import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:path/path.dart' as path;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

class JapaneseLocalAsrResult {
  const JapaneseLocalAsrResult({
    required this.text,
    required this.tokens,
    required this.timestamps,
  });

  final String text;
  final List<String> tokens;
  final List<double> timestamps;
}

/// A long-lived isolate hosting one local recognizer.
///
/// Loading the model is expensive, so the isolate is reused for all speech
/// segments of one transcription job. The isolate only talks to the main
/// isolate through ports; the native FFI calls never touch the UI isolate.
class JapaneseLocalAsrSession {
  JapaneseLocalAsrSession._(
    this._isolate,
    this._responsePort,
    this._commands,
    this._subscription,
    this._pending,
  );

  final Isolate _isolate;
  final ReceivePort _responsePort;
  final SendPort _commands;
  final StreamSubscription<Object?> _subscription;
  final Map<int, Completer<Map<String, Object?>>> _pending;

  bool _closed = false;
  int _nextRequestId = 0;

  static Future<JapaneseLocalAsrSession> open(
    JapaneseLocalAsrModel model,
  ) async {
    if (!await model.isInstalled()) {
      throw JapaneseLocalAsrException('本地 ${model.displayName} 模型尚未下载');
    }

    final responsePort = ReceivePort();
    final handshake = Completer<SendPort>();
    final pending = <int, Completer<Map<String, Object?>>>{};
    final subscription = responsePort.listen((message) {
      if (message is SendPort) {
        if (!handshake.isCompleted) handshake.complete(message);
        return;
      }
      if (message is Map) {
        final response = Map<String, Object?>.from(message);
        final id = response['id'];
        if (id is int) {
          final completer = pending.remove(id);
          if (completer != null && !completer.isCompleted) {
            completer.complete(response);
          }
        } else if (!handshake.isCompleted && response['error'] != null) {
          handshake.completeError(
            JapaneseLocalAsrException(response['error'].toString()),
          );
        }
        return;
      }
      if (!handshake.isCompleted && message is List && message.isNotEmpty) {
        handshake.completeError(
          JapaneseLocalAsrException('本地识别引擎启动失败：${message.first}'),
        );
      }
    });

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _japaneseLocalAsrWorker,
        _JapaneseLocalAsrWorkerStart(
          responsePort: responsePort.sendPort,
          modelDirectory: model.directoryPath,
          familyName: model.family.name,
          featureDim: model.featureDim,
        ),
        debugName: 'JapaneseLocalAsr',
        onError: responsePort.sendPort,
        onExit: responsePort.sendPort,
      );
      final commands = await handshake.future.timeout(
        const Duration(seconds: 180),
        onTimeout: () => throw const JapaneseLocalAsrException('本地模型加载超时'),
      );
      return JapaneseLocalAsrSession._(
        isolate,
        responsePort,
        commands,
        subscription,
        pending,
      );
    } catch (e) {
      isolate?.kill(priority: Isolate.immediate);
      await subscription.cancel();
      responsePort.close();
      if (e is JapaneseLocalAsrException) rethrow;
      throw JapaneseLocalAsrException('本地模型加载失败：$e');
    }
  }

  Future<JapaneseLocalAsrResult> transcribePcm(Uint8List pcm) async {
    if (_closed) {
      throw const JapaneseLocalAsrException('本地识别引擎已关闭');
    }
    final id = ++_nextRequestId;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    _commands.send(<String, Object?>{'id': id, 'pcm': pcm});
    final response = await completer.future;
    final error = response['error'];
    if (error != null) {
      throw JapaneseLocalAsrException(error.toString());
    }
    final rawTokens = response['tokens'];
    final rawTimestamps = response['timestamps'];
    return JapaneseLocalAsrResult(
      text: response['text']?.toString() ?? '',
      tokens: rawTokens is List
          ? [for (final value in rawTokens) value?.toString() ?? '']
          : const [],
      timestamps: rawTimestamps is List
          ? [
              for (final value in rawTimestamps)
                if (value is num) value.toDouble(),
            ]
          : const [],
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _commands.send(const <String, Object?>{'type': 'dispose'});
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } catch (_) {}
    _isolate.kill(priority: Isolate.immediate);
    await _subscription.cancel();
    _responsePort.close();
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const JapaneseLocalAsrException('本地识别已取消'),
        );
      }
    }
    _pending.clear();
  }
}

class _JapaneseLocalAsrWorkerStart {
  const _JapaneseLocalAsrWorkerStart({
    required this.responsePort,
    required this.modelDirectory,
    required this.familyName,
    required this.featureDim,
  });

  final SendPort responsePort;
  final String modelDirectory;
  final String familyName;
  final int featureDim;
}

@pragma('vm:entry-point')
void _japaneseLocalAsrWorker(_JapaneseLocalAsrWorkerStart start) {
  final commandPort = ReceivePort();
  sherpa_onnx.OfflineRecognizer? recognizer;

  try {
    sherpa_onnx.initBindings();
    final family = JapaneseLocalAsrFamily.values.byName(start.familyName);
    final modelConfig = switch (family) {
      JapaneseLocalAsrFamily.moonshine => sherpa_onnx.OfflineModelConfig(
        moonshine: sherpa_onnx.OfflineMoonshineModelConfig(
          encoder: path.join(start.modelDirectory, 'encoder_model.ort'),
          mergedDecoder: path.join(
            start.modelDirectory,
            'decoder_model_merged.ort',
          ),
        ),
        tokens: path.join(start.modelDirectory, 'tokens.txt'),
        numThreads: 4,
        debug: false,
        provider: 'cpu',
      ),
      JapaneseLocalAsrFamily.nemoTransducer => sherpa_onnx.OfflineModelConfig(
        transducer: sherpa_onnx.OfflineTransducerModelConfig(
          encoder: path.join(start.modelDirectory, 'encoder.int8.onnx'),
          decoder: path.join(start.modelDirectory, 'decoder.int8.onnx'),
          joiner: path.join(start.modelDirectory, 'joiner.int8.onnx'),
        ),
        tokens: path.join(start.modelDirectory, 'tokens.txt'),
        modelType: 'nemo_transducer',
        numThreads: 4,
        debug: false,
        provider: 'cpu',
      ),
      JapaneseLocalAsrFamily.transducer => sherpa_onnx.OfflineModelConfig(
        transducer: sherpa_onnx.OfflineTransducerModelConfig(
          encoder: path.join(start.modelDirectory, 'encoder.q8.onnx'),
          decoder: path.join(start.modelDirectory, 'decoder.onnx'),
          joiner: path.join(start.modelDirectory, 'joiner.onnx'),
        ),
        tokens: path.join(start.modelDirectory, 'tokens.txt'),
        modelType: 'transducer',
        numThreads: 4,
        debug: false,
        provider: 'cpu',
      ),
    };
    final config = sherpa_onnx.OfflineRecognizerConfig(
      feat: sherpa_onnx.FeatureConfig(featureDim: start.featureDim),
      model: modelConfig,
    );
    recognizer = sherpa_onnx.OfflineRecognizer(config);
    start.responsePort.send(commandPort.sendPort);

    commandPort.listen((message) {
      if (message is! Map) return;
      if (message['type'] == 'dispose') {
        recognizer?.free();
        recognizer = null;
        commandPort.close();
        return;
      }

      final rawId = message['id'];
      final id = rawId is int ? rawId : -1;
      try {
        final pcm = message['pcm'];
        if (pcm is! Uint8List) {
          throw const FormatException('音频数据格式不正确');
        }
        final result = _recognizePcm(recognizer!, pcm);
        start.responsePort.send(<String, Object?>{
          'id': id,
          'text': result.text,
          'tokens': result.tokens,
          'timestamps': result.timestamps,
        });
      } catch (e) {
        start.responsePort.send(<String, Object?>{'id': id, 'error': '$e'});
      }
    });
  } catch (e) {
    recognizer?.free();
    commandPort.close();
    start.responsePort.send(<String, Object?>{'error': '$e'});
  }
}

JapaneseLocalAsrResult _recognizePcm(
  sherpa_onnx.OfflineRecognizer recognizer,
  Uint8List pcm,
) {
  final samples = pcm16ToFloat32(pcm);
  if (samples.isEmpty) {
    return const JapaneseLocalAsrResult(
      text: '',
      tokens: [],
      timestamps: [],
    );
  }
  final stream = recognizer.createStream();
  try {
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    recognizer.decode(stream);
    final result = recognizer.getResult(stream);
    return JapaneseLocalAsrResult(
      text: result.text,
      tokens: result.tokens,
      timestamps: result.timestamps,
    );
  } finally {
    stream.free();
  }
}

/// Converts signed 16-bit little-endian mono PCM to normalized floats.
Float32List pcm16ToFloat32(Uint8List pcm) {
  final sampleCount = pcm.lengthInBytes ~/ 2;
  final samples = Float32List(sampleCount);
  final data = ByteData.sublistView(pcm);
  for (var i = 0; i < sampleCount; i++) {
    samples[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return samples;
}
