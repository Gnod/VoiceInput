# VoiceInput

macOS menu-bar voice input app. Hold Fn to speak, release to inject text.

## Features
- 🎤 Hold Fn key to record, release to stop
- 🗣️ Apple Speech Recognition (zh-CN, en-US, zh-TW, ja-JP, ko-KR)
- 💬 Auto-inject text into focused input field via Accessibility API
- 🌊 Real-time waveform overlay
- 🤖 Optional LLM refinement for speech correction
- ⌨️ CJK input method auto-switching

## Requirements
- macOS 14+
- External microphone (Mac mini has no built-in mic)
- Permissions: Accessibility, Input Monitoring, Microphone, Speech Recognition

## Build
```bash
swift build -c release
make install
```

## Install
Download from Releases or build from source. Drag VoiceInput.app to /Applications.

First launch: right-click → Open to bypass Gatekeeper (unsigned).
