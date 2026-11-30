import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/ai_settings_provider.dart';
import '../theme/app_tokens.dart';
import '../widgets/glass_surface.dart';
import '../widgets/provider_api_card.dart';

/// Dedicated frosted glass page for pasting, testing, discovering models, and activating AI API keys.
class ApiKeysScreen extends StatelessWidget {
  const ApiKeysScreen({super.key});

  /// Navigates to [ApiKeysScreen] with a smooth fade+slide transition.
  static Future<void> open(BuildContext context) {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration:
            disableAnim ? Duration.zero : const Duration(milliseconds: 240),
        reverseTransitionDuration:
            disableAnim ? Duration.zero : const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => const ApiKeysScreen(),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.05, 0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                ),
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final aiSettings = context.watch<AiSettingsProvider>();
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: GlassBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppLayout.maxContentWidth,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        GlassCircleButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          tooltip: 'Back',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            'AI API Keys',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        GlassContainer(
                          borderRadius: AppRadius.pill,
                          blur: 0,
                          elevated: true,
                          borderColor: colors.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 14,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${aiSettings.activeProvider.displayName.split(' ').first} • Active',
                                style: textTheme.labelSmall?.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xxl,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _ApiGuidebookCard(),
                          const SizedBox(height: AppSpacing.md),
                          for (var i = 0;
                              i < aiSettings.providerList.length;
                              i++) ...[
                            if (i > 0) const SizedBox(height: AppSpacing.md),
                            ProviderApiCard(
                              config: aiSettings.providerList[i],
                              modelOptions: aiSettings.modelsForProvider(
                                aiSettings.providerList[i].id,
                              ),
                              isActive: aiSettings.providerList[i].id ==
                                  aiSettings.activeProviderType,
                              onSetActive: () => aiSettings.setActiveProvider(
                                aiSettings.providerList[i].id,
                              ),
                              onSave: aiSettings.updateProviderConfig,
                              onTest: () => aiSettings.testProvider(
                                aiSettings.providerList[i].id,
                              ),
                              onLoadModels: () => aiSettings.loadLiveModels(
                                aiSettings.providerList[i].id,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderGuide {
  const _ProviderGuide({
    required this.chipLabel,
    required this.titleEn,
    required this.titleBn,
    required this.badgeEn,
    required this.badgeBn,
    required this.keyFormat,
    required this.urlLabel,
    required this.url,
    required this.ctaEn,
    required this.ctaBn,
    required this.stepsEn,
    required this.stepsBn,
  });

  final String chipLabel;
  final String titleEn;
  final String titleBn;
  final String badgeEn;
  final String badgeBn;
  final String keyFormat;
  final String urlLabel;
  final String url;
  final String ctaEn;
  final String ctaBn;
  final List<String> stepsEn;
  final List<String> stepsBn;
}

const List<_ProviderGuide> _providerGuides = [
  _ProviderGuide(
    chipLabel: 'Groq',
    titleEn: 'Groq Console (Recommended • Fastest Free)',
    titleBn: 'Groq Console (রেকমেন্ডেড • সবচেয়ে দ্রুত ও ফ্রি)',
    badgeEn: 'Free • No credit card needed',
    badgeBn: 'ফ্রি • ক্রেডিট কার্ড লাগবে না',
    keyFormat: 'gsk_...',
    urlLabel: 'console.groq.com/keys',
    url: 'https://console.groq.com/keys',
    ctaEn: 'Open Groq Console',
    ctaBn: 'Groq Console খুলুন',
    stepsEn: [
      'Tap "Open Groq Console" below to open console.groq.com/keys in your browser.',
      'Sign in using "Continue with Google" or your email address (no card needed).',
      'Make sure "API Keys" is selected in the menu, then tap "Create API Key".',
      'Type any short name (e.g., "HTODO"), tap "Submit", and tap "Copy" right away (key starts with gsk_...).',
      'Return to H-TODO AI, go to the "Groq (Free)" card below, tap "Paste", and tap "Save".',
      'Tap "Test API" to confirm connection, then tap "Set Active" (use the Model refresh button anytime to pick live models).',
    ],
    stepsBn: [
      'নিচের "Groq Console খুলুন" বাটনে ট্যাপ করে ব্রাউজারে console.groq.com/keys খুলুন।',
      '"Continue with Google" অথবা ইমেইল দিয়ে সাইন-ইন করুন (কোনো কার্ড লাগবে না)।',
      'বাম মেনু থেকে "API Keys" সিলেক্ট আছে নিশ্চিত করে "Create API Key" বাটনে ট্যাপ করুন।',
      'যেকোনো একটি নাম (যেমন "HTODO") লিখে "Submit" দিন এবং সাথে সাথে gsk_... দিয়ে শুরু কী-টি "Copy" করুন।',
      'অ্যাপে ফিরে নিচের "Groq (Free)" কার্ডে "Paste" ও "Save" ট্যাপ করুন।',
      'সবশেষে "Test API" দিয়ে যাচাই করে "Set Active" বাটনে ট্যাপ করুন (প্রয়োজনে Model-এর পাশের রিফ্রেশ আইকনে লাইভ মডেল দেখতে পারবেন)।',
    ],
  ),
  _ProviderGuide(
    chipLabel: 'Gemini',
    titleEn: 'Google AI Studio (Gemini Free)',
    titleBn: 'Google AI Studio (Gemini ফ্রি)',
    badgeEn: 'Free tier • Gmail only',
    badgeBn: 'ফ্রি টিয়ার • শুধু Gmail লাগবে',
    keyFormat: 'AIza...',
    urlLabel: 'aistudio.google.com/app/apikey',
    url: 'https://aistudio.google.com/app/apikey',
    ctaEn: 'Open Google AI Studio',
    ctaBn: 'Google AI Studio খুলুন',
    stepsEn: [
      'Tap "Open Google AI Studio" below to open aistudio.google.com/app/apikey.',
      'Sign in with your Gmail / Google account and accept terms if it is your first visit.',
      'Tap the "Create API key" button near the top-right or center of the page.',
      'If asked for a Google Cloud project, choose "Create API key in new project" or select an existing project.',
      'Copy the generated key (starts with AIza...) and return to H-TODO AI.',
      'Expand or scroll to "Google Gemini (Free)" below, tap "Paste" -> "Save" -> "Test API" -> "Set Active".',
    ],
    stepsBn: [
      'নিচের "Google AI Studio খুলুন" বাটনে ট্যাপ করে aistudio.google.com/app/apikey ওপেন করুন।',
      'আপনার Gmail / Google অ্যাকাউন্ট দিয়ে সাইন-ইন করুন এবং প্রথমবার হলে শর্তাবলি Accept করুন।',
      'পেজের উপরে বা মাঝখানে থাকা "Create API key" বাটনে ট্যাপ করুন।',
      'প্রজেক্ট নির্বাচন করতে বললে "Create API key in new project" অথবা বিদ্যমান প্রজেক্ট বেছে নিন।',
      'তৈরি হওয়া AIza... কী-টি Copy করে অ্যাপে ফিরে আসুন।',
      'নিচের "Google Gemini (Free)" কার্ডে "Paste" -> "Save" -> "Test API" ও "Set Active" ট্যাপ করুন।',
    ],
  ),
  _ProviderGuide(
    chipLabel: 'OpenRouter',
    titleEn: 'OpenRouter (Multiple Free Models)',
    titleBn: 'OpenRouter (একাধিক ফ্রি মডেল)',
    badgeEn: 'Free :free models • No card',
    badgeBn: 'ফ্রি :free মডেল • কার্ড ছাড়াই',
    keyFormat: 'sk-or-...',
    urlLabel: 'openrouter.ai/keys',
    url: 'https://openrouter.ai/keys',
    ctaEn: 'Open OpenRouter Keys',
    ctaBn: 'OpenRouter খুলুন',
    stepsEn: [
      'Tap "Open OpenRouter Keys" below to visit openrouter.ai/keys.',
      'Sign in with Google, GitHub, or email.',
      'Tap "Create Key", enter a name (e.g., "HTODO"), leave Credit Limit blank, and tap "Create".',
      'Copy the key starting with sk-or-... immediately before closing the dialog (it is shown only once).',
      'Return here to the "OpenRouter (Free)" card, tap "Paste" -> "Save", and keep a ":free" model selected.',
      'Tap "Test API" and then "Set Active".',
    ],
    stepsBn: [
      'নিচের "OpenRouter খুলুন" বাটনে ট্যাপ করে openrouter.ai/keys পেজে যান।',
      'Google, GitHub বা ইমেইল দিয়ে সাইন-ইন করুন।',
      '"Create Key" ট্যাপ করে একটি নাম দিন (যেমন "HTODO"), Credit Limit ঘর খালি রেখে "Create" চাপুন।',
      'sk-or-... দিয়ে শুরু কী-টি সাথে সাথে কপি করুন (ডায়ালগ বন্ধ করলে আর দেখা যায় না)।',
      'অ্যাপে ফিরে "OpenRouter (Free)" কার্ডে "Paste" -> "Save" দিন এবং ":free" যুক্ত মডেল সিলেক্ট রাখুন।',
      'শেষে "Test API" দিয়ে যাচাই করে "Set Active" ট্যাপ করুন।',
    ],
  ),
  _ProviderGuide(
    chipLabel: 'Grok',
    titleEn: 'xAI Console (Grok)',
    titleBn: 'xAI Console (Grok)',
    badgeEn: 'Console credits required',
    badgeBn: 'কনসোল ক্রেডিট প্রয়োজন হতে পারে',
    keyFormat: 'xai-...',
    urlLabel: 'console.x.ai',
    url: 'https://console.x.ai/',
    ctaEn: 'Open xAI Console',
    ctaBn: 'xAI Console খুলুন',
    stepsEn: [
      'Tap "Open xAI Console" below to open console.x.ai in your browser.',
      'Sign in with Google, X, or email and verify your team/billing credits if prompted.',
      'Open "API Keys" from the left sidebar and tap "Create API Key".',
      'Name your key, keep chat/model permissions enabled, save, and copy the key (starts with xai-...).',
      'Return to the "xAI Grok" card below, tap "Paste" -> "Save" -> "Test API" -> "Set Active".',
    ],
    stepsBn: [
      'নিচের "xAI Console খুলুন" বাটনে ট্যাপ করে console.x.ai ওপেন করুন।',
      'Google, X বা ইমেইল দিয়ে লগইন করুন এবং প্রয়োজন হলে টিম বা ক্রেডিট সেটআপ দেখুন।',
      'বাম পাশের সাইডবার থেকে "API Keys" মেনুতে গিয়ে "Create API Key" ট্যাপ করুন।',
      'কী-এর নাম লিখে চ্যাট/মডেল পারমিশন চালু রেখে Save করুন এবং xai-... কী-টি কপি করুন।',
      'নিচের "xAI Grok" কার্ডে ফিরে "Paste" -> "Save" -> "Test API" ও "Set Active" ট্যাপ করুন।',
    ],
  ),
];

class _ApiGuidebookCard extends StatefulWidget {
  const _ApiGuidebookCard();

  @override
  State<_ApiGuidebookCard> createState() => _ApiGuidebookCardState();
}

class _ApiGuidebookCardState extends State<_ApiGuidebookCard> {
  bool _expanded = false;
  bool _isBengali = false;
  int _selectedGuideIndex = 0;

  Future<void> _openConsole(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open browser')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final guide = _providerGuides[_selectedGuideIndex];
    final steps = _isBengali ? guide.stepsBn : guide.stepsEn;

    return GlassContainer(
      borderRadius: AppRadius.md,
      blur: 0,
      elevated: true,
      borderColor: colors.glassBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      Icons.menu_book_rounded,
                      size: 20,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'API Key Guidebook',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Step-by-step instructions to get a free key (Groq recommended)',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox.shrink()
                : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 1),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Text(
                        _isBengali
                            ? 'প্রোভাইডার বেছে নিন'
                            : 'Select a provider',
                        style: textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      GlassContainer(
                        borderRadius: AppRadius.pill,
                        blur: 0,
                        fillColor: colors.surfaceSubtle,
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _LangPill(
                              label: 'English',
                              selected: !_isBengali,
                              onTap: () => setState(() => _isBengali = false),
                            ),
                            _LangPill(
                              label: 'বাংলা',
                              selected: _isBengali,
                              onTap: () => setState(() => _isBengali = true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (var i = 0; i < _providerGuides.length; i++)
                        ChoiceChip(
                          label: Text(_providerGuides[i].chipLabel),
                          selected: _selectedGuideIndex == i,
                          onSelected: (_) =>
                              setState(() => _selectedGuideIndex = i),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: colors.glassBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isBengali ? guide.titleBn : guide.titleEn,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            _GuideTag(
                              label:
                                  _isBengali ? guide.badgeBn : guide.badgeEn,
                              highlighted: true,
                            ),
                            _GuideTag(
                              label:
                                  '${_isBengali ? 'ফরম্যাট' : 'Key format'}: ${guide.keyFormat}',
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        for (var s = 0; s < steps.length; s++) ...[
                          if (s > 0) const SizedBox(height: AppSpacing.sm),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.primarySoft,
                                ),
                                child: Text(
                                  '${s + 1}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  steps[s],
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colors.textPrimary,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => _openConsole(guide.url),
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 17,
                            ),
                            label: Text(
                              '${_isBengali ? guide.ctaBn : guide.ctaEn} (${guide.urlLabel})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lightbulb_outline_rounded,
                          size: 16,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            _isBengali
                                ? 'টিপস: একই কার্ডে কমা (,) দিয়ে একাধিক ব্যাকআপ কী বসাতে পারবেন। একটির ফ্রি লিমিট শেষ হলে অ্যাপ নিজেই পরের কী বা প্রোভাইডারে সুইচ করবে। কী সবসময় কেবল আপনার ফোনেই সেভ থাকে।'
                                : 'Tip: You can paste multiple backup keys separated by commas (,) in one card for automatic failover if one hits rate limits. Keys stay stored locally on your device and in your private Drive backup.',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LangPill extends StatelessWidget {
  const _LangPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? colors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected ? colors.primary : colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}

class _GuideTag extends StatelessWidget {
  const _GuideTag({required this.label, this.highlighted = false});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted ? colors.primarySoft : colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: highlighted ? colors.primary.withValues(alpha: 0.35) : colors.border,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: highlighted ? colors.primary : colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
