# Notices

## vise-youtube

vise-youtube is a derivative of phone-kit 0.3.0, from https://github.com/dazacode/phone-kit at commit 68df9af4c6cd1683506b50d72fdfa47049b6f77d.

The derived runtime, C plugin, Rust host and page SDK retain the upstream MIT OR Apache-2.0 license texts in LICENSE-MIT and LICENSE-APACHE. The original upstream notice is preserved in NOTICE-phone-kit.md.

Changes made for vise-youtube include:

- Separate vise-youtube/vise_youtube identifiers, paths, events and WebView2 profile.
- A YouTube app manifest with an HTTPS remote URL and a restricted YouTube/Google navigation allowlist.
- A YouTube control bridge and remote-message restrictions.
- Windows build, packaging and installation scripts.

The render-target approach originates in phone-kit. Its upstream notice credits vise-trailer and Palmshift for working out the handset render-target sequence; phone-kit states that its implementation is its own.

## VISE SDK

plugin/third_party/vise-sdk/include/vise.h is from VISE (letilav0/VISE), MIT. See plugin/third_party/vise-sdk/LICENSE and SOURCE.txt. The vendored SDK is version 0.5.2, ABI 1.6.

## Runtime services and game content

Microsoft Edge WebView2 and YouTube are used at runtime; they are not shipped in this repository. YouTube is subject to its own terms. No GTA/Rockstar game executable, game code, art, fonts or other game assets are included. This is an independent community mod and is not affiliated with or endorsed by Rockstar Games, Take-Two Interactive, Google, YouTube, VODKA or the phone-kit authors.
