// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// @title IERC20
/// @notice the five calls this project makes on a token, and nothing else
/// @dev A transcription of the standard, so it carries no lavFACTORY authorship: the signatures belong
/// to ERC-20, and the file exists only so the receipt and the renderer can be compiled without a
/// dependency for five selectors.

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
}
