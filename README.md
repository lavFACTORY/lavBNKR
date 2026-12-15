# lavBNKR - Liquid Staking Receipt

lavBNKR is the BNKR branch of lavNFT, the Liquid Account Vault NFT standard. Every deposit mints an ERC-721 receipt, and the staked position lives in that receipt's own ERC-6551 account, so the position travels with the token.

<p align="center">
  <img src="assets/receipt-preview.svg" alt="lavBNKR receipt #4 drawn as an on-chain SVG card: 40,000 BNKR staked principal, a 1.01x points boost, 126.88 BNKR of stream earned, and the ERC-6551 account that holds the position" width="440">
</p>

Receipt #4, drawn by the renderer. `tokenURI(uint256)` on the receipt returns the metadata as a JSON
data URI whose `image` field holds this card: the mark, the ramp bar, the account box and every figure
on it are assembled on chain at read time, from the receipt and the staking contract, with no server, no
image host and no off-chain file. The card stamps the moment it was read, so the preview above is a
single snapshot of a moving position: ask for the same receipt again and the same card comes back with
the stream and the stamp advanced.

| | |
| --- | --- |
| receipt | `0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2` |
| renderer | `0x1Fa4f2320C463bfAFB3f698C504FA41F36BbC874` |
| chain | Base, 8453 |
| verified | exact match, 2026-12-09, 36 functions decoded: 12 write, 24 read |
| runtime | 10 878 bytes of the 24 576 cap |
| creation | 12 137 bytes, before the constructor arguments |
| licence | MIT for this repository. The renderer is a separate contract, see Licences. |

Two renderer addresses appear in this file and they are not a copy of each other. The constructor was given the deploy-time renderer, `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7`, and the table above names the renderer the receipt points at today, which is what `descriptor()` on the receipt returns. The switch is public: `setDescriptor(address)` was called on the receipt on 2026-12-10, in transaction `0x5d50ca5195e750168f244781d02ac1c98d128fb615eaba03a7b5ce37d48af93c`, block 68619150, two minutes after the new descriptor was deployed at block 68618552.

## Not affiliated with Bankr

lavFACTORY is an independent project. It is not affiliated with, endorsed by, sponsored by or connected to
Bankr, the team behind BNKR, or any of their affiliates, and nothing in this repository has been reviewed,
approved or audited by them.

BNKR and Bankr are that project's names and belong to it. They appear here only to state which token and which
staking contract this receipt works with. The receipt is community-driven infrastructure built by lavFACTORY
contributors to provide secondary liquidity and flexibility for BNKR stakers.

The receipt stakes into the public staking contract deployed on Base at `0x88470240FF0663Faefa68B1D7621b472DdD9584A`.
The position is accounted for by that contract, not by anything in this repository. Calling it is an ordinary
on-chain call to an open, permissionless smart contract. There is no partnership, no privileged access, and no
integration beyond standard on-chain calls.

## What is in here

| file | what |
| --- | --- |
| `src/LavStakeReceipt.sol` | the receipt: one ERC-721 token per staked position, one ERC-6551 account per token |
| `src/interfaces/` | the five interfaces it talks to: IERC20, IBnkrStaking, IERC6551, IDescriptor, ILavStakeReceiptCard |
| `foundry.toml` | the build profile, so the settings travel with the source |
| `test/` | the suite, forked against Base |
| `docs/verification.md` | the on-chain walkthrough of receipt #3, from mint to burn, with block numbers |
| `docs/SECURITY-REVIEW.md` | an internal engineering review of this contract's own logic, with the block evidence, and an explicit note that it is not an independent audit |

## Entry points

Write: `deposit(uint256)` mints a receipt and stakes the position from that receipt's own account. `claimFor(uint256)` harvests the stream into the account and is permissionless. `close(uint256)` withdraws and burns the receipt once the position's cooldown has passed. `setDescriptor(address)` moves the renderer, `freezeDescriptor()` makes that move final. The rest is the ERC-721 surface.

