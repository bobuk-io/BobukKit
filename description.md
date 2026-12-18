Share assistant Markdown rendering and copy in BobukUI

Extract a public BobukUI assistant reply component from AgentChatView for ACP and direct API chat. Reuse ChatMarkdownView so both callers get the same lists, fenced code, bold, text scale, and selection. Put double-click and Copy Markdown on the shared component and have both copy the exact source as plain text. Keep ACP activity, streaming status, and Regenerate working. Share the existing AgentChatSession prompt history rules for the Ting caller so both providers use the same recall behavior.

Extend AgentChatSessionTests to verify Markdown blocks and inline bold, both reply copy actions against an isolated pasteboard, and history navigation including draft restoration and the existing bounds and deduplication. Add a sample reply to the existing offscreen gallery and inspect the generated PNGs in the Worker run. Raise VERSION so Ting can identify the landed snapshot. The full BobukKit test suite must pass.

## Files

- `Sources/BobukUI/AgentChatView.swift`
- `Sources/BobukUI/ChatMarkdownView.swift`
- `Tests/BobukUITests/AgentChatSessionTests.swift`
- `Examples/Gallery/main.swift`
- `VERSION`