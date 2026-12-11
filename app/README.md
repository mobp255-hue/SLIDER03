# SLIDE app

Flutter client for SLIDE — Slide Anywhere. One codebase serves riders, drivers
and the web admin dashboard.

```bash
flutter pub get
flutter run --dart-define=APP_ENV=development \\\n  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \\\n  --dart-define=SUPABASE_ANON_KEY=<publishable-or-anon-key>
flutter analyze
flutter test
flutter build apk --debug \\\n  --dart-define=APP_ENV=production \\\n  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \\\n  --dart-define=SUPABASE_ANON_KEY=<publishable-or-anon-key>
flutter build web --release
```

See the repository root `README.md` for backend setup and `DEPLOYMENT.md` for
signing and release instructions.