Read: `cardOf(uint256)` returns the record the renderer draws, in one static call. Alongside it, `positionView(uint256)`, `accountFor(uint256)`, `receiptPalette(uint256)`, `descriptor()` and `tokenURI(uint256)`.

Two figures come from the staking position itself: the points ramp runs to a 2.00x cap over a year, and the cooldown before a close is 48 hours. Every number on the card is read from the staking contract at the moment the card is asked for, so a marketplace is showing a snapshot.

## Building

```sh
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
forge install foundry-rs/forge-std --no-commit
forge build
```

Both libraries are needed: the receipt imports ERC721 and Ownable, and the tests import forge-std.

Confirm the OpenZeppelin release that produced the deployed bytecode:

```sh
git -C lib/openzeppelin-contracts describe --tags
```

The deployed code carries no metadata and no source hash, so the release is not recorded in it. The tag above is the one the deployed build used.

## Tests

```sh
export BASE_RPC_URL=...
forge test
```

The suite forks Base on purpose. The design rests on two facts that only a real chain can confirm: that the staking contract counts a position by `msg.sender`, and that an ERC-6551 account can be that `msg.sender`. A mock would confirm neither. The renderer used in the tests is the deployed one, by address, so the suite does not need the renderer source.

## Verifying on the explorer

Method **Solidity (Standard-Json-Input)**, compiler `v0.8.24+commit.e11b9ed9`, contract `LavStakeReceipt`, licence `MIT License (MIT)`.

Settings: `viaIR: true`, optimizer enabled at `runs: 200`, `evmVersion: "shanghai"`, and metadata `{"bytecodeHash": "none", "appendCBOR": false}`.

`appendCBOR: false` is not optional. With `bytecodeHash: "none"` alone, solc still appends a 13 byte footer, `fe` plus CBOR carrying the compiler version. The creation code then comes out 12 150 bytes instead of 12 137 and the match fails.

Constructor arguments, 128 bytes, in this order:

```text
00000000000000000000000022af33fe49fd1fa80c7149773dde5890d3c76f3b
00000000000000000000000088470240ff0663faefa68b1d7621b472ddd9584a
00000000000000000000000041c8f39463a868d3a88af00cd0fe7102f30e44ec
000000000000000000000000a24e96fe0dfa1271ef5c0b1d3c967b909760e9a7
```

1. the BNKR token on Base
2. the BNKR staking pool
3. the ERC-6551 account implementation, that is the account logic itself. Never the ERC-1967 proxy in front of it: through the proxy the inner hop reads an empty slot in the clone's storage and delegates into `address(0)`. It is also a one shot decision, because the implementation is part of every account address.
4. the renderer, as it was at deployment. This is the `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7` address from the note at the top, and it is not the renderer in use today: `setDescriptor(address)` moved the receipt to the current one on 2026-12-10, block 68619150.

A flattened source verifies as well as this tree, because the profile writes no metadata: nothing in the artifact refers back to the file layout. The compiler settings still have to match, because they change the code itself.

## The renderer

One external function, `tokenURI(address,uint256)`, selector `0xe9dc6375`. It is a sibling of the vault renderer: the same style block, the same canonical mark, the same card geometry, the same formatters, so the two cards read as one family. Its profile differs from the receipt's: `evmVersion: "cancun"` and `bytecodeHash: "ipfs"`.

`contractURI()` on the receipt forwards to `collectionURI(address)` on the renderer, and the renderer carries one function only, so that call reverts. The collection page of this receipt answers nothing, by design. Nothing reads that door: the card of an individual receipt is `tokenURI(uint256)`, which goes through `cardOf` and never through `contractURI`.

## The card's states

The slot at the top right of the card carries the state of the position, and the renderer's own `_status` picks it in this order of precedence:

| what the position is doing | what the card prints |
| --- | --- |
| the body is withdrawable and waiting for the close | `READY TO CLOSE` |
| a request has been sent and the body is still locked in the 48 hour cooldown | `COOLING 48H` |
| a year has been walked and the boost sits at its cap | `CAPPED AT 2.00x` |
| an ordinary open position | `RAMP n%` |

