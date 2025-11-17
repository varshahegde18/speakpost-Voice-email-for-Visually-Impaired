import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'speech_service.dart';
import 'compose_email_screen.dart';
import 'constants.dart';

final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();

class DraftsScreen extends StatefulWidget {
  final String email; // Added to receive email from WelcomeScreen
  const DraftsScreen({super.key, required this.email});

  @override
  _DraftsScreenState createState() => _DraftsScreenState();
}

class _DraftsScreenState extends State<DraftsScreen> with RouteAware {
  List<dynamic> drafts = [];
  bool isLoading = true;
  bool isSpeaking = false;
  bool isListening = false;
  bool useVoiceInput = true;
  String? speakingDraftId;
  String livePreviewText = '';
  String lastFinalText = '';
  double lastSoundLevel = 0.0;
  final SpeechService _speechService = SpeechService();

  @override
  void initState() {
    super.initState();
    fetchDrafts();
    _promptInputMode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ModalRoute? route = ModalRoute.of(context);
    if (route is PageRoute) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    print("DraftsScreen: didPopNext, refreshing drafts");
    fetchDrafts();
  }

  @override
  void dispose() {
    print("Disposing DraftsScreen");
    routeObserver.unsubscribe(this);
    _speechService.stop();
    super.dispose();
  }

