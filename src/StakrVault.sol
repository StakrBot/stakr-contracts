// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

// @openzeppelin libraries adapted to reduce contract size removing unnecessary functions
import {Math as StakrVaultMath} from "./libraries/Math.sol";
import "./libraries/ERC4626.sol";

interface IStakrVaultFactory {
    function feeOnLock() external view returns (uint256 _fee);
    function feeOnAddReward() external view returns (uint256 _fee);
    function feeCollector() external view returns (address _feeCollector);
    function FEE_BASIS() external view returns (uint256 _feeBasis);
}
/**
 * @title StakrVault main contract. Creates an ERC4626 vault using a single underlying.
 * @dev StakrVaults accept locking itself -the shares received by depositing underlying- in this contract to earn multiple rewards. Is not mandatory to lock the shares.
 *
 * @notice Any token that complies with ERC20 standard is acceptable as reward -including the underlying- but the not StakrVault token `address(this)`.
 */
contract StakrVault is ERC4626, ReentrancyGuard {
    using StakrVaultMath for uint256;

    string public description;
    uint256 private _lastRewardTimestamp;

    // Tracks the amount of underlying to be distributed as rewards. ERC4626 totalAssets() function is overriden to subtract it from underlying amount when calculating share ratio.
    uint256 private _rewardsInUnderlying;

    // Mapping user to last interaction
    mapping(address => uint256) public lockedShares;

    address private _owner;
    IStakrVaultFactory public immutable factory;

    error StakrVaultInvalidReward();
    error StakrVaultMathError();
    error StakrVaultInvalidSettings();
    error StakrVaultInsufficientBalance();
    error StakrVaultNotAllowed();

    event UpdateStakrVault(uint256 lastRewardTimestamp);
    event Harvest(address indexed user, address token, uint256 amount);
    event AddReward(address indexed token, uint256 amount, uint256 startDate, uint256 endDate);
    event ModifyReward(address indexed token, uint256 amount, uint256 startDate, uint256 endDate);
    event DeleteReward(address indexed token);
    event Lock(address indexed user, uint256 amount, uint256 lastLockedTime);
    event Unlock(address indexed user, uint256 amount, uint256 lastLockedTime);

    struct Settings {
        uint256 startTime; // Start of rewards distribution
        uint256 endTime; // End of rewards distribution
    }

    struct RewardToken {
        uint256 amount; // Total rewards to distribute
        uint256 remainingAmount; // Remaining rewards to distribute
        uint256 accRewardsPerShare; // Accumulated rewards per share to distribute, inspired in Sushi Masterchef algorithm
        Settings settings;
        bool active;
    }

    modifier checkOwnable() {
        if (_owner != address(0)) {
            if (msg.sender != _owner) revert StakrVaultNotAllowed();
        }
        _;
    }

    /**
     * @dev Max amount of rewards accepted at a given time. This aims to prevent denial of service by increasing the amount of gas needed to call `_updateStakrVault`, especially in case of permisionless vaults.
     * Each time a reward is fully harvested, the reward token is deleted.
     */
    uint256 constant MAX_REWARDS_COUNT = 25;
    uint256 private _rewardsCount;

    /**
     * @dev Total amount of shares locked used to calculate accRewardsPerShare per reward token.
     */
    uint256 private _totalSharesLocked;
    /**
     * @dev Tracks the amount of rewards distributed to each user to sub them when calculating amount to harvest. `_rewardID` is calculated using `_calculateRewardID` function
     */
    mapping(bytes32 _rewardID => uint256 _rewardDebt) public rewardDebt;

    mapping(address _token => RewardToken _reward) public rewards;
    address[] _reverseRewards;

    constructor(
        address _underlying,
        string memory _name,
        string memory _symbol,
        string memory _description,
        address __owner
    ) ERC4626(IERC20(_underlying)) ERC20(_name, _symbol) {
        _owner = __owner;
        factory = IStakrVaultFactory(msg.sender);
        description = _description;
    }

    function transferOwnership(address _newOwner) external {
        if (msg.sender != _owner) revert StakrVaultNotAllowed();

        _owner = _newOwner;
    }

    function owner() external view returns (address) {
        return _owner;
    }

    function lastRewardTimestamp() external view returns (uint256) {
        return _lastRewardTimestamp;
    }

    /**
     * @param token Token address to be distributed as reward
     * @param amount The amount to be distributed
     * @param _settings Settings struct defining the start and end time of the reward
     *
     * @notice Take a fee on added rewards if feeOnAddReward is set in the factory contract. Checks ownability of the StakrVault, `owner` can be address zero in which case any address is allowed to add any token as reward.
     * Once the reward is added, it can only be modified but rewards cannot be withdrawn.
     */
    function addRewardToken(address token, uint256 amount, Settings calldata _settings)
        external
        nonReentrant
        checkOwnable
    {
        if (token == address(this) || rewards[token].active || _rewardsCount >= MAX_REWARDS_COUNT) revert StakrVaultInvalidReward();
        Settings memory _validatedSettings = _validateSettings(_settings);

        if(factory.feeOnAddReward() > 0) {
            uint256 fee = amount.mulDiv(factory.feeOnAddReward(), factory.FEE_BASIS());
            IERC20(token).transferFrom(msg.sender, factory.feeCollector(), fee);
            amount = amount - fee;
        }

        rewards[token] = RewardToken({
            amount: amount,
            remainingAmount: amount,
            accRewardsPerShare: 0,
            settings: _validatedSettings,
            active: true
        });
        _reverseRewards.push(token);

        if (token == asset()) {
            _rewardsInUnderlying = _rewardsInUnderlying + amount;
        }

        IERC20(token).transferFrom(msg.sender, address(this), amount);

        _rewardsCount++;

        emit AddReward(token, amount, _validatedSettings.startTime, _validatedSettings.endTime);
    }

    /**
     *
     * @param token Reward token to modify the reward configuration or add `amount` to distribute. `modifyRewardToken` only accepts to modify reward.startTime in case the reward has already terminated. It cannot reduce the amount distributed.
     * @param amount Amount to be added to existing reward amount
     * @param _settings Settings struct. `reward.startTime` can only be modified if `settings.endTime` is lower than current timestamp.
     *
     * @notice If the reward has terminated, `reward.accRewardsPerShare` resets to zero even if there is still some amount to be harvested.
     */
    function modifyRewardToken(address token, uint256 amount, Settings calldata _settings) external nonReentrant checkOwnable {
        RewardToken storage _reward = rewards[token];
        if(!_reward.active) revert StakrVaultInvalidReward();
        uint256 _currentTimestamp = _currentBlockTimestamp();

        uint256 _startTime = _settings.startTime;
        uint256 _endTime = _settings.endTime;

        if (_currentTimestamp > _endTime || _startTime >= _endTime) {
            revert StakrVaultInvalidSettings();
        }

        if(_reward.settings.endTime < _currentTimestamp) {
            if(_currentTimestamp > _startTime) revert StakrVaultInvalidSettings();

            _reward.settings.startTime = _startTime;
            _reward.accRewardsPerShare = 0;
        }

        if(factory.feeOnAddReward() > 0) {
            uint256 fee = amount.mulDiv(factory.feeOnAddReward(), factory.FEE_BASIS());
            IERC20(token).transferFrom(msg.sender, factory.feeCollector(), fee);
            amount = amount - fee;
        }


        if (token == asset()) {
            _rewardsInUnderlying = _rewardsInUnderlying + amount;
        }

        IERC20(token).transferFrom(msg.sender, address(this), amount);
        uint256 _newAmount = _reward.remainingAmount + amount;

        _reward.amount = _newAmount;
        _reward.remainingAmount = _newAmount;
        _reward.settings.endTime = _endTime;

        _updateStakrVault();

        emit ModifyReward(token, _newAmount, _reward.settings.startTime, _reward.settings.endTime);
    }

    function rewardsCount() external view returns (uint256) {
        return _rewardsCount;
    }

    /**
     * Updates StakrVault internal status to recalculate accRewardsPerShare
     */
    function updateStakrVault() external {
        _updateStakrVault();
    }

    /**
     * @param _shares Amount of shares -address(this)- to lock
     * @param _user User to lock shares on behalf of.
     *
     * @dev Locks `amount` of shares inside the vault. Shares locked are sumed
     */
    function lock(uint256 _shares, address _user) external nonReentrant {
        _transfer(msg.sender, address(this), _shares);
        _lock(_user, _shares);
    }

    /**
     * @dev Executes ERC4626 deposit function and lock StakrVault token in one transaction
     */
    function depositAndLock(uint256 assets, address _user) external nonReentrant {
        uint256 shares = super.deposit(assets, address(this));
        _lock(_user, shares);
    }

    function unlock(uint256 _shares, address _user) external nonReentrant {
        _unlock(msg.sender, _shares);
        _transfer(address(this), _user, _shares);
    }

    /**
     * @dev Harvests pending rewards and updates user reward debt.
     */
    function harvest(address _user) external nonReentrant {
        _updateStakrVault();
        _harvest(_user);
        _updateRewardDebt(_user);
    }

    /**
     * @dev Unlocks locked shares by user and executes ERC4626 redeem function
     */
    function unlockAndRedeem(uint256 shares, address receiver) external nonReentrant {
        _unlock(msg.sender, shares);
        _approve(address(this), msg.sender, shares);
        super.redeem(shares, receiver, address(this));
        if (allowance(address(this), msg.sender) > 0) revert StakrVaultInvalidReward();
    }

    /**
     * @dev Utility function to get the current block timestamp
     */
    function _currentBlockTimestamp() internal view returns (uint256) {
        return block.timestamp;
    }

    /**
     * @dev Returns the amount of rewardsPerSecond distributed every second
     */
    function _rewardsPerSecondToAmount(uint256 _endTime, uint256 _lastValidTime, uint256 _remainingAmount, uint256 _inBetweenTime) internal pure returns (uint256) {
        if (_endTime <= _lastValidTime) return 0;
        (bool successSub, uint256 remaining) = _endTime.trySub(_lastValidTime);
        if (!successSub) revert StakrVaultMathError();

        uint256 result = _remainingAmount.mulDiv(_inBetweenTime, remaining);

        return result;
    }

    function _validateSettings(Settings memory _settings) private view returns (Settings memory) {
        if (_currentBlockTimestamp() > _settings.startTime || _settings.startTime > _settings.endTime) {
            revert StakrVaultInvalidSettings();
        }

        return Settings({startTime: _settings.startTime, endTime: _settings.endTime});
    }

    function _lock(address _user, uint256 _amount) internal {
        _updateStakrVault();
        _harvest(_user);
        uint256 _totalUserShares = lockedShares[_user];
        if(factory.feeOnLock() > 0) {
            uint256 fee = _amount.mulDiv(factory.feeOnLock(), factory.FEE_BASIS());
            _transfer(address(this), factory.feeCollector(), fee);
            _amount = _amount - fee;
        }
        lockedShares[_user] = _totalUserShares + _amount;
        _totalSharesLocked = _totalSharesLocked + _amount;

        _updateRewardDebt(_user);
        emit Lock(_user, _amount, _currentBlockTimestamp());
    }

    function _unlock(address _user, uint256 _amount) internal {
        if (_amount > lockedShares[_user] || _amount > _totalSharesLocked) revert StakrVaultInsufficientBalance();
        _updateStakrVault();
        _harvest(_user);
        uint256 _totalUserShares = lockedShares[_user];
        lockedShares[_user] = _totalUserShares - _amount;
        _totalSharesLocked = _totalSharesLocked - _amount;

        _updateRewardDebt(_user);
        emit Unlock(_user, _amount, _currentBlockTimestamp());
    }

    function _decimalsOffset() internal pure override(ERC4626) returns (uint8) {
        return 1;
    }

    /**
     * @dev Transfer to a user its pending rewards
     */
    function _harvest(address user) internal {
        uint256 _totalUserLocked = lockedShares[user];
        if (_totalUserLocked == 0) return;

        for (uint256 i = 0; i < _rewardsCount; i++) {
            address tokenAddress = _reverseRewards[i];
            RewardToken memory _rewardToken = rewards[tokenAddress];
            if(_rewardToken.settings.startTime > _currentBlockTimestamp()) continue;

            (, uint256 _pending) =
                (_totalUserLocked.mulDiv(_rewardToken.accRewardsPerShare, 10 ** decimals(), StakrVaultMath.Rounding.Ceil)).trySub(rewardDebt[_calculateRewardID(user, tokenAddress)]);

            if(_pending == 0) continue;

            _safeRewardsTransfer(IERC20(tokenAddress), user, _pending);
            emit Harvest(user, tokenAddress, _pending);
        }
    }

    function _updateRewardDebt(address user) internal virtual {
        for (uint256 i = 0; i < _rewardsCount; i++) {
            address tokenAddress = _reverseRewards[i];
            RewardToken memory _rewardToken = rewards[tokenAddress];

            uint256 _lockedShares = lockedShares[user];
            uint256 _debt = _lockedShares.mulDiv(_rewardToken.accRewardsPerShare, 10 ** decimals());

            rewardDebt[_calculateRewardID(user, tokenAddress)] = _debt;
        }
    }

    function _updateStakrVault() internal {
        uint256 currentBlockTimestamp = _currentBlockTimestamp();

        if (currentBlockTimestamp <= _lastRewardTimestamp) return;

        if (_totalSharesLocked == 0) {
            _lastRewardTimestamp = currentBlockTimestamp;
            emit UpdateStakrVault(currentBlockTimestamp);
            return;
        }

        for (uint256 i = 0; i < _rewardsCount; i++) {
            RewardToken storage _rewardToken = rewards[_reverseRewards[i]];
            uint256 _startTime = _rewardToken.settings.startTime;
            uint256 _endTime = _rewardToken.settings.endTime;
            uint256 _lastValidTime = _lastRewardTimestamp;
            uint256 _remainingAmount = _rewardToken.remainingAmount;
            if (_remainingAmount == 0 || currentBlockTimestamp < _startTime || _endTime < _lastValidTime) continue;

            if(_lastValidTime < _startTime) {
                _lastValidTime = _startTime;
            }
            (bool successTime, uint256 _inBetweenTime) = (currentBlockTimestamp < _endTime ? currentBlockTimestamp : _endTime).trySub(_lastValidTime);
            if (!successTime) revert StakrVaultMathError();

            uint256 _rewardAmount = _rewardsPerSecondToAmount(_endTime, _lastValidTime, _remainingAmount, _inBetweenTime);

            if (_rewardAmount > _remainingAmount) _rewardAmount = _remainingAmount;

            _rewardToken.remainingAmount = _remainingAmount - _rewardAmount;
            _rewardToken.accRewardsPerShare =
                _rewardToken.accRewardsPerShare + ((_rewardAmount.mulDiv(10 ** decimals(), _totalSharesLocked)));
        }

        _lastRewardTimestamp = currentBlockTimestamp;
        emit UpdateStakrVault(currentBlockTimestamp);
    }

    /**
     * @dev Safe token transfer function, in case rounding error causes StakrVault to not have enough tokens.
     * @notice Delete reward from rewards mapping when reward is fully distributed.
     */
    function _safeRewardsTransfer(IERC20 token, address to, uint256 amount) internal virtual {
        if (amount == 0) return;

        uint256 balance = token.balanceOf(address(this));
        address _tokenAddress = address(token);
        // cap to available balance
        if (amount >= balance) {
            amount = balance;

            if(_tokenAddress != asset()) {
                delete rewards[_tokenAddress];
                emit DeleteReward(_tokenAddress);
            }
        }
        if (_tokenAddress == asset()) {
            if (amount >= _rewardsInUnderlying) {
                amount = _rewardsInUnderlying;
                delete rewards[_tokenAddress];
                emit DeleteReward(_tokenAddress);
            }
            _rewardsInUnderlying = _rewardsInUnderlying - amount;
        }
        token.transfer(to, amount);
    }

    /**
     * @dev Calculates reward ID per user by calculating the keccak of user address and reward token address to avoid gas costs of nested mapping.
     */
    function _calculateRewardID(address _user, address _reward) internal pure returns(bytes32) {
        return keccak256(abi.encodePacked(_user, _reward));
    }

    /**
     * @dev See {IERC4626-totalAssets}.
     * @notice Substracts `_rewardsInUnderlying` deposited as reward.
     */
    function totalAssets() public view override(ERC4626) returns (uint256) {
        address _asset = asset();

        uint256 _balance = IERC20(_asset).balanceOf(address(this));

        return _balance - _rewardsInUnderlying;
    }
}
