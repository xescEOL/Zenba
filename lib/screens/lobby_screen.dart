import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firestore_service.dart';
import 'game_screen.dart';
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

  @override
  void initState() {
    super.initState();
    _loadLanguage();
    _gameStream = _fs.getGameStream(widget.gameId);
    _playersStream = _fs.getPlayersStream(widget.gameId);

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _initHold = false);
    });

    _gameStatusSub = _gameStream.listen((snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        if (data['status'] == 'playing' && !_isNavigatingToGame) {
          if (!mounted) return;

          setState(() {
            _isNavigatingToGame = true;
          });

          _gameStatusSub?.cancel();
          _gameStatusSub = null;

          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => GameScreen(
                gameId: widget.gameId,
                userName: widget.userName,
                isCreator: widget.isCreator,
              ),
            ),
          );
        }
      }
    });
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _currentLang = prefs.getString('language') ?? 'en';
    });
  }

  @override
  void dispose() {
    _gameStatusSub?.cancel();
    if (!_isNavigatingToGame) {
      _fs.leaveGame(widget.gameId, widget.userName, widget.isCreator);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
          if (!snapshot.hasData || !snapshot.data!.exists)
            return const SizedBox.shrink();
          return _buildFooter();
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

            final gameData = gameSnapshot.data!.data() as Map<String, dynamic>;
            final String creatorName = gameData['creator'] ?? '';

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
                          if (!playerSnapshot.hasData) return const SizedBox();

                          bool creatorAlive = activePlayers.any(
                            (doc) => (doc.data() as Map)['name'] == creatorName,
                          );

                          if (!widget.isCreator &&
                              !creatorAlive &&
                              !_initHold) {
                            return _buildDisconnectedView(
                              Translations.getText(
                                'error_host_closed',
                                _currentLang,
                              ),
                            );
                          }

                          return ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                                      ? Colors.cyanAccent.withOpacity(0.1)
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
                                            color: Colors.amber.withOpacity(
                                              0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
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

  Widget _buildFooter() {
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
      child: widget.isCreator
          ? Container(
              width: double.infinity,
              height: 60,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.orange.shade900.withOpacity(0.4),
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
                    color: Colors.white.withOpacity(0.6),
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
              onPressed: () {
                _fs.clearLocalGame();
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
              child: Text(Translations.getText('btn_back_start', _currentLang)),
            ),
          ],
        ),
      ),
    );
  }
}
