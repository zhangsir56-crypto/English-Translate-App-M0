"""Validate the native M0 XLSX artifact with Python standard libraries only."""
from pathlib import Path
import json
import sys
import zipfile
import xml.etree.ElementTree as ET

NS = {'s': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}
HEADERS = ['类型', '原文', '中文', '词性', '美式音标', '课程标题', '上下文', '开始秒', '结束秒', 'PDF页码', '备注', '收藏时间（含时区）', '内容提供商/必要归属']


def cell_text(cell, strings):
    assert cell.find('s:f', NS) is None, 'User text became a formula'
    kind = cell.get('t')
    if kind == 's':
        return strings[int(cell.find('s:v', NS).text)]
    assert kind == 'inlineStr', f'Expected text cell, found {kind}'
    return ''.join(node.text or '' for node in cell.findall('.//s:t', NS))


def validate(workbook, expected_file):
    expected = json.loads(Path(expected_file).read_text(encoding='utf-8'))
    assert len(expected) == 1001 and expected[0] == HEADERS
    assert all(len(row) == 13 and all(isinstance(value, str) for value in row) for row in expected)
    with zipfile.ZipFile(workbook) as archive:
        assert archive.testzip() is None, 'Corrupt ZIP member'
        ET.fromstring(archive.read('[Content_Types].xml'))
        book = ET.fromstring(archive.read('xl/workbook.xml'))
        sheets = book.findall('s:sheets/s:sheet', NS)
        assert len(sheets) == 1 and sheets[0].get('name') == 'Vocabulary'
        shared = ET.fromstring(archive.read('xl/sharedStrings.xml'))
        strings = [''.join(node.text or '' for node in item.findall('.//s:t', NS)) for item in shared.findall('s:si', NS)]
        sheet = ET.fromstring(archive.read('xl/worksheets/sheet1.xml'))
        assert not sheet.findall('.//s:f', NS), 'Unexpected formula'
        assert not sheet.findall('.//s:hyperlink', NS), 'Unexpected hyperlink'
        rows = sheet.findall('s:sheetData/s:row', NS)
        assert len(rows) == len(expected)
        for index, (row, values) in enumerate(zip(rows, expected), 1):
            assert row.get('r') == str(index), 'Row numbering mismatch'
            cells = row.findall('s:c', NS)
            assert len(cells) == 13, f'Column count mismatch on row {index}'
            for column, (cell, value) in enumerate(zip(cells, values)):
                assert cell.get('r') == f'{chr(65 + column)}{index}', 'Cell address mismatch'
                assert cell_text(cell, strings) == value, f'Text mismatch: {cell.get("r")}'
        styles = ET.fromstring(archive.read('xl/styles.xml'))
        assert any(node.get('wrapText') == '1' for node in styles.findall('.//s:alignment', NS)), 'Missing wrap format'
    for index, value in enumerate(['=1+1', '+SUM(A1:A1)', '-1+2', '@SUM(A1:A1)']):
        assert expected[index + 1][1] == value
    assert expected[1][4] == '/ˈlɜːrnɪŋ/' and '😀' in expected[1][2]
    assert '\n' in expected[1][2] and expected[1000][5] == 'M0测试课程999'
    return dict(status='passed', data_rows=1000, columns=13, text_cells=13013,
                formulas=0, exact_text_match=True, viewer_opened=False,
                bytes=Path(workbook).stat().st_size)


def self_test():
    uri = NS['s']
    shared = ET.fromstring(f'<c xmlns="{uri}" t="s"><v>0</v></c>')
    assert cell_text(shared, ['中文 /ˈlɜːrnɪŋ/ 😀']) == '中文 /ˈlɜːrnɪŋ/ 😀'
    inline = ET.fromstring(f'<c xmlns="{uri}" t="inlineStr"><is><t>=1+1</t></is></c>')
    assert cell_text(inline, []) == '=1+1'
    for xml in ['<c t="s"><f>1+1</f><v>0</v></c>', '<c t="n"><v>2</v></c>']:
        cell = ET.fromstring(xml.replace('<c ', f'<c xmlns="{uri}" ', 1))
        try:
            cell_text(cell, ['=1+1'])
        except AssertionError:
            continue
        raise AssertionError('Validator accepted a formula or numeric cell')
    print('PASS: text decoding and formula/non-text rejection self-checks.')


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    else:
        assert len(sys.argv) == 3, 'Usage: verify_xlsx.py workbook.xlsx expected.json'
        print(json.dumps(validate(sys.argv[1], sys.argv[2]), ensure_ascii=False, indent=2))
