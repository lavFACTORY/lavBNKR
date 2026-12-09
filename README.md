# LavStakeReceipt pack

The receipt is the ERC-721 that a staked BNKR position mints. One receipt per deposit, the staked tokens live in that receipt's ERC-6551 account, and the card is drawn by the renderer at `0xa24E96...`.

| what | value |
| --- | --- |
| receipt | `0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2` |
| chain | Base, 8453 |
| renderer it points at | `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7`, verified on 2026-12-09 |
| runtime | 10878 bytes of the 24576 cap, headroom 13698 |
| creation | 12137 bytes, without the constructor arguments |
| verified | not yet |
| licence | MIT, while the renderer stays UNLICENSED |

## What is in here

| file | what |
| --- | --- |
| `src/LavStakeReceipt.sol` | the receipt. 17338 bytes, md5 `52d2d4c63c648ea5306afac733a32e15`. One external surface of 13 functions plus the ERC-721 and Ownable surface it inherits. |
| `src/interfaces/` | the five interfaces it talks to, IERC20, IBnkrStaking, IERC6551, IDescriptor and ILavStakeReceiptCard |
| `foundry.toml` | the profile the repository builds with, copied in so the settings travel with the pack |
| `constructor-args.hex` | the four arguments ABI encoded, 128 bytes, no prefix, ready for `cast` when the creation code is prefixed by the script |
| `constructor-args.md` | the argument list written out by hand, and the checklist for after the deploy |
| `artifacts/` | the creation and runtime payloads from the deploy archive, plus the `0x` prefixed copy of the creation code |
| `pack_tools.py` | hashes, address, fill, extract, gate, code, card, constructor, selftest. Pure python, its own keccak. |
| `build.sh` | compiles the standard input, fills the hashes, writes `artifacts/`, gates |
| `deploy.sh` | the pinned CREATE, which now refuses to run because its nonce is spent |
| `expected_hashes.json` | the record: source, import tree, profile, size, constructor, deploy plan, chain state, open items |
| `OPEN-ITEMS.md` | the three things that are not settled, with the evidence for each |
| `CHECKSUMS.md` | md5, sha256 and keccak256 for every file here |

## The import tree

Local and complete:

    src/LavStakeReceipt.sol
    src/interfaces/IBnkrStaking.sol
    src/interfaces/IDescriptor.sol
    src/interfaces/IERC20.sol
    src/interfaces/IERC6551.sol
    src/interfaces/ILavStakeReceiptCard.sol

External and missing:

    @openzeppelin/contracts/token/ERC721/ERC721.sol
    @openzeppelin/contracts/access/Ownable.sol
    plus whatever those two pull in, which depends on the OpenZeppelin release

Without those two nothing compiles, so `LavStakeReceipt_standard_input.json` is not in this folder yet. `make-input.py` closes the gap from the library that is already in the repository:

```sh
git -C lib/openzeppelin-contracts describe --tags      # record it, the bytecode does not carry it
python3 make-input.py . LavStakeReceipt_standard_input.json
```

It reads `foundry.toml`, walks the import graph from `src/LavStakeReceipt.sol`, applies the remappings, and writes every source it reaches into one standard input. `OPEN-ITEMS.md` item 1 lists the other routes.

Two facts about the version. The family is **v5**, which the artifact itself proves: the runtime carries `OwnableUnauthorizedAccount(address)` `0x118cdaa7` and `OwnableInvalidOwner(address)` `0x1e4fbdf7`, which are v5 custom errors, while v4 reverted with strings. The minor and patch version is **not** in the bytecode: this profile writes no metadata and no source hash, so nothing in the artifact records the release. That is why the script reads the lib folder instead of a download.

## Commands

```sh
python3 pack_tools.py selftest                    # keccak and CREATE arithmetic against known vectors
python3 pack_tools.py constructor                 # the four arguments against the pack, word by word
python3 pack_tools.py code artifacts/receipt-runtime.hex
python3 check-size.py artifacts/receipt-creation.hex
bash build.sh                                     # needs the standard input, see above
```

## Verifying it on the explorer

Because `foundry.toml` pins `cbor_metadata = false` and `bytecode_hash = none`, there is no metadata tail and no source hash in this bytecode. A verification therefore compares pure bytecode, which has two consequences worth knowing:

- a flattened source is as good as the tree, because nothing in the artifact refers back to the file layout
- the compiler settings still have to match exactly, because they change the code itself: `0.8.24+commit.e11b9ed9`, optimizer on at runs 200, `shanghai`, and `via_ir` on

The two routes, best first:

```sh
# foundry resolves the imports, the remappings and the profile by itself
forge verify-contract 0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2 \
  src/LavStakeReceipt.sol:LavStakeReceipt --chain base \
  --constructor-args $(cat constructor-args.hex) --watch

# by hand, once the OpenZeppelin sources are in the pack
solc --standard-json LavStakeReceipt_standard_input.json > solc-out.json
python3 pack_tools.py fill solc-out.json
python3 pack_tools.py gate solc-out.json
```

On the explorer the licence field is `MIT License (MIT)`, the contract name is `LavStakeReceipt`, and the constructor arguments go in the field the explorer shows for them: the same 128 bytes as `constructor-args.hex`.

## Two things to know about the contract itself

**The collection door reverts on purpose.** `contractURI()` forwards to `collectionURI(address)` on the renderer, and that renderer carries one function only, `tokenURI(address,uint256)`. So the collection page of this receipt answers nothing. Collection metadata is not wanted, so the door stays shut, and the card of an individual receipt does not use it.

**The deploy script is history.** It pins the sender at nonce 1 and the address at `0xdf6225...`, and that nonce is spent, so it stops on its own check. That is intended. To deploy a new one, re-plan the address with `python3 pack_tools.py address <sender> <nonce>`.

## Why this pack exists next to the deploy archive

The archive was written before the renderer was cut and before anything was verified. It pairs a pre-cut renderer source with a post-cut renderer artifact, and its receipt section could not answer either of the two questions a verification needs: how many constructor arguments, and whether the artifact came from that source. This folder keeps the parts that are correct, drops the parts that are stale, and names the open items instead of guessing.
