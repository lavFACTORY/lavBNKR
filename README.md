# lavBNKR Liquid Staking Receipt

Canonical implementation of **lavBNKR** (Liquid Account Vault NFT) on Base.

lavBNKR is a yield-bearing ERC-721 receipt wrapping official BNKR staking, combining secondary liquidity for 2x time-boosted staking positions with ERC-6551 Token Bound Accounts (TBA).

## Deployed Contracts (Base Mainnet)

| Contract | Address | Verification Status | Notes |
| :--- | :--- | :--- | :--- |
| **LavStakeReceipt** | [`0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2`](https://basescan.org/address/0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2#code) | Exact Match (viaIR, shanghai) | Core receipt (36 functions: 12 write, 24 read) |
| **LavStakeReceiptDescriptor** | [`0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7`](https://basescan.org/address/0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7#code) | Exact Match (viaIR, cancun) | Standalone metadata renderer (`tokenURI`) |

### Architecture & Intended Behavior

- **Core Vault / Receipt**: `LavStakeReceipt.sol` handles deposits into the canonical BNKR staking pool, mints an ERC-721 receipt, creates a dedicated ERC-6551 TBA per position, and routes staking yield.
- **Renderer / Descriptor**: The descriptor is deployed as a standalone contract with a single external entry point `tokenURI(address,uint256)`.
- **Collection Metadata**: Calling `contractURI()` forwards to `collectionURI(address)` on the renderer. As collection-level metadata is omitted in the production renderer, `contractURI()` reverts by design.

## Verification & Compilation Profiles

The two contracts use independent compilation profiles:

1. **Receipt (`LavStakeReceipt`)**:
   - Compiler: `v0.8.24+commit.e11b9ed9`
   - EVM Version: `shanghai`
   - Optimizer: `runs: 200`, `viaIR: true`
   - Metadata: `bytecodeHash: "none"`, `appendCBOR: false`
   - *Note on Standard-JSON input*: `appendCBOR: false` is required to prevent solc from appending the 13-byte compiler version CBOR footer.

2. **Descriptor (`LavStakeReceiptDescriptor`)**:
   - Compiler: `v0.8.24+commit.e11b9ed9`
   - EVM Version: `cancun`
   - Optimizer: `runs: 200`, `viaIR: true`
   - Metadata: `bytecodeHash: "ipfs"`

### Constructor Arguments (`LavStakeReceipt`)

The constructor takes 128 bytes encoding four canonical addresses:

```text
00000000000000000000000022af33fe49fd1fa80c7149773dde5890d3c76f3b
00000000000000000000000088470240ff0663faefa68b1d7621b472ddd9584a
00000000000000000000000041c8f39463a868d3a88af00cd0fe7102f30e44ec
000000000000000000000000a24e96fe0dfa1271ef5c0b1d3c967b909760e9a7
```

1. `_bnkr`: `0x22af33fe49fd1fa80c7149773dde5890d3c76f3b` (BNKR token on Base)
2. `_bnkrStaking`: `0x88470240ff0663faefa68b1d7621b472ddd9584a` (BNKR Staking pool)
3. `_erc6551Account`: `0x41c8f39463a868d3a88af00cd0fe7102f30e44ec` (ERC-6551 Account implementation)
4. `_descriptor`: `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7` (Verified Descriptor)

## Building & Testing

### Prerequisites

Install OpenZeppelin Contracts v5.0.2:

```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.0.2 --no-commit
```

### Build

```bash
forge build
```

### Run Tests

```bash
forge test
```

## Security & Authorship

- Built and maintained by **lavFACTORY**.
- Code released under the **MIT** license.
