# Defence note: two design choices

Speaking notes for the presentation. Facts only; every claim traces to a file
listed at the end.

## 1. The layer reads `clinical` but never writes to it

**What was built.** One PostgreSQL database, two schemas. `clinical` holds the
given extract and stays as it is. `reporting` holds the published views, and
`reporting_a` / `reporting_b` hold the physical builds. Each nightly refresh
reads `clinical`, builds into the inactive schema, validates, and swaps the
views in one transaction (`docs/adr/ADR-004-precomputation-and-refresh.md`).

**Why it has to read.** A reporting layer derives its numbers from the source;
reading is the job. The brief's constraint is "do not modify clinical data", not
"do not read it". The separate-schema option was the Phase 3 decision, documented
in `docs/design.md` under "Where the layer lives".

**How the boundary is enforced.** `sql/reporting/security.sql` gives the loader
role `SELECT` on `clinical` and no write grant; the reader role has `SELECT` on
`reporting` and is revoked on `clinical`. The boundary is enforced by grants, not
by a second database or server.

**Evidence nothing was written.** `sql/reporting/audit.sql` accounts for every
extract row in a fact or a quarantine table, and the build logs record zero
writes to clinical tables before and after each build.

**The honest qualification.** This meets the separate-schema reading: reads, no
writes. If "never touched" was meant as "nothing may read it", that is a
separate-database architecture with its own cost, and it is the owner's call —
not something to claim the current build already does. Also say plainly that the
lab's default connection is the configured superuser; the least-privilege roles
exist but are applied manually.

## 2. The headline counts inpatient-to-inpatient, not every new encounter

**The measure, as built** (`sql/reporting/build.sql`, `mart_readmission`):

- An index stay is `visit_type = 'inpatient'`, with a discharge date that is not
  before the admission date, a recorded disposition, and a disposition other
  than `expired` or `planned_readmission`.
- A readmission is the same patient's next inpatient encounter, admitted after
  that discharge and no later than 30 days after it.
- Transfers are excluded from the headline and carried in the same mart's
  `*_sensitivity` columns.

**Why inpatient-to-inpatient.**

- A rate needs numerator and denominator in the same unit. Counting emergency
  and outpatient visits in the numerator against inpatient discharges in the
  denominator mixes units and cannot be read as "share of discharges readmitted".
- "New encounter" in the brief is ambiguous; inpatient readmission within 30
  days is the conventional hospital measure, and the penalty context is
  inpatient.
- A transfer is a patient moved, not sent home and brought back. It is a policy
  question, so it is published beside the headline rather than silently mixed in.
- Deaths and planned returns are excluded because they cannot be, or are
  scheduled to be, readmitted.

**What the client has either way.** The headline (5.85% network-wide, 1,458 of
24,921 at the given extract) sits beside the transfer-inclusive figures (26,615
index stays) in the same answer file and the same mart. Changing the headline is
a reporting choice, not a rebuild.

**Cost if the brief meant all encounters.** The number would rise and the measure
would need restating as "inpatient discharges followed by any encounter within 30
days". The memo already asks Dr. Mensah to decide how transfers count.

## If pressed, concede plainly

- The lab connection is a superuser; the least-privilege roles are not
  demonstrated by separate logins.
- The brief's readmission wording supports either definition; the narrower one is
  a documented choice, not a forced reading.
- Q2 and Q3 have build validation, not the independent recomputation done for Q1
  and Q4.

## Where to point

`docs/design.md` (where the layer lives); `sql/reporting/security.sql`;
`sql/reporting/audit.sql`; `docs/adr/ADR-004-precomputation-and-refresh.md`;
`sql/reporting/build.sql` (`mart_readmission`); `sql/reporting/validate.sql`;
`docs/findings.md` finding 4; `docs/memo.md`.
