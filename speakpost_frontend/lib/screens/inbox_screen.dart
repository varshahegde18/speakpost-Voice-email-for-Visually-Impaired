import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'speech_service.dart';
import 'inbox_detail_screen.dart';
import 'constants.dart';

class InboxScreen extends StatefulWidget {
  final String email;
  const InboxScreen({super.key, required this.email});

  @override
  _InboxScreenState createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final SpeechService _speechService = SpeechService();
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';
  double lastSoundLevel = 0.0;
  List<dynamic> inboxEmails = [];
  bool isLoading = true;
  String? errorMessage;
  bool isListingEmails = false;
  final _storage = FlutterSecureStorage(); 

  @override
  void initState() {
    super.initState();
    print("InboxScreen initState called: email=${widget.email}");
    _initializeScreen();
  }

  Future<void> _initializeScreen() async {
    // Fetch emails first to avoid overlap with speech
    await fetchInboxEmails();
    if (mounted) {
      // Delay prompt to ensure email fetching doesn't interrupt
      await Future.delayed(const Duration(seconds: 2));
      await _promptInputMode();
    }
  }

  @override
  void dispose() {
    print("Disposing InboxScreen");
    _speechService.stop();
    super.dispose();
  }

  Future<void> _promptInputMode() async {
    if (!mounted) {
      print("Skipping input mode prompt: not mounted");
      return;
    }
    print("Starting _promptInputMode, current useVoiceInput=$useVoiceInput");
    bool originalUseVoiceInput = useVoiceInput;
    setState(() => useVoiceInput = true);

    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    await _speechService.speak("You are in the inbox screen. Would you like to continue with voice commands or type? Say voice or type.");
    print("Input mode prompt spoken successfully");

    await _selectInputMode();
    if (!mounted) return;

    if (!useVoiceInput && originalUseVoiceInput) {
      setState(() => useVoiceInput = originalUseVoiceInput);
    }

    if (useVoiceInput) {
      print("Starting toggleListening after input mode selection");
      await toggleListening();
    } else {
      print("Switched to typing mode, no toggleListening");
    }
  }

  // In InboxScreen.dart, replace fetchInboxEmails with:
Future<void> fetchInboxEmails() async {
    if (widget.email.isEmpty || widget.email == 'unknown') {
      print("Error: Invalid email address: ${widget.email}");
      setState(() {
        isLoading = false;
        errorMessage = 'Invalid email address. Please log in again.';
      });
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Invalid email address. Please log in again.");
      }
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      return;
    }

