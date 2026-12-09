// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {LavStakeReceipt} from "../src/LavStakeReceipt.sol";
import {IDescriptor} from "../src/interfaces/IDescriptor.sol";
import {IBnkrStaking} from "../src/interfaces/IBnkrStaking.sol";
import {ILavStakeReceiptCard} from "../src/interfaces/ILavStakeReceiptCard.sol";
import {IERC20} from "../src/interfaces/IERC20.sol";
import {IERC6551Account} from "../src/interfaces/IERC6551.sol";

/// @notice The cases that decide whether this design works, run against a Base fork.
/// @dev The exit is the holder's: the account answers `execute` only to the current receipt holder, so
/// requestUnstake is sent by the holder straight to the account, and the receipt only closes.
/// @dev Everything here is a fork test on purpose. The whole design rests on two facts that only a real
/// chain can confirm: that the staking contract counts the position by msg.sender, and that a 6551
/// account can be that msg.sender. A mock would confirm neither.
contract LavStakeReceiptTest is Test {
    address constant BNKR = 0x22aF33FE49fD1Fa80c7149773dDe5890D3c76F3b;
    address constant STAKING = 0x88470240FF0663Faefa68B1D7621b472DdD9584A;
    /// @dev the renderer that is deployed on Base, used as is: the test does not build one, so nothing here
    ///      needs the renderer source, which is a separate contract under its own licence
    address constant DEPLOYED_RENDERER = 0xa24E96fe0Dfa1271Ef5C0b1D3c967b909760e9a7;

    IERC20 bnkr = IERC20(BNKR);
    IBnkrStaking staking = IBnkrStaking(STAKING);
    LavStakeReceipt receipt;
    IDescriptor descriptor;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address stranger = address(0xCAFE);
    uint256 constant AMOUNT = 1_000_000e18;
    uint256 constant COOLDOWN = 172800;   // the protocol's 48 hours, read from its own constant

    function setUp() public {
        // Base is an OP stack chain: on a recent block forge can answer
        // "Missing operator fee scalar for isthmus L1 Block". Pin FORK_BLOCK, or update foundry.
        uint256 forkBlock = vm.envOr("FORK_BLOCK", uint256(0));
        if (forkBlock == 0) {
            vm.createSelectFork(vm.envString("BASE_RPC_URL"));
        } else {
            vm.createSelectFork(vm.envString("BASE_RPC_URL"), forkBlock);
        }
        // the 6551 account LOGIC, not the ERC-1967 proxy in front of it: through the proxy the inner hop
        // reads an empty slot in the clone's storage and delegates into address(0). A hand written
        // implementation must not be substituted either, the account reads its context from the clone.
        descriptor = IDescriptor(DEPLOYED_RENDERER);
        receipt = new LavStakeReceipt(
            BNKR, STAKING, vm.envOr("ERC6551_IMPLEMENTATION", address(0x41C8f39463A868d3A88af00cd0fe7102F30E44eC)), address(descriptor)
        );
        deal(BNKR, alice, AMOUNT * 10);
    }

    function _deposit(address who, uint256 amount) private returns (uint256 tokenId, address account) {
        vm.startPrank(who);
        bnkr.approve(address(receipt), amount);
        (tokenId, account) = receipt.deposit(amount);
        vm.stopPrank();
    }

    /// @dev the holder speaks to the account directly, which is the only way an account obeys anybody
    function _holderExec(address holder, address account, address to, bytes memory data) private {
        vm.prank(holder);
        IERC6551Account(account).execute(to, 0, data, 0);
    }

    function _startExit(address holder, address account, uint256 amount) private {
        _holderExec(holder, account, STAKING, abi.encodeCall(IBnkrStaking.requestUnstake, (amount)));
    }

    /// 1. the deposit stakes from the account, and the position is keyed by that account
    function testDepositStakesFromItsOwnAccount() public {
        uint256 stakingBefore = bnkr.balanceOf(address(staking));
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);

        assertEq(receipt.ownerOf(tokenId), alice, "receipt belongs to the depositor");
        assertEq(receipt.accountOf(tokenId), account, "account recorded");
        assertEq(receipt.accountFor(tokenId), account, "recorded address and derived address agree");
        assertEq(bnkr.balanceOf(account), 0, "nothing left loose in the account");
        assertEq(bnkr.balanceOf(address(staking)) - stakingBefore, AMOUNT, "the stake landed in the protocol");

        IBnkrStaking.PositionView memory v = receipt.positionView(tokenId);
        assertEq(v.stake, AMOUNT, "the stake is exactly the deposit");
        assertApproxEqAbs(v.multiplierBps, 10000, 100, "a fresh position is at 1.0x");
        assertGt(v.startAt, 0, "started");
    }

    /// 2. the ramp runs on its own and caps at 2.0x
    function testRampRunsAndCaps() public {
        (uint256 tokenId,) = _deposit(alice, AMOUNT);

        vm.warp(block.timestamp + 180 days);
        uint256 mid = receipt.positionView(tokenId).multiplierBps;
        assertApproxEqAbs(mid, 14930, 800, "half a year of ramp is about 1.49x");

        vm.warp(block.timestamp + 200 days);
        IBnkrStaking.PositionView memory v = receipt.positionView(tokenId);
        assertEq(v.multiplierBps, 20000, "capped at 2.0x");
        assertTrue(v.capped, "and it says so");
    }

    /// 3. a sale moves control of the position and touches the protocol not at all
    function testSaleMovesControlAndNotThePosition() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 90 days);
        uint256 stakedBefore = receipt.positionView(tokenId).stake;
        uint256 multBefore = receipt.positionView(tokenId).multiplierBps;

        vm.prank(alice);
        receipt.transferFrom(alice, bob, tokenId);

        assertEq(receipt.ownerOf(tokenId), bob, "the buyer holds the receipt");
        assertEq(receipt.accountOf(tokenId), account, "the staker address never changed");
        assertEq(receipt.positionView(tokenId).stake, stakedBefore, "the stake is untouched");
        assertEq(receipt.positionView(tokenId).multiplierBps, multBefore, "and so is the ramp");
    }

    /// 4. the harvest is permissionless and the tokens land in the account, never with the caller
    function testHarvestIsPermissionlessAndLandsInTheAccount() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 7 days);
        uint256 before = bnkr.balanceOf(account);

        vm.prank(stranger);
        uint256 paid = receipt.claimFor(tokenId);

        assertGt(paid, 0, "there was something to pay");
        assertEq(bnkr.balanceOf(account), before + paid, "the whole payment went to the account");
        assertEq(bnkr.balanceOf(stranger), 0, "and nothing to the stranger who paid the gas");
        assertLe(receipt.positionView(tokenId).earned, 1, "nothing left unclaimed");
    }

    /// 5. what an unwrap actually costs. The burn is proportional, so the multiplier of the remaining
    /// stake survives and what disappears is the absolute points: the ramp credit that took six months
    /// to build is simply gone, and a re-entry starts from zero. That is the cost the receipt lets a
    /// holder avoid, by handing the intact ramp to a buyer who pays for it.
    function testUnwrapCostsThePointsAndTheMultiplierSurvives() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 180 days);

        IBnkrStaking.PositionView memory before = receipt.positionView(tokenId);
        assertGt(before.points, 0, "half a year of ramp is worth something");

        _startExit(alice, account, AMOUNT / 2);

        IBnkrStaking.PositionView memory afterHalf = receipt.positionView(tokenId);
        assertApproxEqAbs(afterHalf.points, before.points / 2, before.points / 50,
            "half the points burned with half the stake");
        assertApproxEqAbs(afterHalf.multiplierBps, before.multiplierBps, before.multiplierBps / 50,
            "and the multiplier of what is left is preserved");
        assertGt(afterHalf.cooling, 0, "with the other half cooling");

        // a full exit takes the whole ramp with it
        _startExit(alice, account, AMOUNT / 2);
        assertEq(receipt.positionView(tokenId).stake, 0, "nothing left staked");
    }

    /// 6. the holder starts the exit from the wallet, and close alone finishes it: withdraw, harvest,
    /// sweep to the holder, burn
    function testCooldownThenClose() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        _startExit(alice, account, AMOUNT);

        vm.expectRevert(LavStakeReceipt.StillStaked.selector);
        vm.prank(alice);
        receipt.close(tokenId);

        vm.warp(block.timestamp + COOLDOWN + 1);
        uint256 before = bnkr.balanceOf(alice);

        vm.prank(alice);
        receipt.close(tokenId);

        emit log_named_uint("case 6: the holder received", bnkr.balanceOf(alice) - before);
        assertGe(bnkr.balanceOf(alice) - before, AMOUNT, "the body came home, and the stream with it");
        assertEq(bnkr.balanceOf(account), 0, "and the account was swept clean");
        IBnkrStaking.PositionView memory v = staking.position(account);
        assertEq(v.stake + v.cooling + v.withdrawable + v.earned, 0, "nothing is owed to the account");
        vm.expectRevert();
        receipt.ownerOf(tokenId);
    }

    /// 7. only the holder may move the position: a stranger is refused by the account itself and by
    /// close, and the buyer of the receipt may do what the seller could
    function testOnlyTheHolderMayStartAnExit() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);

        vm.expectRevert();
        _startExit(stranger, account, AMOUNT);

        vm.expectRevert(LavStakeReceipt.NotReceiptOwner.selector);
        vm.prank(stranger);
        receipt.close(tokenId);

        vm.prank(alice);
        receipt.transferFrom(alice, bob, tokenId);

        vm.expectRevert();
        _startExit(alice, account, AMOUNT);

        _startExit(bob, account, AMOUNT);
        assertEq(receipt.positionView(tokenId).cooling, AMOUNT, "the buyer started the exit");
    }

    /// 8. the card answers on the canon canvas, and the art is inside the metadata a marketplace reads
    function testCardIsARenderableDataUri() public {
        (uint256 tokenId,) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 180 days);

        string memory uri = receipt.tokenURI(tokenId);
        assertGt(bytes(uri).length, 1000, "a card, not an empty string");
        assertEq(_prefix(uri, 29), "data:application/json;base64,", "the json wrapper");

        string memory json = string(_b64decode(_tail(uri, 29)));
        assertTrue(_contains(json, '"attributes":['), "traits are published");
        assertTrue(_contains(json, '"trait_type":"Theme","value":"Gold"'), "the theme trait");
        assertTrue(_contains(json, '"trait_type":"Points Boost"'), "the boost trait");
        assertFalse(_contains(json, '},]'), "no trailing comma, that is not json");

        string memory art = string(_b64decode(_image(json)));
        assertTrue(_contains(art, 'viewBox="0 0 680 590"'), "the canon canvas");
        assertTrue(_contains(art, 'viewBox="314 -6 780 780"'), "the canon mark frame");
        assertTrue(_contains(art, "POINTS BOOST"), "the boost block");
        assertTrue(_contains(art, "STAKED PRINCIPAL"), "the principal block");
        assertTrue(_contains(art, unicode"BASE · 8453"), "the chain line follows the deployment");
        assertFalse(_contains(art, "0.00x"), "never a zero boost on a live position");
        assertFalse(_contains(art, "<0.000001"), "an escaped comparison never reaches a text node raw");
    }

    /// 9. the card reads the same numbers the view answers, so a marketplace cannot contradict the console
    function testCardAgreesWithThePositionView() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 45 days);

        ILavStakeReceiptCard.Card memory c = receipt.cardOf(tokenId);
        IBnkrStaking.PositionView memory v = receipt.positionView(tokenId);

        assertEq(c.tokenId, tokenId, "id");
        assertEq(c.account, account, "the 6551 account, as the card shows it");
        assertEq(c.token, BNKR, "the staking token the renderer reads symbol and decimals from");
        assertEq(c.stake, v.stake, "stake");
        assertEq(c.points, v.points, "points");
        assertEq(c.multiplierBps, v.multiplierBps, "the boost");
        assertEq(c.shareBps, v.shareBps, "share of the stream");
        assertEq(c.earned, v.earned, "the stream earned");
        assertEq(c.capped, v.capped, "the ramp flag");
    }

    /// 10. a closed receipt has no position, so it has no card, and it says so instead of drawing zeroes
    function testClosedReceiptHasNoCard() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        _startExit(alice, account, AMOUNT);
        vm.warp(block.timestamp + COOLDOWN + 1);
        vm.prank(alice);
        receipt.close(tokenId);

        vm.expectRevert();
        receipt.tokenURI(tokenId);
    }

    /// 11. a claim is announced to a marketplace, which is the fix the deployed vault cannot make
    function testClaimAnnouncesTheCard() public {
        (uint256 tokenId,) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 7 days);

        vm.expectEmit(true, false, false, false, address(receipt));
        emit LavStakeReceipt.MetadataUpdate(tokenId);
        receipt.claimFor(tokenId);
    }

    /// 12. the renderer can move once and then never again, and the collection answers ERC-4906
    function testDescriptorIsOwnerOnlyAndFrozenOnce() public {
        assertTrue(receipt.supportsInterface(0x49064906), "ERC-4906");

        vm.prank(stranger);
        vm.expectRevert();
        receipt.setDescriptor(address(0xDEAD));

        receipt.setDescriptor(address(0xBEEF));
        assertEq(receipt.descriptor(), address(0xBEEF), "the card was moved");

        receipt.freezeDescriptor();
        vm.expectRevert(LavStakeReceipt.IsFrozen.selector);
        receipt.setDescriptor(address(descriptor));
    }

    /// @dev the art number the renderer asks for, answered for every token
    function testReceiptPaletteIsGoldForEveryToken() public {
        assertEq(receipt.receiptPalette(0), 0, "art 0, Gold");
        assertEq(receipt.receiptPalette(1), 0, "and for a real receipt too");
    }

    /// @dev the descriptor answers one function, and this is its ABI, checked against the selector the
    /// canon renderer publishes
    function testDescriptorAbiIsTheCanonicalOne() public {
        assertEq(
            IDescriptor.tokenURI.selector,
            bytes4(0xe9dc6375),
            "tokenURI(address,uint256) is what the canon renderer answers"
        );
    }

    /// 13. the collection door is shut on purpose: the renderer carries one function, tokenURI, so the
    /// receipt forwards into a call that does not exist on it and the call reverts. Nothing reads that door:
    /// the card of an individual receipt is tokenURI(uint256), which goes through cardOf and never through it.
    function testCollectionDoorIsShutOnTheLiveRenderer() public {
        vm.expectRevert();
        receipt.contractURI();
    }

    /// 14. a holder who withdrew the body but left the stream unclaimed can still close: the dust is
    /// harvested and swept inside close, so it never blocks the burn
    function testStreamDustDoesNotBlockTheBurn() public {
        (uint256 tokenId, address account) = _deposit(alice, AMOUNT);
        vm.warp(block.timestamp + 7 days);
        _startExit(alice, account, AMOUNT);
        vm.warp(block.timestamp + COOLDOWN + 1);

        _holderExec(alice, account, STAKING, abi.encodeCall(IBnkrStaking.withdraw, ()));
        _holderExec(alice, account, BNKR, abi.encodeCall(IERC20.transfer, (alice, bnkr.balanceOf(account))));
        uint256 dust = staking.position(account).earned;
        emit log_named_uint("case 14: earned left before close", dust);

        uint256 before = bnkr.balanceOf(alice);
        vm.prank(alice);
        receipt.close(tokenId);

        assertEq(bnkr.balanceOf(alice) - before, dust, "the dust went to the holder");
        assertEq(bnkr.balanceOf(account), 0, "the account is empty");
        assertEq(staking.position(account).earned, 0, "and owed nothing");
    }

    /// 15. a receipt cannot be sent back to the minter by any path, so a live position can never sit on
    /// an owner that answers execute for nobody
    function testReceiptCannotReturn() public {
        (uint256 tokenId,) = _deposit(alice, AMOUNT);

        vm.expectRevert(LavStakeReceipt.ReceiptCannotReturn.selector);
        vm.prank(alice);
        receipt.transferFrom(alice, address(receipt), tokenId);

        vm.expectRevert(LavStakeReceipt.ReceiptCannotReturn.selector);
        vm.prank(alice);
        receipt.safeTransferFrom(alice, address(receipt), tokenId);

        assertEq(receipt.ownerOf(tokenId), alice, "the receipt stayed with the holder");
    }

    /// 16. outside the deposit the minter is nobody's signer
    function testSignerWindowIsShutOutsideDeposit() public {
        _deposit(alice, AMOUNT);
        assertEq(receipt.isValidSignature(bytes32(0), ""), bytes4(0xffffffff), "the 1271 window is shut");
    }

    /// @dev OpenZeppelin v5 ships Base64.encode only, so the test decodes for itself: standard alphabet,
    ///      padding ignored, which is enough to read the json and the svg a renderer returns.
    function _b64decode(string memory s) private pure returns (bytes memory) {
        bytes memory src = bytes(s);
        bytes memory table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        bytes memory out = new bytes((src.length / 4) * 3);
        uint256 n;
        for (uint256 i = 0; i + 4 <= src.length; i += 4) {
            uint256 v;
            for (uint256 k = 0; k < 4; k++) {
                v <<= 6;
                if (src[i + k] != 0x3d) v |= _b64idx(table, src[i + k]);
            }
            out[n++] = bytes1(uint8(v >> 16));
            if (src[i + 2] != 0x3d) out[n++] = bytes1(uint8(v >> 8));
            if (src[i + 3] != 0x3d) out[n++] = bytes1(uint8(v));
        }
        bytes memory trimmed = new bytes(n);
        for (uint256 i = 0; i < n; i++) trimmed[i] = out[i];
        return trimmed;
    }

    function _b64idx(bytes memory table, bytes1 c) private pure returns (uint256) {
        for (uint256 i = 0; i < 64; i++) {
            if (table[i] == c) return i;
        }
        return 0;
    }

    function _prefix(string memory s, uint256 n) private pure returns (string memory) {
        bytes memory b = bytes(s);
        bytes memory out = new bytes(n);
        for (uint256 i = 0; i < n; i++) out[i] = b[i];
        return string(out);
    }

    /// @dev the base64 payload of the embedded svg, taken between the prefix and the closing quote
    function _image(string memory json) private pure returns (bytes memory) {
        bytes memory j = bytes(json);
        bytes memory pre = bytes("data:image/svg+xml;base64,");
        uint256 start = type(uint256).max;
        for (uint256 i = 0; i + pre.length <= j.length; i++) {
            bool ok = true;
            for (uint256 k = 0; k < pre.length; k++) {
                if (j[i + k] != pre[k]) { ok = false; break; }
            }
            if (ok) { start = i + pre.length; break; }
        }
        require(start != type(uint256).max, "no embedded image");
        uint256 stop = start;
        while (stop < j.length && j[stop] != 0x22) stop++;
        bytes memory out = new bytes(stop - start);
        for (uint256 i = start; i < stop; i++) out[i - start] = j[i];
        return out;
    }

    function _contains(string memory hay, string memory needle) private pure returns (bool) {
        bytes memory h = bytes(hay);
        bytes memory n = bytes(needle);
        if (n.length == 0 || n.length > h.length) return false;
        for (uint256 i = 0; i <= h.length - n.length; i++) {
            bool ok = true;
            for (uint256 j = 0; j < n.length; j++) {
                if (h[i + j] != n[j]) { ok = false; break; }
            }
            if (ok) return true;
        }
        return false;
    }

    function _tail(string memory s, uint256 start) private pure returns (bytes memory) {
        bytes memory b = bytes(s);
        bytes memory out = new bytes(b.length - start);
        for (uint256 i = start; i < b.length; i++) out[i - start] = b[i];
        return out;
    }
}
