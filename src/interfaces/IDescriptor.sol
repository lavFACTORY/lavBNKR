// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title IDescriptor
/// @author lavFACTORY
/// @notice the renderer a lavNFT collection points tokenURI at
/// @dev One function, `tokenURI(address,uint256)`, selector 0xe9dc6375. That is the shape the
/// canonical lavNFT renderer already answers, and the collection is passed in rather than taken from
/// the caller, so one renderer can serve a vault and a receipt without a second rule.
interface IDescriptor {
    /// @notice the card of one receipt
    function tokenURI(address collection, uint256 tokenId) external view returns (string memory);

    /// @notice the card of the collection itself, which is what a marketplace reads for the collection page
    function collectionURI(address collection) external view returns (string memory);
}
