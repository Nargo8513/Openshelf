import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/score_sheets.dart';
import '../settings/sections/family_section.dart' show familyText;

/// One deal of tarot, typed apart: the table only has its points.
class TarotDealForm extends StatefulWidget {
  final List<String> players;
  const TarotDealForm(this.players, {super.key});

  @override
  State<TarotDealForm> createState() => _TarotDealFormState();
}

class _TarotDealFormState extends State<TarotDealForm> {
  int? _taker;
  int? _partner;
  TarotContract _contract = TarotContract.guard;
  int _oudlers = 1;
  int? _won;
  int _petit = 0;
  int _handful = 0;
  TarotSlam _slam = TarotSlam.none;

  String _t(String fr, String en) => familyText(context, fr, en);

  Widget _choice<T>(String title, List<(T, String)> values, T selected, ValueChanged<T> onSelected) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          Wrap(spacing: 6, children: [
            for (final (value, name) in values)
              ChoiceChip(
                  label: Text(name),
                  showCheckmark: false,
                  selected: value == selected,
                  onSelected: (_) => setState(() => onSelected(value))),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final players = widget.players;
    final taker = _taker;
    final won = _won;
    final deal = taker == null || won == null
        ? null
        : TarotDeal(
            taker: taker,
            partner: _partner == taker ? null : _partner,
            contract: _contract,
            oudlers: _oudlers,
            won: won,
            petit: _petit,
            handful: _handful,
            slam: _slam);
    final trumps = switch (players.length) { 3 => (13, 15, 18), 4 => (10, 13, 15), _ => (8, 10, 13) };
    final points = deal == null ? 0 : deal.points(players.length)[deal.taker];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _choice<int?>(_t('Preneur', 'Taker'), [for (final (i, name) in players.indexed) (i, name)], _taker,
                  (v) => _taker = v),
              if (players.length == 5)
                _choice<int?>(
                    _t('Avec', 'With'),
                    [
                      (null, _t('Seul', 'Alone')),
                      for (final (i, name) in players.indexed) if (i != _taker) (i, name),
                    ],
                    _partner == _taker ? null : _partner,
                    (v) => _partner = v),
              _choice(_t('Contrat', 'Contract'), [for (final c in TarotContract.values) (c, _t(c.fr, c.en))], _contract,
                  (v) => _contract = v),
              _choice(_t('Bouts du preneur', 'Oudlers of the taker'), [for (var i = 0; i < 4; i++) (i, '$i')], _oudlers,
                  (v) => _oudlers = v),
              const SizedBox(height: 12),
              TextField(
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: _t('Points du preneur, sur 91', 'Points of the taker, out of 91'),
                    helperText: _t('Un demi-point va au camp qui gagne.', 'Half a point goes to the winning side.')),
                onChanged: (text) => setState(() {
                  final typed = int.tryParse(text);
                  _won = typed == null || typed > 91 ? null : typed;
                }),
              ),
              _choice(
                  _t('Petit au bout', 'Petit in the last trick'),
                  [(0, _t('Non', 'No')), (1, _t('Attaque', 'Attack')), (-1, _t('Défense', 'Defence'))],
                  _petit,
                  (v) => _petit = v),
              _choice(
                  _t('Poignée (${trumps.$1}, ${trumps.$2} ou ${trumps.$3} atouts)',
                      'Handful (${trumps.$1}, ${trumps.$2} or ${trumps.$3} trumps)'),
                  [(0, _t('Non', 'No')), (1, 'Simple'), (2, 'Double'), (3, 'Triple')],
                  _handful,
                  (v) => _handful = v),
              _choice(_t('Chelem', 'Slam'), [for (final s in TarotSlam.values) (s, _t(s.fr, s.en))], _slam,
                  (v) => _slam = v),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
                onPressed: deal == null ? null : () => Navigator.pop(context, deal),
                child: Text(
                    deal == null
                        ? _t('Choisis le preneur et tape ses points', 'Choose the taker and type the points')
                        : _t(
                            'Ajouter : ${deal.margin >= 0 ? 'réussi de ${deal.margin}' : 'chute de ${-deal.margin}'}, '
                                '${players[deal.taker]} ${points > 0 ? '+' : ''}$points',
                            'Add: ${deal.margin >= 0 ? 'made by ${deal.margin}' : 'down ${-deal.margin}'}, '
                                '${players[deal.taker]} ${points > 0 ? '+' : ''}$points'),
                    textAlign: TextAlign.center)),
          ),
        ),
      ]),
    );
  }
}
