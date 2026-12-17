import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import '../questions_data.dart';
import '../utils/host_exit_dialog.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Clase helper para responsive design
class ResponsiveHelper {
  late final Size _screenSize;

  ResponsiveHelper(BuildContext context) {
    _screenSize = MediaQuery.of(context).size;
  }

  // Getters básicos
  double get width => _screenSize.width;
  double get height => _screenSize.height;

  // Responsive scaling basado en ancho de pantalla
  // Base: 375px (iPhone SE/8)
  double scale(double size) {
    return size * (width / 375);
  }

  // Responsive spacing
  double spacing(double base) => scale(base);

  // Tamaños de fuente responsivos
  double fontSize(double base) {
    return scale(base).clamp(base * 0.8, base * 1.3);
  }

  // Padding responsivo
  EdgeInsets padding({
    double? all,
    double? horizontal,
    double? vertical,
    double? left,
    double? right,
    double? top,
    double? bottom,
  }) {
    return EdgeInsets.only(
      left: scale(left ?? horizontal ?? all ?? 0),
      right: scale(right ?? horizontal ?? all ?? 0),
      top: scale(top ?? vertical ?? all ?? 0),
      bottom: scale(bottom ?? vertical ?? all ?? 0),
    );
  }
}

class GameScreen extends StatefulWidget {
  final String gameId;
  final String userName;
  final bool isCreator;

