import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../questions_data.dart';

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<String> createGame(
    int numQuestions,
    String creatorName,
    List<int> selectedCategories,
  ) async {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }
    final gameRef = _db.collection('games').doc();
    // 1. Filtrar preguntas por las categorías seleccionadas
    List<int> filteredIndices = [];
    for (int i = 0; i < localQuestions.length; i++) {
      if (selectedCategories.contains(localQuestions[i].category)) {
        filteredIndices.add(i);
      }
    }

    // 2. Mezclamos los índices filtrados
    filteredIndices.shuffle();

    // 3. Tomamos el número solicitado (o el máximo disponible si hay pocas)
    int actualNum = min(numQuestions, filteredIndices.length);
    List<int> questionOrder = filteredIndices.take(actualNum).toList();

    await gameRef.set({
      'gameCode': (100000 + Random().nextInt(900000)).toString(),
      'creator': creatorName,
      'status': 'waiting',
      'createdAt': FieldValue.serverTimestamp(),
      'questionOrder': questionOrder,
      'currentQuestionIndex': -1,
      'nextQuestionAt': null,
    });

    await _joinGameInternal(gameRef.id, creatorName, true);
    return gameRef.id;
  }

  Future<String?> joinGame(String code, String userName) async {
    final snapshot = await _db
        .collection('games')
        .where('gameCode', isEqualTo: code)
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) return null;

    final gameId = snapshot.docs.first.id;

    // VALIDACIÓN DE LÍMITE DE JUGADORES (30)
    final playersSnap = await _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .get();

    if (playersSnap.docs.length >= 30) {
      return "full"; // Devolvemos un código especial si está llena
    }
    await _joinGameInternal(gameId, userName, false);
    return gameId;
  }

  Future<void> _joinGameInternal(
    String gameId,
    String userName,
    bool isCreator,
  ) async {
    await _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .doc(userName)
        .set({
          'name': userName,
          'userId': FirebaseAuth.instance.currentUser?.uid,
          'score': 0,
          'lastAnsweredIndex': -1,
          'isCreator': isCreator,
          'wildcard5050Used': false,
          'wildcardSecondChanceUsed': false,
          'wildcardSkipUsed': false,
        });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('currentGameId', gameId);
    await prefs.setString('currentUserName', userName);
  }

  Future<void> leaveGame(
    String gameId,
    String userName,
    bool isCreator, {
    bool gameFinished = false,
  }) async {
    try {
      if (isCreator && !gameFinished) {
        await _db.collection('games').doc(gameId).delete();
      } else if (!isCreator) {
        await _db
            .collection('games')
            .doc(gameId)
            .collection('players')
            .doc(userName)
            .delete();
      }
      await clearLocalGame();
    } catch (e) {
      print("Error al salir: $e");
    }
  }

  Future<void> startGame(String gameId) async {
    await _db.collection('games').doc(gameId).update({
      'status': 'playing',
      'nextQuestionAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> submitAnswer(
    String gameId,
    String userName,
    int qIndex,
    double userValue,
    double correctValue,
    double variant,
  ) async {
    final playerRef = _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .doc(userName);

    await _db.runTransaction((t) async {
      final snap = await t.get(playerRef);
      if (snap.exists) {
        int currentScore = snap.data()!['score'] ?? 0;

        double diffAbs = (userValue - correctValue).abs();

        int pointsWon = 0;
        if (diffAbs == 0) {
          pointsWon = 20;
        } else if (diffAbs <= variant) {
          pointsWon = 15;
        } else if (diffAbs <= variant * 2) {
          pointsWon = 10;
        } else if (diffAbs <= variant * 3) {
          pointsWon = 5;
        } else if (diffAbs <= variant * 4) {
          pointsWon = 3;
        } else if (diffAbs <= variant * 5) {
          pointsWon = 1;
        }

        t.update(playerRef, {
          'lastAnsweredIndex': qIndex,
          'lastAnswer': userValue, // NUEVO: Guardar la respuesta
          'score': currentScore + pointsWon,
        });
      }
    });
  }

  Future<void> triggerCountdown(String gameId) async {
    await _db.collection('games').doc(gameId).update({
      'nextQuestionAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> nextQuestion(
    String gameId,
    int nextIndex,
    int totalQuestions,
  ) async {
    if (nextIndex >= totalQuestions) {
      await _db.collection('games').doc(gameId).update({
        'status': 'finished',
        'nextQuestionAt': null,
      });
    } else {
      await _db.collection('games').doc(gameId).update({
        'currentQuestionIndex': nextIndex,
        'nextQuestionAt': null,
      });
    }
  }

  Future<void> addTieBreaker(String gameId, List<dynamic> currentOrder) async {
    List<int> allIndices = List.generate(localQuestions.length, (i) => i);
    allIndices.removeWhere((idx) => currentOrder.contains(idx));

    if (allIndices.isNotEmpty) {
      allIndices.shuffle();
      int newQuestion = allIndices.first;
      await _db.collection('games').doc(gameId).update({
        'questionOrder': [...currentOrder, newQuestion],
        'nextQuestionAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> clearLocalGame() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('currentGameId');
    await prefs.remove('currentUserName');
  }

  Stream<DocumentSnapshot> getGameStream(String gameId) =>
      _db.collection('games').doc(gameId).snapshots();

  Stream<QuerySnapshot> getPlayersStream(String gameId) => _db
      .collection('games')
      .doc(gameId)
      .collection('players')
      .orderBy('score', descending: true)
      .snapshots();

  // Activar comodín 50/50
  Future<void> useWildcard5050(String gameId, String userName) async {
    await _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .doc(userName)
        .update({'wildcard5050Used': true});
  }

  Future<void> useWildcardSecondChance(String gameId, String userName) async {
    await _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .doc(userName)
        .update({'wildcardSecondChanceUsed': true});
  }

  // Activar comodín Skip
  Future<void> useWildcardSkip(String gameId, String userName) async {
    await _db
        .collection('games')
        .doc(gameId)
        .collection('players')
        .doc(userName)
        .update({'wildcardSkipUsed': true});
  }
}
