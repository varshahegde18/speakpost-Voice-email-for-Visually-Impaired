import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'constants.dart';
import 'speech_service.dart';

class InboxDetailScreen extends StatefulWidget {
  final Map<String, dynamic> email;
  final bool useVoiceInput;
  final String userEmail;

  const InboxDetailScreen({
    super.key,
    required this.email,
    required this.useVoiceInput,
    required this.userEmail,
  });

  @override
  _InboxDetailScreenState createState() => _InboxDetailScreenState();
}

class _InboxDetailScreenState extends State<InboxDetailScreen> {
  final SpeechService _speechService = SpeechService();
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';
  bool _isPromptingContinue = false;

  @override
  void initState() {
    super.initState();
    useVoiceInput = widget.useVoiceInput;
    print("InboxDetailScreen initialized with email: ${widget.email}");
    print("Email fields - id: ${widget.email['_id'] ?? 'null'}, subject: ${widget.email['subject'] ?? 'null'}");
    Future.delayed(Duration(seconds: 1), () async {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Do you want to continue with this message? Say yes or no.");
      await Future.delayed(const Duration(seconds: 3));
      print("Prompting: Do you want to continue with this message?");
      bool continueSession = await _listenForYesNo();
      print("Continue session response: $continueSession");
      if (continueSession && mounted) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Would you like to continue with voice commands or type? Say voice or type.");
        await Future.delayed(const Duration(seconds: 3));
        await _selectInputMode();
        if (useVoiceInput) {
          await toggleListening();
        }
      } else {
        print("User declined to continue, returning to inbox");
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to inbox.");
        Navigator.pop(context, false);
      }
    });
  }

  @override
  void dispose() {
    print("Disposing InboxDetailScreen");
    _speechService.stop();
    super.dispose();
  }

  String filterEmailBody(String body) {
  if (body.isEmpty) return 'No content available.';
  // Remove HTML tags and normalize whitespace
  String cleanedBody = body.replaceAll(RegExp(r'<[^>]+>'), '').trim();
  cleanedBody = cleanedBody.replaceAll(RegExp(r'\s+'), ' ');
  // Limit to 2000 characters
  if (cleanedBody.length > 2000) {
    cleanedBody = '${cleanedBody.substring(0, 2000)}...';
  }
  return cleanedBody.isEmpty ? 'No content available.' : cleanedBody;
}

  Future<void> _selectInputMode() async {
    int attempt = 1;
    const maxAttempts = 3;
    while (attempt <= maxAttempts && useVoiceInput && mounted) {
      print("Listening for input mode, attempt $attempt");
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
        await _speechService.speak("Switched to typing mode.");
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
          return;
        }
      }
    }
  }

 Future<void> _toggleSpeech() async {
  if (isSpeaking) {
    await _speechService.stop();
    setState(() => isSpeaking = false);
    if (useVoiceInput && !_isPromptingContinue) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Stopped reading email.");
      await _promptContinue();
    }
    return;
  }
  setState(() => isSpeaking = true);
  String sender = widget.email['sender'] ?? 'Unknown sender';
  String subject = widget.email['subject'] ?? 'No Subject';
  String rawBody = widget.email['body'] ?? 'No message content available.';
  String filteredBody = widget.email['filtered_body'] ?? filterEmailBody(rawBody);
  String timestampRaw = widget.email['timestamp'] ?? "";
  String timestamp;
  try {
    if (timestampRaw.isNotEmpty) {
      DateTime? parsedDate;
      try {
        parsedDate = DateTime.parse(timestampRaw);
      } catch (e) {
        try {
          parsedDate = DateFormat("EEE, dd MMM yyyy HH:mm:ss Z").parse(timestampRaw);
        } catch (e) {
          print("Timestamp parsing failed for: '$timestampRaw', error: $e");
          timestamp = "Time not available";
          parsedDate = null;
        }
      }
      if (parsedDate != null) {
        timestamp = DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate.toLocal());
      } else {
        timestamp = "Time not available";
      }
    } else {
      print("Timestamp is null or empty");
      timestamp = "Time not available";
    }
  } catch (e) {
    print("Unexpected timestamp error: $e");
    timestamp = "Time not available";
  }
  print("Reading email - Sender: $sender, Subject: $subject, Timestamp: $timestamp, FilteredBody: $filteredBody");
  // Split into sentences
  List<String> sentences = filteredBody.split(RegExp(r'(?<=[.!?])\s+')).where((s) => s.trim().isNotEmpty).toList();
  if (sentences.isEmpty) {
    sentences = [filteredBody];
  }
  // Group into chunks of 2 sentences
  List<String> chunks = [];
  for (int i = 0; i < sentences.length; i += 2) {
    int end = (i + 2 < sentences.length) ? i + 2 : sentences.length;
    String chunk = sentences.sublist(i, end).join(' ');
    chunks.add(chunk.trim());
  }
  String headerText = "From: $sender. Subject: $subject. Sent on: $timestamp. Message: ";
  String attachmentText = (widget.email['attachments']?.isNotEmpty ?? false)
      ? ". There are attachments present. Say open attachment to view."
      : "";
  await _speechService.stop();
  await _speechService.initializeTts();
  if (kIsWeb) {
    await Future.delayed(const Duration(milliseconds: 200));
  } else {
    await Future.delayed(const Duration(milliseconds: 1500));
  }
  await _speechService.speak(headerText);
  await Future.delayed(Duration(milliseconds: 500));
  final RegExp linkRegex = RegExp(r'(https?://[^\s]+)');
  for (int i = 0; i < chunks.length && isSpeaking && mounted; i++) {
    String chunk = chunks[i];
    List<String> links = [];
    // Extract links
    String processedChunk = chunk;
    for (Match match in linkRegex.allMatches(chunk)) {
      String link = match.group(0)!;
      links.add(link);
      processedChunk = processedChunk.replaceFirst(link, '[LINK]');
    }
    // Read chunk with links replaced
    String readableChunk = processedChunk.replaceAll('[LINK]', 'a link');
    if (readableChunk.trim().isNotEmpty) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak(readableChunk);
      await Future.delayed(Duration(milliseconds: 500));
    }
    // Handle links
    for (String link in links) {
      if (!isSpeaking || !mounted) break;
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("There is a link. Do you want to open it?");
      await Future.delayed(const Duration(seconds: 3));
      bool openLink = await _listenForYesNo();
      if (openLink) {
        bool launched = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Error opening link')));
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Error opening link.");
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Link opened.");
        }
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Skipping link.");
      }
      await Future.delayed(Duration(milliseconds: 500));
    }
    // Prompt to continue reading
    if (i < chunks.length - 1 && isSpeaking && mounted) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Do you want to continue reading?");
      await Future.delayed(const Duration(seconds: 3));
      print("Prompting: Do you want to continue reading?");
      bool continueReading = await _listenForContinueReading();
      print("Continue reading result: $continueReading");
      if (!continueReading) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Stopping email reading.");
        break;
      }
    }
  }
  if (attachmentText.isNotEmpty && isSpeaking && mounted) {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak(attachmentText);
  }
  if (mounted) {
    setState(() => isSpeaking = false);
  }
  if (useVoiceInput && mounted) {
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Finished reading email.");
    await _promptContinue();
  }
}

