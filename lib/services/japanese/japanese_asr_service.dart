import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_session.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timing.dart';
import 'package:PiliPlus/services/japanese/qwen_asr_client.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:dio/dio.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as path;

class JapaneseAsrAudioSegment {
  const JapaneseAsrAudioSegment(this.start, this.end);

  final Duration start;
  final Duration end;
}

class JapaneseAsrException implements Exception {
  const JapaneseAsrException(this.message);

  final String message;

  @override
  String toString() => message;
}

class JapaneseAsrCancelled implements Exception {
  const JapaneseAsrCancelled();
}

class JapaneseAsrCancelToken {
  final CancelToken dio = CancelToken();

  bool _cancelled = false;
  int? _ffmpegSessionId;

  bool get isCancelled => _cancelled;

  void bindFfmpegSession(int? sessionId) {
    _ffmpegSessionId = sessionId;
  }

  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    if (!dio.isCancelled) {
      dio.cancel('cancelled');
    }
    final sessionId = _ffmpegSessionId;
    if (sessionId != null) {
      await FFmpegKit.cancel(sessionId);
    }
  }
}

/// Downloads the video's audio, detects speech boundaries and transcribes the
/// result with the Bailian Qwen ASR API.
class JapaneseAsrService {
  JapaneseAsrService({QwenAsrClient Function(JapaneseAsrConfig)? clientFactory})
    : _clientFactory = clientFactory ?? QwenAsrClient.new;

  final QwenAsrClient Function(JapaneseAsrConfig) _clientFactory;

  static const Duration maxSegmentDuration = Duration(seconds: 25);
  static const int _concurrency = 3;

  static String cacheKey({
    required String bvid,
    required int aid,
    required int cid,
    String? variant,
  }) {
    final id = bvid.trim().isNotEmpty ? bvid.trim() : 'av$aid';
    final base = '${id}_$cid';
    final suffix = variant?.trim() ?? '';
    return suffix.isEmpty ? base : '${base}_$suffix';
  }

