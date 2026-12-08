import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:usisa_text_classifier/usisa_text_classifier.dart';

import 'message_checker.dart';

void main() => runApp(const UsisaDemoApp());

class UsisaDemoApp extends StatelessWidget {
  const UsisaDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Usisa Message Check',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const CheckerPage(),
    );
  }
}

/// Loads the trained model shipped as an app asset (no network needed).
Future<MessageChecker> loadChecker() async {
  final raw = await rootBundle.loadString('assets/model.json');
  final model = ComplementNaiveBayes.fromJson(
    jsonDecode(raw) as Map<String, dynamic>,
  );
  return MessageChecker(model);
}

const _samples = [
  'Congrats! Nanalo ka ng P5,000 bonus. Mag-register at mag-deposit ng '
      'P100 para ma-claim: luckyspin77.xyz',
  'GCash Advisory: Your account will be deactivated today. Verify here: '
      'gcash-verify.online',
  'Get 20% OFF at Jollibee with your Metrobank Credit Card until Sept 30. '
      'T&Cs apply.',
  'Hi! Scheduled maintenance tonight from 11PM to 2AM. Some app features '
      'will be unavailable. Thank you for your understanding.',
];

class CheckerPage extends StatefulWidget {
  const CheckerPage({super.key});

  @override
  State<CheckerPage> createState() => _CheckerPageState();
}

class _CheckerPageState extends State<CheckerPage> {
  final _controller = TextEditingController();
  late final Future<MessageChecker> _checker = loadChecker();
  CheckResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _check(MessageChecker checker) {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => _result = checker.check(text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Usisa Message Check')),
      body: FutureBuilder<MessageChecker>(
        future: _checker,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
                child: Text('Could not load model: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final checker = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _controller,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Paste a message to check',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _check(checker),
                icon: const Icon(Icons.shield_outlined),
                label: const Text('Check message'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final sample in _samples)
                    ActionChip(
                      label: Text(
                        sample.length > 28
                            ? '${sample.substring(0, 28)}…'
                            : sample,
                      ),
                      onPressed: () {
                        _controller.text = sample;
                        _check(checker);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 20),
              if (_result != null) ResultCard(result: _result!),
              const SizedBox(height: 20),
              Text(
                'Runs fully on this device. The message is never sent anywhere.',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }
}

class ResultCard extends StatelessWidget {
  const ResultCard({super.key, required this.result});

  final CheckResult result;

  @override
  Widget build(BuildContext context) {
    final (title, icon, color) = switch (result.verdict) {
      Verdict.likelySpam => ('Likely spam', Icons.gpp_bad, Colors.red),
      Verdict.caution => ('Be careful', Icons.warning_amber, Colors.orange),
      Verdict.looksNormal => (
          'Looks normal',
          Icons.verified_user,
          Colors.green
        ),
      Verdict.unknown => ('Not sure', Icons.help_outline, Colors.grey),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 32),
                const SizedBox(width: 12),
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
              ],
            ),
            const SizedBox(height: 12),
            for (final reason in result.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $reason'),
              ),
          ],
        ),
      ),
    );
  }
}
