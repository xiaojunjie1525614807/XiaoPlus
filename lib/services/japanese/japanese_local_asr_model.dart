import 'dart:io';

import 'package:PiliPlus/services/japanese/japanese_local_asr_common.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;

class JapaneseLocalAsrModelFile {
  const JapaneseLocalAsrModelFile({
    required this.name,
    required this.sha256,
    required this.size,
  });

  final String name;
  final String sha256;
  final int size;
}

enum JapaneseLocalAsrFamily { moonshine, nemoTransducer }

/// Describes and downloads one on-device Japanese ASR model.
///
/// Models live in separate folders under the app support directory. All files
/// are verified with SHA-256 before a model is considered installed.
class JapaneseLocalAsrModel {
  const JapaneseLocalAsrModel({
    required this.id,
    required this.displayName,
    required this.shortName,
    required this.version,
    required this.summary,
    required this.modelCardUrl,
    required this.family,
    required this.files,
    required this.expectedBytes,
    required this.downloadBaseUrls,
    required this.isFast,
  });

  static const String moonshineId = 'moonshine-base-ja-quantized-2026-02-27';
  static const String haasId = 'sherpa-onnx-nemo-haas-ja-v1.0-int8';

  static const JapaneseLocalAsrModel moonshine = JapaneseLocalAsrModel(
    id: moonshineId,
    displayName: 'Moonshine Base JA',
    shortName: 'Moonshine',
    version: '2026-02-27',
    summary: '快速轻量 · 约 135 MB · 适合手机',
    modelCardUrl:
        'https://huggingface.co/csukuangfj2/'
        'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27',
    family: JapaneseLocalAsrFamily.moonshine,
    files: [
      JapaneseLocalAsrModelFile(
        name: 'encoder_model.ort',
        sha256:
            '3230cafb84d5f08800e60de6f932aad7c69c649a37fa6997fe04fe25f808b56b',
        size: 31326816,
      ),
      JapaneseLocalAsrModelFile(
        name: 'decoder_model_merged.ort',
        sha256:
            '35a522052d2d8695d0dd2870666f088d633111e08cfbed0418f61c4122b4ba25',
        size: 109424424,
      ),
      JapaneseLocalAsrModelFile(
        name: 'tokens.txt',
        sha256:
            '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
        size: 549350,
      ),
    ],
    expectedBytes: 141300590,
    downloadBaseUrls: [
      'https://huggingface.co/csukuangfj2/'
          'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27/resolve/main/',
      'https://hf-mirror.com/csukuangfj2/'
          'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27/resolve/main/',
    ],
    isFast: true,
  );

  /// Third Intelligence's Japanese-specific Parakeet-TDT model (Apache-2.0),
  /// exported to ONNX by sherpa-onnx.
  static const JapaneseLocalAsrModel haas = JapaneseLocalAsrModel(
    id: haasId,
    displayName: 'Haas-ja',
    shortName: 'Haas-ja',
    version: 'v1.0',
    summary: '日语专用高精度 · 约 629 MB · 识别较慢',
    modelCardUrl:
        'https://huggingface.co/csukuangfj/'
        'sherpa-onnx-nemo-haas-ja-v1.0-int8',
    family: JapaneseLocalAsrFamily.nemoTransducer,
    files: [
      JapaneseLocalAsrModelFile(
        name: 'encoder.int8.onnx',
        sha256:
            '3c9223f05eb8fb24901709c8b56cfe56459fa01f6702c824085ca16fd979e16f',
        size: 652283116,
      ),
      JapaneseLocalAsrModelFile(
        name: 'decoder.int8.onnx',
        sha256:
            '908f927904f173b887df5c8b856a0111b813371f92971084ec8bc1eaff996dfa',
        size: 3999407,
      ),
      JapaneseLocalAsrModelFile(
        name: 'joiner.int8.onnx',
        sha256:
            'bbd7583a0cad71cc5314d2076057cf7a36de62f9298f708211d9584a6dbbf196',
        size: 3057993,
      ),
      JapaneseLocalAsrModelFile(
        name: 'tokens.txt',
        sha256:
            'ec78b13c5d9f156cf0d5fdbd6b5aec5785680f319c92630c11d5d11b14b83a84',
        size: 28704,
      ),
      JapaneseLocalAsrModelFile(
        name: 'bpe.vocab',
        sha256:
            '8a2a038302c5d5e255cbd37aeac576270a243afd4ede582505a6601a04e8b16a',
        size: 36881,
      ),
    ],
    expectedBytes: 659406101,
    downloadBaseUrls: [
      'https://huggingface.co/csukuangfj/'
          'sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/',
      'https://hf-mirror.com/csukuangfj/'
          'sherpa-onnx-nemo-haas-ja-v1.0-int8/resolve/main/',
    ],
    isFast: false,
  );

