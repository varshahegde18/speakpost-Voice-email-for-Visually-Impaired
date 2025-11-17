import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import 'speech_service.dart';
import 'constants.dart';

class EmailDetailScreen extends StatefulWidget {
  final Map<String, dynamic> email;
  final String userEmail; // Added to receive userEmail from SentEmailsScreen

  const EmailDetailScreen({super.key, required this.email, required this.userEmail});

  @override
  _EmailDetailScreenState createState() => _EmailDetailScreenState();
}

class _EmailDetailScreenState extends State<EmailDetailScreen> {
  final SpeechService _speechService = SpeechService();
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';

  @override
  void initState() {
    super.initState();
    print("EmailDetailScreen initState called: userEmail=${widget.userEmail}");
    Future.delayed(Duration(seconds: 1), () async {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("You are in the email detail screen. Would you like to continue with voice commands or type? Say voice or type.");
      print("Played welcome message for EmailDetailScreen");
      await _selectInputMode();
    });
  }

  Future<void> _toggleSpeech() async {
    if (isSpeaking) {
      await _speechService.stop();
      setState(() {
        isSpeaking = false;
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
        await _promptContinue();
      }
      return;
    }

    String sender = widget.email['recipient'] ?? 'Unknown sender';
    String subject = widget.email['subject'] ?? 'No Subject';
    String body = widget.email['body'] ?? 'No message content available.';
    String timestampRaw = widget.email['timestamp'] ?? "";
    String timestamp;
    try {
      DateTime parsedDate = DateTime.parse(timestampRaw);
      timestamp = DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate);
    } catch (e) {
      timestamp = "Time not available";
    }

    String attachmentText = (widget.email['attachment'] != null && widget.email['attachment'] != 'No Attachment')
        ? ". . . There is an attachment present. Say open attachment to view."
        : "";

    String textToSpeak = "To: $sender. Subject: $subject. Sent on: $timestamp. Message: $body. $attachmentText";

    setState(() {
      isSpeaking = true;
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
      });
      if (useVoiceInput) {
        await _promptContinue();
      }
    }
  }

 Future<void> moveToBin(String? emailId) async {
    if (emailId == null) {
      print('Error: Email ID is null in EmailDetailScreen');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email ID is null, cannot move to bin.')),
      );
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

  try {
    print('Moving email to bin: id=$emailId, email=${widget.userEmail}, type=sent');
    final response = await http.post(
      Uri.parse(MOVE_TO_BIN_ENDPOINT),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'id': emailId,
        'email': widget.userEmail,
        'type': 'sent',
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
        Navigator.pop(context, true);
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
      } else {
        throw Exception(result['error'] ?? 'Failed to move email to bin');
      }
    } else {
      throw Exception('Failed to move email to bin: ${response.statusCode} - ${response.body}');
    }
  } catch (e) {
    print('Error moving email to bin: $e');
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
  }
}