  const GameScreen({
    super.key,
    required this.gameId,
    required this.userName,
    required this.isCreator,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  String _currentLang = 'en';
  final FirestoreService _fs = FirestoreService();
  final ScrollController _leaderboardController = ScrollController();
  late Stream<DocumentSnapshot> _gameStream;
  late Stream<DocumentSnapshot> _myPlayerStream;

  Timer? _countdownTimer;
  Timer? _answerTimer;
  Timer? _presenceTimer;
  int _localSeconds = 0;
  int _answerSeconds = 20;
  dynamic _lastTimestamp;
  bool _isFinished = false;
  bool _isHost = false;
  String _hostName = '';
  bool _cleanupHandled = false;
  bool _allowPop = false;
  bool _dialogOpen = false;
  bool _checkingHost = false;
  int? _submittedIndex;

  double _selectedValue = 0.0;
  List<double> _currentWheelValues = [];
  FixedExtentScrollController? _scrollController;
  int _lastInitializedIndex = -2;

  // Variables para comodines
  bool _wildcard5050Active = false;
  List<double> _fourOptions = [];
  double? _selectedOption;
  bool _wildcardSecondChanceActive = false;
  bool _wildcardSkipActive = false;
  int? _skippedQuestionIndex;

  @override
  void initState() {
    super.initState();
    _isHost = widget.isCreator;
    _loadLanguage();
    _gameStream = _fs.getGameStream(widget.gameId);
    _myPlayerStream = FirebaseFirestore.instance
        .collection('games')
        .doc(widget.gameId)
        .collection('players')
        .doc(widget.userName)
        .snapshots();
    _startPresence();
  }

  void _startPresence() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sendHeartbeat();
    });
    _presenceTimer = Timer.periodic(FirestoreService.heartbeatInterval, (_) {
      _sendHeartbeat();
      _checkHostInactive();
    });
  }

  Future<void> _sendHeartbeat() async {
    await _fs.touchPlayer(widget.gameId, widget.userName);
  }

  Future<void> _checkHostInactive() async {
    if (_checkingHost || _cleanupHandled) return;
    final host = _hostName;
    if (host.isEmpty || host == widget.userName) return;
    _checkingHost = true;
    try {
      await _fs.transferHostIfInactive(
        widget.gameId,
        hostName: host,
        requesterName: widget.userName,
      );
    } finally {
      _checkingHost = false;
    }
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _currentLang = prefs.getString('language') ?? 'en';
    });
  }

  String _formatValue(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }

  void _showResultPopup(
    double userValue,
    double correctValue,
    String units,
    int pointsWon,
  ) {
    OverlayEntry? overlayEntry;
    overlayEntry = OverlayEntry(
      builder: (context) {
        final rh = ResponsiveHelper(context);
        return Material(
          color: Colors.black.withValues(alpha: 0.8),
          child: Center(
            child: Container(
              margin: rh.padding(horizontal: 30),
              padding: rh.padding(all: 25),
              decoration: BoxDecoration(
                color: const Color(0xFF1A1F2B),
                borderRadius: BorderRadius.circular(rh.scale(24)),
                border: Border.all(
                  color: Colors.cyanAccent.withValues(alpha: 0.5),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.cyanAccent.withValues(alpha: 0.2),
                    blurRadius: 20,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    Translations.getText('game_result', _currentLang),
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: rh.fontSize(24),
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                  SizedBox(height: rh.spacing(25)),
                  Text(
                    "${Translations.getText('game_your_ans', _currentLang)} ${_formatValue(userValue)} $units",
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: rh.fontSize(16),
                    ),
                  ),
                  SizedBox(height: rh.spacing(10)),
                  Text(
                    "${Translations.getText('game_correct_ans', _currentLang)} ${_formatValue(correctValue)} $units",
                    style: TextStyle(
                      color: Colors.greenAccent,
                      fontSize: rh.fontSize(18),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: rh.spacing(30)),
                  Text(
                    "$pointsWon ${Translations.getText('game_points', _currentLang)}",
                    style: TextStyle(
                      color: pointsWon == 20
                          ? Colors.amberAccent
                          : Colors.white,
                      fontSize: rh.fontSize(36),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (pointsWon == 20)
                    Padding(
                      padding: EdgeInsets.only(top: rh.spacing(8)),
                      child: Text(
                        Translations.getText('game_max_score', _currentLang),
                        style: TextStyle(
                          color: Colors.amberAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: rh.fontSize(12),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context).insert(overlayEntry);
    Future.delayed(const Duration(seconds: 5), () {
      overlayEntry?.remove();
    });
  }

  Future<void> _showPointsPreview(
    double userValue,
    double correctValue,
    double variant,
    String units,
  ) async {
    final int pointsWon = FirestoreService.calculatePoints(
      userValue,
      correctValue,
      variant,
    );

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        final rh = ResponsiveHelper(context);
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1F2B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(rh.scale(24)),
          ),
          title: Row(
            children: [
              Icon(Icons.preview, color: Colors.amber, size: rh.scale(28)),
              SizedBox(width: rh.spacing(10)),
              Expanded(
                child: Text(
                  Translations.getText('wildcard_preview', _currentLang),
                  style: TextStyle(
                    color: Colors.amber,
                    fontWeight: FontWeight.bold,
                    fontSize: rh.fontSize(20),
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Translations.getText('your_selection', _currentLang),
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: rh.fontSize(14),
                ),
              ),
              SizedBox(height: rh.spacing(10)),
              Text(
                "${_formatValue(userValue)} $units",
                style: TextStyle(
                  color: Colors.cyanAccent,
                  fontSize: rh.fontSize(32),
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(height: rh.spacing(20)),
              Container(
                padding: rh.padding(all: 16),
                decoration: BoxDecoration(
                  color: pointsWon >= 10
                      ? Colors.green.withValues(alpha: 0.2)
                      : Colors.orange.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(rh.scale(12)),
                  border: Border.all(
                    color: pointsWon >= 10 ? Colors.green : Colors.orange,
                    width: 2,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      Translations.getText(
                        'points_you_would_get',
                        _currentLang,
                      ),
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: rh.fontSize(14),
                      ),
                    ),
                    SizedBox(height: rh.spacing(8)),
                    Text(
                      "$pointsWon ${Translations.getText('game_points', _currentLang)}",
                      style: TextStyle(
                        color: pointsWon >= 10 ? Colors.green : Colors.orange,
                        fontSize: rh.fontSize(36),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: rh.spacing(15)),
              Text(
                Translations.getText('change_answer_hint', _currentLang),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: rh.fontSize(12),
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber,
                  foregroundColor: Colors.black,
                  padding: rh.padding(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(rh.scale(12)),
                  ),
                ),
                onPressed: () => Navigator.pop(context),
                child: Text(
                  Translations.getText('close', _currentLang),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: rh.fontSize(16),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showCategorySelector(
    int currentIndex,
    List<dynamic> currentOrder,
  ) async {
    _answerTimer?.cancel();

    final Map<int, Map<String, dynamic>> categoryConfig = {
      0: {
        "text": Translations.getText('cat_general', _currentLang),
        "color": Colors.orange,
        "icon": Icons.lightbulb_outline,
      },
      1: {
        "text": Translations.getText('cat_world', _currentLang),
        "color": Colors.green,
        "icon": Icons.public,
      },
      2: {
        "text": Translations.getText('cat_entert', _currentLang),
        "color": Colors.blue,
        "icon": Icons.movie_outlined,
      },
      3: {
        "text": Translations.getText('cat_sports', _currentLang),
        "color": Colors.red,
        "icon": Icons.sports_soccer,
      },
    };

    int? selectedCategory = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final rh = ResponsiveHelper(context);
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1F2B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(rh.scale(24)),
          ),
          title: Row(
            children: [
              Icon(Icons.skip_next, color: Colors.teal, size: rh.scale(28)),
              SizedBox(width: rh.spacing(10)),
              Expanded(
                child: Text(
                  Translations.getText('select_category', _currentLang),
                  style: TextStyle(
                    color: Colors.teal,
                    fontWeight: FontWeight.bold,
                    fontSize: rh.fontSize(18),
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: categoryConfig.entries.map((entry) {
              return Container(
                margin: EdgeInsets.only(bottom: rh.spacing(12)),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.pop(context, entry.key),
                    borderRadius: BorderRadius.circular(rh.scale(12)),
                    child: Container(
                      padding: rh.padding(all: 16),
                      decoration: BoxDecoration(
                        color: (entry.value["color"] as Color).withValues(
                          alpha: 0.1,
                        ),
                        borderRadius: BorderRadius.circular(rh.scale(12)),
                        border: Border.all(
                          color: (entry.value["color"] as Color).withValues(
                            alpha: 0.5,
                          ),
                          width: 2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            entry.value["icon"] as IconData,
                            color: entry.value["color"] as Color,
                            size: rh.scale(32),
                          ),
                          SizedBox(width: rh.spacing(16)),
                          Expanded(
                            child: Text(
                              entry.value["text"] as String,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: rh.fontSize(16),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios,
                            color: entry.value["color"] as Color,
                            size: rh.scale(16),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );

    if (selectedCategory != null) {
      List<int> categoryQuestions = [];
      for (int i = 0; i < localQuestions.length; i++) {
        if (localQuestions[i].category == selectedCategory) {
          categoryQuestions.add(i);
        }
      }

      categoryQuestions.removeWhere((idx) => currentOrder.contains(idx));

      if (categoryQuestions.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                Translations.getText('no_questions_available', _currentLang),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );

          final Question currentQuestion =
              localQuestions[currentOrder[currentIndex]];
          _startAnswerTimer(currentIndex, currentQuestion);
        }
        return;
      }

      categoryQuestions.shuffle();
      int newQuestionIndex = categoryQuestions.first;

      if (mounted) {
        setState(() {
          _skippedQuestionIndex = newQuestionIndex;
          _lastInitializedIndex = -2;
          _wildcard5050Active = false;
          _fourOptions = [];
          _selectedOption = null;
        });
      }
    } else {
      if (mounted) {
        final Question currentQuestion =
            localQuestions[currentOrder[currentIndex]];
        _startAnswerTimer(currentIndex, currentQuestion);
      }
    }
  }

  Future<void> _submitCurrentAnswer({
    required int currentIndex,
    required Question currentQuestion,
    required double userValue,
  }) async {
    if (_submittedIndex == currentIndex) return;
    setState(() => _submittedIndex = currentIndex);
    _answerTimer?.cancel();

    try {
      final int? pointsWon = await _fs.submitAnswer(
        widget.gameId,
        widget.userName,
        currentIndex,
        userValue,
        currentQuestion.correctValue.toDouble(),
        currentQuestion.variant.toDouble(),
      );
      if (!mounted) return;
      if (pointsWon != null) {
        _showResultPopup(
          userValue,
          currentQuestion.correctValue.toDouble(),
          currentQuestion.units,
          pointsWon,
        );
      }
    } catch (e) {
      debugPrint('Error enviant resposta: $e');
      if (!mounted) return;
      setState(() => _submittedIndex = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(Translations.getText('error_server', _currentLang)),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _startAnswerTimer(int currentIndex, Question q) {
    _answerTimer?.cancel();
    int initialTime = _wildcard5050Active ? 30 : 20;
    setState(() => _answerSeconds = initialTime);

    _answerTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_answerSeconds <= 1) {
        timer.cancel();
        setState(() => _answerSeconds = 0);
        if (_submittedIndex != currentIndex) {
          _submitCurrentAnswer(
            currentIndex: currentIndex,
            currentQuestion: q,
            userValue: _selectedValue,
          );
        }
      } else {
        setState(() => _answerSeconds--);
      }
    });
  }

  void _generateRandomWheel(Question q, int qIndex) {
    if (_lastInitializedIndex == qIndex) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (_lastInitializedIndex != -2) {
        setState(() {
          _wildcard5050Active = false;
          _fourOptions = [];
          _selectedOption = null;
          _wildcardSecondChanceActive = false;
          _wildcardSkipActive = false;
          _skippedQuestionIndex = null;
        });
      }

      final random = Random();
      final double cVal = q.correctValue.toDouble();
      final double vVal = q.variant.toDouble();
      final double minV = q.minValue.toDouble();
      final double maxV = q.maxValue?.toDouble() ?? (cVal + 100.0);
      const int totalNeeded = 20;

      int maxStepsAbove = ((maxV - cVal) / vVal).floor();
      int maxStepsBelow = ((cVal - minV) / vVal).floor();

      int finalMin = 0;
      int finalMax = maxStepsAbove.clamp(0, 19);
      int minAllowedIdx = (19 - maxStepsBelow).clamp(0, 19);

      if (finalMin < minAllowedIdx) finalMin = minAllowedIdx;
      if (finalMin > finalMax) finalMin = finalMax;

      int correctValueIndex =
          finalMin +
          (finalMax > finalMin ? random.nextInt(finalMax - finalMin + 1) : 0);

      List<double> newValues = List.generate(totalNeeded, (i) {
        int offset = i - correctValueIndex;
        double val = cVal - (offset * vVal);
        return val.clamp(minV, maxV);
      });

      int initialScrollIndex = 10;

      setState(() {
        _lastInitializedIndex = qIndex;
        _submittedIndex = null;
        _currentWheelValues = newValues;
        _selectedValue = newValues[initialScrollIndex];

        _scrollController?.dispose();
        _scrollController = FixedExtentScrollController(
          initialItem: initialScrollIndex,
        );
      });

      _startAnswerTimer(qIndex, q);
    });
  }

  void _startLocalCountdown(int currentIndex, int total) {
    if (_countdownTimer != null && _countdownTimer!.isActive) return;
    setState(() => _localSeconds = 5);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_localSeconds <= 1) {
        timer.cancel();
        setState(() => _localSeconds = 0);
        if (_isHost) {
          _fs.nextQuestion(widget.gameId, currentIndex + 1, total);
        }
      } else {
        setState(() => _localSeconds--);
      }
    });
  }

  void _exitScreen() {
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _leaveTerminal() async {
    if (_cleanupHandled) {
      _exitScreen();
      return;
    }
    _cleanupHandled = true;
    await _fs.leaveGame(
      widget.gameId,
      widget.userName,
      false,
      gameFinished: true,
    );
    _exitScreen();
  }

  Future<void> _confirmLeave() async {
    if (_dialogOpen || _cleanupHandled) return;
    _dialogOpen = true;
    try {
      if (_isFinished) {
        await _fs.leaveGame(
          widget.gameId,
          widget.userName,
          false,
          gameFinished: true,
        );
        _cleanupHandled = true;
        _exitScreen();
        return;
      }

      if (_isHost) {
        final action = await showHostExitDialog(
          context,
          currentLang: _currentLang,
        );
        if (action == null || !mounted) return;

        if (action == HostExitAction.deleteGame) {
          await _fs.deleteGame(widget.gameId);
          await _fs.clearLocalGame();
        } else {
          final newHost = await _fs.transferHostRandom(
            widget.gameId,
            currentHostName: widget.userName,
          );
          if (newHost == null) {
            if (!mounted) return;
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
          await _fs.clearLocalGame();
        }
        _cleanupHandled = true;
        _exitScreen();
        return;
      }

      final rh = ResponsiveHelper(context);
      bool? leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: const Color(0xFF1A1F2B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(rh.scale(20)),
          ),
          title: Text(
            Translations.getText('game_leave_title', _currentLang),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: rh.fontSize(18),
            ),
          ),
          content: Text(
            Translations.getText('game_leave_msg', _currentLang),
            style: TextStyle(color: Colors.white70, fontSize: rh.fontSize(16)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                Translations.getText('no', _currentLang),
                style: TextStyle(color: Colors.grey, fontSize: rh.fontSize(16)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                Translations.getText('yes', _currentLang),
                style: TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: rh.fontSize(16),
                ),
              ),
            ),
          ],
        ),
      );
      if (leave == true) {
        await _fs.leaveGame(
          widget.gameId,
          widget.userName,
          false,
          gameFinished: _isFinished,
        );
        _cleanupHandled = true;
        _exitScreen();
      }
    } catch (e) {
      debugPrint('Error sortint de la partida: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(Translations.getText('error_server', _currentLang)),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      _dialogOpen = false;
    }
  }

  Future<void> _confirmKick(String playerId, String playerName) async {
    final rh = ResponsiveHelper(context);
    bool? kick = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1F2B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rh.scale(20)),
        ),
        title: Text(
          Translations.getText('game_kick_player', _currentLang),
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: rh.fontSize(18),
          ),
        ),
        content: Text(
          Translations.getText(
            'game_kick_confirm',
            _currentLang,
          ).replaceAll('{name}', playerName),
          style: TextStyle(color: Colors.white70, fontSize: rh.fontSize(16)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              Translations.getText('no', _currentLang),
              style: TextStyle(color: Colors.grey, fontSize: rh.fontSize(16)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              Translations.getText('yes', _currentLang),
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
                fontSize: rh.fontSize(16),
              ),
            ),
          ),
        ],
      ),
    );
    if (kick == true) {
      _fs.leaveGame(widget.gameId, playerId, false);
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _answerTimer?.cancel();
    _presenceTimer?.cancel();
    _scrollController?.dispose();
    if (!_cleanupHandled) {
      _fs.leaveGame(
        widget.gameId,
        widget.userName,
        _isHost,
        gameFinished: _isFinished,
      );
    }
    super.dispose();
  }

  Widget _buildWildcardButtons(
    Map<String, dynamic> playerData,
    Question currentQuestion,
    int currentIndex,
    List<dynamic> currentOrder,
    ResponsiveHelper rh,
  ) {
    bool can5050 =
        !(playerData['wildcard5050Used'] ?? false) && !_wildcard5050Active;
    bool canSecondChance =
        !(playerData['wildcardSecondChanceUsed'] ?? false) &&
        !_wildcardSecondChanceActive;
    bool canSkip =
        !(playerData['wildcardSkipUsed'] ?? false) && !_wildcardSkipActive;

    return Padding(
      padding: rh.padding(horizontal: 24, vertical: 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: can5050
                      ? () {
                          setState(() {
                            _wildcard5050Active = true;
                            _fourOptions = _generate4Options(currentQuestion);
                            _selectedOption = null;
                            _answerSeconds = 30;
                          });
                          _fs.useWildcard5050(widget.gameId, widget.userName);
                        }
                      : null,
                  icon: Icon(Icons.check_box_outline_blank, size: rh.scale(18)),
                  label: Text(
                    "50/50",
                    style: TextStyle(
                      fontSize: rh.fontSize(12),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: can5050 ? Colors.purple : Colors.grey,
                    foregroundColor: Colors.white,
                    padding: rh.padding(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(rh.scale(12)),
                    ),
                  ),
                ),
              ),
              SizedBox(width: rh.spacing(12)),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: canSecondChance
                      ? () {
                          setState(() {
                            _wildcardSecondChanceActive = true;
                          });
                          _fs.useWildcardSecondChance(
                            widget.gameId,
                            widget.userName,
                          );
                          _showPointsPreview(
                            _selectedValue,
                            currentQuestion.correctValue.toDouble(),
                            currentQuestion.variant.toDouble(),
                            currentQuestion.units,
                          );
                        }
                      : null,
                  icon: Icon(Icons.preview, size: rh.scale(18)),
                  label: Text(
                    "2ª",
                    style: TextStyle(
                      fontSize: rh.fontSize(12),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canSecondChance
                        ? Colors.amber
                        : Colors.grey,
                    foregroundColor: Colors.white,
                    padding: rh.padding(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(rh.scale(12)),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: rh.spacing(12)),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: canSkip
                  ? () {
                      setState(() {
                        _wildcardSkipActive = true;
                      });
                      _fs.useWildcardSkip(widget.gameId, widget.userName);
                      _showCategorySelector(currentIndex, currentOrder);
                    }
                  : null,
              icon: Icon(Icons.skip_next, size: rh.scale(18)),
              label: Text(
                Translations.getText('skip_question', _currentLang),
                style: TextStyle(
                  fontSize: rh.fontSize(12),
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: canSkip ? Colors.teal : Colors.grey,
                foregroundColor: Colors.white,
                padding: rh.padding(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(rh.scale(12)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _build4OptionsView(Question q, ResponsiveHelper rh) {
    return Padding(
      padding: rh.padding(horizontal: 24),
      child: Column(
        children: [
          Text(
            "COMODÍN 50/50 ACTIVADO",
            style: TextStyle(
              color: Colors.purple,
              fontSize: rh.fontSize(14),
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          SizedBox(height: rh.spacing(20)),
          ..._fourOptions.asMap().entries.map((entry) {
            int idx = entry.key;
            double value = entry.value;
            bool isSelected = _selectedOption == value;

            return Container(
              margin: EdgeInsets.only(bottom: rh.spacing(12)),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(rh.scale(15)),
                border: Border.all(
                  color: isSelected ? Colors.purple : Colors.white24,
                  width: isSelected ? 3 : 1,
                ),
              ),
              child: ListTile(
                leading: Container(
                  width: rh.scale(40),
                  height: rh.scale(40),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.purple : Colors.white10,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      String.fromCharCode(65 + idx),
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: rh.fontSize(18),
                      ),
                    ),
                  ),
                ),
                title: Text(
                  "${_formatValue(value)} ${q.units}",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: rh.fontSize(20),
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                onTap: () {
                  setState(() {
                    _selectedOption = value;
                    _selectedValue = value;
                  });
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final rh = ResponsiveHelper(context);

        return PopScope(
          canPop: _allowPop,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmLeave();
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF0F1219),
            extendBodyBehindAppBar: true,
          appBar: AppBar(
            title: Image.asset(
              'assets/logo.png',
              height: rh.scale(40),
              fit: BoxFit.contain,
            ),
            centerTitle: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            automaticallyImplyLeading: false,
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
            child: StreamBuilder<DocumentSnapshot>(
              stream: _gameStream,
              builder: (context, gameSnap) {
                if (gameSnap.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.cyanAccent),
                  );
                }
                if (!gameSnap.hasData || !gameSnap.data!.exists) {
                  return _buildGameUnavailable(rh);
                }

                final gameData = gameSnap.data!.data() as Map<String, dynamic>;
                _hostName = (gameData['creator'] ?? '').toString();
                _isHost = _hostName == widget.userName;
                if (gameData['status'] == 'finished') {
                  if (!_isFinished) {
                    _handleGameFinished();
                  }
                  return _buildLeaderboardView(
                    context,
                    Translations.getText('game_final_results', _currentLang),
                    gameData,
                    rh,
                  );
                }

                final int currentIndex = gameData['currentQuestionIndex'] ?? -1;
                final List<dynamic> order = gameData['questionOrder'] ?? [];
                final Timestamp? serverTs = gameData['nextQuestionAt'];

                if (serverTs != null && serverTs != _lastTimestamp) {
                  _lastTimestamp = serverTs;
                  Future.microtask(
                    () => _startLocalCountdown(currentIndex, order.length),
                  );
                } else if (serverTs == null) {
                  _lastTimestamp = null;
                }

                if (currentIndex == -1) {
                  return _buildLeaderboardView(
                    context,
                    Translations.getText('game_prep', _currentLang),
                    gameData,
                    rh,
                  );
                }

                final int questionIndex =
                    _skippedQuestionIndex ?? order[currentIndex];
                final Question currentQuestion = localQuestions[questionIndex];
                _generateRandomWheel(currentQuestion, currentIndex);

                final Map<int, Map<String, dynamic>> categoryConfig = {
                  0: {
                    "text": Translations.getText('cat_general', _currentLang),
                    "color": Colors.orange,
                  },
                  1: {
                    "text": Translations.getText('cat_world', _currentLang),
                    "color": Colors.green,
                  },
                  2: {
                    "text": Translations.getText('cat_entert', _currentLang),
                    "color": Colors.blue,
                  },
                  3: {
                    "text": Translations.getText('cat_sports', _currentLang),
                    "color": Colors.red,
                  },
                };

                final category =
                    categoryConfig[currentQuestion.category] ??
                    {"text": "Otros", "color": Colors.grey};

                return StreamBuilder<DocumentSnapshot>(
                  stream: _myPlayerStream,
                  builder: (context, playerSnap) {
                    if (playerSnap.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: Colors.cyanAccent,
                        ),
                      );
                    }
                    if (!playerSnap.hasData || !playerSnap.data!.exists) {
                      return _buildKickedScreen(rh);
                    }

                    final playerData =
                        playerSnap.data!.data() as Map<String, dynamic>;
                    final bool hasAnswered =
                        (playerData['lastAnsweredIndex'] ?? -1) == currentIndex;

                    if (_localSeconds > 0 || hasAnswered || serverTs != null) {
                      _answerTimer?.cancel();
                      return _buildLeaderboardView(
                        context,
                        Translations.getText('game_ranking', _currentLang),
                        gameData,
                        rh,
                      );
                    }

                    return _buildQuestionView(
                      currentQuestion,
                      currentIndex,
                      order,
                      category,
                      playerData,
                      rh,
                    );
                  },
                );
              },
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildStatusScreen(
    ResponsiveHelper rh, {
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Center(
      child: Container(
        margin: rh.padding(horizontal: 30),
        padding: rh.padding(all: 25),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2B),
          borderRadius: BorderRadius.circular(rh.scale(24)),
          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.redAccent, size: rh.scale(50)),
            SizedBox(height: rh.spacing(20)),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: rh.fontSize(18),
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: rh.spacing(10)),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white70,
                fontSize: rh.fontSize(14),
              ),
            ),
            SizedBox(height: rh.spacing(25)),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(rh.scale(15)),
                  ),
                ),
                onPressed: () {
                  _leaveTerminal();
                },
                child: Text(
                  Translations.getText('btn_back_menu', _currentLang),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: rh.fontSize(16),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGameUnavailable(ResponsiveHelper rh) {
    return _buildStatusScreen(
      rh,
      icon: Icons.error_outline,
      title: Translations.getText('game_unavailable', _currentLang),
      message: Translations.getText('game_ended_msg', _currentLang),
    );
  }

  Widget _buildKickedScreen(ResponsiveHelper rh) {
    return _buildStatusScreen(
      rh,
      icon: Icons.person_remove_outlined,
      title: Translations.getText('game_kicked_title', _currentLang),
      message: Translations.getText('game_kicked_msg', _currentLang),
    );
  }

  Widget _buildQuestionView(
    Question currentQuestion,
    int currentIndex,
    List<dynamic> order,
    Map<String, dynamic> category,
    Map<String, dynamic> playerData,
    ResponsiveHelper rh,
  ) {
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: rh.padding(horizontal: 24),
              child: Column(
                children: [
                  SizedBox(height: rh.spacing(10)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: rh.padding(horizontal: 16, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(rh.scale(20)),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: Text(
                          Translations.getText(
                                'game_question_count',
                                _currentLang,
                              )
                              .replaceAll('{curr}', '${currentIndex + 1}')
                              .replaceAll('{total}', '${order.length}'),
                          style: TextStyle(
                            color: Colors.cyanAccent,
                            fontSize: rh.fontSize(12),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      SizedBox(width: rh.spacing(8)),
                      Container(
                        padding: rh.padding(horizontal: 16, vertical: 6),
                        decoration: BoxDecoration(
                          color: (category["color"] as Color).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(rh.scale(20)),
                          border: Border.all(
                            color: (category["color"] as Color).withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                        child: Text(
                          (category["text"] as String).toUpperCase(),
                          style: TextStyle(
                            color: category["color"] as Color,
                            fontSize: rh.fontSize(12),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: rh.spacing(25)),
                  Container(
                    width: double.infinity,
                    padding: rh.padding(all: 24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.12),
                          Colors.white.withValues(alpha: 0.04),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(rh.scale(24)),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: rh.scale(65),
                              height: rh.scale(65),
                              child: CircularProgressIndicator(
                                value: (20 - _answerSeconds) / 20,
                                strokeWidth: 6,
                                backgroundColor: Colors.white10,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  _answerSeconds > 5
                                      ? Colors.cyanAccent
                                      : Colors.redAccent,
                                ),
                              ),
                            ),
                            Text(
                              "$_answerSeconds",
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: rh.fontSize(22),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: rh.spacing(20)),
                        Text(
                          currentQuestion.text.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: rh.fontSize(22),
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: rh.spacing(20)),
                  _buildWildcardButtons(
                    playerData,
                    currentQuestion,
                    currentIndex,
                    order,
                    rh,
                  ),
                  SizedBox(height: rh.spacing(15)),
                  if (_wildcard5050Active && _fourOptions.isNotEmpty)
                    _build4OptionsView(currentQuestion, rh)
                  else if (_currentWheelValues.isNotEmpty)
                    _buildWheelView(currentQuestion, rh),
                ],
              ),
            ),
          ),
          Padding(
            padding: rh.padding(left: 24, right: 24, top: 10, bottom: 40),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(rh.scale(20)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.orange.shade900.withValues(alpha: 0.3),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  padding: rh.padding(vertical: 18),
                  backgroundColor: Colors.orange.shade700,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(rh.scale(20)),
                  ),
                  elevation: 0,
                ),
                onPressed: _submittedIndex == currentIndex
                    ? null
                    : () {
                        _submitCurrentAnswer(
                          currentIndex: currentIndex,
                          currentQuestion: currentQuestion,
                          userValue: _selectedValue,
                        );
                      },
                child: Center(
                  child: Text(
                    "${Translations.getText('game_confirm_btn', _currentLang)} ${_formatValue(_selectedValue)} ${currentQuestion.units.toUpperCase()}",
                    style: TextStyle(
                      fontSize: rh.fontSize(18),
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 1,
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

  Widget _buildWheelView(Question currentQuestion, ResponsiveHelper rh) {
    // Altura adaptativa de la rueda
    double wheelHeight = rh.height * 0.35; // 35% de la altura de pantalla
    wheelHeight = wheelHeight.clamp(200.0, 350.0); // Limites min/max

    return Container(
      height: wheelHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(rh.scale(30)),
        gradient: LinearGradient(
          colors: [
            Colors.black.withValues(alpha: 0.3),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.3),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: rh.scale(75),
            width: double.infinity,
            margin: rh.padding(horizontal: 20),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(rh.scale(15)),
              border: Border.symmetric(
                horizontal: BorderSide(
                  color: Colors.cyanAccent.withValues(alpha: 0.3),
                  width: 1.5,
                ),
              ),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: _scrollController,
            itemExtent: rh.scale(75),
            perspective: 0.006,
            diameterRatio: 1.5,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (index) {
              if (index >= 0 && index < _currentWheelValues.length) {
                setState(() => _selectedValue = _currentWheelValues[index]);
              }
            },
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: _currentWheelValues.length,
              builder: (context, index) {
                bool isSelected = _selectedValue == _currentWheelValues[index];
                return AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: TextStyle(
                    fontSize: isSelected ? rh.fontSize(48) : rh.fontSize(28),
                    fontWeight: isSelected ? FontWeight.w900 : FontWeight.w400,
                    color: isSelected ? Colors.pinkAccent : Colors.white24,
                    shadows: isSelected
                        ? [
                            Shadow(
                              color: Colors.pinkAccent.withValues(alpha: 0.5),
                              blurRadius: 15,
                            ),
                          ]
                        : [],
                  ),
                  child: Center(
                    child: Text(_formatValue(_currentWheelValues[index])),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeaderboardView(
    BuildContext context,
    String title,
    Map<String, dynamic> gameData,
    ResponsiveHelper rh,
  ) {
    final int currentIndex = gameData['currentQuestionIndex'] ?? -1;
    final List<dynamic> order = gameData['questionOrder'] ?? [];

    return SafeArea(
      child: Column(
        children: [
          if (_localSeconds > 0)
            Container(
              width: double.infinity,
              margin: rh.padding(all: 16),
              padding: rh.padding(vertical: 12),
              decoration: BoxDecoration(
                color: Colors.amber,
                borderRadius: BorderRadius.circular(rh.scale(12)),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 10),
                ],
              ),
              child: Text(
                Translations.getText(
                  'game_next_in',
                  _currentLang,
                ).replaceAll('{sec}', '$_localSeconds'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: rh.fontSize(16),
                  color: Colors.black87,
                ),
              ),
            ),
          Padding(
            padding: rh.padding(all: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: rh.fontSize(26),
                          fontWeight: FontWeight.w900,
                          color: const Color.fromARGB(255, 255, 255, 255),
                          letterSpacing: 1,
                        ),
                      ),
                      if (gameData['status'] != 'finished')
                        Text(
                          Translations.getText(
                                'game_question_count',
                                _currentLang,
                              )
                              .replaceAll('{curr}', '${currentIndex + 1}')
                              .replaceAll('{total}', '${order.length}'),
                          style: TextStyle(
                            fontSize: rh.fontSize(14),
                            color: Colors.white38,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: Icon(
                      Icons.logout_rounded,
                      color: Colors.redAccent,
                      size: rh.scale(24),
                    ),
                    onPressed: _confirmLeave,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _fs.getPlayersStream(widget.gameId),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final players = snapshot.data!.docs;

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_leaderboardController.hasClients) {
                    int myIdx = players.indexWhere(
                      (doc) => doc.id == widget.userName,
                    );
                    if (myIdx != -1) {
                      double targetOffset = (myIdx * 76.0).clamp(
                        0.0,
                        _leaderboardController.position.maxScrollExtent,
                      );
                      _leaderboardController.animateTo(
                        targetOffset,
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeInOut,
                      );
                    }
                  }
                });

                bool allAnswered =
                    currentIndex != -1 &&
                    players.every(
                      (doc) =>
                          (doc.data()
                              as Map<String, dynamic>)['lastAnsweredIndex'] ==
                          currentIndex,
                    );

                bool isLastQuestion = (currentIndex + 1 == order.length);
                bool hasTie = false;

                if (players.length >= 2) {
                  int score1 =
                      (players[0].data() as Map<String, dynamic>)['score'] ?? 0;
                  int score2 =
                      (players[1].data() as Map<String, dynamic>)['score'] ?? 0;
                  if (score1 == score2 && score1 > 0) hasTie = true;
                }

                if (_isHost &&
                    allAnswered &&
                    isLastQuestion &&
                    !hasTie &&
                    _localSeconds == 0 &&
                    gameData['nextQuestionAt'] == null) {
                  Future.microtask(
                    () => _fs.nextQuestion(
                      widget.gameId,
                      currentIndex + 1,
                      order.length,
                    ),
                  );
                }

                return Column(
                  children: [
                    Expanded(
                      child: ListView.separated(
                        padding: rh.padding(horizontal: 24),
                        itemCount: players.length,
                        separatorBuilder: (_, _) =>
                            SizedBox(height: rh.spacing(12)),
                        itemBuilder: (context, index) {
                          final p =
                              players[index].data() as Map<String, dynamic>;
                          final String pId = players[index].id;
                          final String pName = p['name'] ?? '';
                          final bool isMe = pId == widget.userName;
                          bool pHasAnswered =
                              currentIndex != -1 &&
                              p['lastAnsweredIndex'] == currentIndex;

                          Color positionColor;
                          if (index == 0) {
                            positionColor = Colors.yellowAccent;
                          } else if (index == 1) {
                            positionColor = Colors.grey.shade400;
                          } else if (index == 2) {
                            positionColor = Colors.orange.shade300;
                          } else {
                            positionColor = Colors.white.withValues(alpha: 0.4);
                          }

                          return Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(rh.scale(16)),
                              border: Border.all(
                                color: isMe
                                    ? const Color.fromARGB(178, 255, 255, 255)
                                    : (pHasAnswered
                                          ? Colors.green.withValues(alpha: 0.3)
                                          : Colors.white10),
                                width: isMe ? 2 : 1,
                              ),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: pHasAnswered
                                    ? Colors.green
                                    : Colors.white10,
                                radius: rh.scale(20),
                                child: Icon(
                                  pHasAnswered
                                      ? Icons.check_rounded
                                      : Icons.more_horiz_rounded,
                                  color: Colors.white,
                                  size: rh.scale(20),
                                ),
                              ),
                              title: RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: rh.fontSize(16),
                                  ),
                                  children: [
                                    TextSpan(
                                      text: "#${index + 1}  ",
                                      style: TextStyle(
                                        color: positionColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: rh.fontSize(
                                          index < 3 ? 15 : 14,
                                        ),
                                      ),
                                    ),
                                    TextSpan(
                                      text: pName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_isHost &&
                                      pId != widget.userName) ...[
                                    SizedBox(width: rh.spacing(8)),
                                    IconButton(
                                      icon: Icon(
                                        Icons.person_remove_rounded,
                                        color: Colors.redAccent,
                                        size: rh.scale(20),
                                      ),
                                      onPressed: () => _confirmKick(pId, pName),
                                    ),
                                  ],
                                  Text(
                                    "${p['score']} PTS",
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Colors.cyanAccent,
                                      fontSize: rh.fontSize(16),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    _buildLeaderboardActions(
                      gameData,
                      currentIndex,
                      order,
                      allAnswered,
                      isLastQuestion,
                      hasTie,
                      rh,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeaderboardActions(
    Map<String, dynamic> gameData,
    int currentIndex,
    List<dynamic> order,
    bool allAnswered,
    bool isLastQuestion,
    bool hasTie,
    ResponsiveHelper rh,
  ) {
    return Padding(
      padding: rh.padding(all: 24),
      child: Column(
        children: [
          if (_isHost &&
              gameData['status'] != 'finished' &&
              _localSeconds == 0 &&
              gameData['nextQuestionAt'] == null)
            Column(
              children: [
                if (allAnswered && isLastQuestion && hasTie) ...[
                  Text(
                    Translations.getText('game_tie', _currentLang),
                    style: TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w900,
                      fontSize: rh.fontSize(18),
                    ),
                  ),
                  SizedBox(height: rh.spacing(15)),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () =>
                              _fs.addTieBreaker(widget.gameId, order),
                          style: ElevatedButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.orange,
                            padding: rh.padding(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(rh.scale(12)),
                            ),
                          ),
                          child: Text(
                            Translations.getText('btn_tiebreak', _currentLang),
                            style: TextStyle(fontSize: rh.fontSize(14)),
                          ),
                        ),
                      ),
                      SizedBox(width: rh.spacing(10)),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _fs.nextQuestion(
                            widget.gameId,
                            currentIndex + 1,
                            order.length,
                          ),
                          style: ElevatedButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: Colors.redAccent,
                            padding: rh.padding(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(rh.scale(12)),
                            ),
                          ),
                          child: Text(
                            Translations.getText('btn_finish', _currentLang),
                            style: TextStyle(fontSize: rh.fontSize(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else if (currentIndex == -1 ||
                    (allAnswered && !isLastQuestion))
                  SizedBox(
                    width: double.infinity,
                    height: rh.scale(60),
                    child: ElevatedButton(
                      onPressed: () => _fs.triggerCountdown(widget.gameId),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade700,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(rh.scale(20)),
                        ),
                        elevation: 0,
                      ),
                      child: Text(
                        currentIndex == -1
                            ? Translations.getText(
                                'btn_start_game',
                                _currentLang,
                              )
                            : Translations.getText(
                                'btn_next_ques',
                                _currentLang,
                              ),
                        style: TextStyle(
                          fontSize: rh.fontSize(18),
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (gameData['status'] == 'finished')
            SizedBox(
              width: double.infinity,
              height: rh.scale(60),
              child: ElevatedButton(
                onPressed: () {
                  _leaveTerminal();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade800,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(rh.scale(20)),
                  ),
                  elevation: 5,
                ),
                child: Text(
                  Translations.getText('btn_leave_game', _currentLang),
                  style: TextStyle(
                    fontSize: rh.fontSize(18),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _handleGameFinished() {
    _isFinished = true;

    Future.delayed(const Duration(milliseconds: 500), () async {
      if (!mounted) return;

      final snapshot = await _fs.getPlayersStream(widget.gameId).first;
      final players = snapshot.docs;

      int index = players.indexWhere((doc) => doc.id == widget.userName);
      int position = index != -1 ? index + 1 : 1;

      if (mounted) {
        final rh = ResponsiveHelper(context);
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) {
            Timer(const Duration(seconds: 6), () {
              if (Navigator.canPop(context)) Navigator.of(context).pop();
            });

            return AlertDialog(
              backgroundColor: const Color(0xFF1A1F2B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(rh.scale(20)),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    Translations.getText('game_finished', _currentLang),
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: rh.fontSize(14),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: rh.spacing(20)),
                  Text(
                    Translations.getText('game_rank_pos', _currentLang),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: rh.fontSize(18),
                    ),
                  ),
                  Text(
                    "$positionº",
                    style: TextStyle(
                      color: position == 1
                          ? Colors.yellowAccent
                          : Colors.orangeAccent,
                      fontSize: rh.fontSize(80),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      }
    });
  }

  List<double> _generate4Options(Question q) {
    final random = Random();
    final double cVal = q.correctValue.toDouble();
    final double vVal = q.variant.toDouble();
    final double minV = q.minValue.toDouble();
    final double maxV = q.maxValue?.toDouble() ?? (cVal + 100.0);

    List<double> options = [];
    options.add(cVal);

    int attempts = 0;
    while (options.length < 4 && attempts < 100) {
      int offset = random.nextInt(21) - 10;
      if (offset.abs() < 2) {
        offset = offset < 0 ? -2 : 2;
      }

      double newValue = (cVal + (offset * vVal)).clamp(minV, maxV);

      bool validOption = options.every((opt) {
        return (newValue - opt).abs() >= (vVal * 2);
      });

      if (validOption) {
        options.add(newValue);
      }
      attempts++;
    }

    while (options.length < 4) {
      double farValue = cVal + ((options.length - 2) * vVal * 5);
      farValue = farValue.clamp(minV, maxV);
      if (!options.contains(farValue)) {
        options.add(farValue);
      } else {
        break;
      }
    }

    options.shuffle();
    return options;
  }
}
