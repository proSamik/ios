# SubclipComposition spike

Swift test bed for one composition shared by web, desktop, cloud and iOS.

- `Sources/SubclipComposition`: an order-preserving JSON model (byte-identical round trip), `.subclip` sidecar resolution, a Swift port of the desktop `projectContentHash`, a typed lens over the composition, and agent edit intents compiled to RFC 6902 patches with inverses.
- `Sources/NativeRender`: an AVFoundation + Core Animation renderer for media, text and captions.
- `harness/js-oracle.mjs`: runs the desktop app's real TypeScript hash code and a JS patch applier, so results can be checked against JS.

```
swift test                                    # 11 tests on the cloud-render fixtures
swift build -c release --product native-render
.build/release/native-render <bundle.subclip> out.mp4
```
Environment variables: `SUBCLIP_FIXTURES` (default `/Volumes/Projects/prod_app/Subclip/cloud-render/fixtures`) and `SUBCLIP_APP` (default `/Volumes/Projects/prod_app/Subclip/Ai-video-editor`).
