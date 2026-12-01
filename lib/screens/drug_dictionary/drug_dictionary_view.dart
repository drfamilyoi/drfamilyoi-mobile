import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../prototype/design.dart';
import '../orders/medicine_product_image.dart';
import 'drug_dictionary_controller.dart';
import 'drug_dictionary_repository.dart';

class DrugSelection {
  final String id;
  final DrugDictionaryRepository repository;
  const DrugSelection(this.id, this.repository);
}

class DrugDictionaryView extends StatefulWidget {
  final DrugDictionaryRepository? repository;
  final String? detailRoute;
  final String title;
  final Widget? shopCart;
  final Widget? browseIntro;
  final bool showProductImages;
  final bool embedded;

  /// Mở màn là bàn phím bật sẵn ở ô tìm — cho lối vào từ một ô tìm kiếm khác
  /// (trang chủ dược sĩ).
  final bool autofocus;

  /// Chọn một thuốc thay vì mở chi tiết (p59: thuốc thay thế).
  final void Function(DrugEntry entry)? onPick;
  const DrugDictionaryView({
    super.key,
    this.repository,
    this.detailRoute,
    this.title = 'Tra cứu dược thư',
    this.shopCart,
    this.browseIntro,
    this.showProductImages = false,
    this.embedded = false,
    this.autofocus = false,
    this.onPick,
  });
  @override
  State<DrugDictionaryView> createState() => _DrugDictionaryViewState();
}

class _DrugDictionaryViewState extends State<DrugDictionaryView> {
  late final DrugDictionaryController controller;
  final input = TextEditingController();

  @override
  void initState() {
    super.initState();
    controller = DrugDictionaryController(
      widget.repository ?? SupabaseDrugDictionaryRepository(),
    );
    controller.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    controller.dispose();
    input.dispose();
    super.dispose();
  }

  void _open(DrugEntry entry) {
    if (widget.onPick case final pick?) return pick(entry);
    final selection = DrugSelection(entry.id, controller.repository);
    if (widget.detailRoute != null) {
      Navigator.of(
        context,
      ).pushNamed(widget.detailRoute!, arguments: selection);
    } else {
      Navigator.of(context).push(
        ConnectedMaterialPageRoute<void>(
          offlineMessage: 'Bạn vẫn có thể xem thông tin thuốc đã lưu trên máy.',
          builder: (_) => DrugDetailView(
            selection: selection,
            showProductImages: widget.showProductImages,
          ),
        ),
      );
    }
  }

