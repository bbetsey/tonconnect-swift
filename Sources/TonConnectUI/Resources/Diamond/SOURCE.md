# The 3D diamond's model

Nine files of little-endian 32-bit floats, read by `DiamondModel` with the
layout upstream's `scene.ts` expects. They are copied unchanged.

- Source: https://github.com/ton-connect/sdk, `assets/diamond/`
  (upstream serves the same files from `https://s.ton-connect.io/diamond/v1/`)
- Commit: a3cc577b9384b78a22b1884e928d53ddae5e530e (`@tonconnect/ui` 6.0.0)
- Licence: Apache-2.0, Copyright 2022 tonkeeper — the licence of the
  repository and of `packages/ui`. The repository carries no separate licence
  or notice for the diamond.

SHA-256:

```
0d5766f648aaa79cc21f25ae3b22582314ef0b607bfcd878aee556b62c22fadf  anchors.bin
8eefc0dc33a4b52dbbd1c92d7f8d314a845684b49e5fef05ad925b5a719c50d4  camera.bin
0654c1573d43f24503c05a1ab657bc82035aef07f5c4d43f0c2385de2b0e5a3b  facetProjection.bin
66cc376f8e59fcc9f21629f42f7de23d7ecddc67e6d301553b09da8886476c84  frames.bin
b870d53f6a27b6e8b1532d172e331b4a0b94a2d043642bd020fa28805d9b7f19  main.bin
c044bfadbb603e4903333b926b5c584f3d3d986381f90451b95e401df00b7085  planes.bin
fc0d15c14d6cc100aa8f6ffcdcf10bac2f95e560e3ca0a02569f99683f7b3c63  small.bin
a6a664c247f2beb952a29dec1ef7a2278b1057ad91c50a32453373f02f8fb36d  vertices.bin
10f8690db5df0be462b30fcdc228f78b4bad333f1b6cb6000a950707d9cff135  widths.bin
```
