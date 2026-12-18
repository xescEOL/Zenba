import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import 'lobby_screen.dart';
import '../utils/responsive_helper.dart';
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
  int _targetPoints = 100;
  bool _byPoints = false;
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
        winCondition: _byPoints ? 'points' : 'questions',
        targetPoints: _byPoints ? _targetPoints : null,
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
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool compact = ResponsiveHelper(context).isCompact;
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
        title: Image.asset(
          'assets/logo.png',
          height: compact ? 34 : 40,
          fit: BoxFit.contain,
        ),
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
                left: compact ? 16 : 24,
                right: compact ? 16 : 24,
                bottom:
                    MediaQuery.of(context).padding.bottom + (compact ? 12 : 20),
                top: compact ? 6 : 10,
              ),
              decoration: const BoxDecoration(color: Color(0xFF0F1219)),
              child: SizedBox(
                width: double.infinity,
                height: compact ? 50 : 60,
                child: ElevatedButton(
                  onPressed: _createGame,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF57C00),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(compact ? 20 : 24),
                    ),
                    elevation: 0,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      Translations.getText('btn_create_room', _currentLang),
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
            image: AssetImage('assets/zenba_pattern.png'),
            repeat: ImageRepeat.repeat,
            scale: 2.0,
            opacity: 0.05,
          ),
        ),
        child: _isLoading
            ? _buildLoadingView()
            : _buildFormView(categoryNames, compact),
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

  Widget _buildFormView(Map<int, String> categoryNames, bool compact) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 24,
          vertical: compact ? 8 : 14,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Translations.getText('create_title', _currentLang),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: compact ? 24 : 28,
              ),
            ),
            SizedBox(height: compact ? 10 : 14),
            _buildVictoryCard(compact),
            SizedBox(height: compact ? 12 : 18),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                Translations.getText('categories', _currentLang),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            SizedBox(height: compact ? 8 : 10),
            _buildCategoryGrid(categoryNames, compact),
            SizedBox(height: compact ? 8 : 12),
          ],
        ),
      ),
    );
  }

  Widget _buildVictoryCard(bool compact) {
    final bool isPoints = _byPoints;
    final int minValue = isPoints ? 50 : 5;
    final int maxValue = isPoints ? 1500 : 50;
    final int displayValue = isPoints ? _targetPoints : _numberOfQuestions;
    final int divisions = isPoints ? 29 : 45;
    final String hint = isPoints
        ? Translations.getText(
            'points_end_hint',
            _currentLang,
          ).replaceAll('{points}', '$_targetPoints')
        : Translations.getText(
            'questions_end_hint',
            _currentLang,
          ).replaceAll('{count}', '$_numberOfQuestions');

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 10 : 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.08),
            Colors.white.withValues(alpha: 0.03),
          ],
        ),
        borderRadius: BorderRadius.circular(compact ? 18 : 22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        children: [
          Text(
            Translations.getText('victory_method', _currentLang),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: compact ? 10 : 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
          SizedBox(height: compact ? 5 : 7),
          Container(
            height: compact ? 38 : 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFF0D141B),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildMethodButton(
                    selected: !isPoints,
                    icon: Icons.help_outline_rounded,
                    label: Translations.getText(
                      'victory_by_questions',
                      _currentLang,
                    ),
                    compact: compact,
                    onTap: () => setState(() => _byPoints = false),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _buildMethodButton(
                    selected: isPoints,
                    icon: Icons.star_border_rounded,
                    label: Translations.getText(
                      'victory_by_points',
                      _currentLang,
                    ),
                    compact: compact,
                    onTap: () => setState(() => _byPoints = true),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: compact ? 6 : 8),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          SizedBox(height: compact ? 6 : 8),
          Text(
            Translations.getText(
              isPoints ? 'points_target_label' : 'num_questions',
              _currentLang,
            ),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: compact ? 10 : 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          SizedBox(height: compact ? 0 : 2),
          Text(
            '$displayValue',
            style: TextStyle(
              color: const Color(0xFF1FC8E3),
              fontSize: compact ? 30 : 38,
              fontWeight: FontWeight.w900,
              height: 1.1,
            ),
          ),
          SizedBox(height: compact ? 0 : 2),
          Row(
            children: [
              Text(
                '$minValue',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Expanded(
                child: SizedBox(
                  height: compact ? 32 : 38,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: const Color(0xFF1FC8E3),
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.15),
                      thumbColor: Colors.white,
                      overlayColor: const Color(
                        0xFF1FC8E3,
                      ).withValues(alpha: 0.2),
                      trackHeight: compact ? 4 : 5,
                      thumbShape: RoundSliderThumbShape(
                        enabledThumbRadius: compact ? 7 : 9,
                      ),
                      overlayShape: RoundSliderOverlayShape(
                        overlayRadius: compact ? 14 : 18,
                      ),
                      showValueIndicator: ShowValueIndicator.never,
                    ),
                    child: Slider(
                      value: displayValue.toDouble(),
                      min: minValue.toDouble(),
                      max: maxValue.toDouble(),
                      divisions: divisions,
                      onChanged: (val) {
                        setState(() {
                          if (isPoints) {
                            _targetPoints =
                                ((val / 50).round() * 50).clamp(50, 1500);
                          } else {
                            _numberOfQuestions = val.round().clamp(5, 50);
                          }
                        });
                      },
                    ),
                  ),
                ),
              ),
              Text(
                '$maxValue',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 2 : 4),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: compact ? 10 : 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMethodButton({
    required bool selected,
    required IconData icon,
    required String label,
    required bool compact,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF11B4D4) : Colors.transparent,
            borderRadius: BorderRadius.circular(compact ? 10 : 12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: const Color(0xFF11B4D4).withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: compact ? 16 : 18,
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.55),
              ),
              SizedBox(width: compact ? 4 : 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.55),
                      fontSize: compact ? 11 : 13,
                      fontWeight: selected
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryGrid(Map<int, String> categoryNames, bool compact) {
    const Map<int, Color> colors = {
      0: Color(0xFFF5A623),
      1: Color(0xFF4FD18B),
      2: Color(0xFF3B9CFF),
      3: Color(0xFFF25555),
    };
    const Map<int, IconData> icons = {
      0: Icons.lightbulb_outline,
      1: Icons.public,
      2: Icons.movie_outlined,
      3: Icons.sports_soccer,
    };
    final double gap = compact ? 10 : 14;

    Widget buildRow(int left, int right) {
      return Row(
        children: [
          Expanded(
            child: _buildCategoryCard(
              left,
              categoryNames[left]!,
              colors[left]!,
              icons[left]!,
              compact,
            ),
          ),
          SizedBox(width: gap),
          Expanded(
            child: _buildCategoryCard(
              right,
              categoryNames[right]!,
              colors[right]!,
              icons[right]!,
              compact,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        buildRow(0, 1),
        SizedBox(height: gap),
        buildRow(2, 3),
      ],
    );
  }

  Widget _buildCategoryCard(
    int key,
    String name,
    Color color,
    IconData icon,
    bool compact,
  ) {
    final bool selected = _selectedCategories[key] ?? false;
    final double cardHeight = compact ? 76 : 104;
    final double radius = compact ? 14 : 18;

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? color.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.03),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(
            color: selected
                ? color.withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.12),
            width: selected ? 1.8 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedCategories[key] = !selected;
            });
          },
          child: SizedBox(
            height: cardHeight,
            child: Padding(
              padding: EdgeInsets.all(compact ? 10 : 14),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: Icon(
                      icon,
                      color: selected
                          ? color
                          : color.withValues(alpha: 0.45),
                      size: compact ? 24 : 32,
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      width: compact ? 20 : 24,
                      height: compact ? 20 : 24,
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.cyanAccent
                            : Colors.transparent,
                        shape: BoxShape.circle,
                        border: selected
                            ? null
                            : Border.all(
                                color: Colors.white.withValues(alpha: 0.25),
                                width: 1.5,
                              ),
                      ),
                      child: selected
                          ? Icon(
                              Icons.check_rounded,
                              size: compact ? 14 : 16,
                              color: Colors.black,
                            )
                          : null,
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          name,
                          maxLines: 1,
                          style: TextStyle(
                            color: selected
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.45),
                            fontSize: compact ? 13 : 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