  Future<void> fetchDrafts() async {
    setState(() {
      isLoading = true;
    });
    final url = Uri.parse('$FETCH_DRAFT_ENDPOINT?email=${Uri.encodeComponent(widget.email)}'); // Added email query parameter
    try {
      final response = await http.get(
        url,
        headers: {'Cache-Control': 'no-cache'},
      );
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        setState(() {
          drafts = result['drafts'] ?? [];
          isLoading = false;
        });
      } else {
        throw Exception("Failed to load drafts: status=${response.statusCode}");
      }
    } catch (e) {
      print('Error fetching drafts: $e');
      setState(() {
        isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error fetching drafts: $e')),
        );
      }
    }
  }

  Future<void> deleteDraft(String draftId) async {
    final url = Uri.parse('$DELETE_DRAFT_ENDPOINT/$draftId?email=${Uri.encodeComponent(widget.email)}'); // Added email query parameter
    try {
      final response = await http.delete(url);
      print("Delete draft response: status=${response.statusCode}, body=${response.body}");
      if (response.statusCode == 200 || response.statusCode == 204) {
        setState(() {
          drafts.removeWhere((draft) => draft['_id'] == draftId);
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Draft deleted successfully!')),
          );
        }
      } else {
        throw Exception("Failed to delete draft: status=${response.statusCode}");
      }
    } catch (e) {
      print('Error deleting draft: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete draft: $e')),
        );
      }
    }
  }

  Future<void> _openDraft(int index) async {
    var draft = drafts[index];
    print("Opening draft: $draft");
    await _speechService.stop();
    setState(() {
      isListening = false;
      useVoiceInput = false;
    });

    final updatedDraft = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ComposeEmailScreen(draft: draft, email: widget.email), // Pass email to ComposeEmailScreen
      ),
    );

    if (updatedDraft != null && updatedDraft is Map<String, dynamic>) {
      if (updatedDraft['sent'] == true) {
        print("Draft sent, deleting: _id=${draft['_id']}");
        await deleteDraft(draft['_id']);
      } else {
        print("Draft updated: $updatedDraft");
        setState(() {
          final draftIndex = drafts.indexWhere((d) => d['_id'] == updatedDraft['_id']);
          if (draftIndex != -1) {
            drafts[draftIndex] = updatedDraft;
          }
        });
      }
    }

    await fetchDrafts();

    if (mounted) {
      setState(() => useVoiceInput = true);
      await _promptInputMode();
    }
  }

  int? _extractNumber(String command) {
    final Map<String, int> wordToNumber = {
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'nine': 9,
      'ten': 10,
    };

    String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    for (String word in wordToNumber.keys) {
      if (normalizedCommand.contains(word)) {
        return wordToNumber[word];
      }
    }

    RegExp numberRegExp = RegExp(r'\d+');
    var match = numberRegExp.firstMatch(command);
    return match != null ? int.tryParse(match.group(0)!) : null;
  }

  Future<String> _listenWithTimeout({
    Duration listenFor = const Duration(seconds: 10),
    Duration pauseFor = const Duration(seconds: 5),
    double minConfidence = 0.4,
  }) async {
    String response = await _speechService.listen(
      listenFor: listenFor,
      pauseFor: pauseFor,
      minConfidence: minConfidence,
    );
    setState(() {
      livePreviewText = response.isEmpty ? '' : response;
    });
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
    if (kIsWeb) {
      await Future.delayed(Duration(milliseconds: 200));
    }
    try {
      await _speechService.speak("You are in the drafts screen. Would you like to continue with voice commands or type? Say voice or type.");
      print("Input mode prompt spoken successfully");
    } catch (e) {
      print("TTS error in _promptInputMode: $e");
      await _speechService.speak("Please say voice or type to continue.");
    }

    await _selectInputMode();
  }

  Future<void> _selectInputMode() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && useVoiceInput && mounted) {
      print("Listening for input mode, attempt $attempt");
      setState(() {
        isListening = true;
        livePreviewText = 'Say voice or type';
      });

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
        await _speechService.speak("Continuing with voice commands.");
        await toggleListening();
        return;
      } else if (normalizedResponse == 'type') {
        setState(() => useVoiceInput = false);
        await _speechService.speak("You can work manually now.");
        return;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("I didn't hear you. Please say voice or type.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
          await _speechService.speak("You can work manually now.");
          return;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("Please say voice or type.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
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
        isListening = true;
        lastFinalText = '';
        livePreviewText = 'Say a command';
      });
    }

    if (kIsWeb) {
      await Future.delayed(Duration(milliseconds: 200));
    }
    await _speechService.speak("Say list drafts, open draft number, read draft number, delete draft number, or back.");
    await Future.delayed(Duration(seconds: 2));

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
        await _speechService.speak("I didn't hear you. Please say list drafts, open draft number, read draft number, delete draft number, or back.");
        await Future.delayed(Duration(seconds: 2));
        if (retryCount < maxRetries) {
          setState(() => isListening = true);
          continue;
        } else {
          await _speechService.speak("Too many failed attempts. Switching to typing mode.");
          setState(() => useVoiceInput = false);
          return;
        }
      }

      if (command == lastFinalText) {
        print("Ignoring duplicate command: '$command'");
        await _speechService.speak("Please say a new command.");
        await Future.delayed(Duration(seconds: 1));
        setState(() => isListening = true);
        continue;
      }

      lastFinalText = command;
      String normalizedCommand = command.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Raw command: '$command'");
      print("Normalized command: '$normalizedCommand'");

      if (normalizedCommand == 'list drafts') {
        await _listDrafts();
        bool continueWithDrafts = await _promptContinue();
        if (continueWithDrafts) {
          await toggleListening();
        }
      } else if (normalizedCommand.startsWith('open draft')) {
        int? draftNumber = _extractNumber(normalizedCommand);
        if (draftNumber != null && draftNumber > 0 && draftNumber <= drafts.length) {
          await _speechService.speak("Opening draft $draftNumber.");
          await _openDraft(draftNumber - 1);
        } else {
          await _speechService.speak("Invalid draft number. Please say a valid draft number.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        }
      } else if (normalizedCommand.startsWith('read draft')) {
        int? draftNumber = _extractNumber(normalizedCommand);
        if (draftNumber != null && draftNumber > 0 && draftNumber <= drafts.length) {
          await _speechService.speak("Reading draft $draftNumber.");
          await _readDraft(draftNumber - 1);
          bool continueWithDrafts = await _promptContinue();
          if (continueWithDrafts) {
            await toggleListening();
          }
        } else {
          await _speechService.speak("Invalid draft number. Please say a valid draft number.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        }
      } else if (normalizedCommand.startsWith('delete draft')) {
        int? draftNumber = _extractNumber(normalizedCommand);
        if (draftNumber != null && draftNumber > 0 && draftNumber <= drafts.length) {
          await _speechService.speak("Please confirm deleting draft $draftNumber. Say yes or no.");
          bool confirmed = await _confirmDeleteByVoice();
          if (confirmed) {
            await _speechService.speak("Deleting draft $draftNumber.");
            await deleteDraft(drafts[draftNumber - 1]['_id']);
            bool continueWithDrafts = await _promptContinue();
            if (continueWithDrafts) {
              await toggleListening();
            }
          } else {
            await _speechService.speak("Delete cancelled.");
            bool continueWithDrafts = await _promptContinue();
            if (continueWithDrafts) {
              await toggleListening();
            }
          }
        } else {
          await _speechService.speak("Invalid draft number. Please say a valid draft number.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        }
      } else if (normalizedCommand == 'back' || normalizedCommand == 'go to home') {
        await _speechService.speak("Returning to home screen.");
        await _speechService.stop();
        setState(() => isListening = false);
        Navigator.pop(context, 'welcome');
      } else {
        await _speechService.speak("I didn't understand. Please say list drafts, open draft number, read draft number, delete draft number, or back.");
        await Future.delayed(Duration(seconds: 2));
        setState(() => isListening = true);
      }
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

  Future<bool> _promptContinue() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && mounted && useVoiceInput) {
      print("Prompting: Do you want to continue with the drafts screen?");
      if (kIsWeb) {
        await Future.delayed(Duration(milliseconds: 200));
      }
      await _speechService.speak("Do you want to continue with the drafts screen? Say yes or no.");

      setState(() {
        isListening = true;
        livePreviewText = 'Listening for yes or no...';
      });

      String response = await _listenWithTimeout(
        listenFor: Duration(seconds: 5),
        pauseFor: Duration(seconds: 5),
        minConfidence: 0.6,
      );
      if (!mounted) return false;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Continue response: '$normalizedResponse'");

      if (normalizedResponse == 'yes') {
        return true;
      } else if (normalizedResponse == 'no') {
        await _speechService.speak("Returning to home screen.");
        await _speechService.stop();
        setState(() => isListening = false);
        Navigator.pop(context, 'welcome');
        return false;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("I didn't hear you. Please say yes or no.");
          await Future.delayed(Duration(seconds: 2));
        } else {
          await _speechService.speak("Too many failed attempts. Returning to home screen.");
          await _speechService.stop();
          setState(() => isListening = false);
          Navigator.pop(context, 'welcome');
          return false;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("Please say yes or no.");
          await Future.delayed(Duration(seconds: 2));
        } else {
          await _speechService.speak("Too many failed attempts. Returning to home screen.");
          await _speechService.stop();
          setState(() => isListening = false);
          Navigator.pop(context, 'welcome');
          return false;
        }
      }
    }
    return false;
  }

  Future<bool> _confirmDeleteByVoice() async {
    int attempt = 1;
    const maxAttempts = 3;

    while (attempt <= maxAttempts && mounted && useVoiceInput) {
      print("Listening for delete confirmation, attempt $attempt");
      setState(() {
        isListening = true;
        livePreviewText = 'Say yes or no';
      });

      String response = await _listenWithTimeout(
        listenFor: Duration(seconds: 5),
        pauseFor: Duration(seconds: 5),
        minConfidence: 0.6,
      );
      if (!mounted) return false;

      setState(() {
        isListening = false;
        livePreviewText = '';
      });

      String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      print("Confirmation response: '$normalizedResponse'");

      if (normalizedResponse == 'yes') {
        return true;
      } else if (normalizedResponse == 'no') {
        return false;
      } else if (response.isEmpty) {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("Please say yes or no.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        } else {
          await _speechService.speak("Too many failed attempts. Cancelled.");
          return false;
        }
      } else {
        attempt++;
        if (attempt <= maxAttempts) {
          await _speechService.speak("Please say yes or no.");
          await Future.delayed(Duration(seconds: 2));
          setState(() => isListening = true);
        } else {
          await _speechService.speak("Too many failed attempts. Cancelled.");
          return false;
        }
      }
    }
    return false;
  }

  Future<void> _listDrafts() async {
    if (!mounted || !useVoiceInput) return;

    setState(() => isSpeaking = true);
    if (drafts.isEmpty) {
      await _speechService.speak("No drafts found.");
      setState(() {
        isSpeaking = false;
        isListening = false;
      });
      bool continueWithDrafts = await _promptContinue();
      if (continueWithDrafts) {
        await toggleListening();
      }
      return;
    }

    for (int i = 0; i < drafts.length && mounted && useVoiceInput; i++) {
      print("Processing draft ${i + 1}");
      var draft = drafts[i];
      String draftText = "Draft ${i + 1}, from ${draft['sender'] ?? 'Unknown sender'}, to ${draft['recipient'] ?? 'Unknown recipient'}";

      await _speechService.stop();
      setState(() {
        isListening = false;
        livePreviewText = '';
      });
      if (kIsWeb) {
        await Future.delayed(Duration(milliseconds: 200));
      }

      await _speechService.speak(draftText);
      await _speechService.speak("Say continue or stop.");

      int attempt = 1;
      const maxAttempts = 3;
      String detectedCommand = '';

      while (attempt <= maxAttempts && detectedCommand.isEmpty && mounted && useVoiceInput) {
        setState(() {
          isListening = true;
          livePreviewText = 'Listening for continue or stop...';
        });

        detectedCommand = await _listenForContinueOrStop();
        if (!mounted) return;

        setState(() {
          isListening = false;
          livePreviewText = '';
        });

        if (detectedCommand.isEmpty) {
          attempt++;
          if (attempt <= maxAttempts) {
            await _speechService.speak("I didn't hear you. Please say continue or stop.");
            print("Retry attempt $attempt for draft ${i + 1}");
          } else {
            await _speechService.speak("No response detected. Continuing to next draft.");
            detectedCommand = 'continue';
          }
        }
      }

      if (detectedCommand == 'stop') {
        print("Stop command detected");
        await _speechService.speak("Stopped listing drafts.");
        setState(() => isSpeaking = false);
        bool continueWithDrafts = await _promptContinue();
        if (continueWithDrafts) {
          await toggleListening();
        }
        return;
      }
    }

    if (mounted && useVoiceInput) {
      setState(() {
        isSpeaking = false;
        isListening = false;
      });
      await _speechService.speak("Finished listing drafts.");
      bool continueWithDrafts = await _promptContinue();
      if (continueWithDrafts) {
        await toggleListening();
      }
    }
  }

  Future<String> _listenForContinueOrStop() async {
    String response = await _speechService.listen(
      listenFor: Duration(seconds: 5),
      pauseFor: Duration(seconds: 5),
      minConfidence: 0.6,
    );
    String normalizedResponse = response.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (response.isEmpty) {
      print("Unrecognized response: '$response', returning empty");
      return '';
    }
    if (normalizedResponse == 'continue' || normalizedResponse == 'stop') {
      return normalizedResponse;
    }
    print("Unrecognized response: '$response', returning empty");
    return '';
  }

  Future<void> _readDraft(int index) async {
    if (!mounted || !useVoiceInput) return;

    var draft = drafts[index];
    String recipient = draft['recipient']?.isNotEmpty == true
        ? draft['recipient']
        : "Unknown recipient";
    String subject = draft['subject'] ?? "No Subject";
    String body = draft['body'] ?? "No message content available.";
    String timestampRaw = draft['timestamp'] ?? "";
    String timestamp;
    try {
      DateTime parsedDate = DateTime.parse(timestampRaw);
      timestamp = DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate);
    } catch (e) {
      timestamp = "Unknown Time";
      print("Timestamp parsing error: $e");
    }
    String attachmentText = (draft['attachment'] != null && draft['attachment'] != 'No Attachment')
        ? ". There is an attachment present."
        : "";

    String textToSpeak = "To: $recipient. Subject: $subject. Message: $body. Saved on $timestamp. $attachmentText";

    setState(() => isSpeaking = true);
    if (kIsWeb) {
      await Future.delayed(Duration(milliseconds: 200));
    }
    await _speechService.speak(textToSpeak);
    setState(() => isSpeaking = false);
  }

  Future<void> _toggleSpeech(Map<String, dynamic> draft) async {
    if (isSpeaking && speakingDraftId == draft['_id']) {
      await _speechService.stop();
      setState(() {
        isSpeaking = false;
        speakingDraftId = null;
      });
      if (useVoiceInput) {
        bool continueWithDrafts = await _promptContinue();
        if (continueWithDrafts) {
          await toggleListening();
        }
      }
    } else {
      String recipient = draft['recipient']?.isNotEmpty == true
          ? draft['recipient']
          : "Unknown recipient";
      String subject = draft['subject'] ?? "No Subject";
      String body = draft['body'] ?? "No message content available.";
      String timestampRaw = draft['timestamp'] ?? "";
      String timestamp;
      try {
        DateTime parsedDate = DateTime.parse(timestampRaw);
        timestamp = DateFormat("MMMM d, yyyy 'at' h:mm a").format(parsedDate);
      } catch (e) {
        timestamp = "Unknown Time";
        print("Timestamp parsing error: $e");
      }
      String attachmentText = (draft['attachment'] != null && draft['attachment'] != 'No Attachment')
          ? ". There is an attachment present."
          : "";

      String textToSpeak = "To: $recipient. Subject: $subject. Message: $body. Saved on $timestamp. $attachmentText";

      setState(() {
        isSpeaking = true;
        speakingDraftId = draft['_id'];
      });

      if (kIsWeb) {
        await Future.delayed(Duration(milliseconds: 200));
      }
      await _speechService.speak(textToSpeak);

      setState(() {
        isSpeaking = false;
        speakingDraftId = null;
      });

      if (useVoiceInput) {
        bool continueWithDrafts = await _promptContinue();
        if (continueWithDrafts) {
          await toggleListening();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _speechService.speak("Returning to home screen.");
        await _speechService.stop();
        setState(() => isListening = false);
        Navigator.pop(context, 'welcome');
        return false;
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color.fromARGB(255, 241, 169, 93),
          title: Row(
            children: [
              const Icon(Icons.drafts, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Drafts',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: fetchDrafts,
              tooltip: 'Refresh Drafts',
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
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : drafts.isEmpty
                      ? const Center(
                          child: Text(
                            'No drafts found.',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          itemCount: drafts.length,
                          itemBuilder: (context, index) {
                            final draft = drafts[index];
                            return Dismissible(
                              key: Key(draft['_id']),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                color: Colors.red,
                                child: const Icon(Icons.delete, color: Colors.white),
                              ),
                              onDismissed: (direction) {
                                deleteDraft(draft['_id']);
                              },
                              child: Card(
                                elevation: 3,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 15),
                                  title: Text(
                                    draft['subject'] ?? 'No Subject',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(
                                      draft['timestamp'] ?? 'Unknown Time',
                                      style: const TextStyle(color: Colors.grey),
                                    ),
                                  ),
                                  trailing: Wrap(
                                    spacing: 10,
                                    children: [
                                      IconButton(
                                        icon: Icon(
                                          speakingDraftId == draft['_id'] ? Icons.volume_off : Icons.volume_up,
                                          color: Colors.blueAccent,
                                        ),
                                        onPressed: () => _toggleSpeech(draft),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete, color: Colors.redAccent),
                                        onPressed: () => deleteDraft(draft['_id']),
                                      ),
                                    ],
                                  ),
                                  onTap: () => _openDraft(index),
                                ),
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