"""Découpe les classeurs Weather Underground (1 onglet = 1 jour) en 1 fichier par jour.

Pourquoi : le connecteur Airbyte lit tous les onglets d'un .xlsx mais perd le nom
de l'onglet, qui est la SEULE information de date (les lignes n'ont que l'heure).
En publiant 1 fichier par jour sous  weather_underground/<STATION_ID>/<AAAA-MM-JJ>.xlsx,
la date et la station sont conservées dans `_ab_source_file_url` côté Airbyte.

Aucune valeur n'est modifiée : les cellules sont recopiées telles quelles
(en-tête, ligne vide, unités "°F"/"mph"... comprises). Ce n'est pas une
transformation au sens ELT, seulement un reconditionnement du contenant.

Usage : python scripts/split_wu_workbooks.py <STATION_ID>=<fichier.xlsx> ... --out <dossier>
"""
import argparse
from datetime import datetime
from pathlib import Path

import openpyxl


def split(station_id: str, workbook_path: Path, out_dir: Path) -> list[Path]:
    src = openpyxl.load_workbook(workbook_path, data_only=True)
    written = []
    for sheet_name in src.sheetnames:
        day = datetime.strptime(sheet_name, "%d%m%y").date()  # "011024" -> 2024-10-01
        dst_wb = openpyxl.Workbook()
        dst = dst_wb.active
        dst.title = sheet_name
        for row in src[sheet_name].iter_rows(values_only=True):
            dst.append(list(row))
        target = out_dir / "weather_underground" / station_id / f"{day.isoformat()}.xlsx"
        target.parent.mkdir(parents=True, exist_ok=True)
        dst_wb.save(target)
        written.append(target)
    return written


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("inputs", nargs="+", help="STATION_ID=chemin/vers/fichier.xlsx")
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    for item in args.inputs:
        station_id, path = item.split("=", 1)
        files = split(station_id, Path(path), args.out)
        print(f"{station_id}: {len(files)} fichiers -> {files[0].parent}")


if __name__ == "__main__":
    main()