Future<bool> _listenForContinueReading() async {
  if (!mounted) return false;
  setState(() {
    isListening = true;
    livePreviewText = 'Listening for yes or no...';
  });

  await _speechService.stop();
  await _speechService.initializeStt();
  await Future.delayed(Duration(milliseconds: kIsWeb ? 200 : 2000)); // Increased delay for STT
  String response = await _speechService.listen(
    listenFor: const Duration(seconds: 10),
    pauseFor: const Duration(seconds: 5),
    minConfidence: 0.6,
  );

  if (mounted) {
    setState(() {
      isListening = false;
      livePreviewText = '';
    });
  }
  print("Continue reading response raw: '$response'");
  String normalized = response.toLowerCase().trim();
  bool continueReading = normalized.contains('yes') || 
                       normalized.contains('continue') || 
                       normalized.contains('yeah') || 
                       normalized.contains('yep');
  print("Continue reading normalized: '$normalized', result: $continueReading");
  return continueReading;
}
  Future<void> replyEmail() async {
    print("replyEmail called, useVoiceInput: $useVoiceInput");
    await _speechService.stop();
    try {
      print("Navigating to /compose for reply with arguments: "
          "recipient=${widget.email['sender']}, "
          "subject=Re: ${widget.email['subject']}, "
          "body=''");
      await Navigator.pushNamed(context, '/compose', arguments: {
        'recipient': widget.email['sender'] ?? '',
        'subject': 'Re: ${widget.email['subject'] ?? 'No Subject'}',
        'body': '',
        'isReply': true,
      });
      print("Returned from ComposeEmailScreen");
      if (mounted && useVoiceInput && !_isPromptingContinue) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Do you want to continue with this message?");
        await _promptContinue();
      }
    } catch (e, stackTrace) {
      print("Navigation error in replyEmail: $e\n$stackTrace");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to open compose: $e')));
      }
      if (mounted && useVoiceInput && !_isPromptingContinue) {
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

  Future<void> forwardEmail() async {
    print("forwardEmail called, useVoiceInput: $useVoiceInput");
    await _speechService.stop();
    try {
      print("Navigating to /compose for forward with arguments: "
          "subject=Fwd: ${widget.email['subject']}, "
          "body=${widget.email['body']}");
      await Navigator.pushNamed(context, '/compose', arguments: {
        'recipient': '',
        'subject': 'Fwd: ${widget.email['subject'] ?? 'No Subject'}',
        'body': '\n\nForwarded message:\n${widget.email['body'] ?? ''}',
        'isForward': true,
      });
      print("Returned from ComposeEmailScreen");
      if (mounted && useVoiceInput && !_isPromptingContinue) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Do you want to continue with this message?");
        await _promptContinue();
      }
    } catch (e, stackTrace) {
      print("Navigation error in forwardEmail: $e\n$stackTrace");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to open compose: $e')));
      }
      if (mounted && useVoiceInput && !_isPromptingContinue) {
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

  Future<void> deleteEmail(String? emailId) async {
  if (emailId == null || emailId.isEmpty) {
    print("Error: Email ID is null or empty");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot delete email. Invalid email ID.')),
      );
    }
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Cannot delete email. Invalid email ID.");
      if (!_isPromptingContinue) {
        await _promptContinue();
      }
    }
    return;
  }

  print("Attempting to delete email with ID: $emailId for user: ${widget.userEmail}, type: ${widget.email['type']}");

  const maxRetries = 3;
  for (int attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      print("Attempt $attempt: Deleting email with id=$emailId, email=${widget.userEmail}, source=inbox");
      final response = await http.post(
        Uri.parse('$BASE_URL/delete_email'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'id': emailId,
          'email': widget.userEmail.toLowerCase().trim(),
          'source': 'inbox',
        }),
      ).timeout(const Duration(seconds: 10), onTimeout: () => throw Exception('Request timed out'));

      print("Delete email response: status=${response.statusCode}, body=${response.body}");

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          print("Email deleted successfully: $emailId");
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Email deleted successfully!')),
            );
          }
          if (useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
            await _speechService.speak("Email deleted successfully!");
          }
          Navigator.pop(context, true);
          return;
        } else {
          throw Exception(result['error'] ?? 'Failed to delete email');
        }
      } else {
        throw Exception('Failed to delete email: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print("Attempt $attempt: Error deleting email: $e");
      if (attempt == maxRetries) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to delete email: $e')),
          );
        }
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Failed to delete email. Please try again.");
          if (!_isPromptingContinue) {
            await _promptContinue();
          }
        }
      } else {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
}