  Future<List<JapaneseSubtitleCue>> transcribe({
    required String audioUrl,
    required String referer,
    required JapaneseAsrConfig config,
    required JapaneseAsrEngine engine,
    JapaneseLocalAsrModel? localModel,
    required JapaneseAsrCancelToken cancelToken,
    required void Function(String status) onStatus,
    required void Function(int done, int total) onProgress,
  }) async {
    if (engine == JapaneseAsrEngine.auto) {
      throw const JapaneseAsrException('请先选择本地或云端识别方式');
    }
    if (engine == JapaneseAsrEngine.cloud && !config.isCloudConfigured) {
      throw const JapaneseAsrException('请先在设置中配置百炼 API Host 和 API Key');
    }
    if (engine == JapaneseAsrEngine.local) {
      if (localModel == null) {
        throw const JapaneseAsrException('未选择本地识别模型');
      }
      if (!await localModel.isInstalled()) {
        throw JapaneseAsrException(
          '本地 ${localModel.shortName} 模型尚未下载，请先在设置中下载模型',
        );
      }
    }
    if (audioUrl.trim().isEmpty) {
      throw const JapaneseAsrException('当前视频没有可用的音轨');
    }

    final tempRoot = Directory(path.join(tmpDirPath, 'japanese_asr'));
    await tempRoot.create(recursive: true);
    final jobDir = await tempRoot.createTemp('job_');
    final audioFile = File(path.join(jobDir.path, 'audio.bin'));
    final pcmFile = File(path.join(jobDir.path, 'audio.pcm'));

    try {
      onStatus('正在下载音轨…');
      await _downloadAudio(
        audioUrl: audioUrl,
        referer: referer,
        target: audioFile,
        cancelToken: cancelToken,
      );
      if (cancelToken.isCancelled) throw const JapaneseAsrCancelled();
      onStatus('正在提取音频…');
      final args = <String>[
        '-y',
        '-hide_banner',
        '-nostats',
        '-i',
        audioFile.path,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-af',
        'silencedetect=noise=-35dB:d=0.35',
        '-f',
        's16le',
        pcmFile.path,
      ];
      final session = await _runFfmpeg(args, cancelToken);
      if (cancelToken.isCancelled) throw const JapaneseAsrCancelled();
      final logs = await session.getOutput() ?? '';
      final byteLength = await pcmFile.length();
      if (byteLength < 2) {
        throw const JapaneseAsrException('没有读取到音频数据');
      }
      final duration = Duration(
        microseconds: (byteLength * 1000000 / 32000).round(),
      );

      onStatus('正在切分日语语音…');
      final segments = parseVoiceSegments(logs, duration);
      if (segments.isEmpty) {
        throw const JapaneseAsrException('没有检测到可识别的日语语音');
      }

      onProgress(0, segments.length);
      onStatus('正在识别日语语音…');
      if (engine == JapaneseAsrEngine.local) {
        onStatus('正在加载本地 ${localModel!.shortName} 模型…');
        final localSession = await JapaneseLocalAsrSession.open(localModel);
        try {
          return await _transcribeLocally(
            session: localSession,
            segments: segments,
            pcmFile: pcmFile,
            byteLength: byteLength,
            cancelToken: cancelToken,
            onProgress: onProgress,
            onStatus: onStatus,
          );
        } finally {
          await localSession.close();
        }
      }
      final client = _clientFactory(config);
      final cues = <JapaneseSubtitleCue>[];
      final raf = await pcmFile.open();
      var completed = 0;
      try {
        for (
          var startIndex = 0;
          startIndex < segments.length;
          startIndex += _concurrency
        ) {
          if (cancelToken.isCancelled) {
            throw const JapaneseAsrCancelled();
          }
          final endIndex = math.min(
            startIndex + _concurrency,
            segments.length,
          );
          final batch = <Future<String>>[];
          for (var i = startIndex; i < endIndex; i++) {
            final pcm = await _readSegment(
              raf,
              segments[i],
              byteLength,
            );
            if (pcm.isEmpty) {
              batch.add(Future<String>.value(''));
              continue;
            }
            final wav = buildWav(pcm);
            batch.add(
              _retrySegment(
                () => client.recognizeUint8List(
                  wav,
                  cancelToken: cancelToken.dio,
                ),
                cancelToken,
              ),
            );
          }

          final texts = await Future.wait(batch);
          if (cancelToken.isCancelled) {
            throw const JapaneseAsrCancelled();
          }
          for (var i = 0; i < texts.length; i++) {
            final text = texts[i];
            if (text.isEmpty) continue;
            final segment = segments[startIndex + i];
            cues.add(
              JapaneseSubtitleCue(
                start: segment.start,
                end: segment.end,
                text: text,
              ),
            );
          }
          completed += texts.length;
          onProgress(completed, segments.length);
        }
      } finally {
        await raf.close();
      }

      if (cues.isEmpty) {
        throw const JapaneseAsrException('未识别到日语文字');
      }
      return cues;
    } on JapaneseAsrCancelled {
      rethrow;
    } on JapaneseLocalAsrCancelled {
      throw const JapaneseAsrCancelled();
    } on JapaneseLocalAsrException catch (e) {
      if (cancelToken.isCancelled) {
        throw const JapaneseAsrCancelled();
      }
      throw JapaneseAsrException(e.message);
    } on QwenAsrException {
      rethrow;
    } on JapaneseAsrException {
      rethrow;
    } on JapaneseAsrSettingsException catch (e) {
      throw JapaneseAsrException(e.message);
    } on FormatException catch (e) {
      throw JapaneseAsrException(e.message);
    } catch (e) {
      if (cancelToken.isCancelled) {
        throw const JapaneseAsrCancelled();
      }
      throw JapaneseAsrException('AI 语音识别失败：$e');
    } finally {
      try {
        await jobDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<List<JapaneseSubtitleCue>> _transcribeLocally({
    required JapaneseLocalAsrSession session,
    required List<JapaneseAsrAudioSegment> segments,
    required File pcmFile,
    required int byteLength,
    required JapaneseAsrCancelToken cancelToken,
    required void Function(String status) onStatus,
    required void Function(int done, int total) onProgress,
  }) async {
    final cues = <JapaneseSubtitleCue>[];
    final raf = await pcmFile.open();
    try {
      onStatus('正在离线识别日语语音…');
      for (var i = 0; i < segments.length; i++) {
        if (cancelToken.isCancelled) throw const JapaneseAsrCancelled();
        final segment = segments[i];
        final pcm = await _readSegment(raf, segment, byteLength);
        if (pcm.isNotEmpty) {
          final result = await session.transcribePcm(pcm);
          final text = QwenAsrClient.extractText(result.text);
          if (text.isNotEmpty) {
            cues.add(
              JapaneseSubtitleCue(
                start: segment.start,
                end: segment.end,
                text: text,
                timing: JapaneseStudyTiming.marksFromTokens(
                  text: text,
                  tokens: result.tokens,
                  timestamps: result.timestamps,
                  base: segment.start,
                ),
              ),
            );
          }
        }
        onProgress(i + 1, segments.length);
      }
    } finally {
      await raf.close();
    }
    if (cues.isEmpty) {
      throw const JapaneseAsrException('未识别到日语文字');
    }
    return cues;
  }

  Future<String> _retrySegment(
    Future<String> Function() action,
    JapaneseAsrCancelToken cancelToken,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (cancelToken.isCancelled) throw const JapaneseAsrCancelled();
      try {
        return await action();
      } on QwenAsrException catch (e) {
        lastError = e;
        if (!e.retryable || attempt == 2) rethrow;
      }
      await Future<void>.delayed(
        Duration(milliseconds: 500 * (1 << attempt)),
      );
    }
    throw lastError ?? const JapaneseAsrException('语音识别失败');
  }

  Future<void> _downloadAudio({
    required String audioUrl,
    required String referer,
    required File target,
    required JapaneseAsrCancelToken cancelToken,
  }) async {
    try {
      await Request.http11Dio.download(
        audioUrl,
        target.path,
        options: Options(
          headers: <String, String>{
            'user-agent': BrowserUa.pc,
            'referer': referer,
            'origin': 'https://www.bilibili.com',
          },
          receiveTimeout: const Duration(minutes: 2),
        ),
        cancelToken: cancelToken.dio,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || cancelToken.isCancelled) {
        throw const JapaneseAsrCancelled();
      }
      throw const JapaneseAsrException('音轨下载失败，请重新打开视频再试');
    } catch (_) {
      if (cancelToken.isCancelled) {
        throw const JapaneseAsrCancelled();
      }
      throw const JapaneseAsrException('音轨下载失败，请重新打开视频再试');
    }
    if (await target.length() < 1) {
      throw const JapaneseAsrException('没有读取到音频数据');
    }
  }

  Future<FFmpegSession> _runFfmpeg(
    List<String> args,
    JapaneseAsrCancelToken cancelToken,
  ) async {
    final completer = Completer<FFmpegSession>();
    final session = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (completed) {
        if (!completer.isCompleted) completer.complete(completed);
      },
    );
    cancelToken.bindFfmpegSession(session.getSessionId());
    if (cancelToken.isCancelled) {
      await FFmpegKit.cancel(session.getSessionId());
    }

    final completed = await completer.future;
    cancelToken.bindFfmpegSession(null);
    if (cancelToken.isCancelled) {
      throw const JapaneseAsrCancelled();
    }
    final returnCode = await completed.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      debugPrint(
        'Japanese ASR ffmpeg failed: ${returnCode?.getValue()}',
      );
      throw const JapaneseAsrException('音频提取失败，请重新打开视频再试');
    }
    return completed;
  }

