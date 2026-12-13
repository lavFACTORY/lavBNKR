# Security

## Reporting a vulnerability

Please report privately, not in a public issue.

- **GitHub private vulnerability reporting** is the preferred channel: on the repository page, Security, then
  Report a vulnerability. It opens a private thread and keeps the report with the code.
- **Email:** `security@lavfactory.xyz`.

Please include what you can of: the affected contract and address, the function or code path, a description of
the impact on user funds or on the position, and a reproduction (a fork test, a `cast` call, or a transaction
hash). A failing test against this repository's suite is the fastest thing to act on.

What to expect: an acknowledgement within **72 hours**, an assessment with a fix plan or a decision within
**10 days**, and credit in the fix commit or release notes if you want it. Please give us **90 days** before
publishing, or until a fix is live, whichever comes first.

## Safe harbour

Research and testing in good faith are welcome and we will not pursue legal action for it. Two conditions, and
they are the usual ones: do not touch other people's funds, and do not degrade the service.

Specifically do not: test against mainnet with funds that are not yours, attempt denial of service against
public RPC endpoints or the site, use social engineering or phishing against the team or holders, or access
data that is not yours. Working on a fork of Base, or against the deployed contracts with your own tokens, is
exactly the right way to do it.

## In scope

| target | address | status |
| --- | --- | --- |
| `LavStakeReceipt` | `0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2` | verified on Base, exact match, 2026-12-09 |
| `LavStakeReceiptDescriptor`, in use | `0x1Fa4f2320C463bfAFB3f698C504FA41F36BbC874` | the renderer the receipt points at today; read it back with `descriptor()` on the receipt |
| `LavStakeReceiptDescriptor`, at deployment | `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7` | verified on Base, exact match, 2026-12-09; still live, no longer pointed at |
| this repository, `src/` and `test/` | | MIT |

All of them are deployed on Base, chain id 8453.

Two descriptors rather than one, because the renderer address is a constructor argument and the owner can move it. This receipt was deployed with `0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7` and moved to `0x1Fa4f2320C463bfAFB3f698C504FA41F36BbC874` on 2026-12-10: `setDescriptor(address)` is public in transaction `0x5d50ca5195e750168f244781d02ac1c98d128fb615eaba03a7b5ce37d48af93c`, block 68619150, and the new descriptor was deployed two minutes earlier at block 68618552. Both contracts are in scope, since the old one is still deployed and a report about it is still a report about code this project ships.

## Out of scope

- **The renderer's source is not in this repository.** It is a separate contract, it is UNLICENSED and all
  rights reserved, and its source is published on the explorer for reading only. Reports about how the card
  renders are welcome, but nothing there can move a position: metadata is display.
- **Third-party code:** the BNKR staking contract, the ERC-6551 registry and account implementation, and the
  OpenZeppelin contracts. Report those upstream. If the receipt integrates with them in a way that loses funds,
  that integration is in scope.
  lavFACTORY is an independent project and is not affiliated with Bankr: the staking contract is not ours to
  change, patch or pause, and a report about it belongs to them.
- **Gas and display limits:** the renderer caps its outbound reads at 50 000 gas, so a hostile or expensive
  token can make the card render as art 0 or fall back to a default. That is intended, and it cannot affect a
  position.
- The website, the documentation, public RPC providers, and the explorer itself.

## What this contract can and cannot do

The receipt holds no user funds of its own. A deposit stakes the tokens from the receipt's own ERC-6551
account, and the position is keyed by that account, which is why selling the receipt moves the position and
nothing else. Outbound calls exist in exactly one place, all of them made by the account and only inside a
user-initiated flow:

| when | the account calls |
| --- | --- |
| `deposit` | `approve` on the token, then `stake` on the staking contract, then `setClaimOperator` |
| `claimFor` | `getRewardFor` |
| `close` | `withdraw`, then `getReward`, then `transfer` of the swept balance to the holder |

`claimFor` is permissionless by design: anyone may pay the gas, and the tokens still land in the account, never
with the caller.

The same three flows are written out with block numbers in
[docs/verification.md](docs/verification.md), including the one place a holder sees the split: a
claim lands on the account, and the transfer to the wallet is a separate call the holder makes.

## Owner powers, in full

The owner comes from OpenZeppelin `Ownable`, set to the deployer at construction. On the deployed contract that
is `0x5eA99D1d3CecA20AFeE46ca892Fbbd983cE47977`; confirm it with `owner()` on the explorer. What the owner can
do:

| power | effect |
| --- | --- |
| `setDescriptor(address)` | points the receipt's metadata at another renderer |
| `freezeDescriptor()` | makes the current renderer permanent, one way, with no unfreeze |
| `transferOwnership(address)` | hands ownership to another non-zero address |
| `renounceOwnership()` | reverts: OpenZeppelin v5 rejects the zero address, so ownership cannot be renounced |

That is the whole list. There are no other owner-only functions. `setDescriptor` is the one that has been used on the deployed receipt, on 2026-12-10, and `freezeDescriptor()` has not been called, so the current renderer can still be moved.

What the owner cannot do: mint a receipt without depositing, burn somebody's receipt, move or withdraw a
position, sweep a token bound account, change the staking contract or the registry, pause deposits, or upgrade
anything. The contract is not a proxy, has no implementation slot, and its source contains no `delegatecall`,
no `selfdestruct` and no inline assembly at all. After `freezeDescriptor()` the owner's powers over the
contract amount to ownership itself and nothing else.

## Known and intended behaviour

These are documented on purpose, so they are not reported as findings:

- `contractURI()` reverts. It forwards to `collectionURI(address)` on the renderer, which carries one function
  only, `tokenURI(address,uint256)`. Collection metadata is not wanted, so the collection page stays empty.
  The card of an individual receipt goes through `tokenURI(uint256)` and `cardOf`, never through that door.
- `receiptPalette(uint256)` answers 0 for every token, which is art 0, Gold. A second art would be a change in
  the collection, not in the renderer.
- A receipt cannot be transferred to the receipt itself: `transferFrom` and `safeTransferFrom` revert with
  `ReceiptCannotReturn`. This keeps a live position off an owner that answers `execute` for nobody.
- `close` reverts with `StillStaked` until the position's 48 hour cooldown has passed, and the exit is started
  by the holder talking to the account directly, not through the receipt.
- The ERC-1271 signature window is open only during a deposit and shut otherwise: `isValidSignature` answers
  `0xffffffff` outside it. The receipt is not a general purpose signer.
- Every figure on the card is read from the staking contract at the moment the card is asked for, so a
  marketplace shows a snapshot, and the ramp keeps running after it.

## Not an audit

The verification on BaseScan proves that the source in this repository is the source of the deployed bytecode,
byte for byte. That is a statement about identity, not about safety, and no third-party audit has been
published for these contracts. Treat the code as reviewed and verified, not as audited.

[docs/SECURITY-REVIEW.md](docs/SECURITY-REVIEW.md) is an internal engineering review by this team, with the block evidence behind each
claim. It is not a third-party audit either, and it does not change the sentence above.
