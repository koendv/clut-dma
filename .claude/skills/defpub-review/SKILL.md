---
name: defpub-review
description: Review a defensive publication (by default clut-dma.md) the way a later patent applicant or examiner would read it, and write a report to build/review/. Hypothetical claims, a disclosure chart, enablement, wording, design-arounds, a prior-art check and a fresh-eyes reader. Use when asked to review, audit or check the publication, its variants, or whether it anticipates a claim. Reports only; never edits the publication.
---

# Defensive publication review

A defensive publication works when a later claim finds every one of its
elements disclosed, directly and unambiguously, in one document made
public before the claim, and the disclosure enables a skilled person to
carry it out. This skill checks `clut-dma.md` (or the document named in
the request) against that test and writes the findings to a report. It
is not a legal opinion, and the report says so.

## Rules

- Report only. Never edit the publication, and never commit. The
  publication is edited by its author in its own session.
- Every finding quotes the text, with section and line number.
- Suggest new variants only as variants appended after the last one,
  never as renumbering or as changes to existing variants.
- No version numbers in suggested text.
- Careful wording: "no gap found in sections X, as of DATE", never
  "fully disclosed" or "cannot be patented".
- Requests to outside services (web search) carry technical terms only:
  no author name, email, repository or project name. Fetching the
  archive pages of the publication itself, by DOI or URL, is allowed.

## Inputs

- The publication: `clut-dma.md` unless the request names another.
- Provenance: every published version, from the document's version list
  and the archive. For each version: archive, DOI or URL, the
  publication date as the archive shows it, and the source revision it
  was made from (git tag). Each version is prior art from its own date;
  a git tag alone does not prove that a text was public, or when. Text
  only in the working copy is not public, so not yet prior art.
- The reference RTL, `rtl/clut_dma.v`, at the tag of the last published
  version and at HEAD.
- Optional parts, both on by default: `--no-search` skips step 8,
  `--no-fresh` skips step 9.

## Steps

1. **Read.** Read the whole publication, with line numbers. Note its
   date and the sections: problem, prior art, data model, engine,
   display controller, parameters and variants, reference
   implementation. Note which version first disclosed each part (the
   version list, and `git diff` between tags).

2. **Elements.** Split the general form of the method (the opening of
   section 6) into numbered elements E1, E2, … Each element is one
   thing a claim would need: for example a bitmap of one or a few bits
   per pixel, tiles, a map giving each tile an index, a table of
   entries with two or more colors, selection of a color per pixel from
   the pixel's bits, conversion while the image moves to the display, no
   color image stored. Then, for each variant, list what it adds,
   changes or removes, as elements V<n>.1, V<n>.2, …

3. **Hypothetical claims.** Write the claims a competitor would file,
   each in full, as one sentence, "comprising" then the elements,
   separated by semicolons; a dependent claim "The … of claim N,
   wherein …". No abbreviated claims.
   - Independent claims: the method; an apparatus in each form the
     publication names (DMA engine, peripheral, display controller); a
     system with an MCU and a display.
   - A dependent claim inherits every element of its parent, and may
     only add an element or narrow one. A variant that removes, replaces
     or contradicts an element of a parent (a variant without the map;
     two stored colors where the parent has four; 2 bits per pixel where
     the parent has 1; unrelated colors where the parent has blends)
     goes under a parent that states that element in a general form, or
     is an independent claim of its own. Write the independent claims in
     terms general enough to carry their dependents.
   - Every variant appears in at least one claim; also the useful
     combinations of variants (the text says they combine).
   - Two separate exercises, never mixed:
     - **Broadening:** a claim that leaves out an element. Check whether
       a disclosed form still meets the broader claim; if it does, the
       broader claim is anticipated.
     - **New feature:** a claim that adds an element the text does not
       have (a line buffer, scaling). Its own chart, and it belongs to
       the design-arounds (step 7).
   Number the claims C1, C2, … and draw the tree.

4. **Disclosure chart.** For each claim, a table with one row per
   element: the element; the section, line and quote that discloses it;
   the form (words, figure, table, code, or a necessary consequence of
   what is disclosed); the earliest published version that has it; and a
   rating:
   - D: directly and unambiguously disclosed, in any form, including a
     consequence a skilled reader cannot avoid;
   - I: a plausible inference that needs an assumption the text does
     not force;
   - G: gap, not disclosed.
   Enablement is not rated here (step 5).

   Then, for each claim, a conclusion on the claim as a whole, with all
   elements it inherits:
   - the one published version relied on, and the passages of the one
     form or combination of the text that has all elements together;
   - whether that whole combination is directly and unambiguously
     disclosed: the text describes it as one form, or names the
     combination. A general statement that the variants combine is
     evidence, not a disclosure of a particular combination: check that
     the variants agree on data layout, addressing, storage and order of
     operations, and that each is said to apply to the form it is added
     to. Elements found in separate places, or in different versions,
     do not by themselves disclose their combination;
   - whether that combination is enabled (step 5);
   - the earliest verified date of the whole combination, which is the
     date of the version relied on, not of its earliest element.
   Conclude "anticipated by version V (date), passages …" or "not
   anticipated", with the reason. Any G, any unresolved I, a
   combination not disclosed as a whole, or a gap in enablement rules
   out "anticipated".