  bool get _shopping => widget.shopCart != null || widget.browseIntro != null;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 14),
          child: TextField(
            controller: input,
            autofocus: widget.autofocus,
            onChanged: controller.setQuery,
            onSubmitted: (_) => controller.submit(),
            textInputAction: TextInputAction.search,
            style: serif(15),
            decoration: InputDecoration(
              labelText: 'Tìm thuốc',
              hintText: !_shopping
                  ? 'Tên thuốc, hoạt chất hoặc số đăng ký'
                  : 'VD: Paracetamol',
              helperText: widget.browseIntro != null
                  ? 'Tên thuốc, hoạt chất hoặc số đăng ký'
                  : !_shopping
                  ? 'Nhập ít nhất 2 ký tự'
                  : null,
              helperMaxLines: 2,
              enabledBorder: widget.browseIntro == null
                  ? null
                  : OutlineInputBorder(
                      borderRadius: BorderRadius.circular(T.cardRadius),
                      borderSide: const BorderSide(color: T.line),
                    ),
              prefixIcon: const PhosphorIcon(
                PhosphorIconsRegular.magnifyingGlass,
                size: 22,
                color: T.green,
              ),
              suffixIcon: widget.browseIntro != null && input.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      icon: const PhosphorIcon(
                        PhosphorIconsRegular.x,
                        size: 18,
                      ),
                      onPressed: () {
                        input.clear();
                        controller.setQuery('');
                      },
                    ),
              filled: true,
              fillColor: T.shell,
            ),
          ),
        ),
        Expanded(
          child: controller.loading
              ? const Center(child: CircularProgressIndicator())
              : CustomScrollView(
                  key: ValueKey(controller.query),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        T.pageH,
                        0,
                        T.pageH,
                        24,
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          if (controller.query.runes.length < 2)
                            SliverToBoxAdapter(
                              child:
                                  widget.browseIntro ??
                                  const _DictionaryIntro(),
                            )
                          else if (controller.entries.isEmpty)
                            SliverToBoxAdapter(
                              child: controller.error == null
                                  ? ShellCard(
                                      child: Text(
                                        'Không tìm thấy thuốc phù hợp. Hãy thử từ khóa khác.',
                                        style: serif(
                                          14,
                                          color: T.n700,
                                          height: 1.45,
                                        ),
                                      ),
                                    )
                                  : _Retry(
                                      message: controller.error!,
                                      onRetry: controller.retry,
                                    ),
                            )
                          else ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  '${controller.total} kết quả',
                                  style: serif(
                                    14,
                                    weight: FontWeight.w600,
                                    color: T.n700,
                                  ),
                                ),
                              ),
                            ),
                            PagedSliverList(
                              itemCount: controller.entries.length,
                              itemBuilder: (_, index) {
                                final entry = controller.entries[index];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: ShellCard(
                                    padding: EdgeInsets.zero,
                                    child: !_shopping
                                        ? _DrugResult(
                                            entry: entry,
                                            showProductImage:
                                                widget.showProductImages,
                                            onTap: () => _open(entry),
                                          )
                                        : _ShopResult(
                                            entry: entry,
                                            onTap: () => _open(entry),
                                          ),
                                  ),
                                );
                              },
                              footer: PageContinuation(
                                hasMore: controller.hasMore,
                                loading: controller.loadingMore,
                                error: controller.error,
                                onLoad: controller.error == null
                                    ? controller.loadMore
                                    : controller.retry,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
    if (widget.embedded) return content;
    return DrugDictionaryFrame(
      title: widget.title,
      shopCart: widget.shopCart,
      child: content,
    );
  }
}

class _DictionaryIntro extends StatelessWidget {
  const _DictionaryIntro();

