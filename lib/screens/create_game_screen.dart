import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import 'lobby_screen.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CreateGameScreen extends StatefulWidget {
  final String userName;
  const CreateGameScreen({super.key, required this.userName});

  @override
  State<CreateGameScreen> createState() => _CreateGameScreenState();
}

class _CreateGameScreenState extends State<CreateGameScreen> {
  String _currentLang = 'en'; // Por defecto
  final FirestoreService _firestoreService = FirestoreService();
  int _numberOfQuestions = 10;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadLanguage();
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _currentLang = prefs.getString('language') ?? 'en';
    });
  }

  final Map<int, bool> _selectedCategories = {
    0: true,
    1: true,
    2: true,
    3: true,
  };

  void _createGame() async {
    List<int> categoriesToFetch = _selectedCategories.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .toList();

    if (categoriesToFetch.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Translations.getText('error_category', _currentLang),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.pinkAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      String gameId = await _firestoreService.createGame(
        _numberOfQuestions,
        widget.userName,
        categoriesToFetch,
      );

      if (!mounted) return;
      await _firestoreService.getGameStream(gameId).first;
      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => LobbyScreen(
            gameId: gameId,
            isCreator: true,
            userName: widget.userName,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Error al crear partida: $e',
            style: TextStyle(
              fontWeight: FontWeight.bold, // Esta línea aplica la negrita
            ),
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final Map<int, String> categoryNames = {
      0: Translations.getText('cat_general', _currentLang),
      1: Translations.getText('cat_world', _currentLang),
      2: Translations.getText('cat_entert', _currentLang),
      3: Translations.getText('cat_sports', _currentLang),
    };
    return Scaffold(
      backgroundColor: const Color(0xFF0F1219),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        // CAMBIO: Ahora mostramos el logo en lugar de "NUEVA PARTIDA"
        title: Image.asset('assets/logo.png', height: 40, fit: BoxFit.contain),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      bottomNavigationBar: _isLoading
          ? null
          : Container(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                bottom:
                    MediaQuery.of(context).padding.bottom +
                    20, // Ajuste para gestos/botones sistema
                top: 10,
              ),
              decoration: const BoxDecoration(
                color: Color(
                  0xFF0F1219,
                ), // Fondo sólido para que no se vea el scroll por debajo
              ),
              child: Container(
                width: double.infinity,
                height: 60,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.orange.shade900.withValues(alpha: 0.4),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _createGame,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange.shade700,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    elevation: 0,
                  ),
                  child: Text(
                    Translations.getText('btn_create_room', _currentLang),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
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
        child: _isLoading ? _buildLoadingView() : _buildFormView(categoryNames),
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
            Translations.getText('loading_room', _currentLang),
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

  Widget _buildFormView(Map<int, String> categoryNames) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Bienvenida
            Text(
              Translations.getText('create_title', _currentLang),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 28,
              ),
            ),
            const SizedBox(height: 30),

            // SECCIÓN 1: NÚMERO DE PREGUNTAS (Ahora arriba)
            _buildSectionTitle(
              Translations.getText('num_questions', _currentLang),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                children: [
                  Text(
                    "$_numberOfQuestions",
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w900,
                      color: Colors.cyanAccent,
                    ),
                  ),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: Colors.cyanAccent,
                      inactiveTrackColor: Colors.white10,
                      thumbColor: Colors.white,
                      overlayColor: Colors.cyanAccent.withValues(alpha: 0.2),
                      valueIndicatorColor: Colors.pinkAccent,
                      valueIndicatorTextStyle: const TextStyle(
                        color: Colors.white,
                      ),
                    ),
                    child: Slider(
                      value: _numberOfQuestions.toDouble(),
                      min: 5,
                      max: 50,
                      divisions: 45,
                      label: "$_numberOfQuestions",
                      onChanged: (val) =>
                          setState(() => _numberOfQuestions = val.round()),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 35),

            // SECCIÓN 2: CATEGORÍAS (Ahora abajo)
            _buildSectionTitle(
              Translations.getText('categories', _currentLang),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                children: categoryNames.entries.map((entry) {
                  bool isSelected = _selectedCategories[entry.key] ?? false;
                  return CheckboxListTile(
                    title: Text(
                      entry.value,
                      style: TextStyle(
                        color: isSelected ? Colors.white : Colors.white38,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    value: isSelected,
                    activeColor: Colors.cyanAccent,
                    checkColor: Colors.black,
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    onChanged: (bool? value) {
                      setState(() {
                        _selectedCategories[entry.key] = value ?? false;
                      });
                    },
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.4),
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 2,
        ),
      ),
    );
  }
}
