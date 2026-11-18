# CHAS web checkout — codex/chas-qr-web
Delivery: single-pr per repository when explicitly requested. Estimated 500–650 authored lines across repositories. Checks: unittest, isolated PostgreSQL, Node storefront tests and typecheck.
Scope: add dynamic QR as a second payment method to the existing web subscription checkout.

## Specs

S1. “solo se va implemetar en la web” — expose CHAS in the existing web checkout. Preserve the native app and Deuna flow.
S2. “REVISA COMO ESTA ESA PASARELA Y CREA UN PLAN PARA IMPLMETARLO EN LA WEB” and “ya implemtealo entonces” — implement the discussed web checkout: create/resume a QR for the selected local, verify with CHAS, and activate the captured subscription once.
S3. Use test doubles locally; no remote calls or deployment. Leave new CHAS checkout disabled by default until provider contract and same-device UX are validated. Keep existing attempts reconcilable when new creation is disabled.

## Tasks

- T1 (S2–S3; inline, API contract precedes UI): provider client, durable lifecycle, reconciliation and verification. Implemented in 36d3fae; 3 provider tests and 7 isolated PostgreSQL tests passed.
- T2 (S1–S3; inline, depends on T1 contract): existing storefront checkout with CHAS QR and server confirmation. Implemented in frontend 884b073; 15 focused tests and typecheck passed.
- T3 (S1–S3; delegated verification, Risk 1/2/4: payment persistence, trust boundary and concurrent activation): review and test the integrated behavior. Independent targeted recheck passed; native review and sandbox acceptance remain pending.

## Log

- L1: “ya implemtealo entonces”
- 2026-11-16: Both baseline branches were clean: backend e70453e, frontend 397b762. Proposed contract uses /api/pagos/chas checkout, status and webhook endpoints, separate from Deuna; history and activation are shared. Sandbox PDF was previously reviewed; not present at the original path in the current workspace. Engram mirror pending: the bound project key was rejected by the store.

- 2026-11-16: Independent review reproduced two defects: an unbound resume key could generate a second QR after a lost response, and CHAS refund handling changed Deuna. Bound each checkout request key to its original payment and restricted REFUNDED handling to CHAS. Both isolated regression probes passed after correction.
