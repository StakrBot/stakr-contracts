// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MintableTestERC20 is ERC20 {
    uint8 _decimals;

    constructor(string memory _name, string memory _symbol, uint256 _supply, uint8 __decimals) ERC20(_name, _symbol) {
        _decimals = __decimals;
        _mint(msg.sender, _supply);
    }

    function decimals() public view override(ERC20) returns (uint8) {
        return _decimals;
    }

    function mint(uint256 _amount) external {
        _mint(msg.sender, _amount);
    }
}