The card is drawn from the position at the moment it is asked for, so that slot is what a marketplace renders while a receipt is on sale, and it is worth reading before a purchase rather than after one.

Receipt #2 in this collection is the worked example: its card printed `COOLING 48H` with `STAKED PRINCIPAL 0.000 BNKR` while its body waited out the cooldown, and prints `READY TO CLOSE` now that the body is withdrawable, while receipt #4 prints `RAMP 1%` with 40,000 BNKR beside it. The same call answers both, today or at a past block:

```sh
cast call 0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2 "tokenURI(uint256)(string)" 2 --rpc-url https://mainnet.base.org --block 70233992
```

Two properties go with that table. `STAKED PRINCIPAL` counts the staked body only, so a receipt whose body has left the staking position reads `0.000` there whatever the slot says, while the claimable stream line stays where it was, because yield does not follow the stake. And the card draws no timer: the queue that ends a cooldown lives in the staking contract, so the card says which of the four states the position is in and nothing about how much of a wait is left on it.

A card that is drawn rather than stored brings one more thing with it, and it matters to anyone buying from a listing: marketplaces cache metadata and artwork, so what a buyer opens can be an older read than the chain.

The `SNAPSHOT` line inside the card is the time of the read it shows, which is how the age of a listing is checked, and before a purchase the marketplace should be asked to re-read the metadata through its own refresh action. The call above needs no refresh: it goes to the receipt every time.

## Genesis receipts and provenance

The collection is `lavBNKR Receipt`, an ERC-721. The first four receipts were minted during the December 2026 launch, and one of them, #3, was closed and burned as a full exit test. This is a chronicle of those four, written once: the collection stays open, so a later mint adds to it without changing anything below.

| receipt | minted | in | state |
| --- | --- | --- | --- |
| #1 | block 67304901, 2026-12-07 13:49:15 | 100 BNKR | open |
| #2 | block 67352246, 2026-12-07 16:27:04 | 1,000 BNKR | open |
| #3 | block 67444985, 2026-12-07 21:36:12 | 9,130.098848925335339806 BNKR | closed and burned at block 69504961, 2026-12-12 16:02:47 |
| #4 | block 67710543, 2026-12-08 12:21:24 | 40,000 BNKR | given away on 2026-12-12, transaction `0x7a863174c9bf424592f7493f74baa24e17898376fceaddee502a62272531e08f`, now held by `0xe97E0a58bCfb2209eAFC8b0cfADA7F5EF4cEEDB9` |

Where the BNKR came from: one swap through the 1inch router at block 67304070 bought 50,230.098848925335339806 BNKR for 0.0063 ETH. The four deposits above sum to exactly that figure, to the wei, so the first four receipts are the whole of that purchase and no part of it was left idle.

Two of the four have moved since the launch, and neither move was an exit. Receipt #3 was closed and burned as the full exit test.

Receipt #4, the 40,000 BNKR one, was given away on 2026-12-12 and delivered with a single `safeTransferFrom` at block 69521280: the receipt changed hands and the position did not change at all, because the staked body, the points ramp and the unclaimed stream belong to the account the receipt carries, and that account answers to whoever holds the receipt. The three unclosed positions still hold 41,100 BNKR between them, though they no longer all belong to the wallet that minted them.

The walkthrough of receipt #3, from its mint to its burn, with block numbers and the arithmetic checked to the wei, is in [docs/verification.md](docs/verification.md).

## Licences

This repository is MIT. The receipt and the interfaces in `src/` may be used, forked and redeployed.

The renderer is a separate contract at `0x1Fa4f2320C463bfAFB3f698C504FA41F36BbC874`. It is UNLICENSED and all rights reserved, it is not part of this repository, and its source is published on the explorer for reading only. A fork of the receipt brings its own renderer: the address is a constructor argument, so nothing stops a fork, and nothing in a fork may reuse the renderer code.

The interface `ILavStakeReceiptCard` describes the record the renderer reads. It appears in two places by design: in this repository under MIT, and inlined in the renderer under the renderer's own licence. The two declarations have to match field for field.