5. **Enablement.** The skilled person is an engineer in digital design,
   MCU peripherals and display drivers, with the common general
   knowledge of the field. For each variant and the base form, list
   what is not stated, and sort each item into one of three:
   - missing teaching: the skilled person would have to invent
     something or experiment beyond routine; a finding;
   - routine choice: a register width, a bit position, a byte order, a
     command byte from a datasheet; not a finding;
   - helpful detail: would make the text easier to use; optional.
   Check the base form against `rtl/clut_dma.v` at the tag of the last
   published version (register offsets, CTRL and SIZE bits, the entry
   layout per depth, the sequence), and list the differences at HEAD
   as input for the next version.

6. **Wording.** Flag, with line numbers:
   - vague words: about, approximately, small, large, substantially,
     typically, usually, may, can be, such as, e.g., suitable, adapted
     to, few; but not when they qualify a measurement;
   - lists that read as closed ("the formats are A, B and C") where an
     open one was meant ("for example A, B or C; any other works the
     same way");
   - ranges without both endpoints;
   - one thing with two names, or one name for two things;
   - a feature stated only as preferred, which a reader could take as
     required.
   For each, propose the sentence as it could read.

7. **Design-arounds.** For each independent claim, list the obvious
   ways to do the same thing a little differently: another bit depth,
   tile size or shape, entry width, pixel format, bus, bit or byte
   order, location of the table, the step done in software or in the
   display, the order of the steps. Mark each as covered (D or I, with
   the line) or not covered. Rate each one not covered:
   - likelihood that someone builds it: high, medium, low;
   - relevance to the aim of the publication (here: color on
     low-memory MCUs): high, medium, low;
   - substance needed to describe it: a sentence, a paragraph, a
     design.
   Write as candidate variants only those with high likelihood or high
   relevance, in that order, each as a variant would read; list the
   rest in one line each.

8. **Prior art** (skip with `--no-search`). Search for references that
   would also disclose the elements: patents (Google Patents,
   Espacenet), defensive publications (IP.com, Research Disclosure,
   TDCommons), datasheets, reference manuals, open source. Record each
   query and where it ran. For each reference: title, URL, date as the
   source shows it (not guessed), the passage relied on, and per
   hypothetical claim a rating:
   - X: discloses all elements of the claim alone;
   - Y: with a named second reference, would make the claim obvious;
     say which elements each gives and why one would combine them; a
     reason to combine must be found in the references or in common
     knowledge of the field at the claim's date. With no reason found,
     the reference is A, and the report says so;
   - A: background.
   Check that section 2 of the publication names the X and Y
   references, or says how the method differs from them. The point is
   to see the publication in its field, not to prove novelty.

9. **Fresh eyes** (skip with `--no-fresh`). Start one subagent that
   reads only the publication (give it the path, and tell it to read no
   other file and not to search). Give it the D standard of step 4 and
   the routine-choice rule of step 5. Ask it to write up to five full
   claims, as narrow as needed, that it believes the publication does
   not anticipate, each with the element it thinks is missing. Check
   each against the chart yourself, and report which ones hold.

10. **Consistency check.** Before the independent check: every claim
    written in full, the fresh-eyes claims included; every dependent
    claim consistent with all elements of its parent and of the parent's
    parents, none removing, replacing or contradicting one; every claim
    with a conclusion on the whole combination (step 4); every variant
    in at least one claim; every count in the summary equal to the
    tables; every quote and line number taken from the file as it is;
    every reference rated the same in every section where it appears,
    and a rating that needs a date given only with a date from the
    source. Fix each failure in the draft; a failure is not reported in place
    of being fixed.

11. **Independent check.** Write the draft report to its file, then
    start one subagent that gets: the path of the publication, the path
    of the draft, `rtl/clut_dma.v`, and the rules of steps 3 to 8 of
    this skill (give it the path of this file); not this conversation
    and not your reasoning. It may read the URLs the draft cites, to
    check quotes and dates, and makes no new searches. Ask it to check,
    and to list each finding with the claim, line or table it is about:
    1. dependencies: no dependent claim removes, replaces or
       contradicts an element of any of its parents;
    2. conclusions: each quote is at its line; each claim's elements
       are disclosed together in the version relied on; each D, I and G
       follows step 4;
    3. enablement: what the draft calls routine is routine;
    4. candidate variants: each is technically right against the RTL
       and the text;
    5. prior art: each Y names a second reference and a reason to
       combine; each date is as the source shows it; each reference
       rated the same in every section;
    6. completeness: every variant in a claim, every claim in full,
       every count right.
    Fix each finding in the draft and send the fixed draft back to the
    same subagent, for at most two rounds. A finding you do not accept
    stays in the report as open, with both views; never drop one
    silently.

12. **Report.** Write `build/review/YYYY-MM-DD-review.md`, or with `-2`,
    `-3` … when that file exists (create the directory; `build/` is not
    in git). Sections, in this order:
    1. Scope: the document, the provenance of each published version,
       the steps run and skipped, and "This is not a legal opinion."
    2. Summary: the number of claims, how many with G or I, the
       enablement findings, the wording findings, the candidate
       variants, the X and Y references; at most ten lines.
    3. Elements.
    4. Claims and claim tree.
    5. Disclosure chart, and the conclusion per claim.
    6. Enablement.
    7. Wording.
    8. Design-arounds and candidate variants.
    9. Prior art, with the queries.
    10. Fresh eyes.
    11. Independent check: each finding, fixed or open, and the rounds.
    Then tell the user the path and the summary, and stop.
