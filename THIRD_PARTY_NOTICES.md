# Third-party notices and implementation references

## Apricityx/WorkshopAndroidDownloader

- Repository: <https://github.com/Apricityx/WorkshopAndroidDownloader>
- License declared by that upstream repository: Apache License 2.0 (see its root \`LICENSE\` file).
- Use in this repository as of this revision: protocol research and architecture reference only. The current Swift files were independently authored; the upstream Kotlin implementation has not been copied into the iOS target.

If a future change copies, ports, or adapts source code from that repository, do not rely on this note alone. Before merging:
1. Include a copy of the Apache-2.0 license in the relevant distribution/source package.
2. Preserve applicable copyright, patent, trademark, and attribution notices.
3. Mark modified source files with prominent notices that they were changed.
4. Include any upstream \`NOTICE\` content if one is present in the upstream distribution.
5. Record the exact upstream revision and identify which files were adapted.

The iOS app does not include Steam account credentials or any third-party service secrets.

## Project license

This repository's own license has not yet been selected. No license is implied by the existence of this notice.

## Meta / Zstandard (zstd) library

- Package: <https://github.com/meta/zstd>
- Version pinned by the Xcode project: **1.5.7**
- Product/module: `libzstd`
- License: BSD License for Zstandard software (Meta Platforms, Inc. and contributors).
- Use: Zstandard decompression for Steam's VZstd depot chunk container. The package is resolved from its upstream Swift Package Manager repository; its source is not copied into this repository.
- The upstream BSD license permits source and binary redistribution subject to retaining the copyright notice, conditions, and disclaimer. The package's `LICENSE` file is the authoritative complete text: <https://github.com/meta/zstd/blob/v1.5.7/LICENSE>.


### Zstandard BSD license text (version 1.5.7)

```
BSD License

For Zstandard software

Copyright (c) Meta Platforms, Inc. and affiliates. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

 * Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

 * Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

 * Neither the name Facebook, nor the name Meta, nor the names of its
   contributors may be used to endorse or promote products derived from this
   software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```


## 7-Zip LZMA SDK C decoder

- Upstream: https://github.com/ip7z/7zip
- Source revision: d3296e39e1f1f92c7b41c0c3848e65640428d42d
- Files included under Vendor/CLZMA/: LzmaDec.c, LzmaDec.h, 7zTypes.h, Precomp.h, and Compiler.h, plus a small project-authored C wrapper.
- The upstream LZMA SDK states that it is in the public domain: https://www.7-zip.org/sdk.html. The imported decoder files also carry Igor Pavlov public-domain notices. The wrapper was independently written for this project.
- Use: raw LZMA1 decompression for Steam VZip chunk payloads. Only the decoder is included; no 7-Zip archive extraction code is used.
- Resource controls are enforced by the wrapper and Swift VZip parser: bounded expected output, bounded LZMA dictionary property, exact decoded output length, and VZip CRC32. Manifest Adler32 remains a separate required verification after decompression.
