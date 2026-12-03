# Readonly Matrix mathematics

The HTML parser recognises only standard `span`/`div[data-mx-maths]` messages.
It preserves their text fallback and attaches bounded source metadata. Plaintext
dollar delimiters and code samples are not interpreted as mathematics.

`NitroMathRenderer` uses bundled KaTeX 0.19.1 in a shared, non-persistent
WKWebView, with no network access. The JS/CSS/fonts and MIT license live in
`Resources/NitroKaTeX`. Rendering is serialized, deduplicated and bounded by a
10-second deadline. Views prepare images asynchronously and discard stale
completion updates when their input changes or they disappear.
WebKit's PDF capture is rasterized in memory to avoid blank GPU snapshots;
no PDF or message content is saved to disk. The renderer is attached behind the
native root only while active so WebKit does not suspend its animation frames.
Inline images are native TextKit attachments; block math
gets a horizontal scroll container. Unsupported LaTeX keeps its text fallback.
Inline formulas wider than the measured bubble are promoted to scrollable blocks
without shrinking the typesetting or changing source/copy text. Disclosure
containers are grouped before child layout so block math cannot split a single
`details` element into multiple controls.
This is a supported LaTeX subset, not a complete TeX installation.

Images are cached by source, display mode, point size, colour scheme and scale,
with count and memory budgets. Source length, nesting and rendered image size
are bounded. Copy and accessibility retain the original attributed fallback.
Active message views retain their prepared image snapshot independently of the
evictable shared cache, sharing a 16 MiB budget across the message and its nested
quotes, disclosures and table cells. Costs use actual bitmap row
bytes and height, including higher-precision pixel formats. Duplicate formulas
share one allocation. Preparation stops before retaining an image that would
exceed the budget; remaining formulas keep their source fallback even if they
exist in the shared cache. Cancelled consumers leave the shared queue immediately;
jobs without consumers are skipped unless rendering has already started.

Math messages and captions cannot be edited in the iOS composer yet: editing
is rejected before changing the current draft. The Rust SDK and editor are
unchanged. The notification extension includes only the source metadata type,
not the renderer or WebKit dependency.
