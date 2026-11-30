"""Read-only profile of the provided clinical extract.

Phase 0 evidence only: counts, value shapes and cross-file referential gaps.
Run from the repo root: python results/00_recon/profile_extract.py
"""

import collections
import csv
import statistics

BASE = "M04_Resources/data"
TABLES = [
    "specialties",
    "departments",
    "providers",
    "patients",
    "encounters",
    "diagnoses",
    "procedures",
    "billing",
]


def load(name):
    with open(f"{BASE}/{name}.csv", newline="", encoding="utf-8") as fh:
        return list(csv.DictReader(fh))


def show(label, counter, limit=12):
    print(f"\n## {label} (distinct={len(counter)})")
    for key, count in counter.most_common(limit):
        print(f"  {key!r}: {count}")


def counter_of(rows, fn):
    return collections.Counter(fn(row) for row in rows)


def main():
    data = {}
    for name in TABLES:
        rows = load(name)
        data[name] = rows
        print(f"\n===== {name} =====")
        print(f"rows={len(rows)} cols={list(rows[0].keys())}")

    providers = data["providers"]
    show("providers.active", counter_of(providers, lambda r: r["active"]))
    mismatched = 0
    for r in providers:
        if r["department_id"] and r["specialty_id"]:
            implied_specialty = 101 + (int(r["department_id"]) - 201) % 12
            if implied_specialty != int(r["specialty_id"]):
                mismatched += 1
    print(f"providers whose department's specialty != provider.specialty_id: {mismatched}")
    npi = counter_of(providers, lambda r: r["npi"])
    print(f"duplicate npi: {[(k, v) for k, v in npi.items() if v > 1]}")
    print(f"providers with null department_id: {sum(1 for r in providers if not r['department_id'])}")
    print(
        "providers.hired_at range:",
        min(r["hired_at"] for r in providers if r["hired_at"]),
        "..",
        max(r["hired_at"] for r in providers if r["hired_at"]),
    )

    patients = data["patients"]
    show("patients.sex", counter_of(patients, lambda r: r["sex"]))
    show("patients.region", counter_of(patients, lambda r: r["region"]), 15)
    show("patients.city", counter_of(patients, lambda r: r["city"]), 10)
    print(
        "patients.registered_at range:",
        min(r["registered_at"] for r in patients if r["registered_at"]),
        "..",
        max(r["registered_at"] for r in patients if r["registered_at"]),
    )
    dobs = [r["date_of_birth"] for r in patients if r["date_of_birth"]]
    print("patients.date_of_birth range:", min(dobs), "..", max(dobs))
    print(f"patients with blank date_of_birth: {len(patients) - len(dobs)}")
    print(f"patients born after 2026-11-30: {sum(1 for d in dobs if d > '2026-11-30')}")
    print(f"patients born before 1900: {sum(1 for d in dobs if d < '1900-01-01')}")

    encounters = data["encounters"]
    show("encounters.visit_type", counter_of(encounters, lambda r: r["visit_type"]))
    show("encounters.admission_source", counter_of(encounters, lambda r: r["admission_source"]))
    show(
        "encounters.discharge_disposition",
        counter_of(encounters, lambda r: r["discharge_disposition"]),
    )
    show("encounters.specialty_id", counter_of(encounters, lambda r: r["specialty_id"]), 15)
    print(f"encounters with blank department_id: {sum(1 for r in encounters if not r['department_id'])}")
    print(f"encounters with blank discharge_date: {sum(1 for r in encounters if not r['discharge_date'])}")
    print(f"encounters with blank specialty_id: {sum(1 for r in encounters if not r['specialty_id'])}")
    print(f"encounters with blank provider_id: {sum(1 for r in encounters if not r['provider_id'])}")
    print(f"encounters with blank patient_id: {sum(1 for r in encounters if not r['patient_id'])}")
    admissions = [r["admission_date"] for r in encounters if r["admission_date"]]
    print("encounters.admission_date range:", min(admissions), "..", max(admissions))
    print(f"distinct months in encounters: {len({a[:7] for a in admissions})}")
    print(
        "discharge_date before admission_date:",
        sum(
            1
            for r in encounters
            if r["discharge_date"] and r["admission_date"] and r["discharge_date"] < r["admission_date"]
        ),
    )
    inpatient = [r for r in encounters if r["visit_type"] == "inpatient"]
    print(
        f"inpatient rows: {len(inpatient)}, missing discharge_date: "
        f"{sum(1 for r in inpatient if not r['discharge_date'])}, "
        f"missing discharge_disposition: {sum(1 for r in inpatient if not r['discharge_disposition'])}"
    )
    print(
        "outpatient rows where discharge_date != admission_date:",
        sum(
            1
            for r in encounters
            if r["visit_type"] == "outpatient"
            and r["discharge_date"]
            and r["discharge_date"] != r["admission_date"]
        ),
    )
    print(
        "sameday discharge_date == admission_date:",
        sum(
            1
            for r in encounters
            if r["discharge_date"] and r["discharge_date"] == r["admission_date"]
        ),
    )
    for month in ["2024-09", "2025-06", "2025-12", "2026-01", "2026-08"]:
        subset = [r for r in encounters if r["admission_date"].startswith(month)]
        filled = sum(1 for r in subset if r["department_id"])
        print(f"  {month}: encounters={len(subset)} department_id_filled={filled}")

    diagnoses = data["diagnoses"]
    codes = counter_of(diagnoses, lambda r: r["icd10_code"])
    print(f"\ndistinct icd10_code: {len(codes)}, top: {codes.most_common(6)}")
    shapes = collections.Counter()
    for r in diagnoses:
        code = r["icd10_code"]
        shapes[("with dot" if "." in code else "no dot") + f",len={len(code)}"] += 1
    show("icd10_code shapes", shapes)
    print(
        "codes containing lowercase letters:",
        sum(1 for r in diagnoses if r["icd10_code"] != r["icd10_code"].upper()),
    )
    print(f"blank icd10_description: {sum(1 for r in diagnoses if not r['icd10_description'])}")
    show("diagnoses.is_primary", counter_of(diagnoses, lambda r: r["is_primary"]))
    desc_by_code = collections.defaultdict(set)
    for r in diagnoses:
        desc_by_code[r["icd10_code"]].add(r["icd10_description"])
    print(
        "codes mapped to more than one description:",
        sum(1 for v in desc_by_code.values() if len(v) > 1),
    )
    primaries = counter_of(
        [r for r in diagnoses if r["is_primary"] == "true"], lambda r: r["encounter_id"]
    )
    print(f"encounters with more than one primary diagnosis: {sum(1 for v in primaries.values() if v > 1)}")
    print(f"encounters with no primary diagnosis: {len({r['encounter_id'] for r in diagnoses}) - len(primaries)}")
    print(
        "diagnosed_at outside admission/discharge window: (checked in phase 2 against encounters)"
    )

    procedures = data["procedures"]
    print(f"\ndistinct cpt_code: {len(counter_of(procedures, lambda r: r['cpt_code']))}")
    per_encounter = counter_of(procedures, lambda r: r["encounter_id"])
    print(f"procedures per encounter max: {max(per_encounter.values())}")
    print(f"blank procedure provider_id: {sum(1 for r in procedures if not r['provider_id'])}")

    billing = data["billing"]
    show("billing.payer_type", counter_of(billing, lambda r: r["payer_type"]))
    show("billing.payment_status", counter_of(billing, lambda r: r["payment_status"]))
    charges = [float(r["charge_amount"]) for r in billing if r["charge_amount"]]
    paid = [float(r["paid_amount"]) for r in billing if r["paid_amount"]]
    print(f"negative charge_amount: {sum(1 for c in charges if c < 0)}")
    print(f"negative paid_amount: {sum(1 for c in paid if c < 0)}")
    print(
        "paid_amount > charge_amount:",
        sum(
            1
            for r in billing
            if r["charge_amount"] and r["paid_amount"] and float(r["paid_amount"]) > float(r["charge_amount"])
        ),
    )
    print(f"blank charge_amount: {sum(1 for r in billing if not r['charge_amount'])}")
    print(f"charge_amount median: {statistics.median(charges)}, max: {max(charges)}, min: {min(charges)}")
    billed = [r["billed_at"] for r in billing if r["billed_at"]]
    print("billing.billed_at range:", min(billed), "..", max(billed))

    print("\n===== cross-file referential gaps =====")
    encounter_ids = {r["encounter_id"] for r in encounters}
    billing_ids = {r["encounter_id"] for r in billing}
    diagnosis_ids = {r["encounter_id"] for r in diagnoses}
    procedure_ids = {r["encounter_id"] for r in procedures}
    print(f"billing.encounter_id not in encounters: {len(billing_ids - encounter_ids)}")
    print(f"diagnoses.encounter_id not in encounters: {len(diagnosis_ids - encounter_ids)}")
    print(f"procedures.encounter_id not in encounters: {len(procedure_ids - encounter_ids)}")
    print(f"encounters with no diagnosis: {len(encounter_ids - diagnosis_ids)}")
    print(f"encounters with no procedure: {len(encounter_ids - procedure_ids)}")
    print(f"encounters with no billing row: {len(encounter_ids - billing_ids)}")
    billing_per_encounter = counter_of(billing, lambda r: r["encounter_id"])
    print(f"encounters with more than one billing row: {sum(1 for v in billing_per_encounter.values() if v > 1)}")
    patient_ids = {r["patient_id"] for r in patients}
    print(f"encounters whose patient_id is not in patients: {len({r['patient_id'] for r in encounters} - patient_ids)}")
    provider_ids = {r["provider_id"] for r in providers}
    print(
        "encounters whose provider_id is not in providers:",
        len({r["provider_id"] for r in encounters if r["provider_id"]} - provider_ids),
    )
    print(
        "procedures whose provider_id is not in providers:",
        len({r["provider_id"] for r in procedures if r["provider_id"]} - provider_ids),
    )
    specialty_ids = {r["specialty_id"] for r in data["specialties"]}
    print(
        "encounters whose specialty_id is not in specialties:",
        len({r["specialty_id"] for r in encounters if r["specialty_id"]} - specialty_ids),
    )
    department_ids = {r["department_id"] for r in data["departments"]}
    print(
        "encounters whose department_id is not in departments:",
        len({r["department_id"] for r in encounters if r["department_id"]} - department_ids),
    )
    consistency = collections.Counter()
    for r in encounters:
        if r["department_id"] and r["specialty_id"]:
            implied = 101 + (int(r["department_id"]) - 201) % 12
            consistency["match" if str(implied) == r["specialty_id"] else "mismatch"] += 1
    print(f"encounters department/specialty agreement: {dict(consistency)}")


if __name__ == "__main__":
    main()
