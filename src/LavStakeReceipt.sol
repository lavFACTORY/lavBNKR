// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "./interfaces/IERC20.sol";
import {IBnkrStaking} from "./interfaces/IBnkrStaking.sol";
import {IERC6551Registry, IERC6551Account} from "./interfaces/IERC6551.sol";
import {IDescriptor} from "./interfaces/IDescriptor.sol";
import {ILavStakeReceiptCard} from "./interfaces/ILavStakeReceiptCard.sol";

/// @title LavStakeReceipt
/// @author lavFACTORY (https://lavfactory.xyz)
/// @notice Mints one ERC-721 per staked position. The staked tokens live in that receipt's ERC-6551
/// account, so selling the receipt moves control of the position without touching the staking contract.
/// @dev Holds nobody's position and takes no fee. After the deposit the position belongs to the receipt
/// holder, and the account answers `execute` only to the current receipt holder. So the exit is started
/// by the holder from their own wallet, directly on the account:
///   1. account.execute(staking, 0, requestUnstake(amount), 0)
///   2. after the 48 hour cooldown, either account.executeBatch(getReward, withdraw, transfer) and then
///      receipt.close(tokenId), or receipt.close(tokenId) alone, which does the same sweep itself
/// This contract never starts an exit, never cancels one, and calls the account only inside deposit
/// and inside close.
/// @dev The card is not drawn here. `tokenURI` forwards to a renderer, exactly as the vault does, so a
/// card can be corrected without touching the deposit path and one renderer serves every deployment.
contract LavStakeReceipt is ERC721, Ownable, ILavStakeReceiptCard {
    /// @dev the canonical registry, confirmed live on Base
    address public constant REGISTRY = 0x000000006551c19487814612e58FE06813775758;
    bytes32 public constant SALT = bytes32(0);

    /// @dev ERC-4906. A card that is a read of live state goes stale silently, so the writes that
    /// change it in a way a marketplace can hear about say so.
    bytes4 private constant ERC4906_INTERFACE_ID = 0x49064906;

    /// @dev ERC-1271 answers
    bytes4 private constant ERC1271_MAGIC = 0x1626ba7e;
    bytes4 private constant ERC1271_INVALID = 0xffffffff;

    IERC20 public immutable bnkr;
    IBnkrStaking public immutable staking;
    /// @dev the 6551 account LOGIC, not the ERC-1967 proxy in front of it. Passing the proxy makes the
    /// inner hop read an empty implementation slot in the clone's storage and delegate into address(0),
    /// which the fork trace showed. On Base the logic is 0x41C8f39463A868d3A88af00cd0fe7102F30E44eC.
    /// One shot decision: the implementation is part of every account address, so changing it later
    /// gives new receipts new accounts and leaves every existing receipt on the old one.
    address public immutable accountImplementation;

    /// @dev the renderer behind `tokenURI`. Set per collection, not baked in, so v2 can move the card,
    /// and answering the canonical `tokenURI(address,uint256)` so the same renderer can serve a vault.
    address public descriptor;
    /// @dev one way lock, the same word the vault uses for its own metadata
    bool public descriptorFrozen;

    uint256 public lastTokenId;
    mapping(uint256 => address) public accountOf;

    /// @dev true only between the first and the last account call inside deposit
    bool private _depositOpen;
    /// @dev true only while close holds the receipt for its own sweep
    bool private _closing;

    event Deposited(uint256 indexed tokenId, address indexed account, address indexed depositor, uint256 amount);
    event HarvestTriggered(uint256 indexed tokenId, address indexed account, address indexed caller, uint256 paid);
    event Closed(uint256 indexed tokenId, address indexed account, uint256 amount);
    event DescriptorChanged(address indexed descriptor);
    event DescriptorFrozen(address indexed descriptor);
    /// @dev ERC-4906, declared here rather than imported so the interface id above and the events below
    /// are one readable unit
    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);

    error ZeroAmount();
    error ZeroAddress();
    error NotReceiptOwner();
    error StillStaked();
    error IsFrozen();
    error NotEmpty();
    error ReceiptCannotReturn();
    error EffectMissing(string step);

    constructor(address bnkr_, address staking_, address accountImplementation_, address descriptor_)
        ERC721("lavBNKR Receipt", "lavBNKR")
        Ownable(msg.sender)
    {
        if (
            bnkr_ == address(0) || staking_ == address(0) || accountImplementation_ == address(0)
                || descriptor_ == address(0)
        ) revert ZeroAddress();
        bnkr = IERC20(bnkr_);
        staking = IBnkrStaking(staking_);
        accountImplementation = accountImplementation_;
        descriptor = descriptor_;
    }

    // ------------------------------------------------------------------ deposit

    /// @notice Deposit in one transaction. Approve this contract for `amount` first.
    /// @dev The receipt is minted to this contract, staked, and only then handed to the depositor,
    /// because `execute` on the account is callable only by whoever holds the receipt at that moment.
    /// The staking contract sees the account address throughout, and that address is derived from this
    /// receipt, so it never changes: the ramp is never interrupted and the points never burn.
    /// @dev Every account call is followed by a check of its effect. `execute` hands back raw bytes and
    /// this contract does not decode them, so an account that silently did nothing would otherwise
    /// surface three frames later as an ABI decoding error in somebody else's code.
    function deposit(uint256 amount) external returns (uint256 tokenId, address account) {
        if (amount == 0) revert ZeroAmount();

        tokenId = ++lastTokenId;
        _mint(address(this), tokenId);

        // measured, not trusted: catches a token that answers false and a token that keeps a fee
        uint256 before = bnkr.balanceOf(address(this));
        bnkr.transferFrom(msg.sender, address(this), amount);
        if (bnkr.balanceOf(address(this)) - before != amount) revert EffectMissing("transferFrom");

        account = IERC6551Registry(REGISTRY).createAccount(
            accountImplementation, SALT, block.chainid, address(this), tokenId
        );
        accountOf[tokenId] = account;

        bnkr.transfer(account, amount);
        if (bnkr.balanceOf(account) < amount) revert EffectMissing("transfer");

        _depositOpen = true;

        _execute(account, address(bnkr), abi.encodeCall(IERC20.approve, (address(staking), amount)));
        if (bnkr.allowance(account, address(staking)) < amount) revert EffectMissing("approve");

        _execute(account, address(staking), abi.encodeCall(IBnkrStaking.stake, (amount)));
        // a fresh account had no stake, so anything other than `amount` means the call did not happen
        if (staking.positions(account).stake != amount) revert EffectMissing("stake");

        // appoint ourselves as the claim operator while we still control the account, so that from here
        // on anybody can trigger a harvest and the rewards still land inside the account
        _execute(account, address(staking), abi.encodeCall(IBnkrStaking.setClaimOperator, (address(this), true)));
        if (!staking.isClaimOperator(account, address(this))) revert EffectMissing("setClaimOperator");

        _depositOpen = false;

        // a plain transfer, not a safe one: a smart account or a multisig may be the depositor and it
        // should not have to implement a receiver hook to accept a receipt
        _transfer(address(this), msg.sender, tokenId);

        emit Deposited(tokenId, account, msg.sender, amount);
    }

    // ------------------------------------------------------------------ harvest

    /// @notice Trigger a harvest. Permissionless on purpose: the caller pays the gas, the tokens go to
    /// the account, so the result is identical whoever presses it. Rewards wait in the staking contract
    /// until somebody does, and the holder never has to.
    /// @dev This is the one write the card can be told about. The ramp itself runs every second and
    /// nobody can announce that, so the boost a marketplace shows is a snapshot from its last fetch.
    function claimFor(uint256 tokenId) external returns (uint256 paid) {
        address account = accountOf[tokenId];
        // never minted, or already closed: there is no position to harvest, and address(0) is not one
        if (account == address(0)) revert ZeroAddress();
        paid = staking.getRewardFor(account);
        emit MetadataUpdate(tokenId);
        emit HarvestTriggered(tokenId, account, msg.sender, paid);
    }

    // ------------------------------------------------------------------ close

    /// @notice Finish an exit the holder has already started from their wallet. Withdraws whatever the
    /// cooldown has released, harvests what is left of the stream, sends every BNKR in the account to
    /// the holder, and burns the receipt.
    /// @dev Unclaimed stream dust can leave the account only through `execute`, and `execute` answers
    /// only to the receipt holder. So close takes the receipt for the length of this one call, sweeps as
    /// the holder of record, and burns it before returning. Nothing outside this call can act in that
    /// window: the account obeys only this contract, `_update` refuses any other way back here, and the
    /// ERC-1271 window stays shut.
    /// @dev Starting the exit costs points and is the holder's decision, so close never makes it: with
    /// anything still staked or cooling it reverts and the holder keeps the receipt.
    /// @dev The burn still happens only when the staking view proves stake, cooling, withdrawable and
    /// unclaimed are all zero and the account holds no BNKR. Burning while anything is owed would leave
    /// tokens in an account no receipt can reach, which is the one unrecoverable outcome in this
    /// contract, so every other case reverts. Tokens other than BNKR sent to the account are not swept;
    /// the holder moves them out with `execute` before closing.
    /// @dev The token is gone at the end of this call, so `tokenURI` on it reverts from then on.
    function close(uint256 tokenId) external {
        address holder = _requireReceiptOwner(tokenId);
        address account = accountOf[tokenId];

        IBnkrStaking.PositionView memory v = staking.position(account);
        if (v.stake != 0 || v.cooling != 0) revert StillStaked();

        uint256 swept;
        if (v.withdrawable != 0 || v.earned != 0 || bnkr.balanceOf(account) != 0) {
            _closing = true;
            _update(address(this), tokenId, address(0));

            if (v.withdrawable != 0) {
                _execute(account, address(staking), abi.encodeCall(IBnkrStaking.withdraw, ()));
            }
            // always, not only when the view said so: the withdraw above may settle the stream again
            _execute(account, address(staking), abi.encodeCall(IBnkrStaking.getReward, ()));

            swept = bnkr.balanceOf(account);
            if (swept != 0) {
                _execute(account, address(bnkr), abi.encodeCall(IERC20.transfer, (holder, swept)));
            }

            _closing = false;
        }

        v = staking.position(account);
        if (v.stake != 0 || v.cooling != 0 || v.withdrawable != 0 || v.earned != 0) revert StillStaked();
        // asked again rather than assumed: a token that answers false instead of reverting would
        // otherwise let the receipt die with the position still inside it
        if (bnkr.balanceOf(account) != 0) revert NotEmpty();

        delete accountOf[tokenId];
        _burn(tokenId);

        emit Closed(tokenId, account, swept);
    }

    // ------------------------------------------------------------------ guards

    /// @notice ERC-1271. Yes only inside the deposit window, no everywhere else.
    /// @dev On the canonical account the owner check short circuits before any signature is asked for,
    /// so this window is a closed door rather than the thing that makes deposit work. It stays narrow
    /// because an unconditional yes would authorise anybody on any account this contract happens to own.
    function isValidSignature(bytes32, bytes calldata) external view returns (bytes4) {
        return _depositOpen ? ERC1271_MAGIC : ERC1271_INVALID;
    }

    /// @dev Every path a receipt can move through ends here: transfer, safe transfer, internal moves.
    /// A receipt may arrive at this contract only by being minted, or by close taking it for its own
    /// sweep. Anything else would park a live position on an owner that never calls `execute` for
    /// anybody, so it reverts.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        if (to == address(this) && _ownerOf(tokenId) != address(0) && !_closing) revert ReceiptCannotReturn();
        return super._update(to, tokenId, auth);
    }

    // ------------------------------------------------------------------ card

    /// @notice The card. Forwarded to the renderer, exactly as the vault forwards it, so the picture can
    /// be corrected without a redeploy of anything that touches a deposit.
    /// @dev The collection is passed explicitly, which is the canonical renderer ABI (0xe9dc6375) and
    /// also the reason the renderer never has to guess who called it.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return IDescriptor(descriptor).tokenURI(address(this), tokenId);
    }

    /// @notice The collection card, which is what a marketplace reads for the collection page.
    function contractURI() external view returns (string memory) {
        return IDescriptor(descriptor).collectionURI(address(this));
    }

    /// @notice Point the collection at another renderer. Owner only, and lockable in one direction.
    /// @dev Emits the same all ids signal the vault's own `setDescriptor` emits, so the site's reader
    /// needs no second rule.
    function setDescriptor(address next) external onlyOwner {
        if (descriptorFrozen) revert IsFrozen();
        if (next == address(0)) revert ZeroAddress();
        descriptor = next;
        emit MetadataUpdate(0);
        emit DescriptorChanged(next);
    }

    /// @notice One way. After this the card can never move again.
    function freezeDescriptor() external onlyOwner {
        if (descriptorFrozen) revert IsFrozen();
        descriptorFrozen = true;
        emit DescriptorFrozen(descriptor);
    }

    /// @notice everything a card needs, taken from the assembled view rather than reassembled by hand
    function positionView(uint256 tokenId) external view returns (IBnkrStaking.PositionView memory) {
        return _positionView(accountOf[tokenId]);
    }

    /// @notice the card record, flat and fixed size, so the renderer never decodes a dynamic array
    function cardOf(uint256 tokenId) external view returns (ILavStakeReceiptCard.Card memory c) {
        IBnkrStaking.PositionView memory v = _positionView(accountOf[tokenId]);
        c = ILavStakeReceiptCard.Card({
            tokenId: tokenId,
            account: accountOf[tokenId],
            token: address(bnkr),
            stake: v.stake,
            points: v.points,
            multiplierBps: v.multiplierBps,
            shareBps: v.shareBps,
            earned: v.earned,
            startAt: v.startAt,
            capAt: v.capAt,
            capped: v.capped,
            cooling: v.cooling,
            withdrawable: v.withdrawable
        });
    }

    /// @notice the art number the renderer should draw. Gold is 0, the default, for every token.
    function receiptPalette(uint256) external pure returns (uint256) {
        return 0;
    }

    /// @notice the account for a receipt that does not exist yet, without deploying it
    function accountFor(uint256 tokenId) external view returns (address) {
        address recorded = accountOf[tokenId];
        if (recorded != address(0)) return recorded;
        return IERC6551Registry(REGISTRY).account(
            accountImplementation, SALT, block.chainid, address(this), tokenId
        );
    }

    function supportsInterface(bytes4 interfaceId) public view override returns (bool) {
        return interfaceId == ERC4906_INTERFACE_ID || super.supportsInterface(interfaceId);
    }

    // ------------------------------------------------------------------ internals

    function _positionView(address account) private view returns (IBnkrStaking.PositionView memory) {
        return staking.position(account);
    }

    function _requireReceiptOwner(uint256 tokenId) private view returns (address holder) {
        holder = _ownerOf(tokenId);
        if (holder != msg.sender) revert NotReceiptOwner();
    }

    function _execute(address account, address to, bytes memory data) private {
        IERC6551Account(account).execute(to, 0, data, 0);
    }
}
