import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:kana_kit/kana_kit.dart';
import 'package:mecab_for_flutter/mecab_for_flutter.dart';
import 'package:path_provider/path_provider.dart';

/// On-device Japanese morphological analyzer backed by MeCab + IPADIC.
///
/// The dictionary archive is bundled with the app and extracted into the
/// application support directory the first time study mode is used.
class JapaneseMorphAnalyzer {
  JapaneseMorphAnalyzer._();

  static final JapaneseMorphAnalyzer instance = JapaneseMorphAnalyzer._();

  static const String _dictionaryAsset = 'assets/mecab/ipadic.zip';
  static const String _dictionaryFolder = 'ipadic';
  static const String _dictionarySupportFolder = 'japanese_study';
  static const KanaKit _kanaKit = KanaKit();

  Mecab? _mecab;
  Future<void>? _initializing;

  bool get isSupported =>
      Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.isWindows;

  bool get isInitialized => _mecab != null;

  Future<void> ensureInitialized() {
    final mecab = _mecab;
    if (mecab != null) return Future.value();
    return _initializing ??= _initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initialize() async {
    if (!isSupported) {
      throw UnsupportedError('当前平台暂不支持日语分析');
    }
    final supportDir = await getApplicationSupportDirectory();
    final dictDir = Directory(
      '${supportDir.path}/$_dictionarySupportFolder/$_dictionaryFolder',
    );
    if (!File('${dictDir.path}/sys.dic').existsSync() ||
        !File('${dictDir.path}/mecabrc').existsSync()) {
      await dictDir.create(recursive: true);
      final data = await rootBundle.load(_dictionaryAsset);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await compute(_extractDictionary, <Object>[bytes, dictDir.path]);
    }

    final mecab = Mecab();
    await mecab.init(null, dictDir.path, true);
    _mecab = mecab;
  }

  Future<List<JapaneseToken>> analyze(String text) async {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];
    await ensureInitialized();
    final nodes = _mecab!.parse(normalized);
    final tokens = <JapaneseToken>[];
    for (final node in nodes) {
      final token = tokenFromNode(node);
      if (token != null) tokens.add(token);
    }
    return tokens;
  }

  static JapaneseToken? tokenFromNode(TokenNode node) {
    final surface = node.surface;
    if (surface.trim().isEmpty || surface == 'EOS') return null;

    final features = node.features;
    String feature(int index) => index < features.length ? features[index] : '';

    final partOfSpeech = feature(0);
    final rawDetail = feature(1);
    final detail = rawDetail == '*' ? '' : rawDetail;
    final rawBaseForm = feature(6);
    final baseForm = rawBaseForm.isEmpty || rawBaseForm == '*'
        ? surface
        : rawBaseForm;
    final rawPronunciation = feature(8);
    final pronunciation = rawPronunciation.isEmpty || rawPronunciation == '*'
        ? ''
        : rawPronunciation;
    final pronunciationHiragana = pronunciation.isEmpty
        ? ''
        : _kanaKit.toHiragana(pronunciation);

    final isSymbol = partOfSpeech == '記号';
    final hasKanji = JapaneseToken.containsKanji(surface);
    final rawReading = feature(7);
    var reading = '';
    if (!isSymbol && rawReading.isNotEmpty && rawReading != '*') {
      reading = _kanaKit.toHiragana(rawReading);
    } else if (!isSymbol && !hasKanji) {
      reading = _kanaKit.toHiragana(surface);
    }

    var romaji = '';
    if (!isSymbol) {
      // Pronunciation handles particles (は -> ワ, へ -> エ) better than the
      // dictionary reading form.
      final source = pronunciationHiragana.isNotEmpty
          ? pronunciationHiragana
          : reading.isNotEmpty
          ? reading
          : hasKanji
          ? ''
          : surface;
      if (source.isNotEmpty) {
        romaji = _kanaKit.toRomaji(source);
      }
    }

    return JapaneseToken(
      surface: surface,
      reading: isSymbol ? '' : reading,
      romaji: romaji,
      partOfSpeech: partOfSpeech,
      partOfSpeechDetail: detail,
      baseForm: baseForm,
      pronunciation: pronunciation,
    );
  }
}

/// Runs in a worker isolate so that the one-time dictionary extraction does
/// not stall the UI thread.
int _extractDictionary(List<Object> args) {
  final bytes = args[0] as List<int>;
  final targetPath = args[1] as String;
  final archive = ZipDecoder().decodeBytes(bytes);
  const prefix = 'ipadic/';
  var extracted = 0;
  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    final name = entry.name;
    if (name.startsWith('__MACOSX/') || !name.startsWith(prefix)) continue;
    final relative = name.substring(prefix.length);
    if (relative.isEmpty) continue;
    final file = File('$targetPath/$relative');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(entry.content, flush: true);
    extracted++;
  }
  return extracted;
}
