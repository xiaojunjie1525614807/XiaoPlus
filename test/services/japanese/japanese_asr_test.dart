import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_config.dart';
import 'package:PiliPlus/services/japanese/japanese_asr_service.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_client.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_config.dart';
import 'package:PiliPlus/services/japanese/japanese_deepseek_models.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_model.dart';
import 'package:PiliPlus/services/japanese/japanese_local_asr_session.dart';
import 'package:PiliPlus/services/japanese/japanese_study_ai_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_punctuation_cache.dart';
import 'package:PiliPlus/services/japanese/qwen_asr_client.dart';
import 'package:dio/dio.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';

Future<HttpServer> _startDeepSeekServer(String content) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    await request.drain<void>();
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        }),
      );
    await request.response.close();
  });
  return server;
}

void main() {
  group('ASR engine resolution', () {
    JapaneseAsrConfig config({
      JapaneseAsrEngine engine = JapaneseAsrEngine.auto,
      bool cloudConfigured = true,
    }) {
      return JapaneseAsrConfig(
        baseUrl: cloudConfigured
            ? 'https://example.com/compatible-mode/v1'
            : '',
        model: 'qwen3-asr-flash',
        apiKey: cloudConfigured ? 'test-key' : '',
        engine: engine,
      );
    }

    test('defaults to auto', () {
      expect(config().engine, JapaneseAsrEngine.auto);
    });

    test('auto prefers an installed local model', () {
      final runtime = resolveJapaneseAsrRuntime(
        config: config(),
        localModelInstalled: true,
      );
      expect(runtime?.engine, JapaneseAsrEngine.local);
    });

    test('auto falls back to cloud when local is not installed', () {
      final runtime = resolveJapaneseAsrRuntime(
        config: config(),
        localModelInstalled: false,
      );
      expect(runtime?.engine, JapaneseAsrEngine.cloud);
    });

    test('auto returns null when neither engine is ready', () {
      expect(
        resolveJapaneseAsrRuntime(
          config: config(cloudConfigured: false),
          localModelInstalled: false,
        ),
        isNull,
      );
    });

    test('local mode does not silently fall back to cloud', () {
      expect(
        resolveJapaneseAsrRuntime(
          config: config(engine: JapaneseAsrEngine.local),
          localModelInstalled: false,
        ),
        isNull,
      );
    });

    test('cloud mode does not silently fall back to local', () {
      expect(
        resolveJapaneseAsrRuntime(
          config: config(
            engine: JapaneseAsrEngine.cloud,
            cloudConfigured: false,
          ),
          localModelInstalled: true,
        ),
        isNull,
      );
    });
  });

  group('local Moonshine metadata', () {
    test('declares the three required files with the expected size', () {
      expect(
        JapaneseLocalAsrModel.files.map((file) => file.name).toSet(),
        {'encoder_model.ort', 'decoder_model_merged.ort', 'tokens.txt'},
      );
      expect(
        JapaneseLocalAsrModel.files.fold<int>(
          0,
          (sum, file) => sum + file.size,
        ),
        JapaneseLocalAsrModel.expectedBytes,
      );
      expect(
        JapaneseLocalAsrModel.urlFor('tokens.txt'),
        endsWith('/tokens.txt'),
      );
    });
  });

  group('local PCM conversion', () {
    test('converts little-endian signed 16-bit PCM to normalized floats', () {
      final samples = pcm16ToFloat32(
        Uint8List.fromList([0, 0, 0x00, 0x40, 0x00, 0xC0, 0xFF, 0x7F]),
      );
      expect(samples, hasLength(4));
      expect(samples[0], 0);
      expect(samples[1], closeTo(0.5, 1e-6));
      expect(samples[2], closeTo(-0.5, 1e-6));
      expect(samples[3], closeTo(32767 / 32768, 1e-6));
    });
  });

  group('DeepSeek translation', () {
    JapaneseDeepSeekConfig config(String baseUrl) => JapaneseDeepSeekConfig(
      baseUrl: baseUrl,
      model: 'deepseek-chat',
      apiKey: 'test-key',
    );

    test('normalizes the DeepSeek base URL', () {
      expect(
        JapaneseDeepSeekConfig.normalizeBaseUrl('https://api.deepseek.com'),
        'https://api.deepseek.com',
      );
      expect(
        JapaneseDeepSeekConfig.normalizeBaseUrl(
          'https://api.deepseek.com/v1/',
        ),
        'https://api.deepseek.com/v1',
      );
      expect(
        JapaneseDeepSeekConfig.normalizeBaseUrl(
          'https://api.deepseek.com/chat/completions',
        ),
        'https://api.deepseek.com',
      );
      expect(
        JapaneseDeepSeekConfig.normalizeBaseUrl(''),
        JapaneseDeepSeekConfig.defaultBaseUrl,
      );
    });

    test('sends cue texts and parses translations and grammar', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      String? authorization;
      Map<String, dynamic>? requestBody;
      server.listen((request) async {
        authorization = request.headers.value('authorization');
        requestBody = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        final content = jsonEncode({
          'items': [
            {'id': 0, 'translation': '你好', 'grammar': '问候语'},
            {'id': 1, 'translation': '世界', 'grammar': '名词'},
          ],
        });
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': content},
                },
              ],
            }),
          );
        await request.response.close();
      });

      final result = await JapaneseDeepSeekClient(
        config('http://127.0.0.1:${server.port}'),
        dio: Dio(),
      ).analyze(['こんにちは', '世界']);

      expect(result.translations, {0: '你好', 1: '世界'});
      expect(result.grammarNotes, {0: '问候语', 1: '名词'});
      expect(authorization, 'Bearer test-key');
      expect(requestBody?['model'], 'deepseek-chat');
      expect(requestBody?['stream'], false);
      expect(requestBody?['response_format'], {'type': 'json_object'});
      final messages = requestBody?['messages'] as List<dynamic>;
      final userMessage =
          (messages.last as Map<String, dynamic>)['content'] as String;
      final payload = jsonDecode(userMessage) as Map<String, dynamic>;
      expect(payload['items'], [
        {'id': 0, 'text': 'こんにちは'},
        {'id': 1, 'text': '世界'},
      ]);
    });
  });

  group('DeepSeek ASR text organization', () {
    JapaneseDeepSeekConfig config(String baseUrl) => JapaneseDeepSeekConfig(
      baseUrl: baseUrl,
      model: 'deepseek-chat',
      apiKey: 'test-key',
    );

    Future<Map<int, String>> organize(
      String responseText, {
      required String source,
      bool correctErrors = false,
    }) async {
      final server = await _startDeepSeekServer(
        jsonEncode({
          'items': [
            {'id': 0, 'text': responseText},
          ],
        }),
      );
      addTearDown(() => server.close(force: true));
      return JapaneseDeepSeekClient(
        config('http://127.0.0.1:${server.port}'),
        dio: Dio(),
      ).segment(
        [source],
        correctErrors: correctErrors,
      );
    }

    const source = 'バカだった野経よりいい並びだな';

    test('adds punctuation when only punctuation is allowed', () async {
      final result = await organize(
        'バカだった。野経よりいい並びだな。',
        source: source,
      );
      expect(result[0], 'バカだった。野経よりいい並びだな。');
    });

    test('accepts an obvious ASR correction when enabled', () async {
      final result = await organize(
        'バカだった。夜景よりいい並びだな。',
        source: source,
        correctErrors: true,
      );
      expect(result[0], 'バカだった。夜景よりいい並びだな。');
    });

    test('rejects word changes when correction is disabled', () async {
      final result = await organize(
        'バカだった。夜景よりいい並びだな。',
        source: source,
      );
      expect(result, isEmpty);
    });

    test('rejects a translation or unrelated rewrite', () async {
      final translated = await organize(
        '真是笨蛋。夜景比这更好。',
        source: source,
        correctErrors: true,
      );
      expect(translated, isEmpty);

      final unrelated = await organize(
        'これは全然違う文章です。',
        source: source,
        correctErrors: true,
      );
      expect(unrelated, isEmpty);
    });
  });

  group('POS labels', () {
    JapaneseToken token(String pos) => JapaneseToken(
      surface: 'x',
      reading: '',
      romaji: '',
      partOfSpeech: pos,
      partOfSpeechDetail: '',
      baseForm: 'x',
      pronunciation: '',
    );

    test('exposes compact labels for the study panel', () {
      expect(token('名詞').partOfSpeechShortLabel, '名');
      expect(token('動詞').partOfSpeechShortLabel, '动');
      expect(token('形容動詞').partOfSpeechShortLabel, '形动');
      expect(token('助詞').partOfSpeechShortLabel, '助');
      expect(token('記号').partOfSpeechShortLabel, isEmpty);
    });
  });

  group('API URL normalization', () {
    test('accepts an API host and appends the compatible-mode path', () {
      expect(
        JapaneseAsrConfig.normalizeBaseUrl(
          'llm-abc.cn-beijing.maas.aliyuncs.com',
        ),
        'https://llm-abc.cn-beijing.maas.aliyuncs.com/compatible-mode/v1',
      );
    });

    test('keeps an already complete base URL', () {
      expect(
        JapaneseAsrConfig.normalizeBaseUrl(
          'https://dashscope.aliyuncs.com/compatible-mode/v1/',
        ),
        'https://dashscope.aliyuncs.com/compatible-mode/v1',
      );
    });

    test('strips a pasted chat completions path', () {
      expect(
        JapaneseAsrConfig.normalizeBaseUrl(
          'https://llm-abc.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/chat/completions',
        ),
        'https://llm-abc.cn-beijing.maas.aliyuncs.com/compatible-mode/v1',
      );
    });

    test('rejects plain HTTP', () {
      expect(
        () => JapaneseAsrConfig.normalizeBaseUrl('http://example.com'),
        throwsFormatException,
      );
    });
  });

  group('Qwen response parsing', () {
    test('sends the expected request and returns the response', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      String? requestPath;
      String? authorization;
      Map<String, dynamic>? requestBody;
      server.listen((request) async {
        requestPath = request.uri.path;
        authorization = request.headers.value('authorization');
        requestBody = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': 'こんにちは'},
                },
              ],
            }),
          );
        await request.response.close();
      });

      final client = QwenAsrClient(
        JapaneseAsrConfig(
          baseUrl: 'http://127.0.0.1:${server.port}/compatible-mode/v1',
          model: 'qwen3-asr-flash',
          apiKey: 'test-key',
        ),
      );
      final text = await client.recognizeUint8List(
        Uint8List.fromList([1, 2, 3, 4]),
      );

      expect(text, 'こんにちは');
      expect(requestPath, '/compatible-mode/v1/chat/completions');
      expect(authorization, 'Bearer test-key');
      expect(requestBody?['model'], 'qwen3-asr-flash');
      expect(requestBody?['stream'], false);
      expect(requestBody?['asr_options'], {'language': 'ja'});
      final messages = requestBody?['messages'] as List<dynamic>;
      final content =
          (messages.single as Map<String, dynamic>)['content'] as List<dynamic>;
      final inputAudio =
          (content.single as Map<String, dynamic>)['input_audio']
              as Map<String, dynamic>;
      expect(
        (inputAudio['data'] as String).startsWith('data:audio/wav;base64,'),
        isTrue,
      );
    });

    test('reads the standard OpenAI-compatible content', () {
      expect(
        QwenAsrClient.parseResponse({
          'choices': [
            {
              'message': {'content': ' 日本語のテストです。 '},
            },
          ],
        }),
        '日本語のテストです。',
      );
    });

    test('reads content lists and cleans whitespace', () {
      expect(
        QwenAsrClient.extractText([
          {'type': 'text', 'text': '  日本'},
          {'type': 'text', 'text': '語  '},
        ]),
        '日本語',
      );
      expect(
        QwenAsrClient.extractText('<|ja|> こんにちは  <|end|>'),
        'こんにちは',
      );
    });

    test('surfaces an error object', () {
      expect(
        () => QwenAsrClient.parseResponse({
          'error': {'message': 'invalid api key'},
        }),
        throwsA(
          isA<QwenAsrException>().having(
            (e) => e.message,
            'message',
            'invalid api key',
          ),
        ),
      );
    });
  });

  group('audio segmentation', () {
    test('turns silence intervals into speech intervals', () {
      const logs = '''
[silencedetect @ 0x1] silence_start: 2
[silencedetect @ 0x1] silence_end: 3 | silence_duration: 1
[silencedetect @ 0x1] silence_start: 5
[silencedetect @ 0x1] silence_end: 8 | silence_duration: 3
''';
      final segments = JapaneseAsrService.parseVoiceSegments(
        logs,
        const Duration(seconds: 10),
      );
      expect(
        segments
            .map(
              (s) => (
                s.start.inMilliseconds,
                s.end.inMilliseconds,
              ),
            )
            .toList(),
        [(0, 2000), (3000, 5000), (8000, 10000)],
      );
    });

    test('splits long speech when no silence is reported', () {
      final segments = JapaneseAsrService.parseVoiceSegments(
        '',
        const Duration(seconds: 60),
      );
      expect(segments.length, 3);
      expect(segments.first.start, Duration.zero);
      expect(segments.last.end, const Duration(seconds: 60));
      expect(
        segments.every(
          (s) => s.end - s.start <= const Duration(seconds: 25),
        ),
        isTrue,
      );
    });

    test('keeps speech before an unterminated final silence', () {
      const logs = '[silencedetect @ 0x1] silence_start: 8\n';
      final segments = JapaneseAsrService.parseVoiceSegments(
        logs,
        const Duration(seconds: 10),
      );
      expect(segments.length, 1);
      expect(segments.single.start, Duration.zero);
      expect(segments.single.end, const Duration(seconds: 8));
    });

    test('returns no speech for an entirely silent clip', () {
      const logs = '''
[silencedetect @ 0x1] silence_start: 0
[silencedetect @ 0x1] silence_end: 10 | silence_duration: 10
''';
      expect(
        JapaneseAsrService.parseVoiceSegments(
          logs,
          const Duration(seconds: 10),
        ),
        isEmpty,
      );
    });
  });

  group('WAV building', () {
    test('writes a 16 kHz mono PCM header and appends the samples', () {
      final pcm = Uint8List.fromList([0, 0, 1, 2, 3, 4]);
      final wav = JapaneseAsrService.buildWav(pcm);
      final data = ByteData.sublistView(wav);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(data.getUint32(4, Endian.little), 36 + pcm.length);
      expect(data.getUint16(22, Endian.little), 1);
      expect(data.getUint32(24, Endian.little), 16000);
      expect(data.getUint32(28, Endian.little), 32000);
      expect(data.getUint32(40, Endian.little), pcm.length);
      expect(wav.sublist(44), pcm);
    });
  });

  group('cache key', () {
    test('uses bvid and cid when available', () {
      expect(
        JapaneseAsrService.cacheKey(
          bvid: 'BV1xx411c7mD',
          aid: 1,
          cid: 123,
        ),
        'BV1xx411c7mD_123',
      );
    });

    test('falls back to aid when bvid is empty', () {
      expect(
        JapaneseAsrService.cacheKey(bvid: '', aid: 42, cid: 123),
        'av42_123',
      );
    });
  });

  group('cache storage', () {
    test('round-trips cues and clears the cache directory', () async {
      final temp = await Directory.systemTemp.createTemp(
        'xiaoplus_asr_cache_',
      );
      addTearDown(() async {
        if (temp.existsSync()) await temp.delete(recursive: true);
      });
      appSupportDirPath = temp.path;
      const cues = [
        JapaneseSubtitleCue(
          start: Duration(milliseconds: 100),
          end: Duration(milliseconds: 900),
          text: 'テスト',
        ),
      ];
      expect(await JapaneseAsrCache.contains('BV1test_1'), isFalse);
      await JapaneseAsrCache.save(
        key: 'BV1test_1',
        cues: cues,
        model: 'qwen3-asr-flash',
      );
      expect(await JapaneseAsrCache.contains('BV1test_1'), isTrue);
      final loaded = await JapaneseAsrCache.load('BV1test_1');
      expect(loaded, isNotNull);
      expect(loaded!.single.text, 'テスト');
      expect(loaded.single.start, const Duration(milliseconds: 100));
      expect(loaded.single.end, const Duration(milliseconds: 900));
      expect(await JapaneseAsrCache.clearAll(), 1);
      expect(await JapaneseAsrCache.load('BV1test_1'), isNull);

      const aiCues = [
        JapaneseSubtitleCue(
          start: Duration(milliseconds: 100),
          end: Duration(milliseconds: 900),
          text: 'テスト',
        ),
      ];
      final aiKey = JapaneseStudyAiCache.cacheKey(
        cues: aiCues,
        model: 'deepseek-chat',
        grammar: true,
      );
      expect(await JapaneseStudyAiCache.load(aiKey), isNull);
      await JapaneseStudyAiCache.save(
        key: aiKey,
        model: 'deepseek-chat',
        grammar: true,
        analysis: const JapaneseDeepSeekAnalysis(
          translations: {0: '测试'},
          grammarNotes: {0: '语法'},
        ),
      );
      final aiLoaded = await JapaneseStudyAiCache.load(aiKey);
      expect(aiLoaded, isNotNull);
      expect(aiLoaded!.translations[0], '测试');
      expect(aiLoaded.grammarNotes[0], '语法');
      expect(await JapaneseStudyAiCache.clearAll(), 1);

      final punctuationKey = JapaneseStudyPunctuationCache.cacheKey(
        cues: aiCues,
        model: 'deepseek-chat',
        correctErrors: true,
      );
      expect(await JapaneseStudyPunctuationCache.load(punctuationKey), isNull);
      await JapaneseStudyPunctuationCache.save(
        key: punctuationKey,
        model: 'deepseek-chat',
        punctuations: const {0: 'テスト。'},
      );
      final punctuationLoaded = await JapaneseStudyPunctuationCache.load(
        punctuationKey,
      );
      expect(punctuationLoaded?[0], 'テスト。');
      expect(await JapaneseStudyPunctuationCache.clearAll(), 1);
    });
  });
}
