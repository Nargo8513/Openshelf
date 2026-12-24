import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../services/family_parcels.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'parcel_painter.dart';
import 'surprise_dialog.dart' show formatMoment;

/// Says that a parcel waits, at the top of a list. Nothing without a parcel.
class ParcelBanner extends ConsumerStatefulWidget {
  const ParcelBanner({super.key});

  @override
  ConsumerState<ParcelBanner> createState() => _ParcelBannerState();
}

class _ParcelBannerState extends ConsumerState<ParcelBanner> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parcels = ref.watch(parcelsProvider).value ?? const <FamilyParcel>[];
    _timer?.cancel();
    if (parcels.isEmpty) return const SizedBox.shrink();
    String t(String fr, String en) => familyText(context, fr, en);
    final now = DateTime.now();
    final first = parcels.first;
    final ready = first.canOpen(now);
    if (!ready) {
      // The text changes by itself when the time comes.
      final left = first.opensAt.difference(now) + const Duration(seconds: 1);
      _timer = Timer(left < const Duration(hours: 1) ? left : const Duration(hours: 1), () => setState(() {}));
    }
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: ready ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: SizedBox.square(dimension: 44, child: CustomPaint(painter: ParcelPainter(style: first.uid.hashCode))),
          title: Text(
              ready
                  ? t('Un paquet à ouvrir !', 'A parcel to open!')
                  : parcels.length == 1
                      ? t('Un paquet t\'attend', 'A parcel is waiting')
                      : t('${parcels.length} paquets t\'attendent', '${parcels.length} parcels are waiting'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(ready
              ? t('De la part de ${first.sender}', 'From ${first.sender}')
              : t('À ouvrir le ${formatMoment(context, first.opensAt)}', 'To open on ${formatMoment(context, first.opensAt)}')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () =>
              Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ParcelView(parcel: first))),
        ),
      ),
    );
  }
}

/// One parcel: a countdown, then three tears, each with a clue.
class ParcelView extends ConsumerStatefulWidget {
  final FamilyParcel parcel;
  final DateTime Function() now;
  const ParcelView({super.key, required this.parcel, this.now = DateTime.now});

  @override
  ConsumerState<ParcelView> createState() => _ParcelViewState();
}

