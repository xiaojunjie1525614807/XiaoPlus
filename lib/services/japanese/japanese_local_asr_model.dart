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
    this.sourceName,
  });

  final String name;
  final String sha256;
  final int size;

  /// Name in the upstream repository when it differs from [name].
  final String? sourceName;
}

enum JapaneseLocalAsrFamily { moonshine, nemoTransducer, transducer }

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
    this.featureDim = 80,
    this.isLegacy = false,
  });

  static const String moonshineId = 'moonshine-base-ja-quantized-2026-02-27';
  static const String haasV1Id = 'sherpa-onnx-nemo-haas-ja-v1.0-int8';
  static const String haasV15Id = 'sherpa-onnx-nemo-haas-ja-v1.5-int8';
  static const String kanariaId = 'parakeet-kanaria-v1.0-q8';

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

  /// Parakeet Inc.'s compact, CPU-friendly Japanese RNN-T model
  /// (Apache-2.0), exported to ONNX for sherpa-onnx.
  static const JapaneseLocalAsrModel kanaria = JapaneseLocalAsrModel(
    id: kanariaId,
    displayName: 'Kanaria',
    shortName: 'Kanaria',
    version: 'v1.0',
    summary: '日语专用快速 · 约 274 MB',
    modelCardUrl: 'https://huggingface.co/Parakeet-Inc/kanaria',
    family: JapaneseLocalAsrFamily.transducer,
    files: [
      JapaneseLocalAsrModelFile(
        name: 'encoder.q8.onnx',
        sha256:
            '462b7554baad4a64ec9272cfe5126904c296c5be7e6ca6ada9aa4709d33af115',
        size: 264416316,
      ),
      JapaneseLocalAsrModelFile(
        name: 'decoder.onnx',
        sha256:
            'c707b1ec5a984187731492ffe7fdcf71d07c3100d00994df95407dd0814b456b',
        size: 11796276,
      ),
      JapaneseLocalAsrModelFile(
        name: 'joiner.onnx',
        sha256:
            'd5adbd7cc44de800307c89b55dfc3f6aa7888b071c553e367618c563d5f9071e',
        size: 10748942,
      ),
      JapaneseLocalAsrModelFile(
        name: 'tokens.txt',
        sha256:
            '591d1ef10411dda0bda1d01c3d7f17d3e6b9bdf4127b617186fae724fd1ba254',
        size: 45861,
      ),
    ],
    expectedBytes: 287007395,
    downloadBaseUrls: [
      'https://huggingface.co/Parakeet-Inc/kanaria/resolve/main/onnx/v1_0/',
      'https://hf-mirror.com/Parakeet-Inc/kanaria/resolve/main/onnx/v1_0/',
    ],
    isFast: true,
  );

  /// Third Intelligence's Haas-ja v1.5 (Apache-2.0), using the community
  /// sherpa-onnx conversion. It uses a 128-bin mel frontend.
  static const JapaneseLocalAsrModel haasV15 = JapaneseLocalAsrModel(
    id: haasV15Id,
    displayName: 'Haas-ja',
    shortName: 'Haas v1.5',
    version: 'v1.5 社区版',
    summary: '日语专用高精度 · 约 866 MB',
    modelCardUrl:
        'https://huggingface.co/sakurasui/'
        'Haas-ja-v1.5-sherpa-onnx-int8',
    family: JapaneseLocalAsrFamily.nemoTransducer,
    files: [
      JapaneseLocalAsrModelFile(
        name: 'encoder.int8.onnx',
        sha256:
            '11a61a5faa17362deddd874aeb1c14a5500ef6674d2d195c27f3d8100e420269',
        size: 879748302,
      ),
      JapaneseLocalAsrModelFile(
        name: 'decoder.int8.onnx',
        sourceName: 'decoder.onnx',
        sha256:
            'b0a2ea6c122a44ba4ebaf8eda5f166c7de3598dc81668df8f232c198fa85d717',
        size: 15793936,
      ),
      JapaneseLocalAsrModelFile(
        name: 'joiner.int8.onnx',
        sourceName: 'joiner.onnx',
        sha256:
            '2ca1343a85c5d4873fc20ce92f3a6bdfcf881ff2474916a2109f3267b532183b',
        size: 12158641,
      ),
      JapaneseLocalAsrModelFile(
        name: 'tokens.txt',
        sha256:
            'ec78b13c5d9f156cf0d5fdbd6b5aec5785680f319c92630c11d5d11b14b83a84',
        size: 28704,
      ),
    ],
    expectedBytes: 907729583,
    downloadBaseUrls: [
      'https://huggingface.co/sakurasui/'
          'Haas-ja-v1.5-sherpa-onnx-int8/resolve/main/',
      'https://hf-mirror.com/sakurasui/'
          'Haas-ja-v1.5-sherpa-onnx-int8/resolve/main/',
    ],
    isFast: false,
    featureDim: 128,
  );

  /// Third Intelligence's Japanese-specific Parakeet-TDT model (Apache-2.0),
  /// exported to ONNX by sherpa-onnx.
  ///
  /// Kept for users who already downloaded it. New installations should use
  /// [haasV15].
  static const JapaneseLocalAsrModel haasV1 = JapaneseLocalAsrModel(
    id: haasV1Id,
    displayName: 'Haas-ja',
    shortName: 'Haas v1.0',
    version: 'v1.0',
    summary: '旧版 · 约 629 MB',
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
    isLegacy: true,
  );

  static const List<JapaneseLocalAsrModel> values = [
    moonshine,
    kanaria,
    haasV15,
    haasV1,
  ];
  static const String defaultId = moonshineId;

  final String id;
  final String displayName;
  final String shortName;
  final String version;
  final String summary;
  final String modelCardUrl;
  final JapaneseLocalAsrFamily family;

  /// Whether this model's recognizer returns token-level timestamps.
  bool get supportsTokenTimings => family != JapaneseLocalAsrFamily.moonshine;
  final List<JapaneseLocalAsrModelFile> files;
  final int expectedBytes;
  final List<String> downloadBaseUrls;
  final bool isFast;
  final int featureDim;
  final bool isLegacy;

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

  String urlFor(String name, {int baseIndex = 0}) {
    for (final modelFile in files) {
      if (modelFile.name == name) {
        return '${downloadBaseUrls[baseIndex]}'
            '${modelFile.sourceName ?? modelFile.name}';
      }
    }
    return '${downloadBaseUrls[baseIndex]}$name';
  }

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