  static Future<Uint8List> _readSegment(
    RandomAccessFile raf,
    JapaneseAsrAudioSegment segment,
    int fileLength,
  ) async {
    final startByte = segment.start.inMilliseconds * 32;
    if (startByte >= fileLength) return Uint8List(0);
    final requestedEnd = segment.end.inMilliseconds * 32;
    final endByte = requestedEnd > fileLength ? fileLength : requestedEnd;
    final length = endByte - startByte;
    if (length <= 0) return Uint8List(0);
    await raf.setPosition(startByte);
    return raf.read(length);
  }

  /// Parses the `silencedetect` output from FFmpeg and returns the speech
  /// intervals. Long intervals are split so each request stays small.
  static List<JapaneseAsrAudioSegment> parseVoiceSegments(
    String logs,
    Duration duration, {
    Duration maxSegmentDuration = JapaneseAsrService.maxSegmentDuration,
  }) {
    if (duration <= Duration.zero) return const [];
    final durationSeconds = duration.inMicroseconds / 1000000;
    final silences = <(double, double)>[];
    double? silenceStart;

    for (final line in logs.split('\n')) {
      if (line.contains('silence_start:')) {
        silenceStart = _parseSecondsAfter(line, 'silence_start:');
      } else if (line.contains('silence_end:')) {
        final silenceEnd = _parseSecondsAfter(line, 'silence_end:');
        if (silenceStart != null && silenceEnd != null) {
          silences.add((silenceStart, silenceEnd));
        }
        silenceStart = null;
      }
    }
    if (silenceStart != null) {
      silences.add((silenceStart, durationSeconds));
    }

    final normalizedSilences = <(double, double)>[];
    for (final silence in silences) {
      final start = silence.$1.clamp(0.0, durationSeconds).toDouble();
      final end = silence.$2.clamp(0.0, durationSeconds).toDouble();
      if (end > start) normalizedSilences.add((start, end));
    }
    normalizedSilences.sort((a, b) => a.$1.compareTo(b.$1));

    final speech = <(double, double)>[];
    if (normalizedSilences.isEmpty) {
      if (durationSeconds > 0) speech.add((0, durationSeconds));
    } else {
      var cursor = 0.0;
      for (final silence in normalizedSilences) {
        if (silence.$1 > cursor + 0.2) {
          speech.add((cursor, silence.$1));
        }
        cursor = math.max(cursor, silence.$2);
      }
      if (cursor < durationSeconds - 0.2) {
        speech.add((cursor, durationSeconds));
      }
    }

    final result = <JapaneseAsrAudioSegment>[];
    for (final interval in speech) {
      final length = interval.$2 - interval.$1;
      if (length < 0.2) continue;
      final parts = math.max(
        1,
        (length * 1000000 / math.max(1, maxSegmentDuration.inMicroseconds))
            .ceil(),
      );
      final partMicros = length * 1000000 / parts;
      for (var i = 0; i < parts; i++) {
        final start = interval.$1 + partMicros * i / 1000000;
        final end = i == parts - 1
            ? interval.$2
            : interval.$1 + partMicros * (i + 1) / 1000000;
        result.add(
          JapaneseAsrAudioSegment(
            Duration(microseconds: (start * 1000000).round()),
            Duration(microseconds: (end * 1000000).round()),
          ),
        );
      }
    }
    return result;
  }

