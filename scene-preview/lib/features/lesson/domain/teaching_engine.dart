/// Versioned course contract. Layout selection is authored, never inferred
/// from word count or the current audio/recognition state.
abstract final class TeachingEngineDocument {
  static const schema = 'snow-speaks.teaching-engine/1';
  static const layouts = {
    'stack',
    'overview',
    'relationships',
    'expressionComparison',
    'wordComparison',
    'vocabulary',
  };
  static void validate(Map<String, dynamic> document) {
    void require(bool valid, String message) {
      if (!valid) throw FormatException('Invalid teaching course: $message');
    }

    require(document['engine'] == schema, 'unsupported engine version');
    require(document['wordClasses'] is Map, 'wordClasses required');
    final steps = document['steps'];
    require(steps is List && steps.isNotEmpty, 'steps required');
    final ids = <String>{};
    for (final step in steps as List) {
      require(step is Map && step['id'] is String, 'stage id required');
      require(ids.add(step['id']), 'duplicate stage ${step['id']}');
    }
    final prior = <String>{};
    for (final step in steps) {
      for (final field in ['requiresAccepted', 'requiresHeard', 'requiresAudio']) {
        final gates = step[field];
        if (gates == null) continue;
        require(gates is List && gates.isNotEmpty, 'stage gates must be lists');
        for (final gate in gates as List) {
          require(gate is Map && gate['step'] is String && prior.contains(gate['step']),
              'stage gates must refer to preceding stages');
          final entry = gate as Map;
          if (field == 'requiresAudio') {
            final ids = entry['assetIds'];
            require(ids is List && ids.isNotEmpty && ids.every((id) =>
                id is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(id)),
                'protected audio must use explicit file identifiers');
          } else {
            final outcomes = entry['outcomes'];
            require(outcomes is List && outcomes.isNotEmpty && outcomes.every(
                (item) => item == 'passed' || field == 'requiresHeard' && item == 'heard'),
                'stage gate does not support the selected evidence');
            final branches = entry['branchIds'];
            require(branches == null || branches is List && branches.every((id) => id is String),
                'stage branch IDs must be explicit');
          }
        }
      }
      if (step['requiresOneResponseOf'] != null) {
        final gates = step['requiresOneResponseOf'];
        require(gates is List && gates.isNotEmpty, 'alternative response gates must be lists');
        for (final gate in gates as List) {
          require(gate is Map && prior.contains(gate['step']) &&
              gate['variants'] is List && gate['variants'].length >= 2,
              'response alternatives need a preceding stage');
          final branches = <String>{};
          for (final variant in (gate as Map)['variants'] as List) {
            require(variant is Map && variant['branchId'] is String &&
                branches.add(variant['branchId']) && variant['assetIds'] is List &&
                variant['assetIds'].isNotEmpty && (variant['assetIds'] as List).every(
                  (id) => id is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(id),
                ), 'each alternative needs a unique branch and its verified recording');
          }
        }
      }
      prior.add(step['id'] as String);
      for (final ref in [
        if (step['expressionFrom'] != null) step['expressionFrom'],
        ...?step['preferSuccessful'] as List?,
        ...?step['reviewCandidates'] as List?,
        ...?step['condition']?['smooth'] as List?,
        ...?step['condition']?['anySmooth'] as List?,
      ]) {
        require(ids.contains(ref), 'unknown stage reference $ref');
      }
      require(step['beforeAudio'] is List, 'beforeAudio required');
      if (step.containsKey('audioFocus')) {
        final clips = {
          ...step['beforeAudio'] as List,
          ...?step['afterAudio'] as List?,
          ...?step['knownAudio'] as List?,
          for (final branch in step['responseBranches'] as List? ?? const [])
            ...?branch['afterAudio'] as List?,
        };
        final focus = step['audioFocus'];
        require(focus is Map, 'audioFocus must be a map');
        for (final entry in (focus as Map).entries) {
          require(clips.contains(entry.key) && entry.value is List &&
              (entry.value as List).every((w) => w is String &&
                  RegExp(r"^[a-z]+(?:'[a-z]+)?$").hasMatch(w)),
              'audioFocus must identify a stage clip and lowercase words');
        }
      }
      if (step['practiceCondition'] != null) {
        require(step['practiceCondition']['unknown'] is String &&
            step['knownAudio'] is List, 'known-word explanation required');
      }
      if (step['afterOnSkip'] == true) {
        require(step['optional'] == true && (step['afterAudio'] as List).isNotEmpty,
            'optional skip extension required');
      }
      final branches = step['responseBranches'] ?? const [];
      require(branches is List, 'response branches must be a list');
      final branchIds = <String>{};
      for (final branch in branches) {
        require(branch is Map && branch['id'] is String &&
            branchIds.add(branch['id']) && branch['answers'] is List &&
            branch['afterBoard'] is List && branch['afterAudio'] is List &&
            (branch['afterAudio'] as List).isNotEmpty,
            'invalid response branch');
      }
      for (final board in [
        step['board'],
        if (step['afterBoard'] != null) step['afterBoard'],
        for (final branch in branches) branch['afterBoard'],
        ...?(step['expressionBoards'] as Map?)?.values,
        if (step['emptyExpressionBoard'] != null) step['emptyExpressionBoard'],
      ]) {
        require(board is List, 'board must be a list');
        if ((board as List).isEmpty) continue;
        final layout = board.first['layout'];
        require(layouts.contains(layout), 'unknown board layout $layout');
        if (layout == 'expressionComparison') {
          require(board.length >= 3, 'comparison groups required');
          for (final row in board.take(2)) {
            require(
              row['focusWords'] is List &&
                  (row['focusWords'] as List).every((w) => w is String),
              'explicit focusWords required',
            );
            require(
              {
                'besideMeaning',
                'besideExpression',
              }.contains(row['pronunciationPlacement']),
              'explicit pronunciationPlacement required',
            );
            require(
              row['focusFlex'] is int && row['focusFlex'] > 0,
              'positive focusFlex required',
            );
          }
          require(
            board.skip(3).every((b) => b['kind'] == 'note'),
            'comparison supports two expressions and trailing notes',
          );
        }
        bool kind(int i, String value) =>
            board.length > i && board[i]['kind'] == value;
        if (layout == 'overview')
          require(board.first['overview'] is List, 'overview rows required');
        if (layout == 'relationships')
          require(
            board.every((b) => b['kind'] == 'pair'),
            'relationship pairs required',
          );
        if (layout == 'expressionComparison' || layout == 'wordComparison') {
          require(
            kind(0, 'pair') && kind(1, 'pair') && kind(2, 'pronunciations'),
            'comparison groups required',
          );
        }
        if (layout == 'vocabulary')
          require(
            kind(0, 'english') &&
                kind(1, 'pronunciations') &&
                kind(2, 'meaning'),
            'vocabulary group required',
          );
        for (final block in board) {
          require(
            {
              'pair',
              'objects',
              'english',
              'pronunciations',
              'meaning',
              'caption',
              'note',
            }.contains(block['kind']),
            'unsupported block ${block['kind']}',
          );
          if (block['kind'] == 'objects') {
            final objects = block['objects'];
            require(layout == 'stack' && objects is List && objects.isNotEmpty,
                'objects require a stack and at least one item');
            final names = <String>{};
            for (final item in objects as List) {
              require(item is Map && item['asset'] is String &&
                  RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch(item['asset']) &&
                  item['meaning'] is String && (item['meaning'] as String).trim().isNotEmpty,
                  'object asset name and meaning required');
              require(names.add(item['asset']), 'duplicate object asset');
            }
            require(block['selected'] == null || names.contains(block['selected']),
                'selected object must belong to the board');
          } else if (block['kind'] == 'pronunciations') {
            require(
              block['words'] is List &&
                  (block['words'] as List).every((w) => w is String),
              'pronunciation words required',
            );
          } else {
            require(block['text'] is String, 'block text required');
          }
          if (block['kind'] == 'pair')
            require(block['meaning'] is String, 'pair meaning required');
        }
      }
    }
  }
}
