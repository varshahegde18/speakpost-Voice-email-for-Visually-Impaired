import 'package:flutter/material.dart';
import 'screens/bin_screen.dart';
import 'screens/drafts_screen.dart';
import 'screens/login_screen.dart';
import 'screens/sign_up_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/home_screen.dart';
import 'screens/inbox_detail_screen.dart';
import 'screens/compose_email_screen.dart';
import 'screens/welcome_screen.dart'; // Add this import

final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SpeakPostApp());
}

class SpeakPostApp extends StatelessWidget {
  const SpeakPostApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorObservers: [routeObserver],
      title: 'SpeakPost',
      theme: ThemeData(primarySwatch: Colors.blue),
      initialRoute: '/splash',
      routes: {
        '/splash': (context) => const SplashScreen(),
        '/': (context) => const LoginScreen(),
        '/sign_up': (context) => const SignUpScreen(),
        '/home': (context) {
          final String email = ModalRoute.of(context)?.settings.arguments as String? ?? 'unknown';
          return HomeScreen(email: email);
        },
        '/welcome': (context) {
          final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>? ?? {};
          return WelcomeScreen(
            initialIndex: args['initialIndex'] as int? ?? 3,
            email: args['email'] as String? ?? 'unknown',
          );
        },
        '/bin': (context) {
          final String email = ModalRoute.of(context)?.settings.arguments as String? ?? 'unknown';
          return BinScreen(email: email);
        },
        '/draft': (context) {
          final String email = ModalRoute.of(context)?.settings.arguments as String? ?? 'unknown';
          return DraftsScreen(email: email);
        },
        '/emailDetail': (context) {
          final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>? ?? {};
          return InboxDetailScreen(
            email: args['email'] as Map<String, dynamic>? ?? {},
            useVoiceInput: args['useVoiceInput'] as bool? ?? true,
            userEmail: args['userEmail'] as String? ?? 'unknown',
          );
        },
        '/compose': (context) {
          final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>? ?? {};
          return ComposeEmailScreen(
            email: args['userEmail'] as String? ?? 'unknown',
            draft: args.isNotEmpty
                ? {
                    'recipient': args['recipient'] as String? ?? '',
                    'subject': args['subject'] as String? ?? '',
                    'body': args['body'] as String? ?? '',
                    'isReply': args['isReply'] as bool? ?? false,
                    'isForward': args['isForward'] as bool? ?? false,
                  }
                : null,
          );
        },
      },
    );
  }
}