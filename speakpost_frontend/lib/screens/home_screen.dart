import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'constants.dart';
import 'speech_service.dart';
import 'welcome_screen.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  final String email; // Added to receive email from LoginScreen
  const HomeScreen({super.key, required this.email});

  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware, WidgetsBindingObserver {
  final SpeechService _speechService = SpeechService();
  bool _isListening = false;
  bool _useVoiceInput = true;
  String _livePreviewText = '';
  String _lastFinalText = '';
  bool _hasShownWelcome = false;
  bool _isActiveRoute = true;
  bool _isInitialLoad = true;
  static final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();

  @override
  void initState() {
    super.initState();
    print("HomeScreen: initState called");
    WidgetsBinding.instance.addObserver(this);
    Future.delayed(Duration.zero, () {
      if (!_hasShownWelcome && mounted) {
        print("HomeScreen: Initial load, triggering welcome prompt");
        _promptWelcome();
        _isInitialLoad = false;
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
      print("HomeScreen: didChangeDependencies, route subscribed");
      if (route.isCurrent && mounted && !_hasShownWelcome) {
        print("HomeScreen: is current route, triggering welcome prompt");
        _promptWelcome();
      }
    }
  }

  @override
  void didPopNext() {
    if (mounted) {
      print("HomeScreen: didPopNext, returned to HomeScreen, resetting state and triggering welcome prompt");
      setState(() {
        _hasShownWelcome = false;
        _isActiveRoute = true;
        _useVoiceInput = true;
        _isListening = false;
        _livePreviewText = '';
        _lastFinalText = '';
      });
      _speechService.stop(); // Clear any residual speech
      _promptWelcome();
    }
  }

  @override
  void didPushNext() {
    if (mounted) {
      print("HomeScreen: didPushNext, HomeScreen obscured, stopping speech");
      setState(() {
        _isActiveRoute = false;
        _isListening = false;
        _livePreviewText = '';
        _lastFinalText = '';
        _hasShownWelcome = false;
      });
      _speechService.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    print("HomeScreen: AppLifecycleState changed to $state");
    if (state == AppLifecycleState.resumed && mounted && _isActiveRoute) {
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) {
        print("HomeScreen: Resumed and is current route, triggering welcome prompt");
        setState(() {
          _hasShownWelcome = false;
          _useVoiceInput = true;
          _isListening = false;
          _livePreviewText = '';
          _lastFinalText = '';
        });
        _promptWelcome();
      }
    }
  }

  @override
  void dispose() {
    print("HomeScreen: Disposing, unsubscribing route observer and stopping speech");
    routeObserver.unsubscribe(this);
    _speechService.stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _promptWelcome() async {
    if (!mounted || !_isActiveRoute) {
      print("HomeScreen: Skipping welcome prompt: not mounted or not active");
      return;
    }
    print("HomeScreen: Starting _promptWelcome, hasShownWelcome=$_hasShownWelcome");
    _hasShownWelcome = true;
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500)); // Increased for Android
    }
    try {
      await _speechService.speak("Welcome to SpeakPost, you are in the Home screen.");
      print("HomeScreen: Welcome message spoken successfully");
      await _promptInputMode();
    } catch (e) {
      print("HomeScreen: Speech error in _promptWelcome: $e");
      await _speechService.speak("Welcome to SpeakPost. Please select input mode.");
      await _promptInputMode();
    }
  }

  Future<void> _promptInputMode() async {
    if (!mounted || !_isActiveRoute) {
      print("HomeScreen: Skipping input mode prompt: not mounted or not active");
      return;
    }
    print("HomeScreen: Starting _promptInputMode, current useVoiceInput=$_useVoiceInput");
    setState(() {
      _useVoiceInput = true;
      _isListening = false;
      _livePreviewText = '';
      _lastFinalText = '';
    });

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    try {
      await _speechService.speak("Would you like to continue with voice commands or type? Say voice or type.");
      print("HomeScreen: Input mode prompt spoken successfully");
    } catch (e) {
      print("HomeScreen: Speech error in _promptInputMode: $e");
      await _speechService.speak("Please say voice or type to continue.");
    }

    await _selectInputMode();
  }

  Future<void> _selectInputMode() async {
    if (!mounted || !_isActiveRoute) {
      print("HomeScreen: Skipping input mode selection: not mounted or not active");
      return;
    }
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && _useVoiceInput && mounted && _isActiveRoute) {
      print("HomeScreen: Listening for input mode, attempt $attempt");
      setState(() {
        _isListening = true;
        _livePreviewText = 'Say voice or type';
      });

      await _speechService.stop();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      String response = await _speechService.listen(
        listenFor: kIsWeb ? const Duration(seconds: 7) : const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 5),
        minConfidence: 0.4,
      );
      if (!mounted || !_isActiveRoute) return;

      setState(() {
        _isListening = false;
        _livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("HomeScreen: Input mode response: '$normalizedResponse'");

      if (normalizedResponse == 'voice') {
        setState(() => _useVoiceInput = true);
        await _speechService.speak("Continuing with voice commands.");
        await toggleListening();
        return;
      } else if (normalizedResponse == 'type') {
        setState(() => _useVoiceInput = false);
        await _speechService.speak("You can work manually now.");
        return;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("I didn't hear you. Please say voice or type.");
          await Future.delayed(const Duration(seconds: 2));
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => _useVoiceInput = false);
          return;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("Please say voice or type.");
          await Future.delayed(const Duration(seconds: 2));
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => _useVoiceInput = false);
          return;
        }
      }
    }
  }

  Future<void> toggleListening() async {
    if (!mounted || !_useVoiceInput || !_isActiveRoute) {
      print("HomeScreen: Skipping toggleListening: not mounted, not voice input, or not active");
      return;
    }

    if (_isListening) {
      await _speechService.stop();
      if (mounted) {
        setState(() {
          _isListening = false;
          _livePreviewText = '';
          _lastFinalText = '';
        });
      }
      await _speechService.speak("Stopped listening.");
      return;
    }

    bool available = await _speechService.initializeStt();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Speech recognition not available.')));
      }
      await _speechService.speak("Speech recognition not available.");
      return;
    }

    if (mounted) {
      setState(() {
        _isListening = true;
        _livePreviewText = 'Say a command';
        _lastFinalText = '';
      });
    }

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Say compose email, open inbox, open sent emails, open drafts, open bin, or logout.");
    await Future.delayed(const Duration(seconds: 3)); // Match DraftsScreen
    await _listenForCommands();
  }

  Future<void> _listenForCommands() async {
    if (!mounted || !_isActiveRoute) {
      print("HomeScreen: Skipping listenForCommands: not mounted or not active");
      return;
    }
    int retryCount = 0;
    const maxRetries = 3;

    while (retryCount < maxRetries && mounted && _useVoiceInput && _isActiveRoute) {
      setState(() {
        _isListening = true;
        _livePreviewText = 'Say a command';
      });

      await _speechService.stop();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      String command = await _speechService.listen(
        listenFor: kIsWeb ? const Duration(seconds: 7) : const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 5),
        minConfidence: 0.4,
      );
      if (!mounted || !_isActiveRoute) return;

      setState(() {
        _isListening = false;
        _livePreviewText = '';
      });

      if (command.isEmpty) {
        retryCount++;
        await _speechService.speak("I didn't hear you. Please say compose email, open inbox, open sent emails, open drafts, open bin, or logout.");
        await Future.delayed(const Duration(seconds: 3));
        if (retryCount < maxRetries && _isActiveRoute) {
          continue;
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => _useVoiceInput = false);
          return;
        }
      }

      if (command == _lastFinalText) {
        print("HomeScreen: Ignoring duplicate command: '$command'");
        await _speechService.speak("Please say a new command.");
        await Future.delayed(const Duration(seconds: 1));
        continue;
      }

      _lastFinalText = command;
      String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("HomeScreen: Command matching: checking '$normalizedCommand'");

      if (normalizedCommand == 'open sent emails' || normalizedCommand == 'open send emails' || normalizedCommand == 'open send eamils') {
        print("HomeScreen: Matched sent emails command: '$normalizedCommand'");
        await _speechService.speak("Opening sent emails.");
        await _navigateToWelcomeScreen(2);
        return;
      } else if (normalizedCommand == 'open inbox') {
        print("HomeScreen: Matched inbox command: '$normalizedCommand'");
        await _speechService.speak("Opening inbox.");
        await _navigateToWelcomeScreen(1);
        return;
      } else if (normalizedCommand == 'open drafts' || normalizedCommand == 'open draft') {
        print("HomeScreen: Matched drafts command: '$normalizedCommand'");
        await _speechService.speak("Opening drafts.");
        await _navigateToWelcomeScreen(3);
        return;
      } else if (normalizedCommand == 'open bin') {
        print("HomeScreen: Matched bin command: '$normalizedCommand'");
        await _speechService.speak("Opening bin.");
        await _navigateToWelcomeScreen(4);
        return;
      } else if (normalizedCommand == 'compose email') {
        print("HomeScreen: Matched compose email command: '$normalizedCommand'");
        await _speechService.speak("Opening compose email.");
        await _navigateToWelcomeScreen(0);
        return;
      } else if (normalizedCommand == 'logout') {
        print("HomeScreen: Matched logout command: '$normalizedCommand'");
        await _speechService.speak("Logging out.");
        await _logout(context);
        return;
      } else {
        print("HomeScreen: No match for command: '$normalizedCommand'");
        await _speechService.speak("I didn't understand. Please say compose email, open inbox, open sent emails, open drafts, open bin, or logout.");
        await Future.delayed(const Duration(seconds: 3));
      }
    }
  }

  Future<void> _navigateToWelcomeScreen(int index) async {
  if (mounted) {
    print("HomeScreen: Navigating to WelcomeScreen with index $index and email ${widget.email}");
    await _speechService.stop();
    setState(() {
      _isListening = false;
      _useVoiceInput = false;
      _livePreviewText = '';
      _lastFinalText = '';
      _isActiveRoute = false;
      _hasShownWelcome = false;
    });
    final result = await Navigator.pushNamed(
      context,
      '/welcome',
      arguments: {'initialIndex': index, 'email': widget.email},
    );
    if (mounted && (result == 'welcome' || result == null)) {
      print("HomeScreen: Returned from WelcomeScreen, triggering welcome prompt");
      setState(() {
        _hasShownWelcome = false;
        _isActiveRoute = true;
        _useVoiceInput = true;
        _isListening = false;
        _livePreviewText = '';
        _lastFinalText = '';
      });
      _promptWelcome();
    }
  }
}

