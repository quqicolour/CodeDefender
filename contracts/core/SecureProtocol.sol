// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/ISecureProtocol.sol";
import "./WithdrawalQueue.sol";

/**
 * @title SecureProtocol
 * @dev 一站式安全协议基类。
 *      采用线性继承链避免 C3 线性化冲突：
 *      AccessControlPlus -> SecurityHooks -> Timelock -> CircuitBreaker -> WithdrawalQueue -> SecureProtocol
 */
abstract contract SecureProtocol is WithdrawalQueue, ISecureProtocol {
    bool private _initialized;

    // ===== 构造函数 =====
    constructor(
        uint256 initialChallengePeriod,
        uint256 initialDailyLimit,
        uint256 initialTimelockDelay
    )
        WithdrawalQueue(initialChallengePeriod, initialDailyLimit)
    {
        _initTimelock(initialTimelockDelay);
    }

    // ===== 初始化 =====
    function initializeSecurity(
        address governor,
        uint256 challengePeriod_,
        uint256 dailyLimit_,
        uint256 timelockDelay_
    ) external virtual {
        if (_initialized) revert SecureProtocol__AlreadyInitialized();
        _initialized = true;

        // 授予治理者最高权限及核心操作权限
        _grantRole(DEFAULT_ADMIN_ROLE, governor);
        _grantRole(GOVERNOR_ROLE, governor);
        _grantRole(PARAM_ROLE, governor);
        _grantRole(EMERGENCY_ROLE, governor);
        _grantRole(SENTINEL_ROLE, governor);

        // 设置参数
        if (challengePeriod_ > 0) {
            uint256 old = challengePeriod;
            challengePeriod = challengePeriod_;
            emit ChallengePeriodChanged(old, challengePeriod_);
        }
        if (dailyLimit_ > 0) {
            uint256 old = dailyLimit;
            dailyLimit = dailyLimit_;
            emit DailyLimitChanged(old, dailyLimit_);
        }
        if (timelockDelay_ >= MINIMUM_DELAY && timelockDelay_ <= MAXIMUM_DELAY) {
            uint256 old = delay;
            delay = timelockDelay_;
            emit DelayChanged(old, timelockDelay_);
        }
    }

    // ===== 安全警报 =====
    function emitSecurityAlert(
        string calldata alertType,
        string calldata message,
        uint256 severity
    ) external override {
        // 任何人均可触发警报（供监控机器人、Sentinel 调用）
        emit SecurityAlert(keccak256(abi.encodePacked(alertType, message, block.timestamp)), alertType, message, severity);
    }

    // ===== 统一暂停（结合熔断器） =====
    function pause(string calldata reason) external onlyRole(EMERGENCY_ROLE) {
        if (currentLevel != CircuitLevel.Emergency) {
            CircuitLevel previous = currentLevel;
            currentLevel = CircuitLevel.Emergency;
            emit CircuitLevelChanged(previous, CircuitLevel.Emergency, reason);
        }
        emit ProtocolPaused(msg.sender, reason);
    }

    function unpause() external onlyRole(GOVERNOR_ROLE) {
        if (currentLevel == CircuitLevel.Emergency) {
            CircuitLevel previous = currentLevel;
            currentLevel = CircuitLevel.Normal;
            emit CircuitLevelChanged(previous, CircuitLevel.Normal, "Governor unpause");
        }
        emit ProtocolUnpaused(msg.sender);
    }

    // ===== 统一的事件和错误已在各接口定义 =====
}