Future<void> moveToBin({bool isVoiceCommand = false}) async {
  final String? idToMove = widget.email['_id']?.toString();
  if (idToMove == null || idToMove.isEmpty) {
    print("Error: _id is missing for email: ${jsonEncode(widget.email)}");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot move email to bin. Missing email ID.')),
      );
    }
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
      await _speechService.speak("Cannot move email to bin. Missing email ID.");
      if (!_isPromptingContinue) {
        await _promptContinue();
      }
    }
    return;
  }

  print("Attempting to move email to bin with _id: $idToMove, user: ${widget.userEmail}, type: ${widget.email['type']}, isVoiceCommand: $isVoiceCommand");

  bool confirmed = true;
  if (isVoiceCommand && useVoiceInput) {
    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(const Duration(milliseconds: 1500));
    await _speechService.speak("You said move to bin. Say yes to confirm or no to cancel.");
    setState(() => isListening = true);
    confirmed = await _listenForYesNo();
    setState(() => isListening = false);
    if (!confirmed) {
      await _speechService.stop();
      await _speechService.initializeTts();
      await Future.delayed(const Duration(milliseconds: 1500));
      await _speechService.speak("Move to bin canceled.");
      if (useVoiceInput && !_isPromptingContinue) {
        await _promptContinue();
      }
      return;
    }
  }

  const maxRetries = 3;
  for (int attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      print("Attempt $attempt: Moving email to bin: id=$idToMove, email=${widget.userEmail}, type=${widget.email['type']}");
      final response = await http.post(
        Uri.parse('$BASE_URL/move_to_bin'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'id': idToMove,
          'email': widget.userEmail.toLowerCase().trim(),
          'type': widget.email['type'] ?? 'inbox',
        }),
      ).timeout(const Duration(seconds: 10), onTimeout: () => throw Exception('Request timed out'));

      print("Move to bin response: status=${response.statusCode}, body=${response.body}");

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Email moved to bin successfully!')),
            );
          }
          if (useVoiceInput) {
            await _speechService.stop();
            await _speechService.initializeTts();
            await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
            await _speechService.speak("Email moved to bin successfully!");
          }
          Navigator.pop(context, true);
          return;
        } else {
          throw Exception(result['error'] ?? 'Failed to move email to bin');
        }
      } else {
        throw Exception('Failed to move email to bin: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print("Attempt $attempt: Move to bin failed: $e");
      if (attempt == maxRetries) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to move email to bin: $e')),
          );
        }
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          await Future.delayed(const Duration(milliseconds: kIsWeb ? 200 : 1500));
          await _speechService.speak("Failed to move email to bin. Please try again.");
          if (!_isPromptingContinue) {
            await _promptContinue();
          }
        }
      } else {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
}


  Future<void> openAttachment() async {
    List<dynamic> attachments = widget.email['attachments'] ?? [];
    if (attachments.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No attachments available for this email.')));
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No attachments available for this email.");
      }
      return;
    }
    var att = attachments[0];
    String attachmentUrl = att['url'].startsWith('http')
        ? att['url']
        : BASE_URL + att['url'];
    if (att['type'] == 'image') {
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
      if (useVoiceInput && !_isPromptingContinue) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Image attachment opened.");
        await _promptContinue();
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
      } else if (useVoiceInput && !_isPromptingContinue) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Attachment opened externally.");
        await _promptContinue();
      }
    }
  }

  Future<bool> _listenForYesNo() async {
  int attempt = 1;
  const maxAttempts = 3;
  while (attempt <= maxAttempts && mounted && useVoiceInput) {
    print("Listening for yes/no, attempt $attempt");
    bool available = await _speechService.initializeStt();
    if (!available) {
      print("Speech recognition not available");
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Speech recognition failed. Skipping action.");
      return false;
    }
    setState(() {
      isListening = true;
      livePreviewText = 'Listening for yes or no...';
    });
    // Add delay to ensure prompt is fully spoken
    await Future.delayed(const Duration(seconds: 3));
    String response = await _speechService.listen(
      listenFor: const Duration(seconds: 10), // Increased listening time
      pauseFor: const Duration(seconds: 5),
      minConfidence: 0.3,
    );
    print("Raw response from SpeechService: '$response'");
    if (!mounted) return false;
    setState(() {
      isListening = false;
      livePreviewText = '';
    });
    String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    print("Normalized yes/no response: '$normalizedResponse'");
    if (normalizedResponse.contains('yes') || normalizedResponse.contains('yeah') || normalizedResponse.contains('sure')) {
      print("Recognized 'yes' response");
      return true;
    } else if (normalizedResponse.contains('no')) {
      print("Recognized 'no' response");
      return false;
    } else if (response.isEmpty) {
      print("Empty response detected");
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
        await Future.delayed(const Duration(seconds: 3));
      } else {
        print("Max attempts reached, skipping action");
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No response detected. Skipping action.");
        return false;
      }
    } else {
      print("Unrecognized response: '$normalizedResponse'");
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
        await Future.delayed(const Duration(seconds: 3));
      } else {
        print("Max attempts reached, skipping action");
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No response detected. Skipping action.");
        return false;
      }
    }
  }
  return false;
}

  Future<String> _listenWithTimeout({Duration listenDuration = const Duration(seconds: 30)}) async {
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
      listenFor: listenDuration,
      pauseFor: const Duration(seconds: 10),
      minConfidence: 0.3,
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
    if (!mounted || !useVoiceInput || _isPromptingContinue) return;
    _isPromptingContinue = true;
    setState(() => isListening = false);
    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("Do you want to continue with this message?");
    await Future.delayed(const Duration(seconds: 3));
    print("Prompting: Do you want to continue with this message?");
    bool continueSession = await _listenForYesNo();
    print("Continue session response: $continueSession");
    if (!mounted) {
      _isPromptingContinue = false;
      return;
    }
    if (continueSession) {
      print("User said yes, starting toggleListening");
      await toggleListening();
    } else {
      print("User said no, returning to inbox");
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Returning to inbox.");
      await Future.delayed(Duration(milliseconds: 500));
      Navigator.pop(context, false);
    }
    _isPromptingContinue = false;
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
    await _speechService.speak("Say read email, reply, forward, delete email, move to bin, open attachment, or back to navigate.");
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
        await _speechService.speak("I didn't hear you. Please say read email, reply, forward, delete email, move to bin, open attachment, or back.");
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
        await _promptContinue();
      } else if (normalizedCommand == 'reply') {
        await replyEmail();
      } else if (normalizedCommand == 'forward') {
        await forwardEmail();
      } else if (normalizedCommand == 'delete email') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("You said delete email. Say yes to confirm or no to cancel.");
        await Future.delayed(const Duration(seconds: 3));
        bool confirmed = await _listenForYesNo();
        if (confirmed) {
          if (widget.email['type'] == 'inbox' && (widget.email['message_id'] == null || widget.email['message_id'].toString().isEmpty)) {
            print("Error: message_id is missing for inbox email");
            await _speechService.stop();
            await _speechService.initializeTts();
            if (kIsWeb) {
              await Future.delayed(const Duration(milliseconds: 200));
            } else {
              await Future.delayed(const Duration(milliseconds: 1500));
            }
            await _speechService.speak("Cannot delete email. Missing message ID.");
            await _promptContinue();
          } else {
            await deleteEmail(widget.email['message_id']?.toString() ?? widget.email['_id']?.toString());
          }
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Delete email canceled.");
          await _promptContinue();
        }
      } else if (normalizedCommand == 'move to bin') {
  await _speechService.stop();
  await _speechService.initializeTts();
  await Future.delayed(const Duration(milliseconds: 1500));
  await _speechService.speak("You said move to bin. Say yes to confirm or no to cancel.");
  bool confirmed = await _listenForYesNo();
  if (confirmed) {
    await moveToBin(isVoiceCommand: true);
  } else {
    await _speechService.stop();
    await _speechService.initializeTts();
    await Future.delayed(const Duration(milliseconds: 1500));
    await _speechService.speak("Move to bin canceled.");
    await _promptContinue();
  }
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
      } else if (normalizedCommand == 'back') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to inbox.");
        Navigator.pop(context, true);
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't understand. Please say read email, reply, forward, delete email, move to bin, open attachment, or back.");
        await Future.delayed(const Duration(seconds: 3));
        setState(() => isListening = true);
      }
    }
  }

  Widget _buildEmailBody(String bodyText) {
    String filteredBody = filterEmailBody(bodyText);
    List<InlineSpan> spans = [];
    final RegExp linkRegex = RegExp(r'(https?://[^\s]+)');
    final RegExp imageRegex = RegExp(r'(https?://[^\s]+\.(jpg|jpeg|png|gif))');
    filteredBody.splitMapJoin(
      linkRegex,
      onMatch: (match) {
        String url = match.group(0)!;
        if (imageRegex.hasMatch(url)) {
          spans.add(
            WidgetSpan(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Image.network(
                  url,
                  height: 150,
                  errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.broken_image, size: 100, color: Colors.red),
                ),
              ),
            ),
          );
        } else {
          spans.add(
            WidgetSpan(
              child: GestureDetector(
                onTap: () => launchUrl(Uri.parse(url)),
                child: Text(
                  url,
                  style: const TextStyle(
                      color: Colors.blue, decoration: TextDecoration.underline),
                ),
              ),
            ),
          );
        }
        return '';
      },
      onNonMatch: (text) {
        spans.add(TextSpan(text: text));
        return '';
      },
    );
    return RichText(
      text: TextSpan(
        style: const TextStyle(color: Colors.black, fontSize: 14),
        children: spans,
      ),
    );
  }

  Widget _buildAttachments(List<dynamic> attachments) {
    List<Widget> attachmentWidgets = [];
    for (var att in attachments) {
      String attachmentUrl =
          att['url'].startsWith('http') ? att['url'] : BASE_URL + att['url'];
      if (att['type'] == 'image') {
        attachmentWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Image.network(
              attachmentUrl,
              height: 200,
              errorBuilder: (context, error, stackTrace) =>
                  const Icon(Icons.broken_image, size: 100, color: Colors.red),
            ),
          ),
        );
      } else {
        attachmentWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: GestureDetector(
              onTap: () => launchUrl(Uri.parse(attachmentUrl)),
              child: Row(
                children: [
                  const Icon(Icons.attach_file, color: Colors.blueAccent),
                  const SizedBox(width: 5),
                  Text(
                    att['name'],
                    style: const TextStyle(
                        color: Colors.blue, decoration: TextDecoration.underline),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
    return attachmentWidgets.isNotEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: attachmentWidgets),
          )
        : Container();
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
        await _speechService.speak("Returning to inbox.");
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
          backgroundColor: const Color.fromARGB(255, 135, 231, 159),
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
                              'From: ${widget.email['sender'] ?? 'No Sender'}',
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
      widget.email['timestamp'] != null && widget.email['timestamp'].isNotEmpty
          ? () {
              String timestampRaw = widget.email['timestamp'];
              print("UI timestamp raw: '$timestampRaw'"); // Debug
              DateTime? parsedDate;
              try {
                parsedDate = DateTime.parse(timestampRaw);
              } catch (e) {
                try {
                  parsedDate = DateFormat("EEE, dd MMM yyyy HH:mm:ss Z").parse(timestampRaw);
                } catch (e) {
                  print("UI timestamp parsing failed: '$timestampRaw', error: $e");
                  return 'Unknown Time';
                }
              }
              return DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate.toLocal());
            }()
          : 'Unknown Time',
      style: const TextStyle(fontSize: 14, color: Colors.grey),
    ),
  ],
),
                        const Divider(height: 25, thickness: 1),
                        _buildEmailBody(widget.email['body'] ?? 'No Content'),
                        const SizedBox(height: 20),
                        _buildAttachments(widget.email['attachments'] ?? []),
                        const SizedBox(height: 20),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            ElevatedButton.icon(
                              onPressed: useVoiceInput
                                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Use voice command: read email')),
                                      )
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
                            if (widget.email['attachments']?.isNotEmpty ?? false)
                              ElevatedButton.icon(
                                onPressed: useVoiceInput
                                    ? () => ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Use voice command: open attachment')),
                                        )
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
                              onPressed: replyEmail,
                              icon: const Icon(Icons.reply, color: Colors.white, size: 28),
                              label: const Text(
                                'Reply',
                                style: TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.teal,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(160, 55),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: forwardEmail,
                              icon: const Icon(Icons.forward, color: Colors.white, size: 28),
                              label: const Text(
                                'Forward',
                                style: TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(160, 55),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: useVoiceInput
                                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Use voice command: delete email')),
                                      )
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
  onPressed: () async {
    if (useVoiceInput) {
      await moveToBin(isVoiceCommand: true); // Trigger voice confirmation
    } else {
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
              child: const Text('Move', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await moveToBin(isVoiceCommand: false); // Skip voice confirmation
      }
    }
  },
  icon: const Icon(Icons.delete_sweep, color: Colors.white, size: 28),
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