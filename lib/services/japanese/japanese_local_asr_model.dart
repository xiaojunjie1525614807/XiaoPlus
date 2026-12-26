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

/// Manages the on-device Moonshine Base JA model.
///
/// The model is intentionally downloaded on demand instead of being bundled
/// into the APK. All files are verified with SHA-256 before the model is
/// considered installed.
abstract final class JapaneseLocalAsrModel {
  static const String id = 'moonshine-base-ja-quantized-2026-02-27';
  static const String displayName = 'Moonshine Base JA';
  static const String version = '2026-02-27';
  static const String modelCardUrl =
      'https://huggingface.co/csukuangfj2/'
      'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27';
  static const String licenseUrl = '$modelCardUrl/blob/main/LICENSE';

  static const List<JapaneseLocalAsrModelFile> files = [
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
  ];

  static const int expectedBytes = 141300590;

  static const List<String> downloadBaseUrls = [
    'https://huggingface.co/csukuangfj2/'
        'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27/resolve/main/',
    'https://hf-mirror.com/csukuangfj2/'
        'sherpa-onnx-moonshine-base-ja-quantized-2026-02-27/resolve/main/',
  ];

  static String get directoryPath => path.join(
    appSupportDirPath,
    'japanese_asr',
    'models',
    id,
  );

  static String filePath(String name) => path.join(directoryPath, name);

  static String urlFor(String name, {int baseIndex = 0}) =>
      '${downloadBaseUrls[baseIndex]}$name';

  static Future<bool> isInstalled() async {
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
  /// starting the whole 135 MB transfer again.
  static Future<void> download({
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

  static Future<void> delete() async {
    final directory = Directory(directoryPath);
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  }
}
