// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "./IAccessControlPlus.sol";
import "./ICircuitBreaker.sol";
import "./ITimelock.sol";
import "./IWithdrawalQueue.sol";
import "./ISecurityHooks.sol";

/**
 * @title ISecureProtocol
 * @dev 统一的安全协议基类接口。
 */
interface ISecureProtocol is IWithdrawalQueue, ICircuitBreaker, ITimelock, ISecurityHooks, IAccessControlPlus {
    // ===== 统一安全事件 =====
    event ProtocolPaused(address indexed sender, string reason);
    event ProtocolUnpaused(address indexed sender);
    event SecurityAlert(bytes32 indexed alertId, string alertType, string message, uint256 severity);

    // ===== 错误 =====
    error SecureProtocol__NotReady();
    error SecureProtocol__AlreadyInitialized();

    /**
     * @dev 初始化协议安全模块。
     */
    function initializeSecurity(
        address governor,
        uint256 challengePeriod,
        uint256 dailyLimit,
        uint256 timelockDelay
    ) external;

    /**
     * @dev 触发安全警报，供监控机器人监听。
     */
    function emitSecurityAlert(string calldata alertType, string calldata message, uint256 severity) external;
}
