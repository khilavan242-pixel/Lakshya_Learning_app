import 'dart:math' as math;
import 'doc_store.dart';
import 'library.dart';
import 'players.dart';
import 'quiz_model.dart';
import 'speech_service.dart';

// ======================================================================
// QUIZ RECORDS: a permanent per-student record of every quiz question
// (players/quizlog_<id>.json). It feeds the Teacher Re-Learn Board.
// ======================================================================

/// The correct answer as text.
String quizAnswerText(QuizQuestion q) {
  if (q.type == 'tf') {
    final hi = Speaker.isHindi(q.question);
    return q.correctIndex == 0 ? (hi ? 'सही' : 'True') : (hi ? 'गलत' : 'False');
  }
  if (q.type == 'match') return q.pairs.map((List<String> p) => '${p[0]} → ${p[1]}').join(', ');
  if (q.isChoice) return q.options[q.correctIndex];
  return q.answers.isNotEmpty ? q.answers.first : '';
}

/// One row of the board: one student + one question.
class BoardRow {
  final String pid;
  final String student;
  final String key;
  final String cls;
  final String subject;
  final String chapter;
  final String quiz;
  final QuizQuestion q;
  final String given;
  final int wrong;
  final int correct;
  final int streak;
  final int lastAt;
  String status; // '' | 'wrong' | 'retaught' | 'remembered'

  BoardRow({
    required this.pid,
    required this.student,
    required this.key,
    required this.cls,
    required this.subject,
    required this.chapter,
    required this.quiz,
    required this.q,
    required this.given,
    required this.wrong,
    required this.correct,
    required this.streak,
    required this.lastAt,
    required this.status,
  });

  String get level {
    if (streak >= Mastery.masteredStreak) {
      final age = DateTime.now().millisecondsSinceEpoch - lastAt;
      return age >= Mastery.reviewDays * 86400000 ? 'Revise' : 'Fluent';
    }
    return streak > 0 ? 'Learning' : 'Weak';
  }

  String get statusName => const <String, String>{'wrong': 'Wrong', 'retaught': 'Re-taught', 'remembered': 'Remembered'}[status] ?? '-';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'pid': pid,
        'key': key,
        'student': student,
        'cls': cls,
        'subject': subject,
        'chapter': chapter,
        'quiz': quiz,
        'question': q.shown,
        'given': given,
        'answer': quizAnswerText(q),
        'wrong': wrong,
        'correct': correct,
        'level': level,
        'status': statusName,
        'lastAt': lastAt,
      };
}

class QuizLog {
  QuizLog._();

  static final Map<String, Map<String, dynamic>> _cache = <String, Map<String, dynamic>>{};
  static Future<void> _queue = Future<void>.value();

  /// Changes run one after another, so no answer can overwrite another.
  static Future<T> _locked<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<Map<String, dynamic>> _load(String pid) async {
    final cached = _cache[pid];
    if (cached != null) return cached;
    final raw = await DocStore.readJson('players', 'quizlog_$pid.json');
    final data = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    _cache[pid] = data;
    return data;
  }

  static Future<void> _save(String pid) => DocStore.writeJson('players', 'quizlog_$pid.json', _cache[pid] ?? <String, dynamic>{});

  /// The same question keeps its record even when it is asked from a new quiz.
  static String keyOf(QuizQuestion q) => '${q.question}|${quizAnswerText(q)}|${q.image}';

  /// given = what the student answered wrongly (null if nothing wrong was entered).
  static Future<void> record(String quizId, QuizQuestion q, {required bool clean, String? given}) {
    final pid = PlayerStore.active.id;
    return _locked<void>(() async {
      final data = await _load(pid);
      final key = keyOf(q);
      final old = data[key];
      final e = old is Map ? Map<String, dynamic>.from(old) : <String, dynamic>{'quiz': quizId, 'q': q.toJson()};
      e['at'] = DateTime.now().millisecondsSinceEpoch;
      if (clean) {
        e['c'] = _int(e['c']) + 1;
        e['s'] = _int(e['s']) + 1;
      } else {
        e['s'] = 0;
        if (given != null) {
          e['w'] = _int(e['w']) + 1;
          e['given'] = given;
          e['status'] = 'wrong';
        }
      }
      data[key] = e;
      await _save(pid);
    });
  }