  static const List<JapaneseLocalAsrModel> values = [moonshine, haas];
  static const String defaultId = moonshineId;

  final String id;
  final String displayName;
  final String shortName;
  final String version;
  final String summary;
  final String modelCardUrl;
  final JapaneseLocalAsrFamily family;
  final List<JapaneseLocalAsrModelFile> files;
  final int expectedBytes;
  final List<String> downloadBaseUrls;
  final bool isFast;

  static JapaneseLocalAsrModel byId(String? id) {
    for (final model in values) {
      if (model.id == id) return model;
    }
    return moonshine;
  }

  String get directoryPath => path.join(
    appSupportDirPath,
    'japanese_asr',
    'models',
    id,
  );

  String filePath(String name) => path.join(directoryPath, name);

  String urlFor(String name, {int baseIndex = 0}) =>
      '${downloadBaseUrls[baseIndex]}$name';

  Future<bool> isInstalled() async {
    for (final modelFile in files) {
      final file = File(filePath(modelFile.name));
      if (!file.existsSync() || file.lengthSync() != modelFile.size) {
        return false;
      }
    }
    return true;
  }

  /// Downloads missing model files and verifies their size and SHA-256.
  ///
  /// Completed files are kept, so a failed download can be retried without
  /// starting the whole transfer again.
  Future<void> download({
    required void Function(int received, int total, String currentFile)
    onProgress,
    CancelToken? cancelToken,
  }) async {
    final directory = Directory(directoryPath);
    await directory.create(recursive: true);

    var completedBytes = 0;
    for (final modelFile in files) {
      if (cancelToken?.isCancelled ?? false) {
        throw const JapaneseLocalAsrCancelled();
      }
      final target = File(filePath(modelFile.name));
      if (target.existsSync() && target.lengthSync() == modelFile.size) {
        completedBytes += modelFile.size;
        onProgress(completedBytes, expectedBytes, modelFile.name);
        continue;
      }

      final part = File('${target.path}.part');
      if (part.existsSync()) {
        part.deleteSync();
      }

      Object? lastError;
      var downloaded = false;
      for (
        var baseIndex = 0;
        baseIndex < downloadBaseUrls.length;
        baseIndex++
      ) {
        if (cancelToken?.isCancelled ?? false) {
          throw const JapaneseLocalAsrCancelled();
        }
        final dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 20),
            sendTimeout: const Duration(minutes: 5),
            receiveTimeout: const Duration(minutes: 30),
            followRedirects: true,
            maxRedirects: 5,
          ),
        );
        try {
          await dio.download(
            urlFor(modelFile.name, baseIndex: baseIndex),
            part.path,
            cancelToken: cancelToken,
            deleteOnError: true,
            onReceiveProgress: (received, total) {
              final clamped = received > modelFile.size
                  ? modelFile.size
                  : (received < 0 ? 0 : received);
              onProgress(
                completedBytes + clamped,
                expectedBytes,
                modelFile.name,
              );
            },
          );
          downloaded = true;
          break;
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel ||
              (cancelToken?.isCancelled ?? false)) {
            throw const JapaneseLocalAsrCancelled();
          }
          final status = e.response?.statusCode;
          lastError = status == null
              ? (e.message ?? e.type.name)
              : 'HTTP $status';
        } catch (e) {
          lastError = e.toString();
        } finally {
          dio.close();
        }
      }

      if (!downloaded) {
        try {
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
        throw JapaneseLocalAsrException(
          '模型下载失败'
          '${lastError == null ? '' : '：$lastError'}。'
          '请检查网络，或开启代理后重试。',
        );
      }

      final actualSize = part.lengthSync();
      if (actualSize != modelFile.size) {
        try {
          part.deleteSync();
        } catch (_) {}
        throw const JapaneseLocalAsrException('模型文件大小不正确，请重试');
      }
      final digest = await sha256.bind(part.openRead()).first;
      if (digest.toString() != modelFile.sha256) {
        try {
          part.deleteSync();
        } catch (_) {}
        throw const JapaneseLocalAsrException('模型文件校验失败，请重试');
      }
      if (target.existsSync()) {
        target.deleteSync();
      }
      part.renameSync(target.path);
      completedBytes += modelFile.size;
      onProgress(completedBytes, expectedBytes, modelFile.name);
    }
  }

  Future<void> delete() async {
    final directory = Directory(directoryPath);
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  }
}