class _ParcelViewState extends ConsumerState<ParcelView> with TickerProviderStateMixin {
  static const _tears = 3;

  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final _reveal = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  Timer? _clock;
  int _torn = 0;
  int _shaken = 0;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    if (!widget.parcel.canOpen(widget.now())) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (widget.parcel.canOpen(widget.now())) timer.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _shake.dispose();
    _tear.dispose();
    _reveal.dispose();
    super.dispose();
  }

  String _t(String fr, String en) => familyText(context, fr, en);

  List<String> get _clues {
    final parcel = widget.parcel;
    final game = parcel.game;
    final title = parcel.title.trim();
    final letters = title.replaceAll(RegExp(r'[\s\W]', unicode: true), '').length;
    final (low, high) = (game.minPlayers ?? game.maxPlayers, game.maxPlayers ?? game.minPlayers);
    final facts = [
      if (parcel.isGame && low != null)
        low == high
            ? _t('Ça se joue à $low.', 'It is for $low players.')
            : _t('Ça se joue de $low à $high.', 'It is for $low to $high players.'),
      if (parcel.isGame && game.minutes != null)
        _t('Une partie dure environ ${game.minutes} minutes.', 'A game lasts about ${game.minutes} minutes.')
      else if (!parcel.isGame)
        _t('Ça se lit.', 'It is something to read.'),
      if (parcel.isGame && game.age != null) _t('Dès ${game.age} ans.', 'From age ${game.age}.'),
      if (letters > 1) _t('Son nom a $letters lettres.', 'Its name has $letters letters.'),
      if (title.isNotEmpty)
        _t('Il commence par « ${title.characters.first.toUpperCase()} ».',
            'It starts with "${title.characters.first.toUpperCase()}".'),
    ];
    // The first letter always comes last: it says the most.
    return facts.length < _tears ? facts : [facts.first, facts[1], facts.last];
  }

  String get _noise => switch (_shaken % 4) {
        1 => _t('Ça bouge là-dedans…', 'Something moves in there…'),
        2 => _t('Cloc, cloc.', 'Clonk, clonk.'),
        3 => _t('Ce n\'est pas des chaussettes.', 'These are not socks.'),
        _ => _t('Doucement !', 'Easy!'),
      };

  void _tap() {
    if (_open) return;
    if (!widget.parcel.canOpen(widget.now())) {
      HapticFeedback.lightImpact();
      _shake.forward(from: 0);
      setState(() => _shaken++);
      return;
    }
    if (_tear.isAnimating) return;
    HapticFeedback.mediumImpact();
    setState(() => _torn++);
    _tear.forward(from: 0).then((_) {
      if (mounted && _torn >= _tears) unawaited(_unwrap());
    });
  }

  Future<void> _unwrap() async {
    HapticFeedback.heavyImpact();
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _open = true);
    unawaited(_reveal.forward(from: 0));
    try {
      await FamilyParcels.open(container.read(databaseProvider), widget.parcel.uid);
      container.invalidate(parcelsProvider);
      // Brings the record into the library.
      unawaited(container.read(familySyncProvider.notifier).sync());
    } catch (e) {
      debugPrint('Opening a parcel failed: $e');
    }
  }

  String _left(Duration left) {
    final (days, hours, minutes, seconds) =
        (left.inDays, left.inHours % 24, left.inMinutes % 60, left.inSeconds % 60);
    String two(int n) => '$n'.padLeft(2, '0');
    final time = '${two(hours)}:${two(minutes)}:${two(seconds)}';
    return days == 0 ? time : _t('$days j $time', '$days d $time');
  }

  @override
  Widget build(BuildContext context) {
    final parcel = widget.parcel;
    final theme = Theme.of(context);
    final ready = parcel.canOpen(widget.now());
    final clues = _clues;
    return Scaffold(
      appBar: AppBar(title: Text(_t('De la part de ${parcel.sender}', 'From ${parcel.sender}'))),
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: max(0, constraints.maxHeight - 48)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: _open ? _content(theme) : [
                      Semantics(
                        button: true,
                        label: _t('Le paquet', 'The parcel'),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _tap,
                          child: AnimatedBuilder(
                            animation: Listenable.merge([_shake, _tear]),
                            builder: (context, _) {
                              final swing = sin(_shake.value * pi * 6) * (1 - _shake.value) * 0.09;
                              final torn = _torn == 0 ? 0.0 : (_torn - 1 + Curves.easeOut.transform(_tear.value)) / _tears;
                              return Transform.rotate(
                                angle: swing,
                                child: SizedBox.square(
                                  dimension: min(260, constraints.maxWidth - 48),
                                  child: CustomPaint(painter: ParcelPainter(style: parcel.uid.hashCode, torn: torn)),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      if (!ready) ...[
                        Text(_left(parcel.opensAt.difference(widget.now()) + const Duration(seconds: 1)),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold, fontFeatures: const [FontFeature.tabularFigures()])),
                        const SizedBox(height: 4),
                        Text(_t('À ouvrir le ${formatMoment(context, parcel.opensAt)}',
                            'To open on ${formatMoment(context, parcel.opensAt)}'), textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Text(_shaken == 0 ? _t('Tu peux le secouer.', 'You may shake it.') : _noise,
                            textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                      ] else ...[
                        Text(
                            switch (_torn) {
                              0 => _t('Touche le paquet pour le déchirer', 'Tap the parcel to tear it'),
                              1 => _t('Encore !', 'Again!'),
                              _ => _t('Presque…', 'Nearly…'),
                            },
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        // A clue per tear, kept on screen.
                        for (final clue in clues.take(_torn))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(clue, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_open)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _reveal,
                builder: (context, _) => CustomPaint(painter: ConfettiPainter(_reveal.value)),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _content(ThemeData theme) {
    final parcel = widget.parcel;
    final author = parcel.author.trim();
    return [
      ScaleTransition(
        scale: CurvedAnimation(parent: _reveal, curve: const Interval(0, 0.35, curve: Curves.elasticOut)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: parcel.cover == null
              ? SizedBox.square(
                  dimension: 200,
                  child: ColoredBox(
                      color: theme.colorScheme.primaryContainer,
                      child: Icon(parcel.isGame ? Icons.casino : Icons.menu_book, size: 96)))
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320, maxWidth: 300),
                  child: Image.memory(parcel.cover!,
                      errorBuilder: (_, _, _) => Icon(parcel.isGame ? Icons.casino : Icons.menu_book, size: 96)),
                ),
        ),
      ),
      const SizedBox(height: 24),
      Text(parcel.title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
      if (author.isNotEmpty) Text(author, textAlign: TextAlign.center),
      const SizedBox(height: 16),
      Text(
          parcel.isGame
              ? _t('Il rejoint votre ludothèque.', 'It joins your games.')
              : _t('Il rejoint votre bibliothèque.', 'It joins your library.'),
          textAlign: TextAlign.center),
      const SizedBox(height: 16),
      FilledButton(onPressed: () => Navigator.pop(context), child: Text(_t('Super !', 'Great!'))),
    ];
  }
}
