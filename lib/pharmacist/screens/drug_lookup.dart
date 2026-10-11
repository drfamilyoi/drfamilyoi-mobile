import 'package:flutter/material.dart';
import '../../screens/drug_dictionary/drug_dictionary_view.dart';

class P35DrugLookup extends StatelessWidget {
  const P35DrugLookup({super.key});
  @override
  Widget build(BuildContext context) => const DrugDictionaryView(autofocus: true);
}

class P23InCallDrugLookup extends StatelessWidget {
  const P23InCallDrugLookup({super.key});
  @override
  Widget build(BuildContext context) =>
      const DrugDictionaryView(title: 'Tra dược thư trong ca');
}
