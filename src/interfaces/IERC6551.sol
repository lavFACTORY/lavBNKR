// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title IERC6551Registry and IERC6551Account
/// @notice the canonical ERC-6551 registry, confirmed deployed and verified on Base
/// @dev A transcription of the standard interfaces, so no lavFACTORY authorship is claimed here: the
/// signatures belong to ERC-6551, and the file exists so the receipt can talk to the deployed registry.
/// @dev note the argument order: implementation, salt, chainId, tokenContract, tokenId. It is not the
/// order one expects, and it was wrong in the first draft of this file.
interface IERC6551Registry {
    function createAccount(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external returns (address);

    function account(
        address implementation,
        bytes32 salt,
        uint256 chainId,
        address tokenContract,
        uint256 tokenId
    ) external view returns (address);
}

/// @notice the account itself. execute is callable by whoever holds the token at that moment.
interface IERC6551Account {
    /// @dev what the account answers a caller that is not the current receipt holder, 0xea8e4eb5
    error NotAuthorized();

    function execute(address to, uint256 value, bytes calldata data, uint8 operation)
        external
        payable
        returns (bytes memory);

    function token() external view returns (uint256 chainId, address tokenContract, uint256 tokenId);
    function state() external view returns (uint256);
}
