// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/ICircuitBreaker.sol";
import "./Timelock.sol";

/**
 * @title CircuitBreaker
 * @dev 全局与局部熔断器实现。
 *      继承链位置：SecurityHooks -> Timelock -> CircuitBreaker -> WithdrawalQueue -> SecureProtocol
 */
abstract contract CircuitBreaker is ICircuitBreaker, Timelock {
    // ===== 状态 =====
    CircuitLevel public override currentLevel;

    struct LimitConfig {
        uint256 threshold;
        uint256 windowBlocks;
        uint256 lastResetBlock;
        uint256 currentValue;
    }
    mapping(bytes32 => LimitConfig) private _limits;

    // 记录一级熔断下的大额交易限制
    uint256 public level1MaxAmount;

    // ===== 修饰符 =====
    modifier whenNotPaused() {
        if (currentLevel == CircuitLevel.Emergency) {
            revert CircuitBreaker__Paused("Emergency circuit active");
        }
        _;
    }

    modifier whenNonCoreAllowed() {
        if (currentLevel == CircuitLevel.Level2 || currentLevel == CircuitLevel.Emergency) {
            revert CircuitBreaker__Level2NoNonCore();
        }
        _;
    }

    // ===== 构造函数 =====
    constructor() {
        currentLevel = CircuitLevel.Normal;
        level1MaxAmount = 100 ether; // 默认值，可调整
    }

    // ===== 外部函数 =====

    function tripCircuit(CircuitLevel level, string calldata reason) external override onlyRole(EMERGENCY_ROLE) {
        CircuitLevel previous = currentLevel;
        currentLevel = level;
        emit CircuitLevelChanged(previous, level, reason);
    }

    function resetCircuit() external override onlyRole(GOVERNOR_ROLE) {
        CircuitLevel previous = currentLevel;
        currentLevel = CircuitLevel.Normal;
        emit CircuitLevelChanged(previous, CircuitLevel.Normal, "Governor reset");
    }

    function configureLimit(bytes32 limitId, uint256 threshold, uint256 windowBlocks) external override onlyRole(PARAM_ROLE) {
        _limits[limitId] = LimitConfig({
            threshold: threshold,
            windowBlocks: windowBlocks,
            lastResetBlock: block.number,
            currentValue: 0
        });
        emit LimitConfigured(limitId, threshold, windowBlocks);
    }

    function recordAndCheck(bytes32 limitId, uint256 value) external override returns (bool triggered) {
        LimitConfig storage limit = _limits[limitId];
        
        // 窗口过期则重置
        if (block.number > limit.lastResetBlock + limit.windowBlocks) {
            limit.lastResetBlock = block.number;
            limit.currentValue = 0;
        }

        limit.currentValue += value;

        if (limit.currentValue > limit.threshold) {
            // 自动触发一级熔断
            if (currentLevel == CircuitLevel.Normal) {
                currentLevel = CircuitLevel.Level1;
                emit CircuitLevelChanged(CircuitLevel.Normal, CircuitLevel.Level1, 
                    string.concat("Auto-triggered by limit: ", _bytes32ToString(limitId)));
            }
            return true;
        }
        return false;
    }

    function isAmountAllowed(uint256 amount) external view override returns (bool) {
        if (currentLevel == CircuitLevel.Emergency) return false;
        if (currentLevel == CircuitLevel.Level1 && amount > level1MaxAmount) return false;
        return true;
    }

    function isNonCoreAllowed() external view override returns (bool) {
        return currentLevel != CircuitLevel.Level2 && currentLevel != CircuitLevel.Emergency;
    }

    function setLevel1MaxAmount(uint256 maxAmount) external onlyRole(PARAM_ROLE) {
        level1MaxAmount = maxAmount;
    }

    // ===== 内部工具 =====

    function _checkAmountAllowed(uint256 amount) internal view {
        if (currentLevel == CircuitLevel.Emergency) {
            revert CircuitBreaker__Paused("Emergency circuit active");
        }
        if (currentLevel == CircuitLevel.Level1 && amount > level1MaxAmount) {
            revert CircuitBreaker__Level1Restricted(amount, level1MaxAmount);
        }
    }

    function _bytes32ToString(bytes32 value) internal pure returns (string memory) {
        bytes memory bytesArray = new bytes(32);
        for (uint256 i; i < 32; i++) {
            bytesArray[i] = value[i];
        }
        return string(bytesArray);
    }
}