  static Future<void> setStatus(Iterable<({String pid, String key})> items, String status) {
    final list = items.toList();
    return _locked<void>(() async {
      final changed = <String>{};
      for (final it in list) {
        final data = await _load(it.pid);
        final e = data[it.key];
        if (e is! Map || _int(e['w']) == 0) continue; // only questions answered wrong
        data[it.key] = <String, dynamic>{...Map<String, dynamic>.from(e), 'status': status};
        changed.add(it.pid);
      }
      for (final pid in changed) {
        await _save(pid);
      }
    });
  }

  static Future<void> deleteFor(String pid) => _locked<void>(() async {
        _cache.remove(pid);
        await DocStore.deleteFile('players', 'quizlog_$pid.json');
      });

  static int _int(dynamic v) => v is num ? v.toInt() : 0;

  static Future<List<BoardRow>> rows() async {
    await Library.load();
    final titles = <String, QuizSet>{for (final s in await QuizStore.loadAll()) s.id: s};
    final out = <BoardRow>[];
    for (final p in List<Player>.from(PlayerStore.players)) {
      final data = await _locked<Map<String, dynamic>>(() async => Map<String, dynamic>.from(await _load(p.id)));
      data.forEach((String key, dynamic v) {
        if (v is! Map || v['q'] is! Map) return;
        final quizId = (v['quiz'] ?? '').toString();
        final set = titles[quizId];
        final item = LibItem(kind: 'quiz', id: quizId, title: set?.title ?? 'Deleted quiz', emoji: '', subtitle: '', count: 0);
        Library.apply(<LibItem>[item]);
        out.add(BoardRow(
          pid: p.id,
          student: p.name,
          key: key,
          cls: Library.classById(item.classId.isNotEmpty ? item.classId : p.libClass)?.name ?? '',
          subject: Library.subjectById(item.subjectId)?.name ?? '',
          chapter: item.chapter,
          quiz: item.title,
          q: QuizQuestion.fromJson(Map<String, dynamic>.from(v['q'] as Map)),
          given: (v['given'] ?? '').toString(),
          wrong: _int(v['w']),
          correct: _int(v['c']),
          streak: _int(v['s']),
          lastAt: _int(v['at']),
          status: (v['status'] ?? '').toString(),
        ));
      });
    }
    out.sort((BoardRow a, BoardRow b) => b.wrong != a.wrong ? b.wrong.compareTo(a.wrong) : b.lastAt.compareTo(a.lastAt));
    return out;
  }

  /// Makes (and saves) a new quiz from the chosen rows. count 0 = all questions.
  static Future<QuizSet?> createQuiz(List<BoardRow> rows, {required String name, int count = 0, bool mostWrongFirst = false}) async {
    final unique = <String, BoardRow>{};
    final wrongTotal = <String, int>{};
    for (final r in rows) {
      unique.putIfAbsent(r.key, () => r);
      wrongTotal[r.key] = (wrongTotal[r.key] ?? 0) + r.wrong;
    }
    if (unique.isEmpty) return null;
    var picked = unique.values.toList()..shuffle(math.Random());
    if (mostWrongFirst) picked.sort((BoardRow a, BoardRow b) => wrongTotal[b.key]!.compareTo(wrongTotal[a.key]!));
    if (count > 0 && picked.length > count) picked = picked.sublist(0, count);
    String same(String Function(BoardRow) of) => picked.map(of).toSet().length == 1 ? of(picked.first) : '';
    final set = QuizSet(
      id: 'teach_${DateTime.now().microsecondsSinceEpoch}',
      title: name.trim().isEmpty ? 'Practice quiz' : name.trim(),
      emoji: '🎯',
      lang: '',
      questions: <QuizQuestion>[for (final r in picked) r.q],
      cls: same((BoardRow r) => r.cls),
      subject: same((BoardRow r) => r.subject),
    );
    await QuizStore.save(set);
    // students who only see selected quizzes must also see this one
    final ids = rows.map((BoardRow r) => r.pid).toSet();
    var changed = false;
    for (final p in PlayerStore.players) {
      if (ids.contains(p.id) && p.quizIds != null) {
        p.quizIds = <String>[...p.quizIds!, set.id];
        changed = true;
      }
    }
    if (changed) await PlayerStore.save();
    return set;
  }
}
