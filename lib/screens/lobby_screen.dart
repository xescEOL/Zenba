import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import 'game_screen.dart';
import '../utils/host_exit_dialog.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LobbyScreen extends StatefulWidget {
  final String gameId;
  final bool isCreator;
  final String userName;

  const LobbyScreen({
    super.key,
    required this.gameId,
    required this.isCreator,
    required this.userName,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  String _currentLang = 'en'; // Por defecto
  final FirestoreService _fs = FirestoreService();

  late Stream<DocumentSnapshot> _gameStream;
  late Stream<QuerySnapshot> _playersStream;
  StreamSubscription? _gameStatusSub;

  bool _initHold = true;
  bool _isNavigatingToGame = false;
  bool _isHost = false;
  String _hostName = '';
  bool _exitHandled = false;
  bool _allowPop = false;
  bool _dialogOpen = false;
  bool _checkingHost = false;
  Timer? _presenceTimer;

  @override
  void initState() {
    super.initState();
    _isHost = widget.isCreator;
    _loadLanguage();
    _gameStream = _fs.getGameStream(widget.gameId);
    _playersStream = _fs.getPlayersStream(widget.gameId);

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _initHold = false);
    });

    _gameStatusSub = _gameStream.listen((snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        final host = (data['creator'] ?? '').toString();
        final isHostNow = host == widget.userName;
        _hostName = host;
        _isHost = isHostNow;
        if (mounted) setState(() {});

        if (data['status'] == 'playing' && !_isNavigatingToGame) {
          if (!mounted) return;

          setState(() {
            _isNavigatingToGame = true;
            _exitHandled = true;
          });

          _gameStatusSub?.cancel();
          _gameStatusSub = null;

          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => GameScreen(
                gameId: widget.gameId,
                userName: widget.userName,
                isCreator: _isHost,
              ),
            ),
          );
        }
      }
    });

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
    if (_checkingHost || _isNavigatingToGame || _exitHandled) return;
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

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _gameStatusSub?.cancel();
    if (!_isNavigatingToGame && !_exitHandled) {
      _fs.leaveGame(widget.gameId, widget.userName, _isHost);
    }
    super.dispose();
  }

  void _popScreen() {
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _handleExitRequest() async {
    if (_dialogOpen || _exitHandled) return;
    _dialogOpen = true;
    try {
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
        _exitHandled = true;
        _popScreen();
      } else {
        await _fs.leaveGame(widget.gameId, widget.userName, false);
        _exitHandled = true;
        _popScreen();
      }
    } catch (e) {
      debugPrint('Error sortint del lobby: $e');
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

  Future<void> _exitToMenu() async {
    if (_exitHandled) return;
    _exitHandled = true;
    await _fs.leaveGame(
      widget.gameId,
      widget.userName,
      false,
      gameFinished: true,
    );
    _popScreen();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleExitRequest();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1219),
        appBar: AppBar(
          title: Image.asset('assets/logo.png', height: 40, fit: BoxFit.contain),
          backgroundColor: const Color(0xFF16213E),
          foregroundColor: Colors.cyanAccent,
          elevation: 0,
          centerTitle: true,
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        // MOVEMOS EL FOOTER AQUÍ PARA QUE ACTÚE COMO UN FOOTER FIJO
        bottomNavigationBar: StreamBuilder<DocumentSnapshot>(
          stream: _gameStream,
          builder: (context, snapshot) {
            if (!snapshot.hasData || !snapshot.data!.exists) {
              return const SizedBox.shrink();
            }
            final data = snapshot.data!.data() as Map<String, dynamic>;
            final isHost = (data['creator'] ?? '') == widget.userName;
            return _buildFooter(isHost);
          },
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
            builder: (context, gameSnapshot) {
              if (!gameSnapshot.hasData ||
                  (!gameSnapshot.data!.exists && _initHold)) {
                return const Center(
                  child: CircularProgressIndicator(color: Colors.cyanAccent),
                );
              }

              if (!gameSnapshot.data!.exists) {
                return _buildDisconnectedView(
                  Translations.getText('error_room_not_exists', _currentLang),
                );
              }

              final gameData =
                  gameSnapshot.data!.data() as Map<String, dynamic>;
              final String creatorName = (gameData['creator'] ?? '').toString();
              _hostName = creatorName;
              _isHost = creatorName == widget.userName;

              return StreamBuilder<QuerySnapshot>(
                stream: _playersStream,
                builder: (context, playerSnapshot) {
                  final activePlayers = playerSnapshot.data?.docs ?? [];
                  final int playerCount = activePlayers.length;

                  return Column(
                    children: [
                      _buildHeader(gameData['gameCode']),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          '${Translations.getText('lobby_players_count', _currentLang)} $playerCount/30',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                            color: Colors.cyanAccent,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            if (!playerSnapshot.hasData) {
                              return const SizedBox();
                            }

                            bool creatorAlive = activePlayers.any(
                              (doc) =>
                                  (doc.data() as Map)['name'] == creatorName,
                            );

                            if (!_isHost && !creatorAlive && !_initHold) {
                              return _buildDisconnectedView(
                                Translations.getText(
                                  'error_host_closed',
                                  _currentLang,
                                ),
                              );
                            }

                            return ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              itemCount: activePlayers.length,
                              itemBuilder: (context, index) {
                                final p =
                                    activePlayers[index].data()
                                        as Map<String, dynamic>;
                                bool isMe = p['name'] == widget.userName;
                                bool isAnfitrion = p['name'] == creatorName;

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? Colors.cyanAccent.withValues(
                                            alpha: 0.1,
                                          )
                                        : const Color(0xFF0F3460),
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(
                                      color: isMe
                                          ? Colors.cyanAccent
                                          : Colors.transparent,
                                      width: 1,
                                    ),
                                  ),
                                  child: ListTile(
                                    leading: Icon(
                                      Icons.person_rounded,
                                      color: Colors.cyanAccent,
                                    ),
                                    title: Text(
                                      p['name'] +
                                          (isMe
                                              ? " ${Translations.getText('lobby_you', _currentLang)}"
                                              : ""),
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: isMe
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                    trailing: isAnfitrion
                                        ? Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.amber.withValues(
                                                alpha: 0.2,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              Translations.getText(
                                                'host',
                                                _currentLang,
                                              ),
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.amber,
                                              ),
                                            ),
                                          )
                                        : null,
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(
                        height: 10,
                      ), // Espacio extra antes del footer
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(String? code) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF16213E),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(40),
          bottomRight: Radius.circular(40),
        ),
      ),
      padding: const EdgeInsets.only(bottom: 40, top: 20),
      child: Column(
        children: [
          Text(
            Translations.getText('lobby_access_code', _currentLang),
            style: TextStyle(
              color: Colors.cyanAccent,
              fontSize: 12,
              fontWeight: FontWeight.w300,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            code ?? "---",
            style: const TextStyle(
              fontSize: 60,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(bool isHost) {
    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 20,
        bottom: MediaQuery.of(context).padding.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF16213E),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(30),
          topRight: Radius.circular(30),
        ),
      ),
      child: isHost
          ? Container(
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
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade700,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  elevation: 0,
                ),
                onPressed: () => _fs.startGame(widget.gameId),
                child: Text(
                  Translations.getText('btn_start_game', _currentLang),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.cyanAccent,
                  ),
                ),
                const SizedBox(width: 15),
                Text(
                  Translations.getText('waiting_host', _currentLang),
                  style: TextStyle(
                    fontStyle: FontStyle.italic,
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 16,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildDisconnectedView(String msg) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.sentiment_very_dissatisfied,
              size: 80,
              color: Colors.redAccent,
            ),
            const SizedBox(height: 16),
            Text(
              msg,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F3460),
                foregroundColor: Colors.cyanAccent,
              ),
              onPressed: _exitToMenu,
              child: Text(Translations.getText('btn_back_start', _currentLang)),
            ),
          ],
        ),
      ),
    );
  }
}
