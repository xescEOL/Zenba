import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../utils/responsive_helper.dart';
import '../utils/translations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HistoryScreen extends StatefulWidget {
  final String userName;
  final String userId;

  const HistoryScreen({
    super.key,
    required this.userName,
    required this.userId,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _currentLang = 'en'; // Por defecto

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
  Widget build(BuildContext context) {
    final bool compact = ResponsiveHelper(context).isCompact;
    return Scaffold(
      backgroundColor: const Color(0xFF0F1219),
      // Fem que el cos de la pantalla passi per sota de la barra superior
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        // Logo de Zenba al mig
        title: Image.asset(
          'assets/logo.png',
          height: compact ? 34 : 40,
          fit: BoxFit.contain,
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        // Fletxa de tirar enrere en blanc
        iconTheme: const IconThemeData(color: Colors.white),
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
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Títol de la pantalla mogut a sota de la top bar
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 16 : 30,
                  vertical: compact ? 12 : 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Translations.getText('hist_title', _currentLang),
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: compact ? 24 : 28,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      Translations.getText('hist_subtitle', _currentLang),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: compact ? 11 : 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: compact ? 0.5 : 1,
                      ),
                    ),
                  ],
                ),
              ),

              // Llista de partides
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('games')
                      .where('status', isEqualTo: 'finished')
                      // CANVIA AIXÒ: Filtrem per l'ID únic del jugador, no pel nom
                      .where('players_ids', arrayContains: widget.userId)
                      .orderBy('createdAt', descending: true)
                      .limit(50)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          Translations.getText('hist_error', _currentLang),
                          style: TextStyle(color: Colors.redAccent),
                        ),
                      );
                    }

                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: Colors.cyanAccent,
                        ),
                      );
                    }

                    final docs = snapshot.data?.docs ?? [];

                    if (docs.isEmpty) {
                      return _buildEmptyState(compact);
                    }

                    return ListView.builder(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 20,
                        vertical: compact ? 6 : 10,
                      ),
                      itemCount: docs.length,
                      itemBuilder: (context, index) {
                        final gameData =
                            docs[index].data() as Map<String, dynamic>;

                        DateTime date =
                            (gameData['createdAt'] as Timestamp?)?.toDate() ??
                            DateTime.now();
                        String formattedDate = DateFormat(
                          'dd/MM/yyyy',
                        ).format(date);
                        String formattedTime = DateFormat('HH:mm').format(date);

                        int totalPlayers =
                            (gameData['players_names'] as List?)?.length ?? 0;
                        int totalQuestions =
                            (gameData['totalQuestions'] as num?)?.toInt() ?? 0;
                        final rankings = gameData['rankings'];
                        final scores = gameData['scores'];
                        String pos =
                            rankings is Map && rankings[widget.userId] != null
                            ? rankings[widget.userId].toString()
                            : "-";
                        int userScore = scores is Map
                            ? ((scores[widget.userId] as num?)?.toInt() ?? 0)
                            : 0;

                        return _buildHistoryCard(
                          formattedDate,
                          formattedTime,
                          pos,
                          totalPlayers,
                          totalQuestions,
                          userScore,
                          compact,
                          () => _showGameDetails(gameData, compact),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showGameDetails(Map<String, dynamic> gameData, bool compact) {
    Map<String, dynamic> rankings = Map<String, dynamic>.from(
      (gameData['rankings'] as Map?) ?? const {},
    );
    Map<String, dynamic> scores = Map<String, dynamic>.from(
      (gameData['scores'] as Map?) ?? const {},
    );
    List<String> playersNames = List<String>.from(
      (gameData['players_names'] as List?) ?? const [],
    );
    List<String> playersIds = List<String>.from(
      (gameData['players_ids'] as List?) ?? const [],
    );

    // Creamos una lista de objetos para poder ordenar correctamente
    List<Map<String, dynamic>> participants = [];
    for (int i = 0; i < playersNames.length; i++) {
      final String id = i < playersIds.length ? playersIds[i] : 'NO_ID_$i';
      final rawRank = rankings[id];
      final rawScore = scores[id];
      participants.add({
        'name': playersNames[i],
        'id': id,
        'rank': rawRank is num ? rawRank.toInt() : 99,
        'score': rawScore is num ? rawScore.toInt() : 0,
      });
    }

    // Ordenamos por posición (rank)
    participants.sort((a, b) => (a['rank'] as int).compareTo(b['rank'] as int));

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF16213E),
        insetPadding: EdgeInsets.symmetric(
          horizontal: compact ? 20 : 40,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.cyanAccent.withValues(alpha: 0.2)),
        ),
        title: Text(
          Translations.getText('hist_details_title', _currentLang),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.cyanAccent,
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.55,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: participants.length,
              itemBuilder: (context, i) {
                var p = participants[i];
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: EdgeInsets.all(compact ? 8 : 12),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Text(
                        "#${p['rank']}",
                        style: TextStyle(
                          color: Colors.cyanAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: compact ? 13 : 14,
                        ),
                      ),
                      SizedBox(width: compact ? 10 : 15),
                      Expanded(
                        child: Text(
                          p['name'],
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: compact ? 13 : 14,
                          ),
                        ),
                      ),
                      Text(
                        "${p['score']} pts",
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: compact ? 11 : 12,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          Center(
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                Translations.getText('hist_btn_close', _currentLang),
                style: TextStyle(
                  color: Colors.orangeAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(
    String date,
    String time,
    String pos,
    int totalPlayers,
    int totalQuestions,
    int score,
    bool compact,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      // Envoltem el Container amb GestureDetector
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: compact ? 8 : 12),
        decoration: BoxDecoration(
          color: const Color(0xFF16213E).withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
        ),
        child: ListTile(
          dense: compact,
          visualDensity: compact ? VisualDensity.compact : null,
          horizontalTitleGap: compact ? 10 : 16,
          contentPadding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 20,
            vertical: compact ? 6 : 12,
          ),
          leading: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                date,
                style: TextStyle(
                  color: Colors.cyanAccent,
                  fontSize: compact ? 9 : 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                time,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: compact ? 11 : 12,
                ),
              ),
            ],
          ),
          title: Text(
            Translations.getText('hist_game_title', _currentLang),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: compact ? 14 : 16,
              letterSpacing: 1,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Translations.getText('hist_stats', _currentLang)
                      .replaceAll('{totalPlayers}', '$totalPlayers')
                      .replaceAll('{totalQuestions}', '$totalQuestions'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: compact ? 10 : 12,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.cyanAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    Translations.getText(
                      'hist_points',
                      _currentLang,
                    ).replaceAll('{score}', '$score'),
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: compact ? 10 : 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
          trailing: Container(
            padding: EdgeInsets.all(compact ? 5 : 8),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  Translations.getText('hist_pos', _currentLang),
                  style: TextStyle(
                    color: Colors.cyanAccent,
                    fontSize: compact ? 7 : 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  "#$pos",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 16 : 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool compact) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history,
            size: compact ? 52 : 64,
            color: Colors.white.withValues(alpha: 0.1),
          ),
          const SizedBox(height: 16),
          Text(
            Translations.getText('hist_empty', _currentLang),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.3),
              fontSize: compact ? 14 : 16,
            ),
          ),
        ],
      ),
    );
  }
}
