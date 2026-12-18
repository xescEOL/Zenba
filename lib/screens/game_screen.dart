import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import '../questions_data.dart';
import '../utils/host_exit_dialog.dart';
import '../utils/questions_translations.dart';
import '../utils/responsive_helper.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  final AudioPlayer _maxPointsPlayer = AudioPlayer();
  final ScrollController _leaderboardController = ScrollController();
  late Stream<DocumentSnapshot> _gameStream;
  late Stream<DocumentSnapshot> _myPlayerStream;

  Timer? _countdownTimer;
  Timer? _answerTimer;
  Timer? _presenceTimer;
  int _localSeconds = 0;
  final ValueNotifier<int> _answerSecondsNotifier = ValueNotifier<int>(20);
  dynamic _lastTimestamp;
  bool _isFinished = false;
  bool _isHost = false;
  String _hostName = '';
  bool _cleanupHandled = false;
  bool _allowPop = false;
  bool _dialogOpen = false;
  bool _checkingHost = false;
  int? _submittedIndex;

  final ValueNotifier<double> _selectedValueNotifier = ValueNotifier<double>(
    0.0,
  );
  final ValueNotifier<int> _selectedWheelIndexNotifier = ValueNotifier<int>(10);
  List<double> _currentWheelValues = [];
  FixedExtentScrollController? _scrollController;
  int _lastInitializedIndex = -2;
  int _lastInitializedQuestionDataIndex = -1;
  int _wheelRequestId = 0;

  static const Map<String, String> _wildcardNameKeys = {
    'wildcard5050': 'wildcard_5050_name',
    'wildcardSecondChance': 'wildcard_second_chance_name',
    'wildcardSkip': 'wildcard_skip_name',
  };
  static const Map<String, String> _wildcardDescKeys = {
    'wildcard5050': 'wildcard_5050_desc',
    'wildcardSecondChance': 'wildcard_second_chance_desc',
    'wildcardSkip': 'wildcard_skip_desc',
  };

  // Variables para comodines
  bool _wildcard5050Active = false;
  List<double> _fourOptions = [];
  double? _selectedOption;
  bool _wildcardSecondChanceActive = false;
  bool _wildcardSkipActive = false;
  int? _skippedQuestionIndex;
  int? _skippedForQuestionIndex;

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

  Future<void> _playMaxPointsSound() async {
    try {
      await _maxPointsPlayer.stop();
      await _maxPointsPlayer.play(AssetSource('audio/maxpoints.mp3'));
    } catch (e) {
      debugPrint('Error reproduint el so de màxima puntuació: $e');
    }
  }

  void _showResultPopup(
    double userValue,
    double correctValue,
    String units,
    int pointsWon, {
    String? wonWildcard,
  }) {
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
                  if (pointsWon == 20 && wonWildcard != null)
                    Padding(
                      padding: EdgeInsets.only(top: rh.spacing(12)),
                      child: Container(
                        padding: rh.padding(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(rh.scale(12)),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              Translations.getText(
                                'wildcard_won_title',
                                _currentLang,
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.amberAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: rh.fontSize(14),
                              ),
                            ),
                            SizedBox(height: rh.spacing(4)),
                            Text(
                              Translations.getText(
                                _wildcardNameKeys[wonWildcard] ?? '',
                                _currentLang,
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: rh.fontSize(14),
                              ),
                            ),
                            SizedBox(height: rh.spacing(2)),
                            Text(
                              Translations.getText(
                                _wildcardDescKeys[wonWildcard] ?? '',
                                _currentLang,
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: rh.fontSize(11),
                              ),
                            ),
                          ],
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
      final int currentQuestionIdx =
          currentIndex >= 0 && currentIndex < currentOrder.length
          ? (currentOrder[currentIndex] as num).toInt()
          : -1;
      final Set<int> askedIndices = {};
      for (int i = 0; i <= currentIndex && i < currentOrder.length; i++) {
        final v = currentOrder[i];
        if (v is num) askedIndices.add(v.toInt());
      }

      List<int> outsideOrder = [];
      List<int> insideUnused = [];
      for (int i = 0; i < localQuestions.length; i++) {
        if (localQuestions[i].category != selectedCategory) continue;
        if (i == currentQuestionIdx) continue;
        if (!currentOrder.contains(i)) {
          outsideOrder.add(i);
        } else if (!askedIndices.contains(i)) {
          insideUnused.add(i);
        }
      }
      List<int> categoryQuestions = outsideOrder.isNotEmpty
          ? outsideOrder
          : insideUnused;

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
          _skippedForQuestionIndex = currentIndex;
          _lastInitializedIndex = -2;
          _lastInitializedQuestionDataIndex = -1;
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
      final SubmitAnswerResult? answerResult = await _fs.submitAnswer(
        widget.gameId,
        widget.userName,
        currentIndex,
        userValue,
        currentQuestion.correctValue.toDouble(),
        currentQuestion.variant.toDouble(),
      );
      if (!mounted) return;
      if (answerResult != null) {
        if (answerResult.pointsWon == 20) {
          _playMaxPointsSound();
        }
        _showResultPopup(
          userValue,
          currentQuestion.correctValue.toDouble(),
          localizedQuestionUnit(currentQuestion.units, _currentLang),
          answerResult.pointsWon,
          wonWildcard: answerResult.wildcardWon,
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
    _answerSecondsNotifier.value = initialTime;

    _answerTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_answerSecondsNotifier.value <= 1) {
        timer.cancel();
        _answerSecondsNotifier.value = 0;
        if (_submittedIndex != currentIndex) {
          _submitCurrentAnswer(
            currentIndex: currentIndex,
            currentQuestion: q,
            userValue: _selectedValueNotifier.value,
          );
        }
      } else {
        _answerSecondsNotifier.value--;
      }
    });
  }

  void _generateRandomWheel(Question q, int qIndex, int questionDataIndex) {
    if (_lastInitializedIndex == qIndex &&
        _lastInitializedQuestionDataIndex == questionDataIndex) {
      return;
    }

    final int requestId = ++_wheelRequestId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || requestId != _wheelRequestId) return;

      if (_lastInitializedIndex != -2) {
        setState(() {
          _wildcard5050Active = false;
          _fourOptions = [];
          _selectedOption = null;
          _wildcardSecondChanceActive = false;
          _wildcardSkipActive = false;
          _skippedQuestionIndex = null;
          _skippedForQuestionIndex = null;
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
        _lastInitializedQuestionDataIndex = questionDataIndex;
        _submittedIndex = null;
        _currentWheelValues = newValues;
        _selectedWheelIndexNotifier.value = initialScrollIndex;
        _selectedValueNotifier.value = newValues[initialScrollIndex];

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
    _answerSecondsNotifier.dispose();
    _selectedValueNotifier.dispose();
    _selectedWheelIndexNotifier.dispose();
    _maxPointsPlayer.dispose();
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
    ResponsiveHelper rh, {
    required bool compact,
  }) {
    final bool can5050 =
        playerData['wildcard5050Owned'] == true && !_wildcard5050Active;
    final bool canSecondChance =
        playerData['wildcardSecondChanceOwned'] == true &&
        !_wildcardSecondChanceActive;
    final bool canSkip =
        playerData['wildcardSkipOwned'] == true && !_wildcardSkipActive;
    final double size = compact ? 44 : 48;
    final double gap = compact ? 12 : 16;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildWildcardButton(
          icon: Icons.view_headline,
          color: const Color(0xFFA855F7),
          enabled: can5050,
          size: size,
          compact: compact,
          rh: rh,
          semanticLabel: '50/50',
          onTap: () {
            setState(() {
              _wildcard5050Active = true;
              _fourOptions = _generate4Options(currentQuestion);
              _selectedOption = null;
            });
            _answerSecondsNotifier.value = 30;
            _fs.useWildcard5050(widget.gameId, widget.userName);
          },
        ),
        SizedBox(width: gap),
        _buildWildcardButton(
          icon: Icons.preview,
          color: const Color(0xFFF5B400),
          enabled: canSecondChance,
          size: size,
          compact: compact,
          rh: rh,
          semanticLabel: '2ª',
          onTap: () {
            setState(() {
              _wildcardSecondChanceActive = true;
            });
            _fs.useWildcardSecondChance(widget.gameId, widget.userName);
            _showPointsPreview(
              _selectedValueNotifier.value,
              currentQuestion.correctValue.toDouble(),
              currentQuestion.variant.toDouble(),
              localizedQuestionUnit(currentQuestion.units, _currentLang),
            );
          },
        ),
        SizedBox(width: gap),
        _buildWildcardButton(
          icon: Icons.skip_next,
          color: const Color(0xFF14B8A6),
          enabled: canSkip,
          size: size,
          compact: compact,
          rh: rh,
          semanticLabel: Translations.getText('skip_question', _currentLang),
          onTap: () {
            setState(() {
              _wildcardSkipActive = true;
            });
            _fs.useWildcardSkip(widget.gameId, widget.userName);
            _showCategorySelector(currentIndex, currentOrder);
          },
        ),
      ],
    );
  }

  Widget _buildWildcardButton({
    required IconData icon,
    required Color color,
    required bool enabled,
    required double size,
    required bool compact,
    required ResponsiveHelper rh,
    required String semanticLabel,
    required VoidCallback onTap,
  }) {
    final Color borderColor = enabled
        ? color.withValues(alpha: 0.85)
        : Colors.white.withValues(alpha: 0.12);
    final Color backgroundColor = enabled
        ? color.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.04);
    final Color iconColor = enabled
        ? color
        : Colors.white.withValues(alpha: 0.25);
    final double radius = rh.scale(compact ? 12 : 14);

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: borderColor, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              color: iconColor,
              size: rh.scale(compact ? 20 : 22),
            ),
          ),
        ),
      ),
    );
  }

  Widget _build4OptionsView(
    Question q,
    ResponsiveHelper rh, {
    required bool compact,
  }) {
    return SingleChildScrollView(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 12)
          : rh.padding(horizontal: 24),
      child: Column(
        children: [
          Text(
            "COMODÍN 50/50 ACTIVADO",
            style: TextStyle(
              color: Colors.purple,
              fontSize: rh.fontSize(compact ? 12 : 14),
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
          SizedBox(height: rh.spacing(compact ? 10 : 20)),
          ..._fourOptions.asMap().entries.map((entry) {
            int idx = entry.key;
            double value = entry.value;
            bool isSelected = _selectedOption == value;

            return Container(
              margin: EdgeInsets.only(bottom: rh.spacing(compact ? 6 : 12)),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(rh.scale(15)),
                border: Border.all(
                  color: isSelected ? Colors.purple : Colors.white24,
                  width: isSelected ? 3 : 1,
                ),
              ),
              child: ListTile(
                dense: compact,
                visualDensity: compact ? VisualDensity.compact : null,
                leading: Container(
                  width: rh.scale(compact ? 32 : 40),
                  height: rh.scale(compact ? 32 : 40),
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
                        fontSize: rh.fontSize(compact ? 14 : 18),
                      ),
                    ),
                  ),
                ),
                title: Text(
                  "${_formatValue(value)} ${localizedQuestionUnit(q.units, _currentLang)}",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: rh.fontSize(compact ? 16 : 20),
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                onTap: () {
                  setState(() {
                    _selectedOption = value;
                  });
                  _selectedValueNotifier.value = value;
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
        final rh = ResponsiveHelper(context, constraints: constraints);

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
                      child: CircularProgressIndicator(
                        color: Colors.cyanAccent,
                      ),
                    );
                  }
                  if (!gameSnap.hasData || !gameSnap.data!.exists) {
                    return _buildGameUnavailable(rh);
                  }

                  final gameData =
                      gameSnap.data!.data() as Map<String, dynamic>;
                  _hostName = (gameData['creator'] ?? '').toString();
                  _isHost = _hostName == widget.userName;
                  final String winCondition =
                      (gameData['winCondition'] as String?) ?? 'questions';
                  final int targetPoints =
                      (gameData['targetPoints'] as num?)?.toInt() ?? 0;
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

                  final int currentIndex =
                      gameData['currentQuestionIndex'] ?? -1;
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

                  final int? activeSkippedIndex =
                      _skippedForQuestionIndex == currentIndex
                      ? _skippedQuestionIndex
                      : null;
                  final int questionIndex =
                      activeSkippedIndex ??
                      (order[currentIndex] as num).toInt();
                  final Question currentQuestion =
                      localQuestions[questionIndex];
                  _generateRandomWheel(
                    currentQuestion,
                    currentIndex,
                    questionIndex,
                  );

                  final Map<int, Map<String, dynamic>> categoryConfig = {
                    0: {
                      "text": Translations.getText('cat_general', _currentLang),
                      "color": const Color(0xFFF5A623),
                    },
                    1: {
                      "text": Translations.getText('cat_world', _currentLang),
                      "color": const Color(0xFF5BDB8C),
                    },
                    2: {
                      "text": Translations.getText('cat_entert', _currentLang),
                      "color": const Color(0xFF4EA8FF),
                    },
                    3: {
                      "text": Translations.getText('cat_sports', _currentLang),
                      "color": const Color(0xFFFF6B6B),
                    },
                  };

                  final category =
                      categoryConfig[currentQuestion.category] ??
                      {"text": "Otros", "color": Colors.grey};

                  return StreamBuilder<DocumentSnapshot>(
                    stream: _myPlayerStream,
                    builder: (context, playerSnap) {
                      if (playerSnap.connectionState ==
                          ConnectionState.waiting) {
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
                          (playerData['lastAnsweredIndex'] ?? -1) ==
                          currentIndex;

                      if (_localSeconds > 0 ||
                          hasAnswered ||
                          serverTs != null) {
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
                        questionIndex: questionIndex,
                        winCondition: winCondition,
                        targetPoints: targetPoints,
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

  Widget _buildChip(
    String text, {
    required Color color,
    required bool compact,
    required ResponsiveHelper rh,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 18,
        vertical: compact ? 5 : 7,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 1.5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Color.lerp(color, Colors.white, 0.25),
          fontSize: rh.fontSize(compact ? 11 : 13),
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildAnswerTimer({
    required bool compact,
    required ResponsiveHelper rh,
  }) {
    final double timerSize = compact ? 46.0 : 56.0;
    return SizedBox(
      width: timerSize,
      height: timerSize,
      child: ValueListenableBuilder<int>(
        valueListenable: _answerSecondsNotifier,
        builder: (context, seconds, _) {
          final double progress = ((20 - seconds) / 20)
              .clamp(0.0, 1.0)
              .toDouble();
          final Color timerColor = seconds > 5
              ? const Color(0xFF2CC7C2)
              : Colors.redAccent;
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: compact ? 4.0 : 5.0,
                  strokeCap: StrokeCap.round,
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                  valueColor: AlwaysStoppedAnimation<Color>(timerColor),
                ),
              ),
              Text(
                "$seconds",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: rh.fontSize(compact ? 16 : 20),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildQuestionCard(
    Question currentQuestion,
    ResponsiveHelper rh, {
    required bool compact,
    required String questionText,
  }) {
    final double questionFontSize = rh.fontSize(
      compact
          ? (questionText.length > 70 ? 14 : 16)
          : (questionText.length > 80 ? 17 : 19),
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 18,
        vertical: compact ? 12 : 16,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1B222C).withValues(alpha: 0.88),
            const Color(0xFF141B23).withValues(alpha: 0.78),
          ],
        ),
        borderRadius: BorderRadius.circular(rh.scale(compact ? 20 : 24)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildAnswerTimer(compact: compact, rh: rh),
          SizedBox(height: compact ? 12 : 16),
          Text(
            questionText.toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: questionFontSize,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              height: compact ? 1.25 : 1.3,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuestionView(
    Question currentQuestion,
    int currentIndex,
    List<dynamic> order,
    Map<String, dynamic> category,
    Map<String, dynamic> playerData,
    ResponsiveHelper rh, {
    required int questionIndex,
    required String winCondition,
    required int targetPoints,
  }) {
    final String questionText = localizedQuestionText(
      questionIndex,
      currentQuestion.text,
      _currentLang,
    );
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool compact =
              constraints.maxHeight < 640 || constraints.maxWidth < 360;
          final double horizontalPadding = compact ? 12 : 16;
          final double confirmHeight = compact ? 48.0 : 56.0;
          final Color categoryColor = category["color"] as Color;
          final String leftChipText =
              winCondition == 'points' && targetPoints > 0
              ? Translations.getText(
                  'game_target_short',
                  _currentLang,
                ).replaceAll('{points}', '$targetPoints')
              : '${currentIndex + 1}/${order.length}';

          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  child: Column(
                    children: [
                      SizedBox(height: compact ? 4 : 8),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: compact ? 8 : 10,
                        runSpacing: 6,
                        children: [
                          _buildChip(
                            leftChipText,
                            color: const Color(0xFF2CC7C2),
                            compact: compact,
                            rh: rh,
                          ),
                          _buildChip(
                            (category["text"] as String).toUpperCase(),
                            color: categoryColor,
                            compact: compact,
                            rh: rh,
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 8 : 14),
                      _buildQuestionCard(
                        currentQuestion,
                        rh,
                        compact: compact,
                        questionText: questionText,
                      ),
                      SizedBox(height: compact ? 8 : 12),
                      _buildWildcardButtons(
                        playerData,
                        currentQuestion,
                        currentIndex,
                        order,
                        rh,
                        compact: compact,
                      ),
                      SizedBox(height: compact ? 2 : 4),
                      Expanded(
                        child: _wildcard5050Active && _fourOptions.isNotEmpty
                            ? _build4OptionsView(
                                currentQuestion,
                                rh,
                                compact: compact,
                              )
                            : _currentWheelValues.isNotEmpty
                            ? _buildWheelView(
                                currentQuestion,
                                rh,
                                compact: compact,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: horizontalPadding,
                  right: horizontalPadding,
                  top: compact ? 4 : 10,
                  bottom: compact ? 6 : 12,
                ),
                child: SizedBox(
                  height: confirmHeight,
                  width: double.infinity,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        rh.scale(compact ? 22 : 26),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFFF57C00,
                          ).withValues(alpha: 0.32),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ValueListenableBuilder<double>(
                      valueListenable: _selectedValueNotifier,
                      builder: (context, selectedValue, _) {
                        return ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 12 : 16,
                            ),
                            backgroundColor: const Color(0xFFF57C00),
                            disabledBackgroundColor: const Color(
                              0xFFB35C00,
                            ).withValues(alpha: 0.6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                rh.scale(compact ? 22 : 26),
                              ),
                            ),
                            elevation: 0,
                          ),
                          onPressed: _submittedIndex == currentIndex
                              ? null
                              : () {
                                  _submitCurrentAnswer(
                                    currentIndex: currentIndex,
                                    currentQuestion: currentQuestion,
                                    userValue: _selectedValueNotifier.value,
                                  );
                                },
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                "${Translations.getText('game_confirm_btn', _currentLang)} ${_formatValue(selectedValue)} ${localizedQuestionUnit(currentQuestion.units, _currentLang).toUpperCase()}",
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: rh.fontSize(compact ? 16 : 18),
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _onWheelSelected(int index) {
    if (index < 0 || index >= _currentWheelValues.length) return;
    if (index == _selectedWheelIndexNotifier.value) return;
    HapticFeedback.selectionClick();
    _selectedWheelIndexNotifier.value = index;
    _selectedValueNotifier.value = _currentWheelValues[index];
  }

  void _snapWheelTo(int index) {
    if (index < 0 || index >= _currentWheelValues.length) return;
    if (index == _selectedWheelIndexNotifier.value) return;
    final controller = _scrollController;
    if (controller != null && controller.hasClients) {
      controller.animateToItem(
        index,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    } else {
      HapticFeedback.selectionClick();
      _selectedWheelIndexNotifier.value = index;
      _selectedValueNotifier.value = _currentWheelValues[index];
    }
  }

  Widget _buildWheelView(
    Question currentQuestion,
    ResponsiveHelper rh, {
    required bool compact,
  }) {
    return _QuestionWheel(
      values: _currentWheelValues,
      controller: _scrollController,
      selectedIndexNotifier: _selectedWheelIndexNotifier,
      selectedValueNotifier: _selectedValueNotifier,
      onSelectedItemChanged: _onWheelSelected,
      onTapItem: _snapWheelTo,
      formatValue: _formatValue,
      compact: compact,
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
    final bool isPointsMode =
        ((gameData['winCondition'] as String?) ?? 'questions') == 'points';
    final int targetPoints = (gameData['targetPoints'] as num?)?.toInt() ?? 0;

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
                          isPointsMode && targetPoints > 0
                              ? Translations.getText(
                                  'game_target_score',
                                  _currentLang,
                                ).replaceAll('{points}', '$targetPoints')
                              : Translations.getText(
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

                bool isLastQuestion = (currentIndex + 1 >= order.length);
                bool reachedTarget = false;
                if (isPointsMode && targetPoints > 0) {
                  reachedTarget = players.any((doc) {
                    final score =
                        ((doc.data() as Map<String, dynamic>)['score'] as num?)
                            ?.toInt() ??
                        0;
                    return score >= targetPoints;
                  });
                }
                bool gameShouldEnd = isLastQuestion || reachedTarget;
                bool hasTie = false;

                if (players.length >= 2) {
                  int score1 =
                      ((players[0].data() as Map<String, dynamic>)['score']
                              as num?)
                          ?.toInt() ??
                      0;
                  int score2 =
                      ((players[1].data() as Map<String, dynamic>)['score']
                              as num?)
                          ?.toInt() ??
                      0;
                  if (score1 == score2 && score1 > 0) hasTie = true;
                }

                if (_isHost &&
                    allAnswered &&
                    gameShouldEnd &&
                    !hasTie &&
                    _localSeconds == 0 &&
                    gameData['nextQuestionAt'] == null) {
                  Future.microtask(() => _fs.finishGame(widget.gameId));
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
                                  if (_isHost && pId != widget.userName) ...[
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
                      gameShouldEnd,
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
    bool gameShouldEnd,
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
                if (allAnswered && gameShouldEnd && hasTie) ...[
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
                          onPressed: () => _fs.finishGame(widget.gameId),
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
                    (allAnswered && !gameShouldEnd))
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

class _QuestionWheel extends StatefulWidget {
  final List<double> values;
  final FixedExtentScrollController? controller;
  final ValueNotifier<int> selectedIndexNotifier;
  final ValueNotifier<double> selectedValueNotifier;
  final ValueChanged<int> onSelectedItemChanged;
  final ValueChanged<int> onTapItem;
  final String Function(double) formatValue;
  final bool compact;

  const _QuestionWheel({
    required this.values,
    required this.controller,
    required this.selectedIndexNotifier,
    required this.selectedValueNotifier,
    required this.onSelectedItemChanged,
    required this.onTapItem,
    required this.formatValue,
    required this.compact,
  });

  @override
  State<_QuestionWheel> createState() => _QuestionWheelState();
}

class _QuestionWheelState extends State<_QuestionWheel> {
  static const LinearGradient _wheelFadeGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Colors.black,
      Colors.black,
      Colors.transparent,
    ],
    stops: [0.0, 0.12, 0.88, 1.0],
  );

  Widget? _cachedTrack;
  List<double>? _cachedValues;
  FixedExtentScrollController? _cachedController;
  double? _cachedTrackWidth;
  double? _cachedTrackHeight;
  double? _cachedItemExtent;
  double? _cachedNeighborFontSize;

  Widget _buildWheelItem(int index, double fontSize) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.selectedIndexNotifier,
      builder: (context, selectedIndex, _) {
        final bool isSelected = index == selectedIndex;
        final int distance = (index - selectedIndex).abs();
        final double opacity = isSelected
            ? 0.0
            : distance == 1
            ? 0.78
            : distance == 2
            ? 0.5
            : 0.28;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: isSelected ? null : () => widget.onTapItem(index),
          child: Opacity(
            opacity: opacity,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    widget.formatValue(widget.values[index]),
                    style: TextStyle(
                      color: const Color(0xFF93A8B1),
                      fontSize: fontSize,
                      fontWeight: FontWeight.w600,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _createTrack({
    required double trackWidth,
    required double trackHeight,
    required double itemExtent,
    required double neighborFontSize,
  }) {
    // New key ensures the ListWheelScrollView creates a fresh scroll position
    // so a new FixedExtentScrollController's initialItem is applied on skip or
    // question change instead of keeping the previous question's scroll offset.
    return SizedBox(
      key: UniqueKey(),
      width: trackWidth,
      height: trackHeight,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(trackWidth * 0.42),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xE61A2C35), Color(0xE6101C24)],
          ),
          border: Border.all(
            color: const Color(0xFF2CC7C2).withValues(alpha: 0.55),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(trackWidth * 0.42),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (Rect bounds) =>
                _wheelFadeGradient.createShader(bounds),
            child: ListWheelScrollView.useDelegate(
              controller: widget.controller,
              itemExtent: itemExtent,
              perspective: 0.002,
              diameterRatio: 1.4,
              physics: const FixedExtentScrollPhysics(),
              onSelectedItemChanged: (index) =>
                  widget.onSelectedItemChanged(index),
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: widget.values.length,
                builder: (context, index) =>
                    _buildWheelItem(index, neighborFontSize),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double availableHeight = constraints.maxHeight;
        final double availableWidth = constraints.maxWidth;
        final double maxTrackHeight = widget.compact ? 240.0 : 310.0;
        final double trackHeight = availableHeight > maxTrackHeight
            ? maxTrackHeight
            : availableHeight;
        if (trackHeight <= 0) return const SizedBox.shrink();

        final double itemExtent = trackHeight / 5.0;
        final double trackWidth =
            (availableWidth * (widget.compact ? 0.25 : 0.28))
                .clamp(
                  widget.compact ? 72.0 : 92.0,
                  widget.compact ? 96.0 : 120.0,
                )
                .toDouble() +
            10.0;
        final double pillWidth = availableWidth * 0.82;
        final double pillHeight = (itemExtent * 1.12)
            .clamp(widget.compact ? 38.0 : 52.0, widget.compact ? 54.0 : 68.0)
            .toDouble();
        final double selectedFontSize = (pillHeight * 0.67)
            .clamp(widget.compact ? 24.0 : 36.0, widget.compact ? 34.0 : 46.0)
            .toDouble();
        final double neighborFontSize = (selectedFontSize * 0.52)
            .clamp(widget.compact ? 12.0 : 18.0, widget.compact ? 17.0 : 24.0)
            .toDouble();

        final bool trackChanged =
            _cachedTrack == null ||
            !identical(_cachedValues, widget.values) ||
            !identical(_cachedController, widget.controller) ||
            _cachedTrackWidth != trackWidth ||
            _cachedTrackHeight != trackHeight ||
            _cachedItemExtent != itemExtent ||
            _cachedNeighborFontSize != neighborFontSize;
        if (trackChanged) {
          _cachedValues = widget.values;
          _cachedController = widget.controller;
          _cachedTrackWidth = trackWidth;
          _cachedTrackHeight = trackHeight;
          _cachedItemExtent = itemExtent;
          _cachedNeighborFontSize = neighborFontSize;
          _cachedTrack = _createTrack(
            trackWidth: trackWidth,
            trackHeight: trackHeight,
            itemExtent: itemExtent,
            neighborFontSize: neighborFontSize,
          );
        }

        return Center(
          child: SizedBox(
            height: trackHeight,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _cachedTrack!,
                Container(
                  width: pillWidth,
                  height: pillHeight,
                  decoration: BoxDecoration(
                    color: const Color(0xFF12B5AC),
                    borderRadius: BorderRadius.circular(pillHeight / 2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF12B5AC).withValues(alpha: 0.28),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: ValueListenableBuilder<double>(
                          valueListenable: widget.selectedValueNotifier,
                          builder: (context, selectedValue, _) => Text(
                            widget.formatValue(selectedValue),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: selectedFontSize,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
