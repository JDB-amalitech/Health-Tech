# Findings on the Default Data (schema `clinical`)

Observations after loading the CSVs in `M04_Resources/data` into the schema from `schema.sql`, before any cleaning or remodelling.

---

## 1. Row counts per table

| Table       | Rows    |
|-------------|--------:|
| billing     | 136,612 |
| departments | 33      |
| diagnoses   | 255,612 |
| encounters  | 138,688 |
| patients    | 40,520  |
| procedures  | 126,377 |
| providers   | 318     |
| specialties | 12      |

There are 8 tables. The schema has no foreign keys and no indexes beyond the primary keys.

---

## 2. billing

- **Inconsistent letter case in the categorical columns.**
  - `payer_type`: `NHIS` is all capitals, but `private_insurance`, `self_pay` and `corporate` are lowercase snake_case.
  - `payment_status`: every value is lowercase snake_case (`paid`, `partially_paid`, `outstanding`, `written_off`).
  - The values should follow one convention (for example `NHIS`, `Private Insurance`, `Self Pay`, `Corporate` / `Paid`, `Partially Paid`, …).

| payer_type        | Rows   |
|-------------------|-------:|
| NHIS              | 67,940 |
| private_insurance | 23,410 |
| self_pay          | 22,921 |
| corporate         | 22,341 |

| payment_status | Rows   |
|----------------|-------:|
| paid           | 54,113 |
| partially_paid | 27,947 |
| outstanding    | 27,444 |
| written_off    | 27,108 |

---

## 3. patients

- **`sex` is free text and coded several different ways.** The same meaning appears as a full word, a letter (upper or lower case), a number and a null.

| sex value | Rows  |
|-----------|------:|
| F         | 6,713 |
| M         | 6,557 |
| f         | 3,511 |
| m         | 3,467 |
| Female    | 3,431 |
| U         | 3,403 |
| 1         | 3,375 |
| *(null)*  | 3,372 |
| Male      | 3,354 |
| 2         | 3,337 |

  - `Female` / `F` / `f`, and `Male` / `M` / `m`, mean the same thing.
  - `1` and `2` are numeric codes with no documented mapping.
  - `U` (unknown) and null are both "not known".
  - This should be standardised to one domain (for example `Female`, `Male`, `Unknown`), ideally enforced with a CHECK constraint or a lookup table.
- **Keys:** `patient_id` is the only key on the table. Nothing else in the schema references it through a foreign key.

---

## 4. departments

- `department_name` contains the multi-word value **`Obstetrics and Gynaecology`**.
- **Department names repeat.** There are 33 rows but only 12 distinct department names. The same names appear once per hospital.
- **`hospital_name` is repeated on every row.** It depends on `hospital_id`, not on `department_id`, which is a transitive dependency (a 3NF violation). Hospitals should be split into their own table.
- **Department names duplicate the `specialties` names.** The 12 department names are the same 12 values as `specialty_name`.

---

## 5. specialties

- 12 rows. It contains the multi-word value **`Obstetrics and Gynaecology`**, the same as in `departments`.

---

## 6. diagnoses

- **`icd10_code`: `text` is the correct datatype**, because ICD-10 codes are alphanumeric (for example `S72.001A`). No datatype change is needed.
- **Inconsistent code format (missing decimal point).** The codes were entered by hand in more than one system, so the same code appears with and without its dot. **15,114 rows** have no dot.

| Correct format | Without the dot |
|----------------|-----------------|
| I50.9          | I509            |
| R07.9          | R079            |
| D57.1          | D571            |
| B50.9          | B509            |
| C50.911        | C50911          |
| E11.9          | E119            |
| J44.9          | J449            |
| K35.80         | K3580           |
| S72.001A       | S72001A         |
| Z38.00         | Z3800           |
| N18.3          | N183            |
| …              | …               |

  This splits one diagnosis into two values in any GROUP BY or join. The codes should be normalised to the dotted form.
- **`icd10_description`: `text` is the correct datatype**, and the values look clean. No change is needed. The description depends on `icd10_code` rather than on `diagnosis_id`, so it could move to an ICD-10 lookup table (normalisation).

---

## 7. encounters

- **Nulls in `department_id`.** **57,434 of 138,688 rows** (about 41%) have no department. The column was added in a system upgrade partway through the extract window, so earlier encounters have no value.
- **`visit_type` is all lowercase** (`outpatient`, `inpatient`, `emergency`). It should start with a capital letter (`Outpatient`, `Inpatient`, `Emergency`).

| visit_type | Rows   |
|------------|-------:|
| outpatient | 80,676 |
| inpatient  | 29,470 |
| emergency  | 28,542 |

- **`discharge_disposition` uses lowercase snake_case codes** instead of readable values.

| discharge_disposition | Rows    |
|-----------------------|--------:|
| home                  | 108,051 |
| home_health           | 9,516   |
| transferred           | 8,206   |
| against_advice        | 5,264   |
| planned_readmission   | 4,961   |
| expired               | 2,690   |

- **`admission_source` has the same lowercase snake_case style:** `walk_in`, `referral`, `ambulance`, `transfer`, `clinic`.
- **Null `discharge_date`:** **565 rows**. These are encounters that were never closed.
- **`specialty_id` is a denormalised copy** written by the front end. It can be derived through the provider, so it is redundant.

---

## 8. procedures

- **`cpt_description` contains numbers and special characters.**
  - Numbers: `Psychotherapy, 60 minutes` and `Radiologic examination, chest, 2 views`.
  - A slash: `Office/outpatient visit, established patient, low complexity`.
  - Commas in many values, for example `Electrocardiogram, routine, with interpretation`.
  - No backslash (`\`) was found in the data. The only special characters are `/` and `,`.
- The description depends on `cpt_code`, not on `procedure_id`, so it could move to a CPT lookup table.

---

## 9. General / structural

- The schema has **no foreign keys**. `encounters.patient_id`, `encounters.provider_id`, `diagnoses.encounter_id`, `procedures.encounter_id`, `billing.encounter_id` and `providers.specialty_id` / `department_id` are not enforced.
- There are no indexes beyond the primary keys.
- **Letter case is inconsistent across tables.** Some categorical values are lowercase snake_case (`visit_type`, `discharge_disposition`, `admission_source`, `payment_status`, `payer_type`), while others are title case (`department_name`, `specialty_name`, `sex = 'Female'`).
