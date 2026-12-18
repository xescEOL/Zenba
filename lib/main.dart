import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:zenba/screens/history_screen.dart';
import 'screens/create_game_screen.dart';
import 'screens/join_game_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/game_screen.dart';
import 'services/firestore_service.dart';
import 'utils/app_version.dart';
import 'utils/host_exit_dialog.dart';
import 'utils/responsive_helper.dart';
import 'utils/translations.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zenba',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F1219),
          brightness: Brightness.dark,
        ),
      ),
      home: const MainMenuScreen(),
    );
  }
}

class MainMenuScreen extends StatefulWidget {
  const MainMenuScreen({super.key});

  @override
  State<MainMenuScreen> createState() => _MainMenuScreenState();
}

class _MainMenuScreenState extends State<MainMenuScreen> {
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocusNode = FocusNode();
  bool _isCheckingSession = true;
  String _currentLang = 'en'; // Idioma per defecte

  @override
  void initState() {
    super.initState();
    _initSettings();
  }

  @override
  void dispose() {
    _nameFocusNode.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _initSettings() async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Lògica d'idioma
    String? savedLang = prefs.getString('language');
    if (savedLang == null) {
      // Primer cop: detectem idioma del dispositiu
      String deviceLang = Platform.localeName.split(
        '_',
      )[0]; // ex: "es" de "es_ES"
      if (Translations.languages.contains(deviceLang)) {
        savedLang = deviceLang;
      } else {
        savedLang = 'en';
      }
      await prefs.setString('language', savedLang);
    }

    if (!mounted) return;
    setState(() => _currentLang = savedLang!);

    // 2. Carregar dades de sessió (el teu codi original)
    _nameController.text = prefs.getString('userName') ?? '';

    String? savedGameId = prefs.getString('currentGameId');
    String? savedUser = prefs.getString('currentUserName');

    if (savedGameId != null && savedUser != null) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('games')
            .doc(savedGameId)
            .get()
            .timeout(const Duration(seconds: 8));
        if (!mounted) return;

        if (doc.exists) {
          final data = doc.data() as Map<String, dynamic>;
          final String status = (data['status'] as String?) ?? 'waiting';
          final bool isCreator = data['creator'] == savedUser;
          final String hostVersion = (data['appVersion'] as String?) ?? '0.0.0';
          final int versionComparison = compareAppVersions(
            kAppVersion,
            hostVersion,
          );
          if (status != 'finished' && versionComparison != 0) {
            final String messageKey = versionComparison > 0
                ? 'error_host_outdated'
                : 'error_client_outdated';
            if (versionComparison > 0) {
              await prefs.remove('currentGameId');
              await prefs.remove('currentUserName');
            }
            if (!mounted) return;
            setState(() => _isCheckingSession = false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    Translations.getText(messageKey, _currentLang),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  backgroundColor: Colors.pinkAccent,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            });
            return;
          }
          setState(() => _isCheckingSession = false);
          _showReconnectionDialog(savedGameId, savedUser, isCreator, status);
          return;
        } else {
          await prefs.remove('currentGameId');
          await prefs.remove('currentUserName');
        }
      } catch (e) {
        debugPrint('No s\'ha pogut comprovar la partida desada: $e');
        // Mantenim les dades locals per intentar-ho de nou en un altre inici.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                Translations.getText('session_check_error', _currentLang),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              backgroundColor: Colors.pinkAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        });
      }
    }
    if (!mounted) return;
    setState(() => _isCheckingSession = false);
  }

  // --- POPUP D'IDIOMES ---
  void _showLanguageSelector() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E2433),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          Translations.getText('lang_title', _currentLang),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color.fromARGB(255, 255, 255, 255),
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildLangOption('English', 'en'),
                _buildLangOption('Español', 'es'),
                _buildLangOption('Français', 'fr'),
                _buildLangOption('Deutsch', 'de'),
                _buildLangOption('Italiano', 'it'),
                _buildLangOption('Português', 'pt'),
                _buildLangOption('Català', 'ca'),
                _buildLangOption('中文', 'zh'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLangOption(String label, String code) {
    bool isSelected = _currentLang == code;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text(
        label,
        style: TextStyle(color: isSelected ? Colors.cyanAccent : Colors.white),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle, color: Colors.cyanAccent)
          : null,
      onTap: () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('language', code);
        if (!mounted) return;
        setState(() => _currentLang = code);
        Navigator.pop(context);
      },
    );
  }

  void _showReconnectionDialog(
    String gameId,
    String user,
    bool isCreator,
    String status,
  ) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E2433),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          Translations.getText('dialog_title', _currentLang),
          style: const TextStyle(
            color: Colors.cyanAccent,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          Translations.getText('dialog_body', _currentLang),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final fs = FirestoreService();
              try {
                if (isCreator && status != 'finished') {
                  final action = await showHostExitDialog(
                    context,
                    currentLang: _currentLang,
                  );
                  if (action == null || !context.mounted) return;
                  if (action == HostExitAction.deleteGame) {
                    await fs.deleteGame(gameId);
                    await fs.clearLocalGame();
                  } else {
                    final newHost = await fs.transferHostRandom(
                      gameId,
                      currentHostName: user,
                    );
                    if (newHost == null) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            Translations.getText(
                              'host_transfer_no_players',
                              _currentLang,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                      return;
                    }
                    await fs.clearLocalGame();
                  }
                } else {
                  await fs.leaveGame(
                    gameId,
                    user,
                    isCreator,
                    gameFinished: status == 'finished',
                  );
                }
                if (!context.mounted) return;
                Navigator.pop(context);
              } catch (e) {
                debugPrint('Error al sortir de la partida: $e');
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      Translations.getText('error_server', _currentLang),
                    ),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: Text(
              Translations.getText('dialog_no', _currentLang),
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent),
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => status == 'waiting'
                      ? LobbyScreen(
                          gameId: gameId,
                          isCreator: isCreator,
                          userName: user,
                        )
                      : GameScreen(
                          gameId: gameId,
                          userName: user,
                          isCreator: isCreator,
                        ),
                ),
              );
            },
            child: Text(
              Translations.getText('dialog_yes', _currentLang),
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('userName', name);
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingSession) {
      return const Scaffold(
        backgroundColor: Color(0xFF0F1219),
        body: Center(
          child: CircularProgressIndicator(color: Colors.cyanAccent),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F1219),
      resizeToAvoidBottomInset: false,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          color: Color(0xFF0F1219),
          image: DecorationImage(
            image: AssetImage('assets/zenba_pattern.png'),
            repeat: ImageRepeat.repeat,
            scale: 2.0,
            opacity: 0.05,
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final rh = ResponsiveHelper(context, constraints: constraints);
              final bool compact = rh.isCompact;
              final double horizontal = compact ? 24 : 40;
              final double logoHeight = compact ? 84 : 120;
              final double inputHeight = compact ? 54 : 60;
              final double buttonHeight = compact ? 52 : 60;
              final double smallButtonSize = compact ? 48 : 56;

              return Column(
                children: [
                  // --- BOTÓ D'IDIOMA (TOP RIGHT) ---
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: compact ? 14 : 20,
                        top: compact ? 2 : 10,
                      ),
                      child: IconButton(
                        icon: Icon(
                          Icons.language_rounded,
                          color: const Color.fromARGB(255, 141, 141, 141),
                          size: compact ? 24 : 28,
                        ),
                        onPressed: _showLanguageSelector,
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        return SingleChildScrollView(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontal,
                            vertical: compact ? 4 : 8,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: box.maxHeight,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Image.asset(
                                    'assets/logo.png',
                                    height: logoHeight,
                                  ),
                                  SizedBox(height: compact ? 18 : 50),
                                  _buildNameInput(
                                    height: inputHeight,
                                    compact: compact,
                                  ),
                                  SizedBox(height: compact ? 16 : 40),
                                  _buildMainButton(
                                    text: Translations.getText(
                                      'btn_create',
                                      _currentLang,
                                    ),
                                    icon: Icons.add_rounded,
                                    color: Colors.orange.shade700,
                                    height: buttonHeight,
                                    compact: compact,
                                    onPressed: () => _navigateTo(
                                      context,
                                      (name) =>
                                          CreateGameScreen(userName: name),
                                    ),
                                  ),
                                  SizedBox(height: compact ? 10 : 16),
                                  _buildMainButton(
                                    text: Translations.getText(
                                      'btn_join',
                                      _currentLang,
                                    ),
                                    icon: Icons.qr_code_scanner_rounded,
                                    color: Colors.white.withValues(alpha: 0.05),
                                    isOutlined: true,
                                    height: buttonHeight,
                                    compact: compact,
                                    onPressed: () => _navigateTo(
                                      context,
                                      (name) => JoinGameScreen(userName: name),
                                    ),
                                  ),
                                  SizedBox(height: compact ? 14 : 30),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _buildSmallButton(
                                        icon: Icons.history_rounded,
                                        label: Translations.getText(
                                          'label_history',
                                          _currentLang,
                                        ),
                                        size: smallButtonSize,
                                        compact: compact,
                                        onPressed: () => _navigateTo(
                                          context,
                                          (name) => HistoryScreen(
                                            userName: name,
                                            userId:
                                                FirebaseAuth
                                                    .instance
                                                    .currentUser
                                                    ?.uid ??
                                                "",
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: compact ? 28 : 40),
                                      _buildSmallButton(
                                        icon: Icons.power_settings_new_rounded,
                                        label: Translations.getText(
                                          'label_exit',
                                          _currentLang,
                                        ),
                                        size: smallButtonSize,
                                        compact: compact,
                                        color: Colors.redAccent.withValues(
                                          alpha: 0.2,
                                        ),
                                        iconColor: Colors.redAccent,
                                        onPressed: () => exit(0),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  _buildFooter(compact: compact),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNameInput({required double height, required bool compact}) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(compact ? 18 : 20),
        border: Border.all(color: Colors.white10),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          TextField(
            controller: _nameController,
            focusNode: _nameFocusNode,
            textAlign: TextAlign.center,
            maxLength: 15,
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 16 : 18,
              fontWeight: FontWeight.bold,
            ),
            onTapOutside: (_) => _nameFocusNode.unfocus(),
            onChanged: (value) => _saveName(value),
            decoration: InputDecoration(
              counterText: "",
              hintText: Translations.getText('hint_name', _currentLang),
              hintStyle: TextStyle(
                color: Colors.white.withValues(alpha: 0.2),
                fontSize: compact ? 12 : 14,
                letterSpacing: compact ? 1.2 : 2,
              ),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: compact ? 40 : 50,
              ),
            ),
          ),
          Positioned(
            right: compact ? 12 : 15,
            child: Icon(
              Icons.edit_rounded,
              color: Colors.white.withValues(alpha: 0.3),
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainButton({
    required String text,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
    required double height,
    required bool compact,
    bool isOutlined = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: compact ? 20 : 24),
        label: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.w900,
            letterSpacing: compact ? 1.0 : 1.5,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: isOutlined ? Colors.transparent : color,
          foregroundColor: Colors.white,
          elevation: isOutlined ? 0 : 8,
          shadowColor: color.withValues(alpha: 0.5),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(compact ? 18 : 20),
            side: isOutlined
                ? const BorderSide(color: Colors.white10)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _buildSmallButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required double size,
    required bool compact,
    Color? color,
    Color? iconColor,
  }) {
    return Column(
      children: [
        IconButton.filled(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: color ?? Colors.white.withValues(alpha: 0.05),
            fixedSize: Size(size, size),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(compact ? 16 : 18),
            ),
          ),
          icon: Icon(
            icon,
            color: iconColor ?? Colors.cyanAccent,
            size: compact ? 20 : 24,
          ),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          label.toUpperCase(),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.4),
            fontSize: compact ? 9 : 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }

  Widget _buildFooter({required bool compact}) {
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 8 : 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset('assets/logo.png', height: compact ? 14 : 18),
          SizedBox(width: compact ? 6 : 8),
          Text(
            "© 2025 RUMBA STUDIOS. ALL RIGHTS RESERVED.",
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.3),
              fontSize: compact ? 8 : 9,
              letterSpacing: 0.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  void _navigateTo(
    BuildContext context,
    Widget Function(String) screenBuilder,
  ) {
    final nombre = _nameController.text.trim();
    if (nombre.isNotEmpty) {
      if (nombre.contains('/') || nombre == '.' || nombre == '..') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Translations.getText('error_invalid_name', _currentLang),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            backgroundColor: Colors.pinkAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      _nameFocusNode.unfocus();
      FocusScope.of(context).unfocus();
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => screenBuilder(nombre)),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Translations.getText('snack_error', _currentLang),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.pinkAccent,
          behavior: SnackBarBehavior.floating,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          margin: EdgeInsets.zero,
        ),
      );
    }
  }
}
