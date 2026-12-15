# Receipt #2 in two states, as samples

Both files are the card of lavBNKR receipt #2, read from the contract with `tokenURI(uint256)` and then cut
out of the canvas the renderer puts it on. Same collection, same token, two states:

| file | state in the slot | block | read at |
| --- | --- | --- | --- |
| `receipt-2-cooling.svg` | `COOLING 48H` | 70 233 992 | 2026-12-14 08:32:54 UTC |
| `receipt-2-ready-to-close.svg` | `READY TO CLOSE` | 70 481 172 | 2026-12-14 22:16:50 UTC |

Reproduce either one, without any of our code:

    cast call 0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2 "tokenURI(uint256)(string)" 2 \
      --rpc-url https://mainnet.base.org --block 70233992

## What was cut, and why the sample is not the raw bytes

The renderer draws the card on a 700x700 canvas and paints a dark sheet behind it, which is why a
marketplace tile shows the card floating in a field. For a sample the two changes below are applied, and
nothing else:

1. the canvas is trimmed to the card, `viewBox="0 0 700 700"` becomes `viewBox="10 55 680 590"`, the plate
   the descriptor lays down at an offset of 10 by 55 in a 680 by 590 box;
2. the sheet is dropped, `<rect fill="#0B1220" width="700" height="700"/>`, so the rounded corners stay open.

Raw reads for reference: 9 558 bytes (cooling, md5 `3182d7e8bf772125e6961cb8083d5179`) and 9 561 bytes
(ready, md5 `5b4f736da3da770d776ebe52f36620d4`). The descriptor itself is untouched: removing the sheet from
the art everywhere would be a new deployment, and that is not what this is.

## The PNGs

The two `.png` files are 1360 by 1180 rasters of the SVGs, at twice the plate, for places that want a raster
instead of a vector. The card asks for `'JetBrains Mono', ui-monospace, Menlo, monospace` and embeds no
font, so the raster is faithful on a machine that has JetBrains Mono and falls back to that machine's
monospace otherwise.

One consequence of a card being drawn rather than stored: the two files here are single reads, and a
marketplace that shows a receipt from its cache can be showing an older read than the chain. Before buying,
ask the marketplace to re-read the metadata through its own refresh action and check the `SNAPSHOT` line
inside the card for how fresh the copy is.
