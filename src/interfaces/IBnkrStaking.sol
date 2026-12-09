// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title IBnkrStaking
/// @notice BnkrStakingV3 on Base, 0x88470240FF0663Faefa68B1D7621b472DdD9584A
/// @dev Transcribed from the verified source, so no lavFACTORY authorship is claimed: this file is a
/// binding to someone else's contract, and every signature in it is theirs, not ours.
/// @dev Signatures and structs transcribed from the verified source. The two structs are the only
/// part a compiler cannot check for order, so they are the part to diff against the source by eye.
interface IBnkrStaking {
    /// @dev order checked against the verified source. readyAt and id have the same width, so a swap
    /// of those two would decode silently with the numbers crossed: read the order, do not infer it.
    struct UnstakeRequest {
        uint128 amount;
        uint64 readyAt;
        uint64 id;
    }

    /// @notice the raw record, keyed strictly by the address that called stake
    struct Position {
        uint128 stake;
        uint128 pointsBase;
        uint32 startDay;
        uint32 capDay;
        uint32 lastDay;
        uint128 rewards;
        uint256 aPaid;
        uint256 bPaid;
    }

    /// @notice the assembled view, which is what a card should read
    struct PositionView {
        uint256 stake;
        uint256 points;
        uint256 pointsScaled;
        uint256 weight;
        uint256 multiplierBps;
        uint256 shareBps;
        uint256 earned;
        uint256 startAt;
        uint256 capAt;
        bool capped;
        uint256 nextStepAt;
        uint256 stepPoints;
        uint256 cooling;
        uint256 withdrawable;
        UnstakeRequest[] queue;
    }

    function stake(uint256 amount) external;

    function getReward() external returns (uint256 paid);
    /// @dev pays the account itself and never the caller, so an operator can trigger a harvest but can
    /// never redirect it. This is why a protocol fee needs either a custom 6551 account or a fee on the
    /// sale, and why v1 of the receipt takes no fee at all.
    function getRewardFor(address account) external returns (uint256 paid);
    function setClaimOperator(address operator, bool allowed) external;
    function isClaimOperator(address account, address operator) external view returns (bool);

    /// @dev stage one of the exit. Burns the points proportionally, which is the whole reason the
    /// receipt exists: a holder who wants out sells the receipt instead of touching this.
    function requestUnstake(uint256 amount) external returns (uint64 id);
    /// @dev stage two, after the 48 hour cooldown
    function withdraw() external returns (uint256 amount);
    /// @dev cancels a request before withdrawal and returns the amount to the stake with its points
    function cancelUnstake(uint64 id) external;
    /// @dev takes what is ready, puts the remainder into cooldown, takes the rewards
    function exit() external;

    function positions(address account) external view returns (Position memory);
    function position(address account) external view returns (PositionView memory);
}