  @override
  Widget build(BuildContext context) => ClinicalSpotlight(
    tint: T.infoTint,
    child: Column(
      children: [
        const ClinicalIllustration(ClinicalArt.dictionary, size: 112),
        const SizedBox(height: 8),
        Text(
          'Tìm thông tin thuốc',
          textAlign: TextAlign.center,
          style: serif(19, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Tìm thuốc theo tên, hoạt chất hoặc số đăng ký.',
          textAlign: TextAlign.center,
          style: serif(14, color: T.n700, height: 1.45),
        ),
      ],
    ),
  );
}

class _DrugResult extends StatelessWidget {
  final DrugEntry entry;
  final VoidCallback onTap;
  final bool showProductImage;
  const _DrugResult({
    required this.entry,
    required this.onTap,
    required this.showProductImage,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(T.cardRadius),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showProductImage)
              MedicineProductImage(url: entry.productImageUrl, size: 76)
            else
              const ExcludeSemantics(
                child: ClinicalGlyph(
                  PhosphorIconsRegular.pill,
                  size: 38,
                  tint: T.infoTint,
                  ink: T.infoInk,
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    style: serif(16, weight: FontWeight.w700, height: 1.35),
                  ),
                  const SizedBox(height: 4),
                  for (final key in const [
                    'hoat_chat_chinh',
                    'ham_luong',
                    'dang_bao_che',
                  ])
                    if (drugText(entry.data[key]) case final String value)
                      Text(
                        value,
                        style: serif(13, color: T.n700, height: 1.45),
                      ),
                  if (drugText(entry.data['so_dang_ky'])
                      case final String registration) ...[
                    const SizedBox(height: 5),
                    Text(
                      'Số đăng ký: $registration',
                      style: serif(12, color: T.n700),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            const ExcludeSemantics(
              child: PhosphorIcon(
                PhosphorIconsRegular.caretRight,
                size: 16,
                color: T.n600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ShopResult extends StatelessWidget {
  const _ShopResult({required this.entry, required this.onTap});

  final DrugEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final packaging = drugText(entry.data['dong_goi']);
    final form = drugText(entry.data['dang_bao_che']);
    final strength = drugText(entry.data['ham_luong']);
    final hasStrength =
        strength != null &&
        !entry.name
            .toLowerCase()
            .replaceAll(RegExp(r'\s+'), '')
            .contains(strength.toLowerCase().replaceAll(RegExp(r'\s+'), ''));
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(T.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              MedicineProductImage(url: entry.productImageUrl, size: 104),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      style: serif(16, weight: FontWeight.w700, height: 1.3),
                    ),
                    if (hasStrength || packaging != null || form != null) ...[
                      const SizedBox(height: 6),
                      if (hasStrength)
                        Text(strength, style: serif(13, color: T.n700)),
                      if ((packaging ?? form) case final String description)
                        Text(
                          description,
                          style: serif(13, color: T.n700, height: 1.4),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const ExcludeSemantics(
                child: Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 16,
                  color: T.n600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DrugDetailView extends StatefulWidget {
  final DrugSelection? selection;

  /// Nút dưới cùng (S64: "Thêm vào giỏ").
  final Widget Function(DrugEntry entry)? action;
  final Widget? shopCart;
  final bool showProductImages;
  const DrugDetailView({
    super.key,
    this.selection,
    this.showProductImages = false,
    this.action,
    this.shopCart,
  });
  @override
  State<DrugDetailView> createState() => _DrugDetailViewState();
}

class _DrugDetailViewState extends State<DrugDetailView> {
  DrugEntry? entry;
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final selection = widget.selection;
    if (selection == null) {
      loading = false;
      error = 'Vui lòng chọn một thuốc từ kết quả tìm kiếm.';
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await selection.repository.detail(selection.id);
      if (mounted) setState(() => entry = result);
    } catch (failure) {
      if (mounted) {
        setState(() => error = DrugDictionaryFailure.from(failure).message);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => DrugDictionaryFrame(
    title: widget.shopCart == null
        ? entry?.name ?? 'Chi tiết thuốc'
        : 'Chi tiết thuốc',
    shopCart: widget.shopCart,
    footer: !loading && error == null && entry != null
        ? widget.action?.call(entry!)
        : null,
    child: loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: SingleChildScrollView(
              child: _Retry(
                message: error!,
                onRetry: widget.selection == null ? null : _load,
              ),
            ),
          )
        : widget.shopCart != null
        ? _ShopProductDetail(entry: entry!)
        : ListView(
            padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 28),
            children: [
              if (widget.showProductImages && entry!.productImageUrl != null)
                _ProductPhoto(url: entry!.productImageUrl!)
              else
                ClinicalSpotlight(
                  tint: T.infoTint,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Thông tin sản phẩm',
                          style: serif(18, weight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const ClinicalIllustration(
                        ClinicalArt.dictionary,
                        size: 64,
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              ShellCard(child: _ProductFacts(entry: entry!)),
              _DrugGuidance(entry: entry!),
              const SectionLabel('Nguồn'),
              ShellCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thông tin sản phẩm: Cục Quản lý Dược (DAV).',
                      style: serif(14),
                    ),
                    if (entry!.monographs.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Dữ liệu bổ sung: chuyên luận hoạt chất (dược thư).',
                        style: serif(14),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
  );
}

class _ProductPhoto extends StatelessWidget {
  const _ProductPhoto({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => ShellCard(
    padding: const EdgeInsets.all(12),
    child: LayoutBuilder(
      builder: (_, constraints) => Center(
        child: MedicineProductImage(
          url: url,
          size: constraints.maxWidth.clamp(0.0, 280.0).toDouble(),
          backgroundColor: T.shell,
        ),
      ),
    ),
  );
}

class _ShopProductDetail extends StatelessWidget {
  const _ShopProductDetail({required this.entry});

  final DrugEntry entry;

  @override
  Widget build(BuildContext context) {
    final facts = <(String, String)>[
      for (final field in const {
        'hoat_chat_chinh': 'Hoạt chất',
        'ham_luong': 'Hàm lượng',
        'dong_goi': 'Quy cách',
        'dang_bao_che': 'Dạng bào chế',
        'cong_ty_san_xuat': 'Nhà sản xuất',
        'so_dang_ky': 'Số đăng ký',
      }.entries)
        if (drugText(entry.data[field.key]) case final String value)
          (field.value, value),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 24),
      children: [
        if (entry.productImageUrl case final String url) ...[
          _ProductPhoto(url: url),
          const SizedBox(height: 16),
        ],
        Semantics(
          header: true,
          child: Text(
            entry.name,
            style: serif(24, weight: FontWeight.w700, height: 1.25),
          ),
        ),
        if (entry.withdrawn || entry.expired) ...[
          const SizedBox(height: 8),
          Text(
            entry.withdrawn ? 'Đã rút số đăng ký' : 'Số đăng ký đã hết hạn',
            style: serif(14, color: T.red),
          ),
        ],
        if (facts.isNotEmpty) ...[
          const SectionLabel('Thông tin sản phẩm'),
          ShellCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                for (final (index, (label, value)) in facts.indexed) ...[
                  if (index > 0) const Divider(height: 1, color: T.n200),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(label, style: serif(14, color: T.n700)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: Text(
                            value,
                            style: serif(14, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        _DrugGuidance(entry: entry),
      ],
    );
  }
}

class _DrugGuidance extends StatelessWidget {
  const _DrugGuidance({required this.entry});

  final DrugEntry entry;

  static const sections = {
    'indications': 'Chỉ định',
    'dosage_instructions': 'Liều dùng',
    'administration_instructions': 'Cách dùng',
    'contraindications': 'Chống chỉ định',
    'side_effects': 'Tác dụng phụ',
    'interactions': 'Tương tác thuốc',
    'precautions': 'Thận trọng',
  };

  @override
  Widget build(BuildContext context) {
    final product = <(String, List<DrugSectionBlock>)>[];
    final reference = <(String, List<DrugSectionBlock>)>[];
    for (final section in sections.entries) {
      final blocks = entry.productSectionBlocks(section.key);
      if (blocks.isNotEmpty) {
        product.add((section.value, blocks));
      } else if (entry.monographSectionBlocks(section.key) case final fallback
          when fallback.isNotEmpty) {
        final title = section.key == 'dosage_instructions'
            ? 'Liều tham khảo theo hoạt chất'
            : section.value;
        reference.add((title, fallback));
      }
    }
    final hasDirections = entry
        .productSectionBlocks('dosage_instructions')
        .isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Hướng dẫn sử dụng'),
        if (!hasDirections)
          ShellCard(
            child: Text(
              'Chưa có dữ liệu liều dùng riêng cho sản phẩm này. '
              'Xem tờ hướng dẫn đi kèm thuốc hoặc hỏi dược sĩ.',
              style: serif(14, color: T.n700, height: 1.45),
            ),
          ),
        if (product.isNotEmpty) ...[
          if (!hasDirections) const SizedBox(height: 8),
          _GuidanceSections(
            sections: product,
            source: drugText(entry.data['source_url']),
          ),
        ],
        if (reference.isNotEmpty) ...[
          const SectionLabel('Thông tin theo hoạt chất'),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Thông tin tham khảo từ chuyên luận của từng hoạt chất.',
              style: serif(14, color: T.n700, height: 1.45),
            ),
          ),
          _GuidanceSections(sections: reference),
        ],
      ],
    );
  }
}

class _GuidanceSections extends StatelessWidget {
  const _GuidanceSections({required this.sections, this.source});

  final List<(String, List<DrugSectionBlock>)> sections;
  final String? source;

  @override
  Widget build(BuildContext context) => ShellCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (index, (title, blocks)) in sections.indexed) ...[
          if (index > 0)
            const Divider(height: 1, indent: 14, endIndent: 14, color: T.n200),
          ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            expandedAlignment: Alignment.centerLeft,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(title, style: serif(15, weight: FontWeight.w600)),
            children: [_SectionBody(blocks: blocks)],
          ),
        ],
        if (source case final String url)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(
                'Nguồn: $url',
                style: serif(12, color: T.n700),
              ),
            ),
          ),
      ],
    ),
  );
}

class DrugDictionaryFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? shopCart;
  final Widget? footer;
  const DrugDictionaryFrame({
    super.key,
    required this.title,
    required this.child,
    this.shopCart,
    this.footer,
  });
  // Nền sáng nên icon status bar phải tối. Không khai báo thì Android giữ kiểu
  // của màn trước: mở từ header đen của chế độ dược sĩ (p07, p11) là icon
  // trắng trên nền sáng, gần như không thấy.
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      backgroundColor: T.ground,
      body: ClinicalBackdrop(
        tint: T.infoTint,
        child: SafeArea(
          child: Column(
            children: [
              if (shopCart case final cart?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 8),
                  child: Row(
                    children: [
                      if (Navigator.of(context).canPop()) ...[
                        RoundIconButton(
                          PhosphorIconsRegular.arrowLeft,
                          tooltip: 'Quay lại',
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(title, style: titleStyle),
                        ),
                      ),
                      const SizedBox(width: 8),
                      cart,
                    ],
                  ),
                )
              else
                Masthead(
                  kicker: 'DƯỢC THƯ',
                  actions: [
                    IconButton(
                      tooltip: 'Thông tin y khoa',
                      icon: const PhosphorIcon(PhosphorIconsRegular.info),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          scrollable: true,
                          title: const Text('Lưu ý khi tra cứu thuốc'),
                          content: const Text(drugDisclaimer),
                          actions: [
                            TextButton(
                              onPressed: () =>
                                  Navigator.of(dialogContext).pop(),
                              child: const Text('Đóng'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  title: title,
                  back: Navigator.of(context).canPop(),
                  onBack: () => Navigator.of(context).maybePop(),
                ),
              Expanded(child: child),
              ?footer,
            ],
          ),
        ),
      ),
    ),
  );
}

/// One section's text as short bullet items, under the ingredient's name when it comes from a
/// monograph (Fu 18/11: easier to read than one long comma-separated paragraph).
class _SectionBody extends StatelessWidget {
  final List<DrugSectionBlock> blocks;
  const _SectionBody({required this.blocks});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, block) in blocks.indexed) ...[
          if (block.heading != null)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10, bottom: 4),
              child: Text(
                block.heading!,
                style: serif(15, weight: FontWeight.w600, color: T.green),
              ),
            ),
          if (block.items.length == 1)
            SelectableText(block.items.single, style: serif(15, height: 1.5))
          else
            for (final item in block.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: serif(15, height: 1.5, color: T.green)),
                    Expanded(
                      child: SelectableText(
                        item,
                        style: serif(15, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ],
    );
  }
}

class _ProductFacts extends StatelessWidget {
  final DrugEntry entry;
  const _ProductFacts({required this.entry});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final field in const {
        'hoat_chat_chinh': 'Hoạt chất',
        'ham_luong': 'Hàm lượng',
        'dang_bao_che': 'Dạng bào chế',
        'duong_dung': 'Đường dùng',
        'dong_goi': 'Quy cách đóng gói',
        'so_dang_ky': 'Số đăng ký',
        'cong_ty_san_xuat': 'Nhà sản xuất',
      }.entries)
        Text(
          '${field.value}: ${entry.field(field.key)}',
          style: serif(13, height: 1.5),
        ),
      if (entry.withdrawn)
        Text('Đã rút số đăng ký', style: serif(14, color: T.red)),
      if (entry.expired)
        Text('Số đăng ký đã hết hạn', style: serif(14, color: T.red)),
    ],
  );
}

class _Retry extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _Retry({required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    if (retry != null &&
        (message == drugConnectionMessage ||
            message == drugServerMessage ||
            message == drugTimeoutMessage)) {
      return ConnectionRetry(message: message, onRetry: retry);
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(message, textAlign: TextAlign.center),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    );
  }
}
