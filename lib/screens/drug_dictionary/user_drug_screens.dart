import 'package:flutter/material.dart';
import 'drug_dictionary_view.dart';

// S36 · UC-47 dictionary search.
class S36 extends StatelessWidget {
  const S36({super.key});
  @override
  Widget build(BuildContext context) =>
      const DrugDictionaryView(detailRoute: 's37');
}

// S37 · Product selected from S36, never a hardcoded monograph.
class S37 extends StatelessWidget {
  const S37({super.key});
  @override
  Widget build(BuildContext context) {
    final argument = ModalRoute.of(context)?.settings.arguments;
    return DrugDetailView(
      selection: argument is DrugSelection ? argument : null,
    );
  }
}
