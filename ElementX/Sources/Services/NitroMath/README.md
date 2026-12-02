# Readonly Matrix mathematics

The HTML parser recognises only standard `span`/`div[data-mx-maths]` messages.
It preserves their text fallback and attaches bounded source metadata. Plaintext
dollar delimiters and code samples are not interpreted as mathematics.

`NitroMathRenderer` uses the pinned iosMath package locally, without JavaScript,
WebViews or remote services. Inline images are TextKit attachments; block math
gets a horizontal scroll container. Unsupported LaTeX keeps its text fallback.
Inline formulas wider than the measured bubble are promoted to scrollable blocks
without shrinking the typesetting or changing source/copy text. Disclosure
containers are grouped before child layout so block math cannot split a single
`details` element into multiple controls.
This is a supported LaTeX subset, not a complete TeX installation.

Images are cached by source, display mode, point size, colour scheme and scale,
with count and memory budgets. Source length, nesting and rendered image size
are bounded. Copy and accessibility retain the original attributed fallback.

Math messages and captions cannot be edited in the iOS composer yet: editing
is rejected before changing the current draft. The Rust SDK and editor are
unchanged. The notification extension includes only the source metadata type,
not the renderer or iosMath dependency.
