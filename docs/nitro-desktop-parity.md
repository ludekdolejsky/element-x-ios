# Desktop parity additions (December 2026)

These additions are kept in Nitro services and picker components. Upstream hooks
are limited to composer attachment presentation, media caption completion/sending,
thread-list actions, emoji-only classification, and attachment font metrics.

## GIFs & Sounds

One attachment-menu entry opens two tabs. GIFs retain the existing Giphy service.
Sounds use the same pinned public catalog as Desktop. Catalog and clips are
bounded, credential-free requests without redirects; clip size and SHA-256 must
match before preview or upload. Playback converts Opus to AAC with the existing
audio converter. Send uses the existing Matrix voice-message upload (including
encryption) and captures the reply target when the picker opens. Closing cancels
local work and stops playback; files exist only for the operation/picker lifetime.

The public availability of the Lakatoš recordings is not an open-source licence.
Do not bundle or republish additional recordings without checking permission.

## Captions

The media-preview caption uses the existing room-scoped completion provider.
Custom shortcodes are expanded in Markdown-rendered HTML before sending. A small
`NitroRichMediaSender` adapter adds formatted captions without changing the
upstream media-sender protocol or its generated mocks. Ordinary captions still
use the existing send path; galleries remain galleries.

Caption completion receives the account's media provider for custom emoji images.
Its suggestion list shows at most two rows so the keyboard leaves room for media.
`NitroUploadImagePreview` isolates the static-image preview from QuickLook's
adaptive layout. It loads a bounded, oriented thumbnail off the main actor and
supports pinch zoom and gallery paging, with fixed crop/draw controls above it.
Animated images and unsupported formats fall back to QuickLook. Original files
and upload processing are unchanged.

## Emoji sizing

Inline custom emoji already follow the surrounding font's line height. The Nitro
classifier extends upstream emoji-only boosting to mixed custom/Unicode messages.
Reply fallback is excluded, while normal text, code, spoilers and links prevent
boosting. Attachment bounds read the current layout font, rather than retaining
the font used before boosting. This works with both TextKit versions without
mutating shared cached attachments. The animation pipeline is unchanged.

## Threads

The upstream room thread list already shows the latest reply. The added action
marks only loaded threads, using a snapshot of their latest reply event IDs and
the SDK's per-thread timeline receipts. It respects private receipts, does not
mark newer replies, and never manually resets unread counters. There is no
parallel Nitro inbox or watcher. Missing subscription/unfollow APIs are not
emulated in account data.