Future<void> deleteEmail(String? emailId) async {
    if (emailId == null) {
      print('Error: Email ID is null in EmailDetailScreen');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email ID is null, cannot delete.')),
      );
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

  try {
    print('Deleting email: id=$emailId, email=${widget.userEmail}, source=sent');
    final response = await http.post(
      Uri.parse(DELETE_EMAIL_ENDPOINT),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'id': emailId,
        'email': widget.userEmail,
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
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Email deleted successfully!')));
        Navigator.pop(context, true);
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Email deleted successfully.");
        }
      } else {
        throw Exception(result['error'] ?? 'Failed to delete email');
      }
    } else {
      throw Exception('Failed to delete email: ${response.statusCode} - ${response.body}');
    }
  } catch (e) {
    print('Error deleting email: $e');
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
  }
}


  Future<void> openAttachment() async {
    if (widget.email['attachment'] != null && widget.email['attachment'] != "No Attachment") {
      String attachmentPath = widget.email['attachment'];
      String filename = attachmentPath.split('/').last;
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No attachment available for this email.')));
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No attachment available for this email.");
      }
    }
  }

  Future<void> forwardEmail() async {
    if (useVoiceInput) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Use voice command: forward')),
        );
      }
      return;
    }
    await _speechService.stop();
    try {
      await Navigator.pushNamed(context, '/compose', arguments: {
        'email': widget.userEmail, // Added userEmail
        'subject': 'Fwd: ${widget.email['subject'] ?? 'No Subject'}',
        'body': widget.email['body'] ?? '',
        'isForward': true,
      });
      if (mounted && useVoiceInput) {
        await _promptContinue();
      }
    } catch (e) {
      print("Navigation error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to open compose: $e')));
      }
      if (mounted && useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Failed to open compose.");
        await _promptContinue();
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
          await _speechService.speak("No response detected. Returning to sent emails.");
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
          await _speechService.speak("No response detected. Returning to sent emails.");
          return false;
        }
      }
    }
    return false;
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
    await _speechService.speak("Do you want to continue with this message?");
    print("Prompting: Do you want to continue with this message?");
    await Future.delayed(const Duration(seconds: 3));

    bool continueSession = await _listenForYesNo();
    print("Continue session response: $continueSession");

    if (!mounted) return;

    if (continueSession) {
      print("User said yes, starting toggleListening");
      await toggleListening();
    } else {
      print("User said no, returning to sent emails");
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Returning to sent emails.");
      Navigator.pop(context, false);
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
    await _speechService.speak("Say read email, open attachment, delete email, move to bin, forward, back, or go to home.");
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
        await _speechService.speak("I didn't hear you. Please say read email, open attachment, delete email, move to bin, forward, back, or go to home.");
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
      print("Normalized command: '$normalizedCommand'");

      if (normalizedCommand == 'read email') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Reading email.");
        await _toggleSpeech();
      } else if (normalizedCommand == 'open attachment') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Opening attachment.");
        await openAttachment();
        await _promptContinue();
      } else if (normalizedCommand == 'delete email') {
  await _speechService.stop();
  await _speechService.initializeTts();
  if (kIsWeb) {
    await Future.delayed(const Duration(milliseconds: 200));
  } else {
    await Future.delayed(const Duration(milliseconds: 1500));
  }
  await _speechService.speak("You said: delete email. Say yes to confirm or no to cancel.");
  bool confirmed = await _listenForYesNo();
  if (confirmed) {
    await deleteEmail(widget.email['_id']?.toString());
  } else {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Delete canceled.");
    await _promptContinue();
  }
} else if (normalizedCommand == 'move to bin') {
  await _speechService.stop();
  await _speechService.initializeTts();
  if (kIsWeb) {
    await Future.delayed(const Duration(milliseconds: 200));
  } else {
    await Future.delayed(const Duration(milliseconds: 1500));
  }
  await _speechService.speak("You said: move to bin. Say yes to confirm or no to cancel.");
  bool confirmed = await _listenForYesNo();
  if (confirmed) {
    await moveToBin(widget.email['_id']?.toString());
  } else {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Move to bin canceled.");
    await _promptContinue();
  }
} else if (normalizedCommand == 'forward') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Opening forward.");
        if (isListening) {
          await _speechService.stop();
          setState(() => isListening = false);
        }
        await Navigator.pushNamed(context, '/compose', arguments: {
          'email': widget.userEmail, // Added userEmail
          'subject': 'Fwd: ${widget.email['subject'] ?? 'No Subject'}',
          'body': widget.email['body'] ?? '',
          'isForward': true,
        });
        if (mounted && useVoiceInput) {
          await _promptContinue();
        }
      } else if (normalizedCommand == 'back' || normalizedCommand == 'go to sent emails') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to sent emails.");
        Navigator.pop(context, false);
      } else if (normalizedCommand == 'go to home') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Navigating to home.");
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't understand. Please say read email, open attachment, delete email, move to bin, forward, back, or go to home.");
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
        await _speechService.speak("Returning to sent emails.");
        Navigator.pop(context, false);
        return false;
      },
      child: Scaffold(
        backgroundColor: Colors.grey[100],
        appBar: AppBar(
          title: const Text(
            'Email Details',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          backgroundColor: const Color.fromARGB(255, 239, 133, 220),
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16.0),
                child: Card(
                  elevation: 5,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.email['subject'] ?? 'No Subject',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(Icons.person, color: Colors.blueAccent),
                            const SizedBox(width: 8),
                            Text(
                              'To: ${widget.email['recipient'] ?? 'No Recipient'}',
                              style: const TextStyle(fontSize: 16, color: Colors.black87),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            const Icon(Icons.access_time, color: Colors.grey),
                            const SizedBox(width: 8),
                            Text(
                              widget.email['timestamp'] != null
                                  ? (DateTime.tryParse(widget.email['timestamp']) != null
                                      ? DateFormat("MMMM d, yyyy 'at' h:mm a").format(DateTime.parse(widget.email['timestamp']))
                                      : 'Unknown Time')
                                  : 'Unknown Time',
                              style: const TextStyle(fontSize: 14, color: Colors.grey),
                            ),
                          ],
                        ),
                        const Divider(height: 25, thickness: 1),
                        Text(
                          widget.email['body'] ?? 'No Content',
                          style: const TextStyle(fontSize: 16, color: Colors.black87),
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            ElevatedButton.icon(
                              onPressed: useVoiceInput
                                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Use voice command: read email')))
                                  : _toggleSpeech,
                              icon: Icon(
                                isSpeaking ? Icons.volume_off : Icons.volume_up,
                                color: Colors.white,
                                size: 28,
                              ),
                              label: Text(
                                isSpeaking ? 'Stop' : 'Read Aloud',
                                style: const TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blueAccent,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(160, 55),
                              ),
                            ),
                            if (widget.email['attachment'] != null && widget.email['attachment'] != "No Attachment")
                              ElevatedButton.icon(
                                onPressed: useVoiceInput
                                    ? () => ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Use voice command: open attachment')))
                                    : openAttachment,
                                icon: const Icon(Icons.attach_file, color: Colors.white, size: 28),
                                label: const Text(
                                  'View Attachment',
                                  style: TextStyle(color: Colors.white, fontSize: 18),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.deepPurple,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                  minimumSize: const Size(190, 55),
                                ),
                              ),
                            ElevatedButton.icon(
  onPressed: useVoiceInput
      ? () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Use voice command: delete email')))
      : () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: const Text('Delete Email'),
              content: const Text('Are you sure you want to delete this email?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel', style: TextStyle(color: Colors.blue)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Delete', style: TextStyle(color: Colors.red)),
                ),
              ],
            ),
          );
          if (confirmed == true) {
            await deleteEmail(widget.email['_id']?.toString());
          }
        },
  icon: const Icon(Icons.delete, color: Colors.white, size: 28),
  label: const Text(
    'Delete Email',
    style: TextStyle(color: Colors.white, fontSize: 18),
  ),
  style: ElevatedButton.styleFrom(
    backgroundColor: Colors.redAccent,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    minimumSize: const Size(180, 55),
  ),
),
ElevatedButton.icon(
  onPressed: useVoiceInput
      ? () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Use voice command: move to bin')))
      : () async {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              title: const Text('Move to Bin'),
              content: const Text('Are you sure you want to move this email to bin?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel', style: TextStyle(color: Colors.blue)),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Move', style: TextStyle(color: Colors.orange)),
                ),
              ],
            ),
          );
          if (confirmed == true) {
            await moveToBin(widget.email['_id']?.toString());
          }
        },
  icon: const Icon(Icons.archive, color: Colors.white, size: 28),
  label: const Text(
    'Move to Bin',
    style: TextStyle(color: Colors.white, fontSize: 18),
  ),
  style: ElevatedButton.styleFrom(
    backgroundColor: Colors.orange,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    minimumSize: const Size(180, 55),
  ),
),
                            ElevatedButton.icon(
                              onPressed: forwardEmail,
                              icon: const Icon(Icons.forward, color: Colors.white, size: 28),
                              label: const Text(
                                'Forward Email',
                                style: TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(180, 55),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (useVoiceInput)
              Padding(
                padding: const EdgeInsets.all(10),
                child: ElevatedButton.icon(
                  onPressed: toggleListening,
                  icon: Icon(isListening ? Icons.stop : Icons.mic, size: 28),
                  label: Text(isListening ? 'Stop Listening' : 'Start Voice Input', style: const TextStyle(fontSize: 18)),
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

  @override
  void dispose() {
    print("Disposing EmailDetailScreen");
    _speechService.stop();
    super.dispose();
  }
}