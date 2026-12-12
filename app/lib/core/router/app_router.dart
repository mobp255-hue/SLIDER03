import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/admin/presentation/admin_shell.dart';
import '../../features/auth/presentation/account_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/auth/presentation/update_password_screen.dart';
import '../../features/auth/presentation/welcome_screen.dart';
import '../../features/auth/state/auth_state.dart';
import '../../features/driver/presentation/driver_onboarding_screen.dart';
import '../../features/driver/presentation/driver_shell.dart';
import '../../features/rider/presentation/rider_shell.dart';
import '../../features/shared/presentation/notifications_screen.dart';
import '../../features/shared/presentation/safety_screen.dart';
import '../config/app_config.dart';
import '../supabase/supabase_providers.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final location = state.matchedLocation;

      // A recovery link establishes a temporary authenticated session.
      // Keep the user on the password form even though they are signed in;
      // otherwise the normal auth-route redirect sends them to /home, and
      // the recovery redirect immediately sends them back here forever.
      if (refresh.passwordRecovery) {
        return location == '/update-password' ? null : '/update-password';
      }

      final authUser = Supabase.instance.client.auth.currentUser;
      final signedIn = authUser != null &&
          Supabase.instance.client.auth.currentSession != null;
      const authRoutes = {
        '/welcome',
        '/login',
        '/register',
        '/forgot-password',
        '/update-password',
      };

      if (!signedIn) {
        if (authRoutes.contains(location)) return null;
        return '/welcome';
      }

      if (authRoutes.contains(location) || location == '/') return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const RoleHome(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/update-password',
        builder: (context, state) => const UpdatePasswordScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (context, state) => const RoleHome(),
      ),
      GoRoute(
        path: '/rider',
        builder: (context, state) => const RiderShell(),
      ),
      GoRoute(
        path: '/rider/trip/:id',
        builder: (context, state) => RiderTripScreen(
          bookingId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/driver',
        builder: (context, state) => const DriverGate(),
      ),
      GoRoute(
        path: '/driver/onboarding',
        builder: (context, state) => const DriverGate(),
      ),
      GoRoute(
        path: '/driver/trip/:id',
        builder: (context, state) => DriverTripScreen(
          bookingId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminGate(),
      ),
      GoRoute(
        path: '/account',
        builder: (context, state) => const AccountScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/safety',
        builder: (context, state) => const SafetyScreen(),
      ),
    ],
  );
});

/// Dispatches the signed-in user to the correct home experience.
class RoleHome extends ConsumerWidget {
  const RoleHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return session.when(
      loading: () => const _BootSplash(),
      error: (e, _) => _BootError(message: '$e'),
      data: (info) {
        if (info == null) return const WelcomeScreen();
        if (info.isAdmin) return const AdminShell();
        if (info.isDriver) return const DriverGate();
        return const RiderShell();
      },
    );
  }
}

class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      ),
    );
  }
}

class _BootError extends StatelessWidget {
  const _BootError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 40),
              const SizedBox(height: 12),
              const Text('Could not load your account'),
              const SizedBox(height: 6),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/login'),
                child: const Text('Back to sign in'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    if (!AppConfig.isConfigured) return;
    _streamSubscription = ref
        .read(supabaseProvider)
        .auth
        .onAuthStateChange
        .listen(_handleAuthState, onError: (_) {});
  }

  bool passwordRecovery = false;
  StreamSubscription<AuthState>? _streamSubscription;

  void _handleAuthState(AuthState state) {
    if (state.event == AuthChangeEvent.passwordRecovery) {
      passwordRecovery = true;
    } else if (state.event == AuthChangeEvent.userUpdated ||
        state.event == AuthChangeEvent.signedOut) {
      passwordRecovery = false;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    super.dispose();
  }
}
