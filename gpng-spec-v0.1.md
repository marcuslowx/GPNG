# gpng: PNG files that contain the data they depict (draft spec v0.1)

## 1\. What this is

`gpng` is not a new file format. A gpng file **is a normal PNG file**, byte
for byte, with one extra chunk that contains the data presented the chart.
Any existing PNG viewer, image library, CMS, or typesetting pipeline that
doesn't know about gpng will open and display it exactly as it would any
other PNG — the embedded chunk is simply ignored, per the PNG
specification's own rules for unrecognised ancillary chunks.

The goal: when a chart is published as a `.png`, the data table behind it
travels with it in the same file, instead of living in a separate
spreadsheet, a supplementary-materials ZIP, or nowhere at all. We think this is good for transparency in academic publishing. A secondary goal is accessibility — the payload includes a pre-rendered, properly
tagged HTML data table and a plain-language summary, so a screen reader
user (or any downstream tool) doesn't need to understand the schema below
just to get something useful out of the file.

This draft deliberately keeps the file format itself dead simple (it's
just standard PNG) and puts all the actual design effort into the payload
schema (Section 3), since that's the part that's novel.

## 2\. Container mechanism

The data is stored in a standard PNG **zTXt** chunk (not a new, custom
chunk type — zTXt is part of the base PNG spec and already understood by
essentially every PNG-aware library):

|Field|Value|
|-|-|
|Chunk type|`zTXt`|
|Keyword|`gpng-data`|
|Compression method|`0` (zlib/deflate — the only method PNG defines)|
|Text|UTF-8 JSON, conforming to the schema in `gpng-schema-v0.1.json`|

Rationale for zTXt over the newer `iTXt` chunk type: `iTXt` adds optional
language-tag and translated-keyword fields and is, in practice, [less
reliably parsed by some common tools](https://github.com/ImageMagick/ImageMagick/discussions/6000)
(notably ImageMagick has had bugs reading `iTXt`). `zTXt` is older,
simpler, and has built-in compression, which is exactly what's needed
here.

A gpng-aware reader looks for a `zTXt` chunk with keyword `gpng-data`,
zlib-inflates the data, and parses it as JSON. A reader that doesn't know
about gpng skips the chunk entirely and renders the image normally — this
is required PNG-compliant behaviour, not a gpng-specific accommodation.

Only one `gpng-data` chunk per file is expected for v0.1 (single chart per
file; multi-panel/faceted figures are out of scope until v0.2+).

## 3\. Payload schema (informal summary — see the JSON Schema for the

normative version)

```json
{
  "spec\_version": "0.1",
  "generator": "gpng (R) via ggplot2 3.4.4",
  "created": "2026-06-19T10:00:00Z",
  "columns": \[
    {"name": "x", "type": "number", "unit": null},
    {"name": "y", "type": "number", "unit": null},
    {"name": "colour", "type": "string", "unit": null}
  ],
  "data": {
    "x": \[2018, 2019, 2020],
    "y": \[120, 150, 95],
    "colour": \["Western Cape", "Western Cape", "Western Cape"]
  },
  "encoding": {"x": "x", "y": "y", "colour": "colour"},
  "labels": {"x": "Year", "y": "Reported cases", "colour": "Region"},
  "accessible\_summary": "Chart with 6 data points. x ranging from 2018 to 2023; ...",
  "accessible\_table\_html": "<table><caption>...</caption>...</table>",
  "source\_data": null
}
```

Field notes:

* **columns / data**: `data` is **columnar** (one array per column, keyed
by column name), not row-of-records. This matches how R data frames and
pandas DataFrames are natively structured, and compresses slightly
better. `columns` carries per-column type and an (currently mostly
unpopulated) unit field for future use.
* **encoding**: maps a chart "role" to a column name. In v0.1, because the
data is captured *as plotted* (post-statistical-transformation), role
names and column names happen to coincide (both are the underlying
plotting library's aesthetic names — `x`, `y`, `colour`, etc.). This is
kept as a separate field anyway so v0.2+ can support roles that don't
literally match column names (e.g. when the raw/source data is used
instead).
* **labels**: human-readable axis/legend titles, when available. This is
what should be used as table headers and chart descriptions — `colour`
is a plotting-library term; `Region` is what a reader should see.
* **accessible\_summary**: a single deterministic, templated sentence
describing the chart's shape (point count, per-column ranges or
cardinality). Not LLM-generated, on purpose — it should be reproducible
and not require a network call at save time. This is intentionally also
a reasonable candidate for the figure's `alt` text.
* **accessible\_table\_html**: a complete, minimal, semantically-tagged
HTML `<table>` (real `<th scope="col">` headers, a `<caption>`) built
from `labels` and `data`. A consuming tool can drop this in verbatim
without knowing anything else about the schema — this is the
single biggest practical accessibility lever in the whole spec: a naive
consumer needs zero schema knowledge to get a real, navigable data
table.
* **source\_data**: optional, only present if explicitly requested at save
time. The original, pre-transformation input data frame (e.g. the raw
observations behind a histogram, before binning). Off by default
because for large datasets it can bloat the file considerably, and
because for most charts the "as plotted" data in `data` is what
actually corresponds to the picture.

## 4\. v0.1 scope and known limitations

This draft is deliberately narrow so there's something concrete to react
to and test. Known gaps, to be addressed in later versions:

* **Single layer only.** Multi-layer plots (e.g. `geom\_line() + geom\_point()`) only capture the first layer's data. The writer emits a
warning when this happens rather than silently dropping data.
* **Single panel only.** Faceted plots are not yet supported.
* **No units.** The `unit` field exists in the schema but nothing
populates it yet (would need something like the `units` R package).
* **No integrity binding.** Nothing cryptographically ties the embedded
data to the rendered pixels — a malicious or careless edit could in
principle change one without the other. Out of scope for v0.1; worth
revisiting (e.g. a hash of the data alongside a hash of the IDAT
chunks) if this is ever pursued for research-integrity purposes rather
than just convenience/accessibility.
* **No verified persistence through real publisher pipelines.** Whether
`zTXt` chunks survive a typical journal's typesetting/recompression
pipeline is untested and is probably the single biggest open risk for this idea overall.

## 5\. Non-goals for v0.1

* Not trying to capture the full ggplot2/Vega-Lite grammar.
* Not trying to be a general-purpose provenance/reproducibility format
(no captured source code, no environment info).
* Not proposing a new file extension — output files should stay `.png`.

