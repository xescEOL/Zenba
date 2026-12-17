class Question {
  final String id;
  final String text;
  final List<String> options;
  final int correctAnswer;

  Question({
    required this.id,
    required this.text,
    required this.options,
    required this.correctAnswer,
  });
}

final List<Question> localQuestions = [
  Question(
    id: "1",
    text: "¿Cuál es el planeta más grande del sistema solar?",
    options: ["Tierra", "Marte", "Júpiter", "Saturno"],
    correctAnswer: 2,
  ),
  Question(
    id: "2",
    text: "¿En qué año llegó el hombre a la luna?",
    options: ["1965", "1969", "1972", "1980"],
    correctAnswer: 1,
  ),
  Question(
    id: "3",
    text: "¿Cuál es el elemento químico con símbolo O?",
    options: ["Oro", "Osmio", "Oxígeno", "Oganesón"],
    correctAnswer: 2,
  ),
];
