import 'package:material_ui/material_ui.dart';

import '../../../core/bootstrap.dart';
import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/slide_button.dart';
import '../../../core/widgets/slide_logo.dart';
import '../../../core/widgets/slide_text_field.dart';

/// Shown when no Supabase URL/anon key was compiled in. This makes a local or
/// demo build usable without committing any credentials. Production builds pass
/// `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _url = TextEditingController(text: AppConfig.url);
  final _key = TextEditingController(text: AppConfig.anonKey);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final url = _url.text.trim();
    final key = _key.text.trim();
    if (!url.startsWith('https://') || !url.contains('.supabase.')) {
      setState(() =>
          _error = 'Enter your Supabase project URL (https://…supabase.co).');
      return;
    }
    if (key.length < 40) {
      setState(() => _error = 'That does not look like a Supabase anon key.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppConfig.saveOverrides(url: url, anonKey: key);
      await bootstrap();
    } catch (e) {
      setState(() {
        _error = 'Could not initialise Supabase: $e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SlideLogo(size: 40),
                      const SizedBox(width: 12),
                      Text('SLIDE',
                          style: text.titleLarge?.copyWith(letterSpacing: 3)),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text('Connect your backend', style: text.headlineLarge),
                  const SizedBox(height: 8),
                  Text(
                    'This build has no Supabase credentials compiled in. Enter '
                    'the URL and anon key of your project. Only the anon key is '
                    'used here — never the service-role key.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  if (_error != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_error!,
                          style: const TextStyle(color: AppColors.danger)),
                    ),
                    const SizedBox(height: 14),
                  ],
                  SlideTextField(
                    label: 'Supabase URL',
                    controller: _url,
                    hint: 'https://xxxx.supabase.co',
                    icon: Icons.link,
                    keyboardType: TextInputType.url,
                  ),
                  const SizedBox(height: 16),
                  SlideTextField(
                    label: 'Supabase anon key',
                    controller: _key,
                    hint: 'eyJhbGciOi…',
                    icon: Icons.key_outlined,
                  ),
                  const SizedBox(height: 22),
                  SlideButton(
                    label: 'Connect and start',
                    loading: _busy,
                    onPressed: _start,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Run the migrations in supabase/migrations first. Production '
                    'builds should use --dart-define instead of this screen.',
                    style: text.bodySmall,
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
