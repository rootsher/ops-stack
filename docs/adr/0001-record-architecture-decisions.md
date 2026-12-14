# ADR-0001: Record architecture decisions

- **Status:** Accepted
- **Date:** 2026-12-13

## Context

Decisions were spread across chat, `NOTES.md` and the `research.md` of each spec. Someone reading the repo later
had no single place that says what was decided, why, and what it replaced.

## Decision

Keep one short Architecture Decision Record per significant decision in `docs/adr/`, numbered, in English, in the
format of Michael Nygard: context, decision, consequences, alternatives. A decision that changes is not edited away:
the old record gets the status *Superseded by ADR-NNNN* and a new record explains the change. The detailed research
stays in `specs/<n>-*/research.md`; an ADR links to it.

ADR-0002 to ADR-0010 record decisions taken before this log existed, with their original dates.

## Consequences

- New contributors (and agents) read `docs/adr/` instead of reconstructing intent from commits.
- One more file to write per decision. A decision that does not change architecture, security or operations does
  not need one.

## Alternatives considered

- Only `research.md` per spec: thorough, but scoped to one feature and in Polish; cross-cutting choices get lost.
- A wiki: lives outside the repo and drifts from the code.
