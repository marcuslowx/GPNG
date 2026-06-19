# \# gpng

A gpng file is an ordinary PNG with the data behind the chart embedded inside the file. The data is in a standard chunk that any existing PNG tool already
knows how to skip safely. Open it in anything — a browser, an image
viewer, a journal's typesetting pipeline — and it behaves like a normal
PNG. Open it with something that knows about gpng, and the underlying
data table is right there in the same file.

The motivation is twofold: transparency (the data behind a published
figure shouldn't live in a separate spreadsheet that can get lost or
go out of sync with the figure) and accessibility (a screen reader user
should be able to get a real, navigable data table instead of relying
on whatever alt text the author happened to write).

## \## Status

Early draft, v0.1. This is a proof of concept, not a finished standard.
The spec, schema, and code here are meant to be argued with — see
[Contributing](#contributing) below.

\## LLM disclosure

Claude Code was used in this project.

## \## How it works

The data is stored in a standard PNG `zTXt` chunk under the keyword
`gpng-data`, as zlib-compressed UTF-8 JSON. `zTXt` is part of the base
PNG spec (not a new chunk type), so no new tooling is required just to
*not break* a gpng file — any compliant PNG reader already ignores
chunks it doesn't recognise.

The JSON payload carries the chart's data in columnar form, the mapping
from chart roles (x, y, colour, ...) to those columns, resolved axis/
legend labels, and — this is the part that matters most for
accessibility — a pre-rendered, properly tagged HTML `<table>` and a
plain-language summary sentence. A consumer doesn't need to understand
any of the schema to get something useful: it can just lift the table
out and show it.

Full details are in [`gpng-spec-v0.1.md`](./gpng-spec-v0.1.md) and the
normative [`gpng-schema-v0.1.json`](./gpng-schema-v0.1.json).

## \## Quick start (R)

```r
source("inject\\\_ztxt\\\_chunk.R")
source("gpng\\\_save.R")
library(ggplot2)

p <- ggplot(mpg, aes(displ, hwy, color = class)) +
  geom\\\_point() +
  labs(x = "Engine displacement (L)", y = "Highway mpg", color = "Class")

gpng\\\_save(p, "fuel\\\_economy.png", width = 6, height = 4)
```

`fuel\\\_economy.png` is a completely normal PNG. Posting it, emailing it,
or running it through an image-resizing pipeline works exactly as it
would for any other PNG — the chart data just happens to be riding
along inside it.

## \## Reading a gpng file

From R, using the helper included in this repo:

```r
source("inject\\\_ztxt\\\_chunk.R")
json\\\_text <- read\\\_ztxt\\\_chunk("fuel\\\_economy.png", "gpng-data")
jsonlite::fromJSON(json\\\_text)
```

From Python, with no gpng-specific code at all — Pillow already reads
PNG text chunks natively:

```python
from PIL import Image
import json

im = Image.open("fuel\\\_economy.png")
im.load()
payload = json.loads(im.text\\\["gpng-data"])
print(payload\\\["accessible\\\_summary"])
```

## \## Repository contents

* `gpng-spec-v0.1.md` — the draft spec: container mechanism, payload
schema with field-by-field rationale, known limitations, and explicit
non-goals for this version.
* `gpng-schema-v0.1.json` — the normative JSON Schema for the payload.
The R code's actual output validates against this.
* `inject\\\_ztxt\\\_chunk.R` — low-level, dependency-free PNG `zTXt` chunk
writer and reader. Includes a from-scratch CRC-32 implementation,
checked byte-for-byte against Python's `zlib.crc32`.
* `gpng\\\_save.R` — the `ggplot2` integration: builds the JSON payload
from a `ggplot` object (`build\\\_gpng\\\_payload()`) and wraps `ggsave()`
to attach it (`gpng\\\_save()`).

## \## Current limitations

These are the known, deliberate gaps in v0.1, not yet bugs to fix:

* Only PNG is supported for now. SVG and PDF (which cover most
vector/print-quality journal figures) are a planned follow-up, not
yet started.
* Only the first layer of a `ggplot` is captured. Multi-layer plots
(e.g. `geom\\\_line() + geom\\\_point()`) emit a warning rather than
silently dropping the second layer's data.
* Only single-panel plots are supported; faceted plots aren't yet
handled.
* No unit metadata is populated yet (the schema has a field for it).
* Nothing ties the embedded data to the rendered pixels
cryptographically — there's no protection against the two getting out
of sync through a careless edit.
* Whether `zTXt` chunks survive a real journal production/typesetting
pipeline (recompression, format conversion, etc.) is untested.

## \## Roadmap

Roughly in priority order: verify chunk survival through a real
production pipeline; a Python equivalent of `gpng\\\_save()` for
matplotlib/Altair; a minimal browser extension or script that extracts
`accessible\\\_table\\\_html` and renders it inline, to make the accessibility
benefit real rather than theoretical; multi-layer and faceted plot
support; parallel conventions for SVG (a native `<metadata>` block) and
PDF (embedded file attachments, which already integrate with PDF/UA
accessibility tagging).

## \## Related work

This builds on existing, well-established mechanisms rather than
inventing a new one. Embedding structured JSON in PNG text chunks is
already common practice in other communities (e.g. Stable
Diffusion/ComfyUI embedding generation parameters); see this
[ImageMagick discussion](https://github.com/ImageMagick/ImageMagick/discussions/6000)
for background on why `zTXt` was chosen here over the newer `iTXt`
chunk type. On the accessibility side, this is meant to complement,
not duplicate, ongoing research into chart accessibility such as
[MatplotAlt](https://www.researchgate.net/publication/370203130_Chart_Reader_Accessible_Visualization_Experiences_Designed_with_Screen_Reader_Users)
and the W3C WAI-ARIA Graphics Module — gpng is trying to solve the "the
data isn't available at all" problem upstream of those.

## \## Contributing

This is early and the spec is genuinely up for debate — keyword
naming, payload field names, the columnar-vs-row-oriented choice, all
of it. Issues and pull requests are welcome, especially from anyone
who's tried embedding data in figures before, works on chart
accessibility, or has visibility into how journal production pipelines
actually treat image metadata.

## \## License

CC0

