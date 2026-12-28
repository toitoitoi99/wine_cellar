"""Build WineCellar/LWIN.sqlite: python3 tools/lwin.py /path/to/LWINdatabase.xlsx

Adapted from the Liv-ex LWIN Database (CC BY 4.0, https://creativecommons.org/licenses/by/4.0/).
https://s3-eu-west-1.amazonaws.com/lwin-dictionary/latest/LWINdatabase.xlsx
2026-12-27 SHA-256 fdbeb84f9f22da1b6c31de678ab3c59dd28aaf0a25dedbe216ce9834142c86e3
"""

import argparse
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
from xml.etree import ElementTree
from zipfile import ZipFile


OUTPUT = Path(__file__).resolve().parents[1] / 'WineCellar' / 'LWIN.sqlite'
COLUMNS = 'LWIN STATUS DISPLAY_NAME PRODUCER_TITLE PRODUCER_NAME WINE COUNTRY REGION SUB_REGION SITE PARCEL COLOUR TYPE'.split()
SHEET = '{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'


def wines(source):
    # This export has contiguous cells, inline strings and numeric LWINs. Check
    # the layout explicitly so a changed export can't silently shift columns.
    with ZipFile(source) as book, book.open('xl/worksheets/sheet1.xml') as sheet:
        for _, row in ElementTree.iterparse(sheet):
            if row.tag != SHEET + 'row':
                continue
            fields = row[:len(COLUMNS)]
            if ''.join(cell.get('r')[0] for cell in fields) != 'ABCDEFGHIJKLM':
                raise ValueError(f"Unexpected cells in row {row.get('r')}")
            values = [''.join(cell.itertext()).strip() for cell in fields]
            number = row.get('r')
            row.clear()
            if number == '1':
                if values != COLUMNS:
                    raise ValueError(f'Unexpected LWIN columns: {values}')
                continue
            if values[1] != 'Live' or values[12] not in ('Wine', 'Fortified Wine'):
                continue
            code, _, display, title, producer, _, country, region = (
                '' if value == 'NA' else value for value in values[:8]
            )
            producer = ' '.join(filter(None, (title, producer)))
            # WINE alone loses appellations, classifications and individual
            # vineyards. Keep the display identity minus redundant fields.
            name = display.removeprefix(producer + ', ').removesuffix(', ' + region)
            if name == region:
                name = display
            yield int(float(code)), name, producer, region, country


def build(source):
    with sqlite3.connect(':memory:') as db:
        db.execute('CREATE TABLE wine(lwin INTEGER PRIMARY KEY, name TEXT, producer TEXT, region TEXT, country TEXT)')
        db.executemany('INSERT INTO wine VALUES (?, ?, ?, ?, ?)', wines(source))
        count = db.execute('SELECT count(*) FROM wine').fetchone()[0]
        if not count:
            raise ValueError('No live wines found')
        # External content keeps just one copy of the labels in the app.
        db.execute("""CREATE VIRTUAL TABLE names USING fts5(
            name, producer, region, country, content='wine', content_rowid='lwin',
            tokenize='unicode61 remove_diacritics 2')""")
        db.execute("INSERT INTO names(names) VALUES ('rebuild')")
        db.execute("INSERT INTO names(names) VALUES ('optimize')")
        db.execute("INSERT INTO names(names, rank) VALUES ('integrity-check', 1)")
        db.commit()
        with TemporaryDirectory(dir=OUTPUT.parent) as directory:
            output = Path(directory) / OUTPUT.name
            db.execute('VACUUM INTO ?', (str(output),))
            output.replace(OUTPUT)
    print(f'{count:,} wines, {OUTPUT.stat().st_size:,} bytes: {OUTPUT}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('xlsx', type=Path)
    build(parser.parse_args().xlsx)
