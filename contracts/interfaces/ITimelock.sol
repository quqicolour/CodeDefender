// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title ITimelock
 * @dev 透明化时间锁接口，所有关键参数变更必须经过链上公示并带撤销权。
 */
interface ITimelock {
    // ===== 结构体 =====
    struct TimelockedOperation {
        bytes32 id;
        address target;
        bytes data;
        uint256 eta;           // 最早可执行时间
        uint256 proposedAt;    //  proposal 时间
        bool executed;
        bool cancelled;
        string description;    // 人类可读描述
    }

    // ===== 事件 =====
    event OperationProposed(
        bytes32 indexed id,
        address indexed target,
        bytes data,
        uint256 eta,
        string description
    );
    event OperationExecuted(bytes32 indexed id);
    event OperationCancelled(bytes32 indexed id, address indexed sender, string reason);
    event DelayChanged(uint256 oldDelay, uint256 newDelay);

    // ===== 错误 =====
    error Timelock__EtaNotReached(bytes32 id, uint256 eta, uint256 currentTime);
    error Timelock__AlreadyExecuted(bytes32 id);
    error Timelock__AlreadyCancelled(bytes32 id);
    error Timelock__DelayTooShort(uint256 requested, uint256 minimum);
    error Timelock__DelayTooLong(uint256 requested, uint256 maximum);
    error Timelock__OperationNotFound(bytes32 id);
    error Timelock__ExecutionFailed(bytes32 id);

    // ===== 常量 =====
    function MINIMUM_DELAY() external view returns (uint256);
    function MAXIMUM_DELAY() external view returns (uint256);
    function GRACE_PERIOD() external view returns (uint256);

    // ===== 核心函数 =====

    /**
     * @dev 提交一个时间锁操作。
     * @param target 目标合约地址
     * @param data 调用数据
     * @param description 人类可读描述
     * @return id 操作唯一标识
     */
    function propose(address target, bytes calldata data, string calldata description) external returns (bytes32 id);

    /**
     * @dev 执行一个已过期的操作。
     */
    function execute(bytes32 id) external returns (bool success);

    /**
     * @dev 撤销一个待执行的操作。
     */
    function cancel(bytes32 id, string calldata reason) external;

    /**
     * @dev 修改延迟时间。此操作本身也会进入时间锁。
     */
    function setDelay(uint256 newDelay) external;

    /**
     * @dev 查询操作状态。
     */
    function getOperation(bytes32 id) external view returns (TimelockedOperation memory);

    /**
     * @dev 检查操作是否可执行。
     */
    function isReady(bytes32 id) external view returns (bool);

    /**
     * @dev 检查操作是否已过期（超过宽限期）。
     */
    function isExpired(bytes32 id) external view returns (bool);

    /**
     * @dev 获取所有待执行的操作ID列表。
     */
    function pendingOperations() external view returns (bytes32[] memory);
}
