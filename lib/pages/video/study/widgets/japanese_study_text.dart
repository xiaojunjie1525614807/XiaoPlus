import 'package:PiliPlus/models/video/study/japanese_study.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Color coding for the major Japanese part-of-speech classes.
abstract final class JapanesePosColors {
  static const Map<String, Color> palette = {
    '名詞': Color(0xFF3B82F6),
    '動詞': Color(0xFFF97316),
    '形容詞': Color(0xFFEC4899),
    '形容動詞': Color(0xFFA855F7),
    '副詞': Color(0xFF10B981),
    '助詞': Color(0xFFD97706),
    '助動詞': Color(0xFF64748B),
    '連体詞': Color(0xFF06B6D4),
    '接続詞': Color(0xFF84CC16),
    '感動詞': Color(0xFFB45309),
    '接頭詞': Color(0xFF0EA5E9),
  };

  static Color? base(String partOfSpeech) => palette[partOfSpeech];

  static Color? background(
    String partOfSpeech,
    Brightness brightness, {
    bool onVideo = false,
  }) {
    final color = base(partOfSpeech);
    if (color == null) return null;
    final alpha = onVideo ? .42 : (brightness == Brightness.dark ? .32 : .16);
    return color.withValues(alpha: alpha);
  }
}

class JapaneseTokenWrap extends StatelessWidget {
  const JapaneseTokenWrap({
    super.key,
    required this.tokens,
    required this.showFurigana,
    required this.showRomaji,
    required this.showPosColors,
    this.foregroundColor,
    this.secondaryColor,
    this.onVideo = false,
    this.dense = false,
    this.highlightedTokenIndex,
  });

  final List<JapaneseToken> tokens;
  final bool showFurigana;
  final bool showRomaji;
  final bool showPosColors;
  final Color? foregroundColor;
  final Color? secondaryColor;
  final bool onVideo;
  final bool dense;
  final int? highlightedTokenIndex;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = foregroundColor ?? scheme.onSurface;
    final secondary = secondaryColor ?? scheme.onSurfaceVariant;
    return Wrap(
      spacing: dense ? 2 : 4,
      runSpacing: dense ? 3 : 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < tokens.length; i++)
          _JapaneseTokenView(
            token: tokens[i],
            highlighted: i == highlightedTokenIndex,
            backgroundColor: showPosColors
                ? JapanesePosColors.background(
                    tokens[i].partOfSpeech,
                    scheme.brightness,
                    onVideo: onVideo,
                  )
                : null,
            showFurigana: showFurigana,
            showRomaji: showRomaji,
            showPosLabel: showPosColors,
            foreground: foreground,
            secondary: secondary,
            dense: dense,
          ),
      ],
    );
  }
}

class _JapaneseTokenView extends StatelessWidget {
  const _JapaneseTokenView({
    required this.token,
    required this.highlighted,
    required this.backgroundColor,
    required this.showFurigana,
    required this.showRomaji,
    required this.showPosLabel,
    required this.foreground,
    required this.secondary,
    required this.dense,
  });

  final JapaneseToken token;
  final bool highlighted;
  final Color? backgroundColor;
  final bool showFurigana;
  final bool showRomaji;
  final bool showPosLabel;
  final Color foreground;
  final Color secondary;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final readingHeight = dense ? 12.0 : 14.0;
    final romajiHeight = dense ? 11.0 : 13.0;
    final posHeight = dense ? 11.0 : 13.0;
    final surfaceSize = dense ? 15.0 : 16.0;
    final readingSize = dense ? 9.0 : 10.0;
    final romajiSize = dense ? 8.5 : 9.5;
    final posSize = dense ? 9.0 : 10.0;
    final ruby = showFurigana && token.hasKanji ? token.ruby : '';
    final romaji = showRomaji && !token.isSymbol ? token.romaji : '';
    final posLabel = showPosLabel && !token.isSymbol
        ? token.partOfSpeechShortLabel
        : '';
    final horizontalPadding = token.isSymbol ? 2.0 : (dense ? 3.0 : 4.0);
    final active = highlighted && !token.isSymbol;
    final annotationColor = active
        ? scheme.onPrimary.withValues(alpha: .92)
        : secondary;
    final activeBackground = active ? scheme.primary : backgroundColor;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showFurigana)
          SizedBox(
            height: readingHeight,
            child: ruby.isEmpty
                ? null
                : Text(
                    ruby,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: annotationColor,
                      fontSize: readingSize,
                      height: 1.1,
                    ),
                  ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: activeBackground,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 1.5,
            ),
            child: Text(
              token.surface,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: active ? scheme.onPrimary : foreground,
                fontSize: surfaceSize,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                height: 1.25,
              ),
            ),
          ),
        ),
        if (showRomaji)
          SizedBox(
            height: romajiHeight,
            child: romaji.isEmpty
                ? null
                : Text(
                    romaji,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: TextStyle(
                      color: annotationColor,
                      fontSize: romajiSize,
                      height: 1.1,
                    ),
                  ),
          ),
        if (posLabel.isNotEmpty)
          SizedBox(
            height: posHeight,
            child: Text(
              posLabel,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: annotationColor,
                fontSize: posSize,
                fontWeight: FontWeight.w600,
                height: 1.05,
              ),
            ),
          ),
      ],
    );

    final tooltip = _tooltip();
    return tooltip.isEmpty
        ? content
        : Tooltip(message: tooltip, child: content);
  }

  String _tooltip() {
    final buffer = StringBuffer();
    if (token.partOfSpeech.isNotEmpty) {
      buffer.write(token.partOfSpeechLabel);
    }
    if (token.reading.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write('读音：${token.reading}');
    }
    if (token.baseForm.isNotEmpty && token.baseForm != token.surface) {
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write('原形：${token.baseForm}');
    }
    return buffer.toString();
  }
}

