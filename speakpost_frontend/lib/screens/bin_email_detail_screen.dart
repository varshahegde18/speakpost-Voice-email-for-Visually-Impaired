import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'constants.dart';
import 'speech_service.dart';

class BinEmailDetailScreen extends StatefulWidget {
  final Map<String, dynamic> email;
  final String userEmail;

  const BinEmailDetailScreen({super.key, required this.email, required this.userEmail});

  @override
  _BinEmailDetailScreenState createState() => _BinEmailDetailScreenState();
}

class _BinEmailDetailScreenState extends State<BinEmailDetailScreen> {
  bool isProcessing = false;
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String livePreviewText = '';
  String lastFinalText = '';
  bool _isPromptingContinue = false;
  final SpeechService _speechService = SpeechService();

  @override
  void initState() {
    super.initState();
    print("BinEmailDetailScreen initialized with email: ${widget.email}");
    _promptInputMode();
  }

  @override
  void dispose() {
    print("Disposing BinEmailDetailScreen");
    _speechService.stop();
    super.dispose();
  }

  String filterEmailBody(String body) {
    if (body.isEmpty) return 'No content available.';
    String cleanedBody = body.replaceAll(RegExp(r'\r\n|\r|\n'), '\n').trim();
    List<String> lines = cleanedBody.split('\n').map((line) => line.trim()).toList();
    List<String> filteredLines = [];
    for (String line in lines) {
      if (line.isEmpty) continue;
      if (line.startsWith('>') ||
          RegExp(r'^On\s+\w+,\s*\w+\s+\d+,\s*\d{4}.*wrote: *$', caseSensitive: false).hasMatch(line) ||
          RegExp(r'^[-]+.*Forwarded message.*[-]+$', caseSensitive: false).hasMatch(line)) {
        continue;
      }
      if (RegExp(r'(Unsubscribe|Privacy Policy|Terms of Service|©|All rights reserved|Sent by|Do not reply|Click here|Shop now|Buy now|Limited offer|Upgrade now)', caseSensitive: false).hasMatch(line)) {
        continue;
      }
      String cleanedLine = line.replaceAll(RegExp(r'<[^>]+>'), '');
      if (cleanedLine.trim().isNotEmpty) {
        filteredLines.add(cleanedLine);
      }
    }
    String filteredBody = filteredLines.join(' ').trim();
    filteredBody = filteredBody.replaceAll(RegExp(r'\s+'), ' ');
    if (filteredBody.length > 600) {
      filteredBody = '${filteredBody.substring(0, 600)}...';
    }
    return filteredBody.isEmpty ? 'No relevant content found.' : filteredBody;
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
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak("You are in the bin email details. Would you like to continue with voice commands or type? Say voice or type.");
    await Future.delayed(const Duration(seconds: 3));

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

  Future<bool> _promptContinue() async {
    if (!mounted || !useVoiceInput || _isPromptingContinue) return false;
    _isPromptingContinue = true;
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && mounted && useVoiceInput) {
      print("Prompting: Do you want to continue with this message?");
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Do you want to continue with this message? Say yes or no.");
      await Future.delayed(const Duration(seconds: 3));

      setState(() {
        isListening = true;
        livePreviewText = 'Listening for yes or no...';
      });

      String response = await _listenWithTimeout();
      if (!mounted) {
        _isPromptingContinue = false;
        return false;
      }

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      print("Continue response: '$normalizedResponse'");

      if (normalizedResponse.contains('yes') || normalizedResponse.contains('yeah') || normalizedResponse.contains('sure')) {
        _isPromptingContinue = false;
        return true;
      } else if (response.isEmpty || normalizedResponse.contains('no')) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to bin screen.");
        setState(() => isListening = false);
        if (mounted) {
          Navigator.pop(context, false);
        }
        _isPromptingContinue = false;
        return false;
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
          await Future.delayed(const Duration(seconds: 3));
        } else {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Too many failed attempts. Returning to bin screen.");
          setState(() => isListening = false);
          if (mounted) {
            Navigator.pop(context, false);
          }
          _isPromptingContinue = false;
          return false;
        }
      }
    }
    _isPromptingContinue = false;
    return false;
  }

  Future<String> _listenWithTimeout({Duration listenDuration = const Duration(seconds: 15)}) async {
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
      await Future.delayed(const Duration(seconds: 3)); // Ensure prompt is spoken
      String response = await _speechService.listen(
        listenFor: const Duration(seconds: 10),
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
        return;
      }

      String response = await _listenWithTimeout();
      if (!mounted) return;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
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
      await _speechService.speak("Speech recognition not available.");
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
    await _speechService.speak("Say read email, recover, delete permanently, open attachment, or back.");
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
        await _speechService.speak("I didn't hear you. Please say read email, recover, delete permanently, open attachment, or back.");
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
      String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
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
      } else if (normalizedCommand == 'recover') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("You said recover email. Say yes to confirm or no to cancel.");
        bool confirmed = await _listenForYesNo();
        if (confirmed) {
          await _speechService.speak("Recovering email.");
          await recoverFromBin();
        } else {
          await _speechService.speak("Recovery canceled.");
          await _promptContinue();
        }
      } else if (normalizedCommand == 'delete permanently') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("You said delete permanently. Say yes to confirm or no to cancel.");
        bool confirmed = await _listenForYesNo();
        if (confirmed) {
          await _speechService.speak("Deleting email permanently.");
          await deleteFromBin();
        } else {
          await _speechService.speak("Delete canceled.");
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
        await openAttachment(context, widget.email['attachment'] ?? '');
      } else if (normalizedCommand == 'back') {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("Returning to bin screen.");
        setState(() => isListening = false);
        Navigator.pop(context, true);
      } else {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("I didn't understand. Please say read email, recover, delete permanently, open attachment, or back.");
        await Future.delayed(const Duration(seconds: 3));
        setState(() => isListening = true);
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
    String sender = widget.email['sender']?.isNotEmpty == true
        ? widget.email['sender']
        : (widget.email['recipient'] ?? 'Unknown sender');
    String subject = widget.email['subject'] ?? 'No Subject';
    String rawBody = widget.email['body'] ?? 'No message content available.';
    String filteredBody = widget.email['filtered_body'] ?? filterEmailBody(rawBody);
    String timestampRaw = widget.email['timestamp'] ?? "";
    String timestamp;
    try {
      if (timestampRaw.isNotEmpty) {
        DateTime? parsedDate = DateTime.tryParse(timestampRaw);
        if (parsedDate == null) {
          try {
            parsedDate = DateFormat("EEE, dd MMM yyyy HH:mm:ss Z").parse(timestampRaw);
          } catch (e) {
            print("Timestamp parsing failed: '$timestampRaw', error: $e");
          }
        }
        timestamp = parsedDate != null
            ? DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate.toLocal())
            : "Time not available";
      } else {
        timestamp = "Time not available";
      }
    } catch (e) {
      print("Unexpected timestamp error: $e");
      timestamp = "Time not available";
    }
    bool hasAttachments = widget.email['attachments']?.isNotEmpty ?? false;

    // Sanitize text for TTS
    String sanitizeText(String text) {
      String cleaned = text.replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'[^\w\s.,!?]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return cleaned.length > 500 ? '${cleaned.substring(0, 500)}...' : cleaned;
    }

    String headerText = sanitizeText("From: $sender. Subject: $subject. Sent on: $timestamp. Message: ");
    String attachmentText = hasAttachments
        ? sanitizeText(". There are attachments present. Say open attachment to view.")
        : "";
    filteredBody = sanitizeText(filteredBody);

    // Split body into segments
    List<String> segments = [];
    while (filteredBody.isNotEmpty) {
      int end = filteredBody.length > 200 ? 200 : filteredBody.length;
      segments.add(filteredBody.substring(0, end));
      filteredBody = filteredBody.substring(end);
    }
    if (segments.isEmpty) {
      segments = [sanitizeText("No message content available.")];
    }

    List<String> links = [];
    final RegExp linkRegex = RegExp(r'(https?://[^\s]+)');
    for (int i = 0; i < segments.length; i++) {
      String segment = segments[i];
      List<String> segmentParts = [];
      int lastEnd = 0;
      for (Match match in linkRegex.allMatches(segment)) {
        String link = match.group(0)!;
        segmentParts.add(sanitizeText(segment.substring(lastEnd, match.start)));
        segmentParts.add('[LINK]');
        links.add(link);
        lastEnd = match.end;
      }
      segmentParts.add(sanitizeText(segment.substring(lastEnd)));
      segments[i] = segmentParts.join('');
    }

    await _speechService.stop();
    await _speechService.initializeTts();
    if (kIsWeb) {
      await Future.delayed(const Duration(milliseconds: 200));
    } else {
      await Future.delayed(const Duration(milliseconds: 1500));
    }
    await _speechService.speak(headerText);
    await Future.delayed(Duration(milliseconds: 500));

    int linkIndex = 0;
    for (int i = 0; i < segments.length && mounted && isSpeaking; i++) {
      String segment = segments[i];
      print("Speaking segment: '$segment'");
      if (segment.contains('[LINK]') && linkIndex < links.length) {
        String link = links[linkIndex];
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
            await _speechService.speak("Error opening link.");
          } else {
            await _speechService.speak("Link opened. Say continue to resume reading.");
            bool continueReading = false;
            while (!continueReading && mounted && isSpeaking) {
              String command = await _listenWithTimeout();
              if (command.toLowerCase().contains('continue')) {
                continueReading = true;
                await _speechService.speak("Continuing with the message.");
              }
            }
          }
        } else {
          await _speechService.speak("Skipping link.");
        }
        linkIndex++;
        await Future.delayed(Duration(milliseconds: 500));
      } else if (segment.isNotEmpty) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak(segment);
        await Future.delayed(Duration(milliseconds: 500));
        if (i < segments.length - 1 && mounted && isSpeaking) {
          await _speechService.speak("Read the next part?");
          await Future.delayed(const Duration(seconds: 3));
          bool continueReading = await _listenForYesNo();
          if (!continueReading) {
            await _speechService.speak("Skipping to the end.");
            break;
          }
        }
      }
    }

    if (attachmentText.isNotEmpty && isSpeaking) {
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
    if (useVoiceInput && !_isPromptingContinue && mounted) {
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

  Future<void> openAttachment(BuildContext context, String attachment) async {
    List<dynamic> attachments = widget.email['attachments'] ?? [];
    if (attachments.isEmpty && (attachment.isEmpty || attachment == 'No Attachment')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No attachments available.')));
      if (useVoiceInput) {
        await _speechService.stop();
        await _speechService.initializeTts();
        if (kIsWeb) {
          await Future.delayed(const Duration(milliseconds: 200));
        } else {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
        await _speechService.speak("No attachments available.");
      }
      await _promptContinue();
      return;
    }

    String attachmentUrl;
    String filename;
    if (attachments.isNotEmpty) {
      var att = attachments[0];
      attachmentUrl = att['url'].startsWith('http') ? att['url'] : BASE_URL + att['url'];
      filename = att['name'] ?? attachmentUrl.split('/').last;
    } else {
      filename = attachment.split('/').last;
      attachmentUrl = attachment.startsWith('http')
          ? attachment
          : 'http://127.0.0.1:5000/attachment/$filename?t=${DateTime.now().millisecondsSinceEpoch}';
    }

    if (filename.endsWith('.jpg') || filename.endsWith('.jpeg') || filename.endsWith('.png')) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Attachment'),
            content: Image.network(attachmentUrl, fit: BoxFit.cover, errorBuilder: (context, error, stackTrace) => const Icon(Icons.broken_image, size: 100, color: Colors.red)),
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
      }
      await _promptContinue();
    }
  }

  Future<void> deleteFromBin() async {
  setState(() => isProcessing = true);
  final emailId = widget.email['id']?.toString() ?? ''; // Use 'id' instead of '_id'
  if (emailId.isEmpty) {
    print("Error: email['id'] is empty or null");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid email ID')),
      );
    }
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Invalid email ID. Cannot delete email.");
      await _promptContinue();
    }
    setState(() => isProcessing = false);
    return;
  }
  final url = Uri.parse(DELETE_BIN_ENDPOINT); // e.g., http://localhost:5000/delete_from_bin
  print("Deleting email from: $url, emailId: $emailId");
  try {
    final response = await http.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        // Add Authorization header if required
        // 'Authorization': 'Bearer $accessToken',
      },
      body: jsonEncode({
        'id': emailId,
        'email': widget.userEmail,
      }),
    ).timeout(const Duration(seconds: 10), onTimeout: () {
      throw Exception('Request timed out');
    });
    print("Delete response: status=${response.statusCode}, body=${response.body}");
    if (response.statusCode == 200) {
      final result = jsonDecode(response.body);
      if (result['status'] == 'success') {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Email deleted permanently!')),
          );
        }
        if (useVoiceInput) {
          await _speechService.stop();
          await _speechService.initializeTts();
          if (kIsWeb) {
            await Future.delayed(const Duration(milliseconds: 200));
          } else {
            await Future.delayed(const Duration(milliseconds: 1500));
          }
          await _speechService.speak("Email deleted permanently!");
        }
        Navigator.pop(context, true);
      } else {
        throw Exception('Failed to delete email: ${result['error'] ?? 'Unknown error'}');
      }
    } else {
      throw Exception('Failed to delete email: status=${response.statusCode}, body=${response.body}');
    }
  } catch (e) {
    print("Error deleting email: $e");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete email: $e')),
      );
    }
    if (useVoiceInput) {
      await _speechService.stop();
      await _speechService.initializeTts();
      if (kIsWeb) {
        await Future.delayed(const Duration(milliseconds: 200));
      } else {
        await Future.delayed(const Duration(milliseconds: 1500));
      }
      await _speechService.speak("Failed to delete email. Please try again.");
      await _promptContinue();
    }
  } finally {
    setState(() => isProcessing = false);
  }
}

  Future<void> recoverFromBin() async {
  final String? emailId = widget.email['id']?.toString();
  if (emailId == null || emailId.isEmpty) {
    print("Error: Email ID is null or empty");
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot recover email. Invalid email ID.')),
      );
    }
    return;
  }

  print("Attempting to recover email with ID: $emailId for user: ${widget.userEmail}");

  const maxRetries = 3;
  for (int attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      print("Attempt $attempt: Recovering email from bin: id=$emailId, email=${widget.userEmail}");
      final response = await http.post(
        Uri.parse(RECOVER_BIN_ENDPOINT),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'id': emailId,
          'email': widget.userEmail.toLowerCase().trim(),
        }),
      ).timeout(const Duration(seconds: 10), onTimeout: () => throw Exception('Request timed out'));

      print("Recover response: status=${response.statusCode}, body=${response.body}");

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result['status'] == 'success') {
          print("Email recovered successfully: $emailId");
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Email recovered successfully!')),
            );
          }
          // Notify InboxScreen to refresh
          Navigator.pop(context, true); // Refresh BinScreen
          // Optionally, use a global event or callback to refresh InboxScreen
          return;
        } else {
          throw Exception(result['error'] ?? 'Failed to recover email');
        }
      } else {
        throw Exception('Failed to recover email: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print("Attempt $attempt: Error recovering email: $e");
      if (attempt == maxRetries) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to recover email: $e')),
          );
        }
      } else {
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
}

  void confirmDelete(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text('Delete Permanently'),
        content: const Text('Are you sure you want to delete this email permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.blue)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              deleteFromBin();
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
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
    if (attachments.isEmpty) return Container();
    List<Widget> attachmentWidgets = [];
    for (var att in attachments) {
      String attachmentUrl = att['url'].startsWith('http') ? att['url'] : BASE_URL + att['url'];
      String filename = att['name'] ?? attachmentUrl.split('/').last;
      if (filename.endsWith('.jpg') || filename.endsWith('.jpeg') || filename.endsWith('.png')) {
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
                    filename,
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: attachmentWidgets),
    );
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
        await _speechService.speak("Returning to bin screen.");
        setState(() => isListening = false);
        return true;
      },
      child: Scaffold(
        backgroundColor: Colors.grey[100],
        appBar: AppBar(
          title: Text(
            widget.email['subject'] ?? 'No Subject',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
          ),
          backgroundColor: Colors.redAccent,
          actions: [
            IconButton(
              icon: Icon(isSpeaking ? Icons.volume_off : Icons.volume_up, color: Colors.white),
              onPressed: useVoiceInput
                  ? () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Use voice command: read email')),
                      )
                  : _toggleSpeech,
              iconSize: 30,
            ),
          ],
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
                        Row(
                          children: [
                            const Icon(Icons.person, color: Colors.blueAccent),
                            const SizedBox(width: 8),
                            Text(
                              'From: ${widget.email['sender']?.isNotEmpty == true ? widget.email['sender'] : (widget.email['recipient'] ?? 'No Sender')}',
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
                                  ? (DateTime.tryParse(widget.email['timestamp']) != null
                                      ? DateFormat("MMMM d, yyyy 'at' h:mm a").format(DateTime.parse(widget.email['timestamp']).toLocal())
                                      : 'Unknown Time')
                                  : 'Unknown Time',
                              style: const TextStyle(fontSize: 14, color: Colors.grey),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.email['subject'] ?? 'No Subject',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                              onPressed: isProcessing
                                  ? null
                                  : () async {
                                      if (useVoiceInput) {
                                        await _speechService.stop();
                                        await _speechService.initializeTts();
                                        if (kIsWeb) {
                                          await Future.delayed(const Duration(milliseconds: 200));
                                        } else {
                                          await Future.delayed(const Duration(milliseconds: 1500));
                                        }
                                        await _speechService.speak("You said recover email. Say yes to confirm or no to cancel.");
                                        bool confirmed = await _listenForYesNo();
                                        if (confirmed) {
                                          await _speechService.speak("Recovering email.");
                                          await recoverFromBin();
                                        } else {
                                          await _speechService.speak("Recovery canceled.");
                                        }
                                      } else {
                                        final confirmed = await showDialog<bool>(
                                          context: context,
                                          builder: (context) => AlertDialog(
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            title: const Text('Recover Email'),
                                            content: const Text('Are you sure you want to recover this email?'),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.pop(context, false),
                                                child: const Text('Cancel', style: TextStyle(color: Colors.blue)),
                                              ),
                                              TextButton(
                                                onPressed: () => Navigator.pop(context, true),
                                                child: const Text('Recover', style: TextStyle(color: Colors.green)),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirmed == true) {
                                          await recoverFromBin();
                                        }
                                      }
                                    },
                              icon: const Icon(Icons.restore, color: Colors.white, size: 28),
                              label: const Text(
                                'Recover',
                                style: TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(180, 55),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: isProcessing
                                  ? null
                                  : () async {
                                      if (useVoiceInput) {
                                        await _speechService.stop();
                                        await _speechService.initializeTts();
                                        if (kIsWeb) {
                                          await Future.delayed(const Duration(milliseconds: 200));
                                        } else {
                                          await Future.delayed(const Duration(milliseconds: 1500));
                                        }
                                        await _speechService.speak("You said delete permanently. Say yes to confirm or no to cancel.");
                                        bool confirmed = await _listenForYesNo();
                                        if (confirmed) {
                                          await _speechService.speak("Deleting email permanently.");
                                          await deleteFromBin();
                                        } else {
                                          await _speechService.speak("Delete canceled.");
                                        }
                                      } else {
                                        confirmDelete(context);
                                      }
                                    },
                              icon: const Icon(Icons.delete, color: Colors.white, size: 28),
                              label: const Text(
                                'Delete Permanently',
                                style: TextStyle(color: Colors.white, fontSize: 18),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                minimumSize: const Size(220, 55),
                              ),
                            ),
                            if (widget.email['attachments']?.isNotEmpty ?? false)
                              ElevatedButton.icon(
                                onPressed: useVoiceInput
                                    ? () => ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Use voice command: open attachment')),
                                        )
                                    : () => openAttachment(context, widget.email['attachment'] ?? ''),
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