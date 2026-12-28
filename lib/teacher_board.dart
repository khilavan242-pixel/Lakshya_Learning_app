import 'dart:io';
import 'package:flutter/material.dart';
import 'kids_ui.dart';
import 'parent_zone.dart';
import 'phone_manager.dart';
import 'pin_pad.dart';
import 'quiz_game.dart';
import 'quiz_records.dart';
import 'speech_service.dart';

// ======================================================================
// TEACHER RE-LEARN BOARD (TV / app screen). The phone version with column
// filters is the web page in teacher_page.dart.
// ======================================================================

/// Asks for the Parent PIN (if one is set) and then opens the board.
Future<void> openTeacherBoard(BuildContext context) async {
  final pin = await ParentPrefs.pin();
  if (!context.mounted) return;
  if (pin.isNotEmpty) {
    final ok = await showDialog<bool>(context: context, builder: (_) => _PinDialog(pin: pin));
    if (ok != true || !context.mounted) return;
  }
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TeacherBoardScreen()));
}

class _PinDialog extends StatefulWidget {
  final String pin;
  const _PinDialog({required this.pin});
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String _entry = '';
  String _msg = '';

  @override
  Widget build(BuildContext context) {
    final s = uiScale(context);
    return Dialog(
      backgroundColor: const Color(0xFF1E1B4B),
      child: SingleChildScrollView(
        padding: EdgeInsets.all(22 * s),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Teacher: enter PIN', style: kidText(22 * s)),
          SizedBox(height: 10 * s),
          PinPad(
            value: _entry,
            s: s,
            onChanged: (String v) => setState(() => _entry = v),
            onSubmit: () {
              if (_entry == widget.pin) {
                Navigator.pop(context, true);
              } else {
                setState(() {
                  _entry = '';
                  _msg = 'Wrong PIN';
                });
              }
            },
          ),
          if (_msg.isNotEmpty) Text(_msg, style: kidText(16 * s, c: const Color(0xFFFF8A80))),
        ]),
      ),
    );
  }
}

class TeacherBoardScreen extends StatefulWidget {
  const TeacherBoardScreen({super.key});
  @override
  State<TeacherBoardScreen> createState() => _TeacherBoardScreenState();
}

const List<String> _filterNames = <String>['Student', 'Class', 'Subject', 'Chapter', 'Level', 'Status', 'Times wrong', 'Date'];
const List<String> _timesChoices = <String>['1 or more', '2 or more', '3 or more', '5 or more'];
const List<String> _dateChoices = <String>['Today', 'Last 7 days', 'Last 30 days'];

