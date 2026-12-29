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
import 'package:PiliPlus/services/japanese/japanese_study_cache_cleaner.dart';
import 'package:PiliPlus/services/japanese/japanese_study_cache_inspector.dart';
import 'package:PiliPlus/services/japanese/japanese_study_grouping_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_reading_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_segmentation_cache.dart';
import 'package:PiliPlus/services/japanese/japanese_study_timeline.dart';
import 'package:PiliPlus/services/japanese/qwen_asr_client.dart';
import 'package:dio/dio.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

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
  late Directory cacheDir;
  setUpAll(() async {
    cacheDir = await Directory.systemTemp.createTemp('xiaoplus_asr_cache_');
    appSupportDirPath = cacheDir.path;
  });
  tearDownAll(() async {
    if (cacheDir.existsSync()) await cacheDir.delete(recursive: true);
  });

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

    JapaneseAsrRuntime? resolve({
      JapaneseAsrEngine engine = JapaneseAsrEngine.auto,
      bool cloudConfigured = true,
      bool selectedInstalled = true,
      JapaneseLocalAsrModel? selectedModel,
      JapaneseLocalAsrModel? fallbackLocalModel,
    }) {
      return resolveJapaneseAsrRuntime(
        config: config(engine: engine, cloudConfigured: cloudConfigured),
        selectedLocalModel: selectedModel ?? JapaneseLocalAsrModel.moonshine,
        selectedLocalModelInstalled: selectedInstalled,
        fallbackLocalModel: fallbackLocalModel,
      );
    }

    test('defaults to auto', () {
      expect(config().engine, JapaneseAsrEngine.auto);
      expect(config().localModelId, JapaneseLocalAsrModel.defaultId);
    });

    test('auto prefers an installed local model', () {
      final runtime = resolve();
      expect(runtime?.engine, JapaneseAsrEngine.local);
      expect(runtime?.localModel, JapaneseLocalAsrModel.moonshine);
      expect(runtime?.cacheVariant, isEmpty);
    });

    test('auto prefers the selected model and can use a fallback', () {
      final runtime = resolve(
        selectedModel: JapaneseLocalAsrModel.haasV15,
        selectedInstalled: true,
      );
      expect(runtime?.localModel, JapaneseLocalAsrModel.haasV15);
      expect(runtime?.cacheVariant, contains('haas-ja'));

      final fallback = resolve(
        selectedModel: JapaneseLocalAsrModel.haasV15,
        selectedInstalled: false,
        fallbackLocalModel: JapaneseLocalAsrModel.moonshine,
      );
      expect(fallback?.engine, JapaneseAsrEngine.local);
      expect(fallback?.localModel, JapaneseLocalAsrModel.moonshine);
    });

    test('auto falls back to cloud when no local model is installed', () {
      final runtime = resolve(selectedInstalled: false);
      expect(runtime?.engine, JapaneseAsrEngine.cloud);
      expect(runtime?.cacheVariant, contains('qwen3-asr-flash'));
    });

    test('auto returns null when neither engine is ready', () {
      expect(
        resolve(
          cloudConfigured: false,
          selectedInstalled: false,
        ),
        isNull,
      );
    });

    test('local mode does not silently fall back to cloud', () {
      expect(
        resolve(
          engine: JapaneseAsrEngine.local,
          selectedInstalled: false,
        ),
        isNull,
      );
    });

    test('local mode does not silently use another local model', () {
      expect(
        resolve(
          engine: JapaneseAsrEngine.local,
          selectedInstalled: false,
          fallbackLocalModel: JapaneseLocalAsrModel.haasV15,
        ),
        isNull,
      );
    });

    test('cloud mode does not silently fall back to local', () {
      expect(
        resolve(
          engine: JapaneseAsrEngine.cloud,
          cloudConfigured: false,
          selectedInstalled: true,
        ),
        isNull,
      );
    });

    test('uses a distinct cache variant for Kanaria', () {
      final runtime = resolve(
        selectedModel: JapaneseLocalAsrModel.kanaria,
        selectedInstalled: true,
      );
      expect(runtime?.localModel, JapaneseLocalAsrModel.kanaria);
      expect(runtime?.cacheVariant, contains('kanaria-v1.0'));
    });
  });

  group('local model metadata', () {
    test('declares the Moonshine files with the expected size', () {
      expect(
        JapaneseLocalAsrModel.moonshine.files.map((file) => file.name).toSet(),
        {'encoder_model.ort', 'decoder_model_merged.ort', 'tokens.txt'},
      );
      expect(
        JapaneseLocalAsrModel.moonshine.files.fold<int>(
          0,
          (sum, file) => sum + file.size,
        ),
        JapaneseLocalAsrModel.moonshine.expectedBytes,
      );
      expect(
        JapaneseLocalAsrModel.moonshine.urlFor('tokens.txt'),
        endsWith('/tokens.txt'),
      );
      expect(JapaneseLocalAsrModel.moonshine.supportsTokenTimings, isFalse);
    });

    test('declares the Haas-ja v1.5 files and resolves the model by id', () {
      const haas = JapaneseLocalAsrModel.haasV15;
      expect(
        haas.files.map((file) => file.name).toSet(),
        {
          'encoder.int8.onnx',
          'decoder.int8.onnx',
          'joiner.int8.onnx',
          'tokens.txt',
        },
      );
      expect(
        haas.files.fold<int>(0, (sum, file) => sum + file.size),
        haas.expectedBytes,
      );
      expect(haas.family, JapaneseLocalAsrFamily.nemoTransducer);
      expect(haas.featureDim, 128);
      expect(haas.supportsTokenTimings, isTrue);
      expect(haas.urlFor('tokens.txt'), endsWith('/tokens.txt'));
      expect(
        haas.urlFor('decoder.int8.onnx'),
        endsWith('/decoder.onnx'),
      );
      expect(
        haas.urlFor('joiner.int8.onnx'),
        endsWith('/joiner.onnx'),
      );
      expect(JapaneseLocalAsrModel.byId(haas.id), same(haas));
      expect(
        JapaneseLocalAsrModel.byId('missing'),
        JapaneseLocalAsrModel.moonshine,
      );
    });

    test('declares the Kanaria files and CPU-friendly metadata', () {
      const kanaria = JapaneseLocalAsrModel.kanaria;
      expect(
        kanaria.files.map((file) => file.name).toSet(),
        {
          'encoder.q8.onnx',
          'decoder.onnx',
          'joiner.onnx',
          'tokens.txt',
        },
      );
      expect(
        kanaria.files.fold<int>(0, (sum, file) => sum + file.size),
        kanaria.expectedBytes,
      );
      expect(kanaria.family, JapaneseLocalAsrFamily.transducer);
      expect(kanaria.featureDim, 80);
      expect(kanaria.supportsTokenTimings, isTrue);
      expect(kanaria.isFast, isTrue);
      expect(kanaria.urlFor('encoder.q8.onnx'), endsWith('/encoder.q8.onnx'));
      expect(JapaneseLocalAsrModel.byId(kanaria.id), same(kanaria));
    });

    test(
      'keeps the 629 MB Haas-ja v1.0 model as an installed legacy option',
      () {
        const legacy = JapaneseLocalAsrModel.haasV1;
        expect(legacy.isLegacy, isTrue);
        expect(legacy.expectedBytes, 659406101);
        expect(
          legacy.files.map((file) => file.name).toSet(),
          {
            'encoder.int8.onnx',
            'decoder.int8.onnx',
            'joiner.int8.onnx',
            'tokens.txt',
            'bpe.vocab',
          },
        );
      },
    );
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

    test('requests context readings and kanji suggestions', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      Map<String, dynamic>? requestBody;
      server.listen((request) async {
        requestBody = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        final content = jsonEncode({
          'items': [
            {
              'id': 0,
              'tokens': [
                {'i': 0, 'reading': 'きょう', 'kanji': '今日'},
                {'i': 1, 'reading': 'わ'},
                {'i': 99, 'kanji': '無効'},
              ],
            },
            {'id': 1, 'tokens': []},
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

      final batches = <List<int>>[];
      final batchResults = <Map<int, JapaneseReadingSuggestion>>[];
      final result =
          await JapaneseDeepSeekClient(
            config('http://127.0.0.1:${server.port}'),
            dio: Dio(),
          ).suggestReadings(
            [
              const JapaneseReadingInput(
                id: 0,
                text: '今日は',
                tokens: [
                  JapaneseReadingTokenInput(
                    index: 0,
                    text: '今日',
                    reading: 'こんにち',
                    partOfSpeech: '名詞',
                  ),
                  JapaneseReadingTokenInput(
                    index: 1,
                    text: 'は',
                    reading: 'は',
                    partOfSpeech: '助詞',
                  ),
                ],
              ),
              const JapaneseReadingInput(
                id: 1,
                text: '世界',
                tokens: [
                  JapaneseReadingTokenInput(
                    index: 0,
                    text: '世界',
                    reading: 'せかい',
                    partOfSpeech: '名詞',
                  ),
                ],
              ),
            ],
            onBatch: (batch, suggestions) async {
              batches.add([for (final line in batch) line.id]);
              batchResults.add(suggestions);
            },
          );

      expect(result[0]?.readings[0], 'きょう');
      expect(result[0]?.kanji[0], '今日');
      expect(result[0]?.readings[1], 'わ');
      expect(result[0]?.readings.containsKey(99), isFalse);
      expect(result.containsKey(1), isFalse);
      expect(batches, [
        [0, 1],
      ]);
      expect(batchResults.single[0]?.readings[0], 'きょう');
      final messages = requestBody?['messages'] as List<dynamic>;
      final system =
          (messages.first as Map<String, dynamic>)['content'] as String;
      expect(system, contains('平假名'));
      final user = (messages.last as Map<String, dynamic>)['content'] as String;
      final payload = jsonDecode(user) as Map<String, dynamic>;
      final first = (payload['items'] as List).first as Map<String, dynamic>;
      expect((first['tokens'] as List).first, {
        'i': 0,
        'text': '今日',
        'reading': 'こんにち',
        'pos': '名詞',
      });
    });
  });

  group('DeepSeek ASR sentence boundaries', () {
    JapaneseDeepSeekConfig config(String baseUrl) => JapaneseDeepSeekConfig(
      baseUrl: baseUrl,
      model: 'deepseek-chat',
      apiKey: 'test-key',
    );

    Future<Map<int, List<String>>> segment(
      String responseText, {
      required String source,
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
      ).segment([source]);
    }

    const source = 'バカだった野経よりいい並びだな';

    test('returns sentence boundaries without changing the source', () async {
      final result = await segment(
        'バカだった|||野経よりいい並びだな',
        source: source,
      );
      expect(result[0], ['バカだった', '野経よりいい並びだな']);
    });

    test('tolerates whitespace around inserted markers', () async {
      final result = await segment(
        'バカだった ||| 野経よりいい並びだな',
        source: source,
      );
      expect(result[0], ['バカだった', '野経よりいい並びだな']);
    });

    test('rejects word changes or added punctuation', () async {
      final changedWords = await segment(
        'バカだった|||夜景よりいい並びだな',
        source: source,
      );
      expect(changedWords, isEmpty);

      final addedPunctuation = await segment(
        'バカだった。|||野経よりいい並びだな。',
        source: source,
      );
      expect(addedPunctuation, isEmpty);
    });

    test('rejects a reply that did not split the text', () async {
      final unchanged = await segment(
        'バカだった野経よりいい並びだな',
        source: source,
      );
      expect(unchanged, isEmpty);
    });
  });

  group('DeepSeek grammar sentence grouping', () {
    JapaneseDeepSeekConfig config(String baseUrl) => JapaneseDeepSeekConfig(
      baseUrl: baseUrl,
      model: 'deepseek-chat',
      apiKey: 'test-key',
    );

    test('sends every fragment and merges adjacent ids', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      Map<String, dynamic>? requestBody;
      server.listen((request) async {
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
                  'message': {
                    'content': jsonEncode({
                      'groups': [
                        {
                          'ids': [0, 1],
                        },
                        {
                          'ids': [2, 3],
                        },
                      ],
                    }),
                  },
                },
              ],
            }),
          );
        await request.response.close();
      });

      final groups = await JapaneseDeepSeekClient(
        config('http://127.0.0.1:${server.port}'),
        dio: Dio(),
      ).group(['今日は', '晴れです', '明日は', '雨です']);

      expect(groups, [
        [0, 1],
        [2, 3],
      ]);
      expect(requestBody?['model'], 'deepseek-chat');
      final messages = requestBody?['messages'] as List<dynamic>;
      final userMessage =
          (messages.last as Map<String, dynamic>)['content'] as String;
      final payload = jsonDecode(userMessage) as Map<String, dynamic>;
      expect(payload['items'], [
        {'id': 0, 'text': '今日は'},
        {'id': 1, 'text': '晴れです'},
        {'id': 2, 'text': '明日は'},
        {'id': 3, 'text': '雨です'},
      ]);
    });

    test('rejects grouping that skips or reorders fragments', () {
      expect(
        JapaneseDeepSeekClient.parseGroups({
          'groups': [
            [0],
            [2],
          ],
        }, 3),
        isNull,
      );
      expect(
        JapaneseDeepSeekClient.parseGroups({
          'groups': [
            [1, 0],
          ],
        }, 2),
        isNull,
      );
      expect(
        JapaneseDeepSeekClient.parseGroups({
          'groups': [
            [0, 1],
            [2],
          ],
        }, 3),
        [
          [0, 1],
          [2],
        ],
      );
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

    test('adds a model-specific suffix when requested', () {
      expect(
        JapaneseAsrService.cacheKey(
          bvid: 'BV1xx411c7mD',
          aid: 1,
          cid: 123,
          variant: 'local-haas',
        ),
        'BV1xx411c7mD_123_local-haas',
      );
      expect(
        JapaneseAsrService.cacheKey(
          bvid: 'BV1xx411c7mD',
          aid: 1,
          cid: 123,
          variant: ' ',
        ),
        'BV1xx411c7mD_123',
      );
    });
  });

  group('cache storage', () {
    test('round-trips cues and clears the cache directory', () async {
      const cues = [
        JapaneseSubtitleCue(
          start: Duration(milliseconds: 100),
          end: Duration(milliseconds: 900),
          text: 'テスト',
          timing: [
            JapaneseTimingMark(
              offset: 0,
              time: Duration(milliseconds: 120),
            ),
          ],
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
      expect(loaded.single.timing?.single.offset, 0);
      expect(
        loaded.single.timing?.single.time,
        const Duration(milliseconds: 120),
      );
      expect(await JapaneseAsrCache.clearAll(), 1);
      expect(await JapaneseAsrCache.load('BV1test_1'), isNull);
      await JapaneseAsrCache.save(
        key: 'BV1test_1_local-kanaria',
        cues: cues,
        model: 'parakeet-kanaria-v1.0-q8',
        title: 'テスト動画',
        bvid: 'BV1test',
        cid: 1,
        aid: 2,
        cover: 'https://example.com/cover.jpg',
        videoType: 'ugc',
        epId: 11,
        seasonId: 22,
        pgcType: 33,
      );
      await JapaneseAsrCache.save(
        key: 'av42_123_local-haas',
        cues: cues,
        model: 'sherpa-onnx-nemo-haas-ja-v1.0-int8',
      );
      final scanned = await JapaneseAsrCache.scan();
      expect(scanned, hasLength(2));
      final withMetadata = scanned.firstWhere(
        (entry) => entry.baseKey == 'BV1test_1',
      );
      expect(withMetadata.variant, 'local-kanaria');
      expect(withMetadata.title, 'テスト動画');
      expect(withMetadata.bvid, 'BV1test');
      expect(withMetadata.cid, 1);
      expect(withMetadata.aid, 2);
      expect(withMetadata.cover, 'https://example.com/cover.jpg');
      expect(withMetadata.videoType, 'ugc');
      expect(withMetadata.epId, 11);
      expect(withMetadata.seasonId, 22);
      expect(withMetadata.pgcType, 33);
      final legacyVideo = scanned.firstWhere(
        (entry) => entry.baseKey == 'av42_123',
      );
      expect(legacyVideo.bvid, isNull);
      expect(legacyVideo.aid, 42);
      expect(legacyVideo.cid, 123);
      expect(legacyVideo.title, isNull);
      expect(await JapaneseAsrCache.clearAll(), 2);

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
      expect(await JapaneseStudyAiCache.contains(aiKey), isTrue);
      final aiLoaded = await JapaneseStudyAiCache.load(aiKey);
      expect(aiLoaded, isNotNull);
      expect(aiLoaded!.translations[0], '测试');
      expect(aiLoaded.grammarNotes[0], '语法');
      expect(await JapaneseStudyAiCache.clearAll(), 1);

      final segmentationKey = JapaneseStudySegmentationCache.cacheKey(
        cues: aiCues,
        model: 'deepseek-chat',
      );
      expect(
        await JapaneseStudySegmentationCache.load(segmentationKey),
        isNull,
      );
      await JapaneseStudySegmentationCache.save(
        key: segmentationKey,
        model: 'deepseek-chat',
        segments: const {
          0: ['テスト', 'です'],
        },
      );
      final segmentationLoaded = await JapaneseStudySegmentationCache.load(
        segmentationKey,
      );
      expect(segmentationLoaded?[0], ['テスト', 'です']);
      await JapaneseStudySegmentationCache.save(
        key: segmentationKey,
        model: 'deepseek-chat',
        segments: const {
          0: ['テスト'],
        },
      );
      final noSplit = await JapaneseStudySegmentationCache.load(
        segmentationKey,
      );
      expect(noSplit?[0], ['テスト']);
      expect(await JapaneseStudySegmentationCache.clearAll(), 1);

      final groupingKey = JapaneseStudyGroupingCache.cacheKey(
        cues: aiCues,
        model: 'deepseek-chat',
      );
      expect(await JapaneseStudyGroupingCache.load(groupingKey), isNull);
      await JapaneseStudyGroupingCache.save(
        key: groupingKey,
        model: 'deepseek-chat',
        itemCount: 1,
        groups: const [
          [0],
        ],
      );
      final groupingLoaded = await JapaneseStudyGroupingCache.load(groupingKey);
      expect(groupingLoaded, [
        [0],
      ]);
      expect(await JapaneseStudyGroupingCache.clearAll(), 1);

      const readingInput = JapaneseReadingInput(
        id: 0,
        text: '今日は',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'こんにち',
            partOfSpeech: '名詞',
          ),
        ],
      );
      final readingKey = JapaneseStudyReadingCache.cacheKey(
        lines: const [readingInput],
        model: 'deepseek-chat',
      );
      expect(await JapaneseStudyReadingCache.load(readingKey), isNull);
      await JapaneseStudyReadingCache.save(
        key: readingKey,
        model: 'deepseek-chat',
        suggestions: const {
          0: JapaneseReadingSuggestion(
            readings: {0: 'きょう'},
            kanji: {0: '今日'},
          ),
        },
        processedIds: const {0},
        videoKey: 'BV1test_1',
      );
      final readingLoaded = await JapaneseStudyReadingCache.load(readingKey);
      expect(readingLoaded?.suggestions[0]?.readings[0], 'きょう');
      expect(readingLoaded?.suggestions[0]?.kanji[0], '今日');
      expect(readingLoaded?.processedIds, {0});
      expect(await JapaneseStudyReadingCache.clearAll(), 1);
    });

    test('reading cache key ignores dictionary readings and POS', () {
      const base = JapaneseReadingInput(
        id: 0,
        text: '今日は',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'こんにち',
            partOfSpeech: '名詞',
          ),
          JapaneseReadingTokenInput(
            index: 1,
            text: 'は',
            reading: 'は',
            partOfSpeech: '助詞',
          ),
        ],
      );
      const variant = JapaneseReadingInput(
        id: 0,
        text: '今日は',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'きょう',
            partOfSpeech: '名詞',
          ),
          JapaneseReadingTokenInput(
            index: 1,
            text: 'は',
            reading: 'わ',
            partOfSpeech: '助詞',
          ),
        ],
      );
      expect(
        JapaneseStudyReadingCache.cacheKey(
          lines: const [base],
          model: 'deepseek-chat',
        ),
        JapaneseStudyReadingCache.cacheKey(
          lines: const [variant],
          model: 'deepseek-chat',
        ),
      );
      expect(
        JapaneseStudyReadingCache.legacyCacheKey(
          lines: const [base],
          model: 'deepseek-chat',
        ),
        isNot(
          JapaneseStudyReadingCache.legacyCacheKey(
            lines: const [variant],
            model: 'deepseek-chat',
          ),
        ),
      );
    });

    test('reading cache checkpoints progress per batch', () async {
      const first = JapaneseReadingInput(
        id: 0,
        text: '今日は',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'こんにち',
            partOfSpeech: '名詞',
          ),
        ],
      );
      const second = JapaneseReadingInput(
        id: 1,
        text: '晴れです',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '晴れ',
            reading: 'はれ',
            partOfSpeech: '名詞',
          ),
        ],
      );
      final key = JapaneseStudyReadingCache.cacheKey(
        lines: const [first, second],
        model: 'deepseek-chat',
      );
      await JapaneseStudyReadingCache.save(
        key: key,
        model: 'deepseek-chat',
        suggestions: const {
          0: JapaneseReadingSuggestion(readings: {0: 'きょう'}),
        },
        processedIds: const {0},
      );
      var loaded = await JapaneseStudyReadingCache.load(key);
      expect(loaded?.processedIds, {0});
      expect(loaded?.suggestions[0]?.readings[0], 'きょう');
      expect(loaded?.suggestions.containsKey(1), isFalse);

      await JapaneseStudyReadingCache.save(
        key: key,
        model: 'deepseek-chat',
        suggestions: const {
          0: JapaneseReadingSuggestion(readings: {0: 'きょう'}),
        },
        processedIds: const {0, 1},
      );
      loaded = await JapaneseStudyReadingCache.load(key);
      expect(loaded?.processedIds, {0, 1});
      expect(loaded?.suggestions[0]?.readings[0], 'きょう');
      expect(loaded?.suggestions.containsKey(1), isFalse);
      await JapaneseStudyReadingCache.deleteByKey(key);
    });

    test('reading cache reads completed legacy entries', () async {
      const input = JapaneseReadingInput(
        id: 0,
        text: '今日は',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'こんにち',
            partOfSpeech: '名詞',
          ),
        ],
      );
      final legacyKey = JapaneseStudyReadingCache.legacyCacheKey(
        lines: const [input],
        model: 'deepseek-chat',
      );
      final file = File(
        p.join(
          cacheDir.path,
          'japanese_study',
          'readings',
          '$legacyKey.json',
        ),
      );
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'promptVersion': JapaneseDeepSeekConfig.readingPromptVersion,
          'model': 'deepseek-chat',
          'videoKey': 'BV1legacy_1',
          'items': [
            {
              'id': 0,
              'tokens': [
                {'i': 0, 'reading': 'きょう'},
              ],
            },
          ],
        }),
      );
      addTearDown(() {
        if (file.existsSync()) file.deleteSync();
      });

      final loaded = await JapaneseStudyReadingCache.loadForLines(
        lines: const [input],
        model: 'deepseek-chat',
      );
      expect(loaded, isNotNull);
      expect(loaded!.processedIds, isNull);
      expect(loaded.suggestions[0]?.readings[0], 'きょう');
    });
  });

  group('per-video cache clearing', () {
    test('clears ASR and DeepSeek caches for one video only', () async {
      const targetKey = 'BV1target_1';
      const otherKey = 'BV1other_2';
      const model = 'deepseek-chat';
      const cues = [
        JapaneseSubtitleCue(
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: '今日は晴れです',
        ),
      ];
      const otherCues = [
        JapaneseSubtitleCue(
          start: Duration.zero,
          end: Duration(seconds: 2),
          text: '明日は雨です',
        ),
      ];

      await JapaneseAsrCache.save(
        key: targetKey,
        cues: cues,
        model: 'local-moonshine',
      );
      await JapaneseAsrCache.save(
        key: '${targetKey}_local-kanaria',
        cues: cues,
        model: 'local-kanaria',
      );
      await JapaneseAsrCache.save(
        key: otherKey,
        cues: otherCues,
        model: 'local-moonshine',
      );

      // Current chain without video tags, like caches written before this
      // feature was released.
      final split = JapaneseStudyTimeline.splitCues(cues);
      final segmentationKey = JapaneseStudySegmentationCache.cacheKey(
        cues: split,
        model: model,
      );
      const segments = {
        0: ['今日は', '晴れです'],
      };
      await JapaneseStudySegmentationCache.save(
        key: segmentationKey,
        model: model,
        segments: segments,
      );
      final expanded = JapaneseStudyTimeline.applySegments(split, segments);
      final groupingKey = JapaneseStudyGroupingCache.cacheKey(
        cues: expanded,
        model: model,
      );
      const groups = [
        [0, 1],
      ];
      await JapaneseStudyGroupingCache.save(
        key: groupingKey,
        model: model,
        itemCount: expanded.length,
        groups: groups,
      );
      final analysisKey = JapaneseStudyAiCache.cacheKey(
        cues: JapaneseStudyTimeline.applySentenceGroups(expanded, groups),
        model: model,
        grammar: true,
      );
      await JapaneseStudyAiCache.save(
        key: analysisKey,
        model: model,
        grammar: true,
        analysis: const JapaneseDeepSeekAnalysis(
          translations: {0: '今天天气晴朗'},
          grammarNotes: {0: 'です表示礼貌体'},
        ),
      );

      // Another video's chain must survive.
      final otherSplit = JapaneseStudyTimeline.splitCues(otherCues);
      final otherSegmentationKey = JapaneseStudySegmentationCache.cacheKey(
        cues: otherSplit,
        model: model,
      );
      const otherSegments = {
        0: ['明日は', '雨です'],
      };
      await JapaneseStudySegmentationCache.save(
        key: otherSegmentationKey,
        model: model,
        segments: otherSegments,
      );
      final otherExpanded = JapaneseStudyTimeline.applySegments(
        otherSplit,
        otherSegments,
      );
      final otherGroupingKey = JapaneseStudyGroupingCache.cacheKey(
        cues: otherExpanded,
        model: model,
      );
      const otherGroups = [
        [0, 1],
      ];
      await JapaneseStudyGroupingCache.save(
        key: otherGroupingKey,
        model: model,
        itemCount: otherExpanded.length,
        groups: otherGroups,
      );
      final otherAnalysisKey = JapaneseStudyAiCache.cacheKey(
        cues: JapaneseStudyTimeline.applySentenceGroups(
          otherExpanded,
          otherGroups,
        ),
        model: model,
        grammar: true,
      );
      await JapaneseStudyAiCache.save(
        key: otherAnalysisKey,
        model: model,
        grammar: true,
        analysis: const JapaneseDeepSeekAnalysis(
          translations: {0: '明天会下雨'},
          grammarNotes: {},
        ),
      );

      // New caches are tagged with the video so other models/settings can be
      // removed too, even though their current keys cannot be rebuilt.
      const otherModel = 'deepseek-reasoner';
      final taggedSegmentationKey = JapaneseStudySegmentationCache.cacheKey(
        cues: split,
        model: otherModel,
      );
      await JapaneseStudySegmentationCache.save(
        key: taggedSegmentationKey,
        model: otherModel,
        segments: const {
          0: ['今日は晴れです'],
        },
        videoKey: targetKey,
      );
      final taggedGroupingKey = JapaneseStudyGroupingCache.cacheKey(
        cues: split,
        model: otherModel,
      );
      await JapaneseStudyGroupingCache.save(
        key: taggedGroupingKey,
        model: otherModel,
        itemCount: split.length,
        groups: const [
          [0],
        ],
        videoKey: targetKey,
      );
      final taggedAnalysisKey = JapaneseStudyAiCache.cacheKey(
        cues: split,
        model: otherModel,
        grammar: true,
      );
      await JapaneseStudyAiCache.save(
        key: taggedAnalysisKey,
        model: otherModel,
        grammar: true,
        analysis: const JapaneseDeepSeekAnalysis(
          translations: {0: '今天天气晴朗'},
          grammarNotes: {},
        ),
        videoKey: targetKey,
      );
      const targetReadingInput = JapaneseReadingInput(
        id: 0,
        text: '今日は晴れです',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '今日',
            reading: 'こんにち',
            partOfSpeech: '名詞',
          ),
        ],
      );
      final targetReadingKey = JapaneseStudyReadingCache.cacheKey(
        lines: const [targetReadingInput],
        model: model,
      );
      await JapaneseStudyReadingCache.save(
        key: targetReadingKey,
        model: model,
        suggestions: const {
          0: JapaneseReadingSuggestion(readings: {0: 'きょう'}),
        },
        processedIds: const {0},
        videoKey: targetKey,
      );
      const otherReadingInput = JapaneseReadingInput(
        id: 0,
        text: '明日は雨です',
        tokens: [
          JapaneseReadingTokenInput(
            index: 0,
            text: '明日',
            reading: 'みょうにち',
            partOfSpeech: '名詞',
          ),
        ],
      );
      final otherReadingKey = JapaneseStudyReadingCache.cacheKey(
        lines: const [otherReadingInput],
        model: model,
      );
      await JapaneseStudyReadingCache.save(
        key: otherReadingKey,
        model: model,
        suggestions: const {
          0: JapaneseReadingSuggestion(readings: {0: 'あした'}),
        },
        processedIds: const {0},
        videoKey: otherKey,
      );

      final entries = (await JapaneseAsrCache.scan())
          .where((entry) => entry.baseKey == targetKey)
          .toList();
      expect(entries, hasLength(2));
      final record = JapaneseStudyVideoRecord(
        videoKey: targetKey,
        models: [
          for (final entry in entries)
            JapaneseStudyAsrRecord(
              entry: entry,
              modelLabel: '测试模型',
              analyzed: true,
            ),
        ],
      );

      final removed = await JapaneseStudyCacheCleaner.clearVideo(
        video: record,
        deepSeekModel: model,
      );
      expect(removed, greaterThan(0));

      expect(await JapaneseAsrCache.load(targetKey), isNull);
      expect(await JapaneseAsrCache.load('${targetKey}_local-kanaria'), isNull);
      expect(await JapaneseAsrCache.load(otherKey), isNotNull);
      expect(
        await JapaneseStudySegmentationCache.load(segmentationKey),
        isNull,
      );
      expect(await JapaneseStudyGroupingCache.load(groupingKey), isNull);
      expect(await JapaneseStudyAiCache.load(analysisKey), isNull);
      expect(
        await JapaneseStudySegmentationCache.load(taggedSegmentationKey),
        isNull,
      );
      expect(
        await JapaneseStudyGroupingCache.load(taggedGroupingKey),
        isNull,
      );
      expect(await JapaneseStudyAiCache.load(taggedAnalysisKey), isNull);
      expect(await JapaneseStudyReadingCache.load(targetReadingKey), isNull);

      expect(
        await JapaneseStudySegmentationCache.load(otherSegmentationKey),
        isNotNull,
      );
      expect(
        await JapaneseStudyGroupingCache.load(otherGroupingKey),
        isNotNull,
      );
      expect(await JapaneseStudyAiCache.load(otherAnalysisKey), isNotNull);
      expect(await JapaneseStudyReadingCache.load(otherReadingKey), isNotNull);
    });
  });
}
