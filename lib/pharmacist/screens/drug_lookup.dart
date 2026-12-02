import 'package:flutter/material.dart';
import '../../features/orders/product_images.dart';
import '../../screens/drug_dictionary/drug_dictionary_repository.dart';
import '../../screens/drug_dictionary/drug_dictionary_view.dart';

DrugDictionaryView _dictionary({
  String title = 'Tra cứu dược thư',
  bool autofocus = false,
}) => DrugDictionaryView(
  title: title,
  autofocus: autofocus,
  showProductImages: true,
  repository: SupabaseDrugDictionaryRepository(
    productImages: loadProductImages,
  ),
);

class P35DrugLookup extends StatelessWidget {
  const P35DrugLookup({super.key});
  @override
  Widget build(BuildContext context) => _dictionary(autofocus: true);
}

class P23InCallDrugLookup extends StatelessWidget {
  const P23InCallDrugLookup({super.key});
  @override
  Widget build(BuildContext context) =>
      _dictionary(title: 'Tra dược thư trong ca');
}
