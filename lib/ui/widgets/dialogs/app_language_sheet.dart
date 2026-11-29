import 'package:flutter/material.dart';
import '../../../core/app_state.dart';
import '../../../core/app_strings.dart';

class AppLanguageOption {
  final AppLanguage language;
  final String label;
  final String nativeLabel;
  final String flag;

  const AppLanguageOption({
    required this.language,
    required this.label,
    required this.nativeLabel,
    required this.flag,
  });
}

/// Sheet for selecting international application UI languages.
class AppLanguageSheet extends StatelessWidget {
  const AppLanguageSheet({super.key});

  static const List<AppLanguageOption> options = [
    AppLanguageOption(
      language: AppLanguage.id,
      label: 'Bahasa Indonesia',
      nativeLabel: 'Indonesia',
      flag: '🇮🇩',
    ),
    AppLanguageOption(
      language: AppLanguage.en,
      label: 'English',
      nativeLabel: 'English (US/UK)',
      flag: '🇬🇧',
    ),
    AppLanguageOption(
      language: AppLanguage.ar,
      label: 'العربية',
      nativeLabel: 'Arabic',
      flag: '🇸🇦',
    ),
    AppLanguageOption(
      language: AppLanguage.ms,
      label: 'Bahasa Melayu',
      nativeLabel: 'Malay',
      flag: '🇲🇾',
    ),
    AppLanguageOption(
      language: AppLanguage.tr,
      label: 'Türkçe',
      nativeLabel: 'Turkish',
      flag: '🇹🇷',
    ),
    AppLanguageOption(
      language: AppLanguage.ur,
      label: 'اردو',
      nativeLabel: 'Urdu',
      flag: '🇵🇰',
    ),
    AppLanguageOption(
      language: AppLanguage.fr,
      label: 'Français',
      nativeLabel: 'French',
      flag: '🇫🇷',
    ),
    AppLanguageOption(
      language: AppLanguage.ru,
      label: 'Русский',
      nativeLabel: 'Russian',
      flag: '🇷🇺',
    ),
  ];

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const AppLanguageSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.instance;
    final c = app.currentThemeColors;
    final isDark = app.isDarkMode;
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: c.border.withValues(alpha: 0.6),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 38,
            height: 4.5,
            decoration: BoxDecoration(
              color: c.border.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(4),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981)
                        .withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.language_rounded,
                    color: Color(0xFF10B981),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.language,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: c.text,
                        ),
                      ),
                      Text(
                        'Pilih bahasa antarmuka aplikasi',
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),

          const Divider(height: 1, thickness: 0.7),

          // Options list
          Flexible(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(14, 10, 14, safeBottom + 16),
              itemCount: options.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (ctx, idx) {
                final opt = options[idx];
                final isSelected = app.lang == opt.language;

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    app.setLanguage(opt.language);
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.22 : 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF10B981).withValues(alpha: 0.6)
                            : c.border.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(opt.flag, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.label,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 14,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? (isDark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF047857))
                                      : c.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                opt.nativeLabel,
                                style: TextStyle(
                                  fontFamily: 'cairo',
                                  fontSize: 11,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF10B981),
                            size: 22,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
