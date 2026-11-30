#!/usr/bin/env python3
"""Grow the clinical extract so that a slow design actually shows.

Every table is copied whole `factor` times with fresh ids. Patient and encounter
references are remapped with the same offset as the row that owns them, so the
relationships survive the copy unchanged, and so do the defects: blank
department ids, negative charges, duplicate primary diagnoses, encounters with
no diagnosis, and the rows that point at patients or encounters which do not
exist are all carried over as they were.

Dates are deliberately not shifted. Each copy covers the same 24-month calendar,
so the four reports still answer over one period and only the volume changes.

Output goes to <out>/data/*.csv because the given load.sql reads data/*.csv
relative to its working directory.
"""

from __future__ import annotations

import argparse
import csv
import pathlib
import sys

ID_OFFSET = 10_000_000
TABLES = (
    "specialties",
    "departments",
    "providers",
    "patients",
    "encounters",
    "diagnoses",
    "procedures",
    "billing",
)
# The three dimension tables stay at their real size; scaling them would fake
# a network of hospitals rather than more activity in the same one.
UNSCALED = {"specialties", "departments", "providers"}


def read_csv(path: pathlib.Path) -> tuple[list[str], list[dict[str, str]]]:
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        return list(reader.fieldnames or []), list(reader)


def write_csv(path: pathlib.Path, fields: list[str], rows) -> int:
    written = 0
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow(row)
            written += 1
    return written


def partial_ids(rows: list[dict[str, str]], column: str, fraction: float) -> set[int]:
    """The smallest ids that make up `fraction` of the table.

    Ids carry no meaning in this extract, so cutting on id order is a random
    sample of the calendar. A cut-off (rather than a count) keeps the partial
    copy consistent across tables.
    """
    ids = sorted(int(row[column]) for row in rows)
    keep = max(1, round(len(ids) * fraction))
    return set(ids[:keep])


def scaled_patients(
    rows: list[dict[str, str]],
    full_copies: int,
    fraction: float,
    keep_partial: set[int],
    referenced_by_partial: set[int],
) -> int:
    for copy in range(full_copies + (1 if fraction > 0 else 0)):
        partial = copy == full_copies
        offset = copy * ID_OFFSET
        for row in rows:
            patient_id = int(row["patient_id"])
            if partial and patient_id not in keep_partial and patient_id not in referenced_by_partial:
                continue
            mapped = dict(row)
            mapped["patient_id"] = str(patient_id + offset)
            yield mapped


def scaled_encounters(
    rows: list[dict[str, str]],
    patient_ids: set[int],
    full_copies: int,
    fraction: float,
    keep_partial: set[int],
) -> int:
    for copy in range(full_copies + (1 if fraction > 0 else 0)):
        partial = copy == full_copies
        offset = copy * ID_OFFSET
        for row in rows:
            encounter_id = int(row["encounter_id"])
            if partial and encounter_id not in keep_partial:
                continue
            mapped = dict(row)
            mapped["encounter_id"] = str(encounter_id + offset)
            patient_id = row["patient_id"]
            # Keep the reference dangling where it already dangles in the source.
            if patient_id and int(patient_id) in patient_ids:
                mapped["patient_id"] = str(int(patient_id) + offset)
            yield mapped


def scaled_children(
    rows: list[dict[str, str]],
    id_column: str,
    encounter_ids: set[int],
    full_copies: int,
    fraction: float,
    keep_partial: set[int],
) -> int:
    for copy in range(full_copies + (1 if fraction > 0 else 0)):
        partial = copy == full_copies
        offset = copy * ID_OFFSET
        for row in rows:
            encounter_id = int(row["encounter_id"])
            if partial and encounter_id not in keep_partial:
                continue
            mapped = dict(row)
            mapped[id_column] = str(int(row[id_column]) + offset)
            # Billing rows that point at a missing encounter stay missing.
            if encounter_id in encounter_ids:
                mapped["encounter_id"] = str(encounter_id + offset)
            yield mapped


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--factor", type=float, default=3.6)
    parser.add_argument("--source", default="M04_Resources/data")
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    if args.factor < 1:
        parser.error("--factor must be at least 1")

    factor = round(args.factor, 3)
    full_copies = int(factor)
    fraction = round(factor - full_copies, 3)
    source = pathlib.Path(args.source)
    out = pathlib.Path(args.out or f"data/scaled/x{factor}") / "data"
    out.mkdir(parents=True, exist_ok=True)

    raw: dict[str, tuple[list[str], list[dict[str, str]]]] = {}
    for table in TABLES:
        path = source / f"{table}.csv"
        if not path.exists():
            sys.exit(f"missing source table: {path}")
        raw[table] = read_csv(path)

    encounter_ids = {int(row["encounter_id"]) for row in raw["encounters"][1]}
    patient_ids = {int(row["patient_id"]) for row in raw["patients"][1]}

    keep_encounters = partial_ids(raw["encounters"][1], "encounter_id", fraction) if fraction else set()
    keep_patients = partial_ids(raw["patients"][1], "patient_id", fraction) if fraction else set()
    referenced_by_partial = {
        int(row["patient_id"])
        for row in raw["encounters"][1]
        if int(row["encounter_id"]) in keep_encounters and row["patient_id"] and int(row["patient_id"]) in patient_ids
    }

    print(f"factor {factor}: {full_copies} full copies plus {fraction:.3f} of the rows")
    for table in ("specialties", "departments", "providers"):
        fields, rows = raw[table]
        written = write_csv(out / f"{table}.csv", fields, rows)
        print(f"{table:<12} {written:>9,} rows (not scaled)")

    fields, rows = raw["patients"]
    written = write_csv(
        out / "patients.csv",
        fields,
        scaled_patients(rows, full_copies, fraction, keep_patients, referenced_by_partial),
    )
    print(f"{'patients':<12} {written:>9,} rows")

    fields, rows = raw["encounters"]
    written = write_csv(
        out / "encounters.csv",
        fields,
        scaled_encounters(rows, patient_ids, full_copies, fraction, keep_encounters),
    )
    print(f"{'encounters':<12} {written:>9,} rows")

    children = (
        ("diagnoses", "diagnosis_id"),
        ("procedures", "procedure_id"),
        ("billing", "billing_id"),
    )
    for table, id_column in children:
        fields, rows = raw[table]
        written = write_csv(
            out / f"{table}.csv",
            fields,
            scaled_children(rows, id_column, encounter_ids, full_copies, fraction, keep_encounters),
        )
        print(f"{table:<12} {written:>9,} rows")

    print(f"written to {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