class JapaneseStudyLineView extends StatelessWidget {
  const JapaneseStudyLineView({
    super.key,
    required this.line,
    required this.highlighted,
    required this.showFurigana,
    required this.showRomaji,
    required this.showPosColors,
    required this.showTranslation,
    this.showGrammar = false,
    this.dense = false,
    this.onVideo = false,
    this.liveTokenIndex,
    this.showTime = true,
    this.onTap,
    this.backgroundColor,
    this.foregroundColor,
    this.secondaryColor,
    this.padding,
  });

  final JapaneseStudyLine line;
  final bool highlighted;
  final bool showFurigana;
  final bool showRomaji;
  final bool showPosColors;
  final bool showTranslation;
  final bool showGrammar;
  final bool dense;
  final bool onVideo;
  final RxInt? liveTokenIndex;
  final bool showTime;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? secondaryColor;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = foregroundColor ?? scheme.onSurface;
    final secondary = secondaryColor ?? scheme.onSurfaceVariant;
    final cardColor =
        backgroundColor ??
        (highlighted
            ? scheme.primaryContainer.withValues(alpha: .52)
            : scheme.surfaceContainerHigh.withValues(alpha: .65));
    final side = highlighted && onTap != null
        ? BorderSide(color: scheme.primary.withValues(alpha: .35))
        : BorderSide.none;

    final translation = line.translation;
    final showLineTranslation =
        showTranslation && translation != null && translation.isNotEmpty;
    final grammarNote = line.grammarNote;
    final showLineGrammar =
        showGrammar && grammarNote != null && grammarNote.isNotEmpty;
    final tokens = line.tokens;
    final liveIndex = liveTokenIndex;
    Widget buildTokens(int? activeIndex) => JapaneseTokenWrap(
      tokens: tokens,
      showFurigana: showFurigana,
      showRomaji: showRomaji,
      showPosColors: showPosColors,
      foregroundColor: foreground,
      secondaryColor: secondary,
      onVideo: onVideo,
      dense: dense,
      highlightedTokenIndex: activeIndex,
    );

    return Material(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: side,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding ?? const EdgeInsets.fromLTRB(12, 9, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showTime)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      Icon(Icons.schedule, size: 12, color: secondary),
                      const SizedBox(width: 4),
                      Text(
                        _formatTime(line.start),
                        style: TextStyle(
                          color: secondary,
                          fontSize: 11,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              if (line.tokens.isNotEmpty)
                liveIndex == null
                    ? buildTokens(null)
                    : Obx(() => buildTokens(liveIndex.value))
              else
                Text(
                  line.text,
                  style: TextStyle(
                    color: foreground,
                    fontSize: dense ? 15 : 16,
                    height: 1.4,
                  ),
                ),
              if (showLineTranslation)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    translation,
                    style: TextStyle(
                      color: secondary,
                      fontSize: dense ? 13 : 14,
                      height: 1.35,
                    ),
                  ),
                ),
              if (showLineGrammar)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '语法：$grammarNote',
                    style: TextStyle(
                      color: secondary,
                      fontSize: dense ? 11.5 : 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatTime(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    final hours = duration.inHours;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${(minutes % 60).toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}
