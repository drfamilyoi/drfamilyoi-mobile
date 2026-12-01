import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../prototype/design.dart';

class PrescriptionOcrPreview extends StatelessWidget {
  const PrescriptionOcrPreview({
    super.key,
    required this.file,
    required this.scanning,
  });

  final File? file;
  final bool scanning;

  Widget _placeholder() => Center(
    child: scanning
        ? const PhosphorIcon(
            PhosphorIconsRegular.scan,
            size: 58,
            color: T.greenTint,
          )
        : const ClinicalIllustration(ClinicalArt.medication, size: 108),
  );

  @override
  Widget build(BuildContext context) {
    final imageFile = file;
    return Container(
      key: const ValueKey('ocr-document-preview'),
      height: (MediaQuery.sizeOf(context).height * (scanning ? .40 : .25))
          .clamp(160.0, 340.0),
      padding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scanning ? T.dark2 : T.shell,
        borderRadius: BorderRadius.circular(T.dialogRadius),
        border: Border.all(color: scanning ? T.teal : T.n200),
      ),
      child: imageFile == null
          ? _placeholder()
          : Image.file(
              imageFile,
              fit: BoxFit.contain,
              semanticLabel: 'Ảnh đơn thuốc đã chọn',
              errorBuilder: (_, _, _) => _placeholder(),
            ),
    );
  }
}

class PrescriptionOcrProgress extends StatelessWidget {
  const PrescriptionOcrProgress({
    super.key,
    required this.file,
    required this.description,
    required this.onClose,
    this.footnote,
    this.footer,
  });

  final File? file;
  final String description;
  final VoidCallback onClose;
  final String? footnote;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: T.dark1,
    body: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ClinicalBackdrop(
        dark: true,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 8),
                child: Row(
                  children: [
                    RoundIconButton(
                      PhosphorIconsRegular.x,
                      tooltip: 'Đóng',
                      fill: T.dark3,
                      color: T.shell,
                      onTap: onClose,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Quét đơn thuốc',
                        style: serif(
                          20,
                          weight: FontWeight.w700,
                          color: T.shell,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 24),
                  children: [
                    PrescriptionOcrPreview(file: file, scanning: true),
                    const SizedBox(height: 16),
                    ShellCard(
                      radius: T.dialogRadius,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Đang đọc đơn thuốc',
                              style: serif(19, weight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            description,
                            style: serif(14, color: T.n700, height: 1.45),
                          ),
                          const SizedBox(height: 16),
                          const LinearProgressIndicator(
                            key: ValueKey('ocr-reading-progress'),
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                            minHeight: 6,
                            color: T.green,
                            backgroundColor: T.greenTint,
                            semanticsLabel: 'Đang xử lý ảnh đơn thuốc',
                          ),
                        ],
                      ),
                    ),
                    if (footnote case final text?) ...[
                      const SizedBox(height: 16),
                      Text(
                        text,
                        style: serif(13, color: T.greenTint, height: 1.45),
                      ),
                    ],
                  ],
                ),
              ),
              if (footer case final action?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
                  child: action,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
