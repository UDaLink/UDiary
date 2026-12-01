# 0001 — Five native apps, no cross-platform UI framework

Status: accepted (2026-11-30)

## Context

UDiary targets iOS first, then HarmonyOS, Android, macOS, and Windows. The app
is small: lists, a text editor, settings, a sync engine. The risky part is not
UI code but the storage, crypto, and sync layers, which must behave identically
everywhere.

Options:

- A. Flutter or React Native for all five.
- B. Native UI per platform, shared protocol and test vectors.
- C. Native on Apple, web wrapper elsewhere.

## Decision

B. iOS and macOS use SwiftUI over a shared Swift package; HarmonyOS uses
ArkTS/ArkUI; Android uses Kotlin + Compose; Windows uses WinUI 3 + C#.

## Consequences

- Each platform needs its own UI work, roughly 3–4k lines for v1.
- Native text input, keyboard, IME, accessibility, and platform conventions
  come for free, which matters for a writing app.
- The shared surface is `spec/` plus `fixtures/`, not code. Drift is caught by
  vectors, not by a compiler.
- A future Rust core can replace per-platform storage/crypto without touching
  UI, because the protocol boundary already exists.

Flutter was rejected because Chinese IME behavior, selection handles, and
system text features are the product; a custom-rendered editor would fight the
platform. A web wrapper was rejected on offline and privacy grounds.
