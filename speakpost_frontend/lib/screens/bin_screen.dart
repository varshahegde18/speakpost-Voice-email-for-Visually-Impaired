import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'constants.dart';
import 'bin_email_detail_screen.dart';
import 'speech_service.dart';

class BinScreen extends StatefulWidget {
  final String email; // Added to receive email from WelcomeScreen
  const BinScreen({super.key, required this.email});

  @override
  _BinScreenState createState() => _BinScreenState();
}

class _BinScreenState extends State<BinScreen> {
  List<dynamic> binEmails = [];
  bool isLoading = true;
  final SpeechService _speechService = SpeechService();
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';
  bool isListingEmails = false;

  @override
  void initState() {
    super.initState();
    fetchBinEmails();
    _promptInputMode();
  }

  @override
  void dispose() {
    print("Disposing BinScreen");
    _speechService.stop();
    super.dispose();
  }

 Future<void> fetchBinEmails() async {
    final url = Uri.parse('$FETCH_BIN_ENDPOINT?email=${Uri.encodeComponent(widget.email)}&t=${DateTime.now().millisecondsSinceEpoch}');
    print("Fetching bin emails from: $url");
    setState(() {
      isLoading = true;
      livePreviewText = '';
    });
    try {
      final response = await http.get(url).timeout(Duration(seconds: 30), onTimeout: () {
        throw Exception('Request timed out');
      });
      print("Fetch bin response: ${response.statusCode}, body: ${response.body}");
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        print("📩 Fetched ${result['emails']?.length ?? 0} bin emails: ${jsonEncode(result['emails'])}");
        if (result['status'] == 'success') {
          final emails = (result['emails'] ?? []).toList();
          List<Map<String, dynamic>> validEmails = [];
          for (var email in emails) {
            try {
              DateTime parsedDate = _parseDate(email['timestamp']);
              email['parsed_timestamp'] = parsedDate;
              validEmails.add(email);
            } catch (e) {
              print("Skipping email with invalid timestamp: ${email['subject']} - ${email['timestamp']}, error: $e");
              continue;
            }
          }
          validEmails.sort((a, b) => b['parsed_timestamp'].compareTo(a['parsed_timestamp']));
          if (!mounted) return;
          setState(() {
            binEmails = validEmails;
            isLoading = false;
          });
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak(binEmails.isEmpty
              ? "No emails in your bin."
              : "${binEmails.length} email${binEmails.length == 1 ? '' : 's'} fetched successfully.");
        } else {
          throw Exception(result['error'] ?? 'Invalid response');
        }
      } else {
        throw Exception('Failed to fetch bin emails: ${response.statusCode}');
      }
    } catch (e) {
      print('Error fetching bin emails: $e');
      if (!mounted) return;
      setState(() {
        isLoading = false;
        livePreviewText = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to load bin emails: $e')));
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Failed to load bin emails. Please try again.");
    }
  }

  DateTime _parseDate(String timestamp) {
    try {
      // Try parsing custom format YYYY-MM-DD HH:MM:SS
      final regex = RegExp(r'^(\d{4})-(\d{2})-(\d{2})\s(\d{2}):(\d{2}):(\d{2})$');
      if (regex.hasMatch(timestamp)) {
        final match = regex.firstMatch(timestamp)!;
        return DateTime(
          int.parse(match.group(1)!), // year
          int.parse(match.group(2)!), // month
          int.parse(match.group(3)!), // day
          int.parse(match.group(4)!), // hour
          int.parse(match.group(5)!), // minute
          int.parse(match.group(6)!), // second
        );
      }
      // Fallback to DateTime.parse for ISO 8601 or other formats
      return DateTime.parse(timestamp);
    } catch (e) {
      throw FormatException('Invalid date format: $timestamp, error: $e');
    }
  }

  Future<String> _listenWithTimeout() async {
    setState(() {
      isListening = true;
      livePreviewText = 'Say a command';
    });

    await _speechService.stop();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    String response = await _speechService.listen(
      listenFor: const Duration(seconds: 15),
      pauseFor: const Duration(seconds: 10),
      minConfidence: 0.4,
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

  Future<void> _promptInputMode() async {
    if (!mounted) {
      print("Skipping input mode prompt: not mounted");
      return;
    }
    print("Starting _promptInputMode, current useVoiceInput=$useVoiceInput");
    setState(() => useVoiceInput = true);

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("You are in the bin screen. Would you like to continue with voice commands or type? Say voice or type.");
    await Future.delayed(const Duration(seconds: 3));

    await _selectInputMode();
  }

  Future<void> _selectInputMode() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && useVoiceInput && mounted) {
      print("Listening for input mode, attempt $attempt");
      bool available = await _speechService.initializeStt();
      if (!available) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Speech recognition not available. Switching to typing mode.");
        setState(() => useVoiceInput = false);
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("You can work manually now.");
        return;
      }

      String response = await _listenWithTimeout();
      if (!mounted) return;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Input mode response: '$normalizedResponse'");

      if (normalizedResponse == 'voice') {
        setState(() => useVoiceInput = true);
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Continuing with voice commands.");
        await toggleListening();
        return;
      } else if (normalizedResponse == 'type') {
        setState(() => useVoiceInput = false);
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("You can work manually now.");
        return;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("I didn't hear you. Please say voice or type.");
          await Future.delayed(const Duration(seconds: 3));
          setState(() => isListening = true);
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("You can work manually now.");
          return;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Please say voice or type.");
          await Future.delayed(const Duration(seconds: 3));
          setState(() => isListening = true);
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("You can work manually now.");
          return;
        }
      }
    }
  }

  Future<void> toggleListening() async {
    if (!mounted || !useVoiceInput) return;

    if (isListening) {
      await _speechService.stop();
      if (mounted) {
        setState(() {
          isListening = false;
          livePreviewText = '';
          lastFinalText = '';
        });
      }
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Stopped listening.");
      return;
    }

    bool available = await _speechService.initializeStt();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Speech recognition not available.')));
      }
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Speech recognition not available.");
      return;
    }

    if (mounted) {
      setState(() {
        isListening = true;
        lastFinalText = '';
        livePreviewText = 'Say a command';
      });
    }

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Say list emails, open email number, go to home, or back to navigate.");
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
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't hear you. Please say list emails, open email number, go to home, or back.");
        await Future.delayed(const Duration(seconds: 3));
        if (retryCount < maxRetries) {
          setState(() => isListening = true);
          continue;
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
          return;
        }
      }

      if (command == lastFinalText) {
        print("Ignoring duplicate command: '$command'");
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Please say a new command.");
        await Future.delayed(const Duration(seconds: 1));
        setState(() => isListening = true);
        continue;
      }

      lastFinalText = command;
      String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Raw command: '$command'");
      print("Normalized command: '$normalizedCommand'");

      if (normalizedCommand == 'list emails') {
        await listEmails();
      } else if (normalizedCommand.startsWith('open email')) {
        String numberPart = normalizedCommand.replaceFirst('open email', '').trim();
        int? index = _parseNumber(numberPart);
        if (index != null && index >= 1 && index <= binEmails.length) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Opening email $index.");
          setState(() => isListening = false);
          _showEmailDetails(binEmails[index - 1]);
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Please say a valid email number.");
          setState(() => isListening = true);
        }
      } else if (normalizedCommand == 'go to home') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Navigating to home screen.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else if (normalizedCommand == 'back') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to home screen.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't understand. Please say list emails, open email number, go to home, or back.");
        await Future.delayed(const Duration(seconds: 3));
        setState(() => isListening = true);
      }
    }
  }

  int? _parseNumber(String input) {
    // Handle digit numbers
    final digitMatch = RegExp(r'\d+').firstMatch(input);
    if (digitMatch != null) {
      return int.parse(digitMatch.group(0)!);
    }

    // Handle word numbers
    final wordMap = {
      'one': 1,
      'two': 2,
      'to': 2, // Handle misrecognition of "two" as "to"
      'three': 3,
      'four': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'nine': 9,
      'ten': 10,
    };
    String normalizedInput = input.toLowerCase().trim();
    return wordMap[normalizedInput];
  }

  Future<void> listEmails() async {
    if (!mounted || !useVoiceInput) return;

    setState(() => isListingEmails = true);
    if (binEmails.isEmpty) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("No emails in your bin.");
      setState(() {
        isListingEmails = false;
        isListening = false;
      });
      await toggleListening();
      return;
    }

    for (int i = 0; i < binEmails.length && mounted && useVoiceInput; i++) {
      print("Processing bin email ${i + 1}");
      var email = binEmails[i];
      String emailText = "Email ${i + 1}, from ${email['sender'] ?? 'Unknown sender'}, to ${email['recipient'] ?? 'Unknown recipient'}";

      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak(emailText);

      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Say continue or stop.");
      await Future.delayed(const Duration(seconds: 3));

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
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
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
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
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
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    String response = await _speechService.listen(
      listenFor: const Duration(seconds: 5),
      pauseFor: const Duration(seconds: 5),
      minConfidence: 0.4,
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

  Future<void> _toggleSpeech(Map<String, dynamic> email) async {
    if (isSpeaking) {
      await _speechService.stop();
      setState(() => isSpeaking = false);
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Stopped reading email.");
        await toggleListening();
      }
    } else {
      setState(() => isSpeaking = true);
      String message = "To: ${email['recipient'] ?? 'Unknown recipient'}. "
          "Subject: ${email['subject'] ?? 'No Subject'}.";
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak(message);
      setState(() => isSpeaking = false);
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Finished reading email.");
        await toggleListening();
      }
    }
  }

  void _showEmailDetails(Map<String, dynamic> email) {
    print("Navigating to BinEmailDetailScreen with email=${email['subject']}, UID=${email['uid'] ?? 'null'}, useVoiceInput=$useVoiceInput");
    _speechService.stop();
    setState(() {
      isListening = false;
      livePreviewText = '';
      useVoiceInput = false; // Ensure voice mode off during navigation
    });
    print("Speech recognition and TTS stopped before navigation");
    // Add slight delay for TTS cleanup
    Future.delayed(Duration(milliseconds: 200), () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => BinEmailDetailScreen(email: email, userEmail: widget.email), // Pass userEmail to BinEmailDetailScreen
        ),
      ).then((result) async {
        print("Returned from BinEmailDetailScreen, result: $result");
        if (result == true) {
          await fetchBinEmails();
        }
        if (mounted) {
          setState(() => useVoiceInput = true);
          await Future.delayed(Duration(milliseconds: 200));
          await _promptInputMode();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to home screen.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        return false;
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color.fromARGB(255, 230, 82, 82),
          title: Row(
            children: [
              const Icon(Icons.delete, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Bin',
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
                  : binEmails.isEmpty
                      ? const Center(child: Text('No emails in bin.'))
                      : ListView.builder(
  itemCount: binEmails.length,
  itemBuilder: (context, index) {
    final email = binEmails[index];
    print("Rendering email $index: subject=${email['subject']}, sender=${email['sender']}, recipient=${email['recipient']}, timestamp=${email['timestamp']}");
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: ListTile(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "From: ${email['sender'] ?? 'Unknown sender'}",
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              email['subject'] ?? 'No Subject',
              style: const TextStyle(
                color: Colors.black54,
                fontSize: 14,
              ),
            ),
          ],
        ),
        trailing: IconButton(
          icon: Icon(
            isSpeaking ? Icons.volume_off : Icons.volume_up,
            color: Colors.blueAccent,
          ),
          onPressed: () => _toggleSpeech(email),
        ),
        onTap: () => _showEmailDetails(email),
      ),
    );
  },
),
            ),
            if (useVoiceInput)
              Padding(
                padding: const EdgeInsets.all(10),
                child: ElevatedButton.icon(
                  onPressed: toggleListening,
                  icon: Icon(isListening ? Icons.stop : Icons.mic, size: 28),
                  label: Text(
                    isListening ? 'Stop Listening' : 'Start Voice Input',
                    style: const TextStyle(fontSize: 18),
                  ),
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