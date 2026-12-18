import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../questions_data.dart';

enum JoinGameStatus {
  joined,
  notFound,
  full,
  alreadyStarted,
  alreadyFinished,
  nameTaken,
  invalidName,
}

class JoinGameResult {
  final JoinGameStatus status;
  final String? gameId;

  const JoinGameResult(this.status, {this.gameId});

  bool get isSuccess => status == JoinGameStatus.joined && gameId != null;
}

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static const Duration heartbeatInterval = Duration(seconds: 5);
  static const Duration hostTimeout = Duration(seconds: 30);

  Future<String> createGame(
    int numQuestions,
    String creatorName,
    List<int> selectedCategories, {
    String winCondition = 'questions',
    int? targetPoints,
  }) async {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }
    final bool isPointsMode = winCondition == 'points';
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

    // 3. En mode punts hi ha prou preguntes per poder arribar a l'objectiu
    final int actualNum = isPointsMode
        ? filteredIndices.length
        : min(numQuestions, filteredIndices.length);
    final List<int> questionOrder = filteredIndices.take(actualNum).toList();
    final int? normalizedTarget = isPointsMode
        ? ((((targetPoints ?? 50) / 50).round() * 50).clamp(50, 1500)).toInt()
        : null;

    await gameRef.set({
      'gameCode': (100000 + Random().nextInt(900000)).toString(),
      'creator': creatorName,
      'status': 'waiting',
      'winCondition': isPointsMode ? 'points' : 'questions',
      'targetPoints': normalizedTarget,
      'createdAt': FieldValue.serverTimestamp(),
      'questionOrder': questionOrder,
      'currentQuestionIndex': -1,
      'nextQuestionAt': null,
    });

    await _joinGameInternal(gameRef.id, creatorName, true);
    return gameRef.id;
  }

  Future<JoinGameResult> joinGame(String code, String userName) async {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }
    final String uid = FirebaseAuth.instance.currentUser!.uid;
    final String name = userName.trim();
    if (name.isEmpty || name.contains('/') || name == '.' || name == '..') {
      return const JoinGameResult(JoinGameStatus.invalidName);
    }

    final snapshot = await _db
        .collection('games')
        .where('gameCode', isEqualTo: code.trim())
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) return const JoinGameResult(JoinGameStatus.notFound);

    final gameRef = snapshot.docs.first.reference;
    final playersRef = gameRef.collection('players');
    final playersSnap = await playersRef.get();
    final int playerCount = playersSnap.docs.length;

    final result = await _db.runTransaction<JoinGameResult>((t) async {
      final gameSnap = await t.get(gameRef);
      if (!gameSnap.exists) {
        return const JoinGameResult(JoinGameStatus.notFound);
      }

      final gameData = gameSnap.data()!;
      final String status = (gameData['status'] as String?) ?? 'waiting';
      final playerRef = playersRef.doc(name);
      final existingSnap = await t.get(playerRef);

      if (existingSnap.exists) {
        final existingUid = existingSnap.data()?['userId'] as String?;
        if (existingUid != uid) {
          return const JoinGameResult(JoinGameStatus.nameTaken);
        }
        if (status == 'finished') {
          return const JoinGameResult(JoinGameStatus.alreadyFinished);
        }
        t.update(playerRef, {
          'name': name,
          'userId': uid,
          'lastSeen': FieldValue.serverTimestamp(),
        });
        return JoinGameResult(JoinGameStatus.joined, gameId: gameRef.id);
      }

      if (status == 'finished') {
        return const JoinGameResult(JoinGameStatus.alreadyFinished);
      }
      if (status != 'waiting') {
        return const JoinGameResult(JoinGameStatus.alreadyStarted);
      }
      if (playerCount >= 30) {
        return const JoinGameResult(JoinGameStatus.full);
      }

      t.set(playerRef, {
        'name': name,
        'userId': uid,
        'score': 0,
        'lastAnsweredIndex': -1,
        'isCreator': false,
        'wildcard5050Used': false,
        'wildcardSecondChanceUsed': false,
        'wildcardSkipUsed': false,
        'lastSeen': FieldValue.serverTimestamp(),
      });
      return JoinGameResult(JoinGameStatus.joined, gameId: gameRef.id);
    });

    if (result.isSuccess) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('currentGameId', result.gameId!);
      await prefs.setString('currentUserName', name);
    }
    return result;
  }

  Future<void> _joinGameInternal(
    String gameId,
    String userName,
    bool isCreator,
  ) async {
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance.signInAnonymously();
    }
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
          'lastSeen': FieldValue.serverTimestamp(),
        });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('currentGameId', gameId);
    await prefs.setString('currentUserName', userName);
  }

  Future<void> deleteGame(String gameId) async {
    final gameRef = _db.collection('games').doc(gameId);
    final players = await gameRef.collection('players').get();
    final batch = _db.batch();
    for (final doc in players.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(gameRef);
    await batch.commit();
  }

  Future<void> leaveGame(
    String gameId,
    String userName,
    bool isCreator, {
    bool gameFinished = false,
  }) async {
    try {
      if (isCreator && !gameFinished) {
        await deleteGame(gameId);
      } else if (!isCreator) {
        await _db
            .collection('games')
            .doc(gameId)
            .collection('players')
            .doc(userName)
            .delete();
      }
    } catch (e) {
      debugPrint("Error al salir: $e");
    } finally {
      await clearLocalGame();
    }
  }

  Future<void> touchPlayer(String gameId, String userName) async {
    try {
      await _db
          .collection('games')
          .doc(gameId)
          .collection('players')
          .doc(userName)
          .update({'lastSeen': FieldValue.serverTimestamp()});
    } catch (e) {
      debugPrint("Error actualitzant presència: $e");
    }
  }

  Future<String?> transferHostRandom(
    String gameId, {
    required String currentHostName,
    bool activeOnly = false,
  }) async {
    final gameRef = _db.collection('games').doc(gameId);
    final playersRef = gameRef.collection('players');
    final playersSnap = await playersRef.get();
    final now = DateTime.now();
    final others = playersSnap.docs
        .where((doc) => doc.id != currentHostName)
        .toList();
    if (others.isEmpty) return null;

    List<QueryDocumentSnapshot<Map<String, dynamic>>> candidates;
    if (activeOnly) {
      candidates = others
          .where((doc) => _isPlayerActive(doc.data(), now))
          .toList();
    } else {
      candidates = others
          .where((doc) => _isPlayerActive(doc.data(), now))
          .toList();
      if (candidates.isEmpty) candidates = others;
    }
    if (candidates.isEmpty) return null;

    final chosen = candidates[Random().nextInt(candidates.length)];

    return _db.runTransaction<String?>((t) async {
      final gameSnap = await t.get(gameRef);
      if (!gameSnap.exists) return null;
      final gameData = gameSnap.data()!;
      if ((gameData['creator'] ?? '') != currentHostName) return null;

      final chosenSnap = await t.get(chosen.reference);
      if (!chosenSnap.exists) return null;

      final hostRef = playersRef.doc(currentHostName);
      final hostSnap = await t.get(hostRef);

      if (hostSnap.exists) {
        t.delete(hostRef);
      }
      t.update(chosen.reference, {
        'isCreator': true,
        'lastSeen': FieldValue.serverTimestamp(),
      });
      t.update(gameRef, {'creator': chosen.id});
      return chosen.id;
    });
  }

  Future<String?> transferHostIfInactive(
    String gameId, {
    required String hostName,
    required String requesterName,
  }) async {
    if (hostName.isEmpty || hostName == requesterName) return null;

    final gameRef = _db.collection('games').doc(gameId);
    final playersRef = gameRef.collection('players');

    try {
      final hostSnap = await playersRef.doc(hostName).get();
      bool shouldTry = false;
      if (!hostSnap.exists) {
        shouldTry = true;
      } else {
        final lastSeen = hostSnap.data()?['lastSeen'];
        if (lastSeen is Timestamp) {
          final age = DateTime.now().difference(lastSeen.toDate());
          if (age >= hostTimeout) shouldTry = true;
        }
      }
      if (!shouldTry) return null;

      final playersSnap = await playersRef.get();
      final now = DateTime.now();
      final candidates = playersSnap.docs
          .where(
            (doc) =>
                doc.id != hostName && _isPlayerActive(doc.data(), now),
          )
          .toList();
      if (candidates.isEmpty) return null;
      final chosen = candidates[Random().nextInt(candidates.length)];

      return await _db.runTransaction<String?>((t) async {
        final gameSnap = await t.get(gameRef);
        if (!gameSnap.exists) return null;
        if ((gameSnap.data()?['creator'] ?? '') != hostName) return null;

        final hostSnap = await t.get(playersRef.doc(hostName));
        if (hostSnap.exists) {
          final lastSeen = hostSnap.data()?['lastSeen'];
          if (lastSeen is Timestamp &&
              DateTime.now().difference(lastSeen.toDate()) < hostTimeout) {
            return null;
          }
        }

        final chosenSnap = await t.get(chosen.reference);
        if (!chosenSnap.exists) return null;

        if (hostSnap.exists) {
          t.delete(hostSnap.reference);
        }
        t.update(chosen.reference, {
          'isCreator': true,
          'lastSeen': FieldValue.serverTimestamp(),
        });
        t.update(gameRef, {'creator': chosen.id});
        return chosen.id;
      });
    } catch (e) {
      debugPrint("Error comprovant host: $e");
      return null;
    }
  }

  bool _isPlayerActive(Map<String, dynamic> data, DateTime now) {
    final lastSeen = data['lastSeen'];
    if (lastSeen is! Timestamp) return true;
    return now.difference(lastSeen.toDate()) < hostTimeout;
  }

  Future<void> startGame(String gameId) async {
    await _db.collection('games').doc(gameId).update({
      'status': 'playing',
      'nextQuestionAt': FieldValue.serverTimestamp(),
    });
  }

  static int calculatePoints(
    double userValue,
    double correctValue,
    double variant,
  ) {
    final double diffAbs = (userValue - correctValue).abs();
    if (diffAbs == 0) return 20;
    if (diffAbs <= variant) return 15;
    if (diffAbs <= variant * 2) return 10;
    if (diffAbs <= variant * 3) return 5;
    if (diffAbs <= variant * 4) return 3;
    if (diffAbs <= variant * 5) return 1;
    return 0;
  }

  Future<int?> submitAnswer(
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

    return _db.runTransaction<int?>((t) async {
      final snap = await t.get(playerRef);
      if (!snap.exists) return null;
      final data = snap.data()!;
      if (data['lastAnsweredIndex'] == qIndex) return null;

      final int currentScore = (data['score'] as num?)?.toInt() ?? 0;
      final int pointsWon = calculatePoints(userValue, correctValue, variant);

      t.update(playerRef, {
        'lastAnsweredIndex': qIndex,
        'lastAnswer': userValue, // NUEVO: Guardar la respuesta
        'score': currentScore + pointsWon,
      });
      return pointsWon;
    });
  }

  Future<void> triggerCountdown(String gameId) async {
    await _db.collection('games').doc(gameId).update({
      'nextQuestionAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> finishGame(String gameId) async {
    final gameRef = _db.collection('games').doc(gameId);
    final playersSnap = await gameRef.collection('players').get();
    final playerRefs = playersSnap.docs.map((doc) => doc.reference).toList();
    await _db.runTransaction((t) async {
      final gameSnap = await t.get(gameRef);
      if (!gameSnap.exists) return;
      final gameData = gameSnap.data()!;
      if (gameData['status'] == 'finished') return;

      final playerSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final ref in playerRefs) {
        playerSnaps.add(await t.get(ref));
      }
      final existingPlayers = playerSnaps
          .where((snap) => snap.exists)
          .toList()
        ..sort((a, b) {
          final scoreA = (a.data()?['score'] as num?)?.toInt() ?? 0;
          final scoreB = (b.data()?['score'] as num?)?.toInt() ?? 0;
          return scoreB.compareTo(scoreA);
        });

      final List<String> names = [];
      final List<String> uids = [];
      final Map<String, int> rankings = {};
      final Map<String, int> scores = {};
      for (int i = 0; i < existingPlayers.length; i++) {
        final snap = existingPlayers[i];
        final data = snap.data()!;
        final String playerUid = data['userId']?.toString() ?? 'NO_ID';
        names.add((data['name'] ?? snap.id).toString());
        uids.add(playerUid);
        rankings[playerUid] = i + 1;
        scores[playerUid] = (data['score'] as num?)?.toInt() ?? 0;
      }

      final int currentIdx =
          (gameData['currentQuestionIndex'] as num?)?.toInt() ?? -1;
      final int orderLength =
          (gameData['questionOrder'] as List?)?.length ?? 0;
      final int playedQuestions = currentIdx >= 0 ? currentIdx + 1 : orderLength;

      t.update(gameRef, {
        'status': 'finished',
        'nextQuestionAt': null,
        'players_names': names,
        'players_ids': uids,
        'rankings': rankings,
        'scores': scores,
        'totalQuestions': playedQuestions > 0 ? playedQuestions : orderLength,
      });
    });
  }

  Future<void> nextQuestion(
    String gameId,
    int nextIndex,
    int totalQuestions,
  ) async {
    final gameRef = _db.collection('games').doc(gameId);
    if (nextIndex >= totalQuestions) {
      await finishGame(gameId);
    } else {
      await gameRef.update({
        'currentQuestionIndex': nextIndex,
        'nextQuestionAt': null,
      });
    }
  }

  Future<void> addTieBreaker(String gameId, List<dynamic> currentOrder) async {
    List<int> allIndices = List.generate(localQuestions.length, (i) => i);
    allIndices.removeWhere((idx) => currentOrder.contains(idx));

    // En mode punts l'ordre pot contenir totes les preguntes; en aquest cas
    // reutilitzem una pregunta a l'atzar (evitant l'última) per desempatar.
    if (allIndices.isEmpty) {
      allIndices = List.generate(localQuestions.length, (i) => i);
      if (currentOrder.isNotEmpty) {
        final last = currentOrder.last;
        if (last is num) {
          allIndices.remove(last.toInt());
        }
      }
    }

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
