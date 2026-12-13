# Security review: LavStakeReceipt

**This is an internal engineering review by the lavFACTORY team, not an independent audit.** No
third-party audit of these contracts has been published, and nothing here changes that: see the
`Not an audit` section of `SECURITY.md`. What follows is what the source and the chain show, and
wherever a claim can be checked, the function, the block or the transaction is named.

## Scope

Reviewed: `src/LavStakeReceipt.sol`, 330 lines, pragma `0.8.24`, and the five interfaces in
`src/interfaces/`. The deployed instance on Base, chain id 8453, at
`0xdf6225086120de3Ae6a690Ec6d199bD22EF835A2`.

Not reviewed here: the renderer, the BNKR staking contract, the ERC-6551 registry and account
implementation, and the OpenZeppelin contracts. Those are third-party code and `SECURITY.md` sends
them upstream on purpose.

## Funds custody

The receipt holds no user funds. A deposit routes BNKR through the receipt's own ERC-6551 account
and stakes it from there, and the receipt contract itself never sits on a balance. The chain shows
it in one transaction: at block 67444985 the receipt contract sent 9,130.098848925335339806 BNKR to
the account `0x9ac393395c26785F1ee0b80004392a72f0E54D6F`, and the account sent the same figure to
the staking contract `0x88470240FF0663Faefa68B1D7621b472DdD9584A` [6]. The account itself was
created inside that same transaction, by the canonical ERC-6551 registry
`0x000000006551c19487814612e58FE06813775758` [5].

In the source, the amounts that move are measured with `balanceOf` before and after the transfer
rather than trusting the call, so a fee-on-transfer token or a token that returns false cannot make
the contract account for more than it received.

`close(uint256)` refuses to burn while anything is still owed: a non zero `stake` or `cooling`
reverts `StillStaked`, and the burn is only reached once `stake`, `cooling`, `withdrawable`,
`earned` and the account's own BNKR balance are all zero. The one burn on the deployed collection
came after that path ran to the end: `Item: #3` went to the zero address at block 69504961 [3][7].

## Access control

The contract is `Ownable`, and the owner's powers in full are four, which is what `SECURITY.md`
lists: `setDescriptor(address)`, `freezeDescriptor()`, `transferOwnership(address)` and
`renounceOwnership()`, the last of which reverts because OpenZeppelin v5 rejects the zero address,
so ownership cannot be renounced. On the deployed contract the owner is the deployer wallet
`0x5eA99D1d3CecA20AFeE46ca892Fbbd983cE47977`.

What the owner cannot do is the part that matters: no minting without a deposit, no burning somebody
else's receipt, no moving or withdrawing a position, no sweeping an account, no changing the staking
contract or the registry, no pausing and no upgrading.

The one owner power that has been exercised is `setDescriptor`: the receipt was moved to a new
renderer at block 68619150, two minutes after that renderer was deployed at block 68618552 [2].
`freezeDescriptor()` has not been called, so the descriptor can still be re-pointed, which is a
residual risk and is documented as one.

`close` is gated by `_requireReceiptOwner(tokenId)`, so only the holder can burn, and in the
observed history it was called by the holder's own wallet [2].

## Reentrancy and the ERC-6551 guard

The receipt's outbound calls happen in one place, from the account, inside a user initiated flow,
and the state that matters is written before those calls. Two guards are worth naming because they
close the obvious holes:

- the ERC-1271 window (`isValidSignature`) answers yes only while `_depositOpen` is set, which is
  inside a deposit, and answers `0xffffffff` the rest of the time, so the receipt is not a general
  purpose signer
- `_update` refuses to move a receipt to the receipt contract itself with `ReceiptCannotReturn`,
  except during `close`, where the contract takes the receipt for the length of its own sweep under
  `_closing`. Without that guard a live position could be parked on an owner that answers `execute`
  for nobody

## Metadata integrity

The card is drawn by the renderer behind the `IDescriptor` interface, and the renderer can be
re-pointed until `freezeDescriptor()` is called. The contract emits `MetadataUpdate` on the one
write that can change a card, the claim, so a marketplace can be told to re-read it; the ramp itself
runs every second and cannot be announced, which is why the card is described as a snapshot rather
than as live.

## What the chain shows

| fact | where it can be checked |
| --- | --- |
| four receipts minted, one burn, one transfer | ERC-721 mints at blocks 67304901, 67352246, 67444985 and 67710543; burn at 69504961 [7][3] |
| deposit routes BNKR through the account and into staking | block 67444985, both legs 9,130.098848925335339806 [6] |
| account created inside the deposit by the registry | internal call in transaction `0x77562b38...ff242` [5] |
| every position call goes to the account, not the receipt | `Execute` to `0x9ac393...4D6F` at blocks 68627186, 68627239, 68630277, 69504786 and 69504842, all 0 ETH [1][4] |
| a claim pays the account and not the caller | `Claim For` at block 68627448, 2.905286720939345121 to the account [6] |
| the sweep moves the whole account balance | block 69504842, 2.905286720939526143 to the wallet [6][8] |
| the remainder that blocks a burn | 0.000000000000181022 arriving at block 69504786 [6] |
| owner re-pointed the descriptor, did not freeze it | blocks 68618552 and 68619150 [2] |
| a receipt can change hands with the position intact | `Safe Transfer From` at block 69521280, `Item: #4` [3] |

## Out of scope

- the renderer's source, which is UNLICENSED and published for reading only
- the BNKR staking contract, the ERC-6551 registry and account implementation, and OpenZeppelin
- anything measurable only off chain: a marketplace's cache, a wallet's display, the website

## Known and intended behaviour

`SECURITY.md` lists what is documented on purpose and should not be filed as a finding: the
`contractURI()` revert, `receiptPalette` answering 0, `ReceiptCannotReturn`, `StillStaked` until the
cooldown passes, the closed ERC-1271 window, and the card being a snapshot. This review does not
repeat that list.

## Verdict

No critical, high or medium findings in the logic of the receipt itself. The attack surface is small
because custody is delegated: the tokens live in the account and in the staking contract, and the
receipt only mints, tracks and burns. The residual risks are the two that `SECURITY.md` already
states: the owner can re-point the descriptor until it is frozen, and the position depends on
third-party contracts that this project does not control.

What this review is not: it is not a substitute for a third-party audit, it does not report a
fuzzing or invariant campaign, and the checks it describes in the source are read from the code
rather than proven by a test in this repository.