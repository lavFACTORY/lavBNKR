// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title ILavStakeReceiptCard
/// @author lavFACTORY
/// @notice the card record, one flat shape with no dynamic members
/// @dev Declared once here for the repository build, and kept in step with the copy inlined in
/// LavStakeReceiptDescriptor, which is self contained on purpose so it verifies from one file the way
/// the canon renderer does. The two declarations must stay identical field for field: if they drift, the
/// card tests fail, because the renderer would decode a layout the receipt never wrote.
/// @dev The PositionView the record is built from does carry a `queue` array, and the README records that
/// a wrong queue layout reverts the whole view call. This record keeps that array out of the card path.
/// The open item itself stays open: the field order of IBnkrStaking.PositionView must still be diffed
/// against the verified source by eye, because no compiler can check that.
interface ILavStakeReceiptCard {
    struct Card {
        uint256 tokenId;
        address account;
        address token;
        uint256 stake;
        uint256 points;
        uint256 multiplierBps;
        uint256 shareBps;
        uint256 earned;
        uint256 startAt;
        uint256 capAt;
        bool capped;
        uint256 cooling;
        uint256 withdrawable;
    }

    /// @notice everything a card draws, in one static call
    function cardOf(uint256 tokenId) external view returns (Card memory);
}
