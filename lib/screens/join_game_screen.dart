import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import 'lobby_screen.dart';
import '../utils/responsive_helper.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class JoinGameScreen extends StatefulWidget {
  final String userName;
  const JoinGameScreen({super.key, required this.userName});

  @override
  State<JoinGameScreen> createState() => _JoinGameScreenState();
}

class _JoinGameScreenState extends State<JoinGameScreen> {
  String _currentLang = 'en'; // Por defecto
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();
  final FirestoreService _firestoreService = FirestoreService();
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadLanguage();
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _currentLang = prefs.getString('language') ?? 'en';
    });
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _joinGame() async {
    if (_formKey.currentState!.validate()) {
      setState(() => _isLoading = true);
      final gameCode = _codeController.text.trim();

      try {
        final result = await _firestoreService.joinGame(
          gameCode,
          widget.userName,
        );
        if (!mounted) return;

        if (result.isSuccess && result.gameId != null) {
          final gameId = result.gameId!;
          await _firestoreService.getGameStream(gameId).first;
          if (!mounted) return;

          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => LobbyScreen(
                gameId: gameId,
                isCreator: false,
                userName: widget.userName,
              ),
            ),
          );
        } else {
          setState(() => _isLoading = false);
          _showErrorSnackBar(
            Translations.getText(_errorKeyFor(result.status), _currentLang),
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _isLoading = false);
        _showErrorSnackBar(Translations.getText('error_server', _currentLang));
      }
    }
  }

  String _errorKeyFor(JoinGameStatus status) {
    switch (status) {
      case JoinGameStatus.full:
        return 'error_room_full';
      case JoinGameStatus.alreadyStarted:
        return 'error_game_started';
      case JoinGameStatus.alreadyFinished:
        return 'error_game_finished';
      case JoinGameStatus.nameTaken:
        return 'error_name_taken';
      case JoinGameStatus.invalidName:
        return 'error_invalid_name';
      case JoinGameStatus.hostOutdated:
        return 'error_host_outdated';
      case JoinGameStatus.clientOutdated:
        return 'error_client_outdated';
      case JoinGameStatus.notFound:
      case JoinGameStatus.joined:
        return 'error_invalid_code';
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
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

  @override
  Widget build(BuildContext context) {
    final bool compact = ResponsiveHelper(context).isCompact;
    return Scaffold(
      backgroundColor: const Color(0xFF0F1219),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Image.asset(
          'assets/logo.png',
          height: compact ? 34 : 40,
          fit: BoxFit.contain,
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      // BOTÓN FIJO EN LA PARTE INFERIOR
      bottomNavigationBar: _isLoading
          ? null
          : Container(
              padding: EdgeInsets.only(
                left: compact ? 16 : 30,
                right: compact ? 16 : 30,
                bottom:
                    MediaQuery.of(context).padding.bottom + (compact ? 12 : 20),
                top: compact ? 6 : 10,
              ),
              color: const Color(0xFF0F1219),
              child: SizedBox(
                width: double.infinity,
                height: compact ? 50 : 60,
                child: ElevatedButton(
                  onPressed: _joinGame,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange.shade700,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(compact ? 18 : 20),
                    ),
                    elevation: 0,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      Translations.getText('btn_enter_room', _currentLang),
                      style: TextStyle(
                        fontSize: compact ? 15 : 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: compact ? 1.0 : 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          color: Color(0xFF0F1219),
          image: DecorationImage(
            image: AssetImage('assets/zenba_pattern.png'), // La teva imatge
            repeat: ImageRepeat.repeat, // Això fa l'efecte mosaic/pattern
            scale: 2.0,
            opacity: 0.05,
          ),
        ),
        child: _isLoading ? _buildLoadingView() : _buildJoinView(compact),
      ),
    );
  }

  Widget _buildLoadingView() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(color: Colors.cyanAccent),
          const SizedBox(height: 25),
          Text(
            Translations.getText('searching_room', _currentLang),
            style: TextStyle(
              color: Colors.cyanAccent.withValues(alpha: 0.8),
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJoinView(bool compact) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 30),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: compact ? 24 : 40),
              Text(
                Translations.getText('join_title', _currentLang),
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: compact ? 24 : 28,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                Translations.getText('join_subtitle', _currentLang),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              SizedBox(height: compact ? 24 : 40),
              Text(
                Translations.getText('join_label_code', _currentLang),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.4),
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                height: compact ? 80 : 100,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(compact ? 20 : 24),
                  border: Border.all(color: Colors.white10),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: TextFormField(
                        controller: _codeController,
                        maxLength: 6,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.cyanAccent,
                          fontSize: compact ? 34 : 42,
                          fontWeight: FontWeight.w900,
                          letterSpacing: compact ? 6 : 8,
                        ),
                        onChanged: (val) => setState(() {}),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: "000000",
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                          counterText: "",
                          contentPadding: EdgeInsets.zero,
                        ),
                        validator: (value) =>
                            (value == null || value.length != 6) ? "" : null,
                      ),
                    ),
                    Positioned(
                      right: compact ? 14 : 20,
                      bottom: compact ? 8 : 12,
                      child: Text(
                        "${_codeController.text.length}/6",
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.3),
                          fontWeight: FontWeight.bold,
                          fontSize: compact ? 11 : 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: compact ? 12 : 20),
            ],
          ),
        ),
      ),
    );
  }
}
