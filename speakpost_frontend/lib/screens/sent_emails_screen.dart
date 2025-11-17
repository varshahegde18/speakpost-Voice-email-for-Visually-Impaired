import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import 'speech_service.dart';
import 'email_detail_screen.dart';
import 'constants.dart';

class SentEmailsScreen extends StatefulWidget {
  final String email;
  const SentEmailsScreen({super.key, required this.email});

  @override
  _SentEmailsScreenState createState() => _SentEmailsScreenState();
}

class _SentEmailsScreenState extends State<SentEmailsScreen> {
  final SpeechService _speechService = SpeechService();
  String? speakingEmailId;
  bool isSpeaking = false;
  String? hoveredBin;
  String? hoveredDelete;
  List<dynamic> sentEmails = [];
  bool isLoading = true;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';
  double lastSoundLevel = 0.0;

  @override
  void initState() {
    super.initState();
    print("SentEmailsScreen initState called: email=${widget.email}");
    fetchSentEmails();
    Future.delayed(Duration(seconds: 1), () async {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("You are in the sent emails screen. Would you like to continue with voice commands or type? Say voice or type.");
      print("Played welcome message for SentEmailsScreen");
      await _selectInputMode();
    });
  }

  Future<void> fetchSentEmails() async {
    final url = Uri.parse('$FETCH_SENT_ENDPOINT?email=${Uri.encodeComponent(widget.email)}');
    try {
      final response = await http.get(url);
      print('Fetch sent emails response: ${response.statusCode} - ${response.body}');
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          if (!mounted) return;
          setState(() {
            sentEmails = result['emails'] ?? [];
            isLoading = false;
          });
          // Debug: Log each email object
          print('Fetched ${sentEmails.length} sent emails:');
          for (var i = 0; i < sentEmails.length; i++) {
            final email = sentEmails[i];
            print('Email $i: $email');
            print('Email $i ID: ${email['id']}');
            if (email['id'] == null) {
              print('Warning: Email $i has null ID. Subject: ${email['subject']}');
            }
          }
        } else {
          throw Exception(result['error'] ?? 'Failed to fetch emails');
        }
      } else {
        throw Exception('Failed to load emails: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('Error fetching sent emails: $e');
      if (!mounted) return;
      setState(() => isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error fetching emails: $e')));
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Failed to load emails. Please try again.");
      }
    }
  }

Future<void> moveToBin(String? emailId, String type) async {
  if (emailId == null) {
    print('Error: Email ID is null');
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot move email: Invalid ID')));
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Cannot move email to bin.");
    }
    return;
  }

  const maxRetries = 3;
  for (int attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      print('Attempt $attempt: Moving email to bin: id=$emailId, email=${widget.email}, type=$type');
      final response = await http.post(
        Uri.parse(MOVE_TO_BIN_ENDPOINT),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'id': emailId,
          'email': widget.email,
          'type': type,
        }),
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw Exception('Request timed out'),
      );

      print('Move to bin response: ${response.statusCode} - ${response.body}');
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email moved to bin!')));
          await fetchSentEmails();
          if (useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("Email moved to bin.");
          }
          return;
        } else {
          throw Exception(result['error'] ?? 'Failed to move email to bin');
        }
      } else {
        throw Exception('Failed to move email to bin: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('Attempt $attempt: Error moving email to bin: $e');
      if (e is http.ClientException) {
        print('ClientException details: message=${e.message}, uri=${e.uri}');
      }
      if (attempt == maxRetries) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to move email to bin: $e')));
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Failed to move email to bin.");
        }
      } else {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
}

