import 'guided_answer.dart';

class GuidedDialogueChoices {
  final _played = <(int, String), ({double start, Map reply})>{};

  void clear() => _played.clear();

  Set<String> rewind(int lesson, double destination) {
    final cleared = <String>{};
    _played.removeWhere((key, entry) {
      if (key.$1 != lesson || destination > entry.start) return false;
      cleared.add(key.$2);
      return true;
    });
    return cleared;
  }

  Map? chosenReply(Map invitation, String answer) {
    final reply = guidedSuccessReply(invitation, answer);
    return !identical(reply, invitation) && reply?['choiceId'] is String
        ? reply
        : null;
  }

  void remember(int lesson, double start, Map invitation, Map reply) {
    final key = invitation['choiceKey'];
    if (key is String && reply['choiceId'] is String) {
      _played[(lesson, key)] = (start: start, reply: reply);
    }
  }

  Map? priorReply(int lesson, Map invitation) {
    final followUp = invitation['followUp'];
    final key = followUp is Map ? followUp['choiceKey'] : null;
    return key is String ? _played[(lesson, key)]?.reply : null;
  }

  Map? practice(int lesson, Map invitation) {
    final followUp = invitation['followUp'];
    if (followUp == null) return invitation;
    if (followUp is! Map || followUp['paths'] is! Map) return null;
    final id = priorReply(lesson, invitation)?['choiceId'];
    final path = (followUp['paths'] as Map)[id];
    if (path is! Map ||
        path['responseRule'] is! Map ||
        path['successClip'] is! String ||
        path['resultBoard'] is! Map) {
      return null;
    }
    return {...invitation, ...path};
  }
}