    String? accessToken = await _storage.read(key: 'access_token_${widget.email}');
    print('Fetching inbox with access_token: $accessToken');
    if (accessToken == null) {
      print('No access token found for ${widget.email}');
      setState(() {
        isLoading = false;
        errorMessage = 'Please sign in again to access your inbox.';
      });
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Please sign in again to access your inbox.");
      }
      Navigator.pushReplacementNamed(context, '/login');
      return;
    }

    final url = Uri.parse('$FETCH_INBOX_ENDPOINT?email=${Uri.encodeComponent(widget.email)}&t=${DateTime.now().millisecondsSinceEpoch}&cache_bust=${DateTime.now().microsecondsSinceEpoch}');
    print("Fetching emails from: $url");
    setState(() {
      isLoading = true;
      errorMessage = null;
      inboxEmails = [];
    });
    try {
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $accessToken'}, // Add this
      ).timeout(Duration(seconds: 75), onTimeout: () {
        throw Exception('Request timed out. Please check your network or try again.');
      });
      print("Fetch inbox response: status=${response.statusCode}, body=${response.body}");
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        print("📩 Fetched ${result['emails']?.length ?? 0} emails");
        if (result['status'] == 'success') {
          setState(() {
            inboxEmails = (result['emails'] ?? []).map((email) {
              print("Email fetched: message_id=${email['message_id']}, subject=${email['subject']}");
              if (email['attachment'] != null && email['attachment'] != 'No Attachment') {
                String filename = email['attachment'].split('/').last;
                String type = filename.endsWith('.jpg') || filename.endsWith('.jpeg') || filename.endsWith('.png') ? 'image' : 'file';
                email['attachments'] = [
                  {
                    'type': type,
                    'url': email['attachment'],
                    'name': filename,
                  }
                ];
              } else {
                email['attachments'] = [];
              }
              return email;
            }).toList();
            isLoading = false;
          });
          if (inboxEmails.isEmpty && useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
            await _speechService.speak("Your inbox is empty or no new emails were found.");
          }
        } else {
          throw Exception(result['error'] ?? 'Invalid response from server');
        }
      } else {
        throw Exception('Failed to load emails: ${response.statusCode}');
      }
    } catch (e) {
      print('Error fetching inbox emails: $e');
      if (!mounted) return;
      setState(() {
        isLoading = false;
        errorMessage = e.toString();
      });
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Failed to load emails. Please check your connection or try again.");
      }
    }
  }

  Future<void> _toggleSpeech(Map<String, dynamic> email) async {
    if (isSpeaking) {
      await _speechService.stop();
      setState(() => isSpeaking = false);
      return;
    }

    setState(() => isSpeaking = true);
    String content = "Subject: ${email['subject']}. From: ${email['sender']}. Sent on: ${email['timestamp']}. Message: ${email['body']}";
    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    await _speechService.speak(content);
    if (mounted) {
      setState(() => isSpeaking = false);
    }
  }

  String _filterText(Map<String, dynamic> email) {
    String text = "Subject: ${email['subject'] ?? 'No Subject'}. "
        "From: ${email['sender'] ?? 'Unknown Sender'}. "
        "Sent on: ${email['timestamp'] ?? 'Time not available'}. "
        "${email['body'] ?? ''}";
    text = text.replaceAllMapped(
      RegExp(r'https?://[^\s]+'),
      (match) => " There is a link. If you like to follow, tap on it. ",
    );
    return text;
  }

  Future<void> _selectInputMode() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && mounted && useVoiceInput) {
      print("Listening for input mode, attempt $attempt");
      setState(() {
        isListening = true;
        livePreviewText = 'Say voice or type';
      });

      await _speechService.stop();
      await _speechService.initializeStt();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      String response = await _speechService.listen(
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 5),
        minConfidence: 0.6,
      );
      if (!mounted) return;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });
      print("Input mode response: '$response'");

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (normalizedResponse == 'voice') {
        setState(() => useVoiceInput = true);
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Continuing with voice commands.");
        print("Selected voice input mode");
        return; // Exit to allow toggleListening in _promptInputMode
      } else if (normalizedResponse == 'type') {
        setState(() => useVoiceInput = false);
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("You can now interact manually.");
        print("Selected typing mode");
        return;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("I didn't hear you. Please say voice or type clearly.");
          print("No valid response detected, retrying");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("No clear response detected. Switching to typing mode.");
          print("Defaulting to typing mode after $maxAttempts attempts");
          setState(() => useVoiceInput = false);
          return;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Please say voice or type clearly.");
          print("No valid response detected, retrying");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("No clear response detected. Switching to typing mode.");
          print("Defaulting to typing mode after $maxAttempts attempts");
          setState(() => useVoiceInput = false);
          return;
        }
      }
    }
  }

  Future<String> _listenWithTimeout() async {
    setState(() {
      isListening = true;
      livePreviewText = 'Say a command';
    });

    await _speechService.stop();
    await _speechService.initializeStt();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    String response = await _speechService.listen(
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 6),
      minConfidence: 0.6,
    );

    if (mounted) {
      setState(() {
        isListening = false;
        livePreviewText = '';
      });
    }
    print("ListenWithTimeout response: '$response'");
    return response;
  }

  Future<bool> _listenForYesNo() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && mounted && useVoiceInput) {
      print("Listening for yes/no, attempt $attempt");
      setState(() {
        isListening = true;
        livePreviewText = 'Say yes or no';
      });

      await _speechService.stop();
      await _speechService.initializeStt();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      String response = await _speechService.listen(
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 5),
        minConfidence: 0.6,
      );
      if (!mounted) return false;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });
      print("Yes/No response: '$response'");

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (normalizedResponse.contains('yes') || normalizedResponse.contains('yeah') || normalizedResponse.contains('sure')) {
        return true;
      } else if (normalizedResponse.contains('no')) {
        return false;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("I didn't hear you. Please say yes or no again.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("No response detected. Skipping action.");
          return false;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Please say yes or no.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("No response detected. Skipping action.");
          return false;
        }
      }
    }
    return false;
  }

  Future<void> _promptContinue() async {
    if (isListingEmails || !mounted || !useVoiceInput) return;

    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    await _speechService.speak("Do you want to continue with this screen? Say yes or no.");
    print("Prompting: Do you want to continue with this screen?");
    bool continueSession = await _listenForYesNo();
    print("Continue session response: $continueSession");

    if (continueSession && mounted) {
      await toggleListening();
    } else {
      print("User declined to continue, returning to home");
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Navigating to home.");
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    }
  }

  Future<void> toggleListening() async {
    if (!mounted || !useVoiceInput) return;

    if (isListening) {
      await _speechService.stop();
      setState(() {
        isListening = false;
        livePreviewText = '';
        lastFinalText = '';
        isListingEmails = false;
      });
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Stopped listening.");
      await _promptContinue();
      return;
    }

    bool available = await _speechService.initializeStt();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Speech recognition not available. Please check microphone permissions.')));
      }
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Speech recognition not available. Please check microphone permissions.");
      await _promptContinue();
      return;
    }

    setState(() {
      isListening = true;
      lastFinalText = '';
      livePreviewText = 'Say a command';
    });

    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    await _speechService.speak("Say list emails, read email number, open email number, go to home, or back to navigate your inbox.");
    await Future.delayed(const Duration(seconds: 3));

    int retryCount = 0;
    const maxRetries = 3;

    while (retryCount < maxRetries && mounted && useVoiceInput) {
      String command = await _listenWithTimeout();
      if (!mounted) return;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      if (command.isEmpty) {
        retryCount++;
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("I didn't hear you. Please say a command.");
        await Future.delayed(const Duration(seconds: 3));
        if (retryCount < maxRetries) {
          setState(() => isListening = true);
          continue;
        }
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Too many failed attempts. Switching to typing mode.");
        setState(() => useVoiceInput = false);
        await _promptContinue();
        return;
      }

      if (command == lastFinalText) {
        print("Ignoring duplicate command: '$command'");
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Please say a new command.");
        await Future.delayed(const Duration(seconds: 1));
        setState(() => isListening = true);
        continue;
      }

      lastFinalText = command;
      String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Raw command: '$command'");
      print("Normalized command: '$normalizedCommand'");

      if (['list emails', 'list email', 'list images', 'list mails', 'list mail'].contains(normalizedCommand)) {
        await listEmails();
        setState(() {
          isListening = true;
          livePreviewText = 'Say a command';
        });
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Say list emails, read email number, open email number, go to home, or back to navigate your inbox.");
        await Future.delayed(const Duration(seconds: 3));
        continue;
      }

      RegExp emailCommandRegex = RegExp(r'^(read email|open email)\s*(one|two|three|four|five|\d+)$');
      Match? match = emailCommandRegex.firstMatch(normalizedCommand);
      if (match != null) {
        String action = match.group(1)!;
        String indexStr = match.group(2)!;
        int? index = _parseIndex(indexStr);
        if (index == null || index < 1 || index > inboxEmails.length) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Invalid email number. Please say a number between one and ${inboxEmails.length}.");
          await Future.delayed(const Duration(seconds: 1));
          setState(() => isListening = true);
          continue;
        }
        int emailIndex = index - 1;
        Map<String, dynamic> email = inboxEmails[emailIndex];

        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("You said: $action $indexStr. Say yes to confirm or no to cancel.");
        bool confirmed = await _listenForYesNo();
        if (!confirmed) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("$action canceled.");
          await _promptContinue();
          continue;
        }

        if (action == 'read email') {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Reading email $index.");
          await _toggleSpeech(email);
          await _promptContinue();
        } else {
          print("Navigating to InboxDetailScreen with email=${email['subject']}, useVoiceInput=$useVoiceInput");
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Opening email $index.");
          setState(() => useVoiceInput = false);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => InboxDetailScreen(
                email: email,
                useVoiceInput: true,
                userEmail: widget.email,
              ),
            ),
          ).then((result) async {
            print("Returned from InboxDetailScreen, result: $result");
            if (result == true) {
              await fetchInboxEmails();
            }
            if (mounted) {
              print("Setting useVoiceInput=true before prompting input mode");
              setState(() => useVoiceInput = true);
              await Future.delayed(Duration(milliseconds: 200));
              await _promptInputMode();
            }
          });
        }
        continue;
      }

      if (normalizedCommand == 'go to home' || normalizedCommand == 'back') {
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Returning to home.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        return;
      }

      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("I didn't understand. Please say list emails, read email number, open email number, go to home, or back.");
      await Future.delayed(const Duration(seconds: 3));
      setState(() => isListening = true);
    }
  }

  int? _parseIndex(String indexStr) {
    Map<String, int> numberMap = {
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
    };
    if (numberMap.containsKey(indexStr)) {
      return numberMap[indexStr];
    }
    return int.tryParse(indexStr);
  }

  Future<void> listEmails() async {
    if (!mounted || !useVoiceInput) return;

    setState(() => isListingEmails = true);
    if (inboxEmails.isEmpty) {
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("No emails in your inbox.");
      setState(() {
        isListingEmails = false;
        isListening = false;
      });
      await toggleListening();
      return;
    }

    for (int i = 0; i < inboxEmails.length && mounted && useVoiceInput; i++) {
      print("Processing inbox email ${i + 1}");
      var email = inboxEmails[i];
      String emailText = "Email ${i + 1}, from ${email['sender'] ?? 'Unknown sender'}, subject ${email['subject'] ?? 'No Subject'}";

      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak(emailText);
      await Future.delayed(const Duration(seconds: 1));

      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Say continue or stop.");
      setState(() {
        isListening = true;
        livePreviewText = 'Listening for continue or stop...';
      });

      String detectedCommand = await _listenForContinueOrStop();
      if (!mounted) return;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      if (detectedCommand == 'stop') {
        print("Stop command detected");
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Stopped listing emails. Say list emails, open email number, go to home, or back.");
        setState(() => isListingEmails = false);
        await toggleListening();
        return;
      }
    }

    if (mounted && useVoiceInput) {
      setState(() {
        isListingEmails = false;
        isListening = false;
      });
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Finished listing emails. Say list emails, open email number, go to home, or back.");
      await toggleListening();
    }
  }

  Future<String> _listenForContinueOrStop() async {
    setState(() {
      isListening = true;
      livePreviewText = 'Listening for continue or stop...';
    });

    await _speechService.stop();
    await _speechService.initializeStt();
    await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
    String response = await _speechService.listen(
      listenFor: const Duration(seconds: 5),
      pauseFor: const Duration(seconds: 5),
      minConfidence: 0.6,
    );

    if (mounted) {
      setState(() {
        isListening = false;
        livePreviewText = '';
      });
    }
    print("Continue/Stop response: '$response'");
    return response.toLowerCase().contains('stop') ? 'stop' : 'continue';
  }

  Widget _buildEmailCard(Map<String, dynamic> email) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 2,
      child: Column(
        children: [
          ListTile(
            title: Text(
              email['subject'] ?? 'No Subject',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("From: ${email['sender'] ?? 'Unknown'}",
                    style: const TextStyle(color: Colors.grey)),
                Text(email['timestamp'] ?? 'Unknown Time',
                    style: const TextStyle(color: Colors.grey, fontSize: 12)),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(isSpeaking ? Icons.stop : Icons.volume_up, color: Colors.blueAccent),
                  onPressed: useVoiceInput
                      ? () => ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Use voice command: read email number')),
                          )
                      : () => _toggleSpeech(email),
                ),
                const Icon(Icons.email, color: Colors.blueAccent),
              ],
            ),
            onTap: () => _showEmailDetails(email),
          ),
          _buildInlineImages(email['attachments'] ?? []),
        ],
      ),
    );
  }

  void _showEmailDetails(Map<String, dynamic> email) {
    print("Navigating to InboxDetailScreen with email=${email['subject']}, message_id=${email['message_id']}, useVoiceInput=$useVoiceInput");
    _speechService.stop();
    if (useVoiceInput) {
      Future.delayed(Duration(milliseconds: 1000), () {
        setState(() => useVoiceInput = false);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => InboxDetailScreen(
              email: email,
              useVoiceInput: true,
              userEmail: widget.email,
            ),
          ),
        ).then((result) async {
          print("Returned from InboxDetailScreen, result: $result");
          if (result == true) {
            await fetchInboxEmails();
          }
          if (mounted) {
            print("Setting useVoiceInput=true before prompting input mode");
            setState(() => useVoiceInput = true);
            await Future.delayed(Duration(milliseconds: 200));
            await _promptInputMode();
          }
        });
      });
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => InboxDetailScreen(
            email: email,
            useVoiceInput: false,
            userEmail: widget.email,
          ),
        ),
      ).then((result) async {
        print("Returned from InboxDetailScreen, result: $result");
        if (result == true) {
          await fetchInboxEmails();
        }
      });
    }
  }

  Widget _buildInlineImages(List<dynamic> attachments) {
    List<Widget> imageWidgets = attachments
        .where((att) => att['type'] == 'image')
        .map((att) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Image.network(
                BASE_URL + att['url'],
                height: 150,
                errorBuilder: (context, error, stackTrace) =>
                    const Icon(Icons.broken_image, size: 100, color: Colors.red),
              ),
            ))
        .toList();

    return imageWidgets.isNotEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: imageWidgets),
          )
        : Container();
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _speechService.stop();
        await _speechService.initializeTts();
        await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 1500));
        await _speechService.speak("Navigating to home.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        return false;
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          backgroundColor: const Color.fromARGB(255, 135, 231, 159),
          title: Row(
            children: [
              const Icon(Icons.inbox, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Inbox',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            if (useVoiceInput)
              Card(
                elevation: 3,
                margin: const EdgeInsets.all(10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: Duration(milliseconds: 300),
                        child: Icon(
                          Icons.mic,
                          color: isListening ? Colors.red : Colors.grey,
                          size: isListening ? 28 : 24,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          livePreviewText.isEmpty ? 'Say a command' : livePreviewText,
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : inboxEmails.isEmpty
                      ? const Center(
                          child: Text('No emails found.',
                              style: TextStyle(fontSize: 18, color: Colors.grey)),
                        )
                      : ListView.builder(
                          itemCount: inboxEmails.length,
                          itemBuilder: (context, index) =>
                              _buildEmailCard(inboxEmails[index]),
                        ),
            ),
            if (useVoiceInput)
              Padding(
                padding: const EdgeInsets.all(10),
                child: ElevatedButton.icon(
                  onPressed: toggleListening,
                  icon: Icon(isListening ? Icons.stop : Icons.mic, size: 28),
                  label: Text(isListening ? 'Stop Listening' : 'Start Voice Input',
                      style: const TextStyle(fontSize: 18)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[300],
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}