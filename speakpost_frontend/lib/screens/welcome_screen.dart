import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'constants.dart';
import 'inbox_screen.dart';
import 'sent_emails_screen.dart';
import 'drafts_screen.dart';
import 'bin_screen.dart';
import 'compose_email_screen.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatefulWidget {
  final int initialIndex;
  final String email; // Added to receive email from HomeScreen
  const WelcomeScreen({super.key, this.initialIndex = 3, required this.email});

  @override
  _WelcomeScreenState createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late int selectedIndex;
  final FlutterTts _flutterTts = FlutterTts();

  late final List<Widget> pages; // Made late to initialize with email

  @override
  void initState() {
    super.initState();
    selectedIndex = widget.initialIndex;
    // Initialize pages with email
    pages = [
      ComposeEmailScreen(email: widget.email),
      InboxScreen(email: widget.email),
      SentEmailsScreen(email: widget.email),
      DraftsScreen(email: widget.email),
      BinScreen(email: widget.email),
    ];
    print("WelcomeScreen: Initialized with tab $selectedIndex, email: ${widget.email}");
    _initializeTts();
  }

  Future<void> _initializeTts() async {
    try {
      await _flutterTts.setLanguage("en-US");
      await _flutterTts.setPitch(1.0);
      await _flutterTts.setSpeechRate(0.8);
      await _flutterTts.setVolume(0.5);
      await _flutterTts.awaitSpeakCompletion(true);
      print("WelcomeScreen: TTS initialized successfully");
    } catch (e) {
      print("WelcomeScreen: TTS initialization error: $e");
    }
  }

  @override
  void dispose() {
    print("WelcomeScreen: Disposing, stopping TTS");
    _flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool isWideScreen = MediaQuery.of(context).size.width > 800;

    return WillPopScope(
      onWillPop: () async {
        print("WelcomeScreen: Device back button pressed, popping to HomeScreen");
        await _flutterTts.stop();
        Navigator.pop(context);
        return false;
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color.fromARGB(255, 246, 249, 247),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              print("WelcomeScreen: Back button pressed, popping to HomeScreen");
              await _flutterTts.stop();
              Navigator.pop(context);
            },
          ),
          title: Row(
            children: [
              Image.asset('assets/images/logo.png', width: 40),
              const SizedBox(width: 10),
              const Text(
                'SpeakPost',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          actions: [_buildUserProfile()],
        ),
        body: Row(
          children: [
            if (isWideScreen)
              Container(
                width: 300,
                alignment: Alignment.topCenter,
                child: _buildSidebar(),
              ),
            Expanded(child: pages[selectedIndex]),
          ],
        ),
        drawer: isWideScreen ? null : Drawer(child: _buildSidebar()),
      ),
    );
  }

  Widget _buildUserProfile() {
    bool isWideScreen = MediaQuery.of(context).size.width > 600;
    String firstLetter = widget.email.isNotEmpty ? widget.email[0].toUpperCase() : '?';

    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isWideScreen)
            Text(
              widget.email, // Use widget.email instead of userEmail
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          const SizedBox(width: 10),
          CircleAvatar(
            backgroundColor: Colors.blue,
            radius: 20,
            child: Text(
              firstLetter,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
            ),
          ),
          const SizedBox(width: 10),
          Tooltip(
            message: "Logout",
            child: IconButton(
              icon: const Icon(Icons.logout, color: Colors.red, size: 28),
              onPressed: () => _logout(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: double.infinity,
      color: Colors.blue[50],
      padding: const EdgeInsets.all(10),
      child: SingleChildScrollView(
        child: Column(
          children: [
            _buildSidebarCard(Icons.create, 'Compose', 0),
            _buildSeparator(),
            _buildSidebarCard(Icons.inbox, 'Inbox', 1),
            _buildSeparator(),
            _buildSidebarCard(Icons.send, 'Sent', 2),
            _buildSeparator(),
            _buildSidebarCard(Icons.drafts, 'Draft', 3),
            _buildSeparator(),
            _buildSidebarCard(Icons.delete, 'Bin', 4),
            _buildSeparator(),
            const SizedBox(height: 30),
            _buildLogoutCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarCard(IconData icon, String label, int index) {
    return Card(
      elevation: selectedIndex == index ? 6 : 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: selectedIndex == index ? Colors.blue[200] : Colors.white,
      child: InkWell(
        onTap: () {
          print("WelcomeScreen: Switching to tab $index ($label)");
          setState(() => selectedIndex = index);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 25),
          child: Row(
            children: [
              Icon(icon, size: 40, color: Colors.blueGrey[700]),
              const SizedBox(width: 20),
              Text(
                label,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogoutCard() {
    return Card(
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: Colors.red[50],
      child: InkWell(
        onTap: () => _logout(context),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.logout, color: Colors.red, size: 30),
              const SizedBox(width: 10),
              const Text(
                'Logout',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.red),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
  print("WelcomeScreen: Logging out for ${widget.email}");
  await _flutterTts.stop();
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
          await _flutterTts.speak('Error signing out on server. Please try again.');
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
      await _flutterTts.speak('Logged out successfully. Redirecting to login screen.');
    }
    if (mounted) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/',
        (route) => false,
      );
    }
  } catch (e) {
    print("WelcomeScreen: Logout error: $e");
    if (!kIsWeb) {
      await _flutterTts.speak('Error logging out: $e');
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error logging out: $e')),
      );
    }
  }
}
  Widget _buildSeparator() {
    return const Divider(height: 1, thickness: 1);
  }
}