Future<void> deleteEmail(String? emailId, int index) async {
  if (emailId == null) {
    print('Error: Email ID is null');
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cannot delete email: Invalid ID')));
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Cannot delete email.");
    }
    return;
  }

  const maxRetries = 3;
  for (int attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      print('Attempt $attempt: Deleting email: id=$emailId, email=${widget.email}, source=sent');
      final response = await http.post(
        Uri.parse(DELETE_EMAIL_ENDPOINT),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'id': emailId,
          'email': widget.email,
          'source': 'sent',
        }),
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () => throw Exception('Request timed out'),
      );
      print('Delete response: ${response.statusCode} - ${response.body}');
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          if (!mounted) return;
          setState(() => sentEmails.removeAt(index));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email deleted permanently!')));
          if (useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("Email deleted permanently.");
          }
          return;
        } else {
          throw Exception(result['error'] ?? 'Failed to delete email');
        }
      } else {
        throw Exception('Failed to delete email: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('Attempt $attempt: Error deleting email: $e');
      if (e is http.ClientException) {
        print('ClientException details: message=${e.message}, uri=${e.uri}');
      }
      if (attempt == maxRetries) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to delete email: $e')));
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Failed to delete email.");
        }
      } else {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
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
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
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

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Yes/No response: '$normalizedResponse'");

      if (normalizedResponse.contains('yes') || normalizedResponse.contains('yeah') || normalizedResponse.contains('sure')) {
        return true;
      } else if (normalizedResponse.contains('no')) {
        return false;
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
          await _speechService.speak("I didn't hear you. Please say yes or no again.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("No response detected. Navigating to home.");
          return false;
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
          await _speechService.speak("Please say yes or no.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("No response detected. Navigating to home.");
          return false;
        }
      }
    }
    return false;
  }

  Future<void> openAttachment(BuildContext context, String attachment) async {
    if (attachment.isNotEmpty) {
      String filename = attachment.split('/').last;
      String attachmentUrl = 'http://127.0.0.1:5000/attachment/$filename?t=${DateTime.now().millisecondsSinceEpoch}';

      if (filename.endsWith('.jpg') || filename.endsWith('.jpeg') || filename.endsWith('.png')) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: const Text('Attachment'),
              content: Image.network(attachmentUrl, fit: BoxFit.cover),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Image attachment opened.");
        }
      } else {
        bool launched = await launchUrl(Uri.parse(attachmentUrl), mode: LaunchMode.externalApplication);
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Error opening attachment')));
          if (useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("Error opening attachment.");
          }
        } else if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Attachment opened externally.");
        }
      }
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No valid attachment found')));
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No valid attachment found.");
      }
    }
  }

  Future<void> _toggleSpeech(Map<String, dynamic> email) async {
    if (isSpeaking && speakingEmailId == email['id']) {
      await _speechService.stop();
      setState(() {
        isSpeaking = false;
        speakingEmailId = null;
      });
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Stopped speaking email.");
      }
      return;
    }

    String sender = email['sender']?.isNotEmpty == true ? email['sender'] : (email['recipient'] ?? 'Unknown sender');
    String subject = email['subject'] ?? 'No Subject';
    String body = email['body'] ?? 'No message content available.';
    String timestampRaw = email['timestamp'] ?? "";
    String timestamp;
    try {
      DateTime parsedDate = DateTime.parse(timestampRaw);
      timestamp = DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate);
    } catch (e) {
      timestamp = "Unknown Time";
    }

    String attachmentText = (email['attachment'] != null && email['attachment'] != 'No Attachment')
        ? ". . . There is an attachment present. Say open attachment to view."
        : "";

    String textToSpeak = "To: $sender. Subject: $subject. Message: $body. Sent on $timestamp. $attachmentText";

    setState(() {
      isSpeaking = true;
      speakingEmailId = email['id'];
    });

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak(textToSpeak);

    if (mounted) {
      setState(() {
        isSpeaking = false;
        speakingEmailId = null;
      });
    }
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
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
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
        print("Selected voice input mode");
        await _promptContinue();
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
        await _speechService.speak("You can now interact manually.");
        print("Selected typing mode");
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
          await _speechService.speak("I didn't hear you. Please say voice or type clearly.");
          print("No valid response detected, retrying");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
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
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Please say voice or type clearly.");
          print("No valid response detected, retrying");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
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
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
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

  Future<void> _promptContinue() async {
    if (!mounted || !useVoiceInput) return;

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Do you want to continue?");
    print("Prompting: Do you want to continue?");
    await Future.delayed(const Duration(seconds: 3));

    bool continueSession = await _listenForYesNo();
    print("Continue session response: $continueSession");

    if (!mounted) return;

    if (continueSession) {
      print("User said yes, starting toggleListening");
      await toggleListening();
    } else {
      print("User said no, navigating to home");
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Navigating to home.");
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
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
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Speech recognition not available. Please check microphone permissions.");
      await _promptContinue();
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
    await _speechService.speak("Say list emails, open email one, speak email one, move email one to bin, delete email one, open attachment one, go to home, compose email, or back.");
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
        await _speechService.speak("I didn't hear you. Please say list emails, open email one, speak email one, move email one to bin, delete email one, open attachment one, go to home, compose email, or back.");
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
          await _promptContinue();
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
      normalizedCommand = normalizedCommand
          .replaceAll('email one', 'email 1')
          .replaceAll('email two', 'email 2')
          .replaceAll('email to', 'email 2')
          .replaceAll('email too', 'email 2')
          .replaceAll('email three', 'email 3')
          .replaceAll('email four', 'email 4')
          .replaceAll('email for', 'email 4')
          .replaceAll('to win', 'to bin')
          .replaceAll('to bin', 'to bin')
          .replaceAll('pick email', 'open email')
          .replaceAll('select email', 'open email');
      print("Normalized command: '$normalizedCommand'");

      RegExp numberRegex = RegExp(r'\d+');
      var match = numberRegex.firstMatch(normalizedCommand);
      int? index = match != null ? int.parse(match.group(0)!) - 1 : null;

      if (normalizedCommand == 'list emails') {
        if (sentEmails.isEmpty) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("No sent emails found.");
        } else {
          String emailSummary = sentEmails.asMap().entries.map((e) => "Email ${e.key + 1}: To ${e.value['recipient'] ?? 'Unknown'}, subject: ${e.value['subject'] ?? 'No Subject'}").join('. ');
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak(emailSummary);
        }
        await _promptContinue();
      } else if (normalizedCommand.startsWith('open email') && index != null) {
        if (index >= 0 && index < sentEmails.length) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Opening email ${index + 1}.");
          final result = await Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => EmailDetailScreen(email: sentEmails[index], userEmail: widget.email)),
          );
          if (result == true) {
            await fetchSentEmails();
          }
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Invalid email number. Please say open email one, two, or another valid number.");
        }
        await _promptContinue();
      } else if (normalizedCommand.startsWith('speak email') && index != null) {
        if (index >= 0 && index < sentEmails.length) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Speaking email ${index + 1}.");
          await _toggleSpeech(sentEmails[index]);
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Finished speaking email.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Invalid email number. Please say speak email one, two, or another valid number.");
        }
        await _promptContinue();
      } else if (normalizedCommand.startsWith('move email') && normalizedCommand.contains('to bin') && index != null) {
  if (index >= 0 && index < sentEmails.length) {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("You said: move email ${index + 1} to bin. Say yes to confirm or no to cancel.");
    bool confirmed = await _listenForYesNo();
    if (confirmed) {
      await moveToBin(sentEmails[index]['_id']?.toString(), 'sent');
    } else {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Move to bin canceled.");
    }
  } else {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Invalid email number or command. Did you mean move email one to bin?");
  }
  await _promptContinue();
} else if (normalizedCommand.startsWith('delete email') && index != null) {
  if (index >= 0 && index < sentEmails.length) {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("You said: delete email ${index + 1}. Say yes to confirm or no to cancel.");
    bool confirmed = await _listenForYesNo();
    if (confirmed) {
      await deleteEmail(sentEmails[index]['_id']?.toString(), index);
    } else {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Delete canceled.");
    }
  } else {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Invalid email number. Please say delete email one, two, or another valid number.");
  }
  await _promptContinue();
} else if (normalizedCommand.startsWith('open attachment') && index != null) {
        if (index >= 0 && index < sentEmails.length) {
          if (sentEmails[index]['attachment'] != null && sentEmails[index]['attachment'] != 'No Attachment') {
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("Opening attachment for email ${index + 1}.");
            await openAttachment(context, sentEmails[index]['attachment']);
          } else {
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("No attachment found for email ${index + 1}.");
          }
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Invalid email number. Please say open attachment one, two, or another valid number.");
        }
        await _promptContinue();
      } else if (normalizedCommand == 'go to home' || normalizedCommand == 'back' || normalizedCommand == 'go to') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Navigating to home.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else if (normalizedCommand == 'compose email') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Opening compose email.");
        Navigator.pushNamed(context, '/compose', arguments: {'email': widget.email});
        await _promptContinue();
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't understand. Please say list emails, open email one, speak email one, move email one to bin, delete email one, open attachment one, go to home, compose email, or back.");
        await Future.delayed(const Duration(seconds: 3));
        setState(() => isListening = true);
      }
    }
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
        await _speechService.speak("Navigating to home.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
        return false;
      },
      child: Scaffold(
        backgroundColor: Colors.grey[100],
        appBar: AppBar(
          title: Row(
            children: [
              Icon(Icons.email, size: 22, color: Colors.white),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'Sent Emails',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          backgroundColor: const Color.fromARGB(255, 239, 133, 220),
        ),
        body: isLoading
            ? const Center(child: CircularProgressIndicator())
            : sentEmails.isEmpty
                ? const Center(
                    child: Text(
                      'No emails found.',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.grey),
                    ),
                  )
                : Column(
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
                        child: ListView.builder(
                          padding: const EdgeInsets.all(10),
                          itemCount: sentEmails.length,
                          itemBuilder: (context, index) {
                            final email = sentEmails[index];
                            return Card(
                              elevation: 4,
                              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15),
                                title: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        email['subject'] ?? 'No Subject',
                                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "To: ${email['recipient']?.isNotEmpty == true ? email['recipient'] : email['sender'] ?? 'Unknown sender'}",
                                      style: const TextStyle(fontSize: 16, color: Colors.black54),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (email['attachment'] != null && email['attachment'] != 'No Attachment')
                                      TextButton(
                                        onPressed: useVoiceInput
                                            ? () => ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(content: Text('Use voice command: open attachment [number]')))
                                            : () => openAttachment(context, email['attachment']),
                                        child: Text(
                                          '📎 Open Attachment: ${email['attachment'].split('/').last}',
                                          style: const TextStyle(fontSize: 14, color: Colors.blue),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                                trailing: IntrinsicWidth(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      IconButton(
                                        icon: Icon(
                                          speakingEmailId == email['id'] ? Icons.volume_off : Icons.volume_up,
                                          color: Colors.blueAccent,
                                        ),
                                        onPressed: useVoiceInput
                                            ? () => ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(content: Text('Use voice command: speak email [number]')))
                                            : () => _toggleSpeech(email),
                                      ),
                                      MouseRegion(
                                        onEnter: (_) => setState(() => hoveredBin = email['id']),
                                        onExit: (_) => setState(() => hoveredBin = null),
                                        child: IconButton(
                                          icon: Icon(
                                            Icons.archive,
                                            color: hoveredBin == email['id'] ? Colors.deepOrange : Colors.orange,
                                          ),
                                          onPressed: useVoiceInput
                                              ? () => ScaffoldMessenger.of(context).showSnackBar(
                                                    const SnackBar(content: Text('Use voice command: move email [number] to bin')))
                                              : () {
                                                  if (email['id'] == null) {
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      const SnackBar(content: Text('Cannot move email: Missing ID')),
                                                    );
                                                    return;
                                                  }
                                                  moveToBin(email['id']?.toString(), 'sent');
                                                },
                                          tooltip: 'Move to Bin',
                                        ),
                                      ),
                                      MouseRegion(
                                        onEnter: (_) => setState(() => hoveredDelete = email['id']),
                                        onExit: (_) => setState(() => hoveredDelete = null),
                                        child: IconButton(
                                          icon: Icon(
                                            Icons.delete,
                                            color: hoveredDelete == email['id'] ? Colors.redAccent : Colors.red,
                                          ),
                                          onPressed: useVoiceInput
                                              ? () => ScaffoldMessenger.of(context).showSnackBar(
                                                    const SnackBar(content: Text('Use voice command: delete email [number]')))
                                              : () {
                                                  if (email['id'] == null) {
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      const SnackBar(content: Text('Cannot delete email: Missing ID')),
                                                    );
                                                    return;
                                                  }
                                                  confirmDelete(context, email['id']?.toString(), index);
                                                },
                                          tooltip: 'Delete Permanently',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                onTap: useVoiceInput
                                    ? () => ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Use voice command: open email [number]')))
                                    : () async {
                                        if (email['id'] == null) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Cannot open email: Missing ID')),
                                          );
                                          return;
                                        }
                                        final result = await Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (context) => EmailDetailScreen(email: email, userEmail: widget.email)),
                                        );
                                        if (result == true) {
                                          fetchSentEmails();
                                        }
                                      },
                              ),
                            );
                          },
                        ),
                      ),        Padding(
                        padding: const EdgeInsets.all(10),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            ElevatedButton.icon(
                              onPressed: useVoiceInput ? toggleListening : null,
                              icon: Icon(isListening ? Icons.stop : Icons.mic, size: 28),
                              label: Text(isListening ? 'Stop Listening' : 'Start Voice Input', style: const TextStyle(fontSize: 18)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: useVoiceInput ? Colors.blue[300] : Colors.grey[400],
                                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: !useVoiceInput
                                  ? () async {
                                      setState(() {
                                        useVoiceInput = true;
                                        lastFinalText = '';
                                        livePreviewText = '';
                                      });
                                      await _speechService.stop();
                                      await _speechService.initializeTts();
                                      if (kIsWeb) {
                                        await Future.delayed(const Duration(milliseconds: 200));
                                      } else {
                                        await Future.delayed(const Duration(milliseconds: 1500));
                                      }
                                      await _speechService.speak("Switched to voice input mode.");
                                      await _promptContinue();
                                    }
                                  : null,
                              icon: const Icon(Icons.mic, size: 28),
                              label: const Text('Switch to Voice Input', style: TextStyle(fontSize: 18)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: !useVoiceInput ? Colors.blue[300] : Colors.grey[400],
                                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }

  void confirmDelete(BuildContext context, String? emailId, int index) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete Email'),
      content: const Text('Are you sure you want to delete this email permanently? This action cannot be undone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            deleteEmail(emailId, index);
          },
          child: const Text('Delete Permanently', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

  @override
  void dispose() {
    print("Disposing SentEmailsScreen");
    _speechService.stop();
    super.dispose();
  }
}