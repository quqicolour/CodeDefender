// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title ICircuitBreaker
 * @dev 全局与局部熔断器接口，支持阶梯式熔断。
 */
interface ICircuitBreaker {
    // ===== 枚举 =====
    enum CircuitLevel {
        Normal,      // 正常
        Level1,      // 一级：限制大额交易
        Level2,      // 二级：停止所有非核心功能
        Emergency    // 紧急：完全暂停
    }

    // ===== 事件 =====
    event CircuitLevelChanged(CircuitLevel indexed previousLevel, CircuitLevel indexed newLevel, string reason);
    event InvariantViolation(string indexed invariantName, uint256 expected, uint256 actual, string action);
    event LimitConfigured(bytes32 indexed limitId, uint256 threshold, uint256 windowBlocks);

    // ===== 错误 =====
    error CircuitBreaker__Paused(string reason);
    error CircuitBreaker__Level1Restricted(uint256 amount, uint256 limit);
    error CircuitBreaker__Level2NoNonCore();
    error CircuitBreaker__InvariantViolation(string invariantName);

    // ===== 核心函数 =====

    /**
     * @dev 获取当前熔断等级。
     */
    function currentLevel() external view returns (CircuitLevel);

    /**
     * @dev 手动触发熔断。通常由 EMERGENCY_ROLE 或 SENTINEL_ROLE 调用。
     */
    function tripCircuit(CircuitLevel level, string calldata reason) external;

    /**
     * @dev 重置熔断到正常状态。需要治理角色。
     */
    function resetCircuit() external;

    /**
     * @dev 配置某项指标的熔断阈值。
     * @param limitId 阈值标识
     * @param threshold 触发阈值
     * @param windowBlocks 时间窗口（块数）
     */
    function configureLimit(bytes32 limitId, uint256 threshold, uint256 windowBlocks) external;

    /**
     * @dev 记录某项指标并自动检查是否触发熔断。
     */
    function recordAndCheck(bytes32 limitId, uint256 value) external returns (bool triggered);

    /**
     * @dev 检查指定金额在当前熔断等级下是否允许。
     */
    function isAmountAllowed(uint256 amount) external view returns (bool);

    /**
     * @dev 检查当前是否允许非核心功能。
     */
    function isNonCoreAllowed() external view returns (bool);
}
