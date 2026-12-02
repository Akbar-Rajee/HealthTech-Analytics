# NoSQL memo: where a document or key-value store fits, and why this layer stays relational

**To:** Dr. Efua Mensah, Director of Clinical Informatics, HealthTech Analytics
**From:** Analytics engagement team
**Date:** 2 December 2026
**Subject:** The team's MongoDB question, answered against the four questions you asked for

## The short answer

The reporting layer stays in PostgreSQL. The brief allows no new product this
year, and the four questions are cross-record aggregations, the workload a
relational database is built for. A document or key-value store fits parts of the
clinical system's write path, not this layer. If read volume ever justifies it,
the narrow use is a cache of the four answers, not a second copy of the data.

Adding indexes to the clinical database was the other proposal. It keeps
leadership queries on the bedside system, which the brief rules out.

## What each store is good at

| Workload | Best fit | Why |
|---|---|---|
| Write or read one encounter with its diagnoses, procedures and billing as one object | Document store | No join to assemble it, and no migration when a field is added |
| Serve a patient's record by patient id at high request rates | Document or key-value | One key, one lookup, no aggregation |
| Count, sum and rank across every encounter, month or specialty | Relational | A scan, a join and a grouped aggregate, with the planner choosing the join order |

MongoDB can aggregate and join with `$lookup`, but an embedded copy has to be
rewritten whenever a code is corrected, and a lookup runs without the planner's
statistics or a constraint to stop it.

## Why the four questions stay relational

- **Volume.** Group 1.5 million encounters by month, specialty and visit type,
  and count distinct patients. Every field must then sit in the document, and the
  distinct count still needs an index or a full scan.
- **Conditions with treatments.** One diagnosis paired with one procedure on the
  same encounter is a many-to-many: 126,377 bridge rows from 84,536 encounters.
  In documents it is embedded arrays, rebuilt when a code is corrected, or a
  lookup per row.
- **Readmissions.** A discharge followed by another encounter within 30 days is a
  self-join with a window and exclusions for transfers, deaths and planned
  returns: 24,921 index stays and 1,458 readmissions. On one collection that is a
  lookup against itself, or a loop in application code.
- **Revenue.** Sum money by month and specialty from billing, its own table
  because 421 encounters have two billing rows. An embedded copy must keep those
  rows apart and sum them the same way.

Measured at 1,494,377 encounters, the four answers take 0.003 s to 0.167 s warm,
and the 0.167 s is the question with the join
(`results/reporting/verify_x10.8/summary.csv`).

## What the data itself demands

The extract's problems are cross-record: 311 billing rows point at an encounter
that does not exist, 92 patient ids have no patient row, 2,100 diagnosis rows and
252 encounters are duplicates. Foreign keys and unique constraints are how those
were counted and quarantined. A document store needs the same checks by hand, in
every application that writes.

Provider history makes the same point. 3,649 of 81,106 encounters with a
department (4.5%) carry one different from the provider's current department, so
the layer keeps 318 dated versions and a March report reads March's. That is one
table with valid-from and valid-to columns in SQL, and an array inside each
provider in a document store, where every report has to pick the right element.

## What a move would cost

A second product, against the brief. A second copy of the data and its own
access, backup and audit model, for a DBA who already blocks analyst access. The
15 detection queries and the gate rewritten, and joins moved into application
code, where nothing checks them against the data.

## If the team still wants to use it

The clinical system could write one encounter as one document, which suits its
transaction path, but that is a separate project. The four answers could be
cached in a key-value store keyed by question and month, if read volume ever
exceeds what the layer answers now. It does not: the worst answer is 0.167 s at
1.5 million encounters.

## What I couldn't verify

- **How MongoDB performs on this extract.** The brief forbids a new product, so
  nothing was installed or measured. The comparison is structural, not timed.
- **Where a document store's write path would win.** The clinical system's write
  volume was not measured.
- **Whether the team's interest is in the reporting layer or the source
  system.** This memo answers the first. The second needs its own evidence.
