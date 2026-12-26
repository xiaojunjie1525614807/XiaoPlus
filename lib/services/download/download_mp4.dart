import 'dart:io';

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:path/path.dart' as path;
import 'package:saver_gallery/saver_gallery.dart';

class DownloadMp4Exception implements Exception {
  final String message;

  const DownloadMp4Exception(this.message);

  @override
  String toString() => message;
}

abstract final class DownloadMp4 {
  static String fileName(BiliDownloadEntryInfo entry) {
    String name;
    if (entry.ep != null) {
      final episode = entry.showTitle.trim();
      final title = entry.title.trim();
      if (title.isEmpty) {
        name = episode;
      } else if (episode.isEmpty || title == episode) {
        name = title;
      } else {
        name = '$title - $episode';
      }
    } else {
      final title = entry.title.trim();
      final part = entry.pageData?.part?.trim();
      if (title.isEmpty) {
        name = part ?? '';
      } else if (part != null && part.isNotEmpty && part != title) {
        name = '$title - $part';
      } else {
        name = title;
      }
    }
    name = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .trim();
    if (name.isEmpty) {
      name = entry.bvid.isNotEmpty ? entry.bvid : 'video_${entry.cid}';
    }
    if (name.runes.length > 100) {
      name = String.fromCharCodes(name.runes.take(100));
    }
    return '$name.mp4';
  }

  static Future<void> merge({
    required String videoPath,
    String? audioPath,
    required String outputPath,
  }) async {
    final args = mergeArguments(
      videoPath: videoPath,
      audioPath: audioPath,
      outputPath: outputPath,
    );
    final session = await FFmpegKit.executeWithArguments(args);
    final returnCode = await session.getReturnCode();
    if (ReturnCode.isSuccess(returnCode)) {
      return;
    }
    final logs = (await session.getOutput())?.trim();
    throw DownloadMp4Exception(
      logs == null || logs.isEmpty ? '合并音视频失败' : '合并音视频失败：$logs',
    );
  }

  static List<String> mergeArguments({
    required String videoPath,
    String? audioPath,
    required String outputPath,
  }) {
    return <String>[
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      '-i',
      videoPath,
      if (audioPath != null) ...['-i', audioPath],
      '-map',
      '0:v:0',
      if (audioPath != null) ...['-map', '1:a:0?'],
      '-c',
      'copy',
      '-movflags',
      '+faststart',
      outputPath,
    ];
  }

  static Future<String> save({
    required String sourcePath,
    required String fileName,
  }) async {
    if (PlatformUtils.isMobile) {
      if (!await ImageUtils.checkPermissionDependOnSdkInt()) {
        throw const DownloadMp4Exception('没有保存到相册的权限');
      }
      final albumPath = Platform.isAndroid
          ? 'Movies/${Constants.appName}'
          : Constants.appName;
      final result = await SaverGallery.saveFile(
        filePath: sourcePath,
        fileName: fileName,
        albumPath: albumPath,
        skipIfExists: false,
      );
      if (result.isSuccess) {
        return Platform.isAndroid ? '相册 / Movies/${Constants.appName}' : '相册';
      }
      throw DownloadMp4Exception(
        '保存到相册失败${result.errorMessage == null ? '' : '：${result.errorMessage}'}',
      );
    }

    final dir = Directory(downloadPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final target = _uniquePath(downloadPath, fileName);
    await File(sourcePath).copy(target);
    return target;
  }

  static String _uniquePath(String dir, String fileName) {
    var target = path.join(dir, fileName);
    if (!File(target).existsSync()) return target;
    final ext = path.extension(fileName);
    final base = path.basenameWithoutExtension(fileName);
    for (var i = 1; ; i++) {
      target = path.join(dir, '$base ($i)$ext');
      if (!File(target).existsSync()) return target;
    }
  }
}
