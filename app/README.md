# SLIDE app

Flutter client for SLIDE — Slide Anywhere. One codebase serves riders, drivers
and the web admin dashboard.

```bash
flutter pub get
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter analyze
flutter test
flutter build apk --debug
flutter build web --release
```

See the repository root `README.md` for backend setup and `DEPLOYMENT.md` for
signing and release instructions.
