"""Offline PDF evidence for DFOI-381; writes only to existing ignored build/."""
import json
import re
import subprocess
from pathlib import Path
from pypdf import PdfReader
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1] / 'build'
def compact(value): return re.sub(r'\s+', '', value)

expected = {'empty': 0, 'mixed': 8, 'volume': 140, 'stress': 1203, 'pagination': 8}
evidence = {}
for name, count in expected.items():
    pdf = root / f'dfoi381-{name}.pdf'
    reader = PdfReader(pdf)
    texts = [p.extract_text() for p in reader.pages]
    text = '\n'.join(texts)
    ids = [int(x) for x in re.findall(r'#(\d+)', text)]
    assert ids == list(range(1, count + 1)), (name, len(ids), count)
    assert compact('Lịch sử thuốc chưa được bao gồm') not in compact(text)
    assert compact('lịch sử dùng thuốc được lưu') in compact(text)
    assert '9999' not in text
    for n, page in enumerate(texts, 1):
        assert f'Trang{n}/{len(texts)}' in compact(page), (name, n, 'footer')
        if re.search(r'#\d+', page):
            assert compact('Ngày hẹn') in compact(page) and compact('Thực uống') in compact(page), (name, n, 'repeated heading')
    assert compact('lịch sử dùng thuốc được lưu') in compact(texts[0]), (name, 'notice on first page')
    if len(texts) > 1:
        assert compact('Báo cáo này phản ánh') not in compact(texts[-1]), (name, 'no notice-only last page')
    if name == 'pagination':
        assert len(texts) == 2
        for index in (1, 2):
            page = next(p for p in texts if compact(f'Thuốc {index} · Tên') in compact(p))
            for label in ['Liều dùng', 'Hướng dẫn', 'Điều trị']:
                assert compact(label) in compact(page), (index, label)
    if name == 'empty':
        assert compact('Không có dữ liệu dùng thuốc trong kỳ đã chọn.') in compact(text)
    if name == 'mixed':
        for label in ['57%', 'Dài hạn', 'Tạm dừng', '08:30:01', 'PENDING', 'Bỏ qua', '150/95 mmHg', '8.2 mmol/L', 'Penicillin', '08:15']:
            assert compact(label) in compact(text), (name, label)
    if name == 'volume':
        assert '50%' in text
    if name == 'stress':
        assert len(texts) > 20
        assert compact('KẾT THÚC HƯỚNG DẪN') in compact(text)
        # All instruction repetitions, even across page breaks and fragment rows.
        assert compact(text).count(compact('không tự ý đổi liều.')) == 120
    (root / f'dfoi381-{name}.txt').write_text(text, encoding='utf-8')
    prefix = root / f'dfoi381-{name}-polished-page'
    subprocess.run(['pdftoppm', '-scale-to', '1100', '-png', str(pdf), str(prefix)], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    images = [root / f'{prefix.name}-{n:0{len(str(len(texts)))}d}.png' for n in range(1, len(texts) + 1)]
    assert all(path.exists() for path in images)
    assert len(images) == len(texts)
    sheets = []
    for offset in range(0, len(images), 9):
        group = images[offset:offset+9]
        sheet = Image.new('RGB', (1110, 1605), '#dddddd')
        draw = ImageDraw.Draw(sheet)
        for i, path in enumerate(group):
            im = Image.open(path).convert('RGB')
            im.thumbnail((360, 505))
            x, y = (i % 3) * 370 + 5, (i // 3) * 535 + 24
            sheet.paste(im, (x, y))
            draw.text((x, y-18), f'{name} page {offset+i+1}', fill='black')
        target = root / f'dfoi381-{name}-polished-sheet-{offset//9+1:02}.jpg'
        sheet.save(target, quality=90)
        sheets.append(target.name)
    evidence[name] = {'pages': len(texts), 'dose_rows': len(ids), 'bytes': pdf.stat().st_size,
                      'all_pages_rendered': len(images), 'sheets': sheets}
(root / 'dfoi381-pdf-evidence.json').write_text(json.dumps(evidence, indent=2), encoding='utf-8')
print(json.dumps(evidence, indent=2))
