import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'package:app_links/app_links.dart';
import 'dart:async';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:local_auth/local_auth.dart';
import 'constants.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final FocusNode _emailFocus = FocusNode();
  FlutterTts? _tts;
  final SpeechToText _speech = SpeechToText();
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _isLoading = false;
  bool _showEmailField = false;
  bool _isListening = false;
  bool _isAuthenticatingWithBiometric = false;
  bool _biometricSupported = false;
  List<String> _availableEmails = [];
  final _storage = const FlutterSecureStorage();
  StreamSubscription<Uri>? _linkSubscription;
  String? _currentEmail;
  final AppLinks _appLinks = AppLinks();

  // Use localhost for both web and Android (with adb reverse)
  static const String BASE_URL = 'http://localhost:5000';

  @override
  void initState() {
    super.initState();
    _initTts();
    _initSpeech();
    _checkBiometricSupport();
    _initDeepLinkListener();
    _loadAvailableEmails();
    // Defer _tryAutoLogin to avoid accessing context too early
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryAutoLogin();
    });
  }

  Future<void> _initTts() async {
    if (!kIsWeb) {
      _tts = FlutterTts();
      await _tts!.setLanguage('en-US');
      await _tts!.setSpeechRate(0.5);
    }
  }

  Future<void> _initSpeech() async {
    await _speech.initialize();
  }

  Future<void> _speak(String text) async {
    // Defer ScaffoldMessenger usage to ensure context is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!kIsWeb) {
        _tts?.speak(text);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(text)),
        );
      }
    });
  }

  Future<void> _checkBiometricSupport() async {
    if (kIsWeb) return;
    try {
      bool canCheckBiometrics = await _localAuth.canCheckBiometrics;
      bool hasBiometrics = await _localAuth.isDeviceSupported();
      setState(() {
        _biometricSupported = canCheckBiometrics && hasBiometrics;
      });
      print('Biometric support: $_biometricSupported');
    } catch (e) {
      print('Error checking biometric support: $e');
      setState(() {
        _biometricSupported = false;
      });
    }
  }

  Future<void> _authenticateWithBiometrics() async {
    if (!_biometricSupported || kIsWeb) {
      await _speak('Biometric authentication is not supported on this device.');
      setState(() {
        _showEmailField = true;
        _isLoading = false;
      });
      return;
    }

    try {
      setState(() {
        _isLoading = true;
        _isAuthenticatingWithBiometric = true;
      });

      bool authenticated = await _localAuth.authenticate(
        localizedReason: 'Please authenticate with your fingerprint to log in',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );

      if (authenticated) {
        String? email = await _storage.read(key: 'last_email');
        print('Biometric auth: last_email=$email');
        if (email != null) {
          bool success = await _checkLogin(email);
          if (!success) {
            await _speak('Fingerprint authentication failed. Please sign in with Google.');
            setState(() {
              _showEmailField = true;
            });
          }
        } else {
          print('Fingerprint login failed: No last_email found');
          await _speak('No saved credentials found. Please enter an email and sign in.');
          setState(() {
            _showEmailField = true;
          });
        }
      } else {
        print('Fingerprint auth failed: User canceled or failed');
        await _speak('Fingerprint authentication failed. Please try again or sign in.');
        setState(() {
          _showEmailField = true;
        });
      }
    } catch (e) {
      print('Fingerprint auth error: $e');
      await _speak('Error during fingerprint authentication: $e. Please sign in.');
      setState(() {
        _showEmailField = true;
      });
    } finally {
      setState(() {
        _isLoading = false;
        _isAuthenticatingWithBiometric = false;
      });
    }
  }

  Future<void> _initDeepLinkListener() async {
    print('Initializing deep link listener');
    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null && mounted) {
        print('Initial deep link: $initialUri');
        final recentlyLoggedOut = await _storage.read(key: 'recently_logged_out');
        if (recentlyLoggedOut == 'true') {
          print('Ignoring initial deep link due to recent logout: $initialUri');
          return;
        }
        await _handleDeepLink(initialUri);
      }

      _linkSubscription = _appLinks.uriLinkStream.listen(
        (Uri? uri) async {
          if (uri != null && mounted) {
            final recentlyLoggedOut = await _storage.read(key: 'recently_logged_out');
            if (recentlyLoggedOut == 'true') {
              print('Ignoring deep link due to recent logout: $uri');
              return;
            }
            print('Received deep link: $uri');
            await _handleDeepLink(uri);
          }
        },
        onError: (err) {
          print('Deep link error: $err');
          if (mounted && !kIsWeb) {
            _speak('Error handling deep link: $err');
          }
        },
      );
    } catch (e) {
      print('Deep link listener initialization error: $e');
      if (mounted && !kIsWeb) {
        _speak('Error initializing deep link listener: $e');
      }
    }
  }

  Future<void> _handleDeepLink(Uri uri) async {
    print('Handling deep link: $uri');
    try {
      String? email = uri.queryParameters['email'];
      String? accessToken = uri.queryParameters['access_token'];
      print('Deep link params: email=$email, access_token=$accessToken');
      if (email != null && accessToken != null) {
        await _storage.write(key: 'access_token_$email', value: accessToken);
        await _storage.write(key: 'last_email', value: email);
        bool isValid = await _validateToken(email, accessToken);
        print('Token validation for $email: $isValid');
        if (isValid) {
          setState(() {
            _currentEmail = email;
            _isLoading = false;
          });
          if (!kIsWeb) {
            await _speak('Logged in successfully as $email. Welcome to SpeakPost!');
          }
          Navigator.pushReplacementNamed(context, '/home', arguments: email);
        } else {
          if (!kIsWeb) {
            await _speak('Invalid credentials received. Please sign in again.');
          }
          setState(() {
            _showEmailField = true;
            _isLoading = false;
          });
          await _loadAvailableEmails();
        }
      } else {
        print('Invalid deep link: $uri');
        if (!kIsWeb) {
          await _speak('Invalid login attempt. Please try again.');
        }
        setState(() {
          _showEmailField = true;
          _isLoading = false;
        });
        await _loadAvailableEmails();
      }
    } catch (e) {
      print('Deep link error: $e');
      if (!kIsWeb) {
        await _speak('Error handling login: $e');
      }
      setState(() {
        _showEmailField = true;
        _isLoading = false;
      });
      await _loadAvailableEmails();
    }
  }

  Future<void> _loadAvailableEmails() async {
    try {
      final response = await http.get(Uri.parse('$BASE_URL/get_users'));
      print('get_users response: ${response.body}');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['status'] == 'success') {
          setState(() {
            _availableEmails = List<String>.from(data['emails']);
          });
        }
      }
    } catch (e) {
      print('Error loading available emails: $e');
      if (!kIsWeb) {
        await _speak('Error loading available emails.');
      }
    }
  }

  Future<bool> _refreshAccessToken(String email) async {
    try {
      final response = await http.post(
        Uri.parse('$BASE_URL/refresh_token'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      );
      print('refresh_token response: ${response.body}');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        await _storage.write(key: 'access_token_$email', value: data['access_token']);
        return true;
      }
      return false;
    } catch (e) {
      print('Refresh token error: $e');
      return false;
    }
  }

  Future<bool> _validateToken(String email, String accessToken) async {
    try {
      final response = await http.get(
        Uri.parse('$BASE_URL/check_login?email=${Uri.encodeComponent(email)}'),
        headers: {'Authorization': 'Bearer $accessToken'},
      );
      print('check_login response: ${response.statusCode}, ${response.body}');
      return response.statusCode == 200 && jsonDecode(response.body)['status'] == 'success';
    } catch (e) {
      print('Error validating token: $e');
      return false;
    }
  }

  Future<void> _tryAutoLogin() async {
    print('Starting _tryAutoLogin, kIsWeb: $kIsWeb');
    if (!kIsWeb) {
      await _speak('Checking for saved login credentials.');
    }
    setState(() {
      _isLoading = true;
    });
    try {
      final recentlyLoggedOut = await _storage.read(key: 'recently_logged_out');
      if (recentlyLoggedOut == 'true') {
        print('Recently logged out, skipping auto-login');
        await _storage.delete(key: 'recently_logged_out');
        setState(() {
          _showEmailField = true;
          _isLoading = false;
        });
        if (!kIsWeb) {
          await _speak('Please select or enter your email to sign in.');
        }
        _linkSubscription?.cancel();
        _linkSubscription = null;
        await _loadAvailableEmails();
        return;
      }

      final lastEmail = await _storage.read(key: 'last_email');
      print('Last email from storage: $lastEmail');
      if (lastEmail != null) {
        final accessToken = await _storage.read(key: 'access_token_$lastEmail');
        print('Access token for $lastEmail: $accessToken');
        if (accessToken != null) {
          bool isValid = await _validateToken(lastEmail, accessToken);
          print('Token validation for $lastEmail: $isValid');
          if (isValid) {
            print('Valid token found, auto-logging in');
            setState(() {
              _currentEmail = lastEmail;
              _isLoading = false;
            });
            if (!kIsWeb) {
              await _speak('Logged in successfully as $lastEmail.');
            }
            Navigator.pushReplacementNamed(context, '/home', arguments: lastEmail);
            return;
          }
        }
      }

      print('No valid credentials found, showing email field');
      if (!kIsWeb) {
        await _speak('No saved credentials found. Please sign in.');
      }
      setState(() {
        _showEmailField = true;
        _isLoading = false;
      });
      await _loadAvailableEmails();
    } catch (e) {
      print('Auto-login error: $e');
      if (!kIsWeb) {
        await _speak('Auto-login failed. Please sign in.');
      }
      setState(() {
        _showEmailField = true;
        _isLoading = false;
      });
      await _loadAvailableEmails();
    }
  }

  Future<void> _signIn(String email) async {
  print('Starting _signIn for $email');
  setState(() {
    _isLoading = true;
  });
  try {
    final authUrl = '$BASE_URL/auth/login?email=${Uri.encodeComponent(email)}';
    print('Launching auth URL: $authUrl');
    if (await canLaunchUrl(Uri.parse(authUrl))) {
      await launchUrl(Uri.parse(authUrl), mode: LaunchMode.externalApplication);
    } else {
      print('Cannot launch auth URL: $authUrl');
      if (!kIsWeb) {
        await _speak('Unable to start login process.');
      }
      setState(() {
        _isLoading = false;
      });
    }
  } catch (e) {
    print('Sign-in error: $e');
    if (!kIsWeb) {
      await _speak('Error signing in: $e');
    }
    setState(() {
      _isLoading = false;
    });
  }
}

  Future<void> _signOut() async {
    print('Starting _signOut in LoginScreen');
    try {
      String? email = await _storage.read(key: 'last_email');
      print('Current email: $email');
      if (email != null) {
        String? accessToken = await _storage.read(key: 'access_token_$email');
        if (accessToken != null) {
          final response = await http.post(
            Uri.parse('$BASE_URL/sign_out'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode({'email': email}),
          );
          print('sign_out response: ${response.statusCode}, ${response.body}');
          if (response.statusCode != 200) {
            print('Failed to sign out on backend: ${response.body}');
            if (!kIsWeb) {
              await _speak('Error signing out on server. Please try again.');
            }
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error signing out on server')),
            );
            return;
          }
        }
      }

      await _storage.deleteAll();
      await _storage.write(key: 'recently_logged_out', value: 'true');
      print('Cleared FlutterSecureStorage: ${await _storage.readAll()}');
      if (!kIsWeb) {
        await _speak('Signed out successfully. Please sign in again.');
      }
      setState(() {
        _showEmailField = true;
        _emailController.clear();
        _availableEmails.clear();
        _currentEmail = null;
        _isLoading = false;
      });
      await _loadAvailableEmails();
      print('Navigating to /');
      Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
    } catch (e) {
      print('Sign-out error: $e');
      if (!kIsWeb) {
        await _speak('Error signing out: $e');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error signing out: $e')),
      );
    }
  }

  Future<void> _listenForEmail() async {
    if (!_isListening) {
      bool available = await _speech.initialize();
      if (available) {
        setState(() => _isListening = true);
        await _speak('Please speak your email address.');
        _speech.listen(
          onResult: (result) {
            setState(() {
              _emailController.text = result.recognizedWords;
              _isListening = false;
            });
            if (result.finalResult) {
              _checkLogin(_emailController.text);
            }
          },
        );
      }
    } else {
      setState(() => _isListening = false);
      _speech.stop();
    }
  }

  Future<bool> _checkLogin(String email) async {
    if (email.isEmpty) {
      if (!kIsWeb) {
        await _speak('Please enter an email address.');
      }
      return false;
    }
    setState(() {
      _isLoading = true;
    });
    try {
      final accessToken = await _storage.read(key: 'access_token_$email');
      if (accessToken != null) {
        bool isValid = false;
        if (_biometricSupported && !kIsWeb) {
          bool authenticated = await _localAuth.authenticate(
            localizedReason: 'Please authenticate with your fingerprint to log in as $email',
            options: const AuthenticationOptions(
              biometricOnly: true,
              stickyAuth: true,
            ),
          );
          if (authenticated) {
            isValid = await _validateToken(email, accessToken);
          }
        } else {
          isValid = await _validateToken(email, accessToken);
        }
        print('Token validation for $email: $isValid');
        if (isValid) {
          await _storage.write(key: 'last_email', value: email);
          setState(() {
            _currentEmail = email;
            _isLoading = false;
          });
          if (!kIsWeb) {
            await _speak('Login successful as $email. Welcome to SpeakPost!');
          }
          Navigator.pushReplacementNamed(context, '/home', arguments: email);
          return true;
        }
      }
      if (!kIsWeb) {
        await _speak('No valid credentials found for $email. Please sign in with Google.');
      }
      await _signIn(email);
      return false;
    } catch (e) {
      print('Error checking login: $e');
      if (!kIsWeb) {
        await _speak('Error verifying login: $e. Please sign in with Google.');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error verifying login: $e')),
        );
      }
      setState(() {
        _isLoading = false;
        _showEmailField = true;
      });
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      body: Column(
        children: [
          Container(
            height: screenHeight * 0.4,
            width: double.infinity,
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('assets/images/email7.png'),
                fit: BoxFit.cover,
              ),
            ),
            child: Container(
              color: Colors.black.withOpacity(0.5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Semantics(
                    label: 'SpeakPost Logo',
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 80,
                      height: 80,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    label: 'SpeakPost App Title',
                    child: Text(
                      'SpeakPost',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                        color: Color.fromARGB(255, 237, 240, 240),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Semantics(
                      label: 'SpeakPost is a voice-based email app offering seamless communication with voice commands.',
                      child: Text(
                        '"Your Voice, Your Mail, Simplified..!!\nSpeakPost is a voice-based email app offering seamless communication. With voice commands, Experience the future with SpeakPost!"',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: screenWidth > 600 ? 18 : 14,
                          color: const Color.fromARGB(255, 226, 230, 232),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Container(
                  width: screenWidth > 600 ? screenWidth * 0.25 : double.infinity,
                  decoration: BoxDecoration(
                    color: const Color.fromARGB(213, 206, 230, 235),
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 10,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: 'Login Section',
                          child: Text(
                            'Login',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_showEmailField)
                          Column(
                            children: [
                              DropdownButton<String>(
                                value: _emailController.text.isNotEmpty ? _emailController.text : null,
                                hint: const Text('Select or speak an email'),
                                isExpanded: true,
                                items: _availableEmails.map((email) {
                                  return DropdownMenuItem<String>(
                                    value: email,
                                    child: Text(email),
                                  );
                                }).toList(),
                                onChanged: (value) {
                                  setState(() {
                                    _emailController.text = value ?? '';
                                  });
                                },
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Semantics(
                                      label: 'Email input field',
                                      hint: 'Enter or speak your email address',
                                      focused: _emailFocus.hasFocus,
                                      child: TextField(
                                        controller: _emailController,
                                        focusNode: _emailFocus,
                                        decoration: const InputDecoration(
                                          labelText: 'Enter your email',
                                          hintText: 'Enter or speak your email address',
                                          border: OutlineInputBorder(),
                                        ),
                                        keyboardType: TextInputType.emailAddress,
                                        style: const TextStyle(fontSize: 16),
                                        onSubmitted: (_) => _checkLogin(_emailController.text),
                                      ),
                                    ),
                                  ),
                                  Semantics(
                                    label: 'Speak your email address',
                                    child: IconButton(
                                      icon: Icon(_isListening ? Icons.mic : Icons.mic_none),
                                      onPressed: _listenForEmail,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Semantics(
                                label: 'Login Button',
                                child: ElevatedButton(
                                  onPressed: () => _checkLogin(_emailController.text),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blue,
                                    minimumSize: const Size(double.infinity, 50),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text(
                                    'Login',
                                    style: TextStyle(fontSize: 16),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        if (_showEmailField) const SizedBox(height: 20),
                        _isLoading || _isAuthenticatingWithBiometric
                            ? const CircularProgressIndicator(
                                semanticsLabel: 'Loading',
                              )
                            : Column(
                                children: [
                                  if (_biometricSupported && !kIsWeb)
                                    Semantics(
                                      label: 'Sign in with Fingerprint Button',
                                      child: ElevatedButton(
                                        onPressed: _authenticateWithBiometrics,
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          minimumSize: const Size(double.infinity, 50),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                        ),
                                        child: const Text(
                                          'Sign in with Fingerprint',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                      ),
                                    ),
                                  if (_biometricSupported && !kIsWeb) const SizedBox(height: 10),
                                  Semantics(
                                    label: 'Sign in with Google Button',
                                    child: ElevatedButton(
                                      onPressed: () => _signIn(_emailController.text),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.teal,
                                        minimumSize: const Size(double.infinity, 50),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text(
                                        'Sign in with Google',
                                        style: TextStyle(fontSize: 16),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Semantics(
                                    label: 'Sign Out Button',
                                    child: ElevatedButton(
                                      onPressed: _signOut,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.red,
                                        minimumSize: const Size(double.infinity, 50),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: const Text(
                                        'Sign Out',
                                        style: TextStyle(fontSize: 16),
                                      ),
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
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocus.dispose();
    _tts?.stop();
    _linkSubscription?.cancel();
    super.dispose();
  }
}