// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

import "./NoDelegateCall.sol";
import "./StakrVaultDeployer.sol";

/**
 * @title StakrVaultFactory
 * @notice Deploys StakrVaults and manages control over Stakr protocol fees
 */
contract StakrVaultFactory is NoDelegateCall, AccessControl, StakrVaultDeployer {
    using EnumerableSet for EnumerableSet.AddressSet;

    bytes32 public constant FEE_MANAGER_ROLE = keccak256("FEE_MANAGER_ROLE");

    // Defines the basis points for calculating fees
    uint256 public constant FEE_BASIS = 10000;
    // Max allowed fee set to 2%
    uint256 public constant MAX_ALLOWED_FEE = 200;

    error StakrVaultFactoryInvalidParams();

    event StakrVaultFactoryFeeChange(uint256 feeOnAddReward, uint256 feeOnLock, address feeCollector);
    event StakrVaultCreated(address indexed underlying, address indexed vault, address owner, uint256 index);

    mapping(address => EnumerableSet.AddressSet) private _stakrVaults;

    /**
     * @notice Fee configuration. If there is a fee, either onAddReward or onLock, feeCollector must be defined.
     */
    uint256 public feeOnAddReward;
    uint256 public feeOnLock;
    address public feeCollector;

    constructor() {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    /**
     * @dev Deploys a new StakrVault and adds it to reverse mapping for access. It's possible for a same underlying to have multiple StakrVaults.
     *
     * @param underlying Address of underlying token to create the ERC4626 StakrVault. Can be any token that complies with ERC20 standard.
     * @param _name Name of the created StakrVault
     * @param _symbol Ticker of the created StakrVault
     * @param _description Description of the created StakrVault
     * @param _owner Address that has privileges to add or modify rewards. Can be zero address, in which case any address can call add or modify rewards functions.
     *
     * Emits `StakrVaultCreated` event on success.
     */
    function createStakrVault(
        address underlying,
        string memory _name,
        string memory _symbol,
        string memory _description,
        address _owner
    ) external noDelegateCall returns (address vault) {
        if (underlying == address(0) || bytes(_name).length == 0 || bytes(_symbol).length == 0) {
            revert StakrVaultFactoryInvalidParams();
        }

        uint256 index = _stakrVaults[underlying].length();

        vault = deploy(underlying, _name, _symbol, _description, index, _owner);
        _stakrVaults[underlying].add(vault);

        emit StakrVaultCreated(underlying, vault, _owner, index);
    }

    /**
     * @dev Returns the amount of StakrVaults available given the underlying token
     */
    function availableStakrVaults(address _underlying) external view returns (uint256) {
        return _stakrVaults[_underlying].length();
    }

    /**
     * @dev Returns the address of the StakrVault located at {_index} of StakrVaults mapping
     */
    function stakrVaultByIndex(address _underlying, uint256 _index) external view returns (address) {
        return _stakrVaults[_underlying].at(_index);
    }

    /**
     * @dev Set protocol fee configuration. Fees MUST be lower than MAX_ALLOWED_FEE. If any fee is set, feeCollector address MUST NOT be address zero.
     *
     * @param _feeOnAddReward Fee to take in FEE_BASIS points when rewards are added or modifiied
     * @param _feeOnLock Fee to take in FEE_BASIS points when deposits are locked in StakrVault
     * @param _feeCollector Address to distribute fees to
     *
     * Emits `StakrVaultFactoryFeeChange` on success.
     */
    function setProtocolFee(uint256 _feeOnAddReward, uint256 _feeOnLock, address _feeCollector) external onlyRole(FEE_MANAGER_ROLE) {
        if(((_feeOnAddReward > 0 || _feeOnLock > 0) && _feeCollector == address(0)) || (_feeOnAddReward > MAX_ALLOWED_FEE || _feeOnLock > MAX_ALLOWED_FEE)) revert StakrVaultFactoryInvalidParams();

        feeOnAddReward = _feeOnAddReward;
        feeOnLock = _feeOnLock;
        feeCollector = _feeCollector;

        emit StakrVaultFactoryFeeChange(_feeOnAddReward, _feeOnLock, _feeCollector);
    }
}