Future<void> _logout(BuildContext context) async {
  print("HomeScreen: Logging out for ${widget.email}");
  await _speechService.stop();
  try {
    final storage = FlutterSecureStorage();
    String? accessToken = await storage.read(key: 'access_token_${widget.email}');
    if (accessToken != null) {
      final response = await http.post(
        Uri.parse('$BASE_URL/sign_out'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
        body: jsonEncode({'email': widget.email}),
      );
      print('sign_out response: ${response.statusCode}, ${response.body}');
      if (response.statusCode != 200) {
        print('Failed to sign out on backend: ${response.body}');
        if (!kIsWeb) {
          await _speechService.speak('Error signing out on server. Please try again.');
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error signing out on server')),
          );
        }
        return;
      }
    }

    // Clear storage and set logout flag
    await storage.deleteAll();
    await storage.write(key: 'recently_logged_out', value: 'true');
    print('Cleared FlutterSecureStorage: ${await storage.readAll()}');

    if (!kIsWeb) {
      await _speechService.speak('Logged out successfully. Redirecting to login screen.');
    }
    if (mounted) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/',
        (route) => false,
      );
    }
  } catch (e) {
    print("HomeScreen: Logout error: $e");
    if (!kIsWeb) {
      await _speechService.speak('Error logging out: $e');
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error logging out: $e')),
      );
    }
  }
}

  Widget _buildUserProfile() {
    bool isWideScreen = MediaQuery.of(context).size.width > 600;
    String firstLetter = widget.email.isNotEmpty ? widget.email[0].toUpperCase() : '?'; // Use widget.email

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isWideScreen)
            Text(
              widget.email, // Use widget.email
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          const SizedBox(width: 6),
          CircleAvatar(
            backgroundColor: Colors.blue,
            radius: 14,
            child: Text(
              firstLetter,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: "Logout",
            child: IconButton(
              icon: const Icon(Icons.logout, color: Colors.red, size: 22),
              onPressed: () => _logout(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLargeButton(IconData icon, String label, int index, Color startColor, Color endColor) {
    return GestureDetector(
      onTap: () => _navigateToWelcomeScreen(index),
      child: Container(
        width: double.infinity,
        height: 80,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [startColor, endColor],
          ),
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              color: Colors.black26,
              blurRadius: 4,
              offset: Offset(2, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 32, color: Colors.white),
            const SizedBox(width: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color.fromARGB(255, 246, 249, 247),
        elevation: 3,
        title: Row(
          children: [
            Image.asset('assets/images/logo.png', width: 36),
            const SizedBox(width: 9),
            const Text(
              'SpeakPost',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.blueGrey,
              ),
            ),
          ],
        ),
        actions: [_buildUserProfile()],
      ),
      body: Column(
        children: [
          if (_useVoiceInput)
            Card(
              elevation: 3,
              margin: const EdgeInsets.all(8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      child: Icon(
                        Icons.mic,
                        color: _speechService.isListening ? Colors.red : Colors.grey,
                        size: _speechService.isListening ? 26 : 22,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _livePreviewText.isEmpty ? 'Say a command' : _livePreviewText,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'Welcome to SpeakPost',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Colors.blueGrey,
              shadows: [
                Shadow(
                  blurRadius: 3,
                  color: Colors.black26,
                  offset: Offset(1, 1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.fromARGB(255, 240, 248, 255),
                    Color.fromARGB(255, 220, 240, 255),
                  ],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  children: [
                    _buildLargeButton(Icons.create, 'Compose', 0, Colors.blue[500]!, Colors.blue[700]!),
                    const SizedBox(height: 12),
                    _buildLargeButton(Icons.inbox, 'Inbox', 1, const Color.fromARGB(255, 135, 231, 159), const Color.fromARGB(255, 100, 200, 130)),
                    const SizedBox(height: 12),
                    _buildLargeButton(Icons.send, 'Sent', 2, const Color.fromARGB(255, 239, 133, 220), const Color.fromARGB(255, 210, 100, 190)),
                    const SizedBox(height: 12),
                    _buildLargeButton(Icons.drafts, 'Drafts', 3, const Color.fromARGB(255, 241, 169, 93), const Color.fromARGB(255, 220, 140, 70)),
                    const SizedBox(height: 12),
                    _buildLargeButton(Icons.delete, 'Bin', 4, const Color.fromARGB(255, 230, 82, 82), const Color.fromARGB(255, 200, 60, 60)),
                  ],
                ),
              ),
            ),
          ),
          if (_useVoiceInput)
            Padding(
              padding: const EdgeInsets.all(8),
              child: ElevatedButton.icon(
                onPressed: toggleListening,
                icon: Icon(_speechService.isListening ? Icons.stop : Icons.mic, size: 26),
                label: Text(
                  _speechService.isListening ? 'Stop Listening' : 'Start Voice Input',
                  style: const TextStyle(fontSize: 16),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue[300],
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
        ],
      ),
    );
  }
}