import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'constants.dart'; // Import constants.dart

class ComposeEmailScreen extends StatefulWidget {
  final Map<String, dynamic>? draft;
  final String email; // Added to receive email from WelcomeScreen
  const ComposeEmailScreen({super.key, this.draft, required this.email});

  @override
  _ComposeEmailScreenState createState() => _ComposeEmailScreenState();
}

class _ComposeEmailScreenState extends State<ComposeEmailScreen> {
  late stt.SpeechToText _speech;
  late FlutterTts _flutterTts;
  late TextEditingController recipientController;
  late TextEditingController subjectController;
  late TextEditingController bodyController;
  String currentField = 'recipient';
  String focusedFieldAtStart = 'recipient';
  bool isListening = false;
  bool useVoiceInput = true;
  bool isSaving = false;
  String? attachmentName;
  List<int>? attachmentBytes;
  String livePreviewText = '';
  String lastFinalText = '';
  final RegExp emailRegex = RegExp(r"^[a-zA-Z0-9._%+-]+@gmail\.com$");

  @override
  void initState() {
    super.initState();
    print("initState called: currentField=$currentField, email=${widget.email}");
    _speech = stt.SpeechToText();
    _flutterTts = FlutterTts();
    _flutterTts.awaitSpeakCompletion(true);
    _flutterTts.setErrorHandler((msg) {
      print("TTS Error: $msg");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('TTS Error: $msg')),
        );
      }
    });

    recipientController = TextEditingController();
    subjectController = TextEditingController();
    bodyController = TextEditingController();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;

      if (args != null && args['isForward'] == true) {
        subjectController.text = 'Fwd: ${args['subject'] ?? 'No Subject'}';
        bodyController.text = '\n\n> ${args['body'] ?? ''}';
        print("Forward mode: subject=${subjectController.text}, body=${bodyController.text}");
        await _handleForwardFlow(args);
      } else if (args != null && args['isReply'] == true) {
        recipientController.text = args['sender'] ?? '';
        subjectController.text = 'Re: ${args['subject'] ?? 'No Subject'}';
        bodyController.text = '\n\n> ${args['body'] ?? ''}';
        print("Reply mode: recipient=${recipientController.text}, subject=${subjectController.text}");
        await _handleReplyFlow(args);
      } else if (widget.draft != null) {
        recipientController.text = widget.draft!['recipient'] ?? '';
        subjectController.text = widget.draft!['subject'] ?? '';
        bodyController.text = widget.draft!['body'] ?? '';
        attachmentName = widget.draft!['attachment_name'];
        print("Draft loaded: recipient=${recipientController.text}, subject=${subjectController.text}");
        setState(() {
          currentField = 'recipient';
        });
        await _flutterTts.speak("You are now in the Compose Email screen with a saved draft. Would you like to continue with voice commands or type? Say voice or type.");
        await _selectInputMode();
        if (useVoiceInput && mounted) {
          print("Starting draft flow with recipient: ${recipientController.text}");
          await _handleDraftFlow();
        }
      } else {
        print("New email mode");
        await _flutterTts.speak("You are now in the Compose Email screen. Would you like to continue with voice commands or type? Say voice or type.");
        await _selectInputMode();
        if (useVoiceInput && mounted) {
          setState(() {
            currentField = 'recipient';
          });
          await _handleNewEmailFlow(); // Start new email flow
        }
      }
    });
  }

  Future<bool> sendEmail() async {
    String email = recipientController.text.trim();
    String subject = subjectController.text.trim();
    String body = bodyController.text.trim();

    List<String> emptyFields = [];
    if (email.isEmpty) emptyFields.add('recipient');
    if (subject.isEmpty) emptyFields.add('subject');
    if (body.isEmpty) emptyFields.add('body');

    if (emptyFields.isNotEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You cannot leave any field empty.')),
        );
      }
      String errorMessage = "You cannot leave any field empty.";
      if (useVoiceInput) {
        await _flutterTts.speak(errorMessage);
        for (String emptyField in emptyFields) {
          await _flutterTts.speak("Do you want to edit the $emptyField field? Say yes or no.");
          bool edit = await _listenForYesNo();
          print("Edit $emptyField prompt response: edit=$edit");
          if (edit) {
            TextEditingController controller;
            switch (emptyField) {
              case 'recipient':
                controller = recipientController;
                currentField = 'recipient';
                break;
              case 'subject':
                controller = subjectController;
                currentField = 'subject';
                break;
              case 'body':
                controller = bodyController;
                currentField = 'body';
                break;
              default:
                return false;
            }
            await toggleListening();
            email = recipientController.text.trim();
            subject = subjectController.text.trim();
            body = bodyController.text.trim();
            if (email.isNotEmpty && subject.isNotEmpty && body.isNotEmpty) {
              print("All fields filled after editing $emptyField, attempting to send");
              return await sendEmail();
            }
            return false;
          }
        }
        await _flutterTts.speak("Do you want me to save it as a draft? Say yes or no.");
        bool shouldSaveDraft = await _listenForYesNo();
        print("Save as draft prompt response: shouldSaveDraft=$shouldSaveDraft");
        if (shouldSaveDraft) {
          return await saveDraft();
        } else {
          await _flutterTts.speak("Say send to send, draft to save, or cancel to return.");
          await toggleListening();
        }
      }
      print("Send failed: Empty field detected (email='$email', subject='$subject', body='$body')");
      return false;
    }

    if (!emailRegex.hasMatch(email)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Incorrect email format. Please enter a valid Gmail address.')),
        );
      }
      String errorMessage = "Incorrect email format. Please enter a valid Gmail address.";
      if (useVoiceInput) {
        await _flutterTts.speak(errorMessage);
        setState(() {
          recipientController.clear();
          currentField = 'recipient';
        });
        await toggleListening();
      }
      print("Send failed: Invalid email format: '$email'");
      return false;
    }

    try {
      print("Sending email: user=${widget.email}, recipient='$email', subject='$subject'");
      final url = Uri.parse(SEND_EMAIL_ENDPOINT);
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': widget.email, // Added user email
          'recipient': email,
          'subject': subject,
          'body': body,
          'attachment_name': attachmentName,
          'attachment': attachmentBytes != null ? base64Encode(attachmentBytes!) : null,
        }),
      );

      print("Send email response: status=${response.statusCode}, body=${response.body}");

      if (response.statusCode == 200) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Email sent successfully!')),
          );
        }
        if (useVoiceInput) {
          await _flutterTts.speak("Email sent successfully!");
        }

        // Delete draft if this is a draft email
        if (widget.draft != null && widget.draft!['_id'] != null) {
          try {
            final draftId = widget.draft!['_id'];
            print("Attempting to delete draft: _id=$draftId, user=${widget.email}");
            final deleteUrl = Uri.parse('$DELETE_DRAFT_ENDPOINT/$draftId?email=${Uri.encodeComponent(widget.email)}');
            final deleteResponse = await http.delete(
              deleteUrl,
              headers: {'Content-Type': 'application/json'},
            );

            print("Delete draft response: status=${deleteResponse.statusCode}, body=${deleteResponse.body}");

            if (deleteResponse.statusCode == 200 || deleteResponse.statusCode == 204) {
              print("Draft deleted successfully: _id=$draftId");
            } else {
              String errorMessage = 'Failed to delete draft. It may still appear in the draft list.';
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(errorMessage)),
                );
              }
              if (useVoiceInput) {
                await _flutterTts.speak(errorMessage);
              }
              print("Delete draft failed: status=${deleteResponse.statusCode}, body=${deleteResponse.body}");
            }
          } catch (e) {
            String errorMessage = 'Error deleting draft: $e';
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(errorMessage)),
              );
            }
            if (useVoiceInput) {
              await _flutterTts.speak("Error deleting draft. It may still appear in the draft list.");
            }
            print("Delete draft failed: Exception: $e");
          }
        } else {
          print("Not a draft or no draft _id, skipping deletion");
        }

        setState(() {
          currentField = 'completed';
          recipientController.clear();
          subjectController.clear();
          bodyController.clear();
          attachmentName = null;
          attachmentBytes = null;
        });
        return true;
      } else {
        String errorMessage = 'Failed to send email. Please try again.';
        if (response.statusCode == 404) {
          errorMessage = 'Server endpoint not found. Please check the email service.';
        } else {
          try {
            final jsonResponse = jsonDecode(response.body);
            errorMessage = jsonResponse['error']?.toString() ?? errorMessage;
          } catch (e) {
            print("Failed to parse error response: $e, body=${response.body}");
          }
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(errorMessage)),
          );
        }
        if (useVoiceInput) {
          await _flutterTts.speak(errorMessage);
        }
        print("Send failed: Server error: $errorMessage (status=${response.statusCode})");
        return false;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send email: $e')),
        );
      }
      if (useVoiceInput) {
        await _flutterTts.speak("Failed to send email. Please try again.");
      }
      print("Send failed: Exception: $e");
      return false;
    }
  }

 Future<bool> saveDraft() async {
  setState(() => isSaving = true);
  final url = Uri.parse(SAVE_DRAFT_ENDPOINT);
  final draftData = {
    "email": widget.email,
    "recipient": recipientController.text.trim(),
    "subject": subjectController.text.trim(),
    "body": bodyController.text.trim(),
    "attachment_name": attachmentName,
    "attachment": attachmentBytes != null ? base64Encode(attachmentBytes!) : null,
  };
  if (widget.draft != null) {
    draftData["_id"] = widget.draft!['_id'];
  }
  print("Sending save draft request: ${jsonEncode(draftData)}"); // Add debugging
  try {
    final response = await http.post(
      url,
      headers: {"Content-Type": "application/json"},
      body: jsonEncode(draftData),
    );
    print("Save draft response: status=${response.statusCode}, body=${response.body}");
    if (response.statusCode == 200) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Draft saved successfully!')),
        );
      }
      if (useVoiceInput) {
        await _flutterTts.speak("Draft saved successfully!");
      }
      setState(() => isSaving = false);
      return true;
    } else {
      String errorMessage = 'Failed to save draft. Please try again.';
      if (response.statusCode == 404) {
        errorMessage = 'Server endpoint not found. Please check the draft service.';
      } else {
        try {
          final jsonResponse = jsonDecode(response.body);
          errorMessage = jsonResponse['error']?.toString() ?? errorMessage;
        } catch (e) {
          print("Failed to parse error response: $e, body=${response.body}");
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
      if (useVoiceInput) {
        await _flutterTts.speak(errorMessage);
      }
      print("Save draft failed: Server error: $errorMessage (status=${response.statusCode})");
      setState(() => isSaving = false);
      return false;
    }
  } catch (e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save draft: $e')),
      );
    }
    String ttsMessage = "Failed to save draft. Please try again.";
    if (useVoiceInput) {
      await _flutterTts.speak(ttsMessage);
    }
    print("Save draft failed: Exception: $e");
    setState(() => isSaving = false);
    return false;
  }
}

  Future<void> _selectInputMode() async {
    int attempt = 1;
    const maxAttempts = 3;
    String response = '';

    while (attempt <= maxAttempts && mounted) {
      print("Listening for input mode, attempt $attempt");
      response = await _listenWithTimeout();
      print("Input mode response: '$response'");
      response = response.trim().toLowerCase();

      if (response == 'voice') {
        setState(() {
          useVoiceInput = true;
        });
        await _flutterTts.speak("Continuing with voice commands.");
        print("Selected voice input mode");
        return;
      } else if (response == 'type') {
        setState(() {
          useVoiceInput = false;
        });
        await _flutterTts.speak("You can now type in the fields.");
        print("Selected typing mode");
        return;
      } else {
        await _flutterTts.speak("I didn't catch that. Please say voice or type clearly.");
        print("No valid response detected, retrying");
        attempt++;
      }
    }

    await _flutterTts.speak("No clear response detected. Switching to typing mode.");
    print("Defaulting to typing mode after $maxAttempts attempts");
    setState(() {
      useVoiceInput = false;
    });
  }

  Future<String> _listenWithTimeout() async {
    String response = '';
    String lastPartial = '';
    bool gotResponse = false;

    bool available = await _speech.initialize(
      onStatus: (status) => print("Speech status: $status"),
      onError: (error) {
        print("Speech error: ${error.errorMsg}");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Speech error: ${error.errorMsg}')),
          );
        }
      },
    );

    if (!available) {
      print("Speech recognition not available");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speech recognition not available. Please check microphone permissions.')),
        );
      }
      await _flutterTts.speak("Speech recognition not available. Please check microphone permissions.");
      return '';
    }

    print("Starting speech recognition");
    setState(() {
      isListening = true;
      livePreviewText = 'Say a command';
    });

    _speech.listen(
      listenMode: stt.ListenMode.dictation,
      localeId: 'en_US',
      partialResults: true,
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 5),
      onResult: (result) {
        print("Speech result: '${result.recognizedWords}', final=${result.finalResult}");
        if (result.recognizedWords.trim().isNotEmpty) {
          lastPartial = result.recognizedWords.trim();
          setState(() => livePreviewText = lastPartial);
        }
        if (result.finalResult && lastPartial.isNotEmpty) {
          response = lastPartial;
          gotResponse = true;
        }
      },
    );

    DateTime start = DateTime.now();
    while (DateTime.now().difference(start).inSeconds < 20 && !gotResponse && mounted) {
      await Future.delayed(Duration(milliseconds: 200));
    }

    await _speech.stop();
    setState(() {
      isListening = false;
      livePreviewText = '';
    });
    print("Stopped speech recognition, response: '$response'");

    if (!gotResponse && lastPartial.isNotEmpty) {
      print("Using fallback partial response: '$lastPartial'");
      response = lastPartial;
    }

    return response;
  }

  Future<bool> _listenForYesNo() async {
    String response = '';
    String lastPartial = '';
    bool gotResponse = false;

    bool available = await _speech.initialize(
      onStatus: (status) => print("Speech status: $status"),
      onError: (error) {
        print("Speech error: ${error.errorMsg}");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Speech error: ${error.errorMsg}')),
          );
        }
      },
    );

    if (!available) {
      print("Speech recognition not available");
      await _flutterTts.speak("Speech recognition not available. Assuming no.");
      return false;
    }

    setState(() => isListening = true);
    print("Listening for yes/no");

    _speech.listen(
      listenMode: stt.ListenMode.dictation,
      localeId: 'en_US',
      listenFor: const Duration(seconds: 10),
      pauseFor: const Duration(seconds: 5),
      onResult: (result) {
        print("Speech result: ${result.recognizedWords}, final=${result.finalResult}");
        if (result.recognizedWords.trim().isNotEmpty) {
          lastPartial = result.recognizedWords.trim().toLowerCase();
          setState(() => livePreviewText = lastPartial);
        }
        if (result.finalResult && lastPartial.isNotEmpty) {
          response = lastPartial;
          gotResponse = true;
        }
      },
    );

    DateTime start = DateTime.now();
    while (DateTime.now().difference(start).inSeconds < 10 && !gotResponse && mounted) {
      await Future.delayed(Duration(milliseconds: 200));
    }

    await _speech.stop();
    setState(() {
      isListening = false;
      livePreviewText = '';
    });
    print("Yes/No response: '$response'");

    if (!gotResponse && lastPartial.isNotEmpty) {
      response = lastPartial;
      gotResponse = true;
      print("Using fallback partial response: '$response'");
    }

    if (!gotResponse) {
      await _flutterTts.speak("No response detected. Assuming no.");
      print("No response detected, defaulting to no");
      return false;
    }

    print("Final yes/no response: '$response'");
    return response == 'yes';
  }

  Future<void> _listenForFieldInput(TextEditingController controller, String fieldName) async {
    bool available = await _speech.initialize(
      onStatus: (status) => print("Speech status: $status"),
      onError: (error) {
        print("Speech error: ${error.errorMsg}");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Speech error: ${error.errorMsg}')),
          );
        }
      },
    );

    if (!available) {
      await _flutterTts.speak("Speech recognition not available. Please type the $fieldName.");
      return;
    }

    setState(() {
      isListening = true;
      livePreviewText = 'Say the $fieldName';
    });

    bool gotResponse = false;
    String lastPartial = '';

    _speech.listen(
      listenMode: stt.ListenMode.dictation,
      localeId: 'en_US',
      pauseFor: const Duration(seconds: 5),
      listenFor: const Duration(seconds: 20),
      partialResults: true,
      onResult: (result) {
        if (result.recognizedWords.isNotEmpty) {
          lastPartial = result.recognizedWords.trim();
          setState(() => livePreviewText = lastPartial);
        }
        if (result.finalResult && result.confidence > 0.6) {
          controller.text = result.recognizedWords.trim();
          if (fieldName == 'recipient') {
            controller.text = controller.text.replaceAll(' ', '').toLowerCase();
          }
          print("Set $fieldName: ${controller.text}");
          gotResponse = true;
          setState(() {
            isListening = false;
            livePreviewText = '';
          });
          _speech.stop();
        }
      },
    );

    await Future.delayed(Duration(seconds: 20));
    if (isListening && !gotResponse && mounted) {
      await _speech.stop();
      setState(() {
        isListening = false;
        livePreviewText = '';
      });
      if (lastPartial.isNotEmpty) {
        controller.text = lastPartial;
        if (fieldName == 'recipient') {
          controller.text = controller.text.replaceAll(' ', '').toLowerCase();
        }
        print("Set $fieldName with partial: ${controller.text}");
      }
      if (controller.text.isEmpty) {
        await _flutterTts.speak("No $fieldName provided. Please try again.");
      }
    }
  }

  Future<bool> _handleFieldInputWithRetries({
    required TextEditingController controller,
    required String fieldName,
    required String prompt,
    bool isRecipient = false,
  }) async {
    while (mounted) {
      await _flutterTts.speak(prompt);
      await _listenForFieldInput(controller, fieldName);

      if (isRecipient && controller.text.isNotEmpty && !emailRegex.hasMatch(controller.text)) {
        await _flutterTts.speak("Invalid Gmail address. Please try again.");
        controller.clear();
        continue;
      }

      String spokenText = controller.text.isEmpty ? 'no $fieldName' : controller.text;
      await _flutterTts.speak("You said $spokenText. Say yes to confirm or no to try again.");

      int confirmationAttempts = 0;
      const maxConfirmationAttempts = 2;
      bool confirmed = false;
      bool validResponse = false;

      while (confirmationAttempts < maxConfirmationAttempts && !confirmed && mounted) {
        String response = await _listenWithTimeout();
        response = response.trim().toLowerCase();
        print("Confirmation response for $fieldName: '$response'");

        if (response == 'yes') {
          confirmed = true;
          validResponse = true;
          break;
        } else if (response == 'no') {
          validResponse = true;
          break;
        } else {
          confirmationAttempts++;
          if (confirmationAttempts < maxConfirmationAttempts) {
            await _flutterTts.speak("I didn't catch that. Please say yes or no.");
          } else {
            await _flutterTts.speak("No valid response detected after $maxConfirmationAttempts attempts. Moving to the next field.");
          }
        }
      }

      if (confirmed) {
        return true; // Input accepted, move to next field
      } else if (validResponse) {
        // User said "no", clear field and retry same field
        controller.clear();
        await _flutterTts.speak("Please try again for the $fieldName.");
        continue;
      } else {
        // No valid yes/no after max attempts, move to next field
        controller.clear();
        return false;
      }
    }
    // Fix for null return error: Return false if loop exits due to !mounted
    return false;
  }

  Future<void> _handleNewEmailFlow() async {
    if (!mounted || !useVoiceInput) return;

    await _flutterTts.speak("You are composing a new email.");

    // Recipient
    setState(() => currentField = 'recipient');
    bool recipientSuccess = await _handleFieldInputWithRetries(
      controller: recipientController,
      fieldName: 'recipient',
      prompt: 'Please say the recipient email address.',
      isRecipient: true,
    );
    if (!recipientSuccess) {
      recipientController.clear(); // Ensure cleared if moving forward
    }

    // Subject
    setState(() => currentField = 'subject');
    bool subjectSuccess = await _handleFieldInputWithRetries(
      controller: subjectController,
      fieldName: 'subject',
      prompt: 'Please say the subject of the email.',
    );
    if (!subjectSuccess) {
      subjectController.clear(); // Ensure cleared if moving forward
    }

    // Body
    setState(() => currentField = 'body');
    bool bodySuccess = await _handleFieldInputWithRetries(
      controller: bodyController,
      fieldName: 'body',
      prompt: 'Please say the body of the email.',
    );
    if (!bodySuccess) {
      bodyController.clear(); // Ensure cleared if moving forward
    }

    // Final prompt
    await _flutterTts.speak("All fields are set. Say draft to save as draft, send to send the email, or cancel to return to the previous screen.");
    await _speech.stop();
    String finalCommand = await _listenWithTimeout();
    finalCommand = finalCommand.trim().toLowerCase();
    print("Final new email command: '$finalCommand'");

    if (finalCommand == 'draft') {
      bool success = await saveDraft();
      if (success && mounted) {
        Navigator.pop(context);
      } else if (useVoiceInput && mounted) {
        await _flutterTts.speak("Draft failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleNewEmailFlow();
        } else if (mounted) {
          Navigator.pop(context);
        }
      }
    } else if (finalCommand == 'send') {
      bool success = await sendEmail();
      if (success && mounted) {
        await _flutterTts.speak("Email sent successfully!");
        recipientController.clear();
        subjectController.clear();
        bodyController.clear();
        attachmentName = null;
        Navigator.pop(context);
      } else if (useVoiceInput && mounted) {
        await _flutterTts.speak("Send failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleNewEmailFlow();
        } else if (mounted) {
          Navigator.pop(context);
        }
      }
    } else if (finalCommand == 'cancel') {
      if (mounted) {
        Navigator.pop(context);
      }
    } else {
      await _flutterTts.speak("Invalid command. Please say draft, send, or cancel.");
      await _handleNewEmailFlow();
    }
  }

  Future<void> _handleDraftFlow() async {
    if (!mounted || !useVoiceInput) return;

    await _flutterTts.speak("You are editing a saved draft.");

    // Recipient
    String recipient = recipientController.text.isNotEmpty ? recipientController.text : "no recipient";
    await _flutterTts.speak("The recipient field contains: $recipient. Do you want to edit the recipient? Say yes or no.");
    bool editRecipient = await _listenForYesNo();
    if (editRecipient) {
      await _flutterTts.speak("Please say the recipient email address.");
      await _listenForFieldInput(recipientController, 'recipient');
      if (!emailRegex.hasMatch(recipientController.text)) {
        await _flutterTts.speak("Invalid Gmail address. Please try again.");
        recipientController.clear();
        await _handleDraftFlow();
        return;
      }
      await _flutterTts.speak("You said ${recipientController.text}. Say yes to confirm or no to try again.");
      bool confirmed = await _listenForYesNo();
      if (!confirmed) {
        recipientController.clear();
        await _handleDraftFlow();
        return;
      }
    }

    // Subject
    String subject = subjectController.text.isNotEmpty ? subjectController.text : "no subject";
    await _flutterTts.speak("The subject field contains: $subject. Do you want to edit the subject? Say yes or no.");
    bool editSubject = await _listenForYesNo();
    if (editSubject) {
      await _flutterTts.speak("Please say the new subject.");
      await _listenForFieldInput(subjectController, 'subject');
      await _flutterTts.speak("You said ${subjectController.text}. Say yes to confirm or no to try again.");
      bool confirmed = await _listenForYesNo();
      if (!confirmed) {
        subjectController.clear();
        await _handleDraftFlow();
        return;
      }
    }

    // Body
    String body = bodyController.text.isNotEmpty ? bodyController.text : "no body";
    await _flutterTts.speak("The body field contains: $body. Do you want to edit the body? Say yes or no.");
    bool editBody = await _listenForYesNo();
    if (editBody) {
      await _flutterTts.speak("Please say the new body.");
      await _listenForFieldInput(bodyController, 'body');
      await _flutterTts.speak("You said ${bodyController.text}. Say yes to confirm or no to try again.");
      bool confirmed = await _listenForYesNo();
      if (!confirmed) {
        bodyController.clear();
        await _handleDraftFlow();
        return;
      }
    }

    // Final prompt
    await _flutterTts.speak("All fields are set. Say draft to save as draft, send to send the email, or cancel to return to the drafts screen.");
    await _speech.stop();
    String finalCommand = await _listenWithTimeout();
    finalCommand = finalCommand.trim().toLowerCase();

    if (finalCommand == 'draft') {
      bool success = await saveDraft();
      if (success && mounted) {
        Navigator.pop(context, {
          '_id': widget.draft?['_id'],
          'recipient': recipientController.text,
          'subject': subjectController.text,
          'body': bodyController.text,
          'attachment_name': attachmentName,
          'timestamp': widget.draft?['timestamp'] ?? DateTime.now().toIso8601String(),
        });
      } else if (useVoiceInput && mounted) {
        await _flutterTts.speak("Draft failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleDraftFlow();
        } else if (mounted) {
          Navigator.pop(context);
        }
      }
    } else if (finalCommand == 'send') {
      bool success = await sendEmail();
      if (success && mounted) {
        await _flutterTts.speak("Email sent successfully!");
        // Clear fields to avoid showing empty screen
        recipientController.clear();
        subjectController.clear();
        bodyController.clear();
        attachmentName = null;
        // Navigate back to DraftsScreen
        Navigator.pop(context, {
          '_id': widget.draft?['_id'],
          'sent': true,
        });
      } else if (useVoiceInput && mounted) {
        await _flutterTts.speak("Send failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleDraftFlow();
        } else if (mounted) {
          Navigator.pop(context);
        }
      }
    } else if (finalCommand == 'cancel') {
      if (mounted) {
        Navigator.pop(context);
      }
    } else {
      await _flutterTts.speak("Invalid command. Please say draft, send, or cancel.");
      await _handleDraftFlow();
    }
  }

  Future<void> _handleForwardFlow(Map<String, dynamic> args) async {
    final originalEmail = args;

    await _flutterTts.speak("You are in the Compose Email screen for forwarding an email. Please say the recipient email address.");
    await _listenForFieldInput(recipientController, 'recipient');

    if (!emailRegex.hasMatch(recipientController.text)) {
      await _flutterTts.speak("Invalid Gmail address. Please try again.");
      recipientController.clear();
      await _handleForwardFlow(args);
      return;
    }

    await _flutterTts.speak("You said ${recipientController.text}. Say yes to confirm or no to try again.");
    bool confirmed = await _listenForYesNo();
    if (!confirmed) {
      recipientController.clear();
      await _handleForwardFlow(args);
      return;
    }

    await _flutterTts.speak("The subject is already filled as: ${subjectController.text}. Do you want to edit the subject? Say yes or no.");
    bool editSubject = await _listenForYesNo();
    if (editSubject) {
      await _flutterTts.speak("Please say the new subject.");
      await _listenForFieldInput(subjectController, 'subject');
    }

    await _flutterTts.speak("The body is set with the original message quoted. Do you want to edit the body? Say yes or no.");
    bool editBody = await _listenForYesNo();
    if (editBody) {
      await _flutterTts.speak("Please say the new body.");
      await _listenForFieldInput(bodyController, 'body');
    }

    await _flutterTts.speak("All fields are set. Say draft to save as draft, send to send the email, or cancel to return to the email details.");
    await _speech.stop();
    String finalCommand = await _listenWithTimeout();
    finalCommand = finalCommand.trim().toLowerCase();
    print("Final forward command: '$finalCommand'");

    if (finalCommand == 'draft') {
      bool success = await saveDraft();
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
      if (!success && useVoiceInput && mounted) {
        await _flutterTts.speak("Draft failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleForwardFlow(args);
        }
      }
    } else if (finalCommand == 'send') {
      bool success = await sendEmail();
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
      if (!success && useVoiceInput && mounted) {
        await _flutterTts.speak("Send failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleForwardFlow(args);
        }
      }
    } else if (finalCommand == 'cancel') {
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
    } else {
      await _flutterTts.speak("Invalid command. Please say draft, send, or cancel.");
      await _handleForwardFlow(args);
    }
  }

  Future<void> _handleReplyFlow(Map<String, dynamic> args) async {
    final originalEmail = args;

    await _flutterTts.speak("You are in the Compose Email screen for replying to an email. The recipient is set to ${recipientController.text}. Say yes to confirm or no to enter a different address.");
    bool confirmed = await _listenForYesNo();
    if (!confirmed) {
      await _flutterTts.speak("Please say the recipient email address.");
      await _listenForFieldInput(recipientController, 'recipient');
      if (!emailRegex.hasMatch(recipientController.text)) {
        await _flutterTts.speak("Invalid Gmail address. Please try again.");
        recipientController.clear();
        await _handleReplyFlow(args);
        return;
      }
      await _flutterTts.speak("You said ${recipientController.text}. Say yes to confirm or no to try again.");
      confirmed = await _listenForYesNo();
      if (!confirmed) {
        recipientController.clear();
        await _handleReplyFlow(args);
        return;
      }
    }

    await _flutterTts.speak("The subject is set to: ${subjectController.text}. Do you want to edit the subject? Say yes or no.");
    bool editSubject = await _listenForYesNo();
    if (editSubject) {
      await _flutterTts.speak("Please say the new subject.");
      await _listenForFieldInput(subjectController, 'subject');
    }

    await _flutterTts.speak("The body is set with the original message quoted. Do you want to edit the body? Say yes or no.");
    bool editBody = await _listenForYesNo();
    if (editBody) {
      await _flutterTts.speak("Please say the new body. The original message will be kept quoted.");
      String originalQuotedBody = '\n\n> ${originalEmail['body'] ?? ''}';
      await _listenForFieldInput(bodyController, 'body');
      if (bodyController.text.isNotEmpty) {
        bodyController.text = '${bodyController.text}$originalQuotedBody';
      } else {
        bodyController.text = originalQuotedBody;
      }
    }

    await _flutterTts.speak("All fields are set. Say draft to save as draft, send to send the email, or cancel to return to the email details.");
    await _speech.stop();
    String finalCommand = await _listenWithTimeout();
    finalCommand = finalCommand.trim().toLowerCase();
    print("Final reply command: '$finalCommand'");

    if (finalCommand == 'draft') {
      bool success = await saveDraft();
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
      if (!success && useVoiceInput && mounted) {
        await _flutterTts.speak("Draft failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleReplyFlow(args);
        }
      }
    } else if (finalCommand == 'send') {
      bool success = await sendEmail();
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
      if (!success && useVoiceInput && mounted) {
        await _flutterTts.speak("Send failed. Say retry to try again or cancel to return.");
        await _speech.stop();
        String retryCommand = await _listenWithTimeout();
        if (retryCommand.trim().toLowerCase() == 'retry') {
          await _handleReplyFlow(args);
        }
      }
    } else if (finalCommand == 'cancel') {
      if (mounted) {
        Navigator.pop(context, {'continue': true, 'emailData': originalEmail});
      }
    } else {
      await _flutterTts.speak("Invalid command. Please say draft, send, or cancel.");
      await _handleReplyFlow(args);
    }
  }

  Future<void> toggleListening({String? specificField}) async {
    if (!mounted) return;

    if (!useVoiceInput) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Typing mode active. Use the text fields to input data.')),
        );
      }
      await _flutterTts.speak("Typing mode active. Please type in the fields.");
      return;
    }

    if (isListening) {
      await _speech.stop();
      setState(() {
        isListening = false;
        livePreviewText = '';
        lastFinalText = '';
      });
      await _flutterTts.speak("Stopped listening.");
      return;
    }

    bool available = await _speech.initialize(
      onStatus: (status) {
        print("Speech status: $status");
        if (status == 'done' || status == 'notListening') {
          setState(() => isListening = false);
        }
      },
      onError: (error) {
        print("Speech error: ${error.errorMsg}");
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Speech error: ${error.errorMsg}')),
          );
          setState(() => isListening = false);
          _flutterTts.speak("Speech recognition error. Please try again.");
        }
      },
    );

    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speech recognition not available')),
        );
      }
      await _flutterTts.speak("Speech recognition not available.");
      return;
    }

    final field = specificField ?? currentField;
    TextEditingController controller;
    switch (field) {
      case 'recipient':
        controller = recipientController;
        break;
      case 'subject':
        controller = subjectController;
        break;
      case 'body':
        controller = bodyController;
        break;
      default:
        print("Invalid field: $field");
        await _flutterTts.speak("Invalid field. Please try again.");
        return;
    }

    setState(() {
      isListening = true;
      focusedFieldAtStart = field;
      lastFinalText = '';
      livePreviewText = 'Say the $field';
    });

    await _flutterTts.speak("Listening for $field field.");

    String input = await _listenWithTimeout();
    if (!mounted) return;

    setState(() {
      isListening = false;
      livePreviewText = '';
    });

    if (input.isEmpty) {
      await _flutterTts.speak("No input detected. Please try again.");
      await toggleListening(specificField: field);
      return;
    }

    String newText = input.trim();
    if (newText == lastFinalText) {
      await _flutterTts.speak("Repeated input. Please say a new value.");
      await toggleListening(specificField: field);
      return;
    }

    lastFinalText = newText;

    if (field == 'recipient') {
      newText = newText.replaceAll(' ', '').toLowerCase();
      if (!emailRegex.hasMatch(newText)) {
        await _flutterTts.speak("Incorrect email format. Please enter a valid Gmail address.");
        print("Invalid email format: '$newText'");
        setState(() {
          recipientController.clear();
        });
        await toggleListening(specificField: 'recipient');
        return;
      }
    }

    setState(() {
      controller.text = newText;
      controller.selection = TextSelection.fromPosition(
        TextPosition(offset: controller.text.length),
      );
    });

    await _flutterTts.speak("You said: $newText. Say yes to confirm or no to try again.");
    bool confirmed = await _listenForYesNo();
    print("Confirmation response for $field: confirmed=$confirmed");

    if (!confirmed) {
      setState(() {
        controller.clear();
      });
      await _flutterTts.speak("Please try again.");
      await toggleListening(specificField: field);
      return;
    }

    // Advance to the next field for new email flow
    if (widget.draft == null && ModalRoute.of(context)?.settings.arguments == null) {
      if (field == 'recipient') {
        setState(() => currentField = 'subject');
        await _handleNewEmailFlow();
      } else if (field == 'subject') {
        setState(() => currentField = 'body');
        await _handleNewEmailFlow();
      } else if (field == 'body') {
        setState(() => currentField = 'completed');
        await _handleNewEmailFlow();
      }
    }
  }

  Future<void> pickFile() async {
    print("pickFile called");
  }

  Widget buildTextField(TextEditingController controller, String label, {int maxLines = 1, required String field}) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        child: TextField(
          controller: controller,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            border: InputBorder.none,
            labelText: label,
            labelStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            suffixText: useVoiceInput && field == currentField ? livePreviewText : null,
          ),
          maxLines: maxLines,
          onTap: () {
            if (!useVoiceInput) {
              setState(() {
                controller.selection = TextSelection.fromPosition(
                  TextPosition(offset: controller.text.length),
                );
              });
              return;
            }
            setState(() {
              if (currentField != field) {
                currentField = field;
                focusedFieldAtStart = field;
                lastFinalText = '';
              }
              controller.selection = TextSelection.fromPosition(
                TextPosition(offset: controller.text.length),
              );
            });
            if (!isListening) {
              _flutterTts.speak("You are now editing the $field field.");
              toggleListening();
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    print("Widget rebuilt: currentField=$currentField, useVoiceInput=$useVoiceInput");
    return Scaffold(
      backgroundColor: Colors.grey[200],
      appBar: AppBar(
        title: const Text('Compose Email', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.blue[500],
        actions: [
          IconButton(icon: const Icon(Icons.save), onPressed: saveDraft),
        ],
      ),
      resizeToAvoidBottomInset: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            buildTextField(recipientController, 'Recipient', field: 'recipient'),
            buildTextField(subjectController, 'Subject', field: 'subject'),
            buildTextField(bodyController, 'Body', maxLines: 10, field: 'body'),
            ElevatedButton.icon(
              onPressed: pickFile,
              icon: const Icon(Icons.attach_file, color: Colors.black),
              label: const Text('Attach File', style: TextStyle(fontSize: 18, color: Colors.black)),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber[200]),
            ),
            if (attachmentName != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('File selected: $attachmentName', style: const TextStyle(fontSize: 16, color: Colors.green)),
              ),
            const SizedBox(height: 20),
            Wrap(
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
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: !useVoiceInput
                      ? () async {
                          setState(() {
                            useVoiceInput = true;
                            currentField = 'recipient';
                            focusedFieldAtStart = 'recipient';
                            lastFinalText = '';
                          });
                          await _flutterTts.speak("Switched to voice input mode. Starting with recipient field.");
                          await _handleNewEmailFlow();
                        }
                      : null,
                  icon: const Icon(Icons.mic, size: 28),
                  label: const Text('Switch to Voice Input', style: TextStyle(fontSize: 18)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: !useVoiceInput ? Colors.blue[300] : Colors.grey[400],
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: sendEmail,
                  icon: const Icon(Icons.send, size: 28),
                  label: const Text('Send Email', style: TextStyle(fontSize: 18)),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green[400]),
                ),
                ElevatedButton.icon(
                  onPressed: saveDraft,
                  icon: const Icon(Icons.save, size: 28),
                  label: const Text('Save as Draft', style: TextStyle(fontSize: 18)),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.orange[300]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    print("Disposing ComposeEmailScreen");
    if (isListening) _speech.stop();
    recipientController.dispose();
    subjectController.dispose();
    bodyController.dispose();
    _flutterTts.stop();
    super.dispose();
  }
}