class _TeacherBoardScreenState extends State<TeacherBoardScreen> {
  List<BoardRow> _all = <BoardRow>[];
  final Map<String, String> _f = <String, String>{}; // filter name -> chosen value
  bool _wrongOnly = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await QuizLog.rows();
    if (!mounted) return;
    setState(() {
      _all = rows;
      _loading = false;
    });
  }

  String _value(BoardRow r, String name) {
    switch (name) {
      case 'Student':
        return r.student;
      case 'Class':
        return r.cls;
      case 'Subject':
        return r.subject;
      case 'Chapter':
        return r.chapter;
      case 'Level':
        return r.level;
      case 'Status':
        return r.statusName;
    }
    return '';
  }

  bool _matches(BoardRow r) {
    if (_wrongOnly && r.wrong == 0) return false;
    for (final e in _f.entries) {
      if (e.key == 'Times wrong') {
        if (r.wrong < int.parse(e.value.split(' ').first)) return false;
      } else if (e.key == 'Date') {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final back = e.value == 'Today' ? 0 : (e.value == 'Last 7 days' ? 6 : 29);
        if (r.lastAt < today.subtract(Duration(days: back)).millisecondsSinceEpoch) return false;
      } else if (_value(r, e.key) != e.value) {
        return false;
      }
    }
    return true;
  }

  List<BoardRow> get _shown => _all.where(_matches).toList();

  Future<String?> _choose(String title, List<String> options) {
    final s = uiScale(context);
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: const Color(0xFF1E1B4B),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(20 * s),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: kidText(24 * s)),
            SizedBox(height: 14 * s),
            Wrap(alignment: WrapAlignment.center, spacing: 10 * s, runSpacing: 10 * s, children: [
              for (var i = 0; i < options.length; i++)
                ActionButton(s: s, icon: Icons.check_rounded, label: options[i], color: const Color(0xFF3949AB), autofocus: i == 0, onPressed: () => Navigator.pop(ctx, options[i])),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _pickFilter(String name) async {
    List<String> options;
    if (name == 'Times wrong') {
      options = _timesChoices;
    } else if (name == 'Date') {
      options = _dateChoices;
    } else {
      options = _all.map((BoardRow r) => _value(r, name)).where((String v) => v.isNotEmpty).toSet().toList()..sort();
    }
    final v = await _choose(name, <String>['All', ...options]);
    if (v == null || !mounted) return;
    setState(() {
      if (v == 'All') {
        _f.remove(name);
      } else {
        _f[name] = v;
      }
    });
  }

  Future<void> _mark(List<BoardRow> rows, String status) async {
    await QuizLog.setStatus(<({String pid, String key})>[for (final r in rows) (pid: r.pid, key: r.key)], status);
    await _load();
  }

  Future<void> _markAll() async {
    final rows = _shown.where((BoardRow r) => r.wrong > 0).toList();
    if (rows.isEmpty) return;
    final v = await _choose('Mark ${rows.length} row(s) as', <String>['Re-taught', 'Remembered', 'Cancel']);
    if (v == 'Re-taught') await _mark(rows, 'retaught');
    if (v == 'Remembered') await _mark(rows, 'remembered');
  }

  Future<void> _createQuiz() async {
    final rows = _shown;
    if (rows.isEmpty) {
      showKidsSnack(context, 'No rows to make a quiz from.');
      return;
    }
    final count = await _choose('How many questions?', <String>['All', '5', '10', '20']);
    if (count == null || !mounted) return;
    final order = await _choose('Order', <String>['Random', 'Most wrong first']);
    if (order == null || !mounted) return;
    final d = DateTime.now();
    final who = _f['Student'] ?? _f['Class'] ?? 'Class';
    final set = await QuizLog.createQuiz(rows,
        name: '$who ${_f['Subject'] ?? 'practice'} ${d.day}-${d.month} ${d.hour}.${d.minute.toString().padLeft(2, '0')}',
        count: int.tryParse(count) ?? 0,
        mostWrongFirst: order != 'Random');
    if (set == null || !mounted) return;
    final next = await _choose('Saved "${set.title}" (${set.questions.length} questions)', <String>['Play now', 'Later']);
    if (next != 'Play now' || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => QuizPlayScreen(
          title: set.title,
          emoji: set.emoji,
          scoreId: set.id,
          builder: () => <QuizItem>[for (final q in set.questions) QuizItem(set.id, q)],
        ),
      ),
    );
    await _load();
  }

  Future<void> _teach(List<BoardRow> rows, int index) async {
    await showDialog<void>(context: context, builder: (_) => _TeachDialog(rows: rows, index: index));
    Speaker.instance.stop();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = uiScale(context);
    final rows = _shown;
    int count(String level) => rows.where((BoardRow r) => r.level == level).length;
    Widget button(IconData icon, String label, Color color, VoidCallback onTap, {bool autofocus = false}) =>
        ActionButton(s: s, icon: icon, label: label, color: color, autofocus: autofocus, onPressed: onTap);

    return ScreenFrame(
      title: '👩‍🏫 Teacher Board',
      actions: [
        button(Icons.smartphone_rounded, 'Open on phone', const Color(0xFF00BFA5), () async {
          await showPhoneManager(context, path: '/teacher');
          await _load();
        }),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : ListView(
              padding: EdgeInsets.all(8 * s),
              children: [
                Wrap(spacing: 10 * s, runSpacing: 10 * s, children: [
                  button(Icons.filter_list_rounded, _wrongOnly ? 'Show: Wrong answers' : 'Show: All answered', const Color(0xFFFF7043), () => setState(() => _wrongOnly = !_wrongOnly), autofocus: true),
                  for (final name in _filterNames) button(Icons.arrow_drop_down_rounded, '$name: ${_f[name] ?? 'All'}', const Color(0xFF5C6BC0), () => _pickFilter(name)),
                  button(Icons.clear_rounded, 'Clear filters', const Color(0xFF64748B), () => setState(_f.clear)),
                  button(Icons.done_all_rounded, 'Mark all shown', const Color(0xFF22C55E), _markAll),
                  button(Icons.quiz_rounded, 'Create Quiz', const Color(0xFFEC407A), _createQuiz),
                ]),
                SizedBox(height: 10 * s),
                Text('${rows.length} rows   🟢 Fluent ${count('Fluent')}   🟡 Learning ${count('Learning')}   🔴 Weak ${count('Weak')}   🔵 Revise ${count('Revise')}', style: kidText(17 * s)),
                SizedBox(height: 8 * s),
                if (rows.isEmpty) Text(_all.isEmpty ? 'No quiz answers yet. Rows appear after students play a quiz.' : 'Nothing matches these filters.', style: kidText(18 * s)),
                for (var i = 0; i < rows.length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: 8 * s),
                    child: TVFocusable(
                      scale: 1.01,
                      onPressed: () => _teach(rows, i),
                      builder: (BuildContext context, bool focused) => Container(
                        padding: EdgeInsets.all(12 * s),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(focused ? 0.55 : 0.3),
                          borderRadius: BorderRadius.circular(16 * s),
                          border: Border.all(color: focused ? Colors.white : Colors.white24, width: focused ? 3 : 1),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${rows[i].student}  •  ${<String>[rows[i].cls, rows[i].subject, rows[i].chapter.isEmpty ? rows[i].quiz : rows[i].chapter].where((String v) => v.isNotEmpty).join(' / ')}', style: kidText(14 * s, w: FontWeight.w600)),
                          Text(rows[i].q.question, style: kidText(19 * s), maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text('Answer: ${quizAnswerText(rows[i].q)}${rows[i].given.isEmpty ? '' : '   •   Student said: ${rows[i].given}'}', style: kidText(14 * s, w: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text('Wrong ${rows[i].wrong}  •  ${rows[i].level}  •  ${rows[i].statusName}', style: kidText(14 * s, w: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// The question in large letters for re-teaching, with the status buttons.
class _TeachDialog extends StatefulWidget {
  final List<BoardRow> rows;
  final int index;
  const _TeachDialog({required this.rows, required this.index});
  @override
  State<_TeachDialog> createState() => _TeachDialogState();
}

class _TeachDialogState extends State<_TeachDialog> {
  late int _i = widget.index;
  BoardRow get _r => widget.rows[_i];

  Future<void> _mark(String status) async {
    await QuizLog.setStatus(<({String pid, String key})>[(pid: _r.pid, key: _r.key)], status);
    if (mounted) setState(() => _r.status = _r.wrong > 0 ? status : _r.status);
  }

  void _read() => Speaker.instance.speakAll(<String>[_r.q.question, quizAnswerText(_r.q), _r.q.explanation]);

  @override
  Widget build(BuildContext context) {
    final s = uiScale(context);
    final q = _r.q;
    final img = q.image;
    Widget button(IconData icon, String label, Color color, VoidCallback onTap, {bool autofocus = false}) =>
        ActionButton(s: s, icon: icon, label: label, color: color, autofocus: autofocus, onPressed: onTap);
    return Dialog(
      backgroundColor: const Color(0xFF1E1B4B),
      insetPadding: EdgeInsets.all(24 * s),
      child: SingleChildScrollView(
        padding: EdgeInsets.all(24 * s),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${_r.student}  •  ${_i + 1}/${widget.rows.length}  •  ${_r.statusName}', style: kidText(16 * s)),
          SizedBox(height: 10 * s),
          if (img.isNotEmpty) SizedBox(height: 180 * s, child: img.startsWith('assets/') ? Image.asset(img) : Image.file(File(img))),
          Text(q.shown, textAlign: TextAlign.center, style: kidText(30 * s)),
          SizedBox(height: 10 * s),
          if (q.isChoice)
            for (var k = 0; k < q.options.length; k++)
              Text('${k == q.correctIndex ? '✅' : '▫️'} ${q.options[k]}', textAlign: TextAlign.center, style: kidText(22 * s))
          else
            Text('✅ ${quizAnswerText(q)}', textAlign: TextAlign.center, style: kidText(26 * s)),
          if (q.explanation.isNotEmpty) Text('💡 ${q.explanation}', textAlign: TextAlign.center, style: kidText(18 * s, w: FontWeight.w600)),
          SizedBox(height: 16 * s),
          Wrap(alignment: WrapAlignment.center, spacing: 10 * s, runSpacing: 10 * s, children: [
            button(Icons.volume_up_rounded, 'Read', const Color(0xFF00ACC1), _read, autofocus: true),
            if (_r.wrong > 0) button(Icons.school_rounded, 'Re-taught', const Color(0xFFF59E0B), () => _mark('retaught')),
            if (_r.wrong > 0) button(Icons.check_circle_rounded, 'Remembered', const Color(0xFF22C55E), () => _mark('remembered')),
            if (_i > 0) button(Icons.skip_previous_rounded, 'Previous', const Color(0xFF6366F1), () => setState(() => _i--)),
            if (_i + 1 < widget.rows.length) button(Icons.skip_next_rounded, 'Next', const Color(0xFF6366F1), () => setState(() => _i++)),
            button(Icons.close_rounded, 'Close', const Color(0xFF64748B), () => Navigator.pop(context)),
          ]),
        ]),
      ),
    );
  }
}