  static double? _parseSecondsAfter(String line, String marker) {
    final start = line.indexOf(marker);
    if (start < 0) return null;
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(
      line.substring(start + marker.length),
    );
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  /// Builds a 16 kHz mono 16-bit PCM WAV file around [pcm].
  static Uint8List buildWav(
    Uint8List pcm, {
    int sampleRate = 16000,
    int channels = 1,
    int bitsPerSample = 16,
  }) {
    final usableLength = pcm.length - (pcm.length % (bitsPerSample ~/ 8));
    final header = ByteData(44);
    _writeAscii(header, 0, 'RIFF');
    header.setUint32(4, 36 + usableLength, Endian.little);
    _writeAscii(header, 8, 'WAVE');
    _writeAscii(header, 12, 'fmt ');
    header
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, channels, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(
        28,
        sampleRate * channels * (bitsPerSample ~/ 8),
        Endian.little,
      )
      ..setUint16(32, channels * (bitsPerSample ~/ 8), Endian.little)
      ..setUint16(34, bitsPerSample, Endian.little);
    _writeAscii(header, 36, 'data');
    header.setUint32(40, usableLength, Endian.little);

    final wav = Uint8List(44 + usableLength)
      ..setRange(0, 44, header.buffer.asUint8List())
      ..setRange(44, 44 + usableLength, pcm);
    return wav;
  }

  static void _writeAscii(ByteData data, int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(offset + i, value.codeUnitAt(i));
    }
  }
